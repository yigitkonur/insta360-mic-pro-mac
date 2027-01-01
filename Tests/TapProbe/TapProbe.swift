import AppKit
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
    override init() {
        super.init()
        let pref = CFPreferencesCopyAppValue("handoffSuppressConnections" as CFString, Self.appBundleID as CFString)
        let suppressed = (pref as? Bool) ?? (pref as? NSNumber)?.boolValue
            ?? UserDefaults.standard.bool(forKey: "handoffSuppressConnections")
        handoffState = DeviceHandoffState(suppressed: suppressed)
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
        self.ring = ring; self.packet = packet; self.counters = counters
    }
    func start() {
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now(), repeating: .milliseconds(30), leeway: .microseconds(500))
        t.setEventHandler { [weak self] in
            guard let self, self.timer != nil else { return }
            self.packet.withUnsafeBufferPointer { if let b = $0.baseAddress { self.ring.pushInt16(b, count: $0.count) } }
            self.counters.record(self.packet.count)
        }
        timer = t; t.resume()
    }
    func stop() { queue.sync { let t = timer; timer = nil; t?.cancel() } }
}

@MainActor
private final class RunState {
    var done = false
    var reason = "timeout"
    var failed = false
    func finish(_ reason: String, failed: Bool = false) {
        guard !done else { return }
        done = true; self.reason = reason; self.failed = failed
        CFRunLoopStop(CFRunLoopGetMain())
    }
}

private func writeLine(_ text: String, stderr: Bool = false) {
    (stderr ? FileHandle.standardError : FileHandle.standardOutput).write(Data((text + "\n").utf8))
}
private func fmt(_ v: Double, _ d: Int = 1) -> String { String(format: "%.\(d)f", v) }
private func ringSummary(_ ring: LockFreeAudioRing) -> String {
    let h = ring.healthSnapshot
    return "ring_fill=\(h.fillSamples)(\(fmt(h.fillMilliseconds))ms) drift_ppm=\(fmt(h.estimatedDriftPPM)) underruns=\(h.underrunCount) overrun_trims=\(h.overrunTrimCount)"
}

