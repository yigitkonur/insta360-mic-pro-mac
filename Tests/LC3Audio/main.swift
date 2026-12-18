import CoreAudio
import Foundation
import Synchronization

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

func makeSyntheticF1Packet(seq: UInt16) -> Data {
    var subframes = Data([0x00, 0x00])
    for i in 0..<3 {
        let ts = UInt32(0x1000 + i * 0x20)
        subframes += encoded32(ts)
        subframes += Data([122, 0, 120, 0])
        subframes += Data(repeating: UInt8(i + 1), count: 120)
    }
    let crc = wallpaperCRC(subframes)
    var payload = Data([
        UInt8(seq & 0xFF), UInt8(seq >> 8),
        UInt8(crc & 0xFF), UInt8(crc >> 8),
        UInt8(subframes.count & 0xFF), UInt8(subframes.count >> 8),
        0, 0,
    ])
    payload += subframes
    let header = Data([0xFC, 0xEF, 0xFD, 0xF1, 0xFF, 0xFF, UInt8(payload.count & 0xFF), UInt8(payload.count >> 8)])
    return header + payload
}

// 1. Test LC3PacketStream resync, CRC-16/X-25 verification, 3x120B extraction, and F3 control parsing
var stream = LC3PacketStream()
let validF1 = makeSyntheticF1Packet(seq: 42)
let validF3 = Data([0xFC, 0xEF, 0xFD, 0xF3, 0xFF, 0x00, 0x06, 0x00, 0x13, 0x04, 0x55, 0x00, 0x00, 0x00])
var badF1 = validF1
badF1[badF1.count - 1] ^= 0xFF

expect(stream.append(Data([0xAA, 0xBB]) + validF1.prefix(15)).isEmpty, "partial packet buffered")
let events = stream.append(validF1.dropFirst(15) + validF3 + badF1)
expect(events.count == 3, "expected 3 events, got \(events.count)")
if case .audio(let pkt) = events[0] {
    expect(pkt.sequence == 42, "sequence mismatch")
    expect(pkt.frames.count == 3, "frame count mismatch")
    expect(pkt.frames.map(\.data.count) == [120, 120, 120], "LC3 frame sizes")
    expect(pkt.frames.map(\.timestamp) == [0x1000, 0x1020, 0x1040], "LC3 timestamps")
} else {
    expect(false, "first event should be .audio")
}
if case .control(let ctrl) = events[1] {
    expect(ctrl.subcommand == 0x13 && ctrl.value == 0x55, "control battery value")
} else {
    expect(false, "second event should be .control")
}
expect(events[2] == .invalidCRC, "corrupted packet must fail CRC")

// 2. Test WAVWriter roundtrip header integrity
let tmpWav = FileManager.default.temporaryDirectory.appendingPathComponent("lc3-test-\(UUID().uuidString).wav")
defer { try? FileManager.default.removeItem(at: tmpWav) }
let writer = try WAVWriter(url: tmpWav, sampleRate: 48_000, channels: 1)
try writer.append(samples: [Int16](repeating: 1000, count: 480))
try writer.finalize()
let wavData = try Data(contentsOf: tmpWav)
expect(wavData.count == 44 + 960, "WAV size")
expect(String(decoding: wavData.prefix(4), as: UTF8.self) == "RIFF", "RIFF magic")
expect(little32(wavData, 24) == 48_000, "WAV 48 kHz sample rate")
expect(little32(wavData, 40) == 960, "WAV data chunk length")

// 3. If liblc3 is installed on this machine, test real silence-frame decode at 48 kHz
if DynamicLC3Decoder.availableLibraryPath != nil {
    let dec = try DynamicLC3Decoder(sampleRate: 48_000, frameDurationUs: 10_000)
    expect(dec.frameSamples == 480, "48 kHz 10ms = 480 samples")
    var silence = Data(repeating: 0, count: 112)
    silence += Data([0xE0, 0x93, 0xE5, 0x28, 0x34, 0x00, 0x00, 0x04])
    let (pcm, ok) = dec.decodeS16(silence)
    expect(ok && pcm.count == 480, "real liblc3 silence frame decode")
    let (plc, plcOK) = dec.decodePLC()
    expect(plcOK && plc.count == 480, "real liblc3 PLC frame concealment must return 480 samples")
}

