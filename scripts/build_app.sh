#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="NeatMac"
CONFIG="${1:-release}"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
SIGN_IDENTITY="${NEATMAC_SIGN_IDENTITY:-}"

echo "==> Building $APP_NAME ($CONFIG)..."
cd "$ROOT_DIR"
swift build -c "$CONFIG" --arch arm64

BIN_PATH="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: Binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

echo "==> Signing $APP_BUNDLE..."
ENTITLEMENTS="$ROOT_DIR/Resources/NeatMac.entitlements"
if [[ -z "$SIGN_IDENTITY" ]]; then
    # Auto-detect a stable local signing identity so macOS TCC permissions persist across rebuilds
    for candidate in "NeatMac Local Dev" "Apple Development" "Developer ID Application"; do
        MATCHED="$(security find-identity -v -p codesigning 2>/dev/null | grep -F "$candidate" | head -n 1 | sed -E 's/.*"([^"]+)".*/\1/' || true)"
        if [[ -n "$MATCHED" ]]; then
            SIGN_IDENTITY="$MATCHED"
            break
        fi
    done
fi

if [[ -n "$SIGN_IDENTITY" ]] && security find-identity -v -p codesigning 2>/dev/null | grep -Fq "$SIGN_IDENTITY"; then
    codesign --force --deep --options runtime --entitlements "$ENTITLEMENTS" --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
    echo "Signed with stable identity: $SIGN_IDENTITY"
else
    codesign --force --deep --identifier "com.neatmac.app" --entitlements "$ENTITLEMENTS" --sign - "$APP_BUNDLE"
    echo "Signed with ad-hoc signature (tip: create a local 'NeatMac Local Dev' code-signing cert in Keychain Access to keep TCC permissions across rebuilds)."
fi

echo "==> Done: $APP_BUNDLE"
