import Foundation

struct ServiceInspector {
    private struct RuntimeState {
        let pid: Int?
        let exitCode: Int?
    }

    func scan() -> ServiceScanResult {
        let (text, status) = ProcessRunner.run("/bin/launchctl", ["list"])
        var runtime: [String: RuntimeState] = [:]
        if status == 0 {
            for line in text.split(separator: "\n").dropFirst() {
                let columns = line.split(whereSeparator: { $0 == "\t" || $0 == " " }).map(String.init)
                guard columns.count >= 3 else { continue }
                runtime[columns[2]] = RuntimeState(pid: Int(columns[0]), exitCode: Int(columns[1]))
            }
        }

        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots: [(URL, String)] = [
            (URL(fileURLWithPath: "/System/Library/LaunchDaemons"), "System LaunchDaemon"),
            (URL(fileURLWithPath: "/Library/LaunchDaemons"), "LaunchDaemon"),
            (URL(fileURLWithPath: "/System/Library/LaunchAgents"), "System LaunchAgent"),
            (URL(fileURLWithPath: "/Library/LaunchAgents"), "LaunchAgent"),
            (home.appendingPathComponent("Library/LaunchAgents"), "User LaunchAgent")
        ]
        var records: [String: ServiceRecord] = [:]
        var diagnostics: [Diagnostic] = []
        if status != 0 {
            diagnostics.append(Diagnostic(title: "Не удалось получить состояние служб macOS", severity: .warning, component: "Services", explanation: "Не удалось запросить список работающих служб.", evidence: "Команда launchctl list завершилась с кодом \(status)", possibleCause: "У процесса может не быть доступа к нужному домену launchd.", recommendation: "Состояние служб останется неизвестным; можно проверить сами файлы настроек.", confidence: "High"))
        }

        for (root, source) in roots where FileManager.default.fileExists(atPath: root.path) {
            if Task.isCancelled { break }
            guard let urls = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for url in urls where url.pathExtension == "plist" {
                if Task.isCancelled { break }
                let object: Any
                do {
                    object = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), options: [], format: nil)
                } catch {
                    diagnostics.append(Diagnostic(title: "Не удалось прочитать файл настроек службы", severity: .error, component: "Services", explanation: "macOS не смогла прочитать plist-файл launchd.", evidence: "\(url.path): \(error.localizedDescription)", possibleCause: "Файл мог повредиться или сохранён в неподдерживаемом формате.", recommendation: "Проверьте файл командой plutil -lint и при необходимости восстановите его из доверенного источника.", confidence: "High"))
                    continue
                }
                guard let plist = object as? [String: Any] else {
                    diagnostics.append(Diagnostic(title: "Необычная структура файла службы", severity: .warning, component: "Services", explanation: "Корневой объект plist не является словарём, как ожидает launchd.", evidence: url.path, possibleCause: "Возможно, этот файл не предназначен для launchd.", recommendation: "Проверьте содержимое файла и его формат.", confidence: "High"))
                    continue
                }
                let label = plist["Label"] as? String ?? url.deletingPathExtension().lastPathComponent
                let arguments = plist["ProgramArguments"] as? [String] ?? []
                let executable = plist["Program"] as? String ?? arguments.first
                let state = runtime[label]
                let executableMissing = executable.map { $0.hasPrefix("/") && !FileManager.default.fileExists(atPath: $0) } ?? false
                let stateText: String
                if executableMissing { stateText = "Failed (executable missing)" }
                else if let pid = state?.pid { stateText = "Running (PID \(pid))" }
                else if let code = state?.exitCode, code != 0 { stateText = "Exited (\(code))" }
                else { stateText = "Stopped / on-demand" }
                records[label] = ServiceRecord(identifier: label, pid: state?.pid, state: stateText, executablePath: executable, launchArguments: arguments, plistPath: url.path, source: source)

                if executableMissing, let executable {
                    diagnostics.append(Diagnostic(title: "Не найдена программа для службы", severity: .error, component: "Services", explanation: "Программа, указанная в файле настроек launchd, отсутствует по этому пути.", evidence: "\(label): \(executable) (\(url.path))", possibleCause: "Программа могла быть удалена не полностью или путь в настройках устарел.", recommendation: "Проверьте приложение и его plist перед переустановкой или изменением файлов.", confidence: "High"))
                }
            }
        }

        // Runtime services without a visible plist can be system-managed or on-demand.
        // Preserve the launchctl evidence without claiming they failed.
        for (label, state) in runtime where records[label] == nil {
            let stateText: String
            if let pid = state.pid { stateText = "Running (PID \(pid))" }
            else if let code = state.exitCode, code != 0 { stateText = "Exited (\(code))" }
            else { stateText = "Stopped / on-demand" }
            records[label] = ServiceRecord(identifier: label, pid: state.pid, state: stateText, executablePath: nil, launchArguments: [], plistPath: nil, source: "launchctl runtime")
        }
        return ServiceScanResult(services: records.values.sorted { $0.identifier.localizedCaseInsensitiveCompare($1.identifier) == .orderedAscending }, diagnostics: diagnostics)
    }
}
