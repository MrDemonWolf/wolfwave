//
//  AppleMusicSourceTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-02-27.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation
import XCTest
@testable import WolfWave

/// `AppleMusicSource` without a running Music.app: the bridge error delegate and
/// status mapping, monotonic interval timing, stale-probe suppression (a probe that
/// finishes after stop or restart must not publish), overlap coalescing, and the
/// tolerant `playerState` parsing. The `testExtractPlayerState*` cases lock in the
/// parser contract documented in apps/native/AGENTS.md; do not narrow them.
@MainActor
final class AppleMusicSourceTests: XCTestCase {
    var monitor: AppleMusicSource!

    override func setUp() async throws {
        try await super.setUp()
        monitor = AppleMusicSource()
    }

    override func tearDown() async throws {
        monitor.stopTracking()
        monitor = nil
        try await super.tearDown()
    }

    // MARK: - Initialization Tests

    func testDelegateIsNilByDefault() {
        XCTAssertNil(monitor.delegate)
    }

    // MARK: - ScriptingBridge Failure Handling

    func testBridgeDelegateReturnsAndClearsRecordedError() {
        let delegate = MusicScriptingBridgeErrorDelegate()
        let expected = NSError(
            domain: "AppleMusicSourceTests",
            code: 42,
            userInfo: [NSLocalizedDescriptionKey: "Bridge failed"]
        )

        delegate.record(expected)

        guard let captured = delegate.takeError() else {
            XCTFail("Expected the recorded bridge error")
            return
        }
        XCTAssertEqual((captured as NSError).code, 42)
        XCTAssertEqual(captured.localizedDescription, "Bridge failed")
        XCTAssertNil(delegate.takeError())
    }

    func testBridgeErrorStatusMapsTargetAndPermissionFailures() {
        let domain = "AppleMusicSourceTests"
        let anyStage = "playerState"
        XCTAssertEqual(
            AppleMusicSource.status(forBridgeError: NSError(domain: domain, code: -600), in: anyStage),
            "NOT_RUNNING"
        )
        XCTAssertEqual(
            AppleMusicSource.status(forBridgeError: NSError(domain: domain, code: -609), in: anyStage),
            "NOT_RUNNING"
        )
        XCTAssertEqual(
            AppleMusicSource.status(forBridgeError: NSError(domain: domain, code: -1_743), in: anyStage),
            "ACCESS_DENIED"
        )
    }

    /// `errAENoSuchObject` on `current track` is Music's ordinary answer for
    /// "nothing is loaded". Music running with an empty player is the
    /// not-playing state, and reporting it as a script error left the UI with
    /// nothing it could act on.
    func testCurrentTrackMinusOneSevenTwoEightMeansNotPlaying() {
        let error = NSError(domain: "AppleMusicSourceTests", code: -1_728)

        XCTAssertEqual(
            AppleMusicSource.status(forBridgeError: error, in: "currentTrack"),
            "NOT_PLAYING"
        )
    }

    /// Only the `currentTrack` stage gets that reading. Elsewhere -1728 has no
    /// established meaning, and claiming one (an earlier revision of this
    /// mapping asserted a permission denial) would put a banner in front of the
    /// user on a guess.
    func testMinusOneSevenTwoEightIsNotReinterpretedOnOtherStages() {
        let error = NSError(domain: "AppleMusicSourceTests", code: -1_728)

        for stage in ["isRunning", "playerState"] {
            let status = AppleMusicSource.status(forBridgeError: error, in: stage)
            XCTAssertTrue(
                status.hasPrefix("ERROR:"),
                "stage \(stage) should stay a diagnostic error, got \(status)"
            )
        }
    }

