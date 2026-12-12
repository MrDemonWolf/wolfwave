//
//  ArtworkServiceNetworkTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-05-22.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import XCTest

@testable import WolfWave

// MARK: - ArtworkServiceNetworkTests

/// Covers `ArtworkService` iTunes Search API parsing, error handling, and
/// caching, with the network layer stubbed by `MockURLProtocol`.
@MainActor
final class ArtworkServiceNetworkTests: XCTestCase {

    private var service: ArtworkService!
    private let handlerStore = MockURLProtocol.HandlerStore()

    override func setUp() async throws {
        try await super.setUp()
        handlerStore.handler = nil
        service = ArtworkService(session: MockURLProtocol.makeSession(handlerStore: handlerStore), persistenceURL: nil)
    }

    override func tearDown() async throws {
        handlerStore.handler = nil
        service = nil
        try await super.tearDown()
    }

    /// Awaits the callback-based `fetchTrackLinks` as an async value.
    private func fetchLinks(track: String, artist: String) async -> TrackLinks {
        await withCheckedContinuation { continuation in
            service.fetchTrackLinks(track: track, artist: artist) { links in
                continuation.resume(returning: links)
            }
        }
    }

    func testFetchTrackLinksParsesFieldsAndUpgradesArtworkResolution() async {
        handlerStore.handler = { request in
            let result = #"{"trackName":"Song","artistName":"Artist","artworkUrl100":"https://cdn.example/100x100bb.jpg","trackViewUrl":"https://music.apple.com/track","trackId":42}"#
            let json = #"{"results":[\#(result)]}"#
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
        }

        let links = await fetchLinks(track: "Song", artist: "Artist")

        XCTAssertEqual(links.artworkURL, "https://cdn.example/512x512bb.jpg")
        XCTAssertEqual(links.trackViewURL, "https://music.apple.com/track")
        XCTAssertNotNil(links.songLinkURL)
    }

    func testFetchTrackLinksReturnsNilFieldsOnEmptyResults() async {
        handlerStore.handler = { request in
            (MockURLProtocol.httpResponse(for: request, status: 200), Data(#"{"results":[]}"#.utf8))
        }

        let links = await fetchLinks(track: "Missing", artist: "Nobody")

        XCTAssertNil(links.artworkURL)
        XCTAssertNil(links.trackViewURL)
        XCTAssertNil(links.songLinkURL)
    }

    // MARK: - Apple Music catalog fallback

    /// iTunes Search runs weeks behind new releases. A miss there asks the
    /// catalog fallback once, and its answer is what callers receive.
    func testCatalogFallbackFillsAnItunesMiss() async {
        handlerStore.handler = { request in
            (MockURLProtocol.httpResponse(for: request, status: 200), Data(#"{"results":[]}"#.utf8))
        }
        service = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore),
            persistenceURL: nil,
            catalogFallback: { track, artist in
                TrackLinks(
                    artworkURL: "https://example.com/\(track)-\(artist).jpg",
                    trackViewURL: "https://music.apple.com/song/1",
                    songLinkURL: "https://song.link/i/1")
            })

        let links = await fetchLinks(track: "New", artist: "Wolf")

        XCTAssertEqual(links.artworkURL, "https://example.com/New-Wolf.jpg")
        XCTAssertEqual(links.trackViewURL, "https://music.apple.com/song/1")
        XCTAssertEqual(service.cachedArtworkURL(track: "New", artist: "Wolf"), "https://example.com/New-Wolf.jpg")
    }

    /// The no-permission route: a title-search miss finds the artist, lists
    /// that artist's songs, and matches the title there.
    func testArtistLookupFindsASongTheSearchIndexLacks() async {
        handlerStore.handler = { request in
            let url = request.url?.absoluteString ?? ""
            let body: String
            if url.contains("/lookup") {
                body = #"{"results":[{"wrapperType":"artist","artistName":"Wolf"},"#
                    + #"{"trackName":"Other","artworkUrl100":"https://cdn.example/o/100x100.jpg","trackId":1},"#
                    + #"{"trackName":"New","artworkUrl100":"https://cdn.example/n/100x100.jpg","#
                    + #""trackViewUrl":"https://music.apple.com/song/2","trackId":2}]}"#
            } else if url.contains("musicArtist") {
                body = #"{"results":[{"artistName":"Wolf","artistId":42}]}"#
            } else {
                body = #"{"results":[]}"#
            }
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(body.utf8))
        }
        service = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore),
            persistenceURL: nil,
            usesArtistLookup: true)

