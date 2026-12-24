#!/bin/sh
set -eu
cd "$(dirname "$0")"

app="$HOME/Applications/MasaPanel.app"
pkill -x MasaPanel >/dev/null 2>&1 || true
mkdir -p "$app/Contents/MacOS"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>MasaPanel</string>
    <key>CFBundleExecutable</key>
    <string>MasaPanel</string>
    <key>CFBundleIdentifier</key>
    <string>com.maksimslatov.MasaPanel</string>
    <key>CFBundleName</key>
    <string>MasaPanel</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

clang -Os -fobjc-arc -framework Cocoa -framework CoreGraphics panel.m -o "$app/Contents/MacOS/MasaPanel"
codesign --force -s - "$app"
open "$app"
