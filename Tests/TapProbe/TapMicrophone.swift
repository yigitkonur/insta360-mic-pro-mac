import AudioToolbox
import CoreAudio
import Darwin
import Foundation
import os
import Synchronization

enum TapMicrophoneError: LocalizedError, Sendable {
    case uidAlreadyInUse(String, AudioDeviceID)
    case outputUnitUnavailable
    case outputUnitSetupFailed(String, OSStatus)
    case selfProcessObjectUnavailable(pid_t)
    case processTapCreationFailed(OSStatus)
    case tapReadBackFailed(String, OSStatus)
    case tapVerificationFailed(String)
    case aggregateCreationFailed(OSStatus)
    case topologyVerificationFailed(String)
    case outputUnitStartFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .uidAlreadyInUse(let uid, let existingID):
            return "Audio device UID '\(uid)' is already owned by device \(existingID); refusing to evict another owner."
        case .outputUnitUnavailable:
            return "Default output AudioComponent could not be located."
        case .outputUnitSetupFailed(let step, let status):
            return "Output AudioUnit \(step) failed (OSStatus \(status))."
        case .selfProcessObjectUnavailable(let pid):
            return "CoreAudio process object for current PID \(pid) is unavailable."
        case .processTapCreationFailed(let status):
            return "AudioHardwareCreateProcessTap failed (OSStatus \(status))."
        case .tapReadBackFailed(let property, let status):
            return "Failed to read back tap \(property) (OSStatus \(status))."
        case .tapVerificationFailed(let reason):
            return "Process tap verification failed: \(reason)"
        case .aggregateCreationFailed(let status):
            return "AudioHardwareCreateAggregateDevice failed (OSStatus \(status))."
        case .topologyVerificationFailed(let reason):
            return "Aggregate device topology verification failed: \(reason)"
        case .outputUnitStartFailed(let status):
            return "AudioOutputUnitStart failed (OSStatus \(status))."
        }
    }
}

/// Driverless 48 kHz mono virtual microphone backed by a public self-PID `.muted` CoreAudio
/// Process Tap wrapped in a public tap-only aggregate device.
@MainActor
final class TapMicrophone {
    nonisolated static let uid = "com.yigitkonur.mic-pro-powerpack.tap.v2"
    nonisolated static let name = "Mic Pro 48 kHz"

    private nonisolated static let targetSampleRate: Double = 48_000.0
    private nonisolated static let sampleRateTolerance: Double = 1.0

    private final class RenderContext: @unchecked Sendable {
        let ring: LockFreeAudioRing
        let allowSamples = Atomic<Bool>(false)
        let rendered = Atomic<Bool>(false)

        init(ring: LockFreeAudioRing) {
            self.ring = ring
        }
    }

    private struct OwnedResources: @unchecked Sendable {
        var outputUnit: AudioComponentInstance?
        var outputUnitInitialized = false
        var outputUnitStarted = false
        var aggregateDeviceID: AudioDeviceID = AudioDeviceID(kAudioObjectUnknown)
        var processTapID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
        var observers: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
        var guardPipe: Pipe?
        var guardProcess: Process?
        var latencyActivityToken: NSObjectProtocol?
    }

    private nonisolated static let observerQueue = DispatchQueue(
        label: "com.yigitkonur.micpro.tap-observer", qos: .userInteractive
    )

    private(set) var deviceID: AudioDeviceID = AudioDeviceID(kAudioObjectUnknown)
    private var sourceID = AudioObjectID(kAudioObjectUnknown)
    nonisolated let ring = LockFreeAudioRing()

    private nonisolated let renderContext: RenderContext
    private nonisolated let cleanupLock = OSAllocatedUnfairLock(initialState: OwnedResources())

    init() {
        self.renderContext = RenderContext(ring: ring)
    }

    deinit {
        let snapshot = cleanupLock.withLock { state -> OwnedResources in
            let copy = state
            state = OwnedResources()
            return copy
        }
        Self.teardown(snapshot, renderContext: renderContext)
    }

