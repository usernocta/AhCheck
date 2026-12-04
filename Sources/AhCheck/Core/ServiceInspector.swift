import Foundation

struct ServiceInspector {
    private struct RuntimeState {
        let pid: Int?
        let exitCode: Int?
    }

    func scan() -> ServiceScanResult {
        let hostArchitecture = ProcessRunner.run("/usr/bin/uname", ["-m"]).0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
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
                    let fileName = url.lastPathComponent
                    diagnostics.append(Diagnostic(
                        title: "Не читаются настройки службы \(fileName)", severity: .error, component: "Services",
                        explanation: "Файл \(fileName) не удалось разобрать, поэтому macOS не может использовать его настройки для запуска службы.",
                        evidence: "\(url.path): \(error.localizedDescription)",
                        possibleCause: "Файл может быть повреждён, неполностью записан или иметь неподдерживаемый формат.",
                        recommendation: "Если это файл стороннего приложения, обновите или восстановите это приложение из официального источника. Не удаляйте системные plist вручную.", confidence: "High"
                    ))
                    continue
                }
                guard let plist = object as? [String: Any] else {
                    diagnostics.append(Diagnostic(
                        title: "Неподдерживаемая структура \(url.lastPathComponent)", severity: .warning, component: "Services",
                        explanation: "Файл \(url.lastPathComponent) прочитан, но внутри нет словаря настроек, который ожидает launchd. Эту службу AhCheck не смогла проверить.",
                        evidence: url.path,
                        possibleCause: "Файл мог быть заменён или вообще не предназначен для launchd.",
                        recommendation: "Проверьте, какому приложению принадлежит этот файл. Если это стороннее ПО, восстановите его из официального установщика.", confidence: "High"
                    ))
                    continue
                }
                let label = plist["Label"] as? String ?? url.deletingPathExtension().lastPathComponent
                let arguments = plist["ProgramArguments"] as? [String] ?? []
                let executable = plist["Program"] as? String ?? arguments.first
                let state = runtime[label]
                let executableMissing = executable.map { $0.hasPrefix("/") && !FileManager.default.fileExists(atPath: $0) } ?? false
                let arm64OnlyVariant = hostArchitecture == "x86_64"
                    && (label.localizedCaseInsensitiveContains("arm64") || executable?.localizedCaseInsensitiveContains("arm64") == true)
                let stateText: String
                if executableMissing && arm64OnlyVariant { stateText = "Not Applicable (Apple Silicon variant)" }
                else if executableMissing { stateText = "Failed (executable missing)" }
                else if let pid = state?.pid { stateText = "Running (PID \(pid))" }
                else if let code = state?.exitCode, code != 0 { stateText = "Exited (\(code))" }
                else { stateText = "Stopped / on-demand" }
                records[label] = ServiceRecord(identifier: label, pid: state?.pid, state: stateText, executablePath: executable, launchArguments: arguments, plistPath: url.path, source: source)

