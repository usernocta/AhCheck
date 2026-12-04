import AppKit
import Foundation

@MainActor
final class AppModel: ObservableObject {
    private var scanTask: Task<Void, Never>?
    private var monitoringTask: Task<Void, Never>?
    private var activeScanID: UUID?
    private var hasInitialized = false
    private var savedSignature: [String: String]?
    @Published var snapshot = ScanSnapshot()
    @Published var isScanning = false
    @Published var selectedSection = "Главная"
    @Published var redactSensitiveInfo = true
    @Published var scanProgress = 0.0
    @Published var scanStage = "Готово к проверке"
    @Published var searchQuery = ""
    @Published var alertMessage: String?
    @Published var selectedEFIRoot: URL?
    @Published var backupResultMessage: String?
    @Published var isBackingUp = false
    @Published var profileMessage = "Первый полный скан сохранит локальный профиль этого Mac."

    var filteredKexts: [KextRecord] {
        guard !searchQuery.isEmpty else { return snapshot.kexts }
        return snapshot.kexts.filter { "\($0.name) \($0.bundleIdentifier ?? "") \($0.path)".localizedCaseInsensitiveContains(searchQuery) }
    }

    var filteredServices: [ServiceRecord] {
        guard !searchQuery.isEmpty else { return snapshot.services }
        return snapshot.services.filter { "\($0.identifier) \($0.executablePath ?? "") \($0.source)".localizedCaseInsensitiveContains(searchQuery) }
    }

    func initialize() {
        guard !hasInitialized else { return }
        hasInitialized = true
        if let saved = ProfileStore.load() {
            snapshot = saved.snapshot
            savedSignature = saved.signature
            isScanning = true
            scanProgress = 0
            scanStage = "Сверяем сохранённый профиль"
            profileMessage = "Сохранённый профиль загружен. Сверяем оборудование и установленные расширения."
            let comparisonID = UUID()
            activeScanID = comparisonID
            scanTask = Task.detached(priority: .utility) { [weak self] in
                let current = ConfigurationFingerprint.make()
                await self?.finishInitialComparison(currentSignature: current, comparisonID: comparisonID)
            }
        } else {
            profileMessage = "Первая полная проверка: соберём сведения и сохраним их только на этом Mac."
            scan()
        }
        startConfigurationMonitoring()
    }

    func scan(efi: URL? = nil) {
        startFullScan(efi: efi, signature: nil, allowWhileScanning: false)
    }

