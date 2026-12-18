# Changelog

## 1.3.2 · Live Settings While Streaming & Zero-Crackle 48 kHz Pipeline

- **Zero-crackle 48 kHz wireless pipeline & upgraded HAL driver**: eliminated rare pops and single-sample clicks across Bluetooth ACL bursts and macOS Tahoe 192-frame cycles by adding a contiguous writer sample cursor + bracketed 1-sample smoothing + `kAudioDeviceClockAlgorithmRaw` / 128-frame safety offset in `MicProHiFiAudio.driver`, upgrading `LockFreeAudioRing` to a 150 ms sawtooth-centered buffer with critically damped PI-controlled 4-point Hermite cubic ASRC (`±1000 ppm`, true anti-windup) and 5 ms lookahead fade reserve, wiring native `liblc3` Packet Loss Concealment (PLC) on corrupted or skipped frames, and holding a `.latencyCritical` App Nap activity assertion during streaming.
- **Edit all 18 Mic Settings live — even in Fast Talk Instant & during active calls**: decoupled Port 10 control locking from Port 12 48 kHz LC3 streaming (verified live concurrently on FW 2.2.0.4+), fixed the 1-second infinite re-lock loop in **Fast Talk Instant** mode with explicit Pause/Resume and a 6-second sliding editing lease, added fast automatic Port 10 recovery (0.85s fresh reopen on `tx_more` stalls, warm-channel reuse for reads, and dedicated background write queues so stalled RFCOMM sockets never freeze the main thread), and resolved macOS helper bundle IDs to readable app names.
- **Transparent live status & stream diagnostics**: added a native Apple HIG banner across **Mic Settings**, **Overview**, **E-Ink Studio**, and the **Menu Bar Popover** showing exactly which app is capturing and whether settings apply live or why a control is paused, fixed misleading `"48 kHz HD Live"` standby subtitles, and exposed live Buffer (ms), Clock Lock (ppm), Underruns, and PLC counters inside **HD Audio → Driver & Stream Details**.

## 1.3.1 · Swift 6 Concurrency Hardening, Click-Free Audio & Native macOS UI Polish

- **Click-free real-time audio & rock-solid Bluetooth sessions**: upgraded `LockFreeAudioRing` to strict single-writer SPSC atomics with 5 ms anti-click fades on both stereo virtual mic and mono **Hear Myself** paths, fixed a 4.5s timeout hang in **Compare Quality**, prevented concurrent Port 10 writes from clobbering active commands or leaking continuations, and guarded 48 kHz RFCOMM Port 12 sessions against stale channel callbacks.
- **Native macOS Tahoe UI & HIG polish**: eliminated unreadable disabled prominent blue buttons across all 8 views, fixed E-Ink Studio dock clipping when the Display Inspector is open (`ViewThatFits`), gave **Settings** adaptive per-tab window sizing so **Check for Updates…** never clips and tabs never leave empty voids, upgraded **Battery** to an isolated 24-hour Swift Chart with hover inspection, added clear offline banners/copy in **HD Audio** & **Compare Quality**, and added reliable `Space` / `←` / `→` keyboard controls to the waveform player.
- **Zero-warning active Swift 6 concurrency & modular architecture**: decomposed the monolithic `SwiftUIStore` into focused domain modules, moved 18 Hz live audio meters into isolated leaf views, replaced repeating raw timers with thread-safe `WeakRunLoopTimer` + deterministic `deinit` cleanup, and reached zero Swift 6 strict-concurrency warnings across all active runtime and SwiftUI files.

## 1.3.0 · Real 48 kHz CoreAudio Virtual Mic, AirPods Max Fix & Quality Studio

- **True system-wide 48 kHz Virtual Microphone (`Insta360 Mic Pro - 48 kHz Hi-Fi`)**: replaced the legacy Core Audio Process Tap workaround with a signed, notarized, universal MIT CoreAudio HAL plug-in (`MicProHiFiAudio.driver`) bundled inside the app with one-click install/update/uninstall. Appears as a pure input-only 48 kHz microphone across Fast Talk, Zoom, Meet, Discord, OBS, and QuickTime — zero Screen Recording prompts, zero speaker clutter, and verified glitch-free across macOS 26 Tahoe 192-frame Bluetooth IO cycles.
- **Eliminated AirPods Max & Bluetooth headphone distortion**: routed 48 kHz LC3 over clean Bluetooth ACL (eliminating Classic HFP eSCO slot starvation and 2–3s SCO teardown glitches), moved LC3 decoding off the main thread onto a dedicated real-time queue with a lock-free 30 ms jitter ring buffer, paused 30-second RFCOMM Port 10 polling during active voice capture, automatically brought the Studio window back to front after driver install, and auto-switched Mac Default Input to `Insta360 Mic Pro - 48 kHz Hi-Fi` on connect (with automatic restore on disconnect).
- **Native macOS Grouped-Form HD Audio & Always-On Sound Check**: redesigned HD Audio as a clean macOS System Settings-style grouped Form with toolbar mode switching (`48 kHz Mic` / `Compare Quality`), a calm standby voice meter that animates only during real capture, **Smart Ready** + **Fast Talk Instant Mode**, and **Hear Myself** / **Record 5s Test** that keep working live even while apps are capturing from the Virtual Mic.
- **Dual-Mode Audio Quality Comparison Studio**: compare **16 kHz Standard Bluetooth vs 48 kHz Hi-Fi** on the same Mic Pro (powered by raw CoreAudio `IOProc` capture with automatic HFP release countdown), or record **two microphones simultaneously** (`Mic Pro 48 kHz` vs `MacBook Pro Microphone` / `AirPods Max`), with loudness-matched instant A/B toggle playback and a live `vDSP` FFT frequency spectrum chart (`0–24 kHz`).
- **Comprehensive macOS SwiftUI Polish**: eliminated the E-Ink dock vertical seam and mid-word prompt truncation, kept `Upload to Mic Pro` and `Export` toolbar labels visible, parsed onboard recording filenames into readable titles with file sizes, replaced blank flat-gray E-Ink previews with a crisp matte E-Ink dial, added `⌘1–⌘6` + `⇧⌘H/M/R` menu shortcuts, and refined all 6 views + Menu Bar Popover.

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
