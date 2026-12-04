import Foundation

struct KextInspector {
    func scan(extraRoots: [URL] = []) -> ([KextRecord], [Diagnostic]) {
        let roots = [URL(fileURLWithPath: "/Library/Extensions"), URL(fileURLWithPath: "/System/Library/Extensions")] + extraRoots
        let (loadedOutput, loadedExitCode) = ProcessRunner.run("/usr/bin/kmutil", ["showloaded", "--list-only"])
        let loadedText: String? = loadedExitCode == 0 && !loadedOutput.isEmpty ? loadedOutput : nil
        var records: [KextRecord] = []
        var diagnostics: [Diagnostic] = []
        var protectedPackages: [String] = []
        for root in roots {
            guard FileManager.default.fileExists(atPath: root.path) else { continue }
            do {
                let entries = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
                for bundle in entries where bundle.pathExtension == "kext" {
                    if Task.isCancelled { return (records.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }, diagnostics) }
                    let infoURL = bundle.appendingPathComponent("Contents/Info.plist")
                    let info: [String: Any]
                    do {
                        let data = try Data(contentsOf: infoURL)
                        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                        guard let dictionary = object as? [String: Any] else {
                            if bundle.path.hasPrefix("/System/Library/") { protectedPackages.append(bundle.lastPathComponent) }
                            else { diagnostics.append(unreadableInfoDiagnostic(bundle: bundle, infoURL: infoURL, reason: "Файл прочитан, но его корневой объект не является словарём.")) }
                            continue
                        }
                        info = dictionary
                    } catch {
                        if bundle.path.hasPrefix("/System/Library/") { protectedPackages.append(bundle.lastPathComponent) }
                        else { diagnostics.append(unreadableInfoDiagnostic(bundle: bundle, infoURL: infoURL, reason: error.localizedDescription)) }
                        continue
                    }
                    let identifier = info["CFBundleIdentifier"] as? String
                    let executableName = info["CFBundleExecutable"] as? String
                    let executableURL = executableName.map { bundle.appendingPathComponent("Contents/MacOS/\($0)") }
                    let loadedState: Bool? = loadedText.map { output in
                        let evidence = [identifier, bundle.deletingPathExtension().lastPathComponent].compactMap { $0 }
                        return evidence.contains { output.range(of: "(?<![A-Za-z0-9._-])\(NSRegularExpression.escapedPattern(for: $0))(?![A-Za-z0-9._-])", options: .regularExpression) != nil }
                    }
                    let source = root.path.contains("System/Library") ? "System" : root.path.contains("EFI") ? "EFI" : "Library"
                    let architecture: String?
                    let signature: String
                    if source == "System" {
                        architecture = nil
                        signature = "Apple system component"
                    } else {
                        if let executableURL, FileManager.default.fileExists(atPath: executableURL.path) {
                            let (architectures, status) = ProcessRunner.run("/usr/bin/lipo", ["-archs", executableURL.path])
                            architecture = status == 0 ? architectures.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                        } else {
                            architecture = nil
                        }
                        let signatureOutput = ProcessRunner.run("/usr/bin/codesign", ["-dv", "--verbose=2", bundle.path]).0
                        signature = signatureOutput.contains("Authority=") ? "Signed" : (signatureOutput.isEmpty ? "Unknown" : "Unsigned or ad-hoc")
                    }
                    records.append(KextRecord(
                        name: bundle.deletingPathExtension().lastPathComponent,
                        bundleIdentifier: identifier,
                        version: info["CFBundleVersion"] as? String ?? info["CFBundleShortVersionString"] as? String,
                        path: bundle.path,
                        executableAvailable: executableURL.map { FileManager.default.fileExists(atPath: $0.path) },
                        loaded: loadedState,
                        source: source,
                        architecture: architecture,
                        signature: signature
                    ))
                }
            } catch {
                let isProtectedSystemPath = root.path.hasPrefix("/System/Library/")
                diagnostics.append(Diagnostic(
                    title: isProtectedSystemPath ? "macOS ограничила чтение системных расширений" : "Не удалось просмотреть папку расширений",
                    severity: isProtectedSystemPath ? .info : .warning,
                    component: "KEXTs",
                    explanation: isProtectedSystemPath
                        ? "Системная папка расширений защищена macOS, поэтому AhCheck не смогла прочитать её содержимое. Это само по себе не означает, что расширения сломаны."
                        : "AhCheck не смогла прочитать папку с расширениями по указанному пути.",
                    evidence: "\(root.path): \(error.localizedDescription)",
                    possibleCause: isProtectedSystemPath ? "Защита системного тома может скрывать часть сведений от приложений." : "Папка может быть недоступна или её содержимое могло измениться во время проверки.",
                    recommendation: isProtectedSystemPath ? "Не отключайте SIP ради этой проверки. Продолжайте по сведениям, которые macOS предоставляет в разделах «Расширения» и «Службы»." : "Проверьте, что папка существует и доступна для чтения. Не удаляйте расширения только из-за этого сообщения.",
                    confidence: "High"
                ))
            }
        }
        if !protectedPackages.isEmpty {
            let names = protectedPackages.sorted().prefix(12).joined(separator: ", ")
            diagnostics.append(Diagnostic(
                title: "macOS скрыла сведения о системных драйверах",
                severity: .info,
                component: "KEXTs",
                explanation: "Для \(protectedPackages.count) системных пакетов macOS не предоставила Info.plist. Это защищённые компоненты самой macOS, а не список сторонних драйверов, которые нужно удалить.",
                evidence: "Примеры пакетов: \(names)",
                possibleCause: "Системный том защищён, поэтому приложение не может читать часть файлов даже при успешной проверке.",
                recommendation: "Эти пакеты не считаются несовместимыми или лишними. AhCheck исключила их из списка сторонних драйверов для оценки.",
                confidence: "High"
            ))
        }
        let uniqueDiagnostics = Dictionary(grouping: diagnostics, by: \.evidence).compactMap { $0.value.first }
        return (records.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }, uniqueDiagnostics)
    }

    private func unreadableInfoDiagnostic(bundle: URL, infoURL: URL, reason: String) -> Diagnostic {
        let name = bundle.deletingPathExtension().lastPathComponent
        let isProtectedSystemPath = bundle.path.hasPrefix("/System/Library/")
        return Diagnostic(
            title: isProtectedSystemPath ? "Системный пакет \(name) частично скрыт macOS" : "Не удалось проверить расширение \(name)",
            severity: isProtectedSystemPath ? .info : .warning,
            component: "KEXTs",
            explanation: isProtectedSystemPath
                ? "macOS не предоставила AhCheck файл описания пакета \(name). Проверить его содержимое не удалось, но это не доказывает, что расширение не работает."
                : "В пакете \(name) не удалось прочитать файл Info.plist, поэтому AhCheck не может определить его идентификатор и исполняемый файл.",
            evidence: "\(infoURL.path): \(reason)",
            possibleCause: isProtectedSystemPath ? "Пакет расположен на защищённом системном томе или часть системных файлов недоступна приложениям." : "Файл описания мог отсутствовать, повредиться или быть недоступен для чтения.",
            recommendation: isProtectedSystemPath ? "Не отключайте SIP и не меняйте системный том. Смотрите состояние загрузки по данным kmutil и остальные результаты проверки." : "Если это расширение нужно используемому вами устройству, проверьте пакет и переустановите его только из доверенного источника. Не удаляйте его вручную.",
            confidence: "High"
        )
    }
}

