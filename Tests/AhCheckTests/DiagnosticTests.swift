import XCTest
@testable import AhCheck

final class DiagnosticTests: XCTestCase {
    func testHealthStateIsUnknownUntilScanCompletes() {
        XCTAssertEqual(ScanSnapshot().healthState, .unknown)
    }

    func testHealthStateUsesFindingSeverity() {
        var snapshot = ScanSnapshot()
        snapshot.scanCompleted = true
        snapshot.diagnostics = [
            Diagnostic(title: "Observed warning", severity: .warning, component: "Test", explanation: "Evidence exists", evidence: "fixture", possibleCause: "unknown", recommendation: "review", confidence: "High"),
            Diagnostic(title: "Observed error", severity: .error, component: "Test", explanation: "Evidence exists", evidence: "fixture", possibleCause: "unknown", recommendation: "review", confidence: "High")
        ]
        XCTAssertEqual(snapshot.healthState, .needsAttention)
    }

    func testCompletedScanWithoutFindingsDoesNotInventAProblem() {
        var snapshot = ScanSnapshot()
        snapshot.scanCompleted = true
        XCTAssertEqual(snapshot.healthState, .noFindings)
    }

    func testSnapshotCanBeSerializedToJSON() throws {
        let snapshot = ScanSnapshot()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        XCTAssertFalse(data.isEmpty)
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: data))
    }

    func testReportRedactionRemovesMACAndUUIDPatterns() {
        let source = "MAC aa:bb:cc:dd:ee:ff UUID 123e4567-e89b-12d3-a456-426614174000"
        let result = ReportExporter.redactText(source)
        XCTAssertFalse(result.contains("aa:bb:cc:dd:ee:ff"))
        XCTAssertFalse(result.contains("123e4567-e89b-12d3-a456-426614174000"))
    }
}
