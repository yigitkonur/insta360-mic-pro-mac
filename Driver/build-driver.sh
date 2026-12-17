#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."

DRIVER_VERSION="${MICPRO_DRIVER_VERSION:-$(tr -d '[:space:]' < VERSION)}"
DRIVER_BUILD="${MICPRO_DRIVER_BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
BUNDLE_NAME="MicProHiFiAudio"
OUT_DIR="build"
DEST="${OUT_DIR}/${BUNDLE_NAME}.driver"
MIN_MACOS="15.0"

rm -rf "$DEST"
mkdir -p "$DEST/Contents/MacOS" "$OUT_DIR"

ARCH_FLAGS=()
if [[ "${MICPRO_UNIVERSAL_DRIVER:-1}" == "1" ]]; then
  ARCH_FLAGS=(-arch arm64 -arch x86_64)
else
  ARCH_FLAGS=(-arch "${MICPRO_ARCH:-$(uname -m)}")
fi

echo "Building ${BUNDLE_NAME}.driver ${DRIVER_VERSION} (${DRIVER_BUILD})..."
clang -std=c11 "${ARCH_FLAGS[@]}" -mmacosx-version-min="${MIN_MACOS}" \
  -DMICPRO_DRIVER_VERSION="\"${DRIVER_VERSION}\"" \
  -Wall -Wextra -Werror -O2 -bundle \
  Driver/MicProHiFiDriver.c Driver/MicProAudioCore.c \
  -framework CoreAudio -framework CoreFoundation \
  -o "$DEST/Contents/MacOS/${BUNDLE_NAME}"

cat > "$DEST/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>${BUNDLE_NAME}</string>
  <key>CFBundleIdentifier</key>
  <string>com.yigitkonur.mic-pro-powerpack.audio-driver</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${BUNDLE_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>BNDL</string>
  <key>CFBundleShortVersionString</key>
  <string>${DRIVER_VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${DRIVER_BUILD}</string>
  <key>AudioServerPlugIn_IsSandboxSafe</key>
  <true/>
  <key>CFPlugInFactories</key>
  <dict>
    <key>8B4E19A2-3C7F-4D28-9E61-4A72F8C150D3</key>
    <string>MicProHiFiDriver_Create</string>
  </dict>
  <key>CFPlugInTypes</key>
  <dict>
    <key>443ABAB8-E7B3-491A-B985-BEB9187030DB</key>
    <array>
      <string>8B4E19A2-3C7F-4D28-9E61-4A72F8C150D3</string>
    </array>
  </dict>
</dict>
</plist>
PLIST

# Sign with Developer ID Application if available (required by macOS Tahoe Gatekeeper for HAL plug-ins), else ad-hoc.
SIGN_ID=""
if [[ "${MICPRO_ADHOC:-0}" != "1" ]]; then
  SIGN_ID="${MICPRO_SIGN_ID:-${DEVELOPER_ID_APPLICATION:-}}"
  if [[ -z "$SIGN_ID" ]]; then
    SIGN_ID=$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1 || true)
  fi
fi

KEYCHAIN_ARGS=()
if [[ -n "${MICPRO_KEYCHAIN:-}" ]]; then
  KEYCHAIN_ARGS=(--keychain "$MICPRO_KEYCHAIN")
fi

if [[ -n "$SIGN_ID" ]]; then
  echo "Signing ${BUNDLE_NAME}.driver with: ${SIGN_ID}"
  codesign --force --options runtime --timestamp "${KEYCHAIN_ARGS[@]}" --sign "$SIGN_ID" "$DEST"
else
  echo "Signing ${BUNDLE_NAME}.driver ad-hoc (set DEVELOPER_ID_APPLICATION for distribution)"
  codesign --force --sign - --timestamp=none "$DEST"
fi
codesign --verify --strict "$DEST"

# Compile & run offline ASan/UBSan test suite + build live HAL probe tool
clang -DMP_TEST -std=c11 -O1 -g -fsanitize=address,undefined -Wall -Wextra -Werror \
  Driver/tests/test_driver.c Driver/MicProAudioCore.c \
  -framework CoreAudio -framework CoreFoundation \
  -o "${OUT_DIR}/test_driver"
"${OUT_DIR}/test_driver"

clang -std=c11 -O2 -Wall -Wextra -Werror \
  Driver/tools/hal_probe.c \
  -framework CoreAudio -framework CoreFoundation \
  -o "${OUT_DIR}/hal_probe"

echo "Built and verified ${DEST}"
