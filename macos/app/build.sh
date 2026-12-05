#!/bin/bash
# Builds "ZVE1 Open Gate.app" from this folder with the Command Line Tools' swiftc (no Xcode needed).
#   build.sh [folder for the app, default ~/Applications]
# The app remembers where this kit is (KitPath in its Info.plist): build it again if you move the kit.
set -euo pipefail
cd "$(dirname "$0")"
KIT="$(cd ../.. && pwd)"
OUT="${1:-$HOME/Applications}"
APP="$OUT/ZVE1 Open Gate.app"
mkdir -p "$OUT"
[ -d "$APP" ] && rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -parse-as-library -target "$(uname -m)-apple-macos13.0" -o "$APP/Contents/MacOS/ZVE1OpenGate" OpenGate.swift
install -m 755 askpass.sh "$APP/Contents/Resources/askpass.sh"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>ZVE1 Open Gate</string>
  <key>CFBundleDisplayName</key><string>ZVE1 Open Gate</string>
  <key>CFBundleIdentifier</key><string>local.zve1.opengate</string>
  <key>CFBundleExecutable</key><string>ZVE1OpenGate</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>KitPath</key><string>$KIT</string>
</dict></plist>
PLIST
codesign --force -s - "$APP"
echo "Built: $APP"
