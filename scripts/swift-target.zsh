# Sourced by both builds before framework flags are appended.
# The macOS 27 command line tools may lack the SwiftUI macros used by that SDK.
SWIFT_EXTRA_ARGS=(-target "${ARCH}-apple-macos${MIN_MACOS}")
for p in \
  "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins" \
  "$(xcode-select -p 2>/dev/null)/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins"; do
  if [[ -d "$p" ]]; then
    SWIFT_EXTRA_ARGS+=(-plugin-path "$p")
    return 0
  fi
done
if [[ -z "${SDKROOT:-}" && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
  SWIFT_EXTRA_ARGS+=(-sdk "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk")
fi
