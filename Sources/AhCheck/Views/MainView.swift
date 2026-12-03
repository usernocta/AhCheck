import SwiftUI

struct MainView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showBackupConfirmation = false
    private let sections = ["Главная", "Расширения", "Службы", "Оборудование", "OpenCore", "Рекомендации", "Резервная копия"]

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 9) {
                Label("AhCheck", systemImage: "waveform.path.ecg")
                    .font(.title2.bold()).padding(.horizontal, 12).padding(.top, 22)
                Text("ПРОВЕРКА СИСТЕМЫ")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 14).padding(.top, 22)
                ForEach(sections, id: \.self) { section in
                    Button {
                        model.selectedSection = section
                        model.searchQuery = ""
                    } label: {
                        Label(section, systemImage: icon(for: section))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(model.selectedSection == section ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain).padding(.horizontal, 8)
                }
                Spacer()
                Label("Ничего не меняется без вашего действия", systemImage: "lock.shield")
                    .font(.caption).foregroundStyle(.secondary).padding(14)
            }
            .navigationSplitViewColumnWidth(min: 205, ideal: 225)
            .background(.ultraThinMaterial)
        } detail: {
            VStack(spacing: 0) {
                header
                if model.isScanning {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(model.scanStage).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(model.scanProgress * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        ProgressView(value: model.scanProgress)
                    }
                    .padding(.horizontal, 28).padding(.vertical, 10).background(.regularMaterial)
                }
                ScrollView { sectionContent.padding(28) }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .preferredColorScheme(nil)
        .alert("Не удалось выполнить действие", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } }
        )) {
            Button("Закрыть", role: .cancel) { model.alertMessage = nil }
        } message: { Text(model.alertMessage ?? "") }
        .confirmationDialog("Перед созданием копии", isPresented: $showBackupConfirmation, titleVisibility: .visible) {
            Button("Выбрать папку и создать копию") { model.createEFIBackup() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("AhCheck скопирует выбранную EFI-папку в указанное вами место, сравнит список файлов и размеры и запишет результат в локальный журнал. Исходная EFI останется без изменений. Копия может содержать серийные номера и другие идентификаторы.")
        }
        .task { if !model.snapshot.scanCompleted { model.scan() } }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.selectedSection).font(.title2.weight(.semibold))
                Text("Проверка покажет найденные факты и подскажет, что делать дальше.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Menu {
                Toggle("Скрывать идентификаторы в отчёте", isOn: $model.redactSensitiveInfo)
                Divider()
                Button("Сохранить отчёт как TXT") { model.exportReport(format: "txt") }
                Button("Сохранить отчёт как JSON") { model.exportReport(format: "json") }
                Button("Сохранить отчёт как HTML") { model.exportReport(format: "html") }
            } label: {
                Label("Отчёт", systemImage: "square.and.arrow.up").labelStyle(.titleAndIcon)
            }
            .menuStyle(.borderlessButton)
            Button("Выбрать EFI…") { model.chooseEFI() }.buttonStyle(.bordered)
            if model.isScanning {
                Button { model.cancelScan() } label: { Label("Отменить", systemImage: "xmark") }.buttonStyle(.bordered)
            } else {
                Button { model.scan() } label: { Label("Проверить", systemImage: "arrow.clockwise") }.buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 17).background(.regularMaterial)
    }

    @ViewBuilder private var sectionContent: some View {
        switch model.selectedSection {
        case "Главная": overview
        case "Расширения": kextList
        case "Службы": serviceList
        case "Оборудование": hardwareView
        case "OpenCore": openCoreView
        case "Резервная копия": backupView
        default: diagnosticsView
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 22) {
            healthCard
            HStack(spacing: 14) {
                metric("Расширения", value: model.isScanning ? "…" : "\(model.snapshot.kexts.count)", detail: model.isScanning ? "Проверяем…" : "\(model.snapshot.loadedKextCount) загружено по данным macOS")
                metric("Службы", value: model.isScanning ? "…" : "\(model.snapshot.services.count)", detail: model.isScanning ? "Проверяем…" : "\(model.snapshot.failedServiceCount) требуют внимания")
                metric("Замечания", value: model.isScanning ? "…" : "\(actionableFindingCount)", detail: model.isScanning ? "Собираем результаты" : "Ошибки и предупреждения")
            }
            HStack(alignment: .top, spacing: 16) {
                card("Об этом Mac", icon: "desktopcomputer") {
                    valueRow("Имя компьютера", model.snapshot.hardware.computerName)
                    valueRow("Модель", model.snapshot.hardware.model)
                    valueRow("Процессор", model.snapshot.hardware.chip)
                    valueRow("Память", model.snapshot.hardware.memory)
                    valueRow("macOS", model.snapshot.hardware.macOS)
                }
                card("Последние замечания", icon: "checkmark.shield") {
                    if model.snapshot.diagnostics.isEmpty {
                        Text(model.snapshot.scanCompleted ? "Проверенные разделы без замечаний." : "Запустите проверку, чтобы увидеть результат.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.snapshot.diagnostics.prefix(4)) { finding in findingRow(finding) }
                    if model.snapshot.diagnostics.count > 4 {
                        Button("Показать все рекомендации") { model.selectedSection = "Рекомендации" }.buttonStyle(.link)
                    }
                }
            }
            Text("Последняя проверка: \(model.snapshot.scannedAt.formatted(date: .abbreviated, time: .shortened)). Наличие расширения само по себе не доказывает, что устройство работает.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var healthCard: some View {
        HStack(alignment: .center, spacing: 18) {
            Image(systemName: healthIcon).font(.system(size: 30, weight: .medium)).foregroundStyle(healthColor)
                .frame(width: 56, height: 56).background(healthColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 5) {
                Text(healthTitle).font(.title3.weight(.semibold))
                Text(healthDescription).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(22).frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(healthColor.opacity(0.2)))
    }

    private var healthTitle: String {
        if model.isScanning { return "Идёт проверка" }
        switch model.snapshot.healthState {
        case .unknown: return "Проверка ещё не запускалась"
        case .noFindings: return "Замечаний в проверенных разделах нет"
        case .reviewRecommended: return "Есть пункты для проверки"
        case .needsAttention: return "Найдены проблемы, требующие внимания"
        }
    }

    private var healthDescription: String {
        if model.isScanning { return "Собираем системные сведения. Можно остановить проверку кнопкой «Отменить»." }
        switch model.snapshot.healthState {
        case .unknown: return "Нажмите «Проверить», чтобы собрать данные об этой системе."
        case .noFindings: return "Это не гарантирует работу каждого устройства. Проверка не меняет настройки и файлы."
        case .reviewRecommended: return "Откройте рекомендации, чтобы посмотреть факты и возможные причины."
        case .needsAttention: return "Откройте рекомендации: там указано, что именно найдено и где это проверить."
        }
    }

    private var healthColor: Color {
        switch model.snapshot.healthState {
        case .unknown: .secondary
        case .noFindings: .green
        case .reviewRecommended: .orange
        case .needsAttention: .red
        }
    }

    private var healthIcon: String {
        switch model.snapshot.healthState {
        case .unknown: "questionmark.circle"
        case .noFindings: "checkmark.circle"
        case .reviewRecommended: "exclamationmark.triangle"
        case .needsAttention: "xmark.octagon"
        }
    }

    private var actionableFindingCount: Int {
        model.snapshot.diagnostics.filter { $0.severity == .critical || $0.severity == .error || $0.severity == .warning }.count
    }

    private var kextList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Состояние «загружено» берётся из macOS. Оно не подтверждает, что функция устройства работает.")
                .font(.callout).foregroundStyle(.secondary)
            searchField(placeholder: "Найти расширение по названию или идентификатору")
            if model.filteredKexts.isEmpty { empty(model.snapshot.kexts.isEmpty ? "Расширения не найдены. Проверьте запуск сканирования и доступ к диску." : "По этому запросу ничего не найдено.") }
            ForEach(model.filteredKexts.prefix(250)) { item in
                card(item.name, icon: "puzzlepiece.extension") {
                    statusPill(item.loaded.map { $0 ? "Загружено" : "Не загружено" } ?? "Неизвестно", color: item.loaded == true ? .green : item.loaded == false ? .secondary : .orange)
                    valueRow("Версия", item.version ?? "Не указана")
                    valueRow("Источник", kextSourceLabel(item.source))
                    valueRow("Исполняемый файл", item.executableAvailable.map { $0 ? "На месте" : "Не найден" } ?? "Не указан")
                    valueRow("Подпись", item.signature ?? "Неизвестно")
                    DisclosureGroup("Технические сведения") {
                        valueRow("ID расширения", item.bundleIdentifier ?? "Не указан")
                        valueRow("Путь", item.path)
                    }
                }
            }
            if model.filteredKexts.count > 250 { Text("Показаны первые 250 результатов. Уточните поиск.").font(.caption).foregroundStyle(.secondary) }
            card("Расширения macOS", icon: "puzzlepiece.extension.fill") {
                Text("Это отдельный тип системных расширений. Их состояние показано отдельно от KEXT.").font(.callout).foregroundStyle(.secondary)
                if model.snapshot.systemExtensions.isEmpty {
                    Text("macOS не сообщила установленные System Extensions.").foregroundStyle(.secondary)
                }
                ForEach(model.snapshot.systemExtensions) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.bundleIdentifier ?? "Идентификатор недоступен").font(.subheadline.weight(.medium)).textSelection(.enabled)
                        HStack {
                            statusPill(systemExtensionStateLabel(item.status), color: systemExtensionColor(item.status))
                            if let version = item.version { Text("Версия \(version)").font(.caption).foregroundStyle(.secondary) }
                        }
                        DisclosureGroup("Технические сведения") { Text(item.rawLine).font(.caption.monospaced()).textSelection(.enabled) }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var serviceList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Остановленная служба часто запускается только по запросу. Ошибкой она считается только при найденном свидетельстве сбоя.")
                .font(.callout).foregroundStyle(.secondary)
            searchField(placeholder: "Найти службу по названию")
            if model.filteredServices.isEmpty { empty(model.snapshot.services.isEmpty ? "Службы не найдены. Запустите проверку." : "По этому запросу ничего не найдено.") }
            ForEach(model.filteredServices.prefix(250)) { service in
                card(service.identifier, icon: "gearshape.2") {
                    statusPill(serviceStateLabel(service.state), color: service.state.hasPrefix("Failed") || service.state.hasPrefix("Exited") ? .red : service.pid == nil ? .secondary : .green)
                    valueRow("Откуда получены данные", serviceSourceLabel(service.source))
                    if let pid = service.pid { valueRow("Процесс", "PID \(pid)") }
                    if let executable = service.executablePath { valueRow("Файл программы", executable) }
                    DisclosureGroup("Подробнее") {
                        if let plistPath = service.plistPath { valueRow("Файл настроек", plistPath) }
                        if !service.launchArguments.isEmpty { valueRow("Параметры запуска", service.launchArguments.joined(separator: " ")) }
                    }
                }
            }
            if model.filteredServices.count > 250 { Text("Показаны первые 250 результатов. Уточните поиск.").font(.caption).foregroundStyle(.secondary) }
        }
    }

    private var hardwareView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Здесь показано, что macOS обнаружила. AhCheck не заявляет об ускорении или работе устройства без соответствующих данных.")
                .font(.callout).foregroundStyle(.secondary)
            card("Графика и мониторы", icon: "display") {
                ForEach(Array(model.snapshot.hardware.graphics.enumerated()), id: \.offset) { _, item in valueRow("Видеокарта", item) }
                ForEach(Array(model.snapshot.hardware.displays.enumerated()), id: \.offset) { _, item in valueRow("Монитор", item) }
                if model.snapshot.hardware.graphics.isEmpty && model.snapshot.hardware.displays.isEmpty { Text("Данные о графике не получены.").foregroundStyle(.secondary) }
            }
            ForEach([("Wi-Fi", model.snapshot.hardware.wifi), ("Bluetooth", model.snapshot.hardware.bluetooth), ("Звук", model.snapshot.hardware.audio), ("USB", model.snapshot.hardware.usb)], id: \.0) { name, detail in
                card(name, icon: "antenna.radiowaves.left.and.right") {
                    if detail == "Not inspected" || detail == "No inventory data returned" { Text("Данные не получены.").foregroundStyle(.secondary) }
                    else if detail == "Inventory returned without readable device details" { Text("macOS не сообщила название устройства.").foregroundStyle(.secondary) }
                    else { Text(detail).font(.caption.monospaced()).textSelection(.enabled).lineLimit(8) }
                }
            }
        }
    }

    private var openCoreView: some View {
        VStack(alignment: .leading, spacing: 12) {
            card("Проверка EFI", icon: "externaldrive") {
                Text(model.snapshot.openCorePath ?? "Выберите смонтированный EFI-раздел, чтобы сверить файлы и config.plist.")
                    .foregroundStyle(.secondary).textSelection(.enabled)
                Text("Проверяются записи KEXT, порядок зависимостей, файлы ACPI и UEFI-драйверы. Ничего не исправляется автоматически.")
                    .font(.callout)
            }
            if model.snapshot.openCoreIssues.isEmpty {
                empty(model.snapshot.openCorePath == nil ? "EFI ещё не выбрана." : "В проверенных разделах несовпадений не найдено.")
            }
            ForEach(model.snapshot.openCoreIssues, id: \.self) { issue in card(issue, icon: "exclamationmark.triangle") { Text("Проверьте этот пункт в редакторе OpenCore перед изменением EFI.").foregroundStyle(.secondary) } }
        }
    }

    private var diagnosticsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Каждая рекомендация показывает, что именно обнаружено, почему это могло произойти и где искать подтверждение.")
                .font(.callout).foregroundStyle(.secondary)
            if model.snapshot.diagnostics.isEmpty { empty(model.snapshot.scanCompleted ? "Проверенные разделы без замечаний." : "Сначала запустите проверку.") }
            ForEach(model.snapshot.diagnostics) { finding in
                card(finding.title, icon: icon(for: finding.severity)) {
                    statusPill(severityLabel(finding.severity), color: findingColor(finding.severity))
                    Text(finding.explanation).font(.callout)
                    valueRow("Почему могло случиться", finding.possibleCause)
                    valueRow("Что можно сделать", finding.recommendation)
                    DisclosureGroup("Показать технические сведения") {
                        valueRow("Компонент", finding.component)
                        valueRow("Доказательство", finding.evidence)
                        valueRow("Уверенность", finding.confidence)
                        valueRow("Время", finding.date.formatted(date: .abbreviated, time: .shortened))
                    }
                }
            }
            ForEach(model.snapshot.scanErrors, id: \.self) { error in
                card("Часть данных недоступна", icon: "lock") { Text(error).font(.caption.monospaced()).textSelection(.enabled) }
            }
            if !model.snapshot.diagnostics.isEmpty {
                Text("AhCheck не применяет эти рекомендации к системе. Проверьте их перед любыми изменениями.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var backupView: some View {
        VStack(alignment: .leading, spacing: 14) {
            card("Резервная копия EFI", icon: "externaldrive.badge.timemachine") {
                Text("Перед любыми ручными изменениями OpenCore сохраните исходную EFI. AhCheck только создаёт проверенную копию и не меняет выбранный источник.")
                    .font(.callout)
                valueRow("Выбранная папка", model.selectedEFIRoot?.path ?? "EFI ещё не выбрана")
                if model.isBackingUp { ProgressView("Создаём и проверяем копию…") }
                if let result = model.backupResultMessage { Text(result).font(.callout).textSelection(.enabled).foregroundStyle(.green) }
                HStack {
                    Button("Выбрать EFI…") { model.chooseEFI() }.buttonStyle(.bordered)
                    Button { showBackupConfirmation = true } label: {
                        if model.isBackingUp { Label("Копируем…", systemImage: "hourglass") }
                        else { Label("Создать резервную копию…", systemImage: "doc.on.doc") }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.selectedEFIRoot == nil || model.isBackingUp)
                }
            }
            card("Журнал действий", icon: "list.bullet.rectangle") {
                Text("Результат резервного копирования записывается локально в ~/Library/Application Support/AhCheck/repair-operations.log. Журнал не отправляется.")
                    .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
    }

    private func searchField(placeholder: String) -> some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(placeholder, text: $model.searchQuery).textFieldStyle(.plain)
            if !model.searchQuery.isEmpty { Button { model.searchQuery = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary) }
        }
        .padding(11).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private func metric(_ title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.system(size: 30, weight: .semibold, design: .rounded))
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.06)))
    }

    private func card<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Label(title, systemImage: icon).font(.headline)
            content()
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.06)))
    }

    private func valueRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label).foregroundStyle(.secondary).frame(width: 155, alignment: .leading)
            Text(value).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.callout)
    }

    private func statusPill(_ title: String, color: Color) -> some View {
        Label(title, systemImage: "circle.fill").font(.caption.weight(.medium)).foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 6).background(color.opacity(0.10), in: Capsule())
    }

    private func findingRow(_ item: Diagnostic) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Circle().fill(findingColor(item.severity)).frame(width: 8, height: 8).padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.subheadline.weight(.medium))
                Text("\(severityLabel(item.severity)) · \(item.component)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).frame(maxWidth: .infinity, alignment: .leading).padding(22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(.secondary)
    }

    private func serviceStateLabel(_ state: String) -> String {
        if state.hasPrefix("Running") { return "Работает" }
        if state.hasPrefix("Stopped") { return "Остановлена, запуск по запросу" }
        if state.hasPrefix("Failed") { return "Не удалось запустить" }
        if state.hasPrefix("Exited") { return "Завершилась с ошибкой" }
        return state
    }

    private func kextSourceLabel(_ source: String) -> String {
        switch source { case "System": "Системная папка"; case "Library": "Папка дополнений"; case "EFI": "Папка OpenCore"; default: source }
    }

    private func serviceSourceLabel(_ source: String) -> String {
        switch source {
        case "System LaunchDaemon": "Системная фоновая служба"
        case "LaunchDaemon": "Фоновая служба"
        case "System LaunchAgent": "Системный агент"
        case "LaunchAgent": "Агент пользователя"
        case "User LaunchAgent": "Агент текущего пользователя"
        case "launchctl runtime": "Список служб macOS"
        default: source
        }
    }

    private func systemExtensionStateLabel(_ state: String) -> String {
        if state.localizedCaseInsensitiveContains("activated") && state.localizedCaseInsensitiveContains("enabled") { return "Включено" }
        if state.localizedCaseInsensitiveContains("waiting") { return "Ожидает действия или перезапуска" }
        if state.localizedCaseInsensitiveContains("terminated") { return "Остановлено" }
        return state
    }

    private func systemExtensionColor(_ state: String) -> Color {
        if state.localizedCaseInsensitiveContains("activated") && state.localizedCaseInsensitiveContains("enabled") { return .green }
        if state.localizedCaseInsensitiveContains("waiting") { return .orange }
        return .secondary
    }

    private func severityLabel(_ severity: Severity) -> String {
        switch severity { case .critical: "Критично"; case .error: "Ошибка"; case .warning: "Предупреждение"; case .info: "Информация"; case .success: "Готово" }
    }

    private func findingColor(_ severity: Severity) -> Color {
        switch severity { case .critical, .error: .red; case .warning: .orange; case .info: .blue; case .success: .green }
    }

    private func icon(for severity: Severity) -> String {
        switch severity { case .critical, .error: "exclamationmark.octagon"; case .warning: "exclamationmark.triangle"; case .info: "info.circle"; case .success: "checkmark.circle" }
    }

    private func icon(for section: String) -> String {
        switch section {
        case "Главная": "square.grid.2x2"
        case "Расширения": "puzzlepiece.extension"
        case "Службы": "gearshape.2"
        case "Оборудование": "cpu"
        case "OpenCore": "externaldrive"
        case "Резервная копия": "doc.on.doc"
        default: "list.bullet.clipboard"
        }
    }
}
