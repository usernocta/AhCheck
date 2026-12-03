import Foundation
import XCTest
@testable import AhCheck

final class OpenCoreInspectorTests: XCTestCase {
    func testReportsMissingFilesAndDependencyOrder() throws {
        let temporaryRoot = FileManager.default.temporaryDirectory.appendingPathComponent("AhCheck-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporaryRoot) }
        let oc = temporaryRoot.appendingPathComponent("EFI/OC")
        try FileManager.default.createDirectory(at: oc.appendingPathComponent("Kexts/Dependent.kext/Contents/MacOS"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: oc.appendingPathComponent("Kexts/Lilu.kext/Contents/MacOS"), withIntermediateDirectories: true)
        try writeInfo(at: oc.appendingPathComponent("Kexts/Dependent.kext/Contents/Info.plist"), identifier: "org.example.Dependent", executable: "Dependent", libraries: ["org.example.Lilu": "1.0.0"])
        try writeInfo(at: oc.appendingPathComponent("Kexts/Lilu.kext/Contents/Info.plist"), identifier: "org.example.Lilu", executable: "Lilu", libraries: [:])
        try Data().write(to: oc.appendingPathComponent("Kexts/Dependent.kext/Contents/MacOS/Dependent"))
        try Data().write(to: oc.appendingPathComponent("Kexts/Lilu.kext/Contents/MacOS/Lilu"))

        let config: [String: Any] = [
            "Kernel": ["Add": [
                ["BundlePath": "Dependent.kext", "Enabled": true],
                ["BundlePath": "Lilu.kext", "Enabled": true],
                ["BundlePath": "Lilu.kext", "Enabled": true]
            ]],
            "UEFI": ["Drivers": [["Path": "OpenRuntime.efi", "Enabled": true]]],
            "ACPI": ["Add": [["Path": "SSDT-EC.aml", "Enabled": true]]]
        ]
        let configData = try PropertyListSerialization.data(fromPropertyList: config, format: .xml, options: 0)
        try configData.write(to: oc.appendingPathComponent("config.plist"))

        let result = OpenCoreInspector().inspect(root: temporaryRoot)
        XCTAssertTrue(result.1.contains(where: { $0.contains("Порядок загрузки") }))
        XCTAssertTrue(result.1.contains(where: { $0.contains("Повторная запись KEXT") }))
        XCTAssertTrue(result.1.contains(where: { $0.contains("OpenRuntime.efi") }))
        XCTAssertTrue(result.1.contains(where: { $0.contains("SSDT-EC.aml") }))
        XCTAssertFalse(result.2.isEmpty)
    }

    private func writeInfo(at url: URL, identifier: String, executable: String, libraries: [String: String]) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": identifier,
            "CFBundleExecutable": executable,
            "OSBundleLibraries": libraries
        ], format: .xml, options: 0)
        try data.write(to: url)
    }
}
