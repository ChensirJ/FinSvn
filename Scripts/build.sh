#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/FinSvn.app"
APPEX_BUNDLE="$APP_BUNDLE/Contents/PlugIns/FinSvnFinderSync.appex"
INSTALL=false
SIGN_IDENTITY="${SIGN_IDENTITY:-}"

for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=true ;;
    --adhoc) SIGN_IDENTITY="-" ;;
  esac
done

echo "==> Building FinSvn (Release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
ARCH="$(uname -m)"
SDK_PATH="$(xcrun --show-sdk-path --sdk macosx)"

echo "==> Assembling FinSvn.app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"
mkdir -p "$APPEX_BUNDLE/Contents/MacOS"

cp "$BIN_DIR/FinSvn" "$APP_BUNDLE/Contents/MacOS/FinSvn"
cp "$ROOT_DIR/Resources/FinSvn-Info.plist" "$APP_BUNDLE/Contents/Info.plist"

echo "==> Generating AppIcon.icns..."
ICONSET_DIR="$DIST_DIR/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
swift "$ROOT_DIR/Scripts/generate_icon.swift" "$ICONSET_DIR" "$ROOT_DIR/Resources/AppIcon.png"
iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "==> Compiling FinSvnFinderSync.appex..."
swiftc \
  -O \
  -parse-as-library \
  -module-name FinSvnFinderSync \
  -target "${ARCH}-apple-macosx13.0" \
  -sdk "$SDK_PATH" \
  -application-extension \
  -framework Cocoa \
  -framework FinderSync \
  -Xlinker -e -Xlinker _NSExtensionMain \
  "$ROOT_DIR/Sources/FinSvnCore/"*.swift \
  "$ROOT_DIR/Sources/FinSvnFinderSync/FinderSync.swift" \
  -o "$APPEX_BUNDLE/Contents/MacOS/FinSvnFinderSync"

cp "$ROOT_DIR/Resources/FinderSync-Info.plist" "$APPEX_BUNDLE/Contents/Info.plist"

# Auto-detect signing identity if not explicitly set
if [[ -z "$SIGN_IDENTITY" ]]; then
  DETECTED_ID="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Apple Development" | sed -E 's/.*"([^"]+)".*/\1/' || true)"
  if [[ -n "$DETECTED_ID" ]]; then
    SIGN_IDENTITY="$DETECTED_ID"
  else
    SIGN_IDENTITY="-"
  fi
fi

echo "==> Code signing with identity: $SIGN_IDENTITY"
codesign --force --sign "$SIGN_IDENTITY" \
  --entitlements "$ROOT_DIR/Resources/FinderSync.entitlements" \
  --options runtime \
  "$APPEX_BUNDLE" 2>/dev/null || \
codesign --force --sign "$SIGN_IDENTITY" \
  --entitlements "$ROOT_DIR/Resources/FinderSync.entitlements" \
  "$APPEX_BUNDLE"

codesign --force --sign "$SIGN_IDENTITY" \
  --entitlements "$ROOT_DIR/Resources/FinSvn.entitlements" \
  --options runtime \
  "$APP_BUNDLE" 2>/dev/null || \
codesign --force --sign "$SIGN_IDENTITY" \
  --entitlements "$ROOT_DIR/Resources/FinSvn.entitlements" \
  "$APP_BUNDLE"

echo "==> Verifying code signature..."
codesign --verify --deep --strict "$APP_BUNDLE"
echo "✓ Built successfully: $APP_BUNDLE"

if [[ "$INSTALL" == "true" ]]; then
  echo "==> Installing to /Applications/FinSvn.app..."
  rm -rf /Applications/FinSvn.app
  cp -R "$APP_BUNDLE" /Applications/FinSvn.app
  pluginkit -a /Applications/FinSvn.app/Contents/PlugIns/FinSvnFinderSync.appex || true
  pluginkit -e use -i com.finsvn.app.FinderSync || true
  echo "✓ Installed to /Applications/FinSvn.app and registered Finder Sync Extension!"
fi
