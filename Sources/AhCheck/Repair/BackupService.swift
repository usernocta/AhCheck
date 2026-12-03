import Foundation

struct BackupResult {
    let backupURL: URL
    let verifiedFileCount: Int
    let logURL: URL
    let logSaved: Bool
}

enum BackupService {
    static func createBackup(source: URL, destinationParent: URL, logDirectory: URL, date: Date = Date()) throws -> BackupResult {
        let fileManager = FileManager.default
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let backupURL = destinationParent.appendingPathComponent("AhCheck-EFI-Backup-\(formatter.string(from: date))", isDirectory: true)
        guard !fileManager.fileExists(atPath: backupURL.path) else {
            throw NSError(domain: "AhCheck.Backup", code: 1, userInfo: [NSLocalizedDescriptionKey: "A backup folder with this timestamp already exists."])
        }

        try fileManager.copyItem(at: source, to: backupURL)
        let sourceInventory = try inventory(of: source)
        let backupInventory = try inventory(of: backupURL)
        guard sourceInventory == backupInventory else {
            throw NSError(domain: "AhCheck.Backup", code: 2, userInfo: [NSLocalizedDescriptionKey: "The copied file list or file sizes do not match the selected source. The original was not changed; keep or remove the incomplete backup after review."])
        }

        let logURL = logDirectory.appendingPathComponent("repair-operations.log")
        let line = "\(ISO8601DateFormatter().string(from: date)) | EFI backup created | source=\(source.path) | destination=\(backupURL.path) | verified_files=\(sourceInventory.count)\n"
        let logSaved: Bool
        do {
            try fileManager.createDirectory(at: logDirectory, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: logURL.path) {
                let handle = try FileHandle(forWritingTo: logURL)
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(line.utf8))
                try handle.close()
            } else {
                try Data(line.utf8).write(to: logURL, options: .atomic)
            }
            logSaved = true
        } catch { logSaved = false }

        return BackupResult(backupURL: backupURL, verifiedFileCount: sourceInventory.count, logURL: logURL, logSaved: logSaved)
    }

    private static func inventory(of directory: URL) throws -> [String: Int] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in false }) else {
            throw NSError(domain: "AhCheck.Backup", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not read all files in the selected folder."])
        }
        var result: [String: Int] = [:]
        for case let fileURL as URL in enumerator {
            let values = try fileURL.resourceValues(forKeys: Set(keys))
            guard values.isRegularFile == true else { continue }
            let rootComponents = directory.resolvingSymlinksInPath().standardizedFileURL.pathComponents
            let fileComponents = fileURL.resolvingSymlinksInPath().standardizedFileURL.pathComponents
            guard fileComponents.starts(with: rootComponents) else {
                throw NSError(domain: "AhCheck.Backup", code: 4, userInfo: [NSLocalizedDescriptionKey: "A file resolved outside the selected folder; the backup could not be verified."])
            }
            let relative = fileComponents.dropFirst(rootComponents.count).joined(separator: "/")
            result[relative] = values.fileSize ?? -1
        }
        return result
    }
}
