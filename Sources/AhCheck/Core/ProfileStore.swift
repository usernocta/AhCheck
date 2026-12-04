import CryptoKit
import Foundation

struct SavedSystemProfile: Codable {
    let schemaVersion: Int
    let signature: [String: String]
    let snapshot: ScanSnapshot
}

enum ProfileStore {
    static var profileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AhCheck", isDirectory: true)
            .appendingPathComponent("system-profile.json")
    }

    static func load() -> SavedSystemProfile? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: profileURL),
              let profile = try? decoder.decode(SavedSystemProfile.self, from: data),
              profile.schemaVersion == 3,
              profile.snapshot.scanCompleted else { return nil }
        return profile
    }

    static func save(snapshot: ScanSnapshot, signature: [String: String]) throws {
        let directory = profileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let profile = SavedSystemProfile(schemaVersion: 3, signature: signature, snapshot: snapshot)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(profile).write(to: profileURL, options: .atomic)
    }
}

enum ConfigurationFingerprint {
    /// Stores hashes of machine categories, never raw inventory data.
    static func make(efiRoot: URL? = nil, hardware: HardwareSummary? = nil) -> [String: String] {
        var components: [String: String] = [:]
        let machineFacts = [
            ProcessRunner.run("/usr/bin/uname", ["-m"]).0.trimmingCharacters(in: .whitespacesAndNewlines),
            ProcessRunner.run("/usr/sbin/sysctl", ["-n", "hw.model"]).0.trimmingCharacters(in: .whitespacesAndNewlines),
            ProcessInfo.processInfo.operatingSystemVersionString,
            ProcessRunner.run("/usr/bin/sw_vers", ["-buildVersion"]).0.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        components["machine"] = hash(machineFacts)
        components["loadedKexts"] = hash([normalizedCommandOutput(ProcessRunner.run("/usr/bin/kmutil", ["showloaded", "--list-only"]).0)])
        components["systemExtensions"] = hash([normalizedCommandOutput(ProcessRunner.run("/usr/bin/systemextensionsctl", ["list"]).0)])

        let hardware = hardware ?? HardwareInspector().scan()
        components["hardware.model"] = hash([hardware.model, hardware.chip, hardware.cpuArchitecture, String(hardware.cpuCores), hardware.memory, hardware.macOS])
        components["hardware.graphics"] = hash(hardware.graphics.sorted())
        components["hardware.displays"] = hash(hardware.displays.sorted())
        components["hardware.wifi"] = hash([hardware.wifi])
        components["hardware.bluetooth"] = hash([hardware.bluetooth])
        components["hardware.audio"] = hash([hardware.audio])
        components["hardware.usb"] = hash([hardware.usb])

        let roots: [(String, URL, String)] = [
            ("libraryKexts", URL(fileURLWithPath: "/Library/Extensions"), "kext"),
            ("systemKexts", URL(fileURLWithPath: "/System/Library/Extensions"), "kext"),
            ("libraryLaunchAgents", URL(fileURLWithPath: "/Library/LaunchAgents"), "plist"),
            ("libraryLaunchDaemons", URL(fileURLWithPath: "/Library/LaunchDaemons"), "plist"),
            ("systemLaunchAgents", URL(fileURLWithPath: "/System/Library/LaunchAgents"), "plist"),
            ("systemLaunchDaemons", URL(fileURLWithPath: "/System/Library/LaunchDaemons"), "plist"),
            ("userLaunchAgents", FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents"), "plist")
        ]
        for (name, root, ext) in roots {
            components[name] = hash(directoryFacts(root, extensionOnly: ext))
        }

        if let efiRoot {
            let openCoreDirectory = OpenCoreInspector().directory(for: efiRoot)
            let efiDirectory = openCoreDirectory.appendingPathComponent("Kexts")
            var efiFacts = ["root:\(efiRoot.standardizedFileURL.path)"]
            efiFacts.append(contentsOf: directoryFacts(efiDirectory, extensionOnly: "kext"))
            efiFacts.append(fileFact(openCoreDirectory.appendingPathComponent("config.plist")))
            components["efi"] = hash(efiFacts)
        }
        return components
    }

    static func fingerprint(_ components: [String: String]) -> String {
        hash(components.keys.sorted().map { "\($0)=\(components[$0] ?? "")" })
    }

    static func changedComponents(from old: [String: String], to new: [String: String]) -> [String] {
        Set(old.keys).union(new.keys).filter { old[$0] != new[$0] }.sorted()
    }

    private static func hash(_ values: [String]) -> String {
        let bytes = Data(values.sorted().joined(separator: "\n").utf8)
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private static func normalizedCommandOutput(_ output: String) -> String {
        output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .sorted()
            .joined(separator: "\n")
    }

    private static func directoryFacts(_ root: URL, extensionOnly: String) -> [String] {
        guard let entries = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return ["root:\(root.path):unavailable"]
        }
        let matching = entries.filter { $0.pathExtension == extensionOnly }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var facts = ["root:\(root.path):\(matching.count)"]
        for entry in matching {
            facts.append(fileFact(entry))
            if extensionOnly == "kext" {
                let infoURL = entry.appendingPathComponent("Contents/Info.plist")
                facts.append(fileFact(infoURL))
                if let info = NSDictionary(contentsOf: infoURL), let executable = info["CFBundleExecutable"] as? String {
                    facts.append(fileFact(entry.appendingPathComponent("Contents/MacOS").appendingPathComponent(executable)))
                }
            }
        }
        return facts
    }

    private static func fileFact(_ url: URL) -> String {
        guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isDirectoryKey]) else {
            return "file:\(url.path):missing"
        }
        let modified = values.contentModificationDate?.timeIntervalSince1970 ?? 0
        return "file:\(url.path):\(values.fileSize ?? 0):\(modified):\(values.isDirectory == true)"
    }
}
