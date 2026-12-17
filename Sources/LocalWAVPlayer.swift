import AVFoundation
import Foundation

@MainActor
final class LocalWAVPlayer: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    var onStateChange: (@MainActor (_ isPlaying: Bool, _ url: URL?, _ currentTime: TimeInterval, _ duration: TimeInterval) -> Void)?

    var isPlaying: Bool { player?.isPlaying == true }
    var currentURL: URL? { player?.url }
    var currentTime: TimeInterval { player?.currentTime ?? 0 }
    var duration: TimeInterval { player?.duration ?? 0 }

    func normalizedMeter() -> Double {
        guard let p = player, p.isPlaying else { return 0 }
        p.updateMeters()
        let db = Double(p.averagePower(forChannel: 0))
        return max(0, min(1, (db + 55.0) / 55.0))
    }

    func toggle(url: URL) {
        if let p = player, p.url == url {
            if p.isPlaying {
                p.pause()
                onStateChange?(false, url, p.currentTime, p.duration)
            } else {
                p.play()
                onStateChange?(true, url, p.currentTime, p.duration)
            }
            return
        }
        play(url: url)
    }

    func play(url: URL) {
        stop(notify: false)
        do {
            let audioPlayer = try AVAudioPlayer(contentsOf: url)
            audioPlayer.delegate = self
            audioPlayer.isMeteringEnabled = true
            audioPlayer.prepareToPlay()
            audioPlayer.play()
            self.player = audioPlayer
            onStateChange?(true, url, 0, audioPlayer.duration)
        } catch {
            onStateChange?(false, nil, 0, 0)
        }
    }

    func seek(to seconds: TimeInterval, url: URL? = nil) {
        if let targetURL = url, player?.url != targetURL {
            do {
                let audioPlayer = try AVAudioPlayer(contentsOf: targetURL)
                audioPlayer.delegate = self
                audioPlayer.isMeteringEnabled = true
                audioPlayer.prepareToPlay()
                audioPlayer.currentTime = max(0, min(audioPlayer.duration, seconds))
                self.player = audioPlayer
                onStateChange?(false, targetURL, audioPlayer.currentTime, audioPlayer.duration)
                return
            } catch {
                return
            }
        }
        guard let p = player else { return }
        p.currentTime = max(0, min(p.duration, seconds))
        onStateChange?(p.isPlaying, p.url, p.currentTime, p.duration)
    }

    func skip(by delta: TimeInterval, url: URL? = nil) {
        let base = (url == nil || player?.url == url) ? currentTime : 0
        seek(to: base + delta, url: url)
    }

    func stop(notify: Bool = true) {
        player?.stop()
        player = nil
        if notify {
            onStateChange?(false, nil, 0, 0)
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finishedID = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == finishedID else { return }
            let finishedURL = current.url
            let dur = current.duration
            current.currentTime = 0
            self.onStateChange?(false, finishedURL, 0, dur)
        }
    }
}
