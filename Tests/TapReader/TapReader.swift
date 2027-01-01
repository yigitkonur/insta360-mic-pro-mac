import AVFoundation
import CoreAudio
import Darwin
import Foundation
import Synchronization

private let targetUID = "com.yigitkonur.mic-pro-powerpack.tap.v2"
private let warmupFrames = 2_400   // 50 ms @ 48 kHz
private let analysisFrames = 9_600 // 200 ms (exact 200 cycles @ 1 kHz)
private let totalFrames = warmupFrames + analysisFrames
private let liveAnalysisFrames = 24_000 // 500 ms @ 48 kHz
private let liveTotalFrames = warmupFrames + liveAnalysisFrames
private let liveMaxZeroGap = 1_440      // 30 ms @ 48 kHz
private let liveMinRMS = 1e-5           // -100 dBFS

private struct Capture: ~Copyable {
    let buf: UnsafeMutablePointer<Float>
    let cap: Int
    let count = Atomic<Int>(0)
    let callbacks = Atomic<Int>(0)
    let mismatch = Atomic<Int>(0)
}

private func translateUID(_ uid: String) -> AudioDeviceID {
    var addr = AudioRouting.address(kAudioHardwarePropertyTranslateUIDToDevice)
    var cfUID: CFString = uid as CFString
    var id = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let status = withUnsafePointer(to: &cfUID) {
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, UInt32(MemoryLayout<CFString>.size), $0, &size, &id)
    }
    return status == noErr ? id : AudioDeviceID(kAudioObjectUnknown)
}

private func inputStreamFormat(_ id: AudioDeviceID) -> AudioStreamBasicDescription? {
    var streamsAddr = AudioRouting.address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
    var size: UInt32 = 0, streamID = AudioStreamID(kAudioObjectUnknown)
    guard AudioObjectGetPropertyDataSize(id, &streamsAddr, 0, nil, &size) == noErr,
          size == UInt32(MemoryLayout<AudioStreamID>.size),
          AudioObjectGetPropertyData(id, &streamsAddr, 0, nil, &size, &streamID) == noErr else { return nil }
    var fmtAddr = AudioRouting.address(kAudioStreamPropertyVirtualFormat)
    var asbd = AudioStreamBasicDescription(), fmtSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    return AudioObjectGetPropertyData(streamID, &fmtAddr, 0, nil, &fmtSize, &asbd) == noErr ? asbd : nil
}

private func resolveAndVerify() -> (id: AudioDeviceID, name: String, failures: [String])? {
    let id = translateUID(targetUID)
    guard id != kAudioObjectUnknown else { return nil }
    let name = AudioRouting.string(id, selector: kAudioObjectPropertyName)
    let inCh = AudioRouting.channels(id, scope: kAudioObjectPropertyScopeInput)
    let outCh = AudioRouting.channels(id, scope: kAudioObjectPropertyScopeOutput)
    var rateAddr = AudioRouting.address(kAudioDevicePropertyNominalSampleRate)
    var rate: Float64 = 0, rateSize = UInt32(MemoryLayout<Float64>.size)
    let hasRate = AudioObjectGetPropertyData(id, &rateAddr, 0, nil, &rateSize, &rate) == noErr

    var fails: [String] = []
    if AudioRouting.string(id, selector: kAudioDevicePropertyDeviceUID) != targetUID { fails.append("uid_mismatch") }
    if ((try? AudioRouting.devices(includeNonDefault: true)) ?? []).contains(where: { $0.id == id && $0.uid == targetUID }) == false { fails.append("not_visible_in_AudioRouting") }
    if AudioRouting.uint32(id, selector: kAudioObjectPropertyClass) != kAudioAggregateDeviceClassID { fails.append("not_aggregate_class") }
    if AudioRouting.uint32(id, selector: kAudioDevicePropertyTransportType) != kAudioDeviceTransportTypeAggregate { fails.append("not_aggregate_transport") }
    if (AudioRouting.uint32(id, selector: kAudioDevicePropertyDeviceIsAlive) ?? 0) == 0 { fails.append("not_alive") }
    if (AudioRouting.uint32(id, selector: kAudioDevicePropertyIsHidden) ?? 0) != 0 { fails.append("is_hidden") }
    if AudioRouting.isPrivateAggregate(id) { fails.append("is_private") }
    if inCh != 1 || outCh != 0 { fails.append("channels(\(inCh)in/\(outCh)out)") }
    if !hasRate { fails.append("sample_rate_unreadable") } else if abs(rate - 48_000) > 1.0 { fails.append("sample_rate(\(rate))") }
    if let f = inputStreamFormat(id) {
        let nativeF32 = f.mFormatID == kAudioFormatLinearPCM && abs(f.mSampleRate - 48_000) <= 1.0
            && f.mChannelsPerFrame == 1 && f.mBitsPerChannel == 32 && f.mBytesPerFrame == 4
            && (f.mFormatFlags & kLinearPCMFormatFlagIsFloat) != 0 && (f.mFormatFlags & kLinearPCMFormatFlagIsBigEndian) == 0
        if !nativeF32 { fails.append("format_not_f32_mono_48k") }
    } else {
        fails.append("format_unreadable")
    }
    return (id, name, fails)
}

