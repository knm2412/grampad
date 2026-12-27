#!/bin/sh
# Builds "build/Grampad.app". Needs only the Xcode Command Line Tools.
set -e
cd "$(dirname "$0")"
swift build -c release --product Grampad
APP="build/Grampad.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/Grampad" "$APP/Contents/MacOS/Grampad"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Grampad</string>
<key>CFBundleExecutable</key><string>Grampad</string>
<key>CFBundleIdentifier</key><string>local.grampad</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force -s - "$APP"
echo "Built $APP"