enum DriverApplicability {
    case systemComponent
    case incompatible(String)
    case loaded
    case architectureCompatible(String)
    case undetermined

    var title: String {
        switch self {
        case .systemComponent: "Компонент macOS"
        case .incompatible(let reason): "Не подходит: \(reason)"
        case .loaded: "Загружен в macOS"
        case .architectureCompatible(let architecture): "Совместим по архитектуре (\(architecture))"
        case .undetermined: "Совместимость не подтверждена"
        }
    }

    var colorName: String {
        switch self {
        case .systemComponent, .loaded: "green"
        case .incompatible: "orange"
        case .architectureCompatible: "blue"
        case .undetermined: "secondary"
        }
    }
}

extension KextRecord {
    func applicability(on hostArchitecture: String) -> DriverApplicability {
        if source == "System" { return .systemComponent }
        if loaded == true { return .loaded }
        let host = hostArchitecture.lowercased()
        let slices = (architecture ?? "").lowercased().split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        guard !slices.isEmpty && (host == "x86_64" || host == "arm64") else { return .undetermined }
        if host == "x86_64", !slices.contains("x86_64"), slices.contains(where: { $0.hasPrefix("arm64") }) {
            return .incompatible("только ARM, этот Mac — Intel")
        }
        if host == "arm64", !slices.contains("arm64"), slices.contains("x86_64") {
            return .incompatible("только Intel, этот Mac — Apple Silicon")
        }
        return .architectureCompatible(slices.joined(separator: ", "))
    }
}
