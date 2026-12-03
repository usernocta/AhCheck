import Foundation

enum ProcessRunner {
    private final class PipeCapture: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Data()

        func read(_ handle: FileHandle) {
            let data = handle.readDataToEndOfFile()
            lock.lock()
            value = data
            lock.unlock()
        }

        func string() -> String {
            lock.lock()
            let data = value
            lock.unlock()
            return String(decoding: data, as: UTF8.self)
        }
    }

    static func run(_ executable: String, _ arguments: [String], mergeStandardError: Bool = true) -> (String, Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        let outputCapture = PipeCapture()
        let errorCapture = PipeCapture()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        do {
            try process.run()
            let readers = DispatchGroup()
            readers.enter()
            DispatchQueue.global(qos: .utility).async {
                outputCapture.read(outputPipe.fileHandleForReading)
                readers.leave()
            }
            readers.enter()
            DispatchQueue.global(qos: .utility).async {
                errorCapture.read(errorPipe.fileHandleForReading)
                readers.leave()
            }
            process.waitUntilExit()
            readers.wait()
            let output = outputCapture.string()
            let error = errorCapture.string()
            let combined = mergeStandardError && !error.isEmpty ? output + "\n" + error : output
            return (combined, process.terminationStatus)
        } catch {
            return ("", -1)
        }
    }
}
