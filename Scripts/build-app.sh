#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ARM_BUILD_DIR="${TMPDIR:-/tmp}/AhCheck-release-arm64"
X86_BUILD_DIR="${TMPDIR:-/tmp}/AhCheck-release-x86_64"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/AhCheck.app"
ICONSET_PARENT="$(mktemp -d "${TMPDIR:-/tmp}/AhCheck-icons.XXXXXX")"
ASSET_CATALOG_DIR="$ICONSET_PARENT/Assets.xcassets"
APP_ICON_SET_DIR="$ASSET_CATALOG_DIR/AppIcon.appiconset"
ASSET_OUTPUT_DIR="$ICONSET_PARENT/compiled"
mkdir -p "$APP_ICON_SET_DIR" "$ASSET_OUTPUT_DIR"
trap 'rm -rf "$ICONSET_PARENT"' EXIT

swift build --package-path "$ROOT_DIR" --configuration release --triple arm64-apple-macosx13.0 --scratch-path "$ARM_BUILD_DIR"
ARM_BIN_DIR="$(swift build --package-path "$ROOT_DIR" --configuration release --triple arm64-apple-macosx13.0 --scratch-path "$ARM_BUILD_DIR" --show-bin-path)"
swift build --package-path "$ROOT_DIR" --configuration release --triple x86_64-apple-macosx13.0 --scratch-path "$X86_BUILD_DIR"
X86_BIN_DIR="$(swift build --package-path "$ROOT_DIR" --configuration release --triple x86_64-apple-macosx13.0 --scratch-path "$X86_BUILD_DIR" --show-bin-path)"

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
lipo -create "$ARM_BIN_DIR/AhCheck" "$X86_BIN_DIR/AhCheck" -output "$APP_DIR/Contents/MacOS/AhCheck"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
for size in 16 32 128 256 512; do
	retina_size=$((size * 2))
	sips -s format png -z "$size" "$size" "$ROOT_DIR/Resources/AhCheck-icon.png" --out "$APP_ICON_SET_DIR/icon_${size}x${size}.png" >/dev/null
	sips -s format png -z "$retina_size" "$retina_size" "$ROOT_DIR/Resources/AhCheck-icon.png" --out "$APP_ICON_SET_DIR/icon_${size}x${size}@2x.png" >/dev/null
done
cat > "$APP_ICON_SET_DIR/Contents.json" <<'JSON'
{
  "images" : [
    { "filename" : "icon_16x16.png", "idiom" : "mac", "scale" : "1x", "size" : "16x16" },
    { "filename" : "icon_16x16@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "16x16" },
    { "filename" : "icon_32x32.png", "idiom" : "mac", "scale" : "1x", "size" : "32x32" },
    { "filename" : "icon_32x32@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "32x32" },
    { "filename" : "icon_128x128.png", "idiom" : "mac", "scale" : "1x", "size" : "128x128" },
    { "filename" : "icon_128x128@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "128x128" },
    { "filename" : "icon_256x256.png", "idiom" : "mac", "scale" : "1x", "size" : "256x256" },
    { "filename" : "icon_256x256@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "256x256" },
    { "filename" : "icon_512x512.png", "idiom" : "mac", "scale" : "1x", "size" : "512x512" },
    { "filename" : "icon_512x512@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "512x512" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
JSON
xcrun actool "$ASSET_CATALOG_DIR" --compile "$ASSET_OUTPUT_DIR" --platform macosx --minimum-deployment-target 13.0 --app-icon AppIcon --output-partial-info-plist "$ICONSET_PARENT/icon-info.plist"
cp "$ASSET_OUTPUT_DIR/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp "$ASSET_OUTPUT_DIR/Assets.car" "$APP_DIR/Contents/Resources/Assets.car"
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$DIST_DIR/AhCheck-macOS.zip"

printf 'Built app: %s\n' "$APP_DIR"
printf 'Built archive: %s\n' "$DIST_DIR/AhCheck-macOS.zip"
