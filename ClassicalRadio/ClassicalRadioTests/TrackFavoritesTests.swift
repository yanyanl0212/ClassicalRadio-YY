import XCTest

@MainActor
final class FavoriteTrackStoreTests: XCTestCase {
    private let defaults = MemoryDefaults()
    private let storageKey = "classical_radio_favorite_tracks_v1"
    private let exactMatch = """
    {"results":[{"trackName":"Clair de lune","artistName":"Claude Debussy","collectionName":"Debussy: Suite bergamasque","trackViewUrl":"https://music.example/1"}]}
    """

    override func setUp() async throws {
        defaults.removeObject(forKey: storageKey)
        SearchStub.requestCount = 0
        URLProtocol.registerClass(SearchStub.self)
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(SearchStub.self)
        defaults.removeObject(forKey: storageKey)
    }

    func testFavoriteTrackStore_MatchTrackInBackground() async throws {
        let cases: [(name: String, response: SearchStub.Response, want: AppleMusicMarkStatus, reached: Bool)] = [
            ("When_Offline_Then_Pending", .offline, .pending, false),
            ("When_RateLimited_Then_Pending", .status(403, ""), .pending, false),
            ("When_NothingFound_Then_Unmatched", .status(200, #"{"results":[]}"#), .unmatched, true),
            ("When_Found_Then_ReadyToOpen", .status(200, exactMatch), .needsManualOpen, true)
        ]
        for testCase in cases {
            defaults.removeObject(forKey: storageKey)
            let store = FavoriteTrackStore(defaults: defaults)
            let track = store.saveOrFetch(rawTitle: "Claude Debussy - Clair de lune", stationName: "A")
            SearchStub.response = testCase.response

            let reached = await store.matchTrackInBackground(trackID: track.id, useBroadQueryOnly: false)

            XCTAssertEqual(reached, testCase.reached, testCase.name)
            XCTAssertEqual(store.tracks.first?.status, testCase.want, testCase.name)
        }
    }

    func testFavoriteTrackStore_SaveOrFetch_LooksUpTheNewTrack() async throws {
        SearchStub.response = .status(200, exactMatch)
        let store = FavoriteTrackStore(defaults: defaults, matchesNewTracks: true)

        store.saveOrFetch(rawTitle: "Claude Debussy - Clair de lune", stationName: "A")

        for _ in 0..<200 where store.tracks.first?.status == .pending {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(store.tracks.first?.status, .needsManualOpen)
    }

    func testFavoriteTrackStore_MatchPendingTracksIfNeeded_RetriesAfterFailure() async {
        let store = FavoriteTrackStore(defaults: defaults)
        for title in ["Claude Debussy - Clair de lune", "B - Two", "C - Three"] {
            store.saveOrFetch(rawTitle: title, stationName: "A")
        }

        SearchStub.response = .offline
        await store.matchPendingTracksIfNeeded()
        XCTAssertEqual(SearchStub.requestCount, 1, "stops at the first failure")
        XCTAssertTrue(store.tracks.allSatisfy { $0.status == .pending })

        SearchStub.response = .status(200, exactMatch)
        await store.matchPendingTracksIfNeeded()
        XCTAssertFalse(store.tracks.contains { $0.status == .pending })
    }

    func testFavoriteTrackStore_MatchTrackInBackground_KeepsTrackAlreadyInLibrary() async throws {
        var track = FavoriteTrack(rawTitle: "Claude Debussy - Clair de lune", stationName: "A")
        track.status = .matchedLibrary
        defaults.set(try JSONEncoder().encode([track]), forKey: storageKey)
        let store = FavoriteTrackStore(defaults: defaults)
        SearchStub.response = .status(200, #"{"results":[]}"#)

        await store.matchTrackInBackground(trackID: track.id, useBroadQueryOnly: true)

        XCTAssertEqual(store.tracks.first?.status, .matchedLibrary)
        XCTAssertEqual(SearchStub.requestCount, 0)
    }
}

/// Answers the search requests, so the tests do not use the network.
private final class SearchStub: URLProtocol {
    enum Response {
        case offline
        case status(Int, String)
    }

    nonisolated(unsafe) static var response = Response.offline
    nonisolated(unsafe) static var requestCount = 0

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "itunes.apple.com"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.requestCount += 1
        switch Self.response {
        case .offline:
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        case .status(let code, let body):
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
