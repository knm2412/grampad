#!/bin/sh
# Builds "build/Grampad.app". Needs only the Xcode Command Line Tools.
set -e
cd "$(dirname "$0")"
swift build -c release --product Grampad
APP="build/Grampad.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Grampad" "$APP/Contents/MacOS/Grampad"
"$APP/Contents/MacOS/Grampad" --icon build/Grampad.iconset
iconutil -c icns build/Grampad.iconset -o "$APP/Contents/Resources/Grampad.icns"
strip -S "$APP/Contents/MacOS/Grampad"       # leaves out the folder names of the Mac it was built on
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Grampad</string>
<key>CFBundleExecutable</key><string>Grampad</string>
<key>CFBundleIconFile</key><string>Grampad</string>
<key>CFBundleIdentifier</key><string>local.grampad</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force -s - "$APP"
rm -f build/Grampad.zip; ditto -c -k --keepParent "$APP" build/Grampad.zip
echo "Built $APP and build/Grampad.zip"
