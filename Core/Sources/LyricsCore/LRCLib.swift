import Foundation

public struct LRCLibTrack: Decodable, Equatable, Sendable {
    public let trackName: String?
    public let artistName: String?
    public let duration: Double?
    public let syncedLyrics: String?
    public let plainLyrics: String?
}

public struct SongLyrics: Equatable, Sendable {
    public let timed: SyncedLyrics
    /// Set when only the words are known; `timed` is then a rough guess.
    public let unsyncedText: String?
}

public enum LRCLib {
    /// Synced lyrics when they fit the recording, otherwise the words alone.
    public static func lyrics(from tracks: [LRCLibTrack], duration: TimeInterval?) -> SongLyrics? {
        if let lrc = best(tracks, duration: duration)?.syncedLyrics {
            let timed = SyncedLyrics(lrc: lrc)
            if !timed.lines.isEmpty { return SongLyrics(timed: timed, unsyncedText: nil) }
        }
        // Another version has the wrong timing but usually the same words.
        for track in tracks {
            let text = track.plainLyrics.flatMap { $0.isEmpty ? nil : $0 }
                ?? track.syncedLyrics.map { SyncedLyrics(lrc: $0).lines.map(\.text).joined(separator: "\n") }
            guard let text, !SyncedLyrics.textLines(text).isEmpty else { continue }
            let length = duration ?? track.duration ?? 240
            return SongLyrics(timed: SyncedLyrics(estimatingFrom: text, duration: length), unsyncedText: text)
        }
        return nil
    }

    public static func searchURL(title: String, artist: String) -> URL {
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        components.queryItems = [
            URLQueryItem(name: "track_name", value: cleanTitle(title)),
            URLQueryItem(name: "artist_name", value: artist),
        ].filter { !($0.value ?? "").isEmpty }
        // A literal "+" would otherwise be read as a space by the server.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    /// Drops suffixes such as "(Live)" or "- Remastered 2011" that lyrics databases rarely carry.
    static func cleanTitle(_ title: String) -> String {
        var cut = title.endIndex
        for marker in [" (", "（", " [", " - "] {
            if let range = title.range(of: marker), range.lowerBound < cut { cut = range.lowerBound }
        }
        let cleaned = title[..<cut].trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? title : cleaned
    }

    /// The synced result whose length is closest to the recognised recording.
    /// A result of a very different length is another version, so its timing would be wrong.
    public static func best(_ tracks: [LRCLibTrack], duration: TimeInterval?) -> LRCLibTrack? {
        let synced = tracks.filter { !($0.syncedLyrics ?? "").isEmpty }
        // Without a known length, the median avoids odd clips and hour-long compilations.
        let lengths = synced.compactMap(\.duration).sorted()
        guard let duration = duration ?? (lengths.isEmpty ? nil : lengths[lengths.count / 2]) else {
            return synced.first
        }
        func gap(_ track: LRCLibTrack) -> Double { track.duration.map { abs($0 - duration) } ?? 10 }
        return synced.min { gap($0) < gap($1) }.flatMap { gap($0) <= 10 ? $0 : nil }
    }
}
