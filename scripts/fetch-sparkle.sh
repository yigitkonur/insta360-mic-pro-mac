#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."

SPARKLE_VERSION="${MICPRO_SPARKLE_VERSION:-2.11.0}"
SPARKLE_SHA256="${MICPRO_SPARKLE_SHA256:-34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e}"
VENDOR_DIR="build/vendor/sparkle-${SPARKLE_VERSION}"
ARCHIVE_PATH="build/vendor/Sparkle-${SPARKLE_VERSION}.tar.xz"
URL="https://github.com/sparkle-project/Sparkle/releases/download/${SPARKLE_VERSION}/Sparkle-${SPARKLE_VERSION}.tar.xz"

if [[ -d "${VENDOR_DIR}/Sparkle.framework" && -x "${VENDOR_DIR}/bin/sign_update" ]]; then
  echo "Sparkle ${SPARKLE_VERSION} ready at ${VENDOR_DIR}"
  exit 0
fi

mkdir -p "$VENDOR_DIR"
echo "Downloading Sparkle ${SPARKLE_VERSION}..."
curl -fsSL "$URL" -o "$ARCHIVE_PATH"

ACTUAL_SHA=$(shasum -a 256 "$ARCHIVE_PATH" | awk '{print $1}')
if [[ -n "$SPARKLE_SHA256" && "$ACTUAL_SHA" != "$SPARKLE_SHA256" ]]; then
  echo "error: Sparkle ${SPARKLE_VERSION} SHA-256 mismatch: expected ${SPARKLE_SHA256}, got ${ACTUAL_SHA}" >&2
  rm -f "$ARCHIVE_PATH"
  exit 1
fi

tar -xJf "$ARCHIVE_PATH" -C "$VENDOR_DIR"
rm -f "$ARCHIVE_PATH"

if [[ ! -d "${VENDOR_DIR}/Sparkle.framework" ]]; then
  echo "error: Sparkle.framework missing after extraction in ${VENDOR_DIR}" >&2
  exit 1
fi

echo "Sparkle ${SPARKLE_VERSION} verified (sha256=${ACTUAL_SHA}) at ${VENDOR_DIR}"
