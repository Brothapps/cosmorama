#!/bin/bash
# Compiles Cosmorama and assembles dist/Cosmorama.app
set -e; cd "$(dirname "$0")"
swift build -c release
A=${OUT:-dist}/Cosmorama.app; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
rm -f "$A/Contents/MacOS/Cosmorama"      # a copy that is open keeps running
cp .build/release/Cosmorama "$A/Contents/MacOS/Cosmorama"
[ -f Sources/Cosmorama/Resources/AppIcon.icns ] || { T=$(mktemp -d); swift tools/icon.swift "$T/AppIcon.iconset"; iconutil -c icns "$T/AppIcon.iconset" -o Sources/Cosmorama/Resources/AppIcon.icns; }
rm -rf "$A/Contents/Resources"/*.lproj; cp -R Sources/Cosmorama/Resources/* "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Cosmorama</string><key>CFBundleDisplayName</key><string>Cosmorama</string>
<key>CFBundleIdentifier</key><string>app.panorama.cosmorama</string><key>CFBundleExecutable</key><string>Cosmorama</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1.0.3</string><key>CFBundleVersion</key><string>1</string>
<key>CFBundleIconFile</key><string>AppIcon</string><key>CFBundleDevelopmentRegion</key><string>en</string><key>CFBundleLocalizations</key><array><string>en</string><string>ca</string><string>es</string><string>fr</string><string>de</string><string>ja</string></array><key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/><key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
</dict></plist>
P
codesign --force --sign - "$A" 2>/dev/null; echo "$A"
