Warning: truncated output (original token count: 8041)
Total output lines: 495

import SwiftUI

struct MainView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showBackupConfirmation = false
    private let sections = ["Главная", "Расширения", "Службы", "Оборудование", "OpenCore", "Рекомендации", "Резервная копия", "Помощь"]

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
        case "Рекомендации": diagnosticsView
        case "Резервная копия": backupView
        case "Помощь": helpView
        default: overview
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
        case .needsAttention: return "Найдены проблемы, требующие …3041 tokens truncated…любыми ручными изменениями OpenCore сохраните исходную EFI. AhCheck только создаёт проверенную копию и не меняет выбранный источник.")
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

    private var helpView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Полезные страницы для проверки совместимости и поиска помощи. Перед публикацией отчёта скройте серийные номера, UUID, MAC-адреса и содержимое личной EFI.")
                .font(.callout).foregroundStyle(.secondary)
            card("NullMoth на GitHub", icon: "chevron.left.forwardslash.chevron.right") {
                Text("Исходный код и проекты NullMoth.").font(.callout).foregroundStyle(.secondary)
                Link(destination: URL(string: "https://github.com/nullmoth")!) {
                    Label("Открыть GitHub NullMoth", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.link)
            }
            card("Сообщество r/hackintosh", icon: "person.3") {
                Text("Обсуждения установки macOS на неподдерживаемое оборудование и совместимости компонентов.")
                    .font(.callout).foregroundStyle(.secondary)
                Link(destination: URL(string: "https://www.reddit.com/r/hackintosh/")!) {
                    Label("Открыть Reddit r/hackintosh", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.link)
            }
            card("Проект AhCheck", icon: "waveform.path.ecg") {
                Text("Исходный код приложения, список изменений и место для сообщений об ошибках.")
                    .font(.callout).foregroundStyle(.secondary)
                Link(destination: URL(string: "https://github.com/usernocta/AhCheck")!) {
                    Label("Открыть GitHub AhCheck", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.link)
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
        case "Помощь": "questionmark.circle"
        default: "list.bullet.clipboard"
        }
    }
}