    func start() throws {
        if deviceID != kAudioObjectUnknown {
            return
        }

        // Never evict an existing device that already owns our UID.
        let existingDevice = Self.translateUID(Self.uid)
        guard existingDevice == kAudioObjectUnknown else {
            throw TapMicrophoneError.uidAlreadyInUse(Self.uid, existingDevice)
        }

        renderContext.allowSamples.store(false, ordering: .releasing)
        var resources = OwnedResources()

        do {
            // 1. Prepare and initialize the DefaultOutput AudioUnit WITHOUT starting IO so our
            // process connects to CoreAudio HAL while sending zero samples.
            let unit = try Self.makeInitializedOutputUnit(context: renderContext)
            resources.outputUnit = unit
            resources.outputUnitInitialized = true

            // 2. Resolve our own process object ID (only this PID will be tapped).
            let selfPID = getpid()
            guard let selfProcessID = Self.resolveSelfProcessObjectID(pid: selfPID) else {
                throw TapMicrophoneError.selfProcessObjectUnavailable(selfPID)
            }

            // 3. Create public, self-PID-only, non-exclusive, mono, permanently .muted process tap.
            let tapDesc = CATapDescription(monoMixdownOfProcesses: [selfProcessID])
            tapDesc.name = Self.name
            tapDesc.uuid = UUID()
            tapDesc.isPrivate = false
            tapDesc.isExclusive = false
            tapDesc.isMono = true
            tapDesc.isMixdown = true
            tapDesc.muteBehavior = .muted

            // Public Core Audio objects can survive an abrupt process exit.
            // The guard blocks on a pipe and only knows this run's random tap UUID.
            let pipe = Pipe()
            let guardProcess = Process()
            guardProcess.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/MicProTapGuard")
            guardProcess.arguments = [tapDesc.uuid.uuidString]
            guardProcess.standardInput = pipe
            try guardProcess.run()
            resources.guardProcess = guardProcess
            resources.guardPipe = pipe

            var tapID = AudioObjectID(kAudioObjectUnknown)
            let tapStatus = AudioHardwareCreateProcessTap(tapDesc, &tapID)
            guard tapStatus == noErr, tapID != kAudioObjectUnknown else {
                throw TapMicrophoneError.processTapCreationFailed(tapStatus)
            }
            resources.processTapID = tapID

            // 4. Read back and verify the tap description, UID, and channel format.
            let tapUID = try Self.verifyProcessTap(tapID, expectedProcessID: selfProcessID)

            guard UUID(uuidString: tapUID) == tapDesc.uuid else {
                throw TapMicrophoneError.tapVerificationFailed("tap identity changed during publication")
            }

            // Re-check UID ownership immediately prior to creating the public aggregate.
            let concurrentOwner = Self.translateUID(Self.uid)
            guard concurrentOwner == kAudioObjectUnknown else {
                throw TapMicrophoneError.uidAlreadyInUse(Self.uid, concurrentOwner)
            }

            // 5. Create public tap-only aggregate device: no hardware subdevices, no tapautostart.
            let aggregateComposition: [String: Any] = [
                kAudioAggregateDeviceUIDKey: Self.uid,
                kAudioAggregateDeviceNameKey: Self.name,
                kAudioAggregateDeviceIsPrivateKey: 0,
                kAudioAggregateDeviceIsStackedKey: 0,
                kAudioAggregateDeviceSubDeviceListKey: [[String: Any]](),
                kAudioAggregateDeviceTapListKey: [
                    [
                        kAudioSubTapUIDKey: tapUID,
                    ]
                ],
            ]

            var aggID = AudioDeviceID(kAudioObjectUnknown)
            let aggStatus = AudioHardwareCreateAggregateDevice(aggregateComposition as CFDictionary, &aggID)
            guard aggStatus == noErr, aggID != kAudioObjectUnknown else {
                throw TapMicrophoneError.aggregateCreationFailed(aggStatus)
            }
            resources.aggregateDeviceID = aggID

            // 6. Read back and verify public tap-only aggregate topology (1 in, 0 out, 48 kHz)
            // and re-verify permanent mute BEFORE sending any samples.
            try Self.verifyAggregateTopology(aggID, expectedTapUID: tapUID)
            // The unit is stopped. Arm the gate before installing observers so a
            // change during verification cannot be overwritten by a later unlock.
            renderContext.allowSamples.store(true, ordering: .releasing)
            let listener: AudioObjectPropertyListenerBlock = { [renderContext] _, _ in
                renderContext.allowSamples.store(false, ordering: .releasing)
            }
            for (id, selector) in [(tapID, kAudioTapPropertyDescription),
                                   (aggID, kAudioAggregateDevicePropertyTapList),
                                   (aggID, kAudioAggregateDevicePropertyFullSubDeviceList),
                                   (aggID, kAudioDevicePropertyDeviceIsAlive)] {
                var address = AudioRouting.address(selector)
                let status = AudioObjectAddPropertyListenerBlock(id, &address, Self.observerQueue, listener)
                guard status == noErr else {
                    throw TapMicrophoneError.tapVerificationFailed("cannot monitor property \(selector) (OSStatus \(status))")
                }
                resources.observers.append((id, address, listener))
            }
            _ = try Self.verifyProcessTap(tapID, expectedProcessID: selfProcessID)
            try Self.verifyAggregateTopology(aggID, expectedTapUID: tapUID, prepare: false)

            let startStatus = AudioOutputUnitStart(unit)
            guard startStatus == noErr else {
                throw TapMicrophoneError.outputUnitStartFailed(startStatus)
            }
            resources.outputUnitStarted = true

            resources.latencyActivityToken = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .latencyCritical],
                reason: "Rendering 48 kHz audio into driverless tap virtual microphone"
            )