    private func startFullScan(efi: URL?, signature: [String: String]?, allowWhileScanning: Bool) {
        guard allowWhileScanning || !isScanning else { return }
        let scanID = UUID()
        activeScanID = scanID
        isScanning = true
        scanProgress = 0.05
        scanStage = snapshot.scanCompleted ? "Конфигурация изменилась — выполняем полный скан" : "Выполняем первый полный скан"
        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            let suppliedSignature = signature
            let kextRoots = efi.map { [OpenCoreInspector().directory(for: $0).appendingPathComponent("Kexts")] } ?? []
            let kextResult = KextInspector().scan(extraRoots: kextRoots)
            guard !Task.isCancelled else { await self?.finishCancelledScan(scanID); return }
            var result = ScanSnapshot()
            result.kexts = kextResult.0
            result.diagnostics += kextResult.1
            result.diagnostics += kextResult.0.filter { $0.executableAvailable == false }.map { kext in
                Diagnostic(title: "Расширение «\(kext.name)» не может загрузить свою программу", severity: .error, component: "KEXTs", explanation: "Пакет «\(kext.name)» найден, но исполняемый файл, объявленный в его Info.plist, отсутствует. macOS не сможет загрузить это расширение из текущей копии.", evidence: "Пакет: \(kext.path)", possibleCause: "Пакет мог скопироваться не полностью, либо его файлы не соответствуют Info.plist.", recommendation: "Если это расширение нужно вашему устройству, переустановите его из доверенного релиза и ещё раз проверьте EFI. Не удаляйте другие расширения наугад.", confidence: "High")
            }
            await MainActor.run { self?.scanProgress = 0.3; self?.scanStage = "Проверяем системные службы" }
            let systemExtensionResult = SystemExtensionInspector().scan()
            result.systemExtensions = systemExtensionResult.extensions
            result.diagnostics += systemExtensionResult.diagnostics
            guard !Task.isCancelled else { await self?.finishCancelledScan(scanID); return }
            await MainActor.run { self?.scanProgress = 0.4; self?.scanStage = "Проверяем системные службы" }
            let serviceResult = ServiceInspector().scan()
            guard !Task.isCancelled else { await self?.finishCancelledScan(scanID); return }
            result.services = serviceResult.services
            result.diagnostics += serviceResult.diagnostics
            await MainActor.run { self?.scanProgress = 0.62; self?.scanStage = "Собираем сведения об оборудовании" }
            result.hardware = HardwareInspector().scan()
            guard !Task.isCancelled else { await self?.finishCancelledScan(scanID); return }
            let incompatibleDrivers = result.kexts.filter { record in
                guard record.source != "System" else { return false }
                if case .incompatible = record.applicability(on: result.hardware.cpuArchitecture) { return true }
                return false
            }
            if !incompatibleDrivers.isEmpty {
                let examples = incompatibleDrivers.prefix(12).map { "\($0.name) (\($0.architecture ?? "архитектура неизвестна"))" }.joined(separator: "; ")
                result.diagnostics.append(Diagnostic(
                    title: "Найдены драйверы для другой архитектуры",
                    severity: .warning,
                    component: "KEXTs",
                    explanation: "У \(incompatibleDrivers.count) сторонних расширений исполняемый файл не содержит архитектуру \(result.hardware.cpuArchitecture), которую использует этот Mac. Эти пакеты не смогут загрузиться на текущем процессоре.",
                    evidence: examples,
                    possibleCause: "Пакеты могли попасть в папку драйверов от другой сборки, например предназначенной для Apple Silicon.",
                    recommendation: "Проверьте, включены ли эти пакеты в EFI → Kernel → Add и нужны ли их функции вашему оборудованию. Не удаляйте ничего автоматически: сначала сохраните резервную копию EFI и сверяйтесь с документацией конкретного драйвера.",
                    confidence: "High для несовпадения архитектуры; необходимость драйвера определяется отдельно"
                ))
            }
            if result.hardware.model == "Unknown" && result.hardware.chip == "Unknown" {
                result.diagnostics.append(Diagnostic(title: "Часть системных сведений недоступна", severity: .info, component: "Оборудование", explanation: "macOS не вернула модель компьютера или тип процессора.", evidence: "system_profiler и sysctl не предоставили читаемые значения.", possibleCause: "На Hackintosh некоторые поля производителя могут быть скрыты или недоступны.", recommendation: "Проверьте раздел «Оборудование»; отсутствие этих полей само по себе не означает неисправность.", confidence: "Medium"))
            }
            await MainActor.run { self?.scanProgress = 0.82; self?.scanStage = efi == nil ? "Завершаем проверку" : "Проверяем настройки OpenCore" }
            if let efi {
                let oc = OpenCoreInspector().inspect(root: efi)
                result.openCorePath = oc.0
                result.openCoreIssues = oc.1
                result.diagnostics += oc.2
            }
            guard !Task.isCancelled else { await self?.finishCancelledScan(scanID); return }
            if result.kexts.isEmpty {
                result.diagnostics.append(Diagnostic(title: "Расширения ядра не найдены", severity: .info, component: "KEXTs", explanation: "В доступных папках не обнаружены пакеты расширений.", evidence: "/Library/Extensions и /System/Library/Extensions", possibleCause: "Система могла ограничить доступ к папкам или вернуть пустой результат.", recommendation: "Если ожидались другие данные, проверьте доступ AhCheck к диску в настройках конфиденциальности macOS.", confidence: "Medium"))
            }
            result.scanCompleted = true
            let completedSignature = suppliedSignature ?? ConfigurationFingerprint.make(efiRoot: efi, hardware: result.hardware)
            if efi == nil {
                try? ProfileStore.save(snapshot: result, signature: completedSignature)
            }
            await MainActor.run {
                guard self?.activeScanID == scanID else { return }
                self?.snapshot = result
                self?.savedSignature = completedSignature
                self?.isScanning = false
                self?.scanProgress = 1
                self?.scanStage = "Проверка завершена"
                self?.profileMessage = efi == nil
                    ? "Локальный профиль обновлён: \(ProfileStore.profileURL.path)"
                    : "EFI проверена. Системный профиль остаётся локальным; для повторной проверки EFI выберите её снова."
                self?.scanTask = nil
                self?.activeScanID = nil
            }
        }
    }

    private func finishInitialComparison(currentSignature: [String: String], comparisonID: UUID) {
        guard activeScanID == comparisonID else { return }
        scanTask = nil
        activeScanID = nil
        isScanning = false
        let changed = ConfigurationFingerprint.changedComponents(from: savedSignature ?? [:], to: currentSignature)
        if changed.isEmpty {
            scanProgress = 1
            scanStage = "Сохранённый профиль актуален"
            profileMessage = "Конфигурация не изменилась. Показаны результаты последнего полного скана; новый скан не запускался."
        } else {
            profileMessage = "Изменились параметры: \(describe(changed)). Запускаем полный повторный скан."
            startFullScan(efi: selectedEFIRoot, signature: currentSignature, allowWhileScanning: false)
        }
    }

    private func describe(_ components: [String]) -> String {
        let labels: [String: String] = [
            "machine": "модель, архитектура или версия macOS",
            "hardware.model": "модель, архитектура или версия macOS",
            "hardware.graphics": "графика",
            "hardware.displays": "подключённые дисплеи",
            "hardware.wifi": "сетевое оборудование",
            "hardware.bluetooth": "оборудование Bluetooth",
            "hardware.audio": "аудиоустройства",
            "hardware.usb": "USB-устройства",
            "loadedKexts": "состав загруженных расширений",
            "systemExtensions": "состав системных расширений",
            "libraryKexts": "сторонние драйверы",
            "systemKexts": "драйверы macOS",
            "libraryLaunchAgents": "фоновые агенты",
            "libraryLaunchDaemons": "фоновые службы",
            "systemLaunchAgents": "системные агенты",
            "systemLaunchDaemons": "системные службы",
            "userLaunchAgents": "агенты пользователя",
            "efi": "файлы EFI"
        ]
        return components.compactMap { labels[$0] }.joined(separator: ", ")
    }

    private func startConfigurationMonitoring() {
        guard monitoringTask == nil else { return }
        monitoringTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 120_000_000_000)
                guard !Task.isCancelled, let self else { return }
                guard !self.isScanning, let previousSignature = self.savedSignature else { continue }
                let efiRoot = self.selectedEFIRoot
                let currentSignature = await Task.detached(priority: .utility) {
                    ConfigurationFingerprint.make(efiRoot: efiRoot)
                }.value
                guard !Task.isCancelled, !self.isScanning else { continue }
                let changed = ConfigurationFingerprint.changedComponents(from: previousSignature, to: currentSignature)
                if !changed.isEmpty {
                    self.profileMessage = "Фоновая сверка заметила изменение: \(self.describe(changed)). Запускаю полный скан."
                    self.startFullScan(efi: self.selectedEFIRoot, signature: currentSignature, allowWhileScanning: false)
                }
            }
        }
    }

    func cancelScan() {
        guard isScanning else { return }
        scanStage = "Останавливаем проверку после текущего действия…"
        scanTask?.cancel()
    }

    private func finishCancelledScan(_ scanID: UUID) {
        guard activeScanID == scanID else { return }
        isScanning = false
        scanProgress = 0
        scanStage = "Проверка отменена"
        scanTask = nil
        activeScanID = nil
    }

    func chooseEFI() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Inspect EFI"
        if panel.runModal() == .OK, let url = panel.url {
            selectedEFIRoot = url
            backupResultMessage = nil
            scan(efi: url)
        }
    }

    func createEFIBackup() {
        guard let source = selectedEFIRoot else {
            alertMessage = "Сначала выберите EFI-папку для проверки."
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Создать копию здесь"
        panel.message = "Выберите папку, куда сохранить резервную копию выбранной EFI-папки."
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        isBackingUp = true
        backupResultMessage = nil
        let logDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AhCheck", isDirectory: true)
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let result = try BackupService.createBackup(source: source, destinationParent: destination, logDirectory: logDirectory)
                await MainActor.run {
                    self?.backupResultMessage = "Копия проверена: \(result.verifiedFileCount) файлов. Сохранена в \(result.backupURL.path).\(result.logSaved ? " Операция записана в журнал." : " Не удалось записать журнал операции.")"
                    self?.isBackingUp = false
                }
            } catch {
                await MainActor.run {
                    self?.alertMessage = "Не удалось создать резервную копию: \(error.localizedDescription)"
                    self?.isBackingUp = false
                }
            }
        }
    }

    func exportReport(format: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "AhCheck-Report.\(format)"
        if format == "json" { panel.allowedContentTypes = [.json] }
        else if format == "html" { panel.allowedContentTypes = [.html] }
        else { panel.allowedContentTypes = [.plainText] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text: String
        if format == "json", let data = try? JSONEncoder.pretty.encode(snapshot),
           let object = try? JSONSerialization.jsonObject(with: data),
           let output = try? JSONSerialization.data(withJSONObject: redactSensitiveInfo ? ReportExporter.redactJSON(object) : object, options: [.prettyPrinted, .sortedKeys]),
           let string = String(data: output, encoding: .utf8) { text = string }
        else if format == "html" { text = ReportExporter.html(snapshot, redact: redactSensitiveInfo) }
        else { text = ReportExporter.text(snapshot, redact: redactSensitiveInfo) }
        do { try text.write(to: url, atomically: true, encoding: .utf8) }
        catch { alertMessage = "Не удалось сохранить отчёт: \(error.localizedDescription)" }
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; e.dateEncodingStrategy = .iso8601; return e }
}
