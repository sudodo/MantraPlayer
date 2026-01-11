import XCTest
@testable import MantraPlayer

final class MantraPlayerTests: XCTestCase {
    func testPlaybackCompletionIncrementsCountAndRestarts() async throws {
        let defaults = UserDefaults(suiteName: "MantraPlayerTests.playback")!
        defaults.removePersistentDomain(forName: "MantraPlayerTests.playback")

        let tempDir = try makeTempDirectory()
        let sampleAudio = tempDir.appendingPathComponent("sample.m4a")
        try Data("audio".utf8).write(to: sampleAudio)

        let mockPlayer = MockAudioPlayer()

        let viewModel = await MainActor.run {
            MantraPlayerViewModel(
                userDefaults: defaults,
                fileManager: FileManager.default,
                documentsDirectory: tempDir,
                mantraAudioPlayer: mockPlayer,
                bgmAudioPlayer: MockAudioPlayer(),
                audioSessionConfigurator: StubAudioSessionConfigurator(),
                nowPlayingUpdater: StubNowPlayingUpdater(),
                remoteCommandConfigurator: NoopRemoteCommandConfigurator()
            )
        }

        await MainActor.run {
            viewModel.handlePickedFile(sampleAudio)
            viewModel.startPlayback()
        }

        mockPlayer.onFinish?()

        let playCount = await MainActor.run { viewModel.playCount }
        XCTAssertEqual(playCount, 1)
        XCTAssertEqual(mockPlayer.restartCallCount, 1)
        let isPlaying = await MainActor.run { viewModel.isPlaying }
        XCTAssertTrue(isPlaying)
        XCTAssertEqual(defaults.integer(forKey: "mantra_totalPlayCount"), 1)

        addTeardownBlock {
            defaults.removePersistentDomain(forName: "MantraPlayerTests.playback")
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testMissingFileShowsAlertAndKeepsCount() async throws {
        let defaults = UserDefaults(suiteName: "MantraPlayerTests.missingFile")!
        defaults.removePersistentDomain(forName: "MantraPlayerTests.missingFile")
        defaults.set(7, forKey: "mantra_totalPlayCount")
        defaults.set("missing.m4a", forKey: "mantra_audioFileName")

        let tempDir = try makeTempDirectory()

        let viewModel = await MainActor.run {
            MantraPlayerViewModel(
                userDefaults: defaults,
                fileManager: FileManager.default,
                documentsDirectory: tempDir,
                mantraAudioPlayer: MockAudioPlayer(),
                bgmAudioPlayer: MockAudioPlayer(),
                audioSessionConfigurator: StubAudioSessionConfigurator(),
                nowPlayingUpdater: StubNowPlayingUpdater(),
                remoteCommandConfigurator: NoopRemoteCommandConfigurator()
            )
        }

        let hasAudio = await MainActor.run { viewModel.hasAudio }
        XCTAssertFalse(hasAudio)
        let isAlertPresented = await MainActor.run { viewModel.isAlertPresented }
        XCTAssertTrue(isAlertPresented)
        let playCount = await MainActor.run { viewModel.playCount }
        XCTAssertEqual(playCount, 7)
        let alertMessage = await MainActor.run { viewModel.alertMessage }
        XCTAssertEqual(alertMessage, "Audio file not found. Please select again.")

        addTeardownBlock {
            defaults.removePersistentDomain(forName: "MantraPlayerTests.missingFile")
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testHandlePickedFileCopiesAndPersistsMetadata() async throws {
        let defaults = UserDefaults(suiteName: "MantraPlayerTests.import")!
        defaults.removePersistentDomain(forName: "MantraPlayerTests.import")

        let tempDir = try makeTempDirectory()
        let sourceURL = tempDir.appendingPathComponent("source.wav")
        try Data([0, 1, 2, 3]).write(to: sourceURL)

        let viewModel = await MainActor.run {
            MantraPlayerViewModel(
                userDefaults: defaults,
                fileManager: FileManager.default,
                documentsDirectory: tempDir,
                mantraAudioPlayer: MockAudioPlayer(),
                bgmAudioPlayer: MockAudioPlayer(),
                audioSessionConfigurator: StubAudioSessionConfigurator(),
                nowPlayingUpdater: StubNowPlayingUpdater(),
                remoteCommandConfigurator: NoopRemoteCommandConfigurator()
            )
        }

        await MainActor.run {
            viewModel.handlePickedFile(sourceURL)
        }

        let expectedDestination = tempDir.appendingPathComponent("mantra_audio.wav")
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedDestination.path))
        let audioDisplayName = await MainActor.run { viewModel.audioDisplayName }
        XCTAssertEqual(audioDisplayName, "source.wav")
        let hasAudio = await MainActor.run { viewModel.hasAudio }
        XCTAssertTrue(hasAudio)
        XCTAssertEqual(defaults.string(forKey: "mantra_audioFileName"), "mantra_audio.wav")
        XCTAssertEqual(defaults.string(forKey: "mantra_audioDisplayName"), "source.wav")

        addTeardownBlock {
            defaults.removePersistentDomain(forName: "MantraPlayerTests.import")
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testPauseThenResumeKeepsPlaybackPosition() async throws {
        let defaults = UserDefaults(suiteName: "MantraPlayerTests.resume")!
        defaults.removePersistentDomain(forName: "MantraPlayerTests.resume")

        let tempDir = try makeTempDirectory()
        let sourceURL = tempDir.appendingPathComponent("source.wav")
        try Data([0, 1, 2, 3]).write(to: sourceURL)

        let mockPlayer = MockAudioPlayer()

        let viewModel = await MainActor.run {
            MantraPlayerViewModel(
                userDefaults: defaults,
                fileManager: FileManager.default,
                documentsDirectory: tempDir,
                mantraAudioPlayer: mockPlayer,
                bgmAudioPlayer: MockAudioPlayer(),
                audioSessionConfigurator: StubAudioSessionConfigurator(),
                nowPlayingUpdater: StubNowPlayingUpdater(),
                remoteCommandConfigurator: NoopRemoteCommandConfigurator()
            )
        }

        await MainActor.run {
            viewModel.handlePickedFile(sourceURL)
            viewModel.startPlayback()

            mockPlayer.currentTime = 5.0
            viewModel.pausePlayback()
            viewModel.startPlayback()
        }

        XCTAssertEqual(mockPlayer.currentTime, 5.0, accuracy: 0.001)
        XCTAssertEqual(mockPlayer.playCallCount, 2)
        XCTAssertEqual(mockPlayer.pauseCallCount, 1)

        addTeardownBlock {
            defaults.removePersistentDomain(forName: "MantraPlayerTests.resume")
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testBgmSelectionPersistsMetadata() async throws {
        let defaults = UserDefaults(suiteName: "MantraPlayerTests.bgm")!
        defaults.removePersistentDomain(forName: "MantraPlayerTests.bgm")

        let tempDir = try makeTempDirectory()
        let sourceURL = tempDir.appendingPathComponent("bgm.m4a")
        try Data([1, 2, 3, 4]).write(to: sourceURL)

        let viewModel = await MainActor.run {
            MantraPlayerViewModel(
                userDefaults: defaults,
                fileManager: FileManager.default,
                documentsDirectory: tempDir,
                mantraAudioPlayer: MockAudioPlayer(),
                bgmAudioPlayer: MockAudioPlayer(),
                audioSessionConfigurator: StubAudioSessionConfigurator(),
                nowPlayingUpdater: StubNowPlayingUpdater(),
                remoteCommandConfigurator: NoopRemoteCommandConfigurator()
            )
        }

        await MainActor.run {
            viewModel.handlePickedBgmFile(sourceURL)
        }

        let expectedDestination = tempDir.appendingPathComponent("bgm_audio.m4a")
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedDestination.path))
        let bgmDisplayName = await MainActor.run { viewModel.bgmDisplayName }
        XCTAssertEqual(bgmDisplayName, "bgm.m4a")
        XCTAssertEqual(defaults.string(forKey: "bgm_audioFileName"), "bgm_audio.m4a")
        XCTAssertEqual(defaults.string(forKey: "bgm_audioDisplayName"), "bgm.m4a")

        addTeardownBlock {
            defaults.removePersistentDomain(forName: "MantraPlayerTests.bgm")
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
