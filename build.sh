#!/bin/zsh
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="${APP_DIR:-$HOME/Desktop/网络哨兵.app}"
VERSION="${VERSION:-1.3.0}"
UNIVERSAL="${UNIVERSAL:-false}"
ICONSET_TMP="$(mktemp -d)"
ICONSET_DIR="$ICONSET_TMP/AppIcon.iconset"
trap 'rm -rf "$ICONSET_TMP"' EXIT

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$ICONSET_DIR"

echo "1) Generating AppIcon.icns..."
swift "$SRC_DIR/make_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/AppIcon.icns"

SWIFT_SOURCES=(
  "$SRC_DIR/Localization.swift"
  "$SRC_DIR/Models.swift"
  "$SRC_DIR/TrafficMonitor.swift"
  "$SRC_DIR/NetworkMonitor.swift"
  "$SRC_DIR/HUDViews.swift"
  "$SRC_DIR/ConsoleView.swift"
  "$SRC_DIR/AppMain.swift"
)

FRAMEWORKS=(
  -framework AppKit
  -framework SwiftUI
  -framework Combine
  -framework UserNotifications
)

if [[ "$UNIVERSAL" == "true" ]]; then
  echo "2) Compiling Universal (arm64 + x86_64) NetGuard binary (v$VERSION)..."
  swiftc -O -parse-as-library -target arm64-apple-macosx14.0 \
    "${FRAMEWORKS[@]}" \
    "${SWIFT_SOURCES[@]}" \
    -o "$APP_DIR/Contents/MacOS/NetGuard-arm64"
  swiftc -O -parse-as-library -target x86_64-apple-macosx14.0 \
    "${FRAMEWORKS[@]}" \
    "${SWIFT_SOURCES[@]}" \
    -o "$APP_DIR/Contents/MacOS/NetGuard-x86_64"
  lipo -create \
    "$APP_DIR/Contents/MacOS/NetGuard-arm64" \
    "$APP_DIR/Contents/MacOS/NetGuard-x86_64" \
    -output "$APP_DIR/Contents/MacOS/NetGuard"
  rm -f "$APP_DIR/Contents/MacOS/NetGuard-arm64" "$APP_DIR/Contents/MacOS/NetGuard-x86_64"
else
  echo "2) Compiling native NetGuard binary (v$VERSION)..."
  swiftc -O -parse-as-library \
    "${FRAMEWORKS[@]}" \
    "${SWIFT_SOURCES[@]}" \
    -o "$APP_DIR/Contents/MacOS/NetGuard"
fi

echo "3) Writing Info.plist..."
cat > "$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>NetGuard</string>
    <key>CFBundleIdentifier</key>
    <string>com.netguard.monitor</string>
    <key>CFBundleName</key>
    <string>网络哨兵</string>
    <key>CFBundleDisplayName</key>
    <string>网络哨兵</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "4) Signing bundle..."
codesign --force --deep --sign - "$APP_DIR"

if [[ "${CI:-false}" != "true" ]]; then
  echo "5) Refreshing Finder icon cache..."
  swift -e '
import AppKit
let appPath = CommandLine.arguments[1]
if let img = NSImage(contentsOfFile: "\(appPath)/Contents/Resources/AppIcon.icns") {
    _ = NSWorkspace.shared.setIcon(img, forFile: appPath, options: [])
}
' "$APP_DIR"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_DIR"
  touch "$APP_DIR"
fi

echo "BUILD_OK: $APP_DIR (v$VERSION)"