    func testIntervalElapsedUsesMonotonicInstants() {
        let clock = ContinuousClock()
        let start = clock.now

        XCTAssertTrue(AppleMusicSource.intervalElapsed(
            since: nil,
            now: start,
            minimum: .seconds(1)
        ))
        XCTAssertFalse(AppleMusicSource.intervalElapsed(
            since: start,
            now: start.advanced(by: .milliseconds(500)),
            minimum: .seconds(1)
        ))
        XCTAssertTrue(AppleMusicSource.intervalElapsed(
            since: start,
            now: start.advanced(by: .seconds(1)),
            minimum: .seconds(1)
        ))
    }

    // MARK: - Tracking lifecycle

    /// The fallback poll interval is clamped to at least 1 s (0.25 becomes 1.0). Changing it
    /// while stopped schedules nothing and is applied on the next `startTracking()`; changing
    /// it while running reschedules immediately.
    func testIntervalUpdatedWhileStoppedIsClampedAndUsedOnNextStart() {
        let scheduledIntervals = ThreadSafeBox<[TimeInterval]>([])
        monitor = AppleMusicSource(
            trackInfoProvider: { "NOT_RUNNING" },
            didScheduleFallbackTimer: { interval in
                scheduledIntervals.mutate { $0.append(interval) }
            }
        )

        monitor.updateCheckInterval(0.25)
        XCTAssertEqual(scheduledIntervals.value, [])

        monitor.startTracking()
        XCTAssertEqual(scheduledIntervals.value, [1.0])

        monitor.updateCheckInterval(12)
        XCTAssertEqual(scheduledIntervals.value, [1.0, 12.0])

        monitor.stopTracking()
        monitor.updateCheckInterval(20)
        XCTAssertEqual(scheduledIntervals.value, [1.0, 12.0])

        monitor.startTracking()
        XCTAssertEqual(scheduledIntervals.value, [1.0, 12.0, 20.0])
    }

    func testProbeFinishingAfterStopCannotPublish() async {
        let probe = SuspendedAppleMusicProbe()
        let completedChecks = ThreadSafeBox(0)
        let capture = AppleMusicSourceCaptureDelegate()
        monitor = AppleMusicSource(
            trackInfoProvider: { await probe.next() },
            didCompleteTrackCheck: {
                completedChecks.mutate { $0 += 1 }
            }
        )
        monitor.delegate = capture

        monitor.startTracking()
        let firstProbeStarted = await waitUntil { await probe.callCount == 1 }
        XCTAssertTrue(firstProbeStarted)
        monitor.stopTracking()
        await probe.releaseFirst(with: "NOT_RUNNING")
        let stoppedProbeCompleted = await waitUntil { completedChecks.value == 1 }
        XCTAssertTrue(stoppedProbeCompleted)
        await Task.yield()

        XCTAssertEqual(capture.statuses, [])
    }

    /// A probe started before a stop/start restart belongs to an old generation. When it
    /// finally returns it is discarded: only the restarted probe publishes (one status).
    func testProbeFromPreviousGenerationCannotPublishAfterRestart() async {
        let probe = SuspendedAppleMusicProbe()
        let completedChecks = ThreadSafeBox(0)
        let capture = AppleMusicSourceCaptureDelegate()
        monitor = AppleMusicSource(
            trackInfoProvider: { await probe.next() },
            didCompleteTrackCheck: {
                completedChecks.mutate { $0 += 1 }
            }
        )
        monitor.delegate = capture

        monitor.startTracking()
        let firstGenerationStarted = await waitUntil { await probe.callCount == 1 }
        XCTAssertTrue(firstGenerationStarted)
        monitor.stopTracking()
        monitor.startTracking()

        await Task.yield()
        let countBeforeRelease = await probe.callCount
        XCTAssertEqual(countBeforeRelease, 1)
        await probe.releaseFirst(with: "NOT_RUNNING")
        let restartedProbePublished = await waitUntil {
            let callCount = await probe.callCount
            return callCount == 2 && capture.statuses == ["Music not running"]
        }
        XCTAssertTrue(restartedProbePublished)

        let bothProbesCompleted = await waitUntil { completedChecks.value == 2 }
        XCTAssertTrue(bothProbesCompleted)
        await Task.yield()

        XCTAssertEqual(capture.statuses, ["Music not running"])
    }