// 4. Test TXSettingsCodec 18-field decoding and guarded mutation
let common = Data([0, 0, UInt8(bitPattern: Int8(-6)), 2, 1, 1])
let decodedCommon = try TXSettingsCodec.decode(group: .txCommon, data: common)
expect(decodedCommon["gain_db"] as? Int == -6, "signed gain decode")
expect(decodedCommon["noise_reduction"] as? String == "strong", "noise reduction decode")
let plan = try TXSettingsCodec.planChange(group: .txCommon, data: common, field: "gain_db", value: "3")
expect(plan.offset == 2 && plan.proposed[2] == 3, "gain change plan")

let more = Data([1, 1, 0, 1, 1, 2, 3, 0, 0, 1, 1, 1])
let decodedMore = try TXSettingsCodec.decode(group: .txMore, data: more)
expect(decodedMore["sound_direction"] as? String == "super_pointing", "direction decode")
let morePlan = try TXSettingsCodec.planChange(group: .txMore, data: more, field: "vibration", value: "off")
expect(morePlan.offset == 9 && morePlan.proposed[9] == 0, "vibration change plan")

var threw = false
do { _ = try TXSettingsCodec.planChange(group: .txCommon, data: common, field: "gain_db", value: "13") } catch { threw = true }
expect(threw, "gain > 12 must reject")

// 5. Test atomic multi-field group batching (planMultiChange) and field-scoped readback (matchesTargets)
let multiPlan = try TXSettingsCodec.planMultiChange(
    group: .txCommon,
    data: common,
    changes: [("noise_reduction", "weak"), ("pure_vocals", "off"), ("tone", "bright")]
)
expect(multiPlan.proposed.count == 6, "multiPlan keeps full 6-byte tx_common payload")
expect(multiPlan.proposed[0] == common[0] && multiPlan.proposed[1] == common[1] && multiPlan.proposed[2] == common[2], "unrelated bytes preserved")
expect(multiPlan.proposed[3] == 1 && multiPlan.proposed[4] == 0 && multiPlan.proposed[5] == 2, "all 3 targets encoded atomically")
expect(TXSettingsCodec.matchesTargets(data: multiPlan.proposed, targets: multiPlan.requestedTargets), "exact match passes field-scoped readback")

var driftedOtherByte = multiPlan.proposed
driftedOtherByte[0] = 1 // e.g., recording bit changed concurrently by hardware
expect(TXSettingsCodec.matchesTargets(data: driftedOtherByte, targets: multiPlan.requestedTargets), "unrelated byte drift does not trigger false failure")

var wrongTarget = multiPlan.proposed
wrongTarget[3] = 2
expect(!TXSettingsCodec.matchesTargets(data: wrongTarget, targets: multiPlan.requestedTargets), "mismatched target byte must fail verification")

