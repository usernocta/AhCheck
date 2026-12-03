import AppKit
import Foundation

@MainActor
final class AppModel: ObservableObject {
    private var scanTask: Task<Void, Never>?
    private var activeScanID: UUID?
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

    var filteredKexts: [KextRecord] {
        guard !searchQuery.isEmpty else { return snapshot.kexts }
        return snapshot.kexts.filter { "\($0.name) \($0.bundleIdentifier ?? "") \($0.path)".localizedCaseInsensitiveContains(searchQuery) }
    }

    var filteredServices: [ServiceRecord] {
        guard !searchQuery.isEmpty else { return snapshot.services }
        return snapshot.services.filter { "\($0.identifier) \($0.executablePath ?? "") \($0.source)".localizedCaseInsensitiveContains(searchQuery) }
    }

    func scan(efi: URL? = nil) {
        guard !isScanning else { return }
        let scanID = UUID()
        activeScanID = scanID
        isScanning = true
        scanProgress = 0.05
        scanStage = "Проверяем расширения системы"
        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            let kextRoots = efi.map { [OpenCoreInspector().directory(for: $0).appendingPathComponent("Kexts")] } ?? []
            let kextResult = KextInspector().scan(extraRoots: kextRoots)
            guard !Task.isCancelled else { await self?.finishCancelledScan(scanID); return }
            var result = ScanSnapshot()
            result.kexts = kextResult.0
            result.scanErrors += kextResult.1
            result.diagnostics += kextResult.0.filter { $0.executableAvailable == false }.map { kext in
                Diagnostic(title: "Не найден исполняемый файл расширения", severity: .error, component: "KEXTs", explanation: "В пакете не найден исполняемый файл по пути, указанному в его Info.plist.", evidence: "\(kext.name): \(kext.path)", possibleCause: "Пакет может быть неполным или собранным в другом формате.", recommendation: "Сверьте пакет с доверенным релизом, прежде чем заменять или удалять его.", confidence: "High")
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
            if !result.scanErrors.isEmpty {
                result.diagnostics += result.scanErrors.map { Diagnostic(title: "Не удалось прочитать часть данных расширений", severity: .warning, component: "KEXTs", explanation: "Не удалось проверить один или несколько пакетов расширений.", evidence: $0, possibleCause: "Недостаточно прав или пакет неполный.", recommendation: "Проверьте доступ к файлу и содержимое пакета.", confidence: "High") }
            }
            result.scanCompleted = true
            await MainActor.run {
                guard self?.activeScanID == scanID else { return }
                self?.snapshot = result
                self?.isScanning = false
                self?.scanProgress = 1
                self?.scanStage = "Проверка завершена"
                self?.scanTask = nil
                self?.activeScanID = nil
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
