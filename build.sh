#!/bin/bash
# Builds "T3 Float.app" into dist/. With --install, also puts it in ~/Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")"

app="dist/T3 Float.app"
swift build -c release
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/T3Float" "$app/Contents/MacOS/T3 Float"

swift scripts/icon.swift dist/AppIcon.iconset
iconutil -c icns dist/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
rm -rf dist/AppIcon.iconset

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.t3-float</string>
  <key>CFBundleName</key><string>T3 Float</string>
  <key>CFBundleExecutable</key><string>T3 Float</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
  target="$HOME/Applications/T3 Float.app"
  # Ask the running copy to quit by its bundle id, so nothing else is touched.
  osascript -e 'if application id "local.t3-float" is running then tell application id "local.t3-float" to quit' 2>/dev/null || true
  mkdir -p "$HOME/Applications"
  rm -rf "$target"
  ditto "$app" "$target"
  open -g "$target"
  echo "Installed and opened $target"
fi
