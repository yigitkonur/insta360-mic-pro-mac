# Changelog

## 1.0.1 · Signed & Notarized Public Distribution

- **Apple Developer ID signing & Apple Notarization verified end-to-end** on both `Mic Pro Powerpack.app` and `Mic-Pro-Powerpack-v1.0.1.dmg` with stapled tickets (fixes macOS Gatekeeper warning on launch).
- **Hardened `build.sh`, `notarize-release.sh`, and `release.yml`**: strips extended attributes before signing, preserves app bundle signatures via `ditto`, and refuses unsigned fallback on release tags.
- Updated `insta360micpro.com` landing page and interactive 3D walkthrough ready for public distribution.

## 1.0.0 · Mic Pro Powerpack

First notarized public release of **Mic Pro Powerpack** (`com.yigitkonur.mic-pro-powerpack`), built on the MIT foundation of `george-wyy/mic-pro-mac` with a ground-up native macOS SwiftUI interface and full receiver-free wireless stack:

- **Receiver-free 48 kHz LC3 HD Audio** over Bluetooth RFCOMM Port 12 with bundled Apache-2.0 `liblc3.dylib` (zero Homebrew prerequisite for DMG users).
- **Native macOS 14.2+ Core Audio Process Tap Virtual Microphone** (`Insta360 Mic Pro 48 kHz HD`) for Zoom, Google Meet, Chrome, Discord, OBS, and QuickTime — no BlackHole or third-party audio drivers needed.
- **Native SwiftUI Studio & Menu Bar Popover** with progressive disclosure, real-time 18-field TX Settings over warm RFCOMM Port 10, optimistic instant Mute/Rec/Gain/NR updates with serialized command lane, and active-mic capture guardrails.
- **6-Color Spectra E-Ink Studio** with automatic on-device display sync, custom photo/badge/QR composer, optional AI artwork generation (Cloudflare Worker proxy with 1 req/min/IP SQLite Durable Object rate limit), guarded backup-before-upload, and one-click restore.
- **Bluetooth-Only Onboard Recordings Manager** with paginated metadata scan and automatic BLE GATT WAV→OGG transcode bridge verified on FW 2.2.0.4+.
- **Apple Developer ID Signed & Notarized DMG + ZIP**, custom macOS squircle App Icon, zero-config first-launch auto-detection for a single paired TX unit, and GitHub Actions CI/CD.
