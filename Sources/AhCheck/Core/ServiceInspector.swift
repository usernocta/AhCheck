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
            diagnostics.append(Diagnostic(title: "launchctl service list is unavailable", severity: .warning, component: "Services", explanation: "Runtime service state could not be queried.", evidence: "launchctl list exited with status \(status)", possibleCause: "The current process may not have access to the launchd domain.", recommendation: "Review the service plist inventory; runtime state remains unknown until launchctl is accessible.", confidence: "High"))
        }

        for (root, source) in roots where FileManager.default.fileExists(atPath: root.path) {
            guard let urls = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for url in urls where url.pathExtension == "plist" {
                let object: Any
                do {
                    object = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), options: [], format: nil)
                } catch {
                    diagnostics.append(Diagnostic(title: "Invalid launch service property list", severity: .error, component: "Services", explanation: "The launchd property list could not be parsed.", evidence: "\(url.path): \(error.localizedDescription)", possibleCause: "The plist may be damaged or may not use a valid property list format.", recommendation: "Inspect the file with plutil -lint and restore it from its trusted source if needed.", confidence: "High"))
                    continue
                }
                guard let plist = object as? [String: Any] else {
                    diagnostics.append(Diagnostic(title: "Unexpected launch service structure", severity: .warning, component: "Services", explanation: "The launchd property list root is not a dictionary.", evidence: url.path, possibleCause: "The file may not be a launchd plist.", recommendation: "Verify the file contents and launchd format.", confidence: "High"))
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
                    diagnostics.append(Diagnostic(title: "Launch service executable is missing", severity: .error, component: "Services", explanation: "The executable declared by this launchd plist does not exist.", evidence: "\(label): \(executable) (\(url.path))", possibleCause: "The service may be partially uninstalled or its path may be outdated.", recommendation: "Verify the plist and application package before reinstalling or changing files.", confidence: "High"))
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
