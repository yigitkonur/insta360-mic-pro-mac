# Check the driverless 48 kHz input

This experiment runs separately from Mic Pro Powerpack. It leaves the installed HAL driver alone. Its two development bundles live under `build/` and stay out of the release app.

The producer renders only the test signal or the live LC3 stream. Its process tap stays muted even with no readers. The public aggregate has a stable device UID and contains one tap with a fresh UUID each run. No hardware subdevices are attached. A small helper inside the producer waits for it to exit. If the producer crashes, the helper checks the UUID, source processes and aggregate composition before removing abandoned objects. It never takes over a pre-existing device. If both processes die together, inspect Audio MIDI Setup for a leftover test aggregate before retrying.

## Test the audio path on a Mac

Build on macOS 15 or later with Swift 6, Python 3 and liblc3. Set `MICPRO_LIBLC3_PATH` to the dylib if it lives outside the usual Homebrew folders. Run these commands from the repository root in a logged-in desktop session.

```sh
./scripts/build-tap-probe.sh
./scripts/test-tap-probe.sh 1
./scripts/test-tap-probe.sh 50
```

The probe decodes a 1 kHz LC3 test packet and feeds the production ring every 30 ms. A second process opens **Mic Pro 48 kHz** by its exact UID. It checks the format, waits through 50 ms of startup audio, and measures the next 200 ms for level, frequency and gaps. The script compares the default input, output and system sound routes before, during and after the run. It also checks that the input disappears on exit.

The script launches the reader as an app through LaunchServices. Running its executable directly from a terminal can produce silent buffers even when a desktop app gets audio. If the reader reports silence, note the app's permission prompt and the reported RMS. macOS may require System Audio Recording permission for the reader. The probe never requests a global mix. Stop the test immediately if the tone reaches a speaker or headphones.

The script also checks whether macOS allows this input to become the system default. Exit 3 means that this check failed but the tone, route and cleanup checks passed. On a Mac running macOS 27.3.1 the device appeared in AVFoundation, Fast Talk Dev and QuickTime Player, yet Core Audio reported `canDefault=0` and `writable=false`. The script never changes a default to test this. Exit 1 indicates a setup, audio or cleanup failure. Exit 2 indicates invalid arguments.

## Test with a transmitter

Pair the Mic Pro and finish device selection and authorization in the regular app. Return it from phone mode if needed, then quit the app and keep the transmitter connected to the Mac over Bluetooth. The probe checks the configured target before starting. Start the probe in one terminal and inspect it in another.

```sh
build/MicProTapProbe.app/Contents/MacOS/MicProTapProbe --live 2400
```

```sh
build/MicProTapReader.app/Contents/MacOS/MicProTapReader --inspect
```

Select **Mic Pro 48 kHz** inside each client. Keep the system output unchanged. The live probe uses the existing port 12 wake command, decoder and packet loss concealment. It runs continuously for the requested number of seconds or until Control-C. It saves no audio. If the connection drops, this test ends so the failure is visible.

| Check | Evidence required before replacing the driver |
| --- | --- |
| Fast Talk Dev | 50 consecutive dictations with intact first syllables and one continuous Bluetooth session. Repeat after 30 idle minutes. |
| QuickTime Player, Zoom and Google Meet | Confirm intelligible speech in each app. Record any extra permissions needed by that client. |
| Output isolation | Check silence with zero readers, during capture and after closing the reader. Switch between speakers and headphones. Confirm music continues over AirPods. |
| Lifecycle | Confirm that a second probe cannot displace the first and the device disappears after shutdown. Compare CPU, memory, battery and latency with the existing always-on mode on the same Mac. |

A tone test only measures the software path. Keep the shipping driver and hold the release until real dictation and client checks pass.
