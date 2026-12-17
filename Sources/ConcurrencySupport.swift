import Foundation
import os
import Synchronization

/// Thread-safe, weak-referencing main-runloop timer trampoline that prevents retain cycles,
/// avoids Swift 6 `@Sendable` closure capture warnings for main-thread controllers, and
/// guarantees `Timer.invalidate()` runs on the main thread with zero post-invalidate callbacks.
final class WeakRunLoopTimer: @unchecked Sendable {
    private final class Trampoline: NSObject, @unchecked Sendable {
        let handler: () -> Void
        let cancelled = Atomic<Bool>(false)
        init(handler: @escaping () -> Void) {
            self.handler = handler
        }
        @objc func fire(_ timer: Timer) {
            guard !cancelled.load(ordering: .acquiring) else {
                timer.invalidate()
                return
            }
            handler()
        }
    }

    private struct TimerBox: @unchecked Sendable {
        var timer: Timer?
        var invalidated = false
    }

    private let trampoline: Trampoline
    private let state = OSAllocatedUnfairLock(initialState: TimerBox())

    init(timeInterval: TimeInterval, repeats: Bool, handler: @escaping () -> Void) {
        let trampoline = Trampoline(handler: handler)
        self.trampoline = trampoline
        let scheduled = Timer(
            timeInterval: timeInterval,
            target: trampoline,
            selector: #selector(Trampoline.fire(_:)),
            userInfo: nil,
            repeats: repeats
        )
        let box = SendableBox(scheduled)
        state.withLock { $0.timer = box.value }
        if Thread.isMainThread {
            RunLoop.main.add(scheduled, forMode: .common)
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self else {
                    box.value.invalidate()
                    return
                }
                let stillActive = self.state.withLock { !$0.invalidated && $0.timer === box.value }
                if stillActive {
                    RunLoop.main.add(box.value, forMode: .common)
                } else {
                    box.value.invalidate()
                }
            }
        }
    }

    func invalidate() {
        trampoline.cancelled.store(true, ordering: .releasing)
        let existing: SendableBox<Timer>? = state.withLock { box in
            box.invalidated = true
            let current = box.timer
            box.timer = nil
            return current.map(SendableBox.init)
        }
        guard let existing else { return }
        if Thread.isMainThread {
            existing.value.invalidate()
        } else {
            DispatchQueue.main.async {
                existing.value.invalidate()
            }
        }
    }

    deinit {
        invalidate()
    }
}

/// Weak reference box whose underlying legacy Objective-C/AppKit controller is strictly
/// dereferenced on `@MainActor`, preventing cross-thread mutation while bridging into `Task`.
struct MainThreadWeakBox<Object: AnyObject>: @unchecked Sendable {
    private weak var storage: Object?

    init(_ object: Object) {
        self.storage = object
    }

    @MainActor
    var value: Object? {
        storage
    }
}

/// Explicit, narrowly scoped transfer box for legacy Foundation/IOBluetooth reference types
/// (e.g., `IOBluetoothDevice` passed to a single blocking `openConnection`/`closeConnection`
/// queue, or serialized JSON dictionaries handed back to `@MainActor`).
struct SendableBox<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}
