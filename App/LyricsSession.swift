import ActivityKit
import AVFoundation
import LyricsCore
import SwiftUI

@MainActor
final class LyricsSession: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var display = LyricsAttributes.ContentState(song: "", current: "尚未開始", next: "")
    @Published private(set) var lastError: String?
    @Published private(set) var requestsToday = 0
    /// Positive values show lyrics sooner. Kept between runs.
    @Published var nudge = UserDefaults.standard.double(forKey: "nudge") {
        didSet { UserDefaults.standard.set(nudge, forKey: "nudge") }
    }

    private var capture: AudioCapture?
    private var activity: Activity<LyricsAttributes>?
    private var scheduler = RecognitionScheduler(recheckInterval: nil)
    private var loop: Task<Void, Never>?
    private var recognition: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    private var song: SongMatch?
    @Published private(set) var lyrics: SongLyrics?
    /// The moment the current song would have been at 0:00.
    private var songStart = Date()
    private var isSilent = false
    private var status = ""

    func start() async {
        guard !isRunning else { return }
        lastError = nil
        guard await AVAudioApplication.requestRecordPermission() else {
            lastError = "請到「設定」允許使用麥克風"
            return
        }
        let capture = AudioCapture(
            onSilenceChange: { [weak self] change in
                Task { @MainActor in self?.silenceChanged(change) }
            },
            onGap: { [weak self] in
                Task { @MainActor in self?.scheduler.gapHeard(at: Date()) }
            })
        do {
            try capture.start(useBuiltInMic: UserDefaults.standard.bool(forKey: SettingKey.builtInMic))
        } catch {
            capture.stop()
            lastError = error.localizedDescription
            return
        }
        self.capture = capture
        isRunning = true
        isSilent = false
        clearSong(status: "正在聽音樂…")
        requestsToday = storedRequestsToday()
        let recheck = UserDefaults.standard.double(forKey: SettingKey.recheckSeconds)
        scheduler = RecognitionScheduler(recheckInterval: recheck > 0 ? recheck : nil)
        scheduler.audioBegan(at: Date())
        observeAudioSession()

        // Remove cards left over from a run that iOS ended.
        for old in Activity<LyricsAttributes>.activities { await old.end(nil, dismissalPolicy: .immediate) }
        display = makeDisplay()
        do {
            activity = try Activity.request(attributes: LyricsAttributes(), content: .init(state: display, staleDate: nil))
        } catch {
            lastError = "無法顯示即時動態：\(error.localizedDescription)"
        }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    func stop() async {
        guard isRunning else { return }
        isRunning = false
        loop?.cancel()
        recognition?.cancel()
        recognition = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        capture?.stop()
        capture = nil
        clearSong(status: "已停止")
        display = makeDisplay()
        await activity?.end(nil, dismissalPolicy: .immediate)
        activity = nil
    }

    func resync() { scheduler.requestNow(at: Date()) }

    private func tick() async {
        let now = Date()
        if !isSilent, recognition == nil, scheduler.isDue(at: now),
           let clip = capture?.clip(seconds: scheduler.clipLength(at: now)) {
            recognize(clip, capturedAt: now)
        }
        let state = makeDisplay()
        guard state != display else { return }
        display = state
        await activity?.update(.init(state: state, staleDate: nil))
    }

    private func recognize(_ clip: Data, capturedAt: Date) {
        let limit = UserDefaults.standard.integer(forKey: SettingKey.dailyLimit)
        guard storedRequestsToday() < limit else {
            lastError = "已達今天的辨識上限（\(limit) 次）"
            scheduler.missed(at: capturedAt)
            return
        }
        scheduler.attempted(at: capturedAt)
        recognition = Task {
            defer { recognition = nil }
            do {
                let (request, parse) = try Recognizer.request(wav: clip)
                countRequest()
                let match = try parse(await Network.data(for: request))
                guard !Task.isCancelled else { return }
                lastError = nil
                guard let match else {
                    if songIsOver(at: Date()) { clearSong(status: "辨識不到，稍後再試") }
                    scheduler.missed(at: Date())
                    return
                }
                await apply(match, capturedAt: capturedAt)
            } catch {
                guard !Task.isCancelled else { return }
                lastError = error.localizedDescription
                scheduler.missed(at: Date())
            }
        }
    }

    private func apply(_ match: SongMatch, capturedAt: Date) async {
        songStart = capturedAt.addingTimeInterval(-match.position)
        let isNewSong = song.map { !match.isSameSong(as: $0) } ?? true
        scheduler.matched(at: Date(), songEnd: match.duration.map { songStart.addingTimeInterval($0) },
                          isNewSong: isNewSong)
        if !isNewSong, lyrics != nil { return }
        clearSong(status: "找歌詞中…")
        song = match
        do {
            let found = try await Network.lyrics(for: match)
            guard !Task.isCancelled else { return }
            lyrics = found
            status = found == nil ? "找不到這首歌的歌詞" : ""
        } catch {
            guard !Task.isCancelled else { return }
            status = "歌詞下載失敗"
            lastError = error.localizedDescription
        }
    }

    private func silenceChanged(_ change: SilenceDetector.Change) {
        guard isRunning else { return }
        isSilent = change == .wentSilent
        if change == .resumed {
            // Could be the same song after a pause or a new one; the old timing is wrong either way.
            clearSong(status: "正在聽音樂…")
            scheduler.audioBegan(at: Date())
        }
    }

    private func clearSong(status: String) {
        song = nil
        lyrics = nil
        self.status = status
    }

    private func songIsOver(at date: Date) -> Bool {
        guard let duration = song?.duration else { return song == nil }
        return date.timeIntervalSince(songStart) > duration
    }

    private func makeDisplay() -> LyricsAttributes.ContentState {
        let name = song.map { "\($0.title) · \($0.artist)" } ?? ""
        if isRunning, isSilent { return .init(song: name, current: "音樂已暫停", next: "") }
        let now = Date()
        guard let lyrics else { return .init(song: name, current: status, next: name) }
        if songIsOver(at: now) { return .init(song: "", current: "等待下一首…", next: "") }
        let timed = lyrics.timed
        let index = timed.index(at: now.timeIntervalSince(songStart) + nudge)
        let line = index.map { timed.lines[$0].text } ?? ""
        return .init(song: name, current: line.isEmpty ? "♪" : line, next: timed.nextText(after: index),
                     isEstimated: lyrics.unsyncedText != nil)
    }

    private func observeAudioSession() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.restartCapture() }
            },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                guard type == AVAudioSession.InterruptionType.ended.rawValue else { return }
                Task { @MainActor in self?.restartCapture() }
            },
        ]
    }

    private func restartCapture() {
        guard isRunning, let capture else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            try capture.startEngine()
            scheduler.audioBegan(at: Date())
        } catch {
            clearSong(status: "麥克風中斷，請重新開始")
            lastError = error.localizedDescription
        }
    }

    // MARK: - Daily request count

    private var today: String { Date().formatted(.iso8601.year().month().day()) }

    private func storedRequestsToday() -> Int {
        let defaults = UserDefaults.standard
        return defaults.string(forKey: "countDay") == today ? defaults.integer(forKey: "count") : 0
    }

    private func countRequest() {
        requestsToday = storedRequestsToday() + 1
        UserDefaults.standard.set(today, forKey: "countDay")
        UserDefaults.standard.set(requestsToday, forKey: "count")
    }
}
