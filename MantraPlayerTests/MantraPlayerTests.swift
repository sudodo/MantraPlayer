import Foundation
import XCTest
@testable import MantraPlayer

final class MantraPlayerTests: XCTestCase {
    func testPlaybackCompletionIncrementsCountAndRestarts() async throws {
        let suiteName = "MantraPlayerTests.playback"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let tempDir = try makeTempDirectory()
        let sampleAudio = tempDir.appendingPathComponent("sample.m4a")
        try Data("audio".utf8).write(to: sampleAudio)

        let mockPlayer = MockAudioPlayer()

        let viewModel = await MantraPlayerViewModel(
            userDefaults: defaults,
            fileManager: FileManager.default,
            documentsDirectory: tempDir,
            mantraAudioPlayer: mockPlayer,
            bgmAudioPlayer: MockAudioPlayer(),
            audioSessionConfigurator: StubAudioSessionConfigurator(),
            nowPlayingUpdater: StubNowPlayingUpdater(),
            remoteCommandConfigurator: NoopRemoteCommandConfigurator()
        )

        await viewModel.handlePickedFile(sampleAudio)
        await viewModel.startPlayback()

        mockPlayer.onFinish?()

        let playCount = await viewModel.playCount
        XCTAssertEqual(playCount, 1)
        XCTAssertEqual(mockPlayer.restartCallCount, 1)
        let isPlaying = await viewModel.isPlaying
        XCTAssertTrue(isPlaying)
        XCTAssertEqual(defaults.integer(forKey: "mantra_totalPlayCount"), 1)

        addTeardownBlock {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testMissingFileShowsAlertAndKeepsCount() async throws {
        let suiteName = "MantraPlayerTests.missingFile"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defaults.set(7, forKey: "mantra_totalPlayCount")
        defaults.set("missing.m4a", forKey: "mantra_audioFileName")

        let tempDir = try makeTempDirectory()

        let viewModel = await MantraPlayerViewModel(
            userDefaults: defaults,
            fileManager: FileManager.default,
            documentsDirectory: tempDir,
            mantraAudioPlayer: MockAudioPlayer(),
            bgmAudioPlayer: MockAudioPlayer(),
            audioSessionConfigurator: StubAudioSessionConfigurator(),
            nowPlayingUpdater: StubNowPlayingUpdater(),
            remoteCommandConfigurator: NoopRemoteCommandConfigurator()
        )

        let hasAudio = await viewModel.hasAudio
        XCTAssertFalse(hasAudio)
        let isAlertPresented = await viewModel.isAlertPresented
        XCTAssertTrue(isAlertPresented)
        let playCount = await viewModel.playCount
        XCTAssertEqual(playCount, 7)
        let alertMessage = await viewModel.alertMessage
        XCTAssertEqual(alertMessage, "Audio file not found. Please select again.")

        addTeardownBlock {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testHandlePickedFileCopiesAndPersistsMetadata() async throws {
        let suiteName = "MantraPlayerTests.import"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let tempDir = try makeTempDirectory()
        let sourceURL = tempDir.appendingPathComponent("source.wav")
        try Data([0, 1, 2, 3]).write(to: sourceURL)

        let viewModel = await MantraPlayerViewModel(
            userDefaults: defaults,
            fileManager: FileManager.default,
            documentsDirectory: tempDir,
            mantraAudioPlayer: MockAudioPlayer(),
            bgmAudioPlayer: MockAudioPlayer(),
            audioSessionConfigurator: StubAudioSessionConfigurator(),
            nowPlayingUpdater: StubNowPlayingUpdater(),
            remoteCommandConfigurator: NoopRemoteCommandConfigurator()
        )

        await viewModel.handlePickedFile(sourceURL)

        let expectedDestination = tempDir.appendingPathComponent("mantra_audio.wav")
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedDestination.path))
        let audioDisplayName = await viewModel.audioDisplayName
        XCTAssertEqual(audioDisplayName, "source.wav")
        let hasAudio = await viewModel.hasAudio
        XCTAssertTrue(hasAudio)
        XCTAssertEqual(defaults.string(forKey: "mantra_audioFileName"), "mantra_audio.wav")
        XCTAssertEqual(defaults.string(forKey: "mantra_audioDisplayName"), "source.wav")

        addTeardownBlock {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testPauseThenResumeKeepsPlaybackPosition() async throws {
        let suiteName = "MantraPlayerTests.resume"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let tempDir = try makeTempDirectory()
        let sourceURL = tempDir.appendingPathComponent("source.wav")
        try Data([0, 1, 2, 3]).write(to: sourceURL)

        let mockPlayer = MockAudioPlayer()

        let viewModel = await MantraPlayerViewModel(
            userDefaults: defaults,
            fileManager: FileManager.default,
            documentsDirectory: tempDir,
            mantraAudioPlayer: mockPlayer,
            bgmAudioPlayer: MockAudioPlayer(),
            audioSessionConfigurator: StubAudioSessionConfigurator(),
            nowPlayingUpdater: StubNowPlayingUpdater(),
            remoteCommandConfigurator: NoopRemoteCommandConfigurator()
        )

        await viewModel.handlePickedFile(sourceURL)
        await viewModel.startPlayback()

        mockPlayer.currentTime = 5.0
        await viewModel.pausePlayback()
        await viewModel.startPlayback()

        XCTAssertEqual(mockPlayer.currentTime, 5.0, accuracy: 0.001)
        XCTAssertEqual(mockPlayer.playCallCount, 2)
        XCTAssertEqual(mockPlayer.pauseCallCount, 1)

        addTeardownBlock {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testBgmSelectionPersistsMetadata() async throws {
        let suiteName = "MantraPlayerTests.bgm"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let tempDir = try makeTempDirectory()
        let sourceURL = tempDir.appendingPathComponent("bgm.m4a")
        try Data([1, 2, 3, 4]).write(to: sourceURL)

        let viewModel = await MantraPlayerViewModel(
            userDefaults: defaults,
            fileManager: FileManager.default,
            documentsDirectory: tempDir,
            mantraAudioPlayer: MockAudioPlayer(),
            bgmAudioPlayer: MockAudioPlayer(),
            audioSessionConfigurator: StubAudioSessionConfigurator(),
            nowPlayingUpdater: StubNowPlayingUpdater(),
            remoteCommandConfigurator: NoopRemoteCommandConfigurator()
        )

        await viewModel.handlePickedBgmFile(sourceURL)

        let expectedDestination = tempDir.appendingPathComponent("bgm_audio.m4a")
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedDestination.path))
        let bgmDisplayName = await viewModel.bgmDisplayName
        XCTAssertEqual(bgmDisplayName, "bgm.m4a")
        XCTAssertEqual(defaults.string(forKey: "bgm_audioFileName"), "bgm_audio.m4a")
        XCTAssertEqual(defaults.string(forKey: "bgm_audioDisplayName"), "bgm.m4a")

        addTeardownBlock {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testSetBgmVolumeUpdatesPlayerAndPersists() async throws {
        let suiteName = "MantraPlayerTests.bgmVolume"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let tempDir = try makeTempDirectory()
        let bgmPlayer = MockAudioPlayer()

        let viewModel = await MantraPlayerViewModel(
            userDefaults: defaults,
            fileManager: FileManager.default,
            documentsDirectory: tempDir,
            mantraAudioPlayer: MockAudioPlayer(),
            bgmAudioPlayer: bgmPlayer,
            audioSessionConfigurator: StubAudioSessionConfigurator(),
            nowPlayingUpdater: StubNowPlayingUpdater(),
            remoteCommandConfigurator: NoopRemoteCommandConfigurator()
        )

        await viewModel.setBgmVolume(0.2)

        let volume = await viewModel.bgmVolume
        XCTAssertEqual(volume, 0.2, accuracy: 0.0001)
        XCTAssertEqual(bgmPlayer.volume, 0.2, accuracy: 0.0001)
        XCTAssertEqual(defaults.float(forKey: "bgm_volume"), 0.2, accuracy: 0.0001)

        addTeardownBlock {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testSigningExpiryShowsRemainingTimeAndWarningWhenNearExpiry() async throws {
        let suiteName = "MantraPlayerTests.signingWarning"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let tempDir = try makeTempDirectory()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let expiry = now.addingTimeInterval((2 * 24 + 6) * 3600)

        let viewModel = await MantraPlayerViewModel(
            userDefaults: defaults,
            fileManager: FileManager.default,
            documentsDirectory: tempDir,
            mantraAudioPlayer: MockAudioPlayer(),
            bgmAudioPlayer: MockAudioPlayer(),
            audioSessionConfigurator: StubAudioSessionConfigurator(),
            nowPlayingUpdater: StubNowPlayingUpdater(),
            remoteCommandConfigurator: NoopRemoteCommandConfigurator(),
            provisioningProfileProvider: StubProvisioningProfileProvider(expirationDate: expiry),
            nowProvider: { now }
        )

        let signingExpiryText = await viewModel.signingExpiryText
        XCTAssertEqual(signingExpiryText, "Signing expires in 2d 6h")
        let isSigningExpiryWarning = await viewModel.isSigningExpiryWarning
        XCTAssertTrue(isSigningExpiryWarning)

        addTeardownBlock {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testSigningExpiryShowsExpiredState() async throws {
        let suiteName = "MantraPlayerTests.signingExpired"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let tempDir = try makeTempDirectory()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let expired = now.addingTimeInterval(-60)

        let viewModel = await MantraPlayerViewModel(
            userDefaults: defaults,
            fileManager: FileManager.default,
            documentsDirectory: tempDir,
            mantraAudioPlayer: MockAudioPlayer(),
            bgmAudioPlayer: MockAudioPlayer(),
            audioSessionConfigurator: StubAudioSessionConfigurator(),
            nowPlayingUpdater: StubNowPlayingUpdater(),
            remoteCommandConfigurator: NoopRemoteCommandConfigurator(),
            provisioningProfileProvider: StubProvisioningProfileProvider(expirationDate: expired),
            nowProvider: { now }
        )

        let signingExpiryText = await viewModel.signingExpiryText
        XCTAssertEqual(signingExpiryText, "Signing has expired")
        let isSigningExpiryWarning = await viewModel.isSigningExpiryWarning
        XCTAssertTrue(isSigningExpiryWarning)

        addTeardownBlock {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testSigningExpiryUnavailableShowsFallbackText() async throws {
        let suiteName = "MantraPlayerTests.signingUnavailable"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let tempDir = try makeTempDirectory()

        let viewModel = await MantraPlayerViewModel(
            userDefaults: defaults,
            fileManager: FileManager.default,
            documentsDirectory: tempDir,
            mantraAudioPlayer: MockAudioPlayer(),
            bgmAudioPlayer: MockAudioPlayer(),
            audioSessionConfigurator: StubAudioSessionConfigurator(),
            nowPlayingUpdater: StubNowPlayingUpdater(),
            remoteCommandConfigurator: NoopRemoteCommandConfigurator(),
            provisioningProfileProvider: StubProvisioningProfileProvider(expirationDate: nil)
        )

        let signingExpiryText = await viewModel.signingExpiryText
        XCTAssertEqual(signingExpiryText, "Signing expiry info unavailable")
        let isSigningExpiryWarning = await viewModel.isSigningExpiryWarning
        XCTAssertFalse(isSigningExpiryWarning)

        addTeardownBlock {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func makeTempDirectory() throws -> URL {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        return tempDir
    }
}

final class MockAudioPlayer: AudioPlayerControlling {
    var onFinish: (() -> Void)?
    private(set) var restartCallCount = 0
    private(set) var playCallCount = 0
    private(set) var pauseCallCount = 0
    private(set) var currentURL: URL?
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var volume: Float = 1.0

    func load(url: URL) throws {
        if currentURL != url {
            currentURL = url
            currentTime = 0
        }
    }

    func setNumberOfLoops(_ loops: Int) { }

    func play() {
        playCallCount += 1
    }

    func pause() {
        pauseCallCount += 1
    }

    func stop() { }

    func restart() {
        currentTime = 0
        restartCallCount += 1
    }
}

struct StubAudioSessionConfigurator: AudioSessionConfiguring {
    func configurePlaybackSession() throws { }
}

final class StubNowPlayingUpdater: NowPlayingUpdating {
    private(set) var updates: [(title: String, duration: TimeInterval, elapsed: TimeInterval, playing: Bool)] = []
    private(set) var cleared = false

    func update(title: String, duration: TimeInterval, elapsed: TimeInterval, isPlaying: Bool) {
        updates.append((title, duration, elapsed, isPlaying))
    }

    func clear() {
        cleared = true
    }
}

struct NoopRemoteCommandConfigurator: RemoteCommandConfiguring {
    func configure(play: @escaping () -> Void, pause: @escaping () -> Void, isPlaying: @escaping () -> Bool) { }
}

struct StubProvisioningProfileProvider: ProvisioningProfileProviding {
    let expirationDate: Date?

    func fetchExpirationDate() -> Date? {
        expirationDate
    }
}
