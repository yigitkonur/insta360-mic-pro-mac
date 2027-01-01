#!/bin/zsh
# Standalone development bundles. Nothing here is installed or added to the release app.
set -euo pipefail
cd "${0:A:h}/.."

ARCH="${MICPRO_ARCH:-$(uname -m)}"
MIN_MACOS=15.0
source scripts/swift-target.zsh
lib="${MICPRO_LIBLC3_PATH:-}"
if [[ -z "$lib" ]]; then
  for path_to_lib in /opt/homebrew/{opt/liblc3/lib,lib}/liblc3.dylib /usr/local/{opt/liblc3/lib,lib}/liblc3.dylib; do
    if [[ -f "$path_to_lib" ]]; then
      lib="$path_to_lib"
      break
    fi
  done
fi
if [[ ! -f "$lib" ]]; then
  echo "Set MICPRO_LIBLC3_PATH or install liblc3 to build the probe." >&2
  exit 1
fi

function build_bundle() {
  local name="$1" bundle="build/$1.app"
  shift
  local contents="$bundle/Contents"
  rm -rf "$bundle"
  mkdir -p "$contents/MacOS"
  local usage
  if [[ "$name" == MicProTapProbe ]]; then
    usage='<key>NSBluetoothAlwaysUsageDescription</key><string>Stream from the paired Mic Pro for the live input test.</string>'
    mkdir -p "$contents/Frameworks" "$contents/Helpers"
    swiftc -O -parse-as-library -strict-concurrency=complete -warnings-as-errors \
      "${SWIFT_EXTRA_ARGS[@]}" -module-cache-path build/module-cache \
      Sources/AudioRouting.swift Sources/LockFreeAudioRing.swift Tests/TapProbe/TapMicrophone.swift \
      Tests/TapGuard/TapGuard.swift -o "$contents/Helpers/MicProTapGuard"
    cp -L "$lib" "$contents/Frameworks/liblc3.dylib"
    chmod 755 "$contents/Frameworks/liblc3.dylib"
    install_name_tool -id "@executable_path/../Frameworks/liblc3.dylib" "$contents/Frameworks/liblc3.dylib"
  else
    usage='<key>NSMicrophoneUsageDescription</key><string>Measure live or test audio on Mic Pro 48 kHz without saving it.</string>'
  fi
  cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.yigitkonur.mic-pro-powerpack.dev.${name}</string>
<key>CFBundleName</key><string>${name}</string>
<key>CFBundleExecutable</key><string>${name}</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>${MIN_MACOS}</string>
<key>LSUIElement</key><true/>
<key>NSAudioCaptureUsageDescription</key><string>Test the Mic Pro stream through a Core Audio tap limited to the probe process.</string>
${usage}
</dict></plist>
PLIST
  swiftc -O -j "$(sysctl -n hw.ncpu)" -parse-as-library -strict-concurrency=complete \
    "${SWIFT_EXTRA_ARGS[@]}" -module-cache-path build/module-cache "$@" -o "$contents/MacOS/$name"
  xattr -cr "$bundle"
  if [[ "$name" == MicProTapProbe ]]; then
    codesign --force --sign - --timestamp=none "$contents/Helpers/MicProTapGuard"
    codesign --force --sign - --timestamp=none "$contents/Frameworks/liblc3.dylib"
  fi
  codesign --force --sign - --timestamp=none "$bundle"
  codesign --verify --deep --strict "$bundle"
  echo "Built $contents/MacOS/$name"
}

build_bundle MicProTapReader Sources/AudioRouting.swift Tests/TapReader/*.swift
# Use the production Bluetooth stack, codec and ring with a separate entry point.
sources=(Sources/*.swift)
build_bundle MicProTapProbe "${(@)sources:#Sources/MicProApp.swift}" Tests/TapProbe/*.swift
build/MicProTapProbe.app/Contents/MacOS/MicProTapProbe --self-test
