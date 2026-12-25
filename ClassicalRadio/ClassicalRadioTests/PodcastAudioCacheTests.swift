import XCTest

final class PodcastAudioCacheTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    func testPodcastAudioCache_LocalFile_SurvivesRestart() throws {
        let file = try makeCache(limit: 100).store(makeDownload(bytes: 10), for: episode(1))

        XCTAssertEqual(makeCache(limit: 100).localFile(for: episode(1)), file)
        XCTAssertNil(makeCache(limit: 100).localFile(for: episode(2)))
    }

    func testPodcastAudioCache_Store_DeletesFileUsedLongestAgo() throws {
        let cache = makeCache(limit: 100)
        for number in 1...2 {
            let file = try cache.store(makeDownload(bytes: 40), for: episode(number))
            try setUsed(file, secondsAgo: Double(100 - number))
        }
        // Playing episode 1 again makes episode 2 the oldest.
        XCTAssertNotNil(cache.localFile(for: episode(1)))

        _ = try cache.store(makeDownload(bytes: 40), for: episode(3))

        XCTAssertNotNil(cache.localFile(for: episode(1)))
        XCTAssertNil(cache.localFile(for: episode(2)))
        XCTAssertNotNil(cache.localFile(for: episode(3)))
    }

    func testPodcastAudioCache_Store_KeepsNewFileOverLimit() throws {
        let cache = makeCache(limit: 100)
        _ = try cache.store(makeDownload(bytes: 40), for: episode(1))
        _ = try cache.store(makeDownload(bytes: 150), for: episode(2))

        XCTAssertNil(cache.localFile(for: episode(1)))
        XCTAssertNotNil(cache.localFile(for: episode(2)))
    }

    private func makeCache(limit: Int) -> PodcastAudioCache {
        PodcastAudioCache(directory: directory, limitBytes: limit)
    }

    private func makeDownload(bytes: Int) throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(count: bytes).write(to: file)
        return file
    }

    private func setUsed(_ file: URL, secondsAgo: Double) throws {
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -secondsAgo)], ofItemAtPath: file.path)
    }

    private func episode(_ number: Int) -> URL {
        URL(string: "https://podcast.example/\(number).mp3")!
    }
}
