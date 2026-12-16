#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."

VERSION=$(tr -d '[:space:]' < VERSION)
APP_BUNDLE="build/Mic Pro Powerpack.app"
DIST_DIR="dist"
ZIP_PATH="${DIST_DIR}/Mic-Pro-Powerpack-v${VERSION}.zip"
DMG_PATH="${DIST_DIR}/Mic-Pro-Powerpack-v${VERSION}.dmg"

if [[ -z "${MICPRO_SIGN_IDENTITY:-}" ]]; then
  echo "error: MICPRO_SIGN_IDENTITY is required (e.g. 'Developer ID Application: ...')" >&2
  exit 1
fi
if [[ -z "${ASC_KEY_PATH:-}" || -z "${ASC_KEY_ID:-}" || -z "${ASC_ISSUER_ID:-}" ]]; then
  echo "error: ASC_KEY_PATH, ASC_KEY_ID, and ASC_ISSUER_ID are required for Apple notarization" >&2
  exit 1
fi
if [[ ! -f "$ASC_KEY_PATH" ]]; then
  echo "error: ASC_KEY_PATH does not exist: $ASC_KEY_PATH" >&2
  exit 1
fi

mkdir -p "$DIST_DIR"
rm -f "$ZIP_PATH" "$DMG_PATH" "${DIST_DIR}/SHA256SUMS.txt"

echo "==> 1/6 Building & Developer-ID signing Mic Pro Powerpack.app (v${VERSION})..."
./scripts/fetch-sparkle.sh
MICPRO_REQUIRE_LIBLC3=1 MICPRO_REQUIRE_SPARKLE=1 ./build.sh

echo "==> 2/6 Archiving .app for Apple Notary submission..."
ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "==> 3/6 Submitting .app archive to Apple Notary Service..."
xcrun notarytool submit "$ZIP_PATH" \
  --key "$ASC_KEY_PATH" \
  --key-id "$ASC_KEY_ID" \
  --issuer "$ASC_ISSUER_ID" \
  --wait

echo "==> 4/6 Stapling notarization ticket to Mic Pro Powerpack.app & rebuilding ZIP..."
xcrun stapler staple "$APP_BUNDLE"
xcrun stapler validate "$APP_BUNDLE"
rm -f "$ZIP_PATH"
ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "==> 5/6 Packaging & notarizing DMG..."
DMG_STAGING=$(mktemp -d "${TMPDIR:-/tmp}/micpro-dmg-XXXXXX")
trap 'rm -rf "$DMG_STAGING"' EXIT
ditto "$APP_BUNDLE" "$DMG_STAGING/Mic Pro Powerpack.app"

CREATED_WITH_CREATE_DMG=0
if command -v create-dmg >/dev/null 2>&1 && [[ "${MICPRO_SKIP_CREATE_DMG:-0}" != "1" ]]; then
  if create-dmg \
    --volname "Mic Pro Powerpack" \
    --volicon "Resources/AppIcon.icns" \
    --window-pos 200 120 \
    --window-size 600 400 \
    --icon-size 100 \
    --icon "Mic Pro Powerpack.app" 165 190 \
    --hide-extension "Mic Pro Powerpack.app" \
    --app-drop-link 435 190 \
    --no-internet-enable \
    "$DMG_PATH" \
    "$DMG_STAGING"; then
    CREATED_WITH_CREATE_DMG=1
  else
    echo "warning: create-dmg failed in this session; falling back to hdiutil" >&2
    rm -f "$DMG_PATH"
  fi
fi

if [[ "$CREATED_WITH_CREATE_DMG" != "1" ]]; then
  ln -s /Applications "$DMG_STAGING/Applications"
  hdiutil create \
    -volname "Mic Pro Powerpack" \
    -srcfolder "$DMG_STAGING" \
    -ov \
    -format UDZO \
    "$DMG_PATH"
fi

KEYCHAIN_ARGS=()
if [[ -n "${MICPRO_KEYCHAIN:-}" ]]; then
  KEYCHAIN_ARGS=(--keychain "$MICPRO_KEYCHAIN")
fi
codesign --force --timestamp "${KEYCHAIN_ARGS[@]}" \
  --sign "$MICPRO_SIGN_IDENTITY" \
  "$DMG_PATH"

xcrun notarytool submit "$DMG_PATH" \
  --key "$ASC_KEY_PATH" \
  --key-id "$ASC_KEY_ID" \
  --issuer "$ASC_ISSUER_ID" \
  --wait

xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"

echo "==> 6/6 Verifying Gatekeeper & generating SHA-256 checksums..."
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
spctl -a -vvv -t exec "$APP_BUNDLE"
spctl -a -vvv -t open --context context:primary-signature "$DMG_PATH"

(
  cd "$DIST_DIR"
  shasum -a 256 "Mic-Pro-Powerpack-v${VERSION}.dmg" "Mic-Pro-Powerpack-v${VERSION}.zip" > SHA256SUMS.txt
)
cat "${DIST_DIR}/SHA256SUMS.txt"
echo "DONE: Notarized & stapled release artifacts ready in ${DIST_DIR}/"
