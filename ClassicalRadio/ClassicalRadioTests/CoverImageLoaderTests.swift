import ImageIO
import UniformTypeIdentifiers
import XCTest

@MainActor
final class CoverImageLoaderTests: XCTestCase {
    private var folder: URL!
    private var cacheFolder: URL { folder.appendingPathComponent("cache") }
    private var picture: URL { folder.appendingPathComponent("picture.png") }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// A file stands in for the network: the loader reads it through the same request.
    private func writePicture(side: Int) throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let image = try XCTUnwrap(context.makeImage())
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithURL(picture as CFURL, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    func testCoverImageLoader_Image_ScalesALargePictureDown() async throws {
        try writePicture(side: 1500)

        let image = await CoverImageLoader(folder: cacheFolder).image(for: picture)

        XCTAssertEqual(image?.width, CoverImageLoader.maxPixelSide)
        XCTAssertEqual(image?.height, CoverImageLoader.maxPixelSide)
    }

    func testCoverImageLoader_Image_KeepsThePictureForLater() async throws {
        try writePicture(side: 200)
        let loader = CoverImageLoader(folder: cacheFolder)
        XCTAssertNil(loader.cached(picture))

        let first = await loader.image(for: picture)
        // Gone from where it came from, as with no network.
        try FileManager.default.removeItem(at: picture)

        XCTAssertNotNil(first)
        // Not `cached`: the memory cache may let go of a picture at any time.
        let again = await loader.image(for: picture)
        XCTAssertNotNil(again, "kept by the same loader")
        let afterRestart = await CoverImageLoader(folder: cacheFolder).image(for: picture)
        XCTAssertEqual(afterRestart?.width, 200, "kept in the folder")
    }

    func testCoverImageLoader_Image_IsNilWhenThePictureCannotBeHad() async {
        let image = await CoverImageLoader(folder: cacheFolder).image(for: picture)

        XCTAssertNil(image)
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: cacheFolder.path)) ?? [], [])
    }

    func testCoverImageLoader_DeleteOldFiles_RemovesOnlyFilesPastTheAge() throws {
        try FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
        let old = cacheFolder.appendingPathComponent("old.jpg")
        let fresh = cacheFolder.appendingPathComponent("fresh.jpg")
        let now = Date()
        for (file, age) in [(old, CoverImageLoader.maxAge + 60), (fresh, CoverImageLoader.maxAge - 60)] {
            try Data("x".utf8).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: file.path)
        }

        CoverImageLoader.deleteOldFiles(in: cacheFolder, now: now)

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: cacheFolder.path), ["fresh.jpg"])
    }
}
