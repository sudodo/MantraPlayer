import AVFoundation
import Foundation
import MediaPlayer

protocol ProvisioningProfileProviding {
    func fetchExpirationDate() -> Date?
}

struct EmbeddedProvisioningProfileProvider: ProvisioningProfileProviding {
    private let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    func fetchExpirationDate() -> Date? {
        guard let profileURL = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let profileData = try? Data(contentsOf: profileURL),
              let plistData = extractPlistData(from: profileData),
              let plistObject = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil),
              let plist = plistObject as? [String: Any] else {
            return nil
        }

        return plist["ExpirationDate"] as? Date
    }

    private func extractPlistData(from profileData: Data) -> Data? {
        guard let profileString = String(data: profileData, encoding: .ascii)
                ?? String(data: profileData, encoding: .utf8),
              let start = profileString.range(of: "<plist"),
              let end = profileString.range(of: "</plist>") else {
            return nil
        }

        let plistXML = String(profileString[start.lowerBound...end.upperBound])
        return plistXML.data(using: .utf8)
    }
}

protocol AudioSessionConfiguring {
    func configurePlaybackSession() throws
}

struct DefaultAudioSessionConfigurator: AudioSessionConfiguring {
    func configurePlaybackSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [])
        try session.setActive(true, options: [])
    }
}

@MainActor
final class MantraPlayerViewModel: ObservableObject {
    @Published private(set) var playCount: Int
    @Published private(set) var isPlaying = false
    @Published private(set) var audioDisplayName: String?
    @Published private(set) var bgmDisplayName: String?
    @Published var bgmVolume: Float
    @Published var isAlertPresented = false
    @Published private(set) var alertMessage: String?
    @Published var showResetConfirmation = false
    @Published private(set) var signingExpiryText = "Signing expiry info unavailable"
    @Published private(set) var isSigningExpiryWarning = false

    var hasAudio: Bool { audioURL != nil }

    private var audioURL: URL?
    private var bgmURL: URL?
    private let mantraPlayer: AudioPlayerControlling
    private let bgmPlayer: AudioPlayerControlling
    private let userDefaults: UserDefaults
    private let fileManager: FileManager
    private let documentsDirectory: URL
    private let audioSessionConfigurator: AudioSessionConfiguring
    private let nowPlayingUpdater: NowPlayingUpdating
    private let remoteCommandConfigurator: RemoteCommandConfiguring
    private let provisioningProfileProvider: ProvisioningProfileProviding
    private let nowProvider: () -> Date
    private let signingExpiryWarningThreshold: TimeInterval

    private enum Keys {
        static let playCount = "mantra_totalPlayCount"
        static let audioFileName = "mantra_audioFileName"
        static let audioDisplayName = "mantra_audioDisplayName"
        static let bgmFileName = "bgm_audioFileName"
        static let bgmDisplayName = "bgm_audioDisplayName"
        static let bgmVolume = "bgm_volume"
    }

