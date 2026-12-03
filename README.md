# AhCheck

Native macOS Hackintosh diagnostics and repair utility. Inspect kernel extensions, system services, hardware compatibility and OpenCore configurations.

AhCheck is currently a read-only early development build. It reports observed evidence and leaves unknown states unknown. It does not modify EFI or system files.

## Requirements

- macOS 13 Ventura or newer
- Xcode 15 or newer (Swift 6 recommended)

## Build

```sh
swift build
swift run AhCheck
```

Open `Package.swift` in Xcode to run the SwiftUI app from Xcode.

## Current inspection coverage

- Enumerates KEXT bundles in `/Library/Extensions` and `/System/Library/Extensions`; optionally includes an EFI OpenCore Kexts directory.
- Reads bundle identifiers, versions and executable presence; queries `kmutil showloaded` separately to identify observed loaded state.
- Enumerates launchd plists in system, global and current-user LaunchDaemons/LaunchAgents, and correlates labels with `launchctl list` runtime state.
- Reports invalid plists, missing declared executables and non-zero launchctl exit states; stopped services remain labeled on-demand rather than failed.
- Collects system profiler hardware data for CPU/model, graphics, displays, Wi-Fi, Bluetooth, audio and USB.
- Checks an EFI `config.plist` parses and compares `Kernel -> Add` bundle paths with files in `EFI/OC/Kexts`.
- Exports TXT, JSON or HTML diagnostic reports with identifier redaction enabled by default (MAC addresses, UUIDs and labeled serial values).

## Limitations

KEXT loading evidence is not proof of hardware functionality. System-protected paths may expose incomplete metadata. The OpenCore inspector is an initial consistency check, not a complete OpenCore schema validator. Service crash history, dependency resolution, ACPI analysis and system-extension monitoring are planned. Report redaction covers common MAC and UUID patterns and labeled serial values; review exports before sharing. No repair actions are implemented.

Some system information may require granting AhCheck Full Disk Access in System Settings → Privacy & Security. AhCheck does not request elevated privileges or disable SIP/AMFI.

## Architecture

- `Core/`: process execution and system inspectors
- `Models/`: diagnostic and inventory models
- `Views/`: SwiftUI navigation and read-only views
- `App/`: lifecycle, scan coordination and report export

## Security and privacy

Scans are read-only. Diagnostic exports may include host and hardware details. Identifier redaction is enabled by default, but review reports before sharing. No user EFI files are included in this repository.

## Screenshots

Screenshots will be added after a signed distributable build is available.

## License

MIT. See [LICENSE](LICENSE).

## Contributions

See [CONTRIBUTING.md](CONTRIBUTING.md). Please do not include personal EFI files, serial numbers, UUIDs, MAC addresses or private logs in issues or pull requests.
