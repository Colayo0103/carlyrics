import Foundation

public struct LyricLine: Equatable, Sendable {
    public let time: TimeInterval
    public let text: String

    public init(time: TimeInterval, text: String) {
        self.time = time
        self.text = text
    }
}

/// Lyrics with a timestamp per line, parsed from LRC text.
public struct SyncedLyrics: Equatable, Sendable {
    public let lines: [LyricLine]

    public init(lrc: String) {
        var parsed: [LyricLine] = []
        var offset: TimeInterval = 0
        for rawLine in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(rawLine.trimmingCharacters(in: .whitespaces))
            var times: [TimeInterval] = []
            // One line can carry several timestamps: [00:10.00][01:20.00]chorus
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let time = Self.seconds(fromTag: tag) {
                    times.append(time)
                } else if times.isEmpty, tag.lowercased().hasPrefix("offset:"),
                          let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    offset = ms / 1000
                } else {
                    break
                }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            parsed += times.map { LyricLine(time: $0, text: text) }
        }
        // A positive LRC offset makes lyrics appear sooner.
        lines = parsed
            .map { LyricLine(time: max(0, $0.time - offset), text: $0.text) }
            .sorted { $0.time < $1.time }
    }

    /// Index of the line being sung at `position`, or nil before the first line.
    public func index(at position: TimeInterval) -> Int? {
        var low = 0
        var high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= position { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }

    /// The next line with words after `index` (nil means before the first line).
    public func nextText(after index: Int?) -> String {
        lines.dropFirst((index ?? -1) + 1).first { !$0.text.isEmpty }?.text ?? ""
    }

    static func seconds(fromTag tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let minutes = Int(parts[0]), minutes >= 0,
              let first = parts[1].first, first.isNumber,
              let seconds = Double(parts[1]), seconds < 60
        else { return nil }
        return Double(minutes) * 60 + seconds
    }
}