    func testOverlappingChecksSkippedWithOneRerun() async {
        let probe = SuspendedAppleMusicProbe()
        monitor = AppleMusicSource(trackInfoProvider: { await probe.next() })
        monitor.startTracking()
        let started = await waitUntil { await probe.callCount == 1 }
        XCTAssertTrue(started)
        for _ in 0..<10 { monitor.forceRefresh() }
        try? await Task.sleep(for: .milliseconds(50))
        let inFlightCount = await probe.callCount
        XCTAssertEqual(inFlightCount, 1)
        await probe.releaseFirst(with: "NOT_RUNNING")
        let reran = await waitUntil { await probe.callCount == 2 }
        XCTAssertTrue(reran)
        try? await Task.sleep(for: .milliseconds(50))
        let finalCount = await probe.callCount
        XCTAssertEqual(finalCount, 2)
    }

    func testBurstNotificationsProduceTrailingCheck() async {
        let checks = ThreadSafeBox(0)
        monitor = AppleMusicSource(trackInfoProvider: {
            checks.mutate { $0 += 1 }
            return "NOT_RUNNING"
        })
        monitor.startTracking()
        let started = await waitUntil { checks.value == 1 }
        XCTAssertTrue(started)
        let notification = Notification(name: .init("com.apple.Music.playerInfo"), userInfo: ["Player State": "Paused"])
        monitor.musicPlayerInfoChanged(notification)
        let leading = await waitUntil { checks.value == 2 }
        XCTAssertTrue(leading)
        for _ in 0..<10 { monitor.musicPlayerInfoChanged(notification) }
        let trailing = await waitUntil { checks.value == 3 }
        XCTAssertTrue(trailing)
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(checks.value, 3)
    }

    // MARK: - extractPlayerState (tolerant FourCharCode parser)

    private static let kPSP: UInt32 = 1800426320  // 'kPSP': playing
    private static let kPSp: UInt32 = 1800426352  // 'kPSp': paused

    func testExtractPlayerStateFromNSNumber() {
        let raw: NSNumber = NSNumber(value: Self.kPSP)
        XCTAssertEqual(AppleMusicSource.extractPlayerState(raw), Self.kPSP)
    }

    func testExtractPlayerStateFromInt() {
        let raw: Int = Int(Self.kPSp)
        XCTAssertEqual(AppleMusicSource.extractPlayerState(raw), Self.kPSp)
    }

    func testExtractPlayerStateFromUInt32() {
        let raw: UInt32 = Self.kPSP
        XCTAssertEqual(AppleMusicSource.extractPlayerState(raw), Self.kPSP)
    }

    func testExtractPlayerStateFromFourCharString() {
        XCTAssertEqual(AppleMusicSource.extractPlayerState("kPSP"), Self.kPSP)
        XCTAssertEqual(AppleMusicSource.extractPlayerState("kPSp"), Self.kPSp)
    }

    func testExtractPlayerStateFromAppleEventDescriptor() {
        let desc = NSAppleEventDescriptor(typeCode: Self.kPSP)
        XCTAssertEqual(AppleMusicSource.extractPlayerState(desc), Self.kPSP)
    }

    func testExtractPlayerStateRejectsWrongLengthString() {
        XCTAssertNil(AppleMusicSource.extractPlayerState("kPS"))
        XCTAssertNil(AppleMusicSource.extractPlayerState("kPSPextra"))
    }

