#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"

micpro_app_version=$(tr -d '[:space:]' < VERSION)
micpro_build_number=$(git rev-list --count HEAD 2>/dev/null || echo 1)
micpro_git_revision=$(git rev-parse --short HEAD 2>/dev/null || echo source)
if [[ -n "$(git status --porcelain 2>/dev/null || true)" ]]; then
  micpro_git_revision="${micpro_git_revision}-dirty"
fi

APP_BUNDLE="build/Mic Pro Powerpack.app"
BUNDLE_ID="com.yigitkonur.mic-pro-powerpack"
EXECUTABLE_NAME="MicProPowerpack"
ARCH="${MICPRO_ARCH:-$(uname -m)}"
MIN_MACOS="15.0"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$APP_BUNDLE/Contents/Frameworks" "$APP_BUNDLE/Contents/Library/Audio/Plug-Ins/HAL" logs

# Build and verify our MIT CoreAudio HAL AudioServerPlugIn virtual mic driver (MicProHiFiAudio.driver).
MICPRO_DRIVER_VERSION="${micpro_app_version}" \
MICPRO_DRIVER_BUILD="${micpro_build_number}" \
MICPRO_SIGN_ID="${MICPRO_SIGN_IDENTITY:-}" \
MICPRO_KEYCHAIN="${MICPRO_KEYCHAIN:-}" \
MICPRO_ADHOC="${MICPRO_ADHOC:-0}" \
  ./Driver/build-driver.sh
ditto "build/MicProHiFiAudio.driver" "$APP_BUNDLE/Contents/Library/Audio/Plug-Ins/HAL/MicProHiFiAudio.driver"

if [[ -f "Resources/AppIcon.icns" ]]; then
  cp "Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

SPARKLE_DIR="${MICPRO_SPARKLE_DIR:-build/vendor/sparkle-2.11.0}"
SPARKLE_FEED_URL="${MICPRO_SPARKLE_FEED_URL:-https://insta360micpro.com/appcast.xml}"
SPARKLE_PUBLIC_KEY="${MICPRO_SPARKLE_PUBLIC_KEY:-1DHllYv4K44JJ4ylQkF1nVfFZmIgan3z55rh6lhsYzw=}"
HAS_SPARKLE=0
if [[ -d "${SPARKLE_DIR}/Sparkle.framework" ]]; then
  HAS_SPARKLE=1
elif [[ "${MICPRO_REQUIRE_SPARKLE:-0}" == "1" ]]; then
  echo "error: Sparkle.framework not found at ${SPARKLE_DIR} (run scripts/fetch-sparkle.sh first)" >&2
  exit 1
fi

SWIFT_EXTRA_ARGS=(-target "${ARCH}-apple-macos${MIN_MACOS}")
if [[ "$HAS_SPARKLE" == "1" ]]; then
  SWIFT_EXTRA_ARGS+=(-F "$SPARKLE_DIR" -framework Sparkle -Xlinker -rpath -Xlinker "@executable_path/../Frameworks")
fi
for p in \
  "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins" \
  "$(xcode-select -p 2>/dev/null)/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins"; do
  if [[ -d "$p" ]]; then
    SWIFT_EXTRA_ARGS+=(-plugin-path "$p")
    break
  fi
