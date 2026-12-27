import Foundation

/// Decides when to spend a recognition request. Requests are limited, so it asks
/// only when the song probably changed, plus an optional periodic check.
public struct RecognitionScheduler {
    public static let clipSeconds: TimeInterval = 10
    /// Enough for a first try on a new song; a miss is retried with a longer clip.
    static let shortClipSeconds: TimeInterval = 6
    private static let baseCooldown: TimeInterval = 20

    /// Seconds between checks while a song plays; nil means only when it should have ended.
    public var recheckInterval: TimeInterval?
    private var nextAttempt = Date.distantFuture
    private var audioStart = Date.distantPast
    private var lastAttempt = Date.distantPast
    private var misses = 0
    /// Grows when gaps turn out to be inside the same song, to save requests.
    private var gapCooldown = Self.baseCooldown
    private var changePending = false
    private var changeStart = Date.distantPast

    public init(recheckInterval: TimeInterval?) {
        self.recheckInterval = recheckInterval
    }

    public func isDue(at now: Date) -> Bool { now >= nextAttempt }

    /// How much audio to send, so that it holds nothing from before the last change.
    public func clipLength(at now: Date) -> TimeInterval {
        min(Self.clipSeconds, max(Self.shortClipSeconds, now.timeIntervalSince(audioStart)))
    }

    /// Call on start and when sound returns after silence.
    public mutating func audioBegan(at now: Date) {
        misses = 0
        gapCooldown = Self.baseCooldown
        changePending = true
        changeStart = now
        audioStart = now
        nextAttempt = now.addingTimeInterval(Self.shortClipSeconds)
    }

    /// Call after a short gap, which may be a song change or a break within a song.
    public mutating func gapHeard(at now: Date) {
        // Skipping several songs restarts the wait, but only for so long.
        if changePending, now.timeIntervalSince(changeStart) > 12 { return }
        if !changePending { changeStart = now }
        misses = 0
        changePending = true
        audioStart = now
        nextAttempt = max(now.addingTimeInterval(Self.shortClipSeconds),
                          lastAttempt.addingTimeInterval(gapCooldown))
    }

    public mutating func requestNow(at now: Date) {
        misses = 0
        nextAttempt = now
    }

    /// Call when a clip is sent. Changes heard after this keep their own attempt.
    public mutating func attempted(at now: Date) {
        lastAttempt = now
        changePending = false
        nextAttempt = .distantFuture
    }

    public mutating func matched(at now: Date, songEnd: Date?, isNewSong: Bool) {
        misses = 0
        gapCooldown = isNewSong ? Self.baseCooldown : min(120, gapCooldown * 2)
        let afterSong = songEnd.map { max($0, now).addingTimeInterval(Self.shortClipSeconds + 1) }
        let recheck = recheckInterval.map { now.addingTimeInterval($0) }
        // With neither known, fall back to a slow check so a new song is still noticed.
        schedule([afterSong, recheck].compactMap { $0 }.min() ?? now.addingTimeInterval(120))
    }

    public mutating func missed(at now: Date) {
        misses += 1
        schedule(now.addingTimeInterval(misses == 1 ? 5 : min(120, 15 * pow(2, Double(misses - 2)))))
    }

    private mutating func schedule(_ date: Date) {
        nextAttempt = changePending ? min(nextAttempt, date) : date
    }
}