    /// A packed track whose title starts with `ERROR:` is still a track. The
    /// field separator is what separates it from a real bridge failure, which
    /// is the bare `ERROR:` prefix and never contains that separator.
    func testSongTitlePrefixedErrorIsNotAScriptError() async {
        let separator = "\u{1F}"
        let packed = [
            "ERROR: not a failure", "Artist", "Album", "180", "12", "", "0"
        ].joined(separator: separator)
        let capture = AppleMusicSourceCaptureDelegate()
        monitor = AppleMusicSource(trackInfoProvider: { packed })
        monitor.delegate = capture
        monitor.startTracking()

        let published = await waitUntil { capture.tracks == ["ERROR: not a failure"] }
        XCTAssertTrue(published)
        XCTAssertTrue(capture.statuses.isEmpty)
    }

    /// A real bridge failure stays a status, not a track.
    func testBareErrorPrefixStaysAScriptError() async {
        let capture = AppleMusicSourceCaptureDelegate()
        monitor = AppleMusicSource(trackInfoProvider: { "ERROR: bridge failed" })
        monitor.delegate = capture
        monitor.startTracking()

        let published = await waitUntil { capture.statuses == ["Script error"] }
        XCTAssertTrue(published)
        XCTAssertTrue(capture.tracks.isEmpty)
    }

    func testExtractPlayerStateRejectsUnknownType() {
        struct Bogus {}
        XCTAssertNil(AppleMusicSource.extractPlayerState(Bogus()))
        XCTAssertNil(AppleMusicSource.extractPlayerState([1, 2, 3]))
    }

    // MARK: - isTrackLoaded (locked decision set)

    private static let kPSF: UInt32 = 1800426310  // 'kPSF': fast-forward
    private static let kPSR: UInt32 = 1800426322  // 'kPSR': rewind
    private static let kPSS: UInt32 = 1800426323  // 'kPSS': stopped

    /// Playing, paused, fast-forward, and rewind all mean "a track is loaded"
    /// and must emit. Pausing deliberately keeps the UI / Discord / overlay
    /// showing the loaded track. Locked invariant: do not narrow this set.
    func testIsTrackLoadedTrueForPlayingPausedFastForwardRewind() {
        XCTAssertTrue(AppleMusicSource.isTrackLoaded(Self.kPSP))
        XCTAssertTrue(AppleMusicSource.isTrackLoaded(Self.kPSp))
        XCTAssertTrue(AppleMusicSource.isTrackLoaded(Self.kPSF))
        XCTAssertTrue(AppleMusicSource.isTrackLoaded(Self.kPSR))
    }

    /// Stopped (`kPSS`) and an unparsed/`nil` state are the only not-loaded
    /// cases. Dropping a true case or adding `kPSS` here must fail this test.
    func testIsTrackLoadedFalseForStoppedAndNil() {
        XCTAssertFalse(AppleMusicSource.isTrackLoaded(Self.kPSS))
        XCTAssertFalse(AppleMusicSource.isTrackLoaded(nil))
    }

    /// Locks the numeric `kPSS` constant to the actual FourCharCode: the
    /// byte-packed string "kPSS" must decode to the same value. A wrong
    /// constant (e.g. the old 'kPRS' typo) fails here.
    func testStoppedConstantRoundTripsToKPSS() {
        XCTAssertEqual(AppleMusicSource.extractPlayerState("kPSS"), Self.kPSS)
    }

    /// An unknown FourCharCode is not track-loaded; the unknown-bridge fallback
    /// path keys off `currentTrack.name` instead, not this decision.
    func testIsTrackLoadedFalseForUnknownState() {
        XCTAssertFalse(AppleMusicSource.isTrackLoaded(0))
        XCTAssertFalse(AppleMusicSource.isTrackLoaded(42))
    }

    // MARK: - Paused state distinct from playing

    /// `kPSp` (paused) and `kPSP` (playing) MUST decode to different FourCharCode
    /// values. The paused affordance in Discord/widget/UI keys off the
    /// difference. Regression guard for callers that try to collapse them.
    func testPausedAndPlayingDecodeDistinctValues() {
        let playing = AppleMusicSource.extractPlayerState("kPSP")
        let paused = AppleMusicSource.extractPlayerState("kPSp")
        XCTAssertNotNil(playing)
        XCTAssertNotNil(paused)
        XCTAssertNotEqual(playing, paused)
        XCTAssertEqual(paused, Self.kPSp)
    }