done
if [[ -z "${SDKROOT:-}" && ${#SWIFT_EXTRA_ARGS[@]} -eq 2 && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
  SWIFT_EXTRA_ARGS+=(-sdk "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk")
fi

swiftc -O -j "$(sysctl -n hw.ncpu)" \
  "${SWIFT_EXTRA_ARGS[@]}" \
  -module-cache-path build/module-cache \
  Sources/*.swift \
  -framework Accelerate \
  -framework AppKit \
  -framework AudioToolbox \
  -framework AVFoundation \
  -framework Carbon \
  -framework Charts \
  -framework CoreBluetooth \
  -framework CoreAudio \
  -framework IOBluetooth \
  -framework ServiceManagement \
  -framework SwiftUI \
  -o "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE_NAME"

swiftc -O \
  -target "${ARCH}-apple-macos${MIN_MACOS}" \
  -module-cache-path build/module-cache \
  Sources/DeviceConfig.swift \
  Sources/SystemBattery.swift \
  scripts/BatteryReader/main.swift \
  -framework IOBluetooth \
  -o "$APP_BUNDLE/Contents/MacOS/MicProBatteryReader"

# Bundle liblc3.dylib inside Contents/Frameworks so DMG users need zero Homebrew dependencies.
LIBLC3_SRC="${MICPRO_LIBLC3_PATH:-}"
if [[ -z "$LIBLC3_SRC" ]]; then
  for candidate in \
    /opt/homebrew/opt/liblc3/lib/liblc3.dylib \
    /opt/homebrew/lib/liblc3.dylib \
    /usr/local/opt/liblc3/lib/liblc3.dylib \
    /usr/local/lib/liblc3.dylib; do
    if [[ -f "$candidate" ]]; then
      LIBLC3_SRC="$candidate"
      break
    fi
  done
fi
if [[ -n "$LIBLC3_SRC" && -f "$LIBLC3_SRC" ]]; then
  cp -L "$LIBLC3_SRC" "$APP_BUNDLE/Contents/Frameworks/liblc3.dylib"
  chmod 755 "$APP_BUNDLE/Contents/Frameworks/liblc3.dylib"
  install_name_tool -id "@executable_path/../Frameworks/liblc3.dylib" "$APP_BUNDLE/Contents/Frameworks/liblc3.dylib"
  echo "Bundled liblc3.dylib from $LIBLC3_SRC"
elif [[ "${MICPRO_REQUIRE_LIBLC3:-0}" == "1" ]]; then
  echo "error: liblc3.dylib not found (install via 'brew install liblc3' or set MICPRO_LIBLC3_PATH)" >&2
  exit 1
else
  echo "warning: liblc3.dylib not found; 48 kHz LC3 decoding will look for Homebrew liblc3 at runtime" >&2
fi

if [[ "$HAS_SPARKLE" == "1" ]]; then
  ditto "${SPARKLE_DIR}/Sparkle.framework" "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
  echo "Bundled Sparkle.framework from ${SPARKLE_DIR}"
fi

SPARKLE_PLIST_BLOCK=""
if [[ "$HAS_SPARKLE" == "1" ]]; then
  SPARKLE_PLIST_BLOCK="<key>SUFeedURL</key><string>${SPARKLE_FEED_URL}</string>
<key>SUPublicEDKey</key><string>${SPARKLE_PUBLIC_KEY}</string>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUScheduledCheckInterval</key><integer>86400</integer>"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
<key>CFBundleExecutable</key><string>${EXECUTABLE_NAME}</string>
<key>CFBundleName</key><string>Mic Pro Powerpack</string>
<key>CFBundleDisplayName</key><string>Mic Pro Powerpack</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>${micpro_app_version}</string>
<key>CFBundleVersion</key><string>${micpro_build_number}</string>
<key>MicProGitRevision</key><string>${micpro_git_revision}</string>
<key>LSMinimumSystemVersion</key><string>${MIN_MACOS}</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSUIElement</key><true/>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Mic Pro Powerpack connects to your Insta360 Mic Pro over Bluetooth to read telemetry, adjust live TX settings, stream 48 kHz LC3 audio, download recordings, and update the 6-color E-Ink display.</string>
<key>NSBluetoothPeripheralUsageDescription</key><string>Mic Pro Powerpack connects to your Insta360 Mic Pro over Bluetooth to read telemetry and control transmitter settings.</string>
<key>NSMicrophoneUsageDescription</key><string>Mic Pro Powerpack records short microphone clips inside the Audio Quality Comparison Studio so you can compare 48 kHz Hi-Fi against standard Bluetooth or your Mac's built-in microphone.</string>
<key>NSAudioCaptureUsageDescription</key><string>Mic Pro Powerpack monitors active audio devices to protect your live sessions and route 48 kHz wireless audio cleanly.</string>
${SPARKLE_PLIST_BLOCK}
</dict></plist>
PLIST

# Strip Finder metadata / extended attributes before code signing so strict/notary verification never trips.
xattr -cr "$APP_BUNDLE" 2>/dev/null || true

sign_sparkle_nested() {
  local sign_id="$1"
  shift
  local sparkle_fw="$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
  [[ -d "$sparkle_fw" ]] || return 0
  local vdir="$sparkle_fw/Versions/B"
  codesign --force "$@" --sign "$sign_id" "$vdir/XPCServices/Installer.xpc"
  codesign --force "$@" --sign "$sign_id" "$vdir/XPCServices/Downloader.xpc"
  codesign --force "$@" --sign "$sign_id" "$vdir/Autoupdate"
  codesign --force "$@" --sign "$sign_id" "$vdir/Updater.app"
  codesign --force "$@" --sign "$sign_id" "$sparkle_fw"
}

if [[ -n "${MICPRO_SIGN_IDENTITY:-}" ]]; then
  KEYCHAIN_ARGS=()
  if [[ -n "${MICPRO_KEYCHAIN:-}" ]]; then
    KEYCHAIN_ARGS=(--keychain "$MICPRO_KEYCHAIN")
  fi
  sign_sparkle_nested "$MICPRO_SIGN_IDENTITY" --options runtime --timestamp "${KEYCHAIN_ARGS[@]}"
  if [[ -d "$APP_BUNDLE/Contents/Library/Audio/Plug-Ins/HAL/MicProHiFiAudio.driver" ]]; then
    codesign --force --options runtime --timestamp "${KEYCHAIN_ARGS[@]}" \
      --sign "$MICPRO_SIGN_IDENTITY" \
      "$APP_BUNDLE/Contents/Library/Audio/Plug-Ins/HAL/MicProHiFiAudio.driver"
  fi
  if [[ -f "$APP_BUNDLE/Contents/Frameworks/liblc3.dylib" ]]; then
    codesign --force --options runtime --timestamp "${KEYCHAIN_ARGS[@]}" \
      --sign "$MICPRO_SIGN_IDENTITY" \
      "$APP_BUNDLE/Contents/Frameworks/liblc3.dylib"
  fi
  codesign --force --options runtime --timestamp "${KEYCHAIN_ARGS[@]}" \
    --identifier "${BUNDLE_ID}.battery" \
    --sign "$MICPRO_SIGN_IDENTITY" \
    "$APP_BUNDLE/Contents/MacOS/MicProBatteryReader"
  codesign --force --options runtime --timestamp "${KEYCHAIN_ARGS[@]}" \
    --entitlements entitlements.plist \
    --sign "$MICPRO_SIGN_IDENTITY" \
    "$APP_BUNDLE"
  codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
  if [[ -d "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework" ]]; then
    sparkle_vdir="$APP_BUNDLE/Contents/Frameworks/Sparkle.framework/Versions/B"
    for member in "$sparkle_vdir/XPCServices/Installer.xpc" "$sparkle_vdir/XPCServices/Downloader.xpc" "$sparkle_vdir/Autoupdate" "$sparkle_vdir/Updater.app" "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"; do
      codesign --verify --deep --strict "$member"
    done
  fi
elif [[ "${MICPRO_ADHOC:-0}" == "1" || ! -f ".signing/MicPro.keychain-db" ]]; then
  sign_sparkle_nested - --timestamp=none
  if [[ -d "$APP_BUNDLE/Contents/Library/Audio/Plug-Ins/HAL/MicProHiFiAudio.driver" ]]; then
    codesign --force --sign - --timestamp=none "$APP_BUNDLE/Contents/Library/Audio/Plug-Ins/HAL/MicProHiFiAudio.driver"
  fi
  if [[ -f "$APP_BUNDLE/Contents/Frameworks/liblc3.dylib" ]]; then
    codesign --force --sign - --timestamp=none "$APP_BUNDLE/Contents/Frameworks/liblc3.dylib"
  fi
  codesign --force --sign - --timestamp=none "$APP_BUNDLE/Contents/MacOS/MicProBatteryReader"
  codesign --force --sign - --timestamp=none "$APP_BUNDLE"
  codesign --verify --deep --strict "$APP_BUNDLE"
else
  python3 scripts/sign-app.py "$APP_BUNDLE"
fi

echo "Built $APP_BUNDLE (v${micpro_app_version}, build ${micpro_build_number}, rev ${micpro_git_revision}, target ${ARCH}-macos${MIN_MACOS})"
