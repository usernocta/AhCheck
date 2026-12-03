#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ARM_BUILD_DIR="${TMPDIR:-/tmp}/AhCheck-release-arm64"
X86_BUILD_DIR="${TMPDIR:-/tmp}/AhCheck-release-x86_64"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/AhCheck.app"

swift build --package-path "$ROOT_DIR" --configuration release --triple arm64-apple-macosx13.0 --scratch-path "$ARM_BUILD_DIR"
ARM_BIN_DIR="$(swift build --package-path "$ROOT_DIR" --configuration release --triple arm64-apple-macosx13.0 --scratch-path "$ARM_BUILD_DIR" --show-bin-path)"
swift build --package-path "$ROOT_DIR" --configuration release --triple x86_64-apple-macosx13.0 --scratch-path "$X86_BUILD_DIR"
X86_BIN_DIR="$(swift build --package-path "$ROOT_DIR" --configuration release --triple x86_64-apple-macosx13.0 --scratch-path "$X86_BUILD_DIR" --show-bin-path)"

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
lipo -create "$ARM_BIN_DIR/AhCheck" "$X86_BIN_DIR/AhCheck" -output "$APP_DIR/Contents/MacOS/AhCheck"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$DIST_DIR/AhCheck-macOS.zip"

printf 'Built app: %s\n' "$APP_DIR"
printf 'Built archive: %s\n' "$DIST_DIR/AhCheck-macOS.zip"
