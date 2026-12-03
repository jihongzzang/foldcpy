#!/bin/bash
# foldcpy: build dist/Foldcpy.app (a double-clickable macOS launcher)
#
# Usage: macos/make-app.sh
#
# Requirements: meson, ninja, a JDK and the Android SDK (ANDROID_HOME).
# The resulting app links against the Homebrew libraries (SDL3, FFmpeg,
# libusb), so the target Mac needs: brew install scrcpy android-platform-tools
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build-release"
APP="$ROOT/dist/Foldcpy.app"

: "${ANDROID_HOME:=$HOME/Library/Android/sdk}"
export ANDROID_HOME

if [[ ! -d "$BUILD" ]]; then
    meson setup "$BUILD" "$ROOT" --buildtype=release --strip -Db_lto=true
fi
ninja -C "$BUILD"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BUILD/app/scrcpy" "$APP/Contents/Resources/foldcpy-bin"
cp "$BUILD/server/scrcpy-server" "$APP/Contents/Resources/scrcpy-server"
cp "$ROOT/app/data/scrcpy.png" "$APP/Contents/Resources/scrcpy.png"
cp "$ROOT/app/data/disconnected.png" "$APP/Contents/Resources/disconnected.png"
cp "$ROOT/macos/launcher.sh" "$APP/Contents/MacOS/Foldcpy"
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
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION:-0}</string>
    <key>CFBundleVersion</key><string>${VERSION:-0}</string>
    <key>LSMinimumSystemVersion</key><string>12.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

echo "Built: $APP"
