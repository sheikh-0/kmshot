#!/usr/bin/env bash
# Builds KMshot.app into ./build. Usage: ./build.sh [--install]
#   --install  also copies the app to ~/Applications
# Set KMSHOT_SIGN_IDENTITY to a code-signing identity to keep the Screen
# Recording grant across rebuilds (ad-hoc signing changes on every build).
set -euo pipefail
cd "$(dirname "$0")"

APP=build/KMshot.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 \
  -target "$(uname -m)-apple-macos14.0" \
  -o "$APP/Contents/MacOS/KMshot" \
  Sources/*.swift

cp Info.plist "$APP/Contents/Info.plist"
if [[ ! -f Resources/AppIcon.icns ]]; then
  swiftc -swift-version 5 -o build/make-icon scripts/make-icon/main.swift Sources/Geometry.swift
  rm -rf build/AppIcon.iconset && build/make-icon build/AppIcon.iconset
  mkdir -p Resources && iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --options runtime --sign "${KMSHOT_SIGN_IDENTITY:--}" "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  mkdir -p "$HOME/Applications"
  pkill -x KMshot 2>/dev/null || true
  rm -rf "$HOME/Applications/KMshot.app"
  cp -R "$APP" "$HOME/Applications/"
  echo "Installed to ~/Applications/KMshot.app"
fi
