#!/bin/bash
# foldcpy: prepare a Mac for development
#
# Checks the required tools, installs the Homebrew ones, and creates the
# emulator used for verification (AVD "foldcpy_test").
set -euo pipefail

ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
AVD_NAME="foldcpy_test"
missing=0

note() { printf '  %s\n' "$1"; }

echo "1. Homebrew packages"
if ! command -v brew >/dev/null; then
    note "Homebrew is not installed: https://brew.sh"
    exit 1
fi
for pkg in scrcpy meson ninja pkg-config; do
    if brew list --formula "$pkg" >/dev/null 2>&1; then
        note "ok       $pkg"
    else
        note "install  $pkg"
        brew install "$pkg"
    fi
done
if command -v adb >/dev/null || [[ -x "$ANDROID_HOME/platform-tools/adb" ]]; then
    note "ok       adb"
else
    note "install  android-platform-tools"
    brew install --cask android-platform-tools
fi

echo "2. Xcode (Swift toolchain)"
if xcrun --find swift >/dev/null 2>&1; then
    note "ok       $(xcrun swift --version 2>&1 | head -1)"
else
    note "missing  install Xcode or run: xcode-select --install"
    missing=1
fi

echo "3. JDK"
if /usr/libexec/java_home >/dev/null 2>&1; then
    note "ok       $(/usr/libexec/java_home)"
else
    note "missing  a JDK is required to build the server (e.g. brew install --cask temurin)"
    missing=1
fi

echo "4. Android SDK ($ANDROID_HOME)"
if [[ -d "$ANDROID_HOME/platforms" ]]; then
    note "ok       SDK found"
else
    note "missing  install Android Studio, or the command line tools, then set ANDROID_HOME"
    missing=1
fi

echo "5. Test emulator ($AVD_NAME)"
EMULATOR="$ANDROID_HOME/emulator/emulator"
AVDMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager"
if [[ -x "$EMULATOR" ]] && "$EMULATOR" -list-avds 2>/dev/null | grep -qx "$AVD_NAME"; then
    note "ok       AVD exists"
elif [[ -x "$AVDMANAGER" ]]; then
    arch="$(uname -m)"
    [[ "$arch" == "arm64" ]] && abi="arm64-v8a" || abi="x86_64"
    image="$(ls -d "$ANDROID_HOME"/system-images/android-*/google_apis*/"$abi" 2>/dev/null | sort -V | tail -1 || true)"
    if [[ -z "$image" ]]; then
        note "missing  no system image. Install one, for example:"
        note "         $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager 'system-images;android-35;google_apis_playstore;$abi'"
        missing=1
    else
        rel="${image#"$ANDROID_HOME"/}"
        package="${rel//\//;}"
        note "create   $AVD_NAME from $package"
        echo no | JAVA_HOME="$(/usr/libexec/java_home)" "$AVDMANAGER" create avd \
            -n "$AVD_NAME" -k "$package" -d pixel_6 >/dev/null
    fi
else
    note "missing  Android SDK command line tools (avdmanager) not found"
    missing=1
fi

echo
if [[ "$missing" == 0 ]]; then
    echo "Ready. Build with:"
    echo "  export ANDROID_HOME=$ANDROID_HOME"
    echo "  meson setup x --buildtype=debug && ninja -Cx"
    echo "  macos/make-app.sh"
else
    echo "Some requirements are missing (see above)."
    exit 1
fi
