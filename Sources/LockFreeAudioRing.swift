import Foundation
import Synchronization

// MARK: - Lock-Free SPSC Mono Float32 Ring Buffer (Real-Time Audio Thread Safe)

/// Single-producer (LC3 decode queue), single-consumer (CoreAudio HAL IOProc / AVAudioSourceNode)
/// lock-free ring buffer.
///
/// Strict SPSC single-writer ownership invariants:
/// - `writeIndex` is written exclusively by the producer (`pushInt16`) and loaded `.acquiring` by the consumer.
/// - `readIndex` and `primed` are written exclusively by the consumer (`popStereoInterleaved`/`popMono`)
///   and loaded `.acquiring` by the producer/observers.
/// - Backlog capping (`maxBacklogSamples`) happens strictly on the consumer side with a 5 ms crossfade
///   so `readIndex` is never raced and transitions stay click-free.
final class LockFreeAudioRing: @unchecked Sendable {
    let capacity: Int = 16_384 // power of two (~341 ms @ 48 kHz)
    private let mask: Int = 16_383
    let preRollSamples: Int = 1_440 // 30 ms jitter tolerance
    let maxBacklogSamples: Int = 4_800 // 100 ms max lag cap
    private let fadeSamples: Int = 240 // 5 ms anti-click ramp

    private let buffer: UnsafeMutablePointer<Float>
    private let writeIndex = Atomic<Int>(0)
    private let readIndex = Atomic<Int>(0)
    private let primed = Atomic<Bool>(false)
    private var fadeInRemaining: Int = 0
    private var fadeOutStartSample: Float = 0
    private var lastSample: Float = 0

    init() {
        buffer = UnsafeMutablePointer<Float>.allocate(capacity: capacity)
        buffer.initialize(repeating: 0, count: capacity)
    }

    deinit {
        buffer.deinitialize(count: capacity)
        buffer.deallocate()
    }

    var availableSamples: Int {
        let w = writeIndex.load(ordering: .acquiring)
        let r = readIndex.load(ordering: .acquiring)
        return max(0, w &- r)
    }

    /// True once primed for active playback or once enough pre-roll samples are buffered to start on the next pop.
    var isPrimed: Bool {
        primed.load(ordering: .acquiring) || availableSamples >= preRollSamples
    }

    /// Call only while consumer IOProc is stopped (before `AudioDeviceStart` or after `AudioDeviceDestroyIOProcID`).
    func reset() {
        let w = writeIndex.load(ordering: .acquiring)
        readIndex.store(w, ordering: .releasing)
        primed.store(false, ordering: .releasing)
        fadeInRemaining = 0
        fadeOutStartSample = 0
        lastSample = 0
    }

    /// Producer thread (dedicated LC3 decode queue): push 48 kHz mono Int16 PCM samples.
    /// Strict SPSC: producer ONLY loads `readIndex` and stores `writeIndex`.
    func pushInt16(_ src: UnsafePointer<Int16>, count: Int) {
        guard count > 0 else { return }
        let r = readIndex.load(ordering: .acquiring)
        var w = writeIndex.load(ordering: .relaxed)

        let freeSpace = capacity - (w &- r)
        let toWrite = min(count, max(0, freeSpace - 1))
        for i in 0..<toWrite {
            buffer[(w &+ i) & mask] = Float(src[i]) / 32768.0
        }
        w &+= toWrite
        writeIndex.store(w, ordering: .releasing)
    }