private func captureIOProc(
    _: AudioObjectID, _: UnsafePointer<AudioTimeStamp>, inData: UnsafePointer<AudioBufferList>,
    _: UnsafePointer<AudioTimeStamp>, _: UnsafeMutablePointer<AudioBufferList>,
    _: UnsafePointer<AudioTimeStamp>, clientData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let clientData else { return noErr }
    let cap = clientData.assumingMemoryBound(to: Capture.self)
    _ = cap.pointee.callbacks.wrappingAdd(1, ordering: .relaxed)
    guard inData.pointee.mNumberBuffers == 1, inData.pointee.mBuffers.mNumberChannels == 1,
          let raw = inData.pointee.mBuffers.mData, inData.pointee.mBuffers.mDataByteSize % 4 == 0 else {
        _ = cap.pointee.mismatch.wrappingAdd(1, ordering: .relaxed)
        return noErr
    }
    let frames = Int(inData.pointee.mBuffers.mDataByteSize) / 4
    let written = cap.pointee.count.load(ordering: .relaxed)
    let n = min(frames, cap.pointee.cap - written)
    if n > 0 {
        memcpy(cap.pointee.buf + written, raw, n * MemoryLayout<Float>.size)
        cap.pointee.count.store(written + n, ordering: .releasing)
    }
    return noErr
}

private func formatDBFS(_ linear: Double) -> String {
    linear > 0 ? String(format: "%.1f", 20.0 * log10(linear)) : "-inf"
}

