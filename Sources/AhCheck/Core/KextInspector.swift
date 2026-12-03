import Foundation

struct KextInspector {
    func scan(extraRoots: [URL] = []) -> ([KextRecord], [String]) {
        let roots = [URL(fileURLWithPath: "/Library/Extensions"), URL(fileURLWithPath: "/System/Library/Extensions")] + extraRoots
        let (loadedOutput, loadedExitCode) = ProcessRunner.run("/usr/bin/kmutil", ["showloaded", "--list-only"])
        let loadedText: String? = loadedExitCode == 0 && !loadedOutput.isEmpty ? loadedOutput : nil
        var records: [KextRecord] = []
        var errors: [String] = []
        for root in roots {
            guard FileManager.default.fileExists(atPath: root.path) else { continue }
            do {
                let entries = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
                for bundle in entries where bundle.pathExtension == "kext" {
                    if Task.isCancelled { return (records.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }, errors) }
                    let infoURL = bundle.appendingPathComponent("Contents/Info.plist")
                    guard let info = NSDictionary(contentsOf: infoURL) as? [String: Any] else {
                        errors.append("Could not read Info.plist: \(bundle.path)")
                        continue
                    }
                    let identifier = info["CFBundleIdentifier"] as? String
                    let executableName = info["CFBundleExecutable"] as? String
                    let executableURL = executableName.map { bundle.appendingPathComponent("Contents/MacOS/\($0)") }
                    let loadedState: Bool? = loadedText.map { output in
                        let evidence = [identifier, bundle.deletingPathExtension().lastPathComponent].compactMap { $0 }
                        return evidence.contains { output.range(of: "(?<![A-Za-z0-9._-])\(NSRegularExpression.escapedPattern(for: $0))(?![A-Za-z0-9._-])", options: .regularExpression) != nil }
                    }
                    let source = root.path.contains("System/Library") ? "System" : root.path.contains("EFI") ? "EFI" : "Library"
                    let signature = ProcessRunner.run("/usr/bin/codesign", ["-dv", "--verbose=2", bundle.path]).0
                    records.append(KextRecord(
                        name: bundle.deletingPathExtension().lastPathComponent,
                        bundleIdentifier: identifier,
                        version: info["CFBundleVersion"] as? String ?? info["CFBundleShortVersionString"] as? String,
                        path: bundle.path,
                        executableAvailable: executableURL.map { FileManager.default.fileExists(atPath: $0.path) },
                        loaded: loadedState,
                        source: source,
                        architecture: nil,
                        signature: signature.contains("Authority=") ? "Signed" : (signature.isEmpty ? "Unknown" : "Unsigned or ad-hoc")
                    ))
                }
            } catch { errors.append("\(root.path): \(error.localizedDescription)") }
        }
        return (records.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }, errors)
    }
}
