# Sources — Swift & SwiftUI Rules

## Concurrency & Lifecycle
- **Zero-warning active bar**: Keep `swiftc -typecheck -strict-concurrency=complete -target arm64-apple-macos15.0` at **0 warnings** across all SwiftUI, store, audio, and active Bluetooth files (legacy AppKit `EdgeDock.swift`, `ControlPanel.swift`, `InteractiveSerialTest.swift` are isolated).
- **Timers & observers**: Never use raw repeating `Timer` in `@Observable` stores or controllers; use `WeakRunLoopTimer` (`ConcurrencySupport.swift`), keep teardown handles inside an `OSAllocatedUnfairLock`, and invalidate/cancel deterministically in `deinit`.
- **Date formatting**: Never allocate `DateFormatter`/`ISO8601DateFormatter` in view bodies or static globals; use thread-safe `Date.FormatStyle` / `Date.ISO8601FormatStyle`.
- **IOBluetooth & CoreAudio delegates**:
  - Import IOBluetooth as `@preconcurrency import IOBluetooth` and verify channel identity (`=== current` or atomic `activeChannelToken` + `sessionGeneration`) before mutating state or closing channels.
  - In `Port10DirectSession.start(...)`, mutate session fields and `asyncCompletion` **only after** all busy/handoff/connection guards pass so concurrent callers never clobber in-flight writes or leak `CheckedContinuation`.
  - Pass already-resolved `IOBluetoothDevice` via `SendableBox` to background open/close queues; never re-enumerate `SystemBattery.device()` off-main or treat `nil` as `kIOReturnSuccess`.
  - Verify `ObjectIdentifier(player)` in `AVAudioPlayerDelegate.audioPlayerDidFinishPlaying` so stale callbacks never stop a newly started clip.
  - Never call `IOBluetoothRFCOMMChannel.writeSync` on the main thread OR `writeAsync` (macOS `IOBluetooth` dispatches `writeAsync`'s `CFWriteStreamWrite` onto `dispatch_get_main_queue()`, which can freeze the UI for 75s on a stalled RFCOMM socket). Always run `writeSync` on a dedicated background serial `DispatchQueue`, and call `setDelegate(nil)` before `close()` with >=350 ms teardown delay before reopening the same DLCI.
  - Port 10 and Port 12 coexist concurrently on FW 2.2.0.4+: never gate TX settings writes on `!lc3Active`. Handle FW 2.2.0.4's occasional `tx_more` (`0x1012`) stall during Port 12 streaming via fast channel reopen (`Port10DirectSession.reopenFreshChannelForCurrentSession()`).
  - Keep `CoreAudioInputRecorder` IO/file teardown separate from `finish(.failure(...))` so timeouts never short-circuit on `finished == true`.
- **Real-time audio (`LockFreeAudioRing.swift`)**: Strict SPSC single-writer ownership — producer writes only `writeIndex`; consumer owns `readIndex` and `primed` (`Atomic<Bool>`). Never allocate, lock, or call Swift/ObjC runtime inside audio IOProcs; hold `ProcessInfo.beginActivity([.userInitiated, .latencyCritical])` while streaming in `.accessory` mode; size Virtual Mic pre-roll (`7,200` samples = 150 ms, sawtooth-centered `6,480` target) above measured Bluetooth ACL bursts (>105 ms) with gentle PI-Hermite ASRC (`omega_n = 0.015`, anti-windup) + 5 ms lookahead fade reserve + native `liblc3` PLC.

## Architecture & Performance
- **Modular store**: Keep `MicProStore` split by domain (`SwiftUIStoreModels.swift`, `LocalWAVPlayer.swift`, `MicProStore+*.swift`) rather than growing a monolith. When adding/splitting Swift files, update explicit file lists in `scripts/test-public.py`.
- **Isolate high-frequency state**: Keep 18 Hz live meters (`LC3LiveMeterModel`) and Swift Charts hover state (`BatteryHourlyChartSection`) inside dedicated leaf views so rapid updates never invalidate parent `Form` or `MenuBarExtra` trees.
- **Bounded caches**: Key file caches (e.g., `WaveformPeakCache`) by `(path, params, fileSize, mtime)` with a strict entry cap.
- **No double-writes per tick**: Coalesce `syncFromProbe` updates so each `@Observable` property is written at most once per cycle.

## Apple HIG & macOS 26/27 Tahoe UI
- **Disabled prominent buttons**: Never pair `.buttonStyle(.borderedProminent)` directly with `.disabled(true)` — Tahoe renders unreadable blue-on-blue capsules. Always use `.prominentWhenEnabled(_:tint:)` (`SwiftUIStyleHelpers.swift`).
- **Narrow layouts**: Use `ViewThatFits(in: .horizontal)` for dense toolbars/docks (like `EInkStudioView` with Inspector open) and ensure `sidebarMin + centerMin + inspectorWidth <= windowMinWidth` (`860pt`).
- **Settings window**: Give `TabView` per-tab `preferredHeight` so no tab clips bottom controls (`Check for Updates…`) or leaves dead vertical voids; persist debounced text fields on `.onSubmit`, `.task(id:)` (skipping initial unchanged value), and `.onDisappear`, with inline URL validation.
- **Focus & shortcuts**: Use `PhaseAnimator` (not `@State` + `.repeatForever`) for pulsing status rings; respect `@Environment(\.accessibilityReduceMotion)`; use `.monospacedDigit()` for counters; never advertise a shortcut in `.help(...)` unless wired; verify `.focusable()` + `.onKeyPress` never hijacks `TextField` input.
- **Swift Charts**: Anchor X-axis domains to whole intervals and pass explicit `AxisValueLabel(anchor: .leading / .top)` to prevent runtime stdout warnings.
- **Honest offline copy**: When Bluetooth is disconnected, show an explicit offline banner/caption with a Connect action rather than instructing users to click disabled controls.
- **LSUIElement focus**: After `SecurityAgent` password prompts or Settings open, call `NSApp.setActivationPolicy(.regular)`, `NSApp.activate(ignoringOtherApps: true)`, and `orderFrontRegardless()`; match Settings windows by active tab title (`General`, `Quick Access`, `AI Artwork`, `Diagnostics`, `Settings`).
- **Visual sign-off**: Inspect rebuilt Dark + Light Mode screenshots (and confirm empty stdout/stderr) before calling UI changes done.
