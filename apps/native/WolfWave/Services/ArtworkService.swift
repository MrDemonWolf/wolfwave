//
//  ArtworkService.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-02-20.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation
import MusicKit

// MARK: - Artwork Service

/// Bundled track metadata returned by a single iTunes Search API lookup.
nonisolated struct TrackLinks: Sendable {
    /// Album artwork URL at 512×512 resolution, or nil if not found.
    let artworkURL: String?
    /// Direct Apple Music track URL (e.g. `https://music.apple.com/us/album/…`), or nil.
    let trackViewURL: String?
    /// song.link universal URL for the track (`https://song.link/i/{trackId}`), or nil.
    let songLinkURL: String?
}

/// Shared service for fetching album artwork from the iTunes Search API.
///
/// Provides a single cache and API layer for artwork lookups, replacing
/// duplicate implementations in AppDelegate and DiscordRPCService.
///
/// Thread Safety:
/// - Cache access is serialized on a dedicated queue.
/// - Completion handlers are called on arbitrary URLSession queues.
nonisolated final class ArtworkService: @unchecked Sendable {

    // MARK: - Singleton

    /// Shared instance used across the app.
    static let shared = ArtworkService(
        usesArtistLookup: true,
        catalogFallback: ArtworkService.appleMusicCatalogLinks
    )

    // MARK: - Types

    /// Unambiguous cache identity for a track.
    ///
    /// Keeping artist and track as separate fields avoids collisions that a
    /// delimiter-joined string cannot distinguish.
    private struct CacheKey: Codable, Hashable, Sendable {
        let artist: String
        let track: String
    }

    /// Identity of one single-flight request within a cache generation.
    ///
    /// A generation is part of the identity so a request started after
    /// clearCache() never joins, or gets completed by, an older request for
    /// the same track.
    private struct InFlightKey: Hashable, Sendable {
        let cacheKey: CacheKey
        let generation: UInt64
    }

    // MARK: - Properties

    /// In-memory cache of artwork URLs.
    private var cache: [CacheKey: String] = [:]

    /// In-memory cache of Apple Music track view URLs.
    private var trackViewURLCache: [CacheKey: String] = [:]

    /// In-memory cache of song.link URLs.
    private var songLinkURLCache: [CacheKey: String] = [:]

    /// Timestamp of the last completed lookup per `cacheKey`, success or miss.
    /// A miss caches nothing in the URL maps, so without this a track absent from
    /// iTunes would re-hit the network on every playback tick. An entry here means
    /// "already looked up recently", so callers within `AppConstants.API.artworkLookupTTL`
    /// short-circuit to the (possibly empty) cached value instead of re-querying.
    private var resolvedAt: [CacheKey: Date] = [:]

    /// Back-off state for a lookup that failed for a retryable reason
    /// (transport error, non-2xx, malformed JSON).
    private struct TransientMiss {
        /// Consecutive failures for the key, capped at 7.
        let failures: Int
        /// Earliest time a new network attempt is allowed; until then callers
        /// get the (empty) cached value.
        let retryAt: Date
    }

    /// Retryable failures, kept in memory only (never persisted) so a restart
    /// always gets a fresh attempt. Bounded to `cacheMaxEntries`.
    private var transientMisses: [CacheKey: TransientMiss] = [:]

    /// Clock for the transient-miss back-off and the lookup TTL. Injectable so
    /// tests can step time.
    private let now: @Sendable () -> Date

    /// Insertion-ordered keys. Used to evict the oldest entry when caches are full.
    private var cacheKeyOrder: [CacheKey] = []

    /// Maximum number of entries retained across all three caches.
    private let cacheMaxEntries = 200

    /// Monotonically changing identity for the current cache contents.
    ///
    /// Network responses only populate the generation in which they started.
    private var cacheGeneration: UInt64 = 0

    /// Pending completion handlers for in-flight requests, keyed by track and
    /// cache generation.
    /// A non-nil entry means a network request is already running for that key;
    /// additional callers append their completion and wait instead of issuing
    /// a duplicate request. Single-flight dedupes concurrent misses (e.g.
    /// menu bar + Discord both fetching on the same track change).
    private struct Waiter {
        let subscriber: ObjectIdentifier?
        let completion: @Sendable (TrackLinks) -> Void
    }
    private var inFlight: [InFlightKey: [Waiter]] = [:]

    /// Serial queue protecting cache mutations.
    private let cacheQueue = DispatchQueue(
        label: "com.mrdemonwolf.wolfwave.artworkCache",
        qos: .utility
    )

    /// Tail of the ordered persistence chain. Access only while holding
    /// `cacheQueue`, so submissions preserve cache-generation order.
    private var persistenceTail: Task<Void, Never>?

    /// URL session used for iTunes Search API requests. Injectable for testing.
    private let session: URLSession

    /// Whether an iTunes Search miss is retried through the artist's own
    /// catalog page. See ``artistLookupLinks(track:artist:)``. Off by default
    /// so tests that count requests keep their one-request-per-lookup shape;
    /// the shared instance turns it on.
    private let usesArtistLookup: Bool

    /// Last lookup, tried when iTunes Search and the artist lookup both miss.
    /// See ``appleMusicCatalogLinks(track:artist:)`` for why it exists. `nil`
    /// (the default, and what tests get) keeps a miss a miss.
    ///
    /// The closure returns `nil` for a real miss and **throws** when it could
    /// not get an answer. The two must stay distinct: a miss is cached for
    /// days, so treating a dropped connection as one would hide a track's
    /// cover for a week.
    private let catalogFallback: (@Sendable (_ track: String, _ artist: String) async throws -> TrackLinks?)?

    /// On-disk location of the persisted links cache, or nil to run memory-only.
    /// nil in tests so they never touch the shared Application Support file.
    private let persistenceURL: URL?

    // MARK: - Init

    /// Creates an artwork service.
    ///
    /// - Parameters:
    ///   - session: URL session for API requests. Defaults to `.shared`.
    ///   - persistenceURL: File backing the links cache. Defaults to the app's
    ///     Application Support directory. Pass nil to disable disk persistence
    ///     (used by tests).
    ///   - now: Clock for transient-failure back-off and the lookup TTL. Defaults to `Date()`.
    ///   - usesArtistLookup: Retry an iTunes Search miss through the artist's
    ///     catalog page. Defaults to off; the shared instance turns it on.
    ///   - catalogFallback: Lookup tried after those miss. Defaults to none;
    ///     the shared instance passes the Apple Music catalog search.
    ///
    /// Loads the persisted cache synchronously, so the first lookup after launch
    /// can be served from disk without a network call.
    init(
        session: URLSession = .shared,
        persistenceURL: URL? = ArtworkService.defaultPersistenceURL(),
        now: @escaping @Sendable () -> Date = { Date() },
        usesArtistLookup: Bool = false,
        catalogFallback: (@Sendable (_ track: String, _ artist: String) async throws -> TrackLinks?)? = nil
    ) {
        self.session = session
        self.persistenceURL = persistenceURL
        self.now = now
        self.usesArtistLookup = usesArtistLookup
        self.catalogFallback = catalogFallback
        loadFromDisk()
    }

    /// Default links-cache file under `Application Support/WolfWave/Cache`.
    /// Returns nil only if the Application Support directory can't be resolved.
    private static func defaultPersistenceURL() -> URL? {
        // Keep the nil-on-failure contract: only persist when Application
        // Support resolves. AppContainer owns the `WolfWave/Cache` layout.
        guard FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first != nil else { return nil }
        let cacheDir = AppContainer.directory("Cache")
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        return cacheDir.appending(path: "artwork-links.json")
    }

    // MARK: - Public API

    /// Fetches album artwork URL from the iTunes Search API.
    ///
    /// Delegates to `fetchTrackLinks` so all three fields (artwork, Apple Music URL,
    /// song.link URL) are populated from a single API call and shared cache.
    ///
    /// - Parameters:
    ///   - track: Song title.
    ///   - artist: Artist name.
    ///   - completion: Called with the artwork URL (512×512), or nil if not found or on error.
    ///     Called on an arbitrary URLSession queue.
    func fetchArtworkURL(track: String, artist: String, completion: @escaping @Sendable (String?) -> Void) {
        fetchTrackLinks(track: track, artist: artist) { links in
            completion(links.artworkURL)
        }
    }

    /// Returns the cached artwork URL for a track if available, without making a network request.
    ///
    /// - Parameters:
    ///   - track: Song title.
    ///   - artist: Artist name.
    /// - Returns: The cached artwork URL, or nil if not yet fetched.
    func cachedArtworkURL(track: String, artist: String) -> String? {
        let cacheKey = CacheKey(artist: artist, track: track)
        return cacheQueue.sync { cache[cacheKey] }
    }

    // MARK: - Track Links

    /// Fetches artwork URL, Apple Music track URL, and song.link URL in one iTunes API call.
    ///
    /// Returns cached results immediately if available. On cache miss, queries the
    /// iTunes Search API and caches all fields for future calls.
    ///
    /// A cached value is returned without a request when any of these hold:
    /// artwork is cached; a transient failure is still backing off; or a lookup
    /// (hit or real miss) finished within `AppConstants.API.artworkLookupTTL`.
    /// Concurrent misses for the same track share one request (single-flight).
    ///
    /// Only a result whose normalized title and artist both match is accepted;
    /// iTunes' first hit for a fuzzy term is often a cover or a different song.
    ///
    /// - Parameters:
    ///   - track: Song title.
    ///   - artist: Artist name.
    ///   - completion: Called with a `TrackLinks` value. Called on an arbitrary URLSession queue.
    ///   - subscriber: Services that only need one callback per pending track pass
    ///     their identity. Ordinary callers each receive their own completion.
    func fetchTrackLinks(
        track: String,
        artist: String,
        subscriber: ObjectIdentifier? = nil,
        completion: @escaping @Sendable (TrackLinks) -> Void
    ) {
        let cacheKey = CacheKey(artist: artist, track: track)

        // Atomically check cache + register as in-flight waiter under one lock.
        // Returns the cached value if hit, otherwise indicates whether this
        // caller should issue the network request (first miss) or just wait.
        enum Decision { case hit(TrackLinks), leader(InFlightKey), waiter }
        let decision: Decision = cacheQueue.sync {
            let cached = TrackLinks(
                artworkURL: cache[cacheKey],
                trackViewURL: trackViewURLCache[cacheKey],
                songLinkURL: songLinkURLCache[cacheKey]
            )
            if cached.artworkURL != nil {
                return .hit(cached)
            }
            if let miss = transientMisses[cacheKey], now() < miss.retryAt { return .hit(cached) }
            // Recently resolved (even to an empty result), serve the cached value
            // without re-querying. Stops repeat lookups for tracks not on iTunes.
            if let resolved = resolvedAt[cacheKey],
               now().timeIntervalSince(resolved) < AppConstants.API.artworkLookupTTL {
                return .hit(cached)
            }
            let inFlightKey = InFlightKey(cacheKey: cacheKey, generation: cacheGeneration)
            let waiter = Waiter(subscriber: subscriber, completion: completion)
            if inFlight[inFlightKey] != nil {
                if let subscriber, inFlight[inFlightKey]?.contains(where: { $0.subscriber == subscriber }) == true {
                    return .waiter
                }
                inFlight[inFlightKey]?.append(waiter)
                return .waiter
            }
            inFlight[inFlightKey] = [waiter]
            return .leader(inFlightKey)
        }

        let inFlightKey: InFlightKey
        switch decision {
        case .hit(let cached):
            completion(cached)
            return
        case .waiter:
            return
        case .leader(let key):
            inFlightKey = key
        }

        // Leader path: issue one network request and fan out the result to all waiters.
        guard var components = URLComponents(string: AppConstants.API.itunesSearch) else {
            finishInFlight(
                inFlightKey: inFlightKey,
                with: TrackLinks(artworkURL: nil, trackViewURL: nil, songLinkURL: nil)
            )
            return
        }
        // `urlQueryAllowed` keeps `+&=?#`, which would split or corrupt the
        // `term` value (a `+` decodes as a space, `&` starts a new item), so the
        // term is encoded by hand and assigned via `percentEncodedQueryItems`.
        let queryCharacters = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "+&=?#"))
        components.percentEncodedQueryItems = [
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "5"),
            URLQueryItem(name: "term", value: "\(track) \(artist)".addingPercentEncoding(withAllowedCharacters: queryCharacters))
        ]
        guard let url = components.url else {
            finishInFlight(
                inFlightKey: inFlightKey,
                with: TrackLinks(artworkURL: nil, trackViewURL: nil, songLinkURL: nil)
            )
            return
        }

        session.dataTask(with: url) { [weak self] data, response, error in
            guard let self else { return }

            let emptyLinks = TrackLinks(artworkURL: nil, trackViewURL: nil, songLinkURL: nil)
            guard error == nil, let data else {
                Log.debug(
                    "Artwork: iTunes transport failed for \"\(track)\" by \(artist)",
                    category: .artwork
                )
                self.recordTransientMiss(inFlightKey)
                self.finishInFlight(inFlightKey: inFlightKey, with: emptyLinks)
                return
            }
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                Log.debug(
                    "Artwork: iTunes lookup returned HTTP \(status) for \"\(track)\"",
                    category: .artwork
                )
                self.recordTransientMiss(
                    inFlightKey,
                    retryAfter: (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After"))
                self.finishInFlight(inFlightKey: inFlightKey, with: emptyLinks)
                return
            }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]] else {
                Log.debug(
                    "Artwork: iTunes lookup returned malformed JSON for \"\(track)\"",
                    category: .artwork
                )
                self.recordTransientMiss(inFlightKey)
                self.finishInFlight(inFlightKey: inFlightKey, with: emptyLinks)
                return
            }

            guard let first = results.first(where: {
                guard let title = $0["trackName"] as? String, let name = $0["artistName"] as? String else { return false }
                return TrackTextNormalizer.title(title) == TrackTextNormalizer.title(track)
                    && TrackTextNormalizer.text(name) == TrackTextNormalizer.text(artist)
            }) else {
                // A valid 2xx empty result is a real miss from iTunes Search.
                // Its index lags new releases by weeks, so try the slower
                // routes that do see them before recording the miss. Transient
                // transport/HTTP/decoding failures above remain retryable.
                guard self.usesArtistLookup || self.catalogFallback != nil else {
                    self.commit(emptyLinks, cacheKey: cacheKey, inFlightKey: inFlightKey)
                    return
                }
                Task {
                    do {
                        var links: TrackLinks?
                        if self.usesArtistLookup {
                            links = try await self.artistLookupLinks(track: track, artist: artist)
                        }
                        if links == nil, let catalogFallback = self.catalogFallback {
                            links = try await catalogFallback(track, artist)
                        }
                        if links != nil {
                            Log.info("Artwork: Found \"\(track)\" through the catalog fallback", category: .artwork)
                        } else {
                            Log.info("Artwork: No catalog match for \"\(track)\" by \(artist)", category: .artwork)
                        }
                        self.commit(links ?? emptyLinks, cacheKey: cacheKey, inFlightKey: inFlightKey)
                    } catch {
                        // No answer is not a miss. Back off briefly and let
                        // the next lookup try again, exactly as a failed
                        // iTunes request does.
                        Log.debug(
                            "Artwork: Apple Music catalog lookup failed for \"\(track)\"",
                            category: .artwork)
                        self.recordTransientMiss(inFlightKey)
                        self.finishInFlight(inFlightKey: inFlightKey, with: emptyLinks)
                    }
                }
                return
            }

            // iTunes only returns a 100px URL, but the CDN path encodes the
            // size, so swapping it yields the 512px rendition.
            let artworkURL = (first["artworkUrl100"] as? String)
                .map { $0.replacingOccurrences(of: "100x100", with: "512x512") }
            let trackViewURL = first["trackViewUrl"] as? String
            let songLinkURL = (first["trackId"] as? Int).map { "\(AppConstants.API.songLinkTrackPrefix)\($0)" }

            let links = TrackLinks(artworkURL: artworkURL, trackViewURL: trackViewURL, songLinkURL: songLinkURL)

            Log.debug("Artwork: Found track links for \"\(track)\"", category: .artwork)
            self.commit(links, cacheKey: cacheKey, inFlightKey: inFlightKey)
        }.resume()
    }

    /// Caches a finished lookup (links found, or a real miss when they are all
    /// nil), then answers everyone waiting on it.
    private func commit(_ links: TrackLinks, cacheKey: CacheKey, inFlightKey: InFlightKey) {
        cacheQueue.sync {
            guard cacheGeneration == inFlightKey.generation else { return }
            if let artworkURL = links.artworkURL { cache[cacheKey] = artworkURL }
            if let trackViewURL = links.trackViewURL { trackViewURLCache[cacheKey] = trackViewURL }
            if let songLinkURL = links.songLinkURL { songLinkURLCache[cacheKey] = songLinkURL }
            recordResolution(cacheKey)
        }
        finishInFlight(inFlightKey: inFlightKey, with: links)
    }

    // MARK: - Artist Lookup Fallback

    /// Finds a track through its artist's catalog page: search for the artist,
    /// then list that artist's songs newest first and match the title.
    ///
    /// This is the fallback that needs no permission. iTunes *Search* lags new
    /// releases by weeks, but *Lookup* by ID is current: a single released two
    /// weeks earlier was missing from a title search and from an artist-name
    /// song search, yet was first in the artist's lookup list.
    ///
    /// Costs two extra requests, and only after a search miss. A credit that
    /// is not one artist's exact name ("A & B") finds no artist and returns
    /// `nil`.
    ///
    /// - Returns: Links for the matching song, or `nil` when the artist or the
    ///   title is not found.
    /// - Throws: When a request fails, so the caller retries later instead of
    ///   caching a miss.
    private func artistLookupLinks(track: String, artist: String) async throws -> TrackLinks? {
        let artists = try await itunesResults(AppConstants.API.itunesSearch, [
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "musicArtist"),
            URLQueryItem(name: "limit", value: "5"),
            URLQueryItem(name: "term", value: artist)
        ])
        guard let artistID = artists.first(where: {
            ($0["artistName"] as? String).map(TrackTextNormalizer.text) == TrackTextNormalizer.text(artist)
        })?["artistId"] as? Int else { return nil }

        let songs = try await itunesResults(AppConstants.API.itunesLookup, [
            URLQueryItem(name: "id", value: String(artistID)),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "200"),
            URLQueryItem(name: "sort", value: "recent")
        ])
        guard let song = songs.first(where: {
            ($0["trackName"] as? String).map(TrackTextNormalizer.title) == TrackTextNormalizer.title(track)
        }) else { return nil }

        return TrackLinks(
            artworkURL: (song["artworkUrl100"] as? String)?
                .replacingOccurrences(of: "100x100", with: "512x512"),
            trackViewURL: song["trackViewUrl"] as? String,
            songLinkURL: (song["trackId"] as? Int).map { "\(AppConstants.API.songLinkTrackPrefix)\($0)" }
        )
    }

    /// Runs one iTunes Search / Lookup request and returns its `results`.
    ///
    /// - Throws: `URLError(.badServerResponse)` for a non-2xx status or a body
    ///   that is not the expected JSON, plus any transport error.
    private func itunesResults(_ endpoint: String, _ items: [URLQueryItem]) async throws -> [[String: Any]] {
        guard var components = URLComponents(string: endpoint) else { throw URLError(.badURL) }
        // Encode by hand, as the title search does: `queryItems` leaves a
        // literal `+` alone, and iTunes reads `+` as a space, so an artist
        // such as "+44" would be searched as " 44" and never match.
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "+&=?#"))
        components.percentEncodedQueryItems = items.map {
            URLQueryItem(name: $0.name, value: $0.value?.addingPercentEncoding(withAllowedCharacters: allowed))
        }
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]]
        else { throw URLError(.badServerResponse) }
        return results
    }

    // MARK: - Apple Music Catalog Fallback

    /// Looks a track up in the Apple Music catalog through MusicKit.
    ///
    /// iTunes Search is the first choice because it needs no permission, but
    /// its index runs weeks behind: a single released two weeks earlier was in
    /// the catalog (and resolvable by ID) while a search for its exact title
    /// returned nothing, so its cover never reached Discord or the overlay.
    ///
    /// Never prompts. It only runs when the user has already granted Apple
    /// Music access (Song Requests asks for it); otherwise it returns `nil`
    /// and the miss stands.
    ///
    /// - Returns: Links for the first result whose title and artist match, or
    ///   `nil` when there is no access or no match.
    /// - Throws: When the catalog request itself fails, so the caller retries
    ///   later instead of caching a miss.
    static func appleMusicCatalogLinks(track: String, artist: String) async throws -> TrackLinks? {
        guard MusicAuthorization.currentStatus == .authorized else { return nil }
        var request = MusicCatalogSearchRequest(term: "\(track) \(artist)", types: [Song.self])
        request.limit = 5
        let response = try await request.response()
        guard let song = response.songs.first(where: {
            TrackTextNormalizer.title($0.title) == TrackTextNormalizer.title(track)
                && TrackTextNormalizer.text($0.artistName) == TrackTextNormalizer.text(artist)
        }) else { return nil }
        return TrackLinks(
            artworkURL: song.artwork?.url(width: 512, height: 512)?.absoluteString,
            trackViewURL: song.url?.absoluteString,
            songLinkURL: "\(AppConstants.API.songLinkTrackPrefix)\(song.id.rawValue)"
        )
    }

    /// Records that a lookup completed for `cacheKey` (success or miss) and bounds
    /// the caches by evicting the oldest entry once `cacheMaxEntries` is exceeded.
    ///
    /// Must be called while holding `cacheQueue`. Tracking misses here is what stops
    /// not-found tracks from re-querying the network on every playback tick.
    private func recordResolution(_ cacheKey: CacheKey) {
        transientMisses.removeValue(forKey: cacheKey)
        if resolvedAt[cacheKey] == nil {
            cacheKeyOrder.append(cacheKey)
        }
        resolvedAt[cacheKey] = now()
        while cacheKeyOrder.count > cacheMaxEntries {
            let evicted = cacheKeyOrder.removeFirst()
            cache.removeValue(forKey: evicted)
            trackViewURLCache.removeValue(forKey: evicted)
            songLinkURLCache.removeValue(forKey: evicted)
            resolvedAt.removeValue(forKey: evicted)
        }
        scheduleSave()
    }

    /// Transient failures stay in memory, with bounded exponential retry delays.
    ///
    /// The delay is 60 s doubled per consecutive failure (failures capped at 7),
    /// clamped to one hour, and never shorter than a server `Retry-After`
    /// (itself capped by ``RetryAfter``). Ignored when `clearCache()` ran after
    /// the request started. Takes `cacheQueue` itself; do not call it while
    /// holding the queue.
    ///
    /// - Parameters:
    ///   - key: The request that failed, including its cache generation.
    ///   - retryAfter: Raw `Retry-After` header value, if the server sent one.
    private func recordTransientMiss(_ key: InFlightKey, retryAfter: String? = nil) {
        cacheQueue.sync {
            guard cacheGeneration == key.generation else { return }
            let failures = min((transientMisses[key.cacheKey]?.failures ?? 0) + 1, 7)
            let delay = max(
                min(60 * pow(2, Double(failures - 1)), 3_600),
                RetryAfter.seconds(retryAfter, now: now()) ?? 0)
            transientMisses[key.cacheKey] = TransientMiss(failures: failures, retryAt: now().addingTimeInterval(delay))
            if transientMisses.count > cacheMaxEntries,
               let oldest = transientMisses.min(by: { $0.value.retryAt < $1.value.retryAt })?.key {
                transientMisses.removeValue(forKey: oldest)
            }
        }
    }

    /// Pops all pending waiters for `inFlightKey` and invokes them with `links`.
    /// Called outside the cache lock to avoid holding it while running arbitrary
    /// caller code.
    private func finishInFlight(inFlightKey: InFlightKey, with links: TrackLinks) {
        let waiters = cacheQueue.sync {
            let pending = inFlight[inFlightKey] ?? []
            inFlight.removeValue(forKey: inFlightKey)
            return pending
        }
        for waiter in waiters {
            waiter.completion(links)
        }
    }

    /// Returns cached track links for a track without making a network request.
    ///
    /// - Parameters:
    ///   - track: Song title.
    ///   - artist: Artist name.
    /// - Returns: A `TrackLinks` value; fields are nil if not yet fetched.
    func cachedTrackLinks(track: String, artist: String) -> TrackLinks {
        let cacheKey = CacheKey(artist: artist, track: track)
        return cacheQueue.sync {
            TrackLinks(
                artworkURL: cache[cacheKey],
                trackViewURL: trackViewURLCache[cacheKey],
                songLinkURL: songLinkURLCache[cacheKey]
            )
        }
    }

    /// Whether a links lookup has already completed for a track (success or
    /// miss) within the TTL window. Lets callers tell "still resolving" apart
    /// from "resolved, but iTunes had no match" so the UI can stop showing a
    /// perpetual "Resolving…" hint for tracks that will never resolve.
    ///
    /// - Returns: `true` once a lookup has finished, regardless of outcome.
    func hasAttemptedTrackLinks(track: String, artist: String) -> Bool {
        let cacheKey = CacheKey(artist: artist, track: track)
        return cacheQueue.sync {
            // Positive artwork stays hot until eviction, just as in fetchTrackLinks.
            // Otherwise a week-old hit immediately re-enters the refresh callback.
            if cache[cacheKey] != nil { return true }
            // Mirror `fetchTrackLinks`' TTL check: an expired miss is treated as
            // not-yet-attempted so callers re-drive resolution instead of
            // showing "No link found" forever past the lookup TTL.
            if let miss = transientMisses[cacheKey], now() < miss.retryAt { return true }
            guard let resolved = resolvedAt[cacheKey] else { return false }
            return now().timeIntervalSince(resolved) < AppConstants.API.artworkLookupTTL
        }
    }

    // MARK: - Cache Management

    /// Snapshot of cache size for display in settings.
    struct CacheStats: Sendable {
        /// Number of tracks currently cached (resolved within the TTL window).
        let entryCount: Int
        /// Size of the on-disk cache file in bytes, or 0 when memory-only / absent.
        let diskBytes: Int64
    }

    /// Returns the current cache entry count and on-disk size.
    ///
    /// The count includes resolved misses (tracks iTunes had no match for), not
    /// only tracks with artwork. Reads the file size synchronously.
    func cacheStats() -> CacheStats {
        let count = cacheQueue.sync { cacheKeyOrder.count }
        var bytes: Int64 = 0
        if let url = persistenceURL,
           let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? Int64 {
            bytes = size
        }
        return CacheStats(entryCount: count, diskBytes: bytes)
    }

    /// Clears all cached artwork links from memory and deletes the on-disk file.
    ///
    /// Bumps the cache generation so responses already in flight cannot
    /// repopulate the cleared cache, then awaits the file deletion. The deletion
    /// is ordered after any pending save, so a queued write cannot recreate it.
    func clearCache() async {
        let deletion: Task<Void, Never>? = cacheQueue.sync {
            // Responses already on the wire may still finish their callers, but
            // the generation guard prevents them from rebuilding this cache.
            cacheGeneration &+= 1
            cache.removeAll()
            trackViewURLCache.removeAll()
            songLinkURLCache.removeAll()
            resolvedAt.removeAll()
            transientMisses.removeAll()
            cacheKeyOrder.removeAll()

            guard let url = persistenceURL else { return nil }
            return enqueuePersistenceOperation {
                try? FileManager.default.removeItem(at: url)
            }
        }
        await deletion?.value
        Log.info("Artwork: cache cleared", category: .artwork)
    }

    // MARK: - Persistence

    /// One persisted track's links plus its resolution timestamp.
    private struct PersistedEntry: Codable, Sendable {
        let key: CacheKey
        let artworkURL: String?
        let trackViewURL: String?
        let songLinkURL: String?
        let resolvedAt: Date
    }

    /// On-disk shape of the links cache. Array order is the insertion order used
    /// for eviction; each entry retains its structured track identity.
    private struct PersistedCache: Codable, Sendable {
        let entries: [PersistedEntry]
    }

    /// Loads the persisted cache into memory at init, dropping entries already
    /// past the TTL so the file self-prunes over time. Single-threaded, runs
    /// before the service is shared across queues.
    private func loadFromDisk() {
        guard let url = persistenceURL,
              let data = try? Data(contentsOf: url),
              let snapshot = try? JSONCoders.default.decode(PersistedCache.self, from: data)
        else { return }

        let loadTime = now()
        for entry in snapshot.entries.suffix(cacheMaxEntries) {
            if loadTime.timeIntervalSince(entry.resolvedAt) >= AppConstants.API.artworkLookupTTL { continue }
            let key = entry.key
            if let artworkURL = entry.artworkURL { cache[key] = artworkURL }
            if let trackViewURL = entry.trackViewURL { trackViewURLCache[key] = trackViewURL }
            if let songLinkURL = entry.songLinkURL { songLinkURLCache[key] = songLinkURL }
            resolvedAt[key] = entry.resolvedAt
            cacheKeyOrder.append(key)
        }
        Log.debug("Artwork: loaded \(cacheKeyOrder.count) cached entries from disk", category: .artwork)
    }

    /// Snapshots the current cache and writes it to disk asynchronously.
    /// Must be called while holding `cacheQueue` (snapshot read is unsynchronized).
    private func scheduleSave() {
        guard let url = persistenceURL else { return }
        let entries = cacheKeyOrder.compactMap { key -> PersistedEntry? in
            guard let timestamp = resolvedAt[key] else { return nil }
            return PersistedEntry(
                key: key,
                artworkURL: cache[key],
                trackViewURL: trackViewURLCache[key],
                songLinkURL: songLinkURLCache[key],
                resolvedAt: timestamp
            )
        }
        let snapshot = PersistedCache(entries: entries)
        enqueuePersistenceOperation {
            guard let data = try? JSONCoders.defaultEncoder.encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Enqueues a disk operation after every previously submitted operation.
    /// Must be called while holding `cacheQueue`.
    @discardableResult
    private func enqueuePersistenceOperation(
        _ operation: @escaping @Sendable () -> Void
    ) -> Task<Void, Never> {
        let previous = persistenceTail
        let task = Task.detached(priority: .utility) {
            if let previous { await previous.value }
            operation()
        }
        persistenceTail = task
        return task
    }
}
