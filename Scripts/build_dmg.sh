#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/FinSvn.app"
VERSION="${VERSION:-1.0.0}"
VOL_NAME="FinSvn"
DMG_FINAL="$DIST_DIR/FinSvn-${VERSION}.dmg"
DMG_RW="$DIST_DIR/FinSvn-rw.dmg"
STAGE_DIR="$DIST_DIR/dmg-stage"

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "Error: $APP_BUNDLE not found. Run ./Scripts/build.sh first." >&2
  exit 1
fi

echo "==> Preparing drag-and-drop DMG staging directory..."
rm -rf "$STAGE_DIR" "$DMG_RW" "$DMG_FINAL"
mkdir -p "$STAGE_DIR/.background"

cp -R "$APP_BUNDLE" "$STAGE_DIR/FinSvn.app"
ln -s /Applications "$STAGE_DIR/Applications"

echo "==> Generating DMG background image..."
swift "$ROOT_DIR/Scripts/make_dmg_background.swift" "$STAGE_DIR/.background/background.png"

echo "==> Creating temporary read-write DMG..."
hdiutil create \
  -volname "$VOL_NAME" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDRW \
  -fs HFS+ \
  "$DMG_RW"

echo "==> Mounting read-write DMG to configure Finder layout..."
ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$DMG_RW")"
DEVICE="$(echo "$ATTACH_OUT" | awk '/\/Volumes\// {print $1; exit}')"
MOUNT_DIR="$(echo "$ATTACH_OUT" | sed -n 's/.*\(\/Volumes\/.*\)/\1/p' | head -n 1)"

cleanup() {
  if [[ -n "${DEVICE:-}" ]]; then
    hdiutil detach "$DEVICE" -quiet 2>/dev/null || hdiutil detach "$DEVICE" -force -quiet 2>/dev/null || true
  fi
  rm -rf "$STAGE_DIR" "$DMG_RW"
}
trap cleanup EXIT

# Set custom volume icon if AppIcon.icns exists
if [[ -f "$APP_BUNDLE/Contents/Resources/AppIcon.icns" ]]; then
  cp "$APP_BUNDLE/Contents/Resources/AppIcon.icns" "$MOUNT_DIR/.VolumeIcon.icns"
  SetFile -c icnC "$MOUNT_DIR/.VolumeIcon.icns" 2>/dev/null || true
  SetFile -a C "$MOUNT_DIR" 2>/dev/null || true
fi

# Configure Finder icon view layout (skipped gracefully in headless CI without Finder GUI)
if [[ -z "${CI:-}" ]]; then
  osascript <<EOF || true
tell application "Finder"
    tell disk "$VOL_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {220, 140, 880, 540}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 120
        set background picture of viewOptions to file ".background:background.png"
        set position of item "FinSvn.app" of container window to {175, 200}
        set position of item "Applications" of container window to {485, 200}
        close
        open
        update without registering applications
        delay 1
        close
    end tell
end tell
EOF
fi

sync
hdiutil detach "$DEVICE"
DEVICE=""

echo "==> Compressing final DMG: $DMG_FINAL"
hdiutil convert "$DMG_RW" -format UDZO -imagekey zlib-level=9 -o "$DMG_FINAL"

echo "✓ Drag-and-drop DMG ready: $DMG_FINAL"
