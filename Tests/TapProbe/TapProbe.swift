import AppKit
import CoreAudio
import Darwin
import Foundation
@preconcurrency import IOBluetooth
import Synchronization

private final class Counters: Sendable {
    let packets = Atomic<Int>(0)
    let samples = Atomic<Int>(0)
    func record(_ count: Int) {
        packets.wrappingAdd(1, ordering: .relaxed)
        samples.wrappingAdd(count, ordering: .relaxed)
    }
}

private final class TapProbeHost: Probe, @unchecked Sendable {
    static let appBundleID = "com.yigitkonur.mic-pro-powerpack"
    private static func readHandoffSuppressed() -> Bool {
        let pref = CFPreferencesCopyAppValue("handoffSuppressConnections" as CFString, appBundleID as CFString)
        return (pref as? Bool) ?? (pref as? NSNumber)?.boolValue
            ?? UserDefaults.standard.bool(forKey: "handoffSuppressConnections")
    }
    override init() {
        super.init()
        handoffState = DeviceHandoffState(suppressed: Self.readHandoffSuppressed())
    }
    func refreshHandoffSuppressed() -> Bool {
        let suppressed = Self.readHandoffSuppressed()
        handoffState = DeviceHandoffState(suppressed: suppressed)
        return suppressed
    }
    override func log(_ value: String) { writeLine("[lc3] \(value)", stderr: true) }
    override func refreshBatteryDisplay() {}
}