private func runCapture(_ cycles: Int, live: Bool) -> Int32 {
    let targetFrames = live ? liveTotalFrames : totalFrames
    let label = live ? "audio_open" : "cycle"
    if live {
        print("mode=live_audio_opens opens=\(cycles) warmup_frames=\(warmupFrames) analysis_frames=\(liveAnalysisFrames) max_zero_frames=\(liveMaxZeroGap) min_rms_dbfs=-100.0")
    }
    let storage = UnsafeMutablePointer<Float>.allocate(capacity: targetFrames)
    defer { storage.deallocate() }
    var failed = 0
    for cycle in 1...cycles {
        guard let info = resolveAndVerify() else { print("\(label)=\(cycle)/\(cycles) FAIL device_not_found"); failed += 1; continue }
        guard info.failures.isEmpty else { print("\(label)=\(cycle)/\(cycles) FAIL \(info.failures.joined(separator: ","))"); failed += 1; continue }
        let capPtr = UnsafeMutablePointer<Capture>.allocate(capacity: 1)
        capPtr.initialize(to: Capture(buf: storage, cap: targetFrames))
        defer { capPtr.deinitialize(count: 1); capPtr.deallocate() }

        var procID: AudioDeviceIOProcID?
        let createErr = AudioDeviceCreateIOProcID(info.id, captureIOProc, capPtr, &procID)
        guard createErr == noErr, let proc = procID else { print("\(label)=\(cycle)/\(cycles) FAIL create_ioproc(\(createErr))"); failed += 1; continue }
        let startErr = AudioDeviceStart(info.id, proc)
        guard startErr == noErr else {
            let destroyErr = AudioDeviceDestroyIOProcID(info.id, proc)
            print("\(label)=\(cycle)/\(cycles) FAIL start(\(startErr)) destroy(\(destroyErr))")
            if destroyErr != noErr { exit(1) }
            failed += 1
            continue
        }

        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while capPtr.pointee.count.load(ordering: .acquiring) < targetFrames && ContinuousClock.now < deadline { usleep(5_000) }
        let stopErr = AudioDeviceStop(info.id, proc), destroyErr = AudioDeviceDestroyIOProcID(info.id, proc)
        // Never free or reuse storage while an IOProc might still own it.
        if destroyErr != noErr {
            print("\(label)=\(cycle)/\(cycles) FAIL destroy(\(destroyErr))")
            exit(1)
        }
        let got = capPtr.pointee.count.load(ordering: .acquiring)
        let cbs = capPtr.pointee.callbacks.load(ordering: .relaxed), mm = capPtr.pointee.mismatch.load(ordering: .relaxed)

        var fails: [String] = []
        if stopErr != noErr { fails.append("stop(\(stopErr))") }
        if mm > 0 { fails.append("mismatch(\(mm))") }
        if live {
            if got < targetFrames { fails.append("stalled(\(got)/\(targetFrames))") }
            var sumSq = 0.0, peak = 0.0, zRun = 0, maxZero = 0, bad = 0, analyzed = 0, analysisNonZero = 0
            var firstNonZero = -1
            let captured = min(got, targetFrames)
            for i in 0..<captured {
                let x = storage[i]
                if !x.isFinite {
                    bad += 1
                    if i >= warmupFrames { zRun = 0 }
                    continue
                }
                if firstNonZero < 0 && x != 0 { firstNonZero = i }
                if i >= warmupFrames {
                    let d = Double(x)
                    sumSq += d * d
                    peak = max(peak, abs(d))
                    analyzed += 1
                    if x == 0 { zRun += 1; maxZero = max(maxZero, zRun) } else { zRun = 0; analysisNonZero += 1 }
                }
            }
            let rms = analyzed > 0 ? sqrt(sumSq / Double(analyzed)) : 0.0
            if bad > 0 { fails.append("non_finite(\(bad))") }
            if got >= targetFrames {
                if analyzed > 0 && analysisNonZero == 0 {
                    fails.append("all_zero")
                } else if analyzed > 0 && rms < liveMinRMS {
                    fails.append("too_quiet(\(formatDBFS(rms))dBFS)")
                }
                if maxZero > liveMaxZeroGap {
                    fails.append(String(format: "zero_dropout(%d,%.2fms)", maxZero, Double(maxZero) / 48.0))
                }
            }
            if !fails.isEmpty { failed += 1 }
            let first = firstNonZero >= 0 ? String(format: "%d(%.2fms)", firstNonZero, Double(firstNonZero) / 48.0) : "none"
            print(String(format: "audio_open=%d/%d %@ id=%u frames=%d cb=%d rms=%.6f rmsDBFS=%@ peak=%.6f peakDBFS=%@ maxZero=%d(%.2fms) firstNonZero=%@%@",
                         cycle, cycles, fails.isEmpty ? "PASS" : "FAIL", info.id, got, cbs, rms, formatDBFS(rms), peak, formatDBFS(peak),
                         maxZero, Double(maxZero) / 48.0, first, fails.isEmpty ? "" : " reasons=[\(fails.joined(separator: ","))]"))
            continue
        }
        if got < totalFrames { fails.append("short_capture(\(got)/\(totalFrames))") }

        var rms = 0.0, toneRMS = 0.0, corr = 0.0, maxZero = 0, bad = 0
        if got >= totalFrames {
            var sumSq = 0.0, cSum = 0.0, sSum = 0.0, zRun = 0
            let omega = 2.0 * Double.pi * 1_000.0 / 48_000.0
            for i in 0..<analysisFrames {
                let x = storage[warmupFrames + i]
                if !x.isFinite { bad += 1; zRun = 0; continue }
                let d = Double(x)
                sumSq += d * d
                cSum += d * cos(omega * Double(i))
                sSum += d * sin(omega * Double(i))
                if abs(x) <= 1e-6 { zRun += 1; maxZero = max(maxZero, zRun) } else { zRun = 0 }
            }
            rms = sqrt(sumSq / Double(analysisFrames))
            toneRMS = sqrt(2.0 * (cSum * cSum + sSum * sSum)) / Double(analysisFrames)
            corr = toneRMS / max(rms, 1e-12)
            if bad > 0 { fails.append("non_finite(\(bad))") }
            if rms < 0.01 { fails.append("low_rms") }
            if corr < 0.80 { fails.append("low_1khz_corr(\(String(format: "%.3f", corr)))") }
            if maxZero > 8 { fails.append("zero_gap(\(maxZero))") }
        }
        if !fails.isEmpty { failed += 1 }
        print(String(format: "cycle=%d/%d %@ id=%u frames=%d cb=%d rms=%.4f tone=%.4f corr=%.3f maxZero=%d%@",
                     cycle, cycles, fails.isEmpty ? "PASS" : "FAIL", info.id, got, cbs, rms, toneRMS, corr, maxZero,
                     fails.isEmpty ? "" : " reasons=[\(fails.joined(separator: ","))]"))
    }
    if live {
        print("summary mode=live_audio_opens passed=\(cycles - failed) failed=\(failed) total=\(cycles)")
    } else {
        print("summary passed=\(cycles - failed) failed=\(failed) total=\(cycles)")
    }
    return failed == 0 ? 0 : 1
}

