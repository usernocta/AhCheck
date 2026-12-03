import XCTest
@testable import AhCheck

final class SystemExtensionInspectorTests: XCTestCase {
    func testParsesStatusLinesWithoutTreatingHeadersAsExtensions() {
        let output = """
        2 extension(s)
        --- com.apple.system_extension.network_extension
        enabled active teamID com.vendor.filter (1.2.3) Filter Extension [activated enabled]
        * * TEAMID com.vendor.waiting (2.0) Waiting Extension [waiting for user]
        """

        let extensions = SystemExtensionInspector.parse(output: output)

        XCTAssertEqual(extensions.count, 2)
        XCTAssertEqual(extensions[0].bundleIdentifier, "com.vendor.filter")
        XCTAssertEqual(extensions[0].version, "1.2.3")
        XCTAssertEqual(extensions[0].status, "activated enabled")
        XCTAssertEqual(extensions[1].status, "waiting for user")
    }
}