    /// Protocol compile-time guard: any conforming delegate must accept
    /// `isPaused`. If a future refactor accidentally drops the param, this
    /// stub won't compile.
    func testPlaybackSourceDelegateProtocolIncludesIsPaused() {
        final class CaptureDelegate: PlaybackSourceDelegate {
            var lastIsPaused: Bool?
            func playbackSource(
                didUpdateTrack track: String,
                artist: String,
                album: String,
                playlist: String,
                duration: TimeInterval,
                elapsed: TimeInterval,
                isPaused: Bool
            ) {
                lastIsPaused = isPaused
            }
            func playbackSource(didUpdateStatus status: String) {}
        }
        let cap = CaptureDelegate()
        cap.playbackSource(
            didUpdateTrack: "T", artist: "A", album: "Al",
            playlist: "P", duration: 100, elapsed: 10, isPaused: true
        )
        XCTAssertEqual(cap.lastIsPaused, true)
    }

    // MARK: - Stopped-notification short-circuit (no Apple event = no relaunch)

    /// Music posts a "Stopped" `playerInfo` payload on an explicit stop and as
    /// its final gasp while quitting. Recognising it lets us resolve state from
    /// the payload instead of round-tripping an Apple event, which is what
    /// relaunched Music.app after the user closed it.
    func testIsStoppedNotificationTrueForStoppedState() {
        XCTAssertTrue(AppleMusicSource.isStoppedNotification(["Player State": "Stopped"]))
    }

    func testIsStoppedNotificationFalseForPlaying() {
        XCTAssertFalse(AppleMusicSource.isStoppedNotification(["Player State": "Playing"]))
    }

    /// Paused must round-trip so the loaded track keeps showing while paused.
    func testIsStoppedNotificationFalseForPaused() {
        XCTAssertFalse(AppleMusicSource.isStoppedNotification(["Player State": "Paused"]))
    }

    func testIsStoppedNotificationFalseForNilUserInfo() {
        XCTAssertFalse(AppleMusicSource.isStoppedNotification(nil))
    }

    func testIsStoppedNotificationFalseWhenStateKeyMissing() {
        XCTAssertFalse(AppleMusicSource.isStoppedNotification(["Name": "Some Song"]))
    }
}

/// Probe stub: the first `next()` call parks until `releaseFirst(with:)`; later calls
/// return "NOT_RUNNING". Used to finish a probe after stop or restart and check it cannot publish.
private actor SuspendedAppleMusicProbe {
    private(set) var callCount = 0
    private var firstContinuation: CheckedContinuation<String, Never>?

    func next() async -> String {
        callCount += 1
        guard callCount == 1 else { return "NOT_RUNNING" }
        return await withCheckedContinuation { continuation in
            firstContinuation = continuation
        }
    }

    func releaseFirst(with value: String) {
        firstContinuation?.resume(returning: value)
        firstContinuation = nil
    }
}

/// Records the status strings `AppleMusicSource` reports so tests can assert what was published.
@MainActor
private final class AppleMusicSourceCaptureDelegate: PlaybackSourceDelegate {
    private(set) var statuses: [String] = []

    private(set) var tracks: [String] = []

    // Protocol conformance intentionally mirrors all playback fields.
    // swiftlint:disable:next function_parameter_count
    func playbackSource(
        didUpdateTrack track: String,
        artist: String,
        album: String,
        playlist: String,
        duration: TimeInterval,
        elapsed: TimeInterval,
        isPaused: Bool
    ) {
        tracks.append(track)
    }

    func playbackSource(didUpdateStatus status: String) {
        statuses.append(status)
    }
}