@main
struct TapReaderMain {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        // LaunchServices starts the reader outside the test script's process
        // group. Bound a stalled HAL call and leave when that script exits.
        alarm(args.first == "--tone" || args.first == "--live" ? 120 : 10)
        var owner: DispatchSourceProcess?
        if let raw = ProcessInfo.processInfo.environment["MICPRO_TEST_PARENT_PID"],
           let pid = pid_t(raw), pid > 1 {
            guard kill(pid, 0) == 0 else { exit(1) }
            let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .global())
            source.setEventHandler { exit(1) }
            source.resume()
            owner = source
        }
        defer { owner?.cancel() }
        if args == ["--routes"] {
            do {
                let input = try AudioRouting.current(.input)
                let output = try AudioRouting.current(.output)
                let system = try AudioRouting.current(selector: kAudioHardwarePropertyDefaultSystemOutputDevice)
                // AudioObjectIDs are process-local and can be renumbered during publication.
                for id in [input, output, system] {
                    let uid = AudioRouting.string(id, selector: kAudioDevicePropertyDeviceUID)
                    guard !uid.isEmpty else { exit(1) }
                    print(uid)
                }
            } catch {
                print(error.localizedDescription)
                exit(1)
            }
        } else if args == ["--inspect"] {
            guard let info = resolveAndVerify() else { print("FAIL device_not_found \(targetUID)"); exit(1) }
            guard info.failures.isEmpty else { print("FAIL \(info.failures)"); exit(1) }
            let captureDevices = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
            )
            let listed = captureDevices.devices.contains { $0.uniqueID == targetUID }
            let canDefault = AudioRouting.uint32(info.id, selector: kAudioDevicePropertyDeviceCanBeDefaultDevice,
                                                 scope: kAudioObjectPropertyScopeInput)
            var address = AudioRouting.address(kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioObjectPropertyScopeInput)
            var writable = DarwinBoolean(false)
            let status = AudioObjectIsPropertySettable(info.id, &address, &writable)
            print("uid=\(targetUID) id=\(info.id) name=\(info.name) 1 input / 0 outputs, 48000 Hz, mono Float32")
            print("AVCapture=\(listed) canDefault=\(canDefault.map(String.init) ?? "unknown") writable=\(status == noErr && writable.boolValue)")
            guard canDefault == 1 else { print("FAIL cannot_be_default_input"); exit(3) }
            print("PASS default input supported")
        } else if args == ["--absent"] {
            let rawID = translateUID(targetUID)
            guard let visible = try? AudioRouting.devices(includeNonDefault: true) else { print("FAIL audio_routing_enum_failed"); exit(1) }
            let routed = visible.first(where: { $0.uid == targetUID })
            if rawID == kAudioObjectUnknown && routed == nil { print("ABSENT \(targetUID)"); exit(0) }
            print("FAIL present rawID=\(rawID) routedID=\(routed?.id ?? 0)"); exit(1)
        } else if args.count == 2, args[0] == "--tone" || args[0] == "--live", let n = Int(args[1]), (1...50).contains(n) {
            exit(runCapture(n, live: args[0] == "--live"))
        } else {
            print("usage: tap-reader --inspect | --absent | --routes | --tone 1..50 | --live 1..50"); exit(2)
        }
    }
}
