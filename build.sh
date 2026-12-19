#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product Brainspace
app=.build/Brainspace.app
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/Brainspace" "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Brainspace</string>
    <key>CFBundleIdentifier</key><string>com.laffan.Brainspace</string>
    <key>CFBundleName</key><string>Brainspace</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
