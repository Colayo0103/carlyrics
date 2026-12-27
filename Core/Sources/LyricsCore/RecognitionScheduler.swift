import Foundation

/// Decides when to spend a recognition request. Requests are limited, so it asks
/// only when the song probably changed, plus an optional periodic check for skips.
public struct RecognitionScheduler {
    public static let clipSeconds: TimeInterval = 10

    /// Seconds between checks while a song plays; nil means only when it should have ended.
    public var recheckInterval: TimeInterval?
    private var nextAttempt = Date.distantFuture
    private var misses = 0

    public init(recheckInterval: TimeInterval?) {
        self.recheckInterval = recheckInterval
    }

    public func isDue(at now: Date) -> Bool { now >= nextAttempt }

    /// Call on start and when sound returns: waits until the clip holds only new audio.
    public mutating func audioBegan(at now: Date) {
        misses = 0
        nextAttempt = now.addingTimeInterval(Self.clipSeconds)
    }

    public mutating func requestNow(at now: Date) {
        misses = 0
        nextAttempt = now
    }

    public mutating func matched(at now: Date, songEnd: Date?) {
        misses = 0
        let afterSong = songEnd.map { max($0, now).addingTimeInterval(Self.clipSeconds + 1) }
        let recheck = recheckInterval.map { now.addingTimeInterval($0) }
        // With neither known, fall back to a slow check so a new song is still noticed.
        nextAttempt = [afterSong, recheck].compactMap { $0 }.min() ?? now.addingTimeInterval(120)
    }

    public mutating func missed(at now: Date) {
        misses += 1
        nextAttempt = now.addingTimeInterval(min(120, 15 * pow(2, Double(misses - 1))))
    }
}
