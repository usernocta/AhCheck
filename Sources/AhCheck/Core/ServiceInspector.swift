import Foundation

struct ServiceInspector {
    func scan() -> [ServiceRecord] {
        let (text, status) = ProcessRunner.run("/bin/launchctl", ["list"])
        guard status == 0 else { return [] }
        return text.split(separator: "\n").dropFirst().compactMap { line in
            let columns = line.split(whereSeparator: { $0 == "\t" || $0 == " " }).map(String.init)
            guard columns.count >= 3 else { return nil }
            let pid = Int(columns[0])
            let state = pid == nil ? (columns[1] == "0" ? "Stopped / on-demand" : "Exited (\(columns[1]))") : "Running"
            return ServiceRecord(identifier: columns[2], pid: pid, state: state, executablePath: nil)
        }
    }
}