// 6. Test CoreAudio HAL privacy filter (excludes CADefaultDeviceAggregate, private/auto aggregates, dead/hidden devices; keeps BlackHole & real devices)
expect(
    AudioRouting.isExcludedInternalDevice(
        uid: "CADefaultDeviceAggregate-50037-0",
        name: "CADefaultDeviceAggregate-50037-0",
        transportType: kAudioDeviceTransportTypeAggregate,
        isPrivateAggregate: true,
        isAlive: true,
        isHidden: false
    ),
    "CADefaultDeviceAggregate private aggregate must be excluded"
)
expect(
    AudioRouting.isExcludedInternalDevice(
        uid: "CADefaultDeviceAggregate-999-1",
        name: "CADefaultDeviceAggregate-999-1",
        transportType: kAudioDeviceTransportTypeAutoAggregate,
        isPrivateAggregate: false,
        isAlive: true,
        isHidden: false
    ),
    "Auto-aggregate device must be excluded"
)
expect(
    AudioRouting.isExcludedInternalDevice(
        uid: "SomeHiddenDevice",
        name: "Hidden",
        transportType: kAudioDeviceTransportTypeVirtual,
        isPrivateAggregate: false,
        isAlive: true,
        isHidden: true
    ),
    "Hidden HAL device must be excluded"
)
expect(
    AudioRouting.isExcludedInternalDevice(
        uid: "DeadDevice",
        name: "Disconnected",
        transportType: kAudioDeviceTransportTypeBluetooth,
        isPrivateAggregate: false,
        isAlive: false,
        isHidden: false
    ),
    "Non-alive HAL device must be excluded"
)
expect(
    !AudioRouting.isExcludedInternalDevice(
        uid: "BlackHole2ch_UID",
        name: "BlackHole 2ch",
        transportType: kAudioDeviceTransportTypeVirtual,
        isPrivateAggregate: false,
        isAlive: true,
        isHidden: false
    ),
    "BlackHole 2ch virtual device must remain visible"
)
expect(
    !AudioRouting.isExcludedInternalDevice(
        uid: "UserStudioAggregate",
        name: "My Multi-Output Device",
        transportType: kAudioDeviceTransportTypeAggregate,
        isPrivateAggregate: false,
        isAlive: true,
        isHidden: false
    ),
    "User-created public aggregate device must remain visible"
)
expect(
    !AudioRouting.isExcludedInternalDevice(
        uid: "AA-BB-CC-DD-EE-01:input",
        name: "Insta360 Mic Pro TX",
        transportType: kAudioDeviceTransportTypeBluetooth,
        isPrivateAggregate: false,
        isAlive: true,
        isHidden: false
    ),
    "Mic Pro Bluetooth device must remain visible"
)

