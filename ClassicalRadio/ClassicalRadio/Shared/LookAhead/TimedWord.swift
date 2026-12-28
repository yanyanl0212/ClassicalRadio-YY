import Foundation

/// A recognised word and where it is in the episode, in seconds.
struct TimedWord: Equatable, Sendable {
    let text: String
    let start: Double
    let end: Double
}
