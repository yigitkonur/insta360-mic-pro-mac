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

// 7. Test LockFreeAudioRing SPSC invariants: pre-roll silence, backlog cap, anti-click fade, reset, and multi-threaded stress
do {
    let ring = LockFreeAudioRing()
    var stereoOut = [Float](repeating: 1.0, count: 512 * 2)

    // Before pre-roll threshold (1440 samples), output must stay silent.
    let smallPush = [Int16](repeating: 16_384, count: 480)
    smallPush.withUnsafeBufferPointer { ring.pushInt16($0.baseAddress!, count: $0.count) }
    expect(!ring.isPrimed, "ring should not prime before preRollSamples")
    stereoOut.withUnsafeMutableBufferPointer { ring.popStereoInterleaved(into: $0.baseAddress!, frames: 512) }
    expect(stereoOut.allSatisfy { $0 == 0 }, "unprimed ring must output silence")

    // Push past pre-roll (total 1920 >= 1440): ring primes and outputs valid stereo audio in [-1, 1].
    let chunk = [Int16](repeating: 16_384, count: 1_440)
    chunk.withUnsafeBufferPointer { ring.pushInt16($0.baseAddress!, count: $0.count) }
    expect(ring.isPrimed, "ring must prime once preRollSamples reached")
    stereoOut.withUnsafeMutableBufferPointer { ring.popStereoInterleaved(into: $0.baseAddress!, frames: 512) }
    expect(stereoOut[0] == stereoOut[1] && stereoOut[511 * 2] > 0.4, "stereo interleaved channels match and ramp up")
    expect(stereoOut.allSatisfy { $0.isFinite && abs($0) <= 1.0 }, "all popped samples finite and bounded")

    // Burst past maxBacklogSamples (4800): consumer trims backlog cleanly to preRollSamples with smooth crossfade.
    let burst = [Int16](repeating: 8_192, count: 6_000)
    burst.withUnsafeBufferPointer { ring.pushInt16($0.baseAddress!, count: $0.count) }
    expect(ring.availableSamples > ring.maxBacklogSamples, "burst exceeds maxBacklogSamples prior to consumer pop")
    stereoOut.withUnsafeMutableBufferPointer { ring.popStereoInterleaved(into: $0.baseAddress!, frames: 256) }
    expect(ring.availableSamples <= ring.preRollSamples, "consumer must trim backlog to <= preRollSamples (got \(ring.availableSamples))")
    expect(stereoOut[0] > 0.4, "backlog trim must crossfade smoothly from previous sample instead of dropping to 0 (got \(stereoOut[0]))")

    // Drain to underrun and verify smooth mono anti-click fade-out + re-prime cycle.
    let monoRing = LockFreeAudioRing()
    let monoFill = [Int16](repeating: 16_384, count: 1_500)
    monoFill.withUnsafeBufferPointer { monoRing.pushInt16($0.baseAddress!, count: $0.count) }
    var monoOut = [Float](repeating: 0, count: 1_800)
    monoOut.withUnsafeMutableBufferPointer { monoRing.popMono(into: $0.baseAddress!, frames: 1_800) }
    expect(monoOut[1_499] > 0.45, "mono pop plays buffered audio cleanly")
    expect(monoOut[1_500] > 0.4 && monoOut[1_620] > 0.1 && monoOut[1_620] < monoOut[1_500] && monoOut[1_799] == 0, "mono underrun must smoothly fade out without a click")
    expect(!monoRing.isPrimed, "ring unprimes after underrun")
    // Partial push below pre-roll stays silent; reaching pre-roll re-primes cleanly.
    smallPush.withUnsafeBufferPointer { monoRing.pushInt16($0.baseAddress!, count: $0.count) }
    expect(!monoRing.isPrimed, "ring stays unprimed below preRollSamples after underrun")
    var silentCheck = [Float](repeating: 1.0, count: 256)
    silentCheck.withUnsafeMutableBufferPointer { monoRing.popMono(into: $0.baseAddress!, frames: 256) }
    expect(silentCheck.allSatisfy { $0 == 0 }, "ring outputs silence while re-buffering pre-roll")
    chunk.withUnsafeBufferPointer { monoRing.pushInt16($0.baseAddress!, count: $0.count) }
    expect(monoRing.isPrimed, "ring re-primes once preRollSamples refilled")
    silentCheck.withUnsafeMutableBufferPointer { monoRing.popMono(into: $0.baseAddress!, frames: 256) }
    expect(silentCheck[255] > 0.4, "ring resumes live audio after re-prime")

    // Reset clears primed state and buffered samples.
    ring.reset()
    expect(!ring.isPrimed && ring.availableSamples == 0, "reset clears primed and available count")

    // Concurrent SPSC producer/consumer stress test (simulated bursty audio across two queues).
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

print("PASS: LC3 48kHz packet CRC/resync, WAVWriter, liblc3 decode, TXSettingsCodec batching, CoreAudio HAL privacy filter, and LockFreeAudioRing SPSC stress test")
