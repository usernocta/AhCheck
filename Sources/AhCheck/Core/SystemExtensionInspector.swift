import Foundation

struct SystemExtensionScanResult {
    let extensions: [SystemExtensionRecord]
    let diagnostics: [Diagnostic]
}

struct SystemExtensionInspector {
    func scan() -> SystemExtensionScanResult {
        let (output, status) = ProcessRunner.run("/usr/bin/systemextensionsctl", ["list"])
        guard status == 0 else {
            let diagnostic = Diagnostic(title: "Не удалось получить список расширений macOS", severity: .info, component: "System Extensions", explanation: "Система не вернула список System Extensions.", evidence: "systemextensionsctl list завершилась с кодом \(status)", possibleCause: "Утилита может быть недоступна на этой версии macOS или в текущем окружении.", recommendation: "Используйте остальные результаты проверки; отсутствие списка не означает, что расширения сломаны.", confidence: "High")
            return SystemExtensionScanResult(extensions: [], diagnostics: [diagnostic])
        }
        return SystemExtensionScanResult(extensions: Self.parse(output: output), diagnostics: [])
    }

    static func parse(output: String) -> [SystemExtensionRecord] {
        output.split(separator: "\n").compactMap { substring in
            let line = String(substring).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let open = line.lastIndex(of: "["), let close = line[open...].firstIndex(of: "]"), open < close else { return nil }
            let status = String(line[line.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
            let tokens = line[..<open].split(whereSeparator: \.isWhitespace).map(String.init)
            let bundleIdentifier = tokens.first(where: { token in
                token.contains(".") && token.split(separator: ".").count >= 2 && !token.hasPrefix("com.apple.system_extension.")
            })
            let version = tokens.first(where: { $0.first == "(" && $0.last == ")" }).map { String($0.dropFirst().dropLast()) }
            return SystemExtensionRecord(bundleIdentifier: bundleIdentifier, version: version, status: status, rawLine: line)
        }
    }
}
