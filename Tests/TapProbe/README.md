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

Pair the Mic Pro and finish device selection and authorization in the regular app. Return it from phone mode if needed, then quit the app and keep the transmitter connected to the Mac over Bluetooth. The probe checks the configured target before each start. The build also runs `--self-test` to check the retry rules without connecting to Bluetooth or publishing a device.

If a client starts listening to the old Bluetooth input as soon as its preferences open, run the following first. Select **Mic Pro 48 kHz** in that client and close preferences. This mode publishes a silent input for 90 seconds without connecting to the transmitter. Stop it with Control-C before the live run.

```sh
build/MicProTapProbe.app/Contents/MacOS/MicProTapProbe --prepare 90
```

Start the live probe in one terminal. Leave it running throughout the client checks.

```sh
build/MicProTapProbe.app/Contents/MacOS/MicProTapProbe --live 2400
```

In a second terminal, inspect the device. Once the live probe reports increasing packet counts, open the input 50 times in the independent reader. Check the summary because `open -W` does not propagate the reader's exit code.

```sh
build/MicProTapReader.app/Contents/MacOS/MicProTapReader --inspect
report=$(mktemp -t micpro-live)
open -g -n -W --stdout "$report" build/MicProTapReader.app --args --live 50
cat "$report"
grep -Fx 'summary mode=live_audio_opens passed=50 failed=0 total=50' "$report"
rm -f "$report"
```

Each open measures the first nonzero sample and checks 500 ms of audio after a 50 ms warmup. It rejects missing buffers, non-finite values, silence, RMS below -100 dBFS and zero runs longer than 30 ms. These measurements cannot establish speech recognition or first-syllable accuracy. Neither process saves audio.

Select **Mic Pro 48 kHz** inside each client. Keep the system output unchanged. The live probe uses the existing port 12 wake command, decoder and packet loss concealment. It watches both Bluetooth endpoints because even an alert sent to the transmitter can start the 16 kHz hands-free profile (HFP). It reports a warning when system sounds use the transmitter.

The tap stays published during an HFP conflict. The probe waits for three continuous idle seconds before starting LC3. If no packets arrive after HFP release, it retries once after four seconds. A stall in an established stream with idle HFP gets one restart per run. Unrelated failures end the test. The summary reports `continuity=FAIL` on collisions, restarts, missing audio, decode or packet errors, concealment or ring overruns and underruns. A recovered stream still fails the uninterrupted session check.

| Check | Evidence required before replacing the driver |
| --- | --- |
| Fast Talk Dev | 50 consecutive dictations with intact first syllables and one continuous Bluetooth session. Repeat after 30 idle minutes. |
| QuickTime Player, Zoom and Google Meet | Confirm intelligible speech in each app. Record any extra permissions needed by that client. |
| Output isolation | Check silence with zero readers, during capture and after closing the reader. Switch between speakers and headphones. Confirm music continues over AirPods. |
| Lifecycle | Confirm that a second probe cannot displace the first and the device disappears after shutdown. Compare CPU, memory, battery and latency with the existing always-on mode on the same Mac. |

A tone test only measures the software path. Keep the shipping driver and hold the release until real dictation and client checks pass.