    init(
        userDefaults: UserDefaults = .standard,
        fileManager: FileManager = .default,
        documentsDirectory: URL? = nil,
        mantraAudioPlayer: AudioPlayerControlling = AudioPlayerService(),
        bgmAudioPlayer: AudioPlayerControlling = AudioPlayerService(),
        audioSessionConfigurator: AudioSessionConfiguring = DefaultAudioSessionConfigurator(),
        nowPlayingUpdater: NowPlayingUpdating = SystemNowPlayingUpdater(),
        remoteCommandConfigurator: RemoteCommandConfiguring = SystemRemoteCommandConfigurator(),
        provisioningProfileProvider: ProvisioningProfileProviding = EmbeddedProvisioningProfileProvider(),
        nowProvider: @escaping () -> Date = Date.init,
        signingExpiryWarningThreshold: TimeInterval = 3 * 24 * 60 * 60
    ) {
        self.userDefaults = userDefaults
        self.fileManager = fileManager
        self.documentsDirectory = documentsDirectory ?? fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.mantraPlayer = mantraAudioPlayer
        self.bgmPlayer = bgmAudioPlayer
        self.audioSessionConfigurator = audioSessionConfigurator
        self.nowPlayingUpdater = nowPlayingUpdater
        self.remoteCommandConfigurator = remoteCommandConfigurator
        self.provisioningProfileProvider = provisioningProfileProvider
        self.nowProvider = nowProvider
        self.signingExpiryWarningThreshold = signingExpiryWarningThreshold
        self.playCount = userDefaults.integer(forKey: Keys.playCount)

        if userDefaults.object(forKey: Keys.bgmVolume) != nil {
            self.bgmVolume = max(0.0, min(userDefaults.float(forKey: Keys.bgmVolume), 1.0))
        } else {
            self.bgmVolume = 0.35
        }

        loadSavedAudio()
        setupCallbacks()
        observeAudioInterruptions()
        refreshSigningExpiryStatus()
        remoteCommandConfigurator.configure(
            play: { [weak self] in self?.startPlayback() },
            pause: { [weak self] in self?.pausePlayback() },
            isPlaying: { [weak self] in self?.isPlaying ?? false }
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func togglePlayback() {
        isPlaying ? pausePlayback() : startPlayback()
    }

    func startPlayback() {
        guard let audioURL else {
            presentAlert(message: "Please select an audio file first.")
            return
        }

        guard fileManager.fileExists(atPath: audioURL.path) else {
            handleMissingFile()
            return
        }

        do {
            try audioSessionConfigurator.configurePlaybackSession()

            try mantraPlayer.load(url: audioURL)
            mantraPlayer.setNumberOfLoops(0)
            mantraPlayer.play()

            if let bgmURL {
                if fileManager.fileExists(atPath: bgmURL.path) {
                    try bgmPlayer.load(url: bgmURL)
                    bgmPlayer.setNumberOfLoops(-1)
                    bgmPlayer.volume = bgmVolume
                    bgmPlayer.play()
                } else {
                    handleMissingBgmFile()
                }
            }

            isPlaying = true
            updateNowPlaying(isPlaying: true)
        } catch {
            isPlaying = false
            presentAlert(message: "Playback failed: \(error.localizedDescription)")
            updateNowPlaying(isPlaying: false)
        }
    }

    func pausePlayback() {
        isPlaying = false
        mantraPlayer.pause()
        bgmPlayer.pause()
        updateNowPlaying(isPlaying: false)
    }

    func stopPlayback() {
        isPlaying = false
        mantraPlayer.stop()
        bgmPlayer.stop()
        updateNowPlaying(isPlaying: false)
    }

    func resetCount() {
        playCount = 0
        persistPlayCount()
    }

    func handlePickedFile(_ url: URL) {
        stopPlayback()

        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let destination = try copyToDocuments(from: url)
            audioURL = destination
            audioDisplayName = url.lastPathComponent
            persistAudioMetadata(fileName: destination.lastPathComponent, displayName: audioDisplayName ?? destination.lastPathComponent)
            clearAlert()
            updateNowPlaying(isPlaying: false)
        } catch {
            presentAlert(message: "Failed to import file: \(error.localizedDescription)")
        }
    }

    func handlePickedBgmFile(_ url: URL) {
        stopPlayback()

        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let destination = try copyToDocuments(from: url, baseName: "bgm_audio")
            bgmURL = destination
            bgmDisplayName = url.lastPathComponent
            persistBgmMetadata(fileName: destination.lastPathComponent, displayName: bgmDisplayName ?? destination.lastPathComponent)
            clearAlert()
            updateNowPlaying(isPlaying: false)
        } catch {
            presentAlert(message: "Failed to import BGM file: \(error.localizedDescription)")
        }
    }

    func setBgmVolume(_ volume: Float) {
        let clamped = max(0.0, min(volume, 1.0))
        bgmVolume = clamped
        userDefaults.set(clamped, forKey: Keys.bgmVolume)
        userDefaults.synchronize()
        bgmPlayer.volume = clamped
    }

    func clearBgm() {
        stopPlayback()
        bgmURL = nil
        bgmDisplayName = nil
        userDefaults.removeObject(forKey: Keys.bgmFileName)
        userDefaults.removeObject(forKey: Keys.bgmDisplayName)
        updateNowPlaying(isPlaying: false)
    }

    func dismissAlert() {
        alertMessage = nil
        isAlertPresented = false
    }

    func handlePlaybackCompletion() {
        guard isPlaying else { return }
        playCount += 1
        persistPlayCount()
        mantraPlayer.restart()
        updateNowPlaying(isPlaying: true)
    }

    func refreshSigningExpiryStatus() {
        guard let expirationDate = provisioningProfileProvider.fetchExpirationDate() else {
            signingExpiryText = "Signing expiry info unavailable"
            isSigningExpiryWarning = false
            return
        }

        let remaining = expirationDate.timeIntervalSince(nowProvider())
        if remaining <= 0 {
            signingExpiryText = "Signing has expired"
            isSigningExpiryWarning = true
            return
        }

        let totalHours = max(1, Int(ceil(remaining / 3600)))
        let days = totalHours / 24
        let hours = totalHours % 24

        if days > 0 {
            signingExpiryText = "Signing expires in \(days)d \(hours)h"
        } else {
            signingExpiryText = "Signing expires in \(hours)h"
        }

        isSigningExpiryWarning = remaining <= signingExpiryWarningThreshold
    }

    private func setupCallbacks() {
        mantraPlayer.onFinish = { [weak self] in
            self?.handlePlaybackCompletion()
        }
        // BGM completion should not affect play count.
        bgmPlayer.onFinish = nil
    }

