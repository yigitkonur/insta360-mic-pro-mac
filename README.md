<div align="center">

<img src="docs/media/brand-logo-3d.png" width="128" height="128" alt="mic pro powerpack 3d logo" />

# mic pro powerpack

**the unofficial, fan-made macos app for insta360 mic pro**

ditch the usb-c receiver dongle. ditch muddy 16 khz bluetooth voice. ditch blackhole. ditch pulling out your phone just to tweak gain or slap fresh art on the collar screen.

[![website](https://img.shields.io/badge/website-insta360micpro.com-111111?style=flat-square)](https://insta360micpro.com)
[![macos 15+](https://img.shields.io/badge/macos-15%2B%20apple%20silicon-2563eb?style=flat-square&logo=apple)](https://github.com/yigitkonur/insta360-mic-pro-mac/releases/latest)
[![ci](https://github.com/yigitkonur/insta360-mic-pro-mac/actions/workflows/ci.yml/badge.svg)](https://github.com/yigitkonur/insta360-mic-pro-mac/actions/workflows/ci.yml)
[![release](https://img.shields.io/github/v/release/yigitkonur/insta360-mic-pro-mac?style=flat-square&color=16834b&label=download)](https://github.com/yigitkonur/insta360-mic-pro-mac/releases/latest)
[![license: mit](https://img.shields.io/badge/license-mit-f59e0b?style=flat-square)](LICENSE)

[**visit insta360micpro.com**](https://insta360micpro.com) · [**download latest for mac**](https://insta360micpro.com/download) · [visual artifacts](#visual-artifacts) · [install in 10 seconds](#install-in-10-seconds) · [sponsored by fast talk](https://fast.talk)

<br />

<a href="https://insta360micpro.com">
  <img src="docs/media/website/hero-3d-overview.webp" alt="mic pro powerpack interactive 3d website at insta360micpro.com" width="900" />
</a>

</div>

> **Unofficial fan-made project:** Mic Pro Powerpack was built purely for fun and shared free for fellow Mic Pro owners. It has **no affiliation, endorsement, partnership, or commercial interest** with Insta360 (Arashi Vision Inc.). “Insta360” and “Mic Pro” are trademarks of their respective owners.

<div align="center">

<img src="docs/media/powerpack-tour.gif" alt="mic pro powerpack full macos swiftui walkthrough" width="900" />

</div>

---

## wtf does this actually unlock?

out of the box, pairing an insta360 mic pro straight to your mac over bluetooth is kinda tragic — macos falls back to crunchy 16 khz walkie-talkie hands-free audio, gives you zero control over the mic's onboard dsp, won't let you pull onboard recordings without a cable, and leaves that gorgeous 6-color spectra e-ink screen frozen forever unless you grab your phone.

**mic pro powerpack** speaks the mic's real bluetooth protocols (rfcomm port 10, rfcomm port 12 lc3, and ble gatt) natively in swiftui — signed with an apple developer id, notarized by apple, and bundled with `liblc3.dylib` so you don't even need homebrew.

| feature | stock macos bluetooth | mic pro powerpack |
|---|---|---|
| **wireless audio quality** | crunchy 16 khz hfp phone audio | **receiver-free 48 khz / 96 kbps lc3 hd audio** straight over bluetooth |
| **zoom / meet / discord / obs** | stuck on 16 khz hfp & distorts airpods max | **bundled universal coreaudio hal virtual mic** (`Insta360 Mic Pro - 48 kHz Hi-Fi`) — one-click install, zero blackhole, zero airpods distortion |
| **live tx dsp settings** | none (grab your phone) | **all 18 live settings** — mute, rec, gain, nr, voice tone, pickup pattern, 32-bit float, low-cut, led, haptics |
| **6-color e-ink screen** | frozen unless you use the mobile app | **live on-device sync + photo / badge / qr composer + ai prompt-to-e-ink art** with auto backup & restore |
| **onboard recordings** | plug in usb-c cable | **browse & pull recordings over bluetooth only** (including fw 2.2.0.4+ ble wav→ogg transcode) |
| **setup, gatekeeper & updates** | — | **apple notarized `.dmg`**, `liblc3.dylib` bundled inside, **sparkle 2 auto-updates** with ed25519 signing & release notes |

---

## 48 khz wireless hd audio + real coreaudio virtual mic (zero airpods distortion)

no usb-c receiver. no blackhole. no rogue audio kernel extensions.

mic pro powerpack opens the transmitter's hidden bluetooth rfcomm port 12 (`FC EF FD F1`), decodes the full-bandwidth **48 khz / 96 kbps lc3** stream on a dedicated real-time queue using bundled apache-2.0 `liblc3`, and feeds its own signed, universal MIT **CoreAudio HAL AudioServerPlugIn** (`MicProHiFiAudio.driver`) to expose a true system-wide input-only microphone called **`Insta360 Mic Pro - 48 kHz Hi-Fi`**.

install once with one click and pick **`Insta360 Mic Pro - 48 kHz Hi-Fi`** inside fast talk, zoom, google meet, chrome, discord, obs, or quicktime — your airpods max stay crisp in stereo a2dp with zero bluetooth distortion. you also get **smart ready** + **fast talk instant** wake modes, always-on **hear myself** & **record 5s test**, and a built-in **16 khz vs 48 khz** / dual-mic **compare quality** studio with live `vDSP` fft spectrum curves.

<div align="center">
<img src="docs/media/hd-audio-live.gif" alt="live 48 khz lc3 hd audio stream and native core audio tap virtual mic" width="880" />
</div>

---

## 6-color spectra e-ink studio (yes, with ai art)

your mic pro has a real 6-color e-ink display (black, white, yellow, red, blue, green) sitting right on your collar. powerpack syncs whatever's currently on the mic automatically, lets you drop any photo, whip up a custom badge or qr code, or just type a prompt like *"cyberpunk neon cat wearing studio headphones"* and watch it quantize and dither into razor-sharp 240×208 6-color spectra e-ink art.

every upload automatically backs up your current display first and verifies the full hardware readback — one click in the inspector restores any previous backup whenever you want.

<div align="center">
<img src="docs/media/eink-studio-demo.gif" alt="6-color spectra e-ink ai studio generating cyberpunk cat and retro studio mic art" width="880" />
</div>

> **privacy & rate limit note:** the app never hits the network unless you explicitly click **generate** in e-ink studio. ai prompts go through a tiny stateless cloudflare worker (`workers/eink-ai-proxy/`) enforcing **1 request/min per ip** via sqlite durable objects — zero api keys shipped inside the app, and you can point settings at your own self-hosted worker url anytime.

---

## lives in your menu bar, opens into a native mac studio

built to feel like the macos team actually made it — progressive disclosure in the menu bar popover, instant optimistic toggles backed by a serialized bluetooth command lane (no more weird "mic didn't accept" collisions), and all 18 real transmitter attributes in one clean window (`⌃⌥M`).

<table>
<tr>
<td width="38%" align="center">
<img src="docs/media/menubar-popover.png" alt="native macos menu bar popover" width="320" />
<br />
<sub><b>menu bar popover</b> — instant mute, rec, gain, nr, live monitor, audio routing & voice profiles</sub>
</td>
<td width="62%" align="center">
<img src="docs/media/mic-settings.png" alt="all 18 live tx settings" width="540" />
<br />
<sub><b>all 18 live tx settings</b> — voice profiles, tone, pure vocals, pickup pattern, auto gain, low-cut, 32-bit float, leds & haptics</sub>
</td>
</tr>
</table>

---

## pull onboard recordings over pure bluetooth

forgot your usb-c cable? no stress. browse all onboard recordings right over bluetooth in a sortable macos table, search by timestamp, and download straight to your mac — **originals are never deleted from the mic**.

on newer firmware (like `2.2.0.4`), live wav→ogg transcoding temporarily switches the mic into opus mode (which drops classic bluetooth); powerpack automatically hands the transfer over to corebluetooth ble gatt, verifies crc16 + ogg crc32 + eos integrity, and cleanly restores your mic back to wav mode when done.

<div align="center">
<img src="docs/media/recordings-bluetooth.png" alt="bluetooth-only onboard recordings table" width="880" />
</div>

---

## visual artifacts

all macos app demos, screenshots, and interactive 3d website visuals live right inside [`docs/media/`](docs/media/) and [`website/public/media/3d/`](website/public/media/3d/) so anyone can inspect, remix, or share them freely.

<table>
<tr>
<td width="50%" align="center">
<a href="https://insta360micpro.com"><img src="docs/media/website/exploded-anatomy.webp" alt="interactive exploded 3d mic pro hardware view" width="440" /></a>
<br />
<sub><b>exploded 3d hardware anatomy</b> — interactive layer-by-layer tour on <a href="https://insta360micpro.com/#anatomy">insta360micpro.com</a></sub>
</td>
<td width="50%" align="center">
<a href="https://insta360micpro.com"><img src="docs/media/website/hero-3d-recordings.webp" alt="wireless bluetooth recordings 3d hero mode" width="440" /></a>
<br />
<sub><b>cable-free recordings stage</b> — live 3d onboarding tour at <a href="https://insta360micpro.com">insta360micpro.com</a></sub>
</td>
</tr>
<tr>
<td width="50%" align="center">
<a href="https://insta360micpro.com/#ecosystem"><img src="docs/media/website/app-ecosystem.webp" alt="compatible mac apps ecosystem" width="440" /></a>
<br />
<sub><b>works in every mac app</b> — zoom, meet, obs, discord, slack, descript &amp; fast talk</sub>
</td>
<td width="50%" align="center">
<a href="https://fast.talk"><img src="docs/media/website/fasttalk-3d.webp" alt="sponsored by fast talk 3d dictation showcase" width="440" /></a>
<br />
<sub><b>sponsored by fast talk</b> — clear wireless mic pro voice typing at <a href="https://fast.talk">fast.talk</a></sub>
</td>
</tr>
</table>

<details>
<summary>view 3d social card &amp; 3-step visual overview</summary>
<br />
<p align="center">
<img src="docs/media/website/how-it-works.webp" alt="three steps to clear wireless audio on mac" width="860" />
</p>
<p align="center">
<img src="docs/media/website/share-card.png" alt="insta360micpro.com 3d share card" width="720" />
</p>
</details>

---

## install in 10 seconds

### option 1: grab the `.dmg` (recommended)

1. head to [**insta360micpro.com/download**](https://insta360micpro.com/download) (or [**releases → latest**](https://github.com/yigitkonur/insta360-mic-pro-mac/releases/latest)) and grab the latest `Mic-Pro-Powerpack-v*.dmg` (apple developer id signed &amp; notarized).
2. drag **`Mic Pro Powerpack.app`** into `/Applications` and launch it — the studio window opens right up, and built-in **sparkle 2 auto-updates** keep you current with release notes (check manually anytime via **Mic Pro Powerpack → Check for Updates…** or **Settings → General**).
3. make sure your `Insta360 Mic Pro TX` is paired in **system settings → bluetooth** — powerpack auto-detects it on first launch (no terminal config needed when you have one paired mic!).
4. when you want live settings / e-ink / recordings for the first time, single-press the physical power button on your mic to authorize mac control.

> **requirements:** apple silicon mac running **macos 15.0 sequoia or newer** (tested on sequoia 15, tahoe 26, and macos 27). zero gatekeeper nagging, zero homebrew needed (`liblc3.dylib` is signed & bundled inside `Contents/Frameworks/`).

### option 2: build from source

```bash
git clone https://github.com/yigitkonur/insta360-mic-pro-mac.git
cd insta360-mic-pro-mac
brew install liblc3

# run all offline swift protocol tests + worker tests
python3 scripts/test-public.py
node --test workers/eink-ai-proxy/test/worker.test.mjs

# build & ad-hoc sign locally (bundles liblc3.dylib automatically)
MICPRO_ADHOC=1 ./build.sh
open "build/Mic Pro Powerpack.app"
```

if you own multiple insta360 mic pro transmitters and want to pin a specific unit:

```bash
python3 scripts/configure-device.py --list
python3 scripts/configure-device.py --address AA:BB:CC:DD:EE:FF --suffix ABC123
```

---

## local cli for nerds & agents

running `Mic Pro Powerpack.app` also exposes a strictly local, filesystem-scoped cli (`./micpro`, zero network ports!) so you can script your mic from raycast, stream deck, hammerspoon, or coding agents:

```bash
# live json status (battery, connection, lc3 state, all 18 tx fields)
./micpro status

# read or mutate any of the 18 live tx settings
./micpro settings-get
./micpro settings-set --group tx_common --field gain_db --value 4
./micpro settings-set --group tx_common --field tone --value warm

# spin up the native 48 khz virtual mic or record a 10s 48 khz wav clip
./micpro virtual-mic --subaction start
./micpro lc3-record --seconds 10 --out ~/Desktop/voice-check.wav

# locate your mic with rapid led strobe or haptic buzz
./micpro blink --duration 0.2
./micpro vibrate

# render any png into 6-color spectra e-ink art, back up, or upload
./micpro wallpaper-backup
./micpro wallpaper-render --image art.png --out preview.png --label "ON AIR"
./micpro recordings-list --transport bluetooth
```

---

## real talk & hardware notes

- **verified live hardware:** built and battle-tested on real insta360 mic pro tx units running firmware `2.0.2.4` and `2.2.0.4`. other firmware revisions may tweak attribute bytes — every write does preflight readback verification and never leaves your mic half-written.
- **super pointing & noise canceling:** on fw `2.2.0.4`, when **pickup pattern** is set to `directional (super pointing)`, the mic's own firmware locks ai noise canceling. powerpack detects that and explains it cleanly instead of silently failing.
- **classic hfp vs. 48 khz lc3:** the transmitter's dsp can't stream 16 khz hfp and 48 khz port 12 lc3 at the same time. powerpack checks `CoreAudio` before starting lc3 and warns you if another app is actively capturing hfp.
- **100% local & open:** zero analytics, zero background recording, zero telemetry, zero hidden network calls. read [PRIVACY.md](PRIVACY.md) for the exact boundaries.

---

## credits & respect

massive love to the shoulders this powerpack stands on:

- **[george-wyy/mic-pro-mac](https://github.com/george-wyy/mic-pro-mac)** (mit license) — the original open-source macos client foundation: rfcomm port 10 control, battery telemetry, guarded wallpaper backup/upload/restore state machines, recording transfer protocol, and local agent bridge.
- **[yigitkonur/reverse-engineering-insta360-mic](https://github.com/yigitkonur/reverse-engineering-insta360-mic)** — clean-room protocol research for `FE EF` framing, all 18 tx attributes, 6-color e-ink packing, and rfcomm port 12 48 khz lc3 audio decoding.
- **[google/liblc3](https://github.com/google/liblc3)** (apache-2.0) — the rock-solid lc3 audio decoder bundled inside the app.
- **[sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle)** (mit license) — native macos auto-updater verifying ed25519-signed release archives with in-app release notes.

mit licensed — see [LICENSE](LICENSE) and [ACKNOWLEDGEMENTS.md](ACKNOWLEDGEMENTS.md).

**trademark & independence notice:** mic pro powerpack is an independent, unofficial, fan-made open-source project built purely for fun. it has no affiliation, endorsement, sponsorship, or commercial relationship with insta360 (arashi vision inc.). “insta360” and “mic pro” are trademarks of their respective owners. live interactive site at [insta360micpro.com](https://insta360micpro.com), sponsored by [fast talk](https://fast.talk).