        let links = await fetchLinks(track: "New", artist: "Wolf")

        XCTAssertEqual(links.artworkURL, "https://cdn.example/n/512x512.jpg")
        XCTAssertEqual(links.trackViewURL, "https://music.apple.com/song/2")
        XCTAssertEqual(links.songLinkURL, "\(AppConstants.API.songLinkTrackPrefix)2")
    }

    /// A `+` in the artist name is sent as `%2B`. Left literal, iTunes reads
    /// it as a space and the artist is never found.
    func testArtistLookupEscapesPlusInArtistName() async {
        let artistQuery = ThreadSafeBox("")
        handlerStore.handler = { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("musicArtist") { artistQuery.mutate { $0 = url } }
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(#"{"results":[]}"#.utf8))
        }
        service = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore),
            persistenceURL: nil,
            usesArtistLookup: true)

        _ = await fetchLinks(track: "Song", artist: "+44")

        XCTAssertTrue(artistQuery.value.contains("term=%2B44"), artistQuery.value)
    }

    /// A fallback that also finds nothing leaves a recorded miss, so the track
    /// is not looked up again on every playback tick.
    func testCatalogFallbackMissIsStillAMiss() async {
        handlerStore.handler = { request in
            (MockURLProtocol.httpResponse(for: request, status: 200), Data(#"{"results":[]}"#.utf8))
        }
        service = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore),
            persistenceURL: nil,
            catalogFallback: { _, _ in nil })

        let links = await fetchLinks(track: "Missing", artist: "Nobody")

        XCTAssertNil(links.artworkURL)
        XCTAssertTrue(service.hasAttemptedTrackLinks(track: "Missing", artist: "Nobody"))
    }

    /// A fallback that cannot get an answer is not a miss. It backs off for a
    /// minute like a failed iTunes request, then the next lookup tries again
    /// and can still find the track. A real miss would hide it for days.
    func testCatalogFallbackFailureIsRetriedNotCachedAsAMiss() async {
        handlerStore.handler = { request in
            (MockURLProtocol.httpResponse(for: request, status: 200), Data(#"{"results":[]}"#.utf8))
        }
        let clock = ThreadSafeBox(Date())
        let attempts = ThreadSafeBox(0)
        service = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore),
            persistenceURL: nil,
            now: { clock.value },
            catalogFallback: { _, _ in
                attempts.mutate { $0 += 1 }
                if attempts.value == 1 { throw URLError(.notConnectedToInternet) }
                return TrackLinks(
                    artworkURL: "https://example.com/found.jpg", trackViewURL: nil, songLinkURL: nil)
            })

        let first = await fetchLinks(track: "New", artist: "Wolf")
        XCTAssertNil(first.artworkURL)

        clock.mutate { $0.addTimeInterval(61) }
        XCTAssertFalse(service.hasAttemptedTrackLinks(track: "New", artist: "Wolf"))

        let retried = await fetchLinks(track: "New", artist: "Wolf")
        XCTAssertEqual(retried.artworkURL, "https://example.com/found.jpg")
        XCTAssertEqual(attempts.value, 2)
    }

    func testItunesMismatchTreatedAsMiss() async {
        handlerStore.handler = { request in
            (MockURLProtocol.httpResponse(for: request, status: 200),
             Data(#"{"results":[{"trackName":"Wrong","artistName":"Artist","artworkUrl100":"https://cdn.example/wrong.jpg"}]}"#.utf8))
        }
        let links = await fetchLinks(track: "Song", artist: "Artist")
        XCTAssertNil(links.artworkURL)
        XCTAssertTrue(service.hasAttemptedTrackLinks(track: "Song", artist: "Artist"))
    }

    func testItunesPicksMatchingMetadataBeyondFirst() async {
        handlerStore.handler = { request in
            (MockURLProtocol.httpResponse(for: request, status: 200),
             Data(#"{"results":[{"trackName":"Song","artistName":"Wrong","artworkUrl100":"https://cdn.example/wrong.jpg"},{"trackName":"SONG (Remastered)","artistName":"Ártist","artworkUrl100":"https://cdn.example/right.jpg"}]}"#.utf8))
        }
        let links = await fetchLinks(track: "Song", artist: "Artist")
        XCTAssertEqual(links.artworkURL, "https://cdn.example/right.jpg")
    }

    func testTermEscapesPlusAndAmpersand() async {
        handlerStore.handler = { request in
            let components = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
            XCTAssertEqual(components?.queryItems?.first(where: { $0.name == "term" })?.value, "A+B C&D")
            XCTAssertTrue(components?.percentEncodedQuery?.contains("%2B") == true)
            XCTAssertTrue(components?.percentEncodedQuery?.contains("%26") == true)
            XCTAssertEqual(components?.queryItems?.first(where: { $0.name == "limit" })?.value, "5")
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(#"{"results":[]}"#.utf8))
        }
        _ = await fetchLinks(track: "A+B", artist: "C&D")
    }

    func testRetryAfterHonoured() async {
        let clock = ThreadSafeBox(Date())
        service = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore), persistenceURL: nil,
            now: { clock.value })
        let calls = ThreadSafeBox(0)
        handlerStore.handler = { request in
            calls.mutate { $0 += 1 }
            return (MockURLProtocol.httpResponse(for: request, status: 429, headers: ["Retry-After": "180"]), Data())
        }
        _ = await fetchLinks(track: "Rate limited", artist: "Artist")
        clock.mutate { $0.addTimeInterval(61) }
        _ = await fetchLinks(track: "Rate limited", artist: "Artist")
        XCTAssertEqual(calls.value, 1)
        clock.mutate { $0.addTimeInterval(120) }
        _ = await fetchLinks(track: "Rate limited", artist: "Artist")
        XCTAssertEqual(calls.value, 2)
    }

    func testFetchTrackLinksHandlesNetworkError() async {
        handlerStore.handler = { _ in throw URLError(.timedOut) }

        let links = await fetchLinks(track: "Song", artist: "Artist")

        XCTAssertNil(links.artworkURL)
        XCTAssertTrue(
            service.hasAttemptedTrackLinks(track: "Song", artist: "Artist"),
            "A transient transport failure is temporarily negatively cached"
        )
    }

    /// A failed lookup (timeout) is remembered for 60 s: the second call makes no request and
    /// returns nothing. After the injected clock moves 61 s, a retry hits the network and succeeds.
    func testTransientFailureNegativelyCachedFor60s() async {
        let clock = ThreadSafeBox(Date())
        service = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore), persistenceURL: nil,
            now: { clock.value })
        let counter = ThreadSafeBox(0)
        handlerStore.handler = { request in
            counter.mutate { $0 += 1 }
            let attempt = counter.value
            if attempt == 1 { throw URLError(.timedOut) }
            let json = #"{"results":[{"trackName":"Retry","artistName":"Artist","artworkUrl100":"https://cdn.example/100x100.jpg"}]}"#
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
        }

        let first = await fetchLinks(track: "Retry", artist: "Artist")
        let second = await fetchLinks(track: "Retry", artist: "Artist")

        XCTAssertNil(first.artworkURL)
        XCTAssertNil(second.artworkURL)
        XCTAssertEqual(counter.value, 1)
        XCTAssertTrue(service.hasAttemptedTrackLinks(track: "Retry", artist: "Artist"))
        clock.mutate { $0.addTimeInterval(61) }
        XCTAssertFalse(service.hasAttemptedTrackLinks(track: "Retry", artist: "Artist"))
        let retried = await fetchLinks(track: "Retry", artist: "Artist")
        XCTAssertEqual(retried.artworkURL, "https://cdn.example/512x512.jpg")
        XCTAssertEqual(counter.value, 2)
    }

    func testServerFailureRetryDelayEscalates() async {
        let clock = ThreadSafeBox(Date())
        service = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore), persistenceURL: nil,
            now: { clock.value })
        let counter = ThreadSafeBox(0)
        handlerStore.handler = { request in
            counter.mutate { $0 += 1 }
            return (MockURLProtocol.httpResponse(for: request, status: 503), Data())
        }

        _ = await fetchLinks(track: "Retry 503", artist: "Artist")
        _ = await fetchLinks(track: "Retry 503", artist: "Artist")
        XCTAssertEqual(counter.value, 1)
        clock.mutate { $0.addTimeInterval(61) }
        _ = await fetchLinks(track: "Retry 503", artist: "Artist")
        XCTAssertEqual(counter.value, 2)
        clock.mutate { $0.addTimeInterval(61) }
        _ = await fetchLinks(track: "Retry 503", artist: "Artist")
        XCTAssertEqual(counter.value, 2)
        XCTAssertTrue(service.hasAttemptedTrackLinks(track: "Retry 503", artist: "Artist"))
    }

    func testFetchTrackLinksPopulatesCache() async {
        handlerStore.handler = { request in
            let json = #"{"results":[{"trackName":"Cached","artistName":"Artist","artworkUrl100":"https://cdn.example/100x100.jpg","trackId":7}]}"#
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
        }

        _ = await fetchLinks(track: "Cached", artist: "Artist")

        let cached = service.cachedTrackLinks(track: "Cached", artist: "Artist")
        XCTAssertEqual(cached.artworkURL, "https://cdn.example/512x512.jpg")
        XCTAssertNil(
            service.cachedArtworkURL(track: "cached", artist: "artist"),
            "Cache keys must preserve track and artist case"
        )
    }

    /// Track "C" by "A|B" and track "B|C" by "A" would collide under a naive `track|artist`
    /// key. They must be two cache entries from two requests.
    func testStructuredCacheKeysKeepDelimiterContainingTracksDistinct() async {
        let counter = ThreadSafeBox(0)
        handlerStore.handler = { request in
            guard let url = request.url,
                  let term = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?
                    .first(where: { $0.name == "term" })?
                    .value
            else { throw URLError(.badURL) }

            let marker: String
            switch term {
            case "C A|B":
                marker = "first"
            case "B|C A":
                marker = "second"
            default:
                throw URLError(.badServerResponse)
            }

            counter.mutate { $0 += 1 }
            let title = marker == "first" ? "C" : "B|C"
            let artist = marker == "first" ? "A|B" : "A"
            let json = #"{"results":[{"trackName":"\#(title)","artistName":"\#(artist)","artworkUrl100":"https://cdn.example/\#(marker)/100x100.jpg"}]}"#
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
        }

        let first = await fetchLinks(track: "C", artist: "A|B")
        let second = await fetchLinks(track: "B|C", artist: "A")

        XCTAssertEqual(first.artworkURL, "https://cdn.example/first/512x512.jpg")
        XCTAssertEqual(second.artworkURL, "https://cdn.example/second/512x512.jpg")
        XCTAssertEqual(counter.value, 2)
        XCTAssertEqual(service.cacheStats().entryCount, 2)
    }

    func testMissIsNotRequeriedWithinTTL() async {
        let counter = ThreadSafeBox(0)
        handlerStore.handler = { request in
            counter.mutate { $0 += 1 }
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(#"{"results":[]}"#.utf8))
        }

        // First lookup misses and records the empty resolution.
        _ = await fetchLinks(track: "Missing", artist: "Nobody")
        // Second lookup for the same track must be served from the negative cache.
        _ = await fetchLinks(track: "Missing", artist: "Nobody")

        XCTAssertEqual(counter.value, 1, "A recent miss must not re-hit the network")
    }

    /// The lookup TTL runs on the injected clock: a miss is served from cache just
    /// before the TTL and re-queried once the clock passes it.
    func testMissExpiresOnInjectedClockAfterTTL() async {
        let clock = ThreadSafeBox(Date())
        service = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore), persistenceURL: nil,
            now: { clock.value })
        let counter = ThreadSafeBox(0)
        handlerStore.handler = { request in
            counter.mutate { $0 += 1 }
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(#"{"results":[]}"#.utf8))
        }

        _ = await fetchLinks(track: "Missing", artist: "Nobody")
        clock.mutate { $0.addTimeInterval(AppConstants.API.artworkLookupTTL - 1) }
        _ = await fetchLinks(track: "Missing", artist: "Nobody")
        XCTAssertEqual(counter.value, 1, "A miss inside the TTL must not re-hit the network")
        XCTAssertTrue(service.hasAttemptedTrackLinks(track: "Missing", artist: "Nobody"))

        clock.mutate { $0.addTimeInterval(2) }
        XCTAssertFalse(service.hasAttemptedTrackLinks(track: "Missing", artist: "Nobody"))
        _ = await fetchLinks(track: "Missing", artist: "Nobody")
        XCTAssertEqual(counter.value, 2, "A miss past the TTL must re-query")
    }

    /// Entries loaded from disk are pruned against the injected clock, not wall time.
    func testDiskLoadPrunesExpiredEntriesOnInjectedClock() async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("artwork-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        handlerStore.handler = { request in
            let json = #"{"results":[{"trackName":"Persisted","artistName":"Artist","artworkUrl100":"https://cdn.example/100x100.jpg","trackId":7}]}"#
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
        }
        let start = Date()
        let first = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore),
            persistenceURL: url, now: { start })
        _ = await withCheckedContinuation { (cont: CheckedContinuation<TrackLinks, Never>) in
            first.fetchTrackLinks(track: "Persisted", artist: "Artist") { cont.resume(returning: $0) }
        }
        let wrote = await waitUntil { FileManager.default.fileExists(atPath: url.path) }
        XCTAssertTrue(wrote, "Cache file should be written within the timeout")

        let later = start.addingTimeInterval(AppConstants.API.artworkLookupTTL + 1)
        let second = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore),
            persistenceURL: url, now: { later })
        XCTAssertNil(second.cachedTrackLinks(track: "Persisted", artist: "Artist").artworkURL)
    }

    /// A fetched entry is written to the persistence file, and a new `ArtworkService` on
    /// the same file serves it from cache without a network call.
    func testCachePersistsAcrossInstancesViaDisk() async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("artwork-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        handlerStore.handler = { request in
            let json = #"{"results":[{"trackName":"Persisted","artistName":"Artist","artworkUrl100":"https://cdn.example/100x100.jpg","trackId":7}]}"#
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
        }

        // First instance fetches + persists to disk.
        let first = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore),
            persistenceURL: url
        )
        _ = await withCheckedContinuation { (cont: CheckedContinuation<TrackLinks, Never>) in
            first.fetchTrackLinks(track: "Persisted", artist: "Artist") { cont.resume(returning: $0) }
        }

        // Wait for the async disk write to land.
        let wrote = await waitUntil { FileManager.default.fileExists(atPath: url.path) }
        XCTAssertTrue(wrote, "Cache file should be written within the timeout")

        // Second instance loads from the same file, no network.
        let second = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore),
            persistenceURL: url
        )
        let cached = second.cachedTrackLinks(track: "Persisted", artist: "Artist")
        XCTAssertEqual(cached.artworkURL, "https://cdn.example/512x512.jpg")
    }

    /// `clearCache()` empties the in-memory cache and deletes the persistence file.
    func testClearCacheEmptiesMemoryAndDisk() async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("artwork-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        handlerStore.handler = { request in
            let json = #"{"results":[{"trackName":"Doomed","artistName":"Artist","artworkUrl100":"https://cdn.example/100x100.jpg","trackId":7}]}"#
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
        }

        let svc = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore),
            persistenceURL: url
        )
        _ = await withCheckedContinuation { (cont: CheckedContinuation<TrackLinks, Never>) in
            svc.fetchTrackLinks(track: "Doomed", artist: "Artist") { cont.resume(returning: $0) }
        }
        await waitUntil { FileManager.default.fileExists(atPath: url.path) }

        await svc.clearCache()

        XCTAssertNil(svc.cachedArtworkURL(track: "Doomed", artist: "Artist"))
        XCTAssertEqual(svc.cacheStats().entryCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    /// A fetch right after `clearCache()` must still persist: the clear's file deletion has to
    /// run before the new generation's write, so a reload sees only the fresh entry.
    func testFreshGenerationPersistsWhenFetchedImmediatelyAfterClear() async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("artwork-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        handlerStore.handler = { request in
            let json = #"{"results":[{"trackName":"Old","artistName":"Artist","artworkUrl100":"https://cdn.example/old/100x100.jpg"}]}"#
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
        }

        let svc = ArtworkService(session: MockURLProtocol.makeSession(handlerStore: handlerStore), persistenceURL: url)
        _ = await withCheckedContinuation { (cont: CheckedContinuation<TrackLinks, Never>) in
            svc.fetchTrackLinks(track: "Old", artist: "Artist") { cont.resume(returning: $0) }
        }
        let wroteOldGeneration = await waitUntil {
            FileManager.default.fileExists(atPath: url.path)
        }
        XCTAssertTrue(wroteOldGeneration, "Initial cache generation should reach disk")

        await svc.clearCache()

        handlerStore.handler = { request in
            let json = #"{"results":[{"trackName":"Fresh","artistName":"Artist","artworkUrl100":"https://cdn.example/fresh/100x100.jpg"}]}"#
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
        }
        let fresh = await withCheckedContinuation { (cont: CheckedContinuation<TrackLinks, Never>) in
            svc.fetchTrackLinks(track: "Fresh", artist: "Artist") { cont.resume(returning: $0) }
        }
        XCTAssertEqual(fresh.artworkURL, "https://cdn.example/fresh/512x512.jpg")

        let persistedFreshGeneration = await waitUntil {
            let reloaded = ArtworkService(
                session: MockURLProtocol.makeSession(handlerStore: handlerStore),
                persistenceURL: url
            )
            return reloaded.cachedArtworkURL(track: "Fresh", artist: "Artist")
                == "https://cdn.example/fresh/512x512.jpg"
        }
        XCTAssertTrue(
            persistedFreshGeneration,
            "Clear deletion must run before the fresh-generation persistence write"
        )

        let reloaded = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore),
            persistenceURL: url
        )
        XCTAssertNil(reloaded.cachedArtworkURL(track: "Old", artist: "Artist"))
        XCTAssertEqual(
            reloaded.cachedArtworkURL(track: "Fresh", artist: "Artist"),
            "https://cdn.example/fresh/512x512.jpg"
        )
    }

    /// A response that was in flight when the cache was cleared still reaches its original
    /// caller but is not cached and does not mark the track as attempted; a later fetch starts
    /// clean.
    func testClearCacheRejectsOldResponseAndStartsFreshGeneration() async {
        let gate = ArtworkRequestGate()
        defer { gate.releaseAll() }
        handlerStore.handler = { request in
            try gate.response(for: request)
        }

        let staleCompletion = expectation(description: "stale request completes")
        let staleLinks = ThreadSafeBox<TrackLinks?>(nil)
        service.fetchTrackLinks(track: "Same", artist: "Artist") { links in
            staleLinks.set(links)
            staleCompletion.fulfill()
        }
        guard await waitUntil({ gate.requestCount == 1 }) else {
            XCTFail("First request did not start")
            return
        }

        await service.clearCache()

        gate.releaseFirst()
        await fulfillment(of: [staleCompletion], timeout: 1)

        XCTAssertEqual(staleLinks.value?.artworkURL, "https://cdn.example/stale/512x512.jpg")
        XCTAssertNil(service.cachedArtworkURL(track: "Same", artist: "Artist"))
        XCTAssertFalse(service.hasAttemptedTrackLinks(track: "Same", artist: "Artist"))

        let freshLinks = await fetchLinks(track: "Same", artist: "Artist")

        XCTAssertEqual(freshLinks.artworkURL, "https://cdn.example/fresh/512x512.jpg")
        XCTAssertEqual(
            service.cachedArtworkURL(track: "Same", artist: "Artist"),
            "https://cdn.example/fresh/512x512.jpg"
        )
        XCTAssertEqual(service.cacheStats().entryCount, 1)
        XCTAssertEqual(gate.requestCount, 2)
    }

    func testRepeatedPresenceSubscriptionAddsOneWaiterAlongsideWidget() async {
        let gate = ArtworkRequestGate()
        defer { gate.releaseAll() }
        handlerStore.handler = { try gate.response(for: $0) }
        let callbacks = ThreadSafeBox(0)
        let subscriber = ObjectIdentifier(self)
        for _ in 0..<10 {
            service.fetchTrackLinks(track: "Same", artist: "Artist", subscriber: subscriber) { _ in
                callbacks.mutate { $0 += 1 }
            }
        }
        let widget = expectation(description: "Independent widget callback")
        service.fetchArtworkURL(track: "Same", artist: "Artist") { _ in widget.fulfill() }
        gate.releaseFirst()
        await fulfillment(of: [widget], timeout: 2)
        XCTAssertEqual(gate.requestCount, 1)
        XCTAssertEqual(callbacks.value, 1)
    }

    func testHotArtworkDoesNotReenterResolutionAfterMissTTL() async {
        let clock = ThreadSafeBox(Date())
        service = ArtworkService(
            session: MockURLProtocol.makeSession(handlerStore: handlerStore), persistenceURL: nil,
            now: { clock.value })
        handlerStore.handler = { request in
            let json = #"{"results":[{"trackName":"Song","artistName":"Artist","artworkUrl100":"https://cdn.example/art.jpg"}]}"#
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
        }
        _ = await fetchLinks(track: "Song", artist: "Artist")
        clock.mutate { $0.addTimeInterval(AppConstants.API.artworkLookupTTL + 1) }
        XCTAssertNotNil(service.cachedArtworkURL(track: "Song", artist: "Artist"))
        XCTAssertTrue(service.hasAttemptedTrackLinks(track: "Song", artist: "Artist"))
    }

    func testDiskRestoreKeepsOnlyNewestTwoHundredEntries() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let now = Date()
        let entries: [[String: Any]] = (0...200).map { index in
            ["key": ["track": String(index), "artist": "Artist"],
             "artworkURL": "https://cdn.example/art.jpg", "resolvedAt": now.timeIntervalSinceReferenceDate]
        }
        try JSONSerialization.data(withJSONObject: ["entries": entries]).write(to: url)
        let restored = ArtworkService(persistenceURL: url, now: { now })
        XCTAssertEqual(restored.cacheStats().entryCount, 200)
        XCTAssertNil(restored.cachedArtworkURL(track: "0", artist: "Artist"))
        XCTAssertNotNil(restored.cachedArtworkURL(track: "200", artist: "Artist"))
    }

    func testCachedResultIsServedWithoutHittingNetwork() async {
        handlerStore.handler = { request in
            let json = #"{"results":[{"trackName":"Track","artistName":"Artist","artworkUrl100":"https://cdn.example/100x100.jpg","trackId":7}]}"#
            return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
        }
        _ = await fetchLinks(track: "Track", artist: "Artist")

        // Any further network call now fails. A cache hit must avoid it.
        handlerStore.handler = { _ in throw URLError(.notConnectedToInternet) }
        let links = await fetchLinks(track: "Track", artist: "Artist")

        XCTAssertEqual(links.artworkURL, "https://cdn.example/512x512.jpg")
    }
}

/// Holds the first URLProtocol response so cache-generation ordering is fully
/// deterministic instead of depending on scheduler timing.
private final class ArtworkRequestGate: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private let firstRelease = DispatchSemaphore(value: 0)

    var requestCount: Int {
        lock.withLock { count }
    }

    func response(for request: URLRequest) throws -> (HTTPURLResponse, Data) {
        let requestNumber = lock.withLock {
            count += 1
            return count
        }

        let marker: String
        switch requestNumber {
        case 1:
            marker = "stale"
        case 2:
            marker = "fresh"
        default:
            throw URLError(.badServerResponse)
        }

        if requestNumber == 1 {
            guard firstRelease.wait(timeout: .now() + 2) == .success else {
                throw URLError(.timedOut)
            }
        }
        let json = #"{"results":[{"trackName":"Same","artistName":"Artist","artworkUrl100":"https://cdn.example/\#(marker)/100x100.jpg"}]}"#
        return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
    }

    func releaseFirst() {
        firstRelease.signal()
    }

    func releaseAll() {
        firstRelease.signal()
    }
}
