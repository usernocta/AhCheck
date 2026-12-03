import Foundation

enum Severity: String, Codable, CaseIterable {
    case critical = "CRITICAL", error = "ERROR", warning = "WARNING", info = "INFO", success = "SUCCESS"
}

enum FindingStatus: String, Codable {
    case operational = "Operational", warning = "Warning", failed = "Failed"
    case notLoaded = "Not Loaded", unknown = "Unknown", notApplicable = "Not Applicable"
}

struct Diagnostic: Identifiable, Codable {
    var id = UUID()
    let title: String
    let severity: Severity
    let component: String
    let explanation: String
    let evidence: String
    let possibleCause: String
    let recommendation: String
    let confidence: String
    var date = Date()
}

struct KextRecord: Identifiable, Codable {
    var id: String { bundleIdentifier ?? path }
    let name: String
    let bundleIdentifier: String?
    let version: String?
    let path: String
    let executableAvailable: Bool
    let loaded: Bool?
    let source: String
    let architecture: String?
    let signature: String?
}

struct ServiceRecord: Identifiable, Codable {
    var id: String { identifier }
    let identifier: String
    let pid: Int?
    let state: String
    let executablePath: String?
    let launchArguments: [String]
    let plistPath: String?
    let source: String
}

struct ServiceScanResult {
    let services: [ServiceRecord]
    let diagnostics: [Diagnostic]
}

struct HardwareSummary: Codable {
    var computerName: String = "Unknown"
    var model: String = "Unknown"
    var chip: String = "Unknown"
    var memory: String = "Unknown"
    var macOS: String = ProcessInfo.processInfo.operatingSystemVersionString
    var cpuCores: Int = ProcessInfo.processInfo.processorCount
    var graphics: [String] = []
    var displays: [String] = []
    var wifi: String = "Not inspected"
    var bluetooth: String = "Not inspected"
    var audio: String = "Not inspected"
    var usb: String = "Not inspected"
}

struct ScanSnapshot: Codable {
    var scannedAt = Date()
    var kexts: [KextRecord] = []
    var services: [ServiceRecord] = []
    var diagnostics: [Diagnostic] = []
    var hardware = HardwareSummary()
    var openCorePath: String?
    var openCoreIssues: [String] = []
    var scanErrors: [String] = []

    var loadedKextCount: Int { kexts.filter { $0.loaded == true }.count }
    var failedServiceCount: Int { services.filter { $0.state.hasPrefix("Exited (") || $0.state.hasPrefix("Failed (") }.count }
    var healthScore: Int? {
        guard !diagnostics.isEmpty else { return nil }
        let weights = diagnostics.reduce(0) { partial, item in
            partial + (item.severity == .critical ? 10 : item.severity == .error ? 5 : item.severity == .warning ? 2 : 0)
        }
        return max(0, 100 - weights)
    }
}
