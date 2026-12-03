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

To assemble a universal Finder-launchable app bundle for Intel and Apple Silicon, plus a ZIP archive:

```sh
./Scripts/build-app.sh
```

The script writes `dist/AhCheck.app` and `dist/AhCheck-macOS.zip`, then verifies the bundle's ad-hoc signature. Open `dist/AhCheck.app` or unzip the archive and move the app to Applications. This build is not Developer ID signed or notarized. If Gatekeeper shows the first-open warning, use Finder's **Open** command for this app; do not disable system security globally. Open `Package.swift` in Xcode to run from Xcode.

## Current inspection coverage

- Enumerates KEXT bundles in `/Library/Extensions` and `/System/Library/Extensions`; optionally includes an EFI OpenCore Kexts directory.
- Reads bundle identifiers, versions and executable presence; queries `kmutil showloaded` separately to identify observed loaded state.
- Lists macOS System Extensions separately via `systemextensionsctl`; their state is never merged with KEXT load state.
- Enumerates launchd plists in system, global and current-user LaunchDaemons/LaunchAgents, and correlates labels with `launchctl list` runtime state.
- Reports invalid plists, missing declared executables and non-zero launchctl exit states; stopped services remain labeled on-demand rather than failed.
- Collects system profiler hardware data for CPU/model, graphics, displays, Wi-Fi, Bluetooth, audio and USB, keeping command warnings separate from machine-readable results.
- Checks an EFI `config.plist` parses, finds duplicate or missing KEXT entries, checks declared `OSBundleLibraries` order, and compares ACPI and UEFI driver paths.
- Creates a user-selected, timestamped EFI backup, verifies its file list and sizes, and records the operation locally before any manual changes.
- Exports TXT, JSON or HTML diagnostic reports with identifier redaction enabled by default (MAC addresses, UUIDs and labeled serial values).
- Runs scans off the UI thread, displays the current phase and lets users cancel between system checks.

## Limitations

KEXT loading evidence is not proof of hardware functionality. System-protected paths may expose incomplete metadata. Hardware fields that macOS does not provide remain unknown. OpenCore checks cover common file and load-order mismatches, not the full OpenCore schema. Repeated service crash history, comprehensive dependency resolution and AMFI/SIP diagnostics remain planned. System Extension state reflects the available `systemextensionsctl` output. Report redaction covers common MAC and UUID patterns and labeled serial values; review exports before sharing. AhCheck creates verified EFI backups but does not edit or repair the source EFI; recommendations remain read-only.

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
