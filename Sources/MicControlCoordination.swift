import Foundation

// MARK: - Virtual Mic Power Modes (Pure Foundation Model)

enum VirtualMicPowerMode: String, CaseIterable, Identifiable, Sendable {
    case smartReady = "smart_ready"
    case fastTalkInstant = "fast_talk_instant"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smartReady: return "Smart Ready"
        case .fastTalkInstant: return "Fast Talk Instant"
        }
    }

    var shortSubtitle: String {
        switch self {
        case .smartReady:
            return "Starts 48 kHz automatically when an app records, stays warm for 30s between takes, then sleeps to save battery."
        case .fastTalkInstant:
            return "Keeps 48 kHz continuously warm while Mic Pro is connected so Fast Talk push-to-talk captures the very first syllable with zero spin-up."
        }
    }
}

// MARK: - Pure Transport & Lock-State Coordination (Offline-Testable)

/// Distinguishes idle 48 kHz warm standby (zero active recording apps) from local audition
/// and genuine external app capture so UI controls and Bluetooth command lanes never treat
/// warm standby as a hard hardware lockout.
enum HDAudioActivityState: Equatable, Sendable {
    case idle
    case warmStandby(mode: VirtualMicPowerMode, remainingSeconds: Int?)
    case localAudition(monitoring: Bool, recordingClip: Bool)
    case liveInApps(clients: [String])
    case legacy16kInApps(clients: [String])

    var isExternalCaptureActive: Bool {
        switch self {
        case .liveInApps, .legacy16kInApps: return true
        default: return false
        }
    }

    var isIdleWarmStandby: Bool {
        if case .warmStandby = self { return true }
        return false
    }

    var activeClientNames: [String] {
        switch self {
        case .liveInApps(let clients), .legacy16kInApps(let clients):
            return clients
        default:
            return []
        }
    }

    var activeClientsSummary: String {
        let names = activeClientNames
        return names.isEmpty ? "another macOS app" : names.joined(separator: ", ")
    }
}

/// Exact, human-visible explanation for any control lock or live-streaming relationship.
/// Ensures no control surface ever renders silently greyed-out switches without saying what holds it.
enum MicControlBannerState: Equatable, Sendable {
    case none
    /// RFCOMM Port 10 + Port 12 coexist live on FW 2.2.0.4: controls remain enabled while app records.
    case liveEditableInApps(clients: [String])
    /// User is auditioning live in Hear Myself / Quick Test Clip: controls remain enabled.
    case liveEditableAudition(monitoring: Bool, recordingClip: Bool)
    /// User explicitly paused Fast Talk Instant mode (won't auto-restart until Resume or app demand).
    case manuallyPausedFastTalkInstant
    /// Another app is using legacy 16 kHz HFP (settings still work via Port 10; user offered 1-click Hi-Fi switch).
    case legacy16kInApps(clients: [String])
    /// An exclusive Port 10 / BLE operation (E-Ink upload, recording export, connect) is running.
    case busyControlOperation(label: String)
    /// Fallback lock only if firmware rejected concurrent Port 10 while an external app is actively capturing.
    case lockedByActiveAudio(clients: [String])
}

struct MicControlPolicyInput: Equatable, Sendable {
    let bluetoothConnected: Bool
    let primaryControlAvailable: Bool
    let port10Authorized: Bool
    let controlChannelBusy: Bool
    let activeControlOperationLabel: String?
    let lc3Active: Bool
    let virtualMicActive: Bool
    let virtualMicPowerMode: VirtualMicPowerMode
    let virtualMicManuallyPaused: Bool
    let virtualMicClientRunning: Bool
    let virtualMicClients: [String]
    let virtualMicWarmSecondsRemaining: Int
    let lc3MonitorEnabled: Bool
    let isRecording48kClip: Bool
    let legacy16kRunning: Bool
    let legacy16kClients: [String]
    let concurrentPort10Allowed: Bool
}

struct MicControlPolicyDecision: Equatable, Sendable {
    let activityState: HDAudioActivityState
    let bannerState: MicControlBannerState
    /// Whether hardware TX settings (Mute, Gain, NR, Tone, Profiles, etc.) are currently editable.
    let canEditTXSettings: Bool
    /// Whether heavy multi-KB transfers (E-Ink upload, Bluetooth recording export) can start cleanly.
    let canStartHeavyPort10Transfer: Bool
    /// True when heavy transfer should first silently pause an idle warm Port 12 stream.
    let heavyTransferShouldYieldWarmStream: Bool
    /// Whether the 1-second Fast Talk Instant keeper should auto-start Port 12 right now.
    let shouldMaintainFastTalkInstant: Bool
}

