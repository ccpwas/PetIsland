#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="PetIsland"
VOL_NAME="PetIsland Installer"
DMG_OUT="PetIsland-Installer.dmg"
RW_DMG="PetIsland-rw.dmg"

if [[ ! -d "${APP_NAME}.app" ]]; then
  ./build_app.sh
fi

python3 render_dmg_bg.py

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR" "$RW_DMG"' EXIT

cp -R "${APP_NAME}.app" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"
mkdir -p "$STAGE_DIR/.background"
cp dmg_background.png "$STAGE_DIR/.background/background.png"

# Optional custom volume icon on the mounted DMG
if [[ -f "AppIcon.icns" ]]; then
  cp AppIcon.icns "$STAGE_DIR/.VolumeIcon.icns"
fi

rm -f "$RW_DMG" "$DMG_OUT"

echo "Creating read-write DMG..."
hdiutil create \
  -srcfolder "$STAGE_DIR" \
  -volname "$VOL_NAME" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -size 32m \
  "$RW_DMG"

echo "Mounting DMG to configure Finder installer layout..."
MOUNT_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
DEVICE="$(echo "$MOUNT_OUT" | awk '/^\/dev\// {print $1; exit}')"
MOUNT_DIR="/Volumes/${VOL_NAME}"

# Mark custom volume icon flag if SetFile is present
if command -v SetFile >/dev/null 2>&1 && [[ -f "$MOUNT_DIR/.VolumeIcon.icns" ]]; then
  SetFile -a C "$MOUNT_DIR" || true
fi

# Configure classic macOS drag-to-Applications Finder window layout
osascript << EOF || true
tell application "Finder"
    tell disk "${VOL_NAME}"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set bounds of container window to {260, 180, 860, 588}
        set theViewOptions to the icon view options of container window
        set arrangement of theViewOptions to not arranged
        set icon size of theViewOptions to 96
        set text size of theViewOptions to 12
        set background picture of theViewOptions to file ".background:background.png"
        set position of item "${APP_NAME}.app" of container window to {155, 195}
        set position of item "Applications" of container window to {445, 195}
        update without registering applications
        delay 2
        close
    end tell
end tell
EOF

sync
sleep 1
hdiutil detach "$DEVICE" -quiet || hdiutil detach "$DEVICE" -force

echo "Compressing final read-only DMG..."
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_OUT"

echo "Built $PWD/$DMG_OUT"
