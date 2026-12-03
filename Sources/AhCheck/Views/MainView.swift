import SwiftUI

struct MainView: View {
    @EnvironmentObject private var model: AppModel
    private let sections = ["Overview", "Kernel Extensions", "Services", "Hardware", "OpenCore", "Diagnostics"]
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 10) {
                Label("AhCheck", systemImage: "waveform.path.ecg").font(.title2.bold()).padding(.horizontal, 12).padding(.top, 22)
                Text("SYSTEM INSPECTION").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 14).padding(.top, 24)
                ForEach(sections, id: \.self) { section in
                    Button { model.selectedSection = section } label: {
                        Label(section, systemImage: icon(for: section)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 8)
                            .background(model.selectedSection == section ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(.plain).padding(.horizontal, 8)
                }
                Spacer()
                Text("Read-only by default").font(.caption).foregroundStyle(.secondary).padding(14)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
            .background(.ultraThinMaterial)
        } detail: {
            VStack(spacing: 0) {
                header
                ScrollView { sectionContent.padding(28) }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .preferredColorScheme(nil)
        .task { if model.snapshot.kexts.isEmpty { model.scan() } }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.selectedSection).font(.title2.weight(.semibold))
                Text("Evidence-based system diagnostics").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Menu("Export Report") {
                Toggle("Redact identifiers", isOn: $model.redactSensitiveInfo)
                Divider()
                Button("Text") { model.exportReport(format: "txt") }
                Button("JSON") { model.exportReport(format: "json") }
                Button("HTML") { model.exportReport(format: "html") }
            }
            Button("Inspect EFI…") { model.chooseEFI() }.buttonStyle(.bordered)
            Button { model.scan() } label: { if model.isScanning { ProgressView().controlSize(.small) } else { Label("Scan", systemImage: "arrow.clockwise") } }.buttonStyle(.borderedProminent).disabled(model.isScanning)
        }.padding(.horizontal, 28).padding(.vertical, 18).background(.regularMaterial)
    }

    @ViewBuilder private var sectionContent: some View {
        switch model.selectedSection {
        case "Overview": overview
        case "Kernel Extensions": kextList
        case "Services": serviceList
        case "Hardware": hardwareView
        case "OpenCore": openCoreView
        default: diagnosticsView
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 16) {
                metric("Health score", value: model.snapshot.healthScore.map { "\($0)%" } ?? "—", detail: model.snapshot.healthScore == nil ? "Not enough diagnostic evidence" : "Derived from findings")
                metric("Loaded KEXTs", value: "\(model.snapshot.loadedKextCount)", detail: "\(model.snapshot.kexts.count) bundles inspected")
                metric("Services", value: "\(model.snapshot.services.count)", detail: "\(model.snapshot.failedServiceCount) reported failed")
            }
            HStack(alignment: .top, spacing: 18) {
                card("System", icon: "desktopcomputer") {
                    valueRow("Computer", model.snapshot.hardware.computerName)
                    valueRow("Model", model.snapshot.hardware.model)
                    valueRow("Processor", model.snapshot.hardware.chip)
                    valueRow("Logical cores", "\(model.snapshot.hardware.cpuCores)")
                    valueRow("macOS", model.snapshot.hardware.macOS)
                }
                card("Recent findings", icon: "exclamationmark.triangle") {
                    if model.snapshot.diagnostics.isEmpty { Text("No issues reported by the checks run so far.").foregroundStyle(.secondary) }
                    ForEach(model.snapshot.diagnostics.prefix(5)) { finding in findingRow(finding) }
                }
            }
            Text("Last scan: \(model.snapshot.scannedAt.formatted(date: .abbreviated, time: .shortened)) · Hardware functionality cannot be inferred from KEXT presence.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var kextList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("A bundle on disk is not proof that its driver is loaded or working.").font(.callout).foregroundStyle(.secondary)
            if model.snapshot.kexts.isEmpty { empty("No KEXT bundles found. Run a scan to inspect system extension folders.") }
            ForEach(model.snapshot.kexts) { item in
                card(item.name, icon: "puzzlepiece.extension") {
                    valueRow("Bundle ID", item.bundleIdentifier ?? "Unknown")
                    valueRow("Version", item.version ?? "Unknown")
                    valueRow("Loaded", item.loaded.map { $0 ? "Yes" : "No" } ?? "Unknown (kmutil unavailable)")
                    valueRow("Executable", item.executableAvailable ? "Present" : "Missing")
                    valueRow("Signature", item.signature ?? "Unknown")
                    valueRow("Location", item.path)
                }
            }
        }
    }

    private var serviceList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("launchctl enumeration shows service registration and running state. A stopped service may be on-demand; this scan does not label it failed without evidence.").font(.callout).foregroundStyle(.secondary)
            if model.snapshot.services.isEmpty { empty("No launch services returned.") }
            ForEach(model.snapshot.services.prefix(400)) { service in
                card(service.identifier, icon: "gearshape.2") {
                    valueRow("State", service.state)
                    valueRow("Source", service.source)
                    valueRow("PID", service.pid.map(String.init) ?? "—")
                    if let executable = service.executablePath { valueRow("Executable", executable) }
                    if let plistPath = service.plistPath { valueRow("Property list", plistPath) }
                    if !service.launchArguments.isEmpty { valueRow("Arguments", service.launchArguments.joined(separator: " ")) }
                }
            }
        }
    }

    private var hardwareView: some View {
        VStack(alignment: .leading, spacing: 12) {
            card("Graphics and displays", icon: "display") {
                ForEach(Array(model.snapshot.hardware.graphics.enumerated()), id: \.offset) { _, item in valueRow("GPU", item) }
                ForEach(Array(model.snapshot.hardware.displays.enumerated()), id: \.offset) { _, item in valueRow("Display", item) }
                if model.snapshot.hardware.graphics.isEmpty && model.snapshot.hardware.displays.isEmpty { Text("No graphics inventory returned.").foregroundStyle(.secondary) }
            }
            ForEach([("Wi-Fi", model.snapshot.hardware.wifi), ("Bluetooth", model.snapshot.hardware.bluetooth), ("Audio", model.snapshot.hardware.audio), ("USB", model.snapshot.hardware.usb)], id: \.0) { name, detail in
                card(name, icon: "antenna.radiowaves.left.and.right") { Text(detail).font(.caption.monospaced()).textSelection(.enabled).lineLimit(8) }
            }
        }
    }

    private var openCoreView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.snapshot.openCorePath ?? "Choose a mounted EFI directory to compare its files with config.plist.").foregroundStyle(.secondary)
            if model.snapshot.openCoreIssues.isEmpty { empty(model.snapshot.openCorePath == nil ? "No EFI selected." : "No Kernel -> Add file mismatches found in the checked paths.") }
            ForEach(model.snapshot.openCoreIssues, id: \.self) { issue in card(issue, icon: "exclamationmark.triangle") { Text("Review this entry manually before changing the EFI.").foregroundStyle(.secondary) } }
            Text("Inspector currently checks plist validity and Kernel → Add bundle paths. It does not repair config.plist.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var diagnosticsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.snapshot.diagnostics.isEmpty { empty("No findings yet. Run a scan or select an EFI directory.") }
            ForEach(model.snapshot.diagnostics) { finding in card(finding.title, icon: "exclamationmark.circle") { findingRow(finding); valueRow("Cause", finding.possibleCause); valueRow("Recommendation", finding.recommendation); valueRow("Confidence", finding.confidence) } }
            ForEach(model.snapshot.scanErrors, id: \.self) { Text($0).font(.caption.monospaced()).foregroundStyle(.secondary) }
        }
    }

    private func metric(_ title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(title).font(.subheadline).foregroundStyle(.secondary); Text(value).font(.system(size: 32, weight: .semibold, design: .rounded)); Text(detail).font(.caption).foregroundStyle(.secondary) }
            .frame(maxWidth: .infinity, alignment: .leading).padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.15)))
    }
    private func card<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) { Label(title, systemImage: icon).font(.headline); content() }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.06)))
    }
    private func valueRow(_ label: String, _ value: String) -> some View { HStack(alignment: .top) { Text(label).foregroundStyle(.secondary).frame(width: 125, alignment: .leading); Text(value).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.font(.callout) }
    private func findingRow(_ item: Diagnostic) -> some View { HStack(alignment: .top) { Circle().fill(color(item.severity)).frame(width: 8, height: 8).padding(.top, 5); VStack(alignment: .leading, spacing: 3) { Text(item.title).font(.subheadline.weight(.medium)); Text("\(item.severity.rawValue) · \(item.component) · \(item.evidence)").font(.caption).foregroundStyle(.secondary) } } }
    private func empty(_ text: String) -> some View { Text(text).frame(maxWidth: .infinity, alignment: .leading).padding(22).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(.secondary) }
    private func color(_ severity: Severity) -> Color { switch severity { case .critical: .red; case .error: .orange; case .warning: .yellow; case .info: .blue; case .success: .green } }
    private func icon(for section: String) -> String { switch section { case "Overview": "square.grid.2x2"; case "Kernel Extensions": "puzzlepiece.extension"; case "Services": "gearshape.2"; case "Hardware": "cpu"; case "OpenCore": "externaldrive"; default: "list.bullet.clipboard" } }
}
