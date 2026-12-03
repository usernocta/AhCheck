import Foundation

enum ReportExporter {
    static func text(_ s: ScanSnapshot, redact: Bool = false) -> String {
        var lines = ["AhCheck Diagnostic Report", "Generated: \(s.scannedAt)", "macOS: \(s.hardware.macOS)", "Model: \(s.hardware.model)", "CPU: \(s.hardware.chip) · \(s.hardware.cpuCores) logical cores", "", "KERNEL EXTENSIONS (\(s.kexts.count))"]
        lines += s.kexts.map { "\($0.name) | \($0.bundleIdentifier ?? "unknown id") | \($0.loaded.map { $0 ? "Loaded" : "Not loaded" } ?? "Unknown") | \($0.path)" }
        lines += ["", "SYSTEM EXTENSIONS (\(s.systemExtensions.count))"] + s.systemExtensions.map { "\($0.bundleIdentifier ?? "unknown id") | \($0.version ?? "unknown version") | \($0.status)" }
        lines += ["", "SERVICES (\(s.services.count))"] + s.services.map { "\($0.identifier) | \($0.state) | PID \($0.pid.map(String.init) ?? "—")" }
        lines += ["", "HARDWARE", "Computer: \(s.hardware.computerName)", "Model: \(s.hardware.model)", "Processor: \(s.hardware.chip)", "Memory: \(s.hardware.memory)", "macOS: \(s.hardware.macOS)"]
        lines += s.hardware.graphics.map { "GPU: \($0)" }
        lines += s.hardware.displays.map { "Display: \($0)" }
        lines += ["Wi-Fi: \(s.hardware.wifi)", "Bluetooth: \(s.hardware.bluetooth)", "Audio: \(s.hardware.audio)", "USB: \(s.hardware.usb)"]
        lines += ["", "OPENCORE"] + s.openCoreIssues + ["", "DIAGNOSTICS"] + s.diagnostics.map { "[\($0.severity.rawValue)] \($0.title) — \($0.explanation) Evidence: \($0.evidence) Fix: \($0.recommendation)" }
        let report = lines.joined(separator: "\n")
        return redact ? redactText(report) : report
    }
    static func html(_ snapshot: ScanSnapshot, redact: Bool = false) -> String {
        let report = text(snapshot, redact: redact).replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        return "<!doctype html><meta charset=\"utf-8\"><title>AhCheck Report</title><style>body{font:14px -apple-system,BlinkMacSystemFont,sans-serif;max-width:1000px;margin:48px auto;color:#222}pre{white-space:pre-wrap;line-height:1.55}</style><h1>AhCheck Diagnostic Report</h1><pre>\(report)</pre>"
    }

    static func redactText(_ value: String) -> String {
        var result = value
        let patterns = [
            "(?i)\\b(?:[0-9a-f]{2}:){5}[0-9a-f]{2}\\b",
            "(?i)\\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\b",
            "(?im)(serial(?: number)?\\s*[:=]\\s*)[^\\s,;|]+"
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(result.startIndex..., in: result)
            if pattern.contains("serial") {
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "$1<redacted>")
            } else {
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "<redacted>")
            }
        }
        return result
    }

    static func redactJSON(_ value: Any) -> Any {
        if let dictionary = value as? [String: Any] {
            return dictionary.reduce(into: [String: Any]()) { result, pair in
                let key = pair.key.lowercased()
                if key.contains("serial") || key.contains("uuid") || key.contains("mac address") || key == "mac" {
                    result[pair.key] = "<redacted>"
                } else {
                    result[pair.key] = redactJSON(pair.value)
                }
            }
        }
        if let array = value as? [Any] { return array.map(redactJSON) }
        if let string = value as? String { return redactText(string) }
        return value
    }
}
