import AppKit
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published var snapshot = ScanSnapshot()
    @Published var isScanning = false
    @Published var selectedSection = "Overview"
    @Published var redactSensitiveInfo = true

    func scan(efi: URL? = nil) {
        guard !isScanning else { return }
        isScanning = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let kextResult = KextInspector().scan(extraRoots: efi.map { [$0.appendingPathComponent("EFI/OC/Kexts")] } ?? [])
            var result = ScanSnapshot()
            result.kexts = kextResult.0
            result.scanErrors += kextResult.1
            let serviceResult = ServiceInspector().scan()
            result.services = serviceResult.services
            result.diagnostics += serviceResult.diagnostics
            result.hardware = HardwareInspector().scan()
            if let efi {
                let oc = OpenCoreInspector().inspect(root: efi)
                result.openCorePath = oc.0
                result.openCoreIssues = oc.1
                result.diagnostics += oc.2
            }
            if result.kexts.isEmpty {
                result.diagnostics.append(Diagnostic(title: "No kernel extensions were enumerated", severity: .info, component: "KEXTs", explanation: "No bundles were found in the accessible extension locations.", evidence: "/Library/Extensions and /System/Library/Extensions", possibleCause: "The scan ran in a restricted environment or the system returned no entries.", recommendation: "Check Full Disk Access if expected data is missing.", confidence: "Medium"))
            }
            if !result.scanErrors.isEmpty {
                result.diagnostics += result.scanErrors.map { Diagnostic(title: "Some extension data could not be read", severity: .warning, component: "KEXTs", explanation: "At least one extension bundle could not be inspected.", evidence: $0, possibleCause: "Permissions or an incomplete bundle.", recommendation: "Review access permissions and the bundle contents.", confidence: "High") }
            }
            await MainActor.run {
                self?.snapshot = result
                self?.isScanning = false
            }
        }
    }

    func chooseEFI() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Inspect EFI"
        if panel.runModal() == .OK, let url = panel.url { scan(efi: url) }
    }

    func exportReport(format: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "AhCheck-Report.\(format)"
        panel.allowedContentTypes = format == "json" ? [.json] : [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text: String
        if format == "json", let data = try? JSONEncoder.pretty.encode(snapshot),
           let object = try? JSONSerialization.jsonObject(with: data),
           let output = try? JSONSerialization.data(withJSONObject: redactSensitiveInfo ? ReportExporter.redactJSON(object) : object, options: [.prettyPrinted, .sortedKeys]),
           let string = String(data: output, encoding: .utf8) { text = string }
        else if format == "html" { text = ReportExporter.html(snapshot, redact: redactSensitiveInfo) }
        else { text = ReportExporter.text(snapshot, redact: redactSensitiveInfo) }
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; e.dateEncodingStrategy = .iso8601; return e }
}