@main
@MainActor
enum TapProbeMain {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.count == 2, let seconds = Double(args[1]), seconds.isFinite, seconds > 0,
              args[0] == "--live" || args[0] == "--tone" else {
            writeLine("ERROR: Usage: TapProbe --live SECONDS | --tone SECONDS (finite SECONDS > 0)", stderr: true)
            exit(2)
        }
        exit(run(live: args[0] == "--live", seconds: seconds))
    }

    private static func run(live: Bool, seconds: TimeInterval) -> Int32 {
        let modeName = live ? "live" : "tone"
        var host: TapProbeHost?
        var tonePacket: [Int16]?
        if live {
            let appRunning = NSRunningApplication.runningApplications(withBundleIdentifier: TapProbeHost.appBundleID)
                .contains { $0.processIdentifier != getpid() }
            if appRunning { writeLine("ERROR: Mic Pro Powerpack is already running. Quit it before --live.", stderr: true); return 1 }
            let h = TapProbeHost()
            if h.handoffSuppressed { writeLine("ERROR: Microphone is handed off to phone. Return to Mac first.", stderr: true); return 1 }
            guard DeviceConfig.target != nil else { writeLine("ERROR: Device target is not configured.", stderr: true); return 1 }
            guard let dev = SystemBattery.device() else { writeLine("ERROR: Configured Mic Pro is not paired.", stderr: true); return 1 }
            guard dev.isConnected() else { writeLine("ERROR: Configured Mic Pro is not connected.", stderr: true); return 1 }
            host = h
        } else {
            do {
                let pkt = try TapTestSignal.packet()
                guard !pkt.isEmpty else { writeLine("ERROR: TapTestSignal.packet() returned empty packet.", stderr: true); return 1 }
                tonePacket = pkt
            } catch {
                writeLine("ERROR: TapTestSignal.packet() failed: \(error.localizedDescription)", stderr: true); return 1
            }
        }

        // LC3AudioSession holds a weak reference to its host.
        defer { withExtendedLifetime(host) {} }
        let state = RunState()
        let signals = [(SIGTERM, "SIGTERM"), (SIGINT, "SIGINT"), (SIGHUP, "SIGHUP")].map { sig, label in
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { MainActor.assumeIsolated { state.finish("signal:\(label)") } }
            src.resume(); return src
        }
        defer { signals.forEach { $0.cancel() } }
        let tap = TapMicrophone()
        do { try tap.start() } catch { writeLine("ERROR: TapMicrophone.start() failed: \(error.localizedDescription)", stderr: true); return 1 }

        let ring = tap.ring
        let counters = Counters()
        var session: LC3AudioSession?
        var producer: TapPacketProducer?
        if let host {
            let s = LC3AudioSession(probe: host)
            s.virtualMicSink = { p, n in ring.pushInt16(p, count: n); counters.record(n) }
            s.startVirtualMicStream(monitorInHeadphones: false, outputDeviceID: nil)
            guard s.active else {
                s.virtualMicSink = nil; tap.stop()
                writeLine("ERROR: \(s.lastError ?? "LC3AudioSession failed to start.")", stderr: true); return 1
            }
            session = s
        } else if let packet = tonePacket {
            let p = TapPacketProducer(ring: ring, packet: packet, counters: counters)
            p.start(); producer = p
        }

        let started = ProcessInfo.processInfo.systemUptime, deadline = started + seconds
        writeLine("START mode=\(modeName) duration=\(fmt(seconds))s tap_name=\"\(TapMicrophone.name)\" tap_uid=\(TapMicrophone.uid) device_id=\(tap.deviceID)")

        var nextHealth = started + 1
        while !state.done && ProcessInfo.processInfo.systemUptime < deadline {
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1))
            if let session, !session.active {
                state.finish(session.lastError ?? "Live LC3 session stopped unexpectedly.", failed: true)
                break
            }
            let now = ProcessInfo.processInfo.systemUptime
            guard now >= nextHealth else { continue }
            nextHealth = now + 1
            do {
                try tap.checkRunning()
            } catch {
                state.finish(error.localizedDescription, failed: true)
                break
            }
            let liveStats = session.map {
                " frames=\($0.frameCount) crc_err=\($0.crcErrors) decode_err=\($0.decodeErrors) plc=\($0.plcFrames) rms_db=\(fmt($0.latestRMSDB))"
            } ?? ""
            writeLine("HEALTH mode=\(modeName) elapsed=\(fmt(now - started))s packets=\(counters.packets.load(ordering: .relaxed))\(liveStats) \(ringSummary(ring))")
        }

        if let s = session {
            if s.active { s.stop() }
            s.virtualMicSink = nil
        }
        producer?.stop()
        let finalHealth = ringSummary(ring), finalAvail = ring.availableSamples
        tap.stop()

        let pushedPackets = counters.packets.load(ordering: .relaxed)
        let pushedSamples = counters.samples.load(ordering: .relaxed)
        let liveFrames = session?.frameCount ?? 0
        let liveTail = session.map {
            " frames=\(liveFrames) crc_err=\($0.crcErrors) decode_err=\($0.decodeErrors) plc=\($0.plcFrames)"
        } ?? ""
        writeLine("SUMMARY mode=\(modeName) reason=\(state.reason) elapsed=\(fmt(ProcessInfo.processInfo.systemUptime - started, 2))s packets=\(pushedPackets) pushed_samples=\(pushedSamples)\(liveTail) ring_avail=\(finalAvail) \(finalHealth)")

        if state.failed { writeLine("ERROR: \(state.reason)", stderr: true); return 1 }
        if state.reason.hasPrefix("signal:") { return 0 }
        if pushedSamples == 0 || (session != nil && liveFrames == 0) {
            writeLine("ERROR: \(session != nil ? "Live audio never arrived before timeout." : "No tone packets were pushed before timeout.")", stderr: true)
            return 1
        }
        return 0
    }
}
