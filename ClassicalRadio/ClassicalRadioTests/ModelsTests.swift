import XCTest

final class TrackTitlePartsTests: XCTestCase {
    func testTrackTitleParts_Init() {
        let cases: [(name: String, raw: String, title: String, artist: String?)] = [
            ("When_ArtistAndTitle_Then_Split", "Georgy Sviridov - Mysterious Nativity", "Mysterious Nativity", "Georgy Sviridov"),
            ("When_TitleHasDash_Then_KeepsIt", "Jordi Savall - Royal Fireworks - Overture", "Royal Fireworks - Overture", "Jordi Savall"),
            ("When_FieldsAreEmpty_Then_TitleOnly", " - The New York Philharmonic This Week -  -  - ", "The New York Philharmonic This Week", nil),
            ("When_NoSeparator_Then_TitleOnly", "Air on the G String", "Air on the G String", nil),
            ("When_NameHasHyphen_Then_KeepsIt", "Saint-Saëns - The Swan", "The Swan", "Saint-Saëns")
        ]
        for testCase in cases {
            let parts = TrackTitleParts(testCase.raw)
            XCTAssertEqual(parts.title, testCase.title, testCase.name)
            XCTAssertEqual(parts.artist, testCase.artist, testCase.name)
        }
    }
}
