import Foundation

struct HardwareInspector {
    func scan() -> HardwareSummary {
        var result = HardwareSummary()
        result.cpuCores = ProcessInfo.processInfo.processorCount
        let hardware = profiler("SPHardwareDataType")
        result.model = hardware["machine_name"] as? String ?? hardware["machine_model"] as? String ?? "Unknown"
        result.chip = hardware["chip_type"] as? String ?? hardware["cpu_type"] as? String ?? "Unknown"
        result.memory = hardware["physical_memory"] as? String ?? "Unknown"
        result.computerName = Host.current().localizedName ?? "Unknown"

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
        result.wifi = deviceSummary("SPAirPortDataType")
        result.bluetooth = deviceSummary("SPBluetoothDataType")
        result.audio = deviceSummary("SPAudioDataType")
        result.usb = deviceSummary("SPUSBDataType")
        return result
    }

    private func deviceSummary(_ datatype: String) -> String {
        let data = profiler(datatype)
        let lines = String(data: (try? JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted])) ?? Data(), encoding: .utf8) ?? ""
        return lines.isEmpty ? "No inventory data returned" : String(lines.prefix(600))
    }

    private func profiler(_ datatype: String) -> [String: Any] {
        let (output, status) = ProcessRunner.run("/usr/sbin/system_profiler", [datatype, "-json"])
        guard status == 0, let data = output.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }
}
