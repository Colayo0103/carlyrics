import ActivityKit

struct LyricsAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "Title · Artist", or empty while no song is known.
        var song: String
        var current: String
        var next: String
        /// True when the line is only a guess from the song's progress.
        var isEstimated = false
    }
}