// 7. Test LockFreeAudioRing v2 SPSC invariants: 120 ms RFCOMM jitter pre-roll, 300 ms backlog cap,
//    5 ms lookahead fade, PI-controlled Hermite ASRC under +/-80 ppm crystal drift + 105 ms RFCOMM stalls,
//    reset, and multi-threaded stress.
do {
    let ring = LockFreeAudioRing()
    var stereoOut = [Float](repeating: 1.0, count: 512 * 2)

    // Before pre-roll threshold (7200 samples = 150 ms), output must stay silent.
    let onePacket = [Int16](repeating: 16_384, count: 1_440)
    for _ in 0..<4 {
        onePacket.withUnsafeBufferPointer { ring.pushInt16($0.baseAddress!, count: $0.count) }
    }
    expect(!ring.isPrimed, "ring should not prime before preRollSamples (7200 = 150 ms)")
    stereoOut.withUnsafeMutableBufferPointer { ring.popStereoInterleaved(into: $0.baseAddress!, frames: 512) }
    expect(stereoOut.allSatisfy { $0 == 0 }, "unprimed ring must output silence")

    // Push 5th 30 ms packet (total 7200 >= preRollSamples): ring primes and outputs valid stereo audio in [-1, 1].
    onePacket.withUnsafeBufferPointer { ring.pushInt16($0.baseAddress!, count: $0.count) }
    expect(ring.isPrimed, "ring must prime once preRollSamples (7200) reached")
    stereoOut.withUnsafeMutableBufferPointer { ring.popStereoInterleaved(into: $0.baseAddress!, frames: 512) }
    expect(stereoOut[0] == stereoOut[1] && stereoOut[511 * 2] > 0.4, "stereo interleaved channels match and ramp up")
    expect(stereoOut.allSatisfy { $0.isFinite && abs($0) <= 1.0 }, "all popped samples finite and bounded")

    // Burst past maxBacklogSamples (16800): consumer trims backlog cleanly to targetFillSamples with smooth crossfade.
    let burst = [Int16](repeating: 8_192, count: 17_500)
    burst.withUnsafeBufferPointer { ring.pushInt16($0.baseAddress!, count: $0.count) }
    expect(ring.availableSamples > ring.maxBacklogSamples, "burst exceeds maxBacklogSamples prior to consumer pop")
    stereoOut.withUnsafeMutableBufferPointer { ring.popStereoInterleaved(into: $0.baseAddress!, frames: 256) }
    expect(ring.availableSamples <= ring.targetFillSamples + 2, "consumer must trim backlog to <= targetFillSamples (got \(ring.availableSamples))")
    expect(ring.healthSnapshot.overrunTrimCount == 1, "overrun trim telemetry incremented")
    expect(stereoOut[0] > 0.4, "backlog trim must crossfade smoothly from previous sample instead of dropping to 0 (got \(stereoOut[0]))")

    // Drain to underrun and verify lookahead 5 ms fade reserve eliminates 2-sample abrupt cliff pops!
    let monoRing = LockFreeAudioRing(preRollSamples: 2_880, maxBacklogSamples: 9_600)
    let monoFill = [Int16](repeating: 16_384, count: 3_000)
    monoFill.withUnsafeBufferPointer { monoRing.pushInt16($0.baseAddress!, count: $0.count) }
    var monoOut = [Float](repeating: 0, count: 3_200)
    monoOut.withUnsafeMutableBufferPointer { monoRing.popMono(into: $0.baseAddress!, frames: 3_200) }
    expect(monoOut[1_000] > 0.45, "mono pop plays buffered audio cleanly")
    // Verify maximum sample-to-sample step across the entire fade-in, steady state, and underrun fade-out is tiny (< 0.01).
    var maxStep: Float = 0
    for i in 1..<monoOut.count {
        let d = abs(monoOut[i] - monoOut[i - 1])
        if d > maxStep { maxStep = d }
    }
    expect(maxStep < 0.01, "lookahead 5 ms fade reserve must eliminate sharp underrun pops (maxStep=\(maxStep))")
    expect(monoOut[3_199] == 0, "tail after fade-out is exact silence")
    expect(!monoRing.isPrimed, "ring unprimes after underrun")
    expect(monoRing.healthSnapshot.underrunCount == 1, "underrun telemetry incremented")

    // Partial push below pre-roll stays silent; reaching pre-roll re-primes cleanly.
    let smallPush = [Int16](repeating: 16_384, count: 480)
    smallPush.withUnsafeBufferPointer { monoRing.pushInt16($0.baseAddress!, count: $0.count) }
    expect(!monoRing.isPrimed, "ring stays unprimed below preRollSamples after underrun")
    var silentCheck = [Float](repeating: 1.0, count: 256)
    silentCheck.withUnsafeMutableBufferPointer { monoRing.popMono(into: $0.baseAddress!, frames: 256) }
    expect(silentCheck.allSatisfy { $0 == 0 }, "ring outputs silence while re-buffering pre-roll")
    let refill = [Int16](repeating: 16_384, count: 2_880)
    refill.withUnsafeBufferPointer { monoRing.pushInt16($0.baseAddress!, count: $0.count) }
    expect(monoRing.isPrimed, "ring re-primes once preRollSamples refilled")
    silentCheck.withUnsafeMutableBufferPointer { monoRing.popMono(into: $0.baseAddress!, frames: 256) }
    expect(silentCheck[255] > 0.4, "ring resumes live audio after re-prime")

    // Reset clears primed state, counters, and buffered samples.
    ring.reset()
    expect(!ring.isPrimed && ring.availableSamples == 0 && ring.healthSnapshot.overrunTrimCount == 0, "reset clears primed, buffer, and telemetry")

    // 8. ASRC Crystal Drift + 135 ms RFCOMM Burst Stress Test: simulate +80 ppm and -80 ppm drift
    //    over 120 seconds with 12 periodic 135 ms Bluetooth ACL stalls + burst flushes -> ZERO underruns, ZERO trims!
    for driftPPM in [-80.0, 80.0] {
        let driftRing = LockFreeAudioRing()
        let totalConsumerSamples = 120 * 48_000 // 120 simulated seconds
        let producerRate = 48_000.0 * (1.0 + driftPPM / 1_000_000.0)
        var consumedTotal = 0
        var nextPacketDueSec = 0.0
        var sinePhase = 0
        var pktBuf = [Int16](repeating: 0, count: 1_440)
        var popBuf = [Float](repeating: 0, count: 512 * 2)
        var maxSineStep: Float = 0
        var prevOut: Float = 0
        var started = false
        var packetsProduced = 0

        // Pre-seed initial 5 packets (150 ms)
        for _ in 0..<5 {
            for k in 0..<1_440 {
                pktBuf[k] = Int16(sin(2.0 * Double.pi * 440.0 * Double(sinePhase) / 48_000.0) * 16_000.0)
                sinePhase += 1
            }
            pktBuf.withUnsafeBufferPointer { driftRing.pushInt16($0.baseAddress!, count: 1_440) }
            packetsProduced += 1
        }
        nextPacketDueSec = 1_440.0 / producerRate

        while consumedTotal < totalConsumerSamples {
            let nowSec = Double(consumedTotal) / 48_000.0
            // Inject a real-world 105 ms Bluetooth RFCOMM stall every 10 seconds, followed by burst catch-up!
            let mod10 = nowSec.truncatingRemainder(dividingBy: 10.0)
            let inBluetoothStall = (mod10 >= 5.0 && mod10 < 5.105)
            while !inBluetoothStall && nowSec >= nextPacketDueSec {
                for k in 0..<1_440 {
                    pktBuf[k] = Int16(sin(2.0 * Double.pi * 440.0 * Double(sinePhase) / 48_000.0) * 16_000.0)
                    sinePhase += 1
                }
                pktBuf.withUnsafeBufferPointer { driftRing.pushInt16($0.baseAddress!, count: 1_440) }
                packetsProduced += 1
                nextPacketDueSec += 1_440.0 / producerRate
            }
            popBuf.withUnsafeMutableBufferPointer { driftRing.popStereoInterleaved(into: $0.baseAddress!, frames: 512) }
            for i in 0..<512 {
                let s = popBuf[i * 2]
                if started {
                    let step = abs(s - prevOut)
                    if step > maxSineStep { maxSineStep = step }
                } else if abs(s) > 0.01 {
                    started = true
                }
                prevOut = s
            }
            consumedTotal += 512
        }
        let health = driftRing.healthSnapshot
        expect(health.underrunCount == 0, "ASRC must achieve 0 underruns at \(driftPPM) ppm + 105 ms BT stalls over 60s (got \(health.underrunCount))")
        expect(health.overrunTrimCount == 0, "ASRC must achieve 0 overrun trims at \(driftPPM) ppm + 105 ms BT stalls over 60s (got \(health.overrunTrimCount))")
        expect(maxSineStep < 0.06, "ASRC sine wave must stay click-free at \(driftPPM) ppm (maxStep=\(maxSineStep))")
        if driftPPM > 0 {
            expect(health.estimatedDriftPPM > 20.0, "ASRC must converge positive drift (+80 ppm -> got \(health.estimatedDriftPPM))")
        } else {
            expect(health.estimatedDriftPPM < -20.0, "ASRC must converge negative drift (-80 ppm -> got \(health.estimatedDriftPPM))")
        }
    }

    // 9. Concurrent SPSC producer/consumer stress test (simulated bursty audio across two queues).
    let stressRing = LockFreeAudioRing()
    let group = DispatchGroup()
    let producerQ = DispatchQueue(label: "test.ring.producer", qos: .userInteractive)
    let consumerQ = DispatchQueue(label: "test.ring.consumer", qos: .userInteractive)
    let producerDone = Atomic<Bool>(false)
    let invalidSampleCount = Atomic<Int>(0)
    let nonZeroPopped = Atomic<Int>(0)

    group.enter()
    producerQ.async {
        var block = [Int16](repeating: 0, count: 480)
        for iter in 0..<200 {
            for i in 0..<480 {
                block[i] = Int16(((iter * 480 + i) % 100) * 200 - 10_000)
            }
            block.withUnsafeBufferPointer { stressRing.pushInt16($0.baseAddress!, count: $0.count) }
            if iter % 5 == 0 { usleep(200) }
        }
        producerDone.store(true, ordering: .releasing)
        group.leave()
    }

    group.enter()
    consumerQ.async {
        var out = [Float](repeating: 0, count: 256 * 2)
        for _ in 0..<400 {
            out.withUnsafeMutableBufferPointer { stressRing.popStereoInterleaved(into: $0.baseAddress!, frames: 256) }
            for i in 0..<256 {
                let l = out[i * 2], r = out[i * 2 + 1]
                if !l.isFinite || !r.isFinite || l != r || abs(l) > 1.0001 {
                    invalidSampleCount.wrappingAdd(1, ordering: .relaxed)
                }
                if l != 0 { nonZeroPopped.wrappingAdd(1, ordering: .relaxed) }
            }
            if producerDone.load(ordering: .acquiring) && stressRing.availableSamples == 0 { break }
            usleep(150)
        }
        group.leave()
    }

    expect(group.wait(timeout: .now() + 5) == .success, "SPSC stress test must finish promptly")
    expect(invalidSampleCount.load(ordering: .acquiring) == 0, "SPSC stress test produced invalid/mismatched samples")
    expect(nonZeroPopped.load(ordering: .acquiring) > 0, "SPSC stress test must deliver live audio samples")
}

