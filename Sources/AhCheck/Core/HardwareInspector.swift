import Foundation

struct HardwareInspector {
    func scan() -> HardwareSummary {
        var result = HardwareSummary()
        result.cpuCores = ProcessInfo.processInfo.processorCount
        result.cpuArchitecture = ProcessRunner.run("/usr/bin/uname", ["-m"]).0.trimmingCharacters(in: .whitespacesAndNewlines)
        let hardware = profiler("SPHardwareDataType")["SPHardwareDataType"] as? [[String: Any]] ?? []
        let system = hardware.first ?? [:]
        let systemModel = ProcessRunner.run("/usr/sbin/sysctl", ["-n", "hw.model"]).0.trimmingCharacters(in: .whitespacesAndNewlines)
        result.model = firstKnown(system["machine_name"], system["machine_model"], systemModel)
        result.chip = firstKnown(system["chip_type"], system["cpu_type"], system["processor_name"])
        result.memory = system["physical_memory"] as? String ?? "Unknown"
        result.computerName = Host.current().localizedName ?? "Unknown"
        if Task.isCancelled { return result }

        let displays = profiler("SPDisplaysDataType")
        result.graphics = (displays["SPDisplaysDataType"] as? [[String: Any]] ?? []).compactMap { $0["sppci_model"] as? String }
        result.displays = (displays["SPDisplaysDataType"] as? [[String: Any]] ?? []).flatMap { item in
            (item["spdisplays_ndrvs"] as? [[String: Any]] ?? []).compactMap { display in
                guard let name = display["_name"] as? String else { return nil }
                let resolution = display["spdisplays_resolution"] as? String ?? "resolution unknown"
                let metal = display["spdisplays_metal"] as? String ?? "Metal status unknown"
                return "\(name) · \(resolution) · \(metal)"
            }
        }
        if Task.isCancelled { return result }
        result.wifi = deviceSummary("SPAirPortDataType")
        if Task.isCancelled { return result }
        result.bluetooth = deviceSummary("SPBluetoothDataType")
        if Task.isCancelled { return result }
        result.audio = deviceSummary("SPAudioDataType")
        if Task.isCancelled { return result }
        result.usb = deviceSummary("SPUSBDataType")
        return result
    }

    private func deviceSummary(_ datatype: String) -> String {
        let data = profiler(datatype)
        guard !data.isEmpty else { return "No inventory data returned" }
        var lines: [String] = []
        collectReadableValues(in: data, into: &lines, depth: 0)
        return lines.isEmpty ? "Inventory returned without readable device details" : lines.prefix(14).joined(separator: "\n")
    }

    private func collectReadableValues(in value: Any, into lines: inout [String], depth: Int) {
        guard depth < 8, lines.count < 14 else { return }
        if let dictionary = value as? [String: Any] {
            for key in dictionary.keys.sorted() {
                let normalized = key.lowercased()
                guard !normalized.contains("serial"), !normalized.contains("uuid"), !normalized.contains("address"), !normalized.contains("mac") else { continue }
                if normalized.contains("version") && !normalized.contains("firmware") { continue }
                let interesting = ["name", "status", "model", "type", "vendor", "manufacturer", "firmware", "version", "interface", "resolution", "metal", "codec", "transport", "product"].contains(where: normalized.contains)
                if interesting, let string = dictionary[key] as? String, !string.isEmpty {
                    lines.append("\(key.replacingOccurrences(of: "_", with: " ")): \(string)")
                } else if let nested = dictionary[key] {
                    collectReadableValues(in: nested, into: &lines, depth: depth + 1)
                }
                if lines.count >= 14 { return }
            }
        } else if let array = value as? [Any] {
            for item in array {
                collectReadableValues(in: item, into: &lines, depth: depth + 1)
                if lines.count >= 14 { return }
            }
        }
    }

    private func firstKnown(_ values: Any?...) -> String {
        for value in values {
            guard let string = value as? String, !string.isEmpty, string != "Unknown" else { continue }
            return string
        }
        return "Unknown"
    }

    private func profiler(_ datatype: String) -> [String: Any] {
        let (output, status) = ProcessRunner.run("/usr/sbin/system_profiler", [datatype, "-json"], mergeStandardError: false)
        guard status == 0, let data = output.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }
}
