import Foundation

struct OpenCoreInspector {
    func directory(for root: URL) -> URL {
        if root.lastPathComponent == "OC" { return root }
        if root.lastPathComponent == "EFI" { return root.appendingPathComponent("OC") }
        return root.appendingPathComponent("EFI/OC")
    }

    func inspect(root: URL) -> (String?, [String], [Diagnostic]) {
        let oc = directory(for: root)
        let config = oc.appendingPathComponent("config.plist")
        guard FileManager.default.fileExists(atPath: config.path) else {
            let issue = "Не найден config.plist по пути: \(config.path)"
            return (oc.path, [issue], [Diagnostic(title: "Не найден файл настроек OpenCore", severity: .error, component: "OpenCore", explanation: "В выбранной папке нет EFI/OC/config.plist.", evidence: config.path, possibleCause: "Выбрана не папка EFI или OpenCore находится в другом месте.", recommendation: "Выберите смонтированный EFI-раздел, папку EFI или EFI/OC.", confidence: "High")])
        }
        do {
            let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: config), options: [], format: nil)
            guard let rootDict = plist as? [String: Any], let kernel = rootDict["Kernel"] as? [String: Any], let add = kernel["Add"] as? [[String: Any]] else {
                let issue = "В config.plist неверная структура Kernel → Add."
                return (oc.path, [issue], [finding(issue, "В выбранном config.plist не удалось прочитать список Kernel → Add.", config.path)])
            }
            let kextFolder = oc.appendingPathComponent("Kexts")
            let files = (try? FileManager.default.contentsOfDirectory(at: kextFolder, includingPropertiesForKeys: nil)) ?? []
            let present = Set(files.filter { $0.pathExtension == "kext" }.map(\.lastPathComponent))
            let paths = add.compactMap { $0["BundlePath"] as? String }
            var issues: [String] = []
            var findings: [Diagnostic] = []
            for path in Set(paths).sorted() where !FileManager.default.fileExists(atPath: kextFolder.appendingPathComponent(path).path) {
                let issue = "В настройках указан отсутствующий KEXT: \(path)"
                issues.append(issue)
                findings.append(finding(issue, "Запись Kernel → Add ссылается на пакет, которого нет в выбранной EFI.", kextFolder.appendingPathComponent(path).path))
            }
            let duplicates = Dictionary(grouping: paths, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
            for path in duplicates {
                let issue = "Повторная запись KEXT в Kernel → Add: \(path)"
                issues.append(issue)
                findings.append(finding(issue, "Один и тот же путь к пакету указан в Kernel → Add несколько раз.", "\(path) указан \(paths.filter { $0 == path }.count) раза"))
            }
            for entry in add {
                guard let path = entry["BundlePath"] as? String else { continue }
                let bundle = kextFolder.appendingPathComponent(path)
                if let executable = entry["ExecutablePath"] as? String, !executable.isEmpty,
                   !FileManager.default.fileExists(atPath: bundle.appendingPathComponent(executable).path) {
                    let issue = "Не найден исполняемый файл: \(path)/\(executable)"
                    issues.append(issue)
                    findings.append(finding(issue, "Указанный исполняемый файл отсутствует внутри пакета KEXT.", bundle.appendingPathComponent(executable).path))
                }
                if let plistPath = entry["PlistPath"] as? String, !plistPath.isEmpty,
                   !FileManager.default.fileExists(atPath: bundle.appendingPathComponent(plistPath).path) {
                    let issue = "Не найден plist внутри пакета KEXT: \(path)/\(plistPath)"
                    issues.append(issue)
                    findings.append(finding(issue, "Указанный PlistPath отсутствует внутри пакета KEXT.", bundle.appendingPathComponent(plistPath).path))
                }
                if (entry["Enabled"] as? Bool) == false {
                    let issue = "KEXT отключён в config.plist: \(path)"
                    issues.append(issue)
                    findings.append(Diagnostic(title: issue, severity: .info, component: "OpenCore", explanation: "Для этой записи Kernel → Add указано Enabled = false.", evidence: "Enabled = false", possibleCause: "Запись могла быть отключена намеренно для этого оборудования.", recommendation: "Проверьте необходимость этой записи, прежде чем включать её.", confidence: "High"))
                }
            }

            // Read dependency declarations from each KEXT's own Info.plist.
            let configuredIDs: [(path: String, id: String, enabled: Bool, index: Int)] = add.enumerated().compactMap { index, entry in
                guard let path = entry["BundlePath"] as? String else { return nil }
                let url = kextFolder.appendingPathComponent(path).appendingPathComponent("Contents/Info.plist")
                guard let info = NSDictionary(contentsOf: url) as? [String: Any], let id = info["CFBundleIdentifier"] as? String else { return nil }
                return (path, id, (entry["Enabled"] as? Bool) != false, index)
            }
            let byID = Dictionary(grouping: configuredIDs, by: \.id)
            for item in configuredIDs {
                let infoURL = kextFolder.appendingPathComponent(item.path).appendingPathComponent("Contents/Info.plist")
                guard let info = NSDictionary(contentsOf: infoURL) as? [String: Any],
                      let libraries = info["OSBundleLibraries"] as? [String: Any] else { continue }
                for dependency in libraries.keys.sorted() {
                    guard let resolved = byID[dependency]?.first else { continue }
                    if !resolved.enabled {
                        let issue = "Зависимость \(dependency) отключена для \(item.path)"
                        issues.append(issue)
                        findings.append(finding(issue, "Пакет KEXT требует расширение, которое отключено в Kernel → Add.", resolved.path))
                    } else if resolved.index > item.index {
                        let issue = "Порядок загрузки KEXT может быть неверным: \(item.path) стоит раньше зависимости \(resolved.path)"
                        issues.append(issue)
                        findings.append(Diagnostic(title: issue, severity: .warning, component: "OpenCore", explanation: "Требуемое расширение расположено ниже зависящего от него пакета в Kernel → Add.", evidence: "\(item.path) требует \(dependency)", possibleCause: "Записи могли добавить без учёта зависимостей.", recommendation: "Сверьте порядок с документацией этих расширений и настройками OpenCore для вашего оборудования.", confidence: "Medium"))
                    }
                }
            }

            let configured = Set(paths)
            let unreferenced = present.subtracting(configured)
            for path in unreferenced.sorted() {
                let issue = "Файл KEXT есть на EFI, но не указан в Kernel → Add: \(path)"
                issues.append(issue)
                findings.append(Diagnostic(title: issue, severity: .warning, component: "OpenCore", explanation: "Пакет найден в EFI/OC/Kexts, но на него нет ссылки в Kernel → Add.", evidence: kextFolder.appendingPathComponent(path).path, possibleCause: "Файл может быть не нужен, либо папка и config.plist обновлялись отдельно.", recommendation: "Уточните, нужно ли загружать это расширение, прежде чем менять config.plist.", confidence: "High"))
            }
            validateEntries(rootDict["ACPI"] as? [String: Any], key: "Add", folder: "ACPI", name: "таблица ACPI", oc: oc, issues: &issues, findings: &findings)
            validateEntries(rootDict["UEFI"] as? [String: Any], key: "Drivers", folder: "Drivers", name: "драйвер UEFI", oc: oc, issues: &issues, findings: &findings)
            return (oc.path, issues, findings)
        } catch {
            let issue = "Не удалось прочитать config.plist: \(error.localizedDescription)"
            let diagnostic = Diagnostic(title: "Не удалось прочитать настройки OpenCore", severity: .error, component: "OpenCore", explanation: "Выбранный config.plist не является читаемым plist-файлом.", evidence: "\(config.path): \(error.localizedDescription)", possibleCause: "Файл может быть неполным, повреждённым или иметь неподдерживаемый формат.", recommendation: "Создайте резервную копию и проверьте файл в надёжном редакторе plist, прежде чем использовать эту EFI.", confidence: "High")
            return (oc.path, [issue], [diagnostic])
        }
    }

    private func finding(_ title: String, _ explanation: String, _ evidence: String) -> Diagnostic {
        Diagnostic(title: title, severity: .warning, component: "OpenCore", explanation: explanation, evidence: evidence, possibleCause: "Файлы EFI и config.plist могли обновляться отдельно.", recommendation: "Проверьте запись и её зависимости в ProperTree или OpenCore Auxiliary Tools, прежде чем менять EFI.", confidence: "High")
    }

    private func validateEntries(_ section: [String: Any]?, key: String, folder: String, name: String, oc: URL, issues: inout [String], findings: inout [Diagnostic]) {
        guard let entries = section?[key] as? [[String: Any]] else { return }
        let directory = oc.appendingPathComponent(folder)
        for entry in entries {
            guard let path = entry["Path"] as? String else { continue }
            guard !FileManager.default.fileExists(atPath: directory.appendingPathComponent(path).path) else { continue }
            let issue = "В настройках указан отсутствующий объект \(name): \(path)"
            issues.append(issue)
            findings.append(finding(issue, "Указанный объект отсутствует в выбранной папке OpenCore.", directory.appendingPathComponent(path).path))
        }
    }
}