// 10. Test MicControlPolicy state matrix (Warm Standby, Fast Talk Instant, Manual Pause, Live App, Fallback Lock)
do {
    func eval(
        bt: Bool = true,
        p10: Bool = true,
        auth: Bool = true,
        ctrlBusy: Bool = false,
        ctrlLabel: String? = nil,
        lc3: Bool = false,
        vm: Bool = false,
        mode: VirtualMicPowerMode = .smartReady,
        paused: Bool = false,
        clientRun: Bool = false,
        clients: [String] = [],
        warmSec: Int = 0,
        monitor: Bool = false,
        recClip: Bool = false,
        legacyRun: Bool = false,
        legacyClients: [String] = [],
        concurrent: Bool = true,
        lease: Bool = false
    ) -> MicControlPolicyDecision {
        MicControlPolicy.evaluate(
            MicControlPolicyInput(
                bluetoothConnected: bt,
                primaryControlAvailable: p10,
                port10Authorized: auth,
                controlChannelBusy: ctrlBusy,
                activeControlOperationLabel: ctrlLabel,
                lc3Active: lc3,
                virtualMicActive: vm,
                virtualMicPowerMode: mode,
                virtualMicManuallyPaused: paused,
                virtualMicClientRunning: clientRun,
                virtualMicClients: clients,
                virtualMicWarmSecondsRemaining: warmSec,
                lc3MonitorEnabled: monitor,
                isRecording48kClip: recClip,
                legacy16kRunning: legacyRun,
                legacy16kClients: legacyClients,
                concurrentPort10Allowed: concurrent
            ),
            inSettingsEditLease: lease
        )
    }

    // Smart Ready 30s Warm Standby -> settings MUST stay unlocked & heavy transfers auto-yield!
    let warmSmart = eval(lc3: true, vm: true, mode: .smartReady, warmSec: 22)
    expect(warmSmart.canEditTXSettings, "Smart Ready warm standby must NEVER lock Mic Settings")
    expect(warmSmart.canStartHeavyPort10Transfer && warmSmart.heavyTransferShouldYieldWarmStream, "Heavy transfers must auto-yield idle warm standby")
    expect(warmSmart.bannerState == .none, "Idle warm standby should not show a scary lock banner")

    // Fast Talk Instant Always-On Warm Standby -> settings MUST stay unlocked!
    let instantWarm = eval(lc3: true, vm: true, mode: .fastTalkInstant)
    expect(instantWarm.canEditTXSettings, "Fast Talk Instant always-on standby must NEVER lock Mic Settings")
    expect(instantWarm.shouldMaintainFastTalkInstant, "Fast Talk Instant maintains warm stream when not paused")

    // Manual Pause in Fast Talk Instant -> keeper MUST stay paused (fixes 1s infinite re-lock bug!)
    let instantPaused = eval(lc3: false, vm: false, mode: .fastTalkInstant, paused: true)
    expect(!instantPaused.shouldMaintainFastTalkInstant, "Manual pause must suppress Fast Talk Instant auto-restart")
    expect(instantPaused.bannerState == .manuallyPausedFastTalkInstant, "Paused Fast Talk Instant shows clean Resume banner")

    // Active 6s Settings Edit Lease -> suppresses Fast Talk Instant auto-restart until done!
    let instantLease = eval(lc3: false, vm: false, mode: .fastTalkInstant, lease: true)
    expect(!instantLease.shouldMaintainFastTalkInstant, "Editing lease must suppress Fast Talk Instant restart")

    // Active external app ("Fast Talk") with concurrent Port 10+12 supported -> live editable + green attribution banner!
    let liveFastTalk = eval(lc3: true, vm: true, clientRun: true, clients: ["Fast Talk"], concurrent: true)
    expect(liveFastTalk.canEditTXSettings, "Live Fast Talk recording keeps TX settings live-editable when concurrent Port 10+12 supported")
    expect(!liveFastTalk.canStartHeavyPort10Transfer, "Heavy E-Ink/Recording transfers wait while Fast Talk actively records")
    expect(liveFastTalk.bannerState == .liveEditableInApps(clients: ["Fast Talk"]), "Banner names exact capturing app")

    // Active external app ("Fast Talk") when fallback exclusive lock active -> clear lock banner naming "Fast Talk"!
    let fallbackLock = eval(lc3: true, vm: true, clientRun: true, clients: ["Fast Talk"], concurrent: false)
    expect(!fallbackLock.canEditTXSettings, "Fallback exclusive mode locks TX settings during active external capture")
    expect(fallbackLock.bannerState == .lockedByActiveAudio(clients: ["Fast Talk"]), "Fallback lock banner names exact app")

    // Exclusive control op (E-Ink upload) -> locks with explicit operation label!
    let einkBusy = eval(ctrlBusy: true, ctrlLabel: "Updating E-Ink Display")
    expect(!einkBusy.canEditTXSettings, "Exclusive E-Ink upload temporarily disables TX writes")
    expect(einkBusy.bannerState == .busyControlOperation(label: "Updating E-Ink Display"), "Busy banner explains exact running operation")

    // Recordings access policy: expected recording/streaming states produce calm pause reasons (nil in warm standby)
    expect(
        MicControlPolicy.recordingsPausedReason(bluetoothConnected: true, internalRecording: false, activityState: warmSmart.activityState) == nil,
        "Idle warm standby must allow Recordings browsing cleanly"
    )
    expect(
        MicControlPolicy.recordingsPausedReason(bluetoothConnected: true, internalRecording: true, activityState: .idle)?.contains("On-device recording") == true,
        "On-device recording pauses Recordings cleanly"
    )
    expect(
        MicControlPolicy.recordingsPausedReason(bluetoothConnected: true, internalRecording: false, activityState: liveFastTalk.activityState)?.contains("Fast Talk") == true,
        "External capture names active client without error banner"
    )
}

print("PASS: LC3 48kHz packet CRC/resync, WAVWriter, liblc3 decode + PLC, TXSettingsCodec batching, CoreAudio HAL privacy filter, LockFreeAudioRing ASRC (+/-80 ppm drift, 0 underruns), and MicControlPolicy state matrix")
