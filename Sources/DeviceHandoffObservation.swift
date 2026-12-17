import Foundation

private final class HandoffObserverRuntime: NSObject {
    var model = HandoffObservation()
    var timer: WeakRunLoopTimer?
    deinit { timer?.invalidate() }
}

extension Probe {
    private var handoffObserver: HandoffObserverRuntime {
        if let value = handoffObserverStorage as? HandoffObserverRuntime { return value }
        let value = HandoffObserverRuntime()
        handoffObserverStorage = value
        return value
    }
    private var handoffObservationSnapshot: HandoffObservation.Snapshot {
        HandoffObservation.Snapshot(classicConnected: SystemBattery.device()?.isConnected() == true,
                                    appBLEState: peripheral.map { String($0.state.rawValue) } ?? "none",
                                    connectionsSuppressed: handoffSuppressed)
    }
    private func logHandoffObservation(_ events: [HandoffObservation.Event]) {
        for event in events {
            let phase: String
            switch event.kind {
            case .started: phase = "started"
            case .changed: phase = "changed"
            case .ended(let reason): phase = "ended:" + reason
            }
            log(String(format: "Handoff read-only observation generation=%d %@ +%.1fs classic=%@ app_ble=%@ suppressed=%@ phone=unknown",
                       event.generation, phase, event.elapsed, String(event.snapshot.classicConnected),
                       event.snapshot.appBLEState, String(event.snapshot.connectionsSuppressed)))
        }
    }
    func startHandoffObservation() {
        let observer = handoffObserver
        observer.timer?.invalidate(); observer.timer = nil
        logHandoffObservation(observer.model.begin(at: ProcessInfo.processInfo.systemUptime, snapshot: handoffObservationSnapshot))
        let generation = observer.model.generation
        observer.timer = WeakRunLoopTimer(timeInterval: 1, repeats: true) { [weak self, weak observer] in
            guard let self = self, let observer = observer else { return }
            self.logHandoffObservation(observer.model.observe(at: ProcessInfo.processInfo.systemUptime,
                                                             snapshot: self.handoffObservationSnapshot, generation: generation))
            if !observer.model.active {
                observer.timer?.invalidate()
                observer.timer = nil
            }
        }
    }
    func stopHandoffObservation(source: String) {
        let observer = handoffObserver
        logHandoffObservation(observer.model.finish(at: ProcessInfo.processInfo.systemUptime,
                                                    snapshot: handoffObservationSnapshot, reason: "return-to-mac:" + source))
        observer.timer?.invalidate(); observer.timer = nil
    }
}
