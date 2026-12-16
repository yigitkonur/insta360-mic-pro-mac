# Acknowledgements & Sources

Mic Pro Powerpack builds directly on MIT-licensed open-source work and clean-room protocol research:

- **[george-wyy/mic-pro-mac](https://github.com/george-wyy/mic-pro-mac)** (MIT License, Copyright (c) 2026 Mic Pro Mac contributors): foundational macOS menu bar app architecture, RFCOMM Port 10 control, battery/charging telemetry, guarded E-Ink wallpaper backup/upload/restore state machines, Bluetooth recording download engine, and local Agent CLI bridge.
- **[yigitkonur/reverse-engineering-insta360-mic](https://github.com/yigitkonur/reverse-engineering-insta360-mic)**: `FE EF` framing documentation, 18-field TX attribute schema, 6-color Spectra E-Ink rendering, RFCOMM Port 12 (`FC EF FD F1`) 48 kHz / 96 kbps LC3 audio stream decoding, Core Audio Process Tap native virtual microphone, BLE GATT WAV→OGG transcode bridge for FW 2.2.0.4+, and native SwiftUI redesign.
- **[google/liblc3](https://github.com/google/liblc3)** (Apache-2.0, bundled inside `Contents/Frameworks/liblc3.dylib`): 48 kHz / 10 ms LC3 audio decoding.
- **[sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle)** (MIT License, bundled inside `Contents/Frameworks/Sparkle.framework`): native macOS software update engine with Ed25519 signature verification and release notes UI.

No vendor firmware, official APK binaries, official wallpapers, or private device identities are included. Insta360 and Mic Pro are trademarks of their respective owners.
