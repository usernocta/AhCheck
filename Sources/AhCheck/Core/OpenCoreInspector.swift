import Foundation

struct OpenCoreInspector {
    func inspect(root: URL) -> (String?, [String], [Diagnostic]) {
        let oc = root.lastPathComponent == "OC" ? root : root.appendingPathComponent("EFI/OC")
        let config = oc.appendingPathComponent("config.plist")
        guard FileManager.default.fileExists(atPath: config.path) else {
            return (oc.path, ["EFI/OC/config.plist was not found at \(config.path)"], [Diagnostic(title: "OpenCore config missing", severity: .error, component: "OpenCore", explanation: "The selected location does not contain EFI/OC/config.plist.", evidence: config.path, possibleCause: "The EFI root may not have been selected or OpenCore may not be installed there.", recommendation: "Select the mounted EFI volume or its EFI directory.", confidence: "High")])
        }
        do {
            let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: config), options: [], format: nil)
            guard let rootDict = plist as? [String: Any], let kernel = rootDict["Kernel"] as? [String: Any], let add = kernel["Add"] as? [[String: Any]] else {
                return (oc.path, ["Kernel -> Add has an invalid or unexpected plist structure."], [])
            }
            let configured = Set(add.compactMap { $0["BundlePath"] as? String })
            let kextFolder = oc.appendingPathComponent("Kexts")
            let files = (try? FileManager.default.contentsOfDirectory(at: kextFolder, includingPropertiesForKeys: nil)) ?? []
            let present = Set(files.filter { $0.pathExtension == "kext" }.map(\.lastPathComponent))
            let missingEntries = configured.filter { !FileManager.default.fileExists(atPath: kextFolder.appendingPathComponent($0).path) }
            let unreferenced = present.subtracting(configured)
            var issues = missingEntries.sorted().map { "Config references missing KEXT: \($0)" }
            issues += unreferenced.sorted().map { "KEXT file is present but has no Kernel -> Add entry: \($0)" }
            let diagnostics = issues.map { issue in Diagnostic(title: issue, severity: .warning, component: "OpenCore", explanation: "The files in the selected EFI do not match Kernel -> Add entries.", evidence: issue, possibleCause: "EFI files and config.plist may have been updated separately.", recommendation: "Review the entry and its dependencies in ProperTree or OpenCore Auxiliary Tools before changing the EFI.", confidence: "High") }
            return (oc.path, issues, diagnostics)
        } catch {
            return (oc.path, ["Invalid config.plist: \(error.localizedDescription)"], [])
        }
    }
}
