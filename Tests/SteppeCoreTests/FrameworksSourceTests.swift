import XCTest
@testable import SteppeCore

/// Upstream deletes old template archives, so setup must survive the pinned one disappearing (issue #5).
final class FrameworksSourceTests: XCTestCase {
    private var root: URL!
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("steppe-fw-\(UUID().uuidString)", isDirectory: true)
        suiteName = "steppe-fw-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suiteName)
    }

    private final class Requests: @unchecked Sendable {
        private let lock = NSLock()
        private var _urls: [URL] = []
        func record(_ url: URL) { lock.lock(); _urls.append(url); lock.unlock() }
        var urls: [URL] { lock.lock(); defer { lock.unlock() }; return _urls }
    }

    /// Runs the frameworks stage for real and stops setup at the prefix stage.
    private struct FrameworksRuntime: SteppeRuntime {
        let requests: Requests
        /// What the upstream project answers; every other host serves the file.
        let upstreamError: DownloadError?

        func download(_ item: RuntimeManifest.Download, to destination: URL, progress: @escaping @Sendable (DownloadProgress) -> Void) async throws {
            requests.record(item.url)
            if item.url.path.hasPrefix("/Sikarugir-App/"), let upstreamError { throw upstreamError }
            try Data("archive".utf8).write(to: destination)
        }
        func extractArchive(_ archive: URL, to destination: URL, members: [String]?) async throws {
            guard FileManager.default.fileExists(atPath: archive.path) else { throw SetupError.engineLayout }
            let dir = destination.appendingPathComponent(members?.first ?? "", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data().write(to: dir.appendingPathComponent("libfreetype.6.dylib"))
        }
        func createPrefix(paths: SteppePaths, environment: [String: String]) async throws { throw PrefixError.creationFailed }

        func primaryDisplay() -> DisplayInfo {
            DisplayInfo(size: Resolution(width: 2560, height: 1600), scale: 2.0, maxRefreshRate: 60, name: "MockDisplay", hasNotch: false)
        }
        func diskStatus(at root: URL) async -> SystemInfo.DiskStatus { .available(50_000_000_000) }
        func acquireLock(root: URL) -> Result<InstallLock, LockFailure> { InstallLock.acquire(root: root) }
        func isRosettaInstalled() async -> Bool { true }
        func runProcess(_ executable: URL, arguments: [String], timeout: TimeInterval?) async -> CommandResult? { nil }
        func checkGameRunning(inEngine bundle: URL, executableName: String) async -> GameRunningCheck { .notRunning }
        func isClientRunning(inEngine bundle: URL) async -> Bool { false }
        func isAnyProcessRunning(inEngine bundle: URL) async -> Bool { false }
        func shutdownSteam(paths: SteppePaths, manifest: RuntimeManifest, environment: [String: String]) async {}
        func killAllWine(paths: SteppePaths, environment: [String: String]) async {}
        func launchSteamClient(paths: SteppePaths, manifest: RuntimeManifest, arguments: [String], environment: [String: String], logName: String) throws {}
        func requestGameInstall(paths: SteppePaths, manifest: RuntimeManifest, environment: [String: String]) throws {}
        func launchDialogHelper(paths: SteppePaths, arguments: [String], environment: [String: String], logName: String) throws {}
        func probeDisplayModes(paths: SteppePaths, environment: [String: String]) async -> DisplayModes? { nil }
        func patchEngine(bundle: URL, patch: RuntimeManifest.WinemacPatch) async throws {}
        func isEnginePatched(bundle: URL, patch: RuntimeManifest.WinemacPatch) async -> Bool { true }
        func updatePrefix(paths: SteppePaths, environment: [String: String]) async throws {}
        func isolatePrefix(_ prefix: URL) throws {}
        func installSteamClient(paths: SteppePaths, manifest: RuntimeManifest, environment: [String: String], progress: @escaping @Sendable (DownloadProgress) -> Void) async throws {}
        func ensureAudioEntitlements(engineRoot: URL) async {}
        func microphoneStatus() -> MicrophoneStatus { .notDetermined }
        @MainActor func ensureMicrophoneAccess(defaults: UserDefaults) async -> MicrophoneStatus { .notDetermined }
        @MainActor func resetAndRequestMicrophoneAccess(defaults: UserDefaults) async -> MicrophoneStatus { .notDetermined }
    }

    /// Runs setup on an install whose engine is already in place and returns the finished controller.
    @MainActor
    private func runSetup(upstreamError: DownloadError?, requests: Requests) async throws -> SteppeController {
        let paths = SteppePaths(root: root)
        let fm = FileManager.default
        try paths.ensureDirectories()
        try fm.createDirectory(at: paths.wineBinary.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: paths.wineBinary)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.wineBinary.path)
        let manifest = RuntimeManifest.current
        try ComponentMarker(name: manifest.engine.name, checksum: manifest.engine.sha256, patchRevision: manifest.patchRevision)
            .write(paths.engineMarker)

        let controller = SteppeController(
            nativeDir: nil,
            defaults: defaults,
            rootOverride: root,
            runtime: FrameworksRuntime(requests: requests, upstreamError: upstreamError),
            pollIntervalNanoseconds: 10_000_000,
            configureGlobalLogger: false
        )
        try XCTSkipUnless(controller.isSupportedMac, "setup only runs on supported Macs")
        controller.startSetup()
        for _ in 0..<500 where controller.isBusy {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertFalse(controller.isBusy)
        return controller
    }

    @MainActor
    func testUsesOwnCopyWhenUpstreamRemovedTheTemplate() async throws {
        for error in [DownloadError.badStatus(404), .checksumMismatch(expected: "a", actual: "b"), .sizeMismatch(expected: 1, actual: 2)] {
            let requests = Requests()
            let controller = try await runSetup(upstreamError: error, requests: requests)

            XCTAssertEqual(controller.stages[.frameworks], .done, "\(error)")
            XCTAssertEqual(requests.urls.count, 2, "\(error)")
            XCTAssertEqual(requests.urls.first, RuntimeManifest.current.template.url)
            XCTAssertEqual(ComponentMarker.read(controller.paths.frameworksMarker)?.checksum, RuntimeManifest.current.template.sha256)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: controller.paths.downloadsDir.path), [])
            try FileManager.default.removeItem(at: root)
        }
    }

    @MainActor
    func testPrefersUpstreamWhileItStillHasTheTemplate() async throws {
        let requests = Requests()
        let controller = try await runSetup(upstreamError: nil, requests: requests)
        XCTAssertEqual(controller.stages[.frameworks], .done)
        XCTAssertEqual(requests.urls, [RuntimeManifest.current.template.url])
    }

    @MainActor
    func testConnectionProblemsDoNotTriggerASecondDownload() async throws {
        let requests = Requests()
        let controller = try await runSetup(upstreamError: .network("offline"), requests: requests)
        XCTAssertEqual(controller.phase, .failed("offline"))
        XCTAssertEqual(requests.urls, [RuntimeManifest.current.template.url])
    }

    @MainActor
    func testKeepsWorkingLibrariesInstalledByEarlierVersions() async throws {
        let paths = SteppePaths(root: root)
        try paths.ensureDirectories()
        try FileManager.default.createDirectory(at: paths.frameworksDir, withIntermediateDirectories: true)
        try Data().write(to: paths.frameworksDir.appendingPathComponent("libfreetype.6.dylib"))
        // Template-1.0.18, pinned by Steppe 0.1.0 to 0.1.13.
        try ComponentMarker(name: "Template-1.0.18", checksum: "00d1fcb66aebdef51981b26476a2fe8cd600c39552166f0e733f57272d9e97b3", patchRevision: 1)
            .write(paths.frameworksMarker)

        let requests = Requests()
        let controller = try await runSetup(upstreamError: .badStatus(404), requests: requests)
        XCTAssertEqual(controller.stages[.frameworks], .done)
        XCTAssertEqual(requests.urls, [])
        XCTAssertEqual(ComponentMarker.read(paths.frameworksMarker)?.name, "Template-1.0.18")
    }

    func testManifestTemplateEntriesBelongTogether() {
        let manifest = RuntimeManifest.current
        XCTAssertEqual(manifest.template.url.lastPathComponent, manifest.template.name + ".tar.xz")
        XCTAssertEqual(manifest.templateFrameworksPath, manifest.template.name + ".app/Contents/Frameworks")
    }
}
