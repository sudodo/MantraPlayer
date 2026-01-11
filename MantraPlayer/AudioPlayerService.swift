import AVFoundation
import Foundation

protocol AudioPlayerControlling: AnyObject {
    var onFinish: (() -> Void)? { get set }
    var currentURL: URL? { get }
    var currentTime: TimeInterval { get }
    var duration: TimeInterval { get }
    var volume: Float { get set }

    func load(url: URL) throws
    func setNumberOfLoops(_ loops: Int)
    func play()
    func pause()
    func stop()
    func restart()
}

final class AudioPlayerService: NSObject, AudioPlayerControlling, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private(set) var currentURL: URL?
    var onFinish: (() -> Void)?

    var volume: Float {
        get { player?.volume ?? 1.0 }
        set { player?.volume = max(0.0, min(newValue, 1.0)) }
    }

    var currentTime: TimeInterval {
        player?.currentTime ?? 0
    }

    var duration: TimeInterval {
        player?.duration ?? 0
    }

    func load(url: URL) throws {
        if currentURL != url || player == nil {
            player = try AVAudioPlayer(contentsOf: url)
            player?.delegate = self
            player?.prepareToPlay()
            currentURL = url
        }
    }

    func setNumberOfLoops(_ loops: Int) {
        player?.numberOfLoops = loops
    }

    func play() {
        player?.play()
    }

    func pause() {
        player?.pause()
    }

    func stop() {
        player?.stop()
        player?.currentTime = 0
    }

    func restart() {
        player?.currentTime = 0
        player?.play()
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard flag else { return }
        DispatchQueue.main.async { [weak self] in
            self?.onFinish?()
        }
    }
}
