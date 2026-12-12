#!/bin/zsh
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$HOME/Desktop/网络哨兵.app"
ICONSET_DIR="$SRC_DIR/AppIcon.iconset"

rm -rf "$APP_DIR" "$ICONSET_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$ICONSET_DIR"

echo "1) Generating AppIcon.icns..."
swift "$SRC_DIR/make_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/AppIcon.icns"

echo "2) Compiling native arm64 NetGuard binary..."
swiftc -O -parse-as-library \
  -framework AppKit \
  -framework SwiftUI \
  -framework Combine \
  "$SRC_DIR/Models.swift" \
  "$SRC_DIR/NetworkMonitor.swift" \
  "$SRC_DIR/HUDViews.swift" \
  "$SRC_DIR/ConsoleView.swift" \
  "$SRC_DIR/AppMain.swift" \
  -o "$APP_DIR/Contents/MacOS/NetGuard"

echo "3) Writing Info.plist..."
cat > "$APP_DIR/Contents/Info.plist" <<'EOF'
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
    <string>1.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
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

echo "4) Signing bundle & refreshing Desktop icon..."
codesign --force --deep --sign - "$APP_DIR"
swift -e '
import AppKit
let appPath = CommandLine.arguments[1]
if let img = NSImage(contentsOfFile: "\(appPath)/Contents/Resources/AppIcon.icns") {
    _ = NSWorkspace.shared.setIcon(img, forFile: appPath, options: [])
}
' "$APP_DIR"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_DIR"
touch "$APP_DIR"

echo "BUILD_OK: $APP_DIR"
