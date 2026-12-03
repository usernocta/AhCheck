import Foundation
import XCTest
@testable import AhCheck

final class BackupServiceTests: XCTestCase {
    func testCreatesVerifiedCopyAndLocalOperationLog() throws {
        let temporaryRoot = FileManager.default.temporaryDirectory.appendingPathComponent("AhCheck-Backup-Test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporaryRoot) }
        let source = temporaryRoot.appendingPathComponent("EFI")
        let destination = temporaryRoot.appendingPathComponent("Backups")
        let logDirectory = temporaryRoot.appendingPathComponent("Logs")
        try FileManager.default.createDirectory(at: source.appendingPathComponent("EFI/OC"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try Data("test config".utf8).write(to: source.appendingPathComponent("EFI/OC/config.plist"))

        let result = try BackupService.createBackup(source: source, destinationParent: destination, logDirectory: logDirectory, date: Date(timeIntervalSince1970: 1_800_000_000))

        XCTAssertEqual(result.verifiedFileCount, 1)
        XCTAssertEqual(try Data(contentsOf: result.backupURL.appendingPathComponent("EFI/OC/config.plist")), Data("test config".utf8))
        XCTAssertTrue(result.logSaved)
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.logURL.path))
        XCTAssertEqual(try Data(contentsOf: source.appendingPathComponent("EFI/OC/config.plist")), Data("test config".utf8))
    }
}