            let committed = resources
            let displaced = cleanupLock.withLock { state -> OwnedResources in
                let prev = state
                state = committed
                return prev
            }
            Self.teardown(displaced, renderContext: nil)
            deviceID = aggID
            sourceID = selfProcessID
        } catch {
            Self.teardown(resources, renderContext: renderContext)
            deviceID = AudioDeviceID(kAudioObjectUnknown)
            throw error
        }
    }

    func checkRunning() throws {
        guard renderContext.rendered.exchange(false, ordering: .acquiringAndReleasing) else {
            throw TapMicrophoneError.tapVerificationFailed("the render callback stopped")
        }
        let (tapID, guardProcess) = cleanupLock.withLock { ($0.processTapID, $0.guardProcess) }
        guard guardProcess?.isRunning == true, renderContext.allowSamples.load(ordering: .acquiring),
              Self.translateUID(Self.uid) == deviceID else {
            throw TapMicrophoneError.tapVerificationFailed("tap changed or input disappeared")
        }
        let tapUID = try Self.verifyProcessTap(tapID, expectedProcessID: sourceID)
        try Self.verifyAggregateTopology(deviceID, expectedTapUID: tapUID, prepare: false)
    }

    func stop() {
        let snapshot = cleanupLock.withLock { state -> OwnedResources in
            let copy = state
            state = OwnedResources()
            return copy
        }
        deviceID = AudioDeviceID(kAudioObjectUnknown)
        sourceID = kAudioObjectUnknown
        Self.teardown(snapshot, renderContext: renderContext)
        ring.reset()
    }

    // MARK: - Lock-Free AudioUnit Output Renderer

    private nonisolated static let renderCallback: AURenderCallback = {
        inRefCon, ioActionFlags, _, _, inNumberFrames, ioData -> OSStatus in
        guard let ioData else { return noErr }
        let context = Unmanaged<RenderContext>.fromOpaque(inRefCon).takeUnretainedValue()
        let abl = UnsafeMutableAudioBufferListPointer(ioData)
        let frames = Int(inNumberFrames)
        guard frames > 0 else { return noErr }

        guard context.allowSamples.load(ordering: .acquiring) else {
            for index in 0..<abl.count {
                if let data = abl[index].mData {
                    memset(data, 0, Int(abl[index].mDataByteSize))
                }
            }
            ioActionFlags.pointee.insert(.unitRenderAction_OutputIsSilence)
            return noErr
        }

        guard let first = abl.first, let raw = first.mData else { return noErr }
        let capacityFrames = Int(first.mDataByteSize) / MemoryLayout<Float>.size
        let count = min(frames, capacityFrames)
        let dst = raw.assumingMemoryBound(to: Float.self)
        context.ring.popMono(into: dst, frames: count)
        context.rendered.store(true, ordering: .releasing)
        if count < capacityFrames {
            memset(dst.advanced(by: count), 0, (capacityFrames - count) * MemoryLayout<Float>.size)
        }
        if abl.count > 1 {
            for index in 1..<abl.count {
                if let data = abl[index].mData {
                    memset(data, 0, Int(abl[index].mDataByteSize))
                }
            }
        }
        return noErr
    }

    private nonisolated static func makeInitializedOutputUnit(context: RenderContext) throws -> AudioComponentInstance {
        var desc = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_DefaultOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        guard let component = AudioComponentFindNext(nil, &desc) else {
            throw TapMicrophoneError.outputUnitUnavailable
        }

        var unit: AudioComponentInstance?
        let newStatus = AudioComponentInstanceNew(component, &unit)
        guard newStatus == noErr, let validUnit = unit else {
            throw TapMicrophoneError.outputUnitSetupFailed("creation", newStatus)
        }

        do {
            var format = AudioStreamBasicDescription(
                mSampleRate: targetSampleRate,
                mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagsNativeFloatPacked,
                mBytesPerPacket: UInt32(MemoryLayout<Float>.size),
                mFramesPerPacket: 1,
                mBytesPerFrame: UInt32(MemoryLayout<Float>.size),
                mChannelsPerFrame: 1,
                mBitsPerChannel: UInt32(MemoryLayout<Float>.size * 8),
                mReserved: 0
            )
            let formatStatus = AudioUnitSetProperty(
                validUnit,
                kAudioUnitProperty_StreamFormat,
                kAudioUnitScope_Input,
                0,
                &format,
                UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            )
            guard formatStatus == noErr else {
                throw TapMicrophoneError.outputUnitSetupFailed("stream format", formatStatus)
            }

            var callbackStruct = AURenderCallbackStruct(
                inputProc: renderCallback,
                inputProcRefCon: Unmanaged.passUnretained(context).toOpaque()
            )
            let callbackStatus = AudioUnitSetProperty(
                validUnit,
                kAudioUnitProperty_SetRenderCallback,
                kAudioUnitScope_Input,
                0,
                &callbackStruct,
                UInt32(MemoryLayout<AURenderCallbackStruct>.size)
            )
            guard callbackStatus == noErr else {
                throw TapMicrophoneError.outputUnitSetupFailed("render callback", callbackStatus)
            }

            let initStatus = AudioUnitInitialize(validUnit)
            guard initStatus == noErr else {
                throw TapMicrophoneError.outputUnitSetupFailed("initialize", initStatus)
            }
            return validUnit
        } catch {
            _ = AudioComponentInstanceDispose(validUnit)
            throw error
        }
    }

    // MARK: - Shutdown and crash recovery

    private nonisolated static func teardown(_ resources: OwnedResources, renderContext: RenderContext?) {
        // Gate samples off and stop the output AudioUnit FIRST so no audio can ever reach
        // hardware output while the .muted process tap is being torn down.
        renderContext?.allowSamples.store(false, ordering: .releasing)

        if let unit = resources.outputUnit {
            if resources.outputUnitStarted {
                _ = AudioOutputUnitStop(unit)
            }
            if resources.outputUnitInitialized {
                _ = AudioUnitUninitialize(unit)
            }
            _ = AudioComponentInstanceDispose(unit)
        }

        for (id, address, listener) in resources.observers {
            var addr = address
            _ = AudioObjectRemovePropertyListenerBlock(id, &addr, observerQueue, listener)
        }
        if resources.aggregateDeviceID != kAudioObjectUnknown {
            _ = AudioHardwareDestroyAggregateDevice(resources.aggregateDeviceID)
        }

        if resources.processTapID != kAudioObjectUnknown {
            _ = AudioHardwareDestroyProcessTap(resources.processTapID)
        }

        try? resources.guardPipe?.fileHandleForWriting.close()
        if let token = resources.latencyActivityToken {
            ProcessInfo.processInfo.endActivity(token)
        }
    }

    // After EOF, the owner either finished teardown or died. Never remove an
    // active tap or a device based on the public name or stable UID alone.
    static func watchOwner(uuid: UUID) throws {
        _ = FileHandle.standardInput.readDataToEndOfFile()
        alarm(8)
        for _ in 0..<100 {
            let tap = translateUID(uuid.uuidString, selector: kAudioHardwarePropertyTranslateUIDToTap)
            guard tap != kAudioObjectUnknown else { return }
            let desc = try readTapDescription(tap)
            guard desc.uuid == uuid, desc.name == name, desc.muteBehavior == .muted,
                  !desc.isExclusive, !desc.isPrivate else { return }
            if !desc.processes.isEmpty {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                continue
            }
            let device = translateUID(uid)
            if device != kAudioObjectUnknown,
               AudioRouting.string(device, selector: kAudioObjectPropertyName) == name,
               AudioRouting.uint32(device, selector: kAudioObjectPropertyClass) == kAudioAggregateDeviceClassID,
               let composition = try dictionaryProperty(device, selector: kAudioAggregateDevicePropertyComposition),
               (composition[kAudioAggregateDeviceSubDeviceListKey] as? [Any])?.isEmpty == true,
               let list = composition[kAudioAggregateDeviceTapListKey] as? [[String: Any]], list.count == 1,
               let identifier = list[0][kAudioSubTapUIDKey] as? String, UUID(uuidString: identifier) == uuid {
                _ = AudioHardwareDestroyAggregateDevice(device)
            }
            _ = AudioHardwareDestroyProcessTap(tap)
            return
        }
    }

    // MARK: - CoreAudio HAL Verification Helpers

    private nonisolated static func translateUID(
        _ uid: String, selector: AudioObjectPropertySelector = kAudioHardwarePropertyTranslateUIDToDevice
    ) -> AudioDeviceID {
        var cfUID: CFString = uid as CFString
        var addr = AudioRouting.address(selector)
        var dev = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafePointer(to: &cfUID) { ptr in
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &addr,
                UInt32(MemoryLayout<CFString>.size),
                ptr,
                &size,
                &dev
            )
        }
        return status == noErr ? dev : AudioDeviceID(kAudioObjectUnknown)
    }

    private nonisolated static func resolveSelfProcessObjectID(pid: pid_t) -> AudioObjectID? {
        for attempt in 0..<10 {
            var mutablePID = pid
            var addr = AudioRouting.address(kAudioHardwarePropertyTranslatePIDToProcessObject)
            var processID = AudioObjectID(kAudioObjectUnknown)
            var size = UInt32(MemoryLayout<AudioObjectID>.size)
            let status = withUnsafePointer(to: &mutablePID) { ptr in
                AudioObjectGetPropertyData(
                    AudioObjectID(kAudioObjectSystemObject),
                    &addr,
                    UInt32(MemoryLayout<pid_t>.size),
                    ptr,
                    &size,
                    &processID
                )
            }
            if status == noErr, processID != kAudioObjectUnknown {
                var pidAddr = AudioRouting.address(kAudioProcessPropertyPID)
                var reportedPID: pid_t = 0
                var pidSize = UInt32(MemoryLayout<pid_t>.size)
                if AudioObjectGetPropertyData(processID, &pidAddr, 0, nil, &pidSize, &reportedPID) == noErr,
                   reportedPID == pid {
                    return processID
                }
            }
            if attempt < 9 {
                Thread.sleep(forTimeInterval: 0.015)
            }
        }
        return nil
    }

    private nonisolated static func readTapDescription(_ tapID: AudioObjectID) throws -> CATapDescription {
        // Retry briefly on kAudioHardwareBadObjectError for the macOS 15 coreaudiod publication race.
        var lastDescStatus: OSStatus = noErr
        var readBackDesc: CATapDescription?
        for attempt in 0..<10 {
            var rawDesc: Unmanaged<CATapDescription>?
            var size = UInt32(MemoryLayout<Unmanaged<CATapDescription>?>.size)
            var addr = AudioRouting.address(kAudioTapPropertyDescription)
            let status = withUnsafeMutablePointer(to: &rawDesc) { ptr in
                AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, UnsafeMutableRawPointer(ptr))
            }
            if status == noErr, let desc = rawDesc?.takeRetainedValue() {
                readBackDesc = desc
                break
            }
            lastDescStatus = status
            if status == kAudioHardwareBadObjectError && attempt < 9 {
                Thread.sleep(forTimeInterval: 0.025)
                continue
            }
            throw TapMicrophoneError.tapReadBackFailed("description", status)
        }

        guard let desc = readBackDesc else {
            throw TapMicrophoneError.tapReadBackFailed("description", lastDescStatus)
        }

        return desc
    }

    private nonisolated static func verifyProcessTap(
        _ tapID: AudioObjectID,
        expectedProcessID: AudioObjectID
    ) throws -> String {
        let desc = try readTapDescription(tapID)
        guard desc.muteBehavior == .muted else {
            throw TapMicrophoneError.tapVerificationFailed("expected muteBehavior .muted, got \(desc.muteBehavior.rawValue)")
        }
        guard !desc.isPrivate else {
            throw TapMicrophoneError.tapVerificationFailed("expected public tap (isPrivate == false)")
        }
        guard !desc.isExclusive else {
            throw TapMicrophoneError.tapVerificationFailed("expected non-exclusive tap (isExclusive == false)")
        }
        guard desc.isMono else {
            throw TapMicrophoneError.tapVerificationFailed("expected mono tap (isMono == true)")
        }
        guard desc.processes == [expectedProcessID] else {
            throw TapMicrophoneError.tapVerificationFailed("expected processes [\(expectedProcessID)], got \(desc.processes)")
        }
        guard desc.deviceUID == nil else {
            throw TapMicrophoneError.tapVerificationFailed("expected process-scoped tap with nil deviceUID, got '\(desc.deviceUID ?? "")'")
        }

        let tapUID = AudioRouting.string(tapID, selector: kAudioTapPropertyUID)
        guard !tapUID.isEmpty else {
            throw TapMicrophoneError.tapVerificationFailed("empty kAudioTapPropertyUID")
        }

        var tapFormat = AudioStreamBasicDescription()
        var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var formatAddr = AudioRouting.address(kAudioTapPropertyFormat)
        let formatStatus = AudioObjectGetPropertyData(tapID, &formatAddr, 0, nil, &formatSize, &tapFormat)
        guard formatStatus == noErr else {
            throw TapMicrophoneError.tapReadBackFailed("format", formatStatus)
        }
        guard tapFormat.mChannelsPerFrame == 1 else {
            throw TapMicrophoneError.tapVerificationFailed("expected 1 tap channel, got \(tapFormat.mChannelsPerFrame)")
        }

        return tapUID
    }

    private nonisolated static func verifyAggregateTopology(
        _ aggregateID: AudioDeviceID,
        expectedTapUID: String, prepare: Bool = true
    ) throws {
        // Wait briefly for coreaudiod to publish the aggregate device and attach its input stream.
        for attempt in 0..<(prepare ? 50 : 0) {
            let alive = (AudioRouting.uint32(aggregateID, selector: kAudioDevicePropertyDeviceIsAlive) ?? 0) != 0
            let inChannels = AudioRouting.channels(aggregateID, scope: kAudioObjectPropertyScopeInput)
            if alive && inChannels > 0 {
                break
            }
            if attempt < 49 {
                Thread.sleep(forTimeInterval: 0.01)
            }
        }

        let readUID = AudioRouting.string(aggregateID, selector: kAudioDevicePropertyDeviceUID)
        guard readUID == Self.uid else {
            throw TapMicrophoneError.topologyVerificationFailed("UID mismatch: expected '\(Self.uid)', got '\(readUID)'")
        }

        let alive = (AudioRouting.uint32(aggregateID, selector: kAudioDevicePropertyDeviceIsAlive) ?? 0) != 0
        guard alive else {
            throw TapMicrophoneError.topologyVerificationFailed("aggregate device is not alive")
        }

        let hidden = (AudioRouting.uint32(aggregateID, selector: kAudioDevicePropertyIsHidden) ?? 0) != 0
        guard !hidden else {
            throw TapMicrophoneError.topologyVerificationFailed("aggregate device is hidden")
        }

        guard !AudioRouting.isPrivateAggregate(aggregateID) else {
            throw TapMicrophoneError.topologyVerificationFailed("aggregate device is private; expected public")
        }

        guard let composition = try dictionaryProperty(aggregateID, selector: kAudioAggregateDevicePropertyComposition) else {
            throw TapMicrophoneError.topologyVerificationFailed("missing aggregate composition dictionary")
        }
        if let priv = boolValue(composition[kAudioAggregateDeviceIsPrivateKey]), priv {
            throw TapMicrophoneError.topologyVerificationFailed("composition reports private == true")
        }
        if let autoStart = boolValue(composition[kAudioAggregateDeviceTapAutoStartKey]), autoStart {
            throw TapMicrophoneError.topologyVerificationFailed("composition reports tapautostart == true")
        }
        if let subDevices = composition[kAudioAggregateDeviceSubDeviceListKey] as? [Any], !subDevices.isEmpty {
            throw TapMicrophoneError.topologyVerificationFailed("composition contains \(subDevices.count) hardware subdevices")
        }

        let fullSubDevices = try cfStringArrayProperty(aggregateID, selector: kAudioAggregateDevicePropertyFullSubDeviceList)
        guard fullSubDevices.isEmpty else {
            throw TapMicrophoneError.topologyVerificationFailed("expected 0 subdevices, got \(fullSubDevices)")
        }

        let activeSubDevices = try audioObjectIDArrayProperty(aggregateID, selector: kAudioAggregateDevicePropertyActiveSubDeviceList)
        guard activeSubDevices.isEmpty else {
            throw TapMicrophoneError.topologyVerificationFailed("expected 0 active subdevices, got \(activeSubDevices)")
        }

        let tapList = try cfStringArrayProperty(aggregateID, selector: kAudioAggregateDevicePropertyTapList)
        guard tapList.count == 1, tapList[0].caseInsensitiveCompare(expectedTapUID) == .orderedSame else {
            throw TapMicrophoneError.topologyVerificationFailed("expected tap list [\(expectedTapUID)], got \(tapList)")
        }

        let inputChannels = AudioRouting.channels(aggregateID, scope: kAudioObjectPropertyScopeInput)
        let outputChannels = AudioRouting.channels(aggregateID, scope: kAudioObjectPropertyScopeOutput)
        guard inputChannels == 1, outputChannels == 0 else {
            throw TapMicrophoneError.topologyVerificationFailed("expected 1 input / 0 output channels, got \(inputChannels) in / \(outputChannels) out")
        }

        // Verify 48 kHz nominal sample rate; if not yet 48 kHz and settable, request 48 kHz and read back.
        var nominalRate = try nominalSampleRate(of: aggregateID)
        if prepare, abs(nominalRate - targetSampleRate) > sampleRateTolerance {
            if setNominalSampleRateIfSettable(aggregateID, rate: targetSampleRate) {
                for attempt in 0..<20 {
                    nominalRate = try nominalSampleRate(of: aggregateID)
                    if abs(nominalRate - targetSampleRate) <= sampleRateTolerance {
                        break
                    }
                    if attempt < 19 {
                        Thread.sleep(forTimeInterval: 0.01)
                    }
                }
            }
        }
        guard abs(nominalRate - targetSampleRate) <= sampleRateTolerance else {
            throw TapMicrophoneError.topologyVerificationFailed("expected 48000 Hz nominal rate, got \(nominalRate) Hz")
        }

        // Verify input stream virtual format matches 1 channel at 48 kHz.
        let inputStreams = try audioObjectIDArrayProperty(
            aggregateID,
            selector: kAudioDevicePropertyStreams,
            scope: kAudioObjectPropertyScopeInput
        )
        guard inputStreams.count == 1, let inputStreamID = inputStreams.first else {
            throw TapMicrophoneError.topologyVerificationFailed("expected 1 input stream, got \(inputStreams.count)")
        }

        var streamFormat = AudioStreamBasicDescription()
        var streamFormatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var streamFormatAddr = AudioRouting.address(kAudioStreamPropertyVirtualFormat)
        let streamStatus = AudioObjectGetPropertyData(inputStreamID, &streamFormatAddr, 0, nil, &streamFormatSize, &streamFormat)
        guard streamStatus == noErr else {
            throw TapMicrophoneError.topologyVerificationFailed("failed to read input stream format (OSStatus \(streamStatus))")
        }
        guard streamFormat.mChannelsPerFrame == 1 else {
            throw TapMicrophoneError.topologyVerificationFailed("expected 1 input stream channel, got \(streamFormat.mChannelsPerFrame)")
        }
        guard abs(streamFormat.mSampleRate - targetSampleRate) <= sampleRateTolerance else {
            throw TapMicrophoneError.topologyVerificationFailed("expected 48000 Hz input stream rate, got \(streamFormat.mSampleRate) Hz")
        }
    }

    private nonisolated static func nominalSampleRate(of deviceID: AudioDeviceID) throws -> Double {
        var addr = AudioRouting.address(kAudioDevicePropertyNominalSampleRate)
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        let status = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &rate)
        guard status == noErr else {
            throw TapMicrophoneError.topologyVerificationFailed("failed to read nominal sample rate (OSStatus \(status))")
        }
        return rate
    }

    private nonisolated static func setNominalSampleRateIfSettable(_ deviceID: AudioDeviceID, rate: Double) -> Bool {
        var addr = AudioRouting.address(kAudioDevicePropertyNominalSampleRate)
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr, settable.boolValue else {
            return false
        }
        var mutableRate: Float64 = rate
        return AudioObjectSetPropertyData(
            deviceID,
            &addr,
            0,
            nil,
            UInt32(MemoryLayout<Float64>.size),
            &mutableRate
        ) == noErr
    }

    private nonisolated static func dictionaryProperty(
        _ objectID: AudioObjectID,
        selector: AudioObjectPropertySelector
    ) throws -> [String: Any]? {
        var addr = AudioRouting.address(selector)
        guard AudioObjectHasProperty(objectID, &addr) else { return nil }
        var raw: Unmanaged<CFDictionary>?
        var size = UInt32(MemoryLayout<Unmanaged<CFDictionary>?>.size)
        let status = withUnsafeMutablePointer(to: &raw) { ptr in
            AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, UnsafeMutableRawPointer(ptr))
        }
        guard status == noErr else {
            throw TapMicrophoneError.topologyVerificationFailed("failed to read dictionary property \(selector) (OSStatus \(status))")
        }
        return raw?.takeRetainedValue() as? [String: Any]
    }

    private nonisolated static func cfStringArrayProperty(
        _ objectID: AudioObjectID,
        selector: AudioObjectPropertySelector
    ) throws -> [String] {
        var addr = AudioRouting.address(selector)
        guard AudioObjectHasProperty(objectID, &addr) else { return [] }
        var raw: Unmanaged<CFArray>?
        var size = UInt32(MemoryLayout<Unmanaged<CFArray>?>.size)
        let status = withUnsafeMutablePointer(to: &raw) { ptr in
            AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, UnsafeMutableRawPointer(ptr))
        }
        guard status == noErr else {
            throw TapMicrophoneError.topologyVerificationFailed("failed to read string array property \(selector) (OSStatus \(status))")
        }
        guard let array = raw?.takeRetainedValue() as? [String] else {
            return []
        }
        return array
    }

    private nonisolated static func audioObjectIDArrayProperty(
        _ objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) throws -> [AudioObjectID] {
        var addr = AudioRouting.address(selector, scope: scope)
        guard AudioObjectHasProperty(objectID, &addr) else { return [] }
        var size: UInt32 = 0
        let sizeStatus = AudioObjectGetPropertyDataSize(objectID, &addr, 0, nil, &size)
        guard sizeStatus == noErr else {
            throw TapMicrophoneError.topologyVerificationFailed("failed to read array size for property \(selector) (OSStatus \(sizeStatus))")
        }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return [] }
        var ids = [AudioObjectID](repeating: AudioObjectID(kAudioObjectUnknown), count: count)
        let status = ids.withUnsafeMutableBytes { buf in
            AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, buf.baseAddress!)
        }
        guard status == noErr else {
            throw TapMicrophoneError.topologyVerificationFailed("failed to read object array property \(selector) (OSStatus \(status))")
        }
        return ids
    }

    private nonisolated static func boolValue(_ raw: Any?) -> Bool? {
        if let flag = raw as? Bool { return flag }
        if let num = raw as? NSNumber { return num.boolValue }
        return nil
    }
}