    private func loadSavedAudio() {
        if let fileName = userDefaults.string(forKey: Keys.audioFileName) {
            let savedURL = documentsDirectory.appendingPathComponent(fileName)
            if fileManager.fileExists(atPath: savedURL.path) {
                audioURL = savedURL
                audioDisplayName = userDefaults.string(forKey: Keys.audioDisplayName) ?? savedURL.lastPathComponent
            } else {
                handleMissingFile()
            }
        }

        if let fileName = userDefaults.string(forKey: Keys.bgmFileName) {
            let savedURL = documentsDirectory.appendingPathComponent(fileName)
            if fileManager.fileExists(atPath: savedURL.path) {
                bgmURL = savedURL
                bgmDisplayName = userDefaults.string(forKey: Keys.bgmDisplayName) ?? savedURL.lastPathComponent
            } else {
                handleMissingBgmFile()
            }
        }
    }

    private func persistPlayCount() {
        userDefaults.set(playCount, forKey: Keys.playCount)
        userDefaults.synchronize()
    }

    private func persistAudioMetadata(fileName: String, displayName: String) {
        userDefaults.set(fileName, forKey: Keys.audioFileName)
        userDefaults.set(displayName, forKey: Keys.audioDisplayName)
        userDefaults.synchronize()
    }

    private func persistBgmMetadata(fileName: String, displayName: String) {
        userDefaults.set(fileName, forKey: Keys.bgmFileName)
        userDefaults.set(displayName, forKey: Keys.bgmDisplayName)
        userDefaults.synchronize()
    }

    private func copyToDocuments(from sourceURL: URL, baseName: String = "mantra_audio") throws -> URL {
        let ext = sourceURL.pathExtension
        let destinationName = ext.isEmpty ? baseName : "\(baseName).\(ext)"
        let destinationURL = documentsDirectory.appendingPathComponent(destinationName)

        if fileManager.fileExists(atPath: destinationURL.path) {
            try fileManager.removeItem(at: destinationURL)
        }

        try fileManager.copyItem(at: sourceURL, to: destinationURL)
        return destinationURL
    }

    private func handleMissingFile() {
        audioURL = nil
        audioDisplayName = nil
        userDefaults.removeObject(forKey: Keys.audioFileName)
        userDefaults.removeObject(forKey: Keys.audioDisplayName)
        presentAlert(message: "Audio file not found. Please select again.")
        nowPlayingUpdater.clear()
    }

    private func handleMissingBgmFile() {
        bgmURL = nil
        bgmDisplayName = nil
        userDefaults.removeObject(forKey: Keys.bgmFileName)
        userDefaults.removeObject(forKey: Keys.bgmDisplayName)
        // Keep mantra behavior unchanged; show a non-blocking alert.
        presentAlert(message: "BGM file not found. Please select again.")
    }

    private func presentAlert(message: String) {
        alertMessage = message
        isAlertPresented = true
    }

    private func clearAlert() {
        alertMessage = nil
        isAlertPresented = false
    }

    private func updateNowPlaying(isPlaying: Bool) {
        guard let audioURL else {
            nowPlayingUpdater.clear()
            return
        }

        let title = audioDisplayName ?? audioURL.lastPathComponent
        nowPlayingUpdater.update(
            title: title,
            duration: mantraPlayer.duration,
            elapsed: mantraPlayer.currentTime,
            isPlaying: isPlaying
        )
    }

    private func observeAudioInterruptions() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioSessionInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
    }

    @objc private func handleAudioSessionInterruption(_ notification: Notification) {
        guard let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        if type == .began {
            pausePlayback()
        }
    }
}
protocol NowPlayingUpdating {
    func update(title: String, duration: TimeInterval, elapsed: TimeInterval, isPlaying: Bool)
    func clear()
}

struct SystemNowPlayingUpdater: NowPlayingUpdating {
    func update(title: String, duration: TimeInterval, elapsed: TimeInterval, isPlaying: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]

        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clear() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}

protocol RemoteCommandConfiguring {
    func configure(
        play: @escaping () -> Void,
        pause: @escaping () -> Void,
        isPlaying: @escaping () -> Bool
    )
}

struct SystemRemoteCommandConfigurator: RemoteCommandConfiguring {
    private static var configured = false

    func configure(
        play: @escaping () -> Void,
        pause: @escaping () -> Void,
        isPlaying: @escaping () -> Bool
    ) {
        guard !Self.configured else { return }

        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { _ in
            play()
            return .success
        }
        center.pauseCommand.addTarget { _ in
            pause()
            return .success
        }
        center.togglePlayPauseCommand.addTarget { _ in
            if isPlaying() {
                pause()
            } else {
                play()
            }
            return .success
        }
        center.stopCommand.isEnabled = false
        Self.configured = true
    }
}
