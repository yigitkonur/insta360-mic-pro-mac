import Foundation

struct LiveRetryState: Sendable {
    typealias Interruption = LC3AudioSession.Interruption

    static let idleRequired: TimeInterval = 3.0
    static let wakeRetryDelay: TimeInterval = 4.0

    enum HFPState: String, Sendable { case idle, busy, unknown }

    enum Action: Equatable, Sendable {
        case none
        case wait(reason: String)
        case start(reason: String)
        case fail(String)
    }

    private enum WaitKind: Equatable, Sendable {
        case initialUnknown, hfpCollision, wakeRetry, stallRetry
    }

    private var waitKind: WaitKind?
    private var postHFPWake = false
    private var wakeRetryAvailable = false
    private var stallRetryAvailable = true
    private var idleStart: TimeInterval?
    private var earliestStart: TimeInterval?

    private(set) var starts = 0
    private(set) var collisions = 0
    private(set) var successfulSessions = 0
    private(set) var restarts = 0

    var waiting: Bool { waitKind != nil }

    func continuityPassed(failed: Bool, underruns: Int) -> Bool {
        !failed && collisions == 0 && starts == 1 && restarts == 0 && successfulSessions == 1 && !waiting
            && underruns == 0
    }

    static func sanitizedError(interruption: Interruption?, fallback: String?) -> String {
        switch interruption {
        case .legacyInput: return "Legacy 16 kHz HFP collision detected."
        case .stalled: return "48 kHz wireless stream stopped receiving packets."
        case .noFrames: return "Mic Pro didn't start 48 kHz streaming. Try toggling Bluetooth connection."
        case nil: return fallback ?? "Live LC3 session stopped unexpectedly."
        }
    }

    mutating func initialAction(hfp: HFPState) -> Action {
        if hfp == .idle { return .start(reason: "initial_start") }
        if hfp == .busy {
            collisions += 1
            beginHFPWait(idleSince: nil, kind: .hfpCollision)
            return .wait(reason: "initial_hfp_busy")
        }
        beginHFPWait(idleSince: nil, kind: .initialUnknown)
        return .wait(reason: "initial_hfp_unknown")
    }

    mutating func sessionEnded(
        hfp: HFPState, interruption: Interruption?, packets: Int, error: String?, now: TimeInterval
    ) -> Action {
        if hfp == .busy || interruption == .legacyInput {
            collisions += 1
            beginHFPWait(idleSince: hfp == .idle ? now : nil, kind: .hfpCollision)
            return .wait(reason: hfp == .busy ? "hfp_collision_active" : "hfp_collision_just_released")
        }
        if interruption == .stalled && packets > 0 && hfp == .idle {
            guard stallRetryAvailable else { return .fail("Live LC3 stream stalled again after restart.") }
            stallRetryAvailable = false
            waitKind = .stallRetry
            idleStart = now
            earliestStart = nil
            return .wait(reason: "stall_retry_wait")
        }
        if postHFPWake && packets == 0 && interruption == .noFrames {
            guard wakeRetryAvailable else { return .fail("No packets received on wake retry after HFP release.") }
            wakeRetryAvailable = false
            waitKind = .wakeRetry
            idleStart = hfp == .idle ? now : nil
            earliestStart = now + Self.wakeRetryDelay
            return .wait(reason: "no_packets_wake_retry_wait")
        }
        return .fail(Self.sanitizedError(interruption: interruption, fallback: error))
    }

    mutating func poll(hfp: HFPState, now: TimeInterval) -> Action {
        guard let activeWait = waitKind else { return .none }
        if hfp == .busy {
            if activeWait != .hfpCollision { collisions += 1 }
            beginHFPWait(idleSince: nil, kind: .hfpCollision)
            return .none
        }
        guard hfp == .idle else {
            idleStart = nil
            return .none
        }
        if idleStart == nil { idleStart = now }
        if let earliest = earliestStart, now < earliest { return .none }
        guard let since = idleStart, now - since >= Self.idleRequired else { return .none }
        waitKind = nil
        idleStart = nil
        earliestStart = nil
        switch activeWait {
        case .initialUnknown, .hfpCollision:
            return .start(reason: starts > 0 ? "hfp_idle_restart" : "hfp_idle_initial_start")
        case .wakeRetry: return .start(reason: "wake_retry")
        case .stallRetry: return .start(reason: "stall_retry")
        }
    }

    mutating func recordStart() {
        if starts > 0 { restarts += 1 }
        starts += 1
    }

    mutating func recordSessionFrames(_ frames: Int) {
        if frames > 0 { successfulSessions += 1 }
    }

    private mutating func beginHFPWait(idleSince: TimeInterval?, kind: WaitKind) {
        waitKind = kind
        idleStart = idleSince
        earliestStart = nil
        postHFPWake = true
        wakeRetryAvailable = true
    }
}
