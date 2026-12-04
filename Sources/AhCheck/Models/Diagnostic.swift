import Foundation

enum Severity: String, Codable, CaseIterable {
    case critical = "CRITICAL", error = "ERROR", warning = "WARNING", info = "INFO", success = "SUCCESS"
}

enum FindingStatus: String, Codable {
    case operational = "Operational", warning = "Warning", failed = "Failed"
    case notLoaded = "Not Loaded", unknown = "Unknown", notApplicable = "Not Applicable"
}

enum SystemHealthState: String, Codable {
    case needsAttention = "Needs attention"
    case reviewRecommended = "Review recommended"
    case noFindings = "No findings in completed checks"
    case unknown = "Not scanned"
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
    let executableAvailable: Bool?
    let loaded: Bool?
    let source: String
    let architecture: String?
    let signature: String?
}

struct SystemExtensionRecord: Identifiable, Codable {
    var id: String { bundleIdentifier ?? rawLine }
    let bundleIdentifier: String?
    let version: String?
    let status: String
    let rawLine: String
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
    var cpuArchitecture: String = "Unknown"
    var graphics: [String] = []
    var displays: [String] = []
    var wifi: String = "Not inspected"
    var bluetooth: String = "Not inspected"
    var audio: String = "Not inspected"
    var usb: String = "Not inspected"
}

struct ScanSnapshot: Codable {
    var scannedAt = Date()
    var scanCompleted = false
    var kexts: [KextRecord] = []
    var systemExtensions: [SystemExtensionRecord] = []
    var services: [ServiceRecord] = []
    var diagnostics: [Diagnostic] = []
    var hardware = HardwareSummary()
    var openCorePath: String?
    var openCoreIssues: [String] = []
    var loadedKextCount: Int { kexts.filter { $0.loaded == true }.count }
    var failedServiceCount: Int { services.filter { $0.state.hasPrefix("Exited (") || $0.state.hasPrefix("Failed (") }.count }
    var healthState: SystemHealthState {
        guard scanCompleted else { return .unknown }
        if diagnostics.contains(where: { $0.severity == .critical || $0.severity == .error }) { return .needsAttention }
        if diagnostics.contains(where: { $0.severity == .warning }) { return .reviewRecommended }
        return .noFindings
    }
}