                if executableMissing, let executable {
                    if arm64OnlyVariant {
                        diagnostics.append(Diagnostic(
                            title: "Вариант службы «\(label)» предназначен для Apple Silicon", severity: .info, component: "Services",
                            explanation: "Этот Mac использует Intel, а служба явно помечена как вариант arm64. Её исполняемый файл \(executable) отсутствует, поэтому этот вариант службы не применяется к текущему процессору. Это не означает, что другая служба или оборудование неисправны.",
                            evidence: "Настройки службы: \(url.path)",
                            possibleCause: "В macOS могут оставаться варианты служб для разных архитектур; launchd plist может быть общим для нескольких конфигураций.",
                            recommendation: "Не пытайтесь запускать этот вариант на Intel и не удаляйте системный plist. AhCheck учитывает, что служба не относится к архитектуре этого Mac.", confidence: "High"
                        ))
                    } else {
                        diagnostics.append(Diagnostic(
                            title: "Не запускается служба «\(label)»", severity: .error, component: "Services",
                            explanation: "Для службы «\(label)» macOS настроена запускать программу \(executable), но такого файла сейчас нет. Поэтому именно эта фоновая служба не сможет стартовать.",
                            evidence: "Настройки службы: \(url.path)",
                            possibleCause: "Приложение могло быть удалено не полностью, перемещено или обновлено так, что путь в настройках устарел.",
                            recommendation: "Если приложение ещё нужно, восстановите или переустановите его с официального источника. Если уже удалили — используйте его штатный деинсталлятор, чтобы убрать оставшуюся службу. Не удаляйте системные файлы вручную.", confidence: "High"
                        ))
                    }
                } else if let exitCode = state?.exitCode, exitCode != 0 {
                    diagnostics.append(Diagnostic(
                        title: "Последний запуск «\(label)» завершился с ошибкой", severity: .warning, component: "Services",
                        explanation: "macOS сообщает, что последний запуск службы «\(label)» завершился с кодом \(exitCode). Это код последнего завершения, а не утверждение, что служба падает постоянно.",
                        evidence: "Служба: \(label); код завершения: \(exitCode); настройки: \(url.path)",
                        possibleCause: "Приложение могло завершиться из-за сбоя, отсутствующей зависимости или разовой ошибки.",
                        recommendation: "Если связанное приложение работает нормально, можно ничего не менять. Если проблема повторяется, обновите приложение и отправьте его разработчику название службы и код \(exitCode).", confidence: "High"
                    ))
                }
            }
        }

        // Runtime services without a visible plist can be system-managed or on-demand.
        // Preserve the launchctl evidence without claiming they failed.
        for (label, state) in runtime where records[label] == nil {
            let arm64OnlyVariant = hostArchitecture == "x86_64" && label.localizedCaseInsensitiveContains("arm64")
            let stateText: String
            if arm64OnlyVariant { stateText = "Not Applicable (Apple Silicon variant)" }
            else if let pid = state.pid { stateText = "Running (PID \(pid))" }
            else if let code = state.exitCode, code != 0 { stateText = "Exited (\(code))" }
            else { stateText = "Stopped / on-demand" }
            records[label] = ServiceRecord(identifier: label, pid: state.pid, state: stateText, executablePath: nil, launchArguments: [], plistPath: nil, source: "launchctl runtime")
            if let exitCode = state.exitCode, exitCode != 0 {
                if arm64OnlyVariant {
                    diagnostics.append(Diagnostic(
                        title: "Служба «\(label)» не применяется к Intel", severity: .info, component: "Services",
                        explanation: "Имя службы обозначает вариант arm64. Этот Mac использует Intel, поэтому сообщение о последнем завершении этого варианта не означает сбой нужной этому Mac службы.",
                        evidence: "Служба: \(label); последний код завершения: \(exitCode)",
                        possibleCause: "macOS может показывать варианты фоновых служб для архитектур, которые установлены вместе с системой, но не используются этим Mac.",
                        recommendation: "Не удаляйте системные службы. AhCheck не учитывает этот вариант Apple Silicon как проблему на Intel.", confidence: "High"
                    ))
                } else {
                    diagnostics.append(Diagnostic(
                        title: "Последний запуск «\(label)» завершился с ошибкой", severity: .warning, component: "Services",
                        explanation: "В списке launchd обнаружена служба «\(label)» без доступного plist, а её последний код завершения — \(exitCode). Источник настроек в доступных папках не найден.",
                        evidence: "Служба: \(label); код завершения: \(exitCode)",
                        possibleCause: "Служба может управляться macOS или приложением из недоступной папки; код может относиться к разовому завершению.",
                        recommendation: "Если связанное приложение не работает, откройте его и проверьте, повторяется ли проблема. Не пытайтесь удалять службу по одному коду завершения.", confidence: "Medium"
                    ))
                }
            }
        }
        return ServiceScanResult(services: records.values.sorted { $0.identifier.localizedCaseInsensitiveCompare($1.identifier) == .orderedAscending }, diagnostics: diagnostics)
    }
}