private final class TapPacketProducer: @unchecked Sendable {
    private let ring: LockFreeAudioRing
    private let packet: [Int16]
    private let counters: Counters
    private let queue = DispatchQueue(label: "com.yigitkonur.micpro.tap-probe-tone", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    init(ring: LockFreeAudioRing, packet: [Int16], counters: Counters) {
        self.ring = ring
        self.packet = packet
        self.counters = counters
    }
    func start() {
        let source = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        source.schedule(deadline: .now(), repeating: .milliseconds(30), leeway: .microseconds(500))
        source.setEventHandler { [weak self] in
            guard let self, self.timer != nil else { return }
            self.packet.withUnsafeBufferPointer {
                if let base = $0.baseAddress { self.ring.pushInt16(base, count: $0.count) }
            }
            self.counters.record(self.packet.count)
        }
        timer = source
        source.resume()
    }
    func stop() {
        queue.sync {
            let active = timer
            timer = nil
            active?.cancel()
        }
    }
}

@MainActor
private final class RunState {
    var done = false
    var reason = "timeout"
    var failed = false
    func finish(_ reason: String, failed: Bool = false) {
        guard !done else { return }
        done = true
        self.reason = reason
        self.failed = failed
        CFRunLoopStop(CFRunLoopGetMain())
    }
}

private func writeLine(_ text: String, stderr: Bool = false) {
    (stderr ? FileHandle.standardError : FileHandle.standardOutput).write(Data((text + "\n").utf8))
}
private func fmt(_ value: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", value) }
private func formatRingSummary(_ s: RingHealthSnapshot) -> String {
    "ring_fill=\(s.fillSamples)(\(fmt(s.fillMilliseconds))ms) drift_ppm=\(fmt(s.estimatedDriftPPM)) underruns=\(s.underrunCount) overrun_trims=\(s.overrunTrimCount)"
}

@main
@MainActor
enum TapProbeMain {
    private enum Mode: String { case live, tone, prepare }
    private static let hfpPollInterval: TimeInterval = 0.25

    private static func readHFPState() -> LiveRetryState.HFPState {
        // An alert on the transmitter's output can start HFP even when its input is idle.
        guard let devices = try? AudioRouting.devices(includeNonDefault: true) else { return .unknown }
        let endpoints = devices.filter { $0.isBluetooth && $0.name.contains(DeviceConfig.serialSuffix) }
        var unknown = false
        for device in endpoints {
            switch AudioRouting.uint32(device.id, selector: kAudioDevicePropertyDeviceIsRunningSomewhere) {
            case 1: return .busy
            case 0: continue
            default: unknown = true
            }
        }
        return unknown ? .unknown : .idle
    }

    private static func checkLiveStartPrerequisites(host: TapProbeHost) -> String? {
        if NSRunningApplication.runningApplications(withBundleIdentifier: TapProbeHost.appBundleID)
            .contains(where: { $0.processIdentifier != getpid() })
        {
            return "Mic Pro Powerpack is already running. Quit it before --live."
        }
        if host.refreshHandoffSuppressed() { return "Microphone is handed off to phone. Return to Mac first." }
        guard DeviceConfig.target != nil else { return "Device target is not configured." }
        guard let device = SystemBattery.device() else { return "Configured Mic Pro is not paired." }
        guard device.isConnected() else { return "Configured Mic Pro is not connected." }
        return nil
    }

    private static func parseMode(_ flag: String) -> Mode? {
        switch flag {
        case "--live": return .live
        case "--tone": return .tone
        case "--prepare": return .prepare
        default: return nil
        }
    }

    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["--self-test"] { exit(runSelfTest()) }
        guard args.count == 2, let mode = parseMode(args[0]),
            let seconds = Double(args[1]), seconds.isFinite, seconds > 0
        else {
            writeLine(
                "ERROR: Usage: TapProbe --live SECONDS | --tone SECONDS | --prepare SECONDS | --self-test (finite SECONDS > 0)",
                stderr: true)
            exit(2)
        }
        exit(run(mode: mode, seconds: seconds))
    }

    private static func run(mode: Mode, seconds: TimeInterval) -> Int32 {
        let modeName = mode.rawValue
        var host: TapProbeHost?
        var tonePacket: [Int16]?
        switch mode {
        case .live:
            let probeHost = TapProbeHost()
            if let error = checkLiveStartPrerequisites(host: probeHost) {
                writeLine("ERROR: \(error)", stderr: true)
                return 1
            }
            host = probeHost
        case .tone:
            do {
                let packet = try TapTestSignal.packet()
                guard !packet.isEmpty else {
                    writeLine("ERROR: TapTestSignal.packet() returned empty packet.", stderr: true)
                    return 1
                }
                tonePacket = packet
            } catch {
                writeLine("ERROR: TapTestSignal.packet() failed: \(error.localizedDescription)", stderr: true)
                return 1
            }
        case .prepare:
            break
        }

        // LC3AudioSession holds a weak reference to its host.
        defer { withExtendedLifetime(host) {} }
        let state = RunState()
        let signals = [(SIGTERM, "SIGTERM"), (SIGINT, "SIGINT"), (SIGHUP, "SIGHUP")].map { sig, label in
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { state.finish("signal:\(label)") } }
            source.resume()
            return source
        }
        defer { signals.forEach { $0.cancel() } }

        // Publish the stable muted 48 kHz tap BEFORE checking HFP or starting LC3.
        let tap = TapMicrophone()
        do { try tap.start() } catch {
            writeLine("ERROR: TapMicrophone.start() failed: \(error.localizedDescription)", stderr: true)
            return 1
        }

        let ring = tap.ring
        let counters = Counters()
        var session: LC3AudioSession?
        var producer: TapPacketProducer?
        var retry = LiveRetryState()
        var phase = "starting"
        var totals = (frames: 0, crc: 0, decode: 0, plc: 0)
        let started = ProcessInfo.processInfo.systemUptime
        let deadline = started + seconds
        var nextHFPPoll = started + hfpPollInterval

        writeLine(
            "START mode=\(modeName) duration=\(fmt(seconds))s tap_name=\"\(TapMicrophone.name)\" tap_uid=\(TapMicrophone.uid) device_id=\(tap.deviceID)"
        )

        func logState(_ next: String, reason: String, at now: TimeInterval) {
            writeLine(
                "STATE mode=\(modeName) elapsed=\(fmt(now - started, 2))s from=\(phase) to=\(next) reason=\(reason) starts=\(retry.starts) collisions=\(retry.collisions) restarts=\(retry.restarts)"
            )
            phase = next
        }

        func apply(_ action: LiveRetryState.Action, at now: TimeInterval) {
            switch action {
            case .none: break
            case .wait(let reason):
                nextHFPPoll = now + hfpPollInterval
                logState("waiting", reason: reason, at: now)
            case .fail(let message):
                state.finish(message, failed: true)
            case .start(let reason):
                guard let host else { return }
                if let error = checkLiveStartPrerequisites(host: host) {
                    state.finish(error, failed: true)
                    return
                }
                retry.recordStart()
                let s = LC3AudioSession(probe: host)
                s.virtualMicSink = { p, n in
                    ring.pushInt16(p, count: n)
                    counters.record(n)
                }
                s.startVirtualMicStream(monitorInHeadphones: false, outputDeviceID: nil)
                guard s.active else {
                    let message = LiveRetryState.sanitizedError(
                        interruption: s.interruption, fallback: s.lastError ?? "LC3AudioSession failed to start.")
                    s.virtualMicSink = nil
                    state.finish(message, failed: true)
                    return
                }
                session = s
                logState("streaming", reason: reason, at: now)
            }
        }

        func teardown(_ s: LC3AudioSession) {
            if s.active { s.stop() }
            s.virtualMicSink = nil
            totals.frames += s.frameCount
            totals.crc += s.crcErrors
            totals.decode += s.decodeErrors
            totals.plc += s.plcFrames
            retry.recordSessionFrames(s.frameCount)
            session = nil
        }

        if mode == .live {
            if let id = try? AudioRouting.current(selector: kAudioHardwarePropertyDefaultSystemOutputDevice),
               AudioRouting.string(id, selector: kAudioObjectPropertyName).contains(DeviceConfig.serialSuffix) {
                writeLine("WARNING: System sounds use the transmitter. Alerts can interrupt 48 kHz audio.")
            }
            apply(retry.initialAction(hfp: readHFPState()), at: started)
        } else if let packet = tonePacket {
            let p = TapPacketProducer(ring: ring, packet: packet, counters: counters)
            p.start()
            producer = p
        }

        var nextHealth = started + 1
        while !state.done && ProcessInfo.processInfo.systemUptime < deadline {
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1))
            if state.done { break }
            let now = ProcessInfo.processInfo.systemUptime
            if mode == .live && (session?.active == false || now >= nextHFPPoll) {
                nextHFPPoll = now + hfpPollInterval
                let hfp = readHFPState()
                if let s = session, !s.active || hfp == .busy {
                    teardown(s)
                    apply(
                        retry.sessionEnded(
                            hfp: hfp, interruption: s.interruption, packets: s.packetCount,
                            error: s.lastError, now: now), at: now)
                } else if retry.waiting {
                    apply(retry.poll(hfp: hfp, now: now), at: now)
                }
                if state.done { break }
            }
            guard now >= nextHealth else { continue }
            nextHealth = now + 1
            do { try tap.checkRunning() } catch {
                state.finish(error.localizedDescription, failed: true)
                break
            }
            var liveStats = ""
            if mode == .live {
                let rms = session.map { fmt($0.latestRMSDB) } ?? "n/a"
                liveStats =
                    " state=\(phase) starts=\(retry.starts) collisions=\(retry.collisions) restarts=\(retry.restarts) frames=\(totals.frames + (session?.frameCount ?? 0)) crc_err=\(totals.crc + (session?.crcErrors ?? 0)) decode_err=\(totals.decode + (session?.decodeErrors ?? 0)) plc=\(totals.plc + (session?.plcFrames ?? 0)) rms_db=\(rms)"
            }
            writeLine(
                "HEALTH mode=\(modeName) elapsed=\(fmt(now - started))s packets=\(counters.packets.load(ordering: .relaxed))\(liveStats) \(formatRingSummary(ring.healthSnapshot))"
            )
        }

        if let s = session {
            if !s.active {
                state.finish(
                    LiveRetryState.sanitizedError(interruption: s.interruption, fallback: s.lastError), failed: true
                )
            }
            teardown(s)
        }
        producer?.stop()
        let finalSnapshot = ring.healthSnapshot
        let finalAvail = ring.availableSamples
        tap.stop()

        let pushedPackets = counters.packets.load(ordering: .relaxed)
        let pushedSamples = counters.samples.load(ordering: .relaxed)
        let continuityPassed =
            mode != .live || retry.continuityPassed(
                failed: state.failed || totals.crc > 0 || totals.decode > 0 || totals.plc > 0
                    || finalSnapshot.overrunTrimCount > 0 || pushedSamples == 0,
                underruns: finalSnapshot.underrunCount)
        let continuityLabel = continuityPassed ? "PASS" : "FAIL"
        let liveTail =
            mode == .live
            ? " frames=\(totals.frames) crc_err=\(totals.crc) decode_err=\(totals.decode) plc=\(totals.plc) starts=\(retry.starts) collisions=\(retry.collisions) successful_sessions=\(retry.successfulSessions) restarts=\(retry.restarts) waiting=\(retry.waiting) continuity=\(continuityLabel)"
            : ""
        writeLine(
            "SUMMARY mode=\(modeName) reason=\(state.reason) elapsed=\(fmt(ProcessInfo.processInfo.systemUptime - started, 2))s packets=\(pushedPackets) pushed_samples=\(pushedSamples)\(liveTail) ring_avail=\(finalAvail) \(formatRingSummary(finalSnapshot))"
        )

        if state.failed {
            writeLine("ERROR: \(state.reason)", stderr: true)
            return 1
        }
        if mode == .live && retry.starts == 0 && !state.reason.hasPrefix("signal:") {
            writeLine("ERROR: Legacy 16 kHz HFP did not become idle before timeout; LC3 was not started.", stderr: true)
            return 1
        }
        if !continuityPassed {
            writeLine(
                "ERROR: Continuity test FAILED (starts=\(retry.starts) collisions=\(retry.collisions) successful_sessions=\(retry.successfulSessions) restarts=\(retry.restarts) waiting=\(retry.waiting) underruns=\(finalSnapshot.underrunCount)).",
                stderr: true)
            return 1
        }
        if state.reason.hasPrefix("signal:") || mode == .prepare { return 0 }
        if pushedSamples == 0 || (mode == .live && totals.frames == 0) {
            let msg =
                mode == .live
                ? "Live audio never arrived before timeout." : "No tone packets were pushed before timeout."
            writeLine("ERROR: \(msg)", stderr: true)
            return 1
        }
        return 0
    }

    private static func runSelfTest() -> Int32 {
        var passed = 0
        var failed = 0
        func check(_ ok: Bool, _ name: String) {
            if ok {
                passed += 1
            } else {
                failed += 1
                writeLine("FAIL: \(name)", stderr: true)
            }
        }
        func isFail(_ action: LiveRetryState.Action) -> Bool {
            if case .fail = action { return true }
            return false
        }
        func end(
            _ s: inout LiveRetryState, _ hfp: LiveRetryState.HFPState, _ why: LC3AudioSession.Interruption?,
            _ pkts: Int, _ t: TimeInterval, _ err: String? = nil
        ) -> LiveRetryState.Action {
            s.sessionEnded(hfp: hfp, interruption: why, packets: pkts, error: err, now: t)
        }
        func started() -> LiveRetryState {
            var s = LiveRetryState()
            _ = s.initialAction(hfp: .idle)
            s.recordStart()
            return s
        }
        func afterBusy(now: TimeInterval = 4) -> LiveRetryState {
            var s = LiveRetryState()
            _ = s.initialAction(hfp: .busy)
            _ = s.poll(hfp: .idle, now: now - 3)
            _ = s.poll(hfp: .idle, now: now)
            s.recordStart()
            return s
        }

        // Continuity gate: clean passes; every invalid state fails.
        var clean = started()
        clean.recordSessionFrames(100)
        check(clean.continuityPassed(failed: false, underruns: 0), "clean_pass")
        check(!clean.continuityPassed(failed: true, underruns: 0), "reject_failed")
        check(!clean.continuityPassed(failed: false, underruns: 1), "reject_underrun")
        check(!LiveRetryState().continuityPassed(failed: false, underruns: 0), "reject_zero_starts")
        check(!started().continuityPassed(failed: false, underruns: 0), "reject_zero_frames")
        var two = clean
        two.recordSessionFrames(10)
        check(!two.continuityPassed(failed: false, underruns: 0), "reject_two_sessions")

        // Real-incident stall: one 3s restart, unknown resets idle, collision keeps budget, second stall fails.
        var stall = clean
        check(end(&stall, .idle, .stalled, 50, 10) == .wait(reason: "stall_retry_wait"), "stall_wait")
        check(!stall.continuityPassed(failed: false, underruns: 0), "reject_waiting")
        check(
            stall.poll(hfp: .unknown, now: 11.5) == .none && stall.poll(hfp: .idle, now: 12) == .none, "stall_unknown")
        check(stall.poll(hfp: .idle, now: 14.75) == .none, "stall_2_75s")
        check(stall.poll(hfp: .idle, now: 15) == .start(reason: "stall_retry"), "stall_3s_idle")
        stall.recordStart()
        stall.recordSessionFrames(40)
        check(!stall.continuityPassed(failed: false, underruns: 0), "stall_continuity_fail")
        check(isFail(end(&stall, .idle, .stalled, 40, 20)), "stall_second_fails")
        check(isFail(end(&stall, .idle, .noFrames, 0, 21)), "post_stall_no_frames")

        var stallBusy = started()
        _ = end(&stallBusy, .idle, .stalled, 20, 10)
        check(
            stallBusy.poll(hfp: .busy, now: 11) == .none && stallBusy.poll(hfp: .busy, now: 11.25) == .none,
            "stall_busy")
        check(stallBusy.collisions == 1 && stallBusy.poll(hfp: .idle, now: 12) == .none, "stall_busy_once")
        check(stallBusy.poll(hfp: .idle, now: 15) == .start(reason: "hfp_idle_restart"), "stall_busy_3s")
        stallBusy.recordStart()
        check(isFail(end(&stallBusy, .idle, .stalled, 20, 20)), "stall_budget_kept")

        // Immediate failures: stall without packets / unknown HFP, initial .noFrames, unrelated error.
        var s0 = started()
        check(isFail(end(&s0, .idle, .stalled, 0, 5)), "stall_no_packets")
        check(isFail(end(&s0, .unknown, .stalled, 10, 5)), "stall_unknown_hfp")
        check(isFail(end(&s0, .idle, .noFrames, 0, 3)), "initial_no_frames")
        check(end(&s0, .idle, nil, 12, 5, "transport closed") == .fail("transport closed"), "unrelated_error")

        // HFP collision wait, 4s wake retry, unknown/busy during wake wait, and client-name stripping.
        var wakePlain = afterBusy()
        check(end(&wakePlain, .idle, .noFrames, 0, 10) == .wait(reason: "no_packets_wake_retry_wait"), "wake_wait")
        check(wakePlain.poll(hfp: .idle, now: 13.75) == .none, "wake_3_75s")
        check(wakePlain.poll(hfp: .idle, now: 14) == .start(reason: "wake_retry"), "wake_4s")
        wakePlain.recordStart()
        check(isFail(end(&wakePlain, .idle, .noFrames, 0, 17)), "wake_second_fails")
        check(!wakePlain.continuityPassed(failed: false, underruns: 0), "collision_continuity_fail")

        var wakeUnk = afterBusy()
        _ = end(&wakeUnk, .idle, .noFrames, 0, 10)
        check(wakeUnk.poll(hfp: .unknown, now: 12) == .none && wakeUnk.poll(hfp: .idle, now: 12.5) == .none, "wake_unk")
        check(wakeUnk.poll(hfp: .idle, now: 14) == .none && wakeUnk.poll(hfp: .idle, now: 15.25) == .none, "wake_hold")
        check(wakeUnk.poll(hfp: .idle, now: 15.5) == .start(reason: "wake_retry"), "wake_3s_after_unk")

        var wakeBusy = LiveRetryState()
        check(wakeBusy.initialAction(hfp: .unknown) == .wait(reason: "initial_hfp_unknown"), "init_unk")
        check(wakeBusy.poll(hfp: .busy, now: 0.5) == .none && wakeBusy.collisions == 1, "init_unk_busy")
        check(
            wakeBusy.poll(hfp: .idle, now: 1) == .none
                && wakeBusy.poll(hfp: .idle, now: 4) == .start(reason: "hfp_idle_initial_start"), "init_unk_3s")
        wakeBusy.recordStart()
        _ = end(&wakeBusy, .idle, .noFrames, 0, 10)
        check(wakeBusy.poll(hfp: .busy, now: 12) == .none && wakeBusy.collisions == 2, "wake_busy_collision")
        check(
            wakeBusy.poll(hfp: .idle, now: 12.5) == .none
                && wakeBusy.poll(hfp: .idle, now: 15.5) == .start(reason: "hfp_idle_restart"), "wake_busy_3s")

        var legacy = started()
        check(
            end(&legacy, .idle, .legacyInput, 5, 5, "ClientApp busy") == .wait(reason: "hfp_collision_just_released"),
            "legacy_wait")
        check(legacy.poll(hfp: .idle, now: 8) == .start(reason: "hfp_idle_restart"), "legacy_3s")
        check(
            !LiveRetryState.sanitizedError(interruption: .legacyInput, fallback: "ClientApp busy").contains(
                "ClientApp"), "no_client_name")

        writeLine("SELF_TEST passed=\(passed) failed=\(failed)")
        return failed == 0 ? 0 : 1
    }
}