    /// Consumer thread (CoreAudio real-time IOProc): pull frames into stereo interleaved Float32 buffer.
    /// Strict SPSC: consumer ONLY loads `writeIndex` and stores `readIndex` / `primed`.
    /// Zero locks, zero allocations, zero ObjC/Swift runtime calls.
    func popStereoInterleaved(into dst: UnsafeMutablePointer<Float>, frames: Int) {
        guard frames > 0 else { return }
        var isPrimedNow = primed.load(ordering: .relaxed)
        var r = readIndex.load(ordering: .relaxed)
        let w = writeIndex.load(ordering: .acquiring)
        var available = w &- r

        if !isPrimedNow {
            if available >= preRollSamples {
                isPrimedNow = true
                primed.store(true, ordering: .releasing)
                fadeOutStartSample = lastSample
                fadeInRemaining = fadeSamples
            }
        }

        if !isPrimedNow || available <= 0 {
            if lastSample != 0 {
                let ramp = min(frames, fadeSamples)
                for i in 0..<ramp {
                    let g = Float(ramp - i) / Float(ramp)
                    let s = lastSample * g
                    dst[i * 2] = s
                    dst[i * 2 + 1] = s
                }
                for i in ramp..<frames {
                    dst[i * 2] = 0
                    dst[i * 2 + 1] = 0
                }
                lastSample = 0
            } else {
                memset(dst, 0, frames * 2 * MemoryLayout<Float>.size)
            }
            if available <= 0 && isPrimedNow {
                primed.store(false, ordering: .releasing)
                fadeOutStartSample = 0
                fadeInRemaining = fadeSamples
            }
            return
        }

        // Cap latency on the consumer side if Bluetooth delivered a burst after brief interference.
        if available > maxBacklogSamples {
            r = w &- preRollSamples
            available = preRollSamples
            fadeOutStartSample = lastSample
            fadeInRemaining = fadeSamples
        }

        let toRead = min(frames, available)
        for i in 0..<toRead {
            var s = buffer[(r &+ i) & mask]
            if fadeInRemaining > 0 {
                let gain = Float(fadeSamples - fadeInRemaining) / Float(fadeSamples)
                s = fadeOutStartSample * (1.0 - gain) + s * gain
                fadeInRemaining -= 1
            }
            dst[i * 2] = s
            dst[i * 2 + 1] = s
            lastSample = s
        }
        r &+= toRead
        readIndex.store(r, ordering: .releasing)

        if toRead < frames {
            // Underrun tail: smoothly decay last sample to zero so zero clicks occur.
            let remaining = frames - toRead
            let ramp = min(remaining, fadeSamples)
            for i in 0..<ramp {
                let g = Float(ramp - i) / Float(ramp)
                let s = lastSample * g
                let idx = (toRead + i) * 2
                dst[idx] = s
                dst[idx + 1] = s
            }
            for i in ramp..<remaining {
                let idx = (toRead + i) * 2
                dst[idx] = 0
                dst[idx + 1] = 0
            }
            lastSample = 0
            fadeOutStartSample = 0
            primed.store(false, ordering: .releasing)
            fadeInRemaining = fadeSamples
        }
    }

    /// Consumer thread (AVAudioSourceNode mono headphone monitor): pull mono Float32 samples.
    /// Includes matching 5 ms anti-click fade-in/out and crossfade on backlog trim.
    func popMono(into dst: UnsafeMutablePointer<Float>, frames: Int) {
        guard frames > 0 else { return }
        var isPrimedNow = primed.load(ordering: .relaxed)
        var r = readIndex.load(ordering: .relaxed)
        let w = writeIndex.load(ordering: .acquiring)
        var available = w &- r

        if !isPrimedNow {
            if available >= preRollSamples {
                isPrimedNow = true
                primed.store(true, ordering: .releasing)
                fadeOutStartSample = lastSample
                fadeInRemaining = fadeSamples
            }
        }

        if !isPrimedNow || available <= 0 {
            if lastSample != 0 {
                let ramp = min(frames, fadeSamples)
                for i in 0..<ramp {
                    let g = Float(ramp - i) / Float(ramp)
                    dst[i] = lastSample * g
                }
                if ramp < frames {
                    memset(dst.advanced(by: ramp), 0, (frames - ramp) * MemoryLayout<Float>.size)
                }
                lastSample = 0
            } else {
                memset(dst, 0, frames * MemoryLayout<Float>.size)
            }
            if available <= 0 && isPrimedNow {
                primed.store(false, ordering: .releasing)
                fadeOutStartSample = 0
                fadeInRemaining = fadeSamples
            }
            return
        }

        if available > maxBacklogSamples {
            r = w &- preRollSamples
            available = preRollSamples
            fadeOutStartSample = lastSample
            fadeInRemaining = fadeSamples
        }

        let toRead = min(frames, available)
        for i in 0..<toRead {
            var s = buffer[(r &+ i) & mask]
            if fadeInRemaining > 0 {
                let gain = Float(fadeSamples - fadeInRemaining) / Float(fadeSamples)
                s = fadeOutStartSample * (1.0 - gain) + s * gain
                fadeInRemaining -= 1
            }
            dst[i] = s
            lastSample = s
        }
        r &+= toRead
        readIndex.store(r, ordering: .releasing)

        if toRead < frames {
            let remaining = frames - toRead
            let ramp = min(remaining, fadeSamples)
            for i in 0..<ramp {
                let g = Float(ramp - i) / Float(ramp)
                dst[toRead + i] = lastSample * g
            }
            if ramp < remaining {
                memset(dst.advanced(by: toRead + ramp), 0, (remaining - ramp) * MemoryLayout<Float>.size)
            }
            lastSample = 0
            fadeOutStartSample = 0
            primed.store(false, ordering: .releasing)
            fadeInRemaining = fadeSamples
        }
    }
}
