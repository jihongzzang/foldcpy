#!/bin/bash
# foldcpy: build dist/Foldcpy.app
#
# The bundle contains the SwiftUI app (macos/FoldcpyApp) and the engine it
# drives (the modified scrcpy client and its server).
#
# Usage: macos/make-app.sh
#
# Requirements: meson, ninja, a JDK, the Android SDK (ANDROID_HOME) and the
# Swift toolchain (Xcode or the Command Line Tools).
# The resulting app links against the Homebrew libraries (SDL3, FFmpeg,
# libusb), so the target Mac needs: brew install scrcpy android-platform-tools
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build-release"
APP="$ROOT/dist/Foldcpy.app"
SWIFT_PKG="$ROOT/macos/FoldcpyApp"

: "${ANDROID_HOME:=$HOME/Library/Android/sdk}"
export ANDROID_HOME

if [[ ! -d "$BUILD" ]]; then
    meson setup "$BUILD" "$ROOT" --buildtype=release --strip -Db_lto=true
fi
ninja -C "$BUILD"

swift build -c release --package-path "$SWIFT_PKG"
SWIFT_BIN="$(swift build -c release --package-path "$SWIFT_PKG" --show-bin-path)/Foldcpy"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BUILD/app/scrcpy" "$APP/Contents/Resources/foldcpy-bin"
cp "$BUILD/server/scrcpy-server" "$APP/Contents/Resources/scrcpy-server"
cp "$ROOT/app/data/scrcpy.png" "$APP/Contents/Resources/scrcpy.png"
cp "$ROOT/app/data/disconnected.png" "$APP/Contents/Resources/disconnected.png"
cp "$SWIFT_BIN" "$APP/Contents/MacOS/Foldcpy"
# App icon (Dock, Finder): CFBundleIconFile in Info.plist
cp "$ROOT/macos/icon/Foldcpy.icns" "$APP/Contents/Resources/Foldcpy.icns"
# Left by an earlier version of this script
(cd "$ROOT" && rm -f dist/Foldcpy.app/Contents/Resources/icon.png)
chmod +x "$APP/Contents/MacOS/Foldcpy" "$APP/Contents/Resources/foldcpy-bin"

VERSION="$(sed -n "s/^ *version: '\(.*\)',/\1/p" "$ROOT/meson.build" | head -1)"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Foldcpy</string>
    <key>CFBundleDisplayName</key><string>Foldcpy</string>
    <key>CFBundleIdentifier</key><string>local.foldcpy</string>
    <key>CFBundleExecutable</key><string>Foldcpy</string>
    <key>CFBundleIconFile</key><string>Foldcpy</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION:-0}</string>
    <key>CFBundleVersion</key><string>${VERSION:-0}</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleDevelopmentRegion</key><string>ko</string>
    <key>CFBundleLocalizations</key><array><string>ko</string></array>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

# Ad-hoc signature: gives the bundle a stable identity on this Mac
codesign --force --sign - "$APP"
# Finder and the Dock cache the icon of a bundle they have already seen
touch "$APP"

echo "Built: $APP"
