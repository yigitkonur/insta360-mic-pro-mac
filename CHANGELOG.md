# Changelog

## 1.2.0 · Guided Connection Tutorial & Instant Connect Feedback

- **Interactive "Turn On Your Mic Pro" connection tutorial**: clicking **Connect Microphone** while your transmitter is powered off, asleep, linked to your phone, or not yet paired now opens a clean step-by-step macOS guide (with an animated **⏻** power-button hardware illustration, **Try Again**, and one-click **Bluetooth Settings…**) instead of silently timing out.
- **Instant connecting feedback & faster offline detection**: every Connect button across Overview, Mic Settings, Recordings, and the Menu Bar Popover now shows a live `Connecting…` spinner immediately, fails promptly when the mic is off instead of stalling for 10+ seconds, and auto-dismisses the guide the moment your Mic Pro powers on.
- **Compact Menu Bar connection coach & manual `?` guide button**: get the same quick power-on & pairing steps right inside the Menu Bar Popover without leaving your current app.

## 1.1.0 · Sparkle Auto-Updates & Reliable Window Launch

- **Fixed silent app launch & Finder reopen**: launching **Mic Pro Powerpack.app** directly from `/Applications`, Spotlight, or Raycast now opens the Studio window immediately in front (while Login Item auto-starts remain quietly in the menu bar), and clicking the app again reliably brings the window back via `applicationShouldHandleReopen`.
- **Built-in Sparkle 2.11.0 auto-updates with in-app changelog**: automatic daily update checks, Ed25519 signature verification via `https://insta360micpro.com/appcast.xml`, formatted HTML release notes right inside the update sheet, and **Check for Updates…** in the App Menu, Menu Bar Popover, and Settings → General.
- **Inside-out Developer ID + Apple Notarization** across `Sparkle.framework` XPC helpers (`Installer.xpc`, `Downloader.xpc`, `Autoupdate`, `Updater.app`), bundled `liblc3.dylib`, and the app bundle.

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
