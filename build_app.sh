#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

APP_DIR="PetIsland.app"
STAGE_DIR="PetIsland.app.staging"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR/Contents/MacOS" "$STAGE_DIR/Contents/Resources"

SDK_PATH="$(xcrun --show-sdk-path)"
EXTRA_FLAGS=()

# Workaround for Apple Command Line Tools installs that have both module.modulemap
# and bridging.modulemap defining SwiftBridging.
CLT_SWIFT_INC="/Library/Developer/CommandLineTools/usr/include/swift"
if [[ -f "$CLT_SWIFT_INC/module.modulemap" && -f "$CLT_SWIFT_INC/bridging.modulemap" ]]; then
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  touch "$TMP_DIR/empty.modulemap"
  cat > "$TMP_DIR/vfs.yaml" << EOF
version: 0
roots:
  - name: $CLT_SWIFT_INC
    type: directory
    contents:
      - name: module.modulemap
        type: file
        external-contents: $TMP_DIR/empty.modulemap
EOF
  EXTRA_FLAGS+=(-vfsoverlay "$TMP_DIR/vfs.yaml" -module-cache-path "$TMP_DIR/modcache")
fi

echo "Compiling PetIsland..."
swiftc -O \
  "${EXTRA_FLAGS[@]}" \
  -sdk "$SDK_PATH" \
  -target arm64-apple-macosx14.0 \
  Sources/PetIsland/*.swift \
  -framework AppKit \
  -framework SwiftUI \
  -framework Combine \
  -framework ScreenCaptureKit \
  -framework CoreMedia \
  -framework CoreAudio \
  -framework CoreGraphics \
  -o "$STAGE_DIR/Contents/MacOS/PetIsland"

if [[ ! -f "AppIcon.icns" ]]; then
  python3 render_icon.py
fi
cp AppIcon.icns "$STAGE_DIR/Contents/Resources/AppIcon.icns"

cat > "$STAGE_DIR/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>PetIsland</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.PetIsland</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>PetIsland</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>PetIsland uses System Audio access solely to detect the live beat and BPM of native music players so your pet can react to your music.</string>
    <key>NSAudioCaptureUsageDescription</key>
    <string>PetIsland captures audio only from native desktop music players to detect the live beat and BPM so your pet can react to your music.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>PetIsland checks currently playing track info from Apple Music or Spotify so your pet can match your song's mood.</string>
</dict>
</plist>
EOF

# Sign with a stable identifier requirement so macOS Privacy & Security (TCC)
# keeps permissions valid across future rebuilds instead of binding to a per-build cdhash.
codesign --force --deep --sign - -r='designated => identifier "com.local.PetIsland"' "$STAGE_DIR" >/dev/null 2>&1 || true
rm -rf "$APP_DIR"
mv "$STAGE_DIR" "$APP_DIR"
touch "$APP_DIR"

echo "Built $PWD/$APP_DIR"