enum MicControlPolicy {
    static func evaluate(_ input: MicControlPolicyInput, inSettingsEditLease: Bool) -> MicControlPolicyDecision {
        // 1. Classify current audio activity precisely.
        let activity: HDAudioActivityState
        if input.lc3Active && input.virtualMicActive && input.virtualMicClientRunning {
            activity = .liveInApps(clients: input.virtualMicClients)
        } else if input.lc3Active && (input.lc3MonitorEnabled || input.isRecording48kClip) {
            activity = .localAudition(monitoring: input.lc3MonitorEnabled, recordingClip: input.isRecording48kClip)
        } else if input.lc3Active && input.virtualMicActive {
            let rem = input.virtualMicWarmSecondsRemaining > 0 ? input.virtualMicWarmSecondsRemaining : nil
            activity = .warmStandby(mode: input.virtualMicPowerMode, remainingSeconds: rem)
        } else if input.legacy16kRunning {
            activity = .legacy16kInApps(clients: input.legacy16kClients)
        } else {
            activity = .idle
        }

        let baseReady = input.bluetoothConnected && input.primaryControlAvailable && input.port10Authorized

        // 2. Determine whether TX settings are writable.
        //    - Idle, Warm Standby (Smart Ready 30s & Fast Talk Instant), and Local Audition: ALWAYS editable!
        //    - External app capturing 48 kHz: editable when concurrent Port 10+12 is allowed (empirically verified on FW 2.2.0.4).
        //    - Only blocked if an exclusive control-channel operation is running or firmware rejected concurrent Port 10 during live capture.
        let blockedByFallbackAudioLock: Bool
        if case .liveInApps = activity, !input.concurrentPort10Allowed {
            blockedByFallbackAudioLock = true
        } else {
            blockedByFallbackAudioLock = false
        }

        let canEditTX = baseReady && !input.controlChannelBusy && !blockedByFallbackAudioLock

        // 3. Heavy multi-KB transfers (E-Ink / Recordings): allowed when idle or in idle warm standby
        //    (by silently yielding the warm stream first), blocked during active live capture or control ops.
        let canHeavyTransfer = input.bluetoothConnected
            && input.primaryControlAvailable
            && !input.controlChannelBusy
            && !activity.isExternalCaptureActive
            && !(input.lc3MonitorEnabled || input.isRecording48kClip)
        let shouldYieldWarmForHeavy = canHeavyTransfer && activity.isIdleWarmStandby

        // 4. Transparent UI banner state (never leave the user guessing why anything is locked or active).
        let banner: MicControlBannerState
        if !input.bluetoothConnected || !input.port10Authorized {
            banner = .none // Dedicated offline / unlock coach sections handle these states.
        } else if input.controlChannelBusy {
            banner = .busyControlOperation(label: input.activeControlOperationLabel ?? "Bluetooth Operation")
        } else if blockedByFallbackAudioLock {
            banner = .lockedByActiveAudio(clients: activity.activeClientNames)
        } else {
            switch activity {
            case .liveInApps(let clients):
                banner = .liveEditableInApps(clients: clients)
            case .localAudition(let mon, let rec):
                banner = .liveEditableAudition(monitoring: mon, recordingClip: rec)
            case .legacy16kInApps(let clients):
                banner = .legacy16kInApps(clients: clients)
            case .idle, .warmStandby:
                if input.virtualMicPowerMode == .fastTalkInstant && input.virtualMicManuallyPaused && !input.lc3Active {
                    banner = .manuallyPausedFastTalkInstant
                } else {
                    banner = .none
                }
            }
        }

        // 5. Fast Talk Instant keeper: respects manual Pause AND active 6s editing lease!
        let shouldMaintainInstant = input.virtualMicPowerMode == .fastTalkInstant
            && !input.virtualMicManuallyPaused
            && !inSettingsEditLease
            && input.bluetoothConnected
            && !input.controlChannelBusy
            && !input.legacy16kRunning

        return MicControlPolicyDecision(
            activityState: activity,
            bannerState: banner,
            canEditTXSettings: canEditTX,
            canStartHeavyPort10Transfer: canHeavyTransfer,
            heavyTransferShouldYieldWarmStream: shouldYieldWarmForHeavy,
            shouldMaintainFastTalkInstant: shouldMaintainInstant
        )
    }

    static func recordingsPausedReason(
        bluetoothConnected: Bool,
        internalRecording: Bool,
        activityState: HDAudioActivityState
    ) -> String? {
        guard bluetoothConnected else { return nil }
        if internalRecording {
            return "On-device recording is active. Recordings become available here once recording stops."
        }
        if activityState.isExternalCaptureActive {
            return "Bluetooth file access pauses while \(activityState.activeClientsSummary) is using the microphone so live audio stays uninterrupted."
        }
        if case .localAudition = activityState {
            return "Pause live headphone audition or test clip recording to browse files over Bluetooth."
        }
        return nil
    }
}
