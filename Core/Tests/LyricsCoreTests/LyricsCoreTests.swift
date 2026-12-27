import XCTest
@testable import LyricsCore

final class LyricsCoreTests: XCTestCase {
    func testParsesLRC() {
        let lyrics = SyncedLyrics(lrc: "[ar:某人]\n[00:12.50]第一句\r\n[00:20.00][01:00.123]副歌\n[00:15.00]\n沒有時間\n[Chorus] x")
        XCTAssertEqual(lyrics.lines.map(\.time), [12.5, 15, 20, 60.123])
        XCTAssertEqual(lyrics.lines.map(\.text), ["第一句", "", "副歌", "副歌"])
    }

    func testOffsetTag() {
        XCTAssertEqual(SyncedLyrics(lrc: "[offset:+500]\n[00:10.00]a").lines.first?.time, 9.5)
    }

    func testLineLookup() {
        let lyrics = SyncedLyrics(lrc: "[00:10.00]a\n[00:15.00]\n[00:20.00]b")
        XCTAssertNil(lyrics.index(at: 9.9))
        XCTAssertEqual(lyrics.index(at: 10), 0)
        XCTAssertEqual(lyrics.index(at: 999), 2)
        XCTAssertEqual(lyrics.nextText(after: nil), "a")
        XCTAssertEqual(lyrics.nextText(after: 0), "b")
        XCTAssertEqual(lyrics.nextText(after: 2), "")
        XCTAssertNil(SyncedLyrics(lrc: "").index(at: 5))
    }

    func testACRCloud() throws {
        XCTAssertEqual(ACRCloud.stringToSign(accessKey: "k", timestamp: 7), "POST\n/v1/identify\nk\naudio\n1\n7")
        let ok = #"{"status":{"msg":"Success","code":0,"version":"1.0"},"metadata":{"music":[{"title":"晴天","artists":[{"name":"周杰倫"}],"duration_ms":269000,"play_offset_ms":61500}]}}"#
        XCTAssertEqual(try ACRCloud.parse(Data(ok.utf8)),
                       SongMatch(title: "晴天", artist: "周杰倫", duration: 269, position: 61.5))
        XCTAssertNil(try ACRCloud.parse(Data(#"{"status":{"msg":"No result","code":1001}}"#.utf8)))
        XCTAssertThrowsError(try ACRCloud.parse(Data(#"{"status":{"msg":"Limit","code":3003}}"#.utf8))) {
            XCTAssertEqual(($0 as? ServiceError)?.code, 3003)
        }
    }

    func testAudD() throws {
        let ok = #"{"status":"success","result":{"artist":"A","title":"B","timecode":"01:45"}}"#
        XCTAssertEqual(try AudD.parse(Data(ok.utf8)), SongMatch(title: "B", artist: "A", duration: nil, position: 105))
        XCTAssertNil(try AudD.parse(Data(#"{"status":"success","result":null}"#.utf8)))
        XCTAssertThrowsError(try AudD.parse(Data(#"{"status":"error","error":{"error_code":901,"error_message":"x"}}"#.utf8)))
    }

    func testLRCLib() {
        let url = LRCLib.searchURL(title: "A+B (Live)", artist: "周 & Co")
        XCTAssertEqual(url.query(percentEncoded: true), "track_name=A%2BB&artist_name=%E5%91%A8%20%26%20Co")
        XCTAssertEqual(LRCLib.cleanTitle("(Intro)"), "(Intro)")
        func track(_ d: Double, _ s: String?) -> LRCLibTrack {
            LRCLibTrack(trackName: nil, artistName: nil, duration: d, syncedLyrics: s, plainLyrics: nil)
        }
        let tracks = [track(200, "x"), track(269, nil), track(265, "y")]
        XCTAssertEqual(LRCLib.best(tracks, duration: 269)?.syncedLyrics, "y")
        let mixed = [track(11, "clip"), track(269, "song"), track(270, "song2"), track(268, "song0"), track(2887, "mix")]
        XCTAssertEqual(LRCLib.best(mixed, duration: nil)?.syncedLyrics, "song")
        XCTAssertNil(LRCLib.best(tracks, duration: 400))
    }

    func testUnsyncedFallback() {
        func track(_ d: Double, _ synced: String?, _ plain: String?) -> LRCLibTrack {
            LRCLibTrack(trackName: nil, artistName: nil, duration: d, syncedLyrics: synced, plainLyrics: plain)
        }
        let plain = LRCLib.lyrics(from: [track(100, nil, "一\n\n二\r\n三")], duration: 100)
        XCTAssertEqual(plain?.unsyncedText, "一\n\n二\r\n三")
        XCTAssertEqual(plain?.timed.lines.map(\.text), ["一", "二", "三"])
        XCTAssertEqual(plain?.timed.index(at: 5), nil)
        XCTAssertEqual(plain?.timed.index(at: 99), 2)
        // Synced lyrics that fit always win.
        XCTAssertNil(LRCLib.lyrics(from: [track(100, nil, "x"), track(101, "[00:01.00]y", "y")], duration: 100)?.unsyncedText)
        // A version of another length still supplies its words.
        XCTAssertEqual(LRCLib.lyrics(from: [track(300, "[00:01.00]y", nil)], duration: 100)?.unsyncedText, "y")
        XCTAssertNil(LRCLib.lyrics(from: [track(100, nil, nil)], duration: 100))
        XCTAssertNil(LRCLib.lyrics(from: [], duration: nil))
    }

    func testBufferAndWAV() {
        var buffer = SampleBuffer(sampleRate: 4, seconds: 1)
        buffer.append([1, 2, 3])
        XCTAssertNil(buffer.wav(seconds: 1))
        buffer.append([4, 5])
        let wav = [UInt8](buffer.wav(seconds: 1)!)
        XCTAssertEqual(wav.count, 52)
        XCTAssertEqual(Array(wav[40...]), [8, 0, 0, 0, 2, 0, 3, 0, 4, 0, 5, 0])
    }

    func testSilence() {
        var detector = SilenceDetector(sampleRate: 10, holdSeconds: 2)
        let loud = [Int16](repeating: 5000, count: 10), quiet = [Int16](repeating: 0, count: 10)
        XCTAssertNil(detector.process(loud))
        XCTAssertNil(detector.process(quiet))
        XCTAssertEqual(detector.process(quiet), .wentSilent)
        XCTAssertNil(detector.process(quiet))
        XCTAssertEqual(detector.process(loud), .resumed)
        XCTAssertFalse(detector.isSilent)
    }

    private let t = Date(timeIntervalSince1970: 0)
    private func after(_ s: Double) -> Date { t.addingTimeInterval(s) }

    func testScheduler() {
        var s = RecognitionScheduler(recheckInterval: nil)
        XCTAssertFalse(s.isDue(at: after(9999)))
        s.audioBegan(at: t)
        XCTAssertFalse(s.isDue(at: after(5)))
        XCTAssertTrue(s.isDue(at: after(6)))
        XCTAssertEqual(s.clipLength(at: after(6)), 6)
        s.attempted(at: after(6))
        s.missed(at: after(7))
        XCTAssertTrue(s.isDue(at: after(12)))
        XCTAssertEqual(s.clipLength(at: after(12)), 10)
        s.attempted(at: after(12))
        s.matched(at: after(13), songEnd: after(200), isNewSong: true)
        XCTAssertFalse(s.isDue(at: after(206)))
        XCTAssertTrue(s.isDue(at: after(207)))
        s.recheckInterval = 60
        s.matched(at: after(13), songEnd: after(200), isNewSong: false)
        XCTAssertTrue(s.isDue(at: after(73)))
    }

    func testGapSchedulesEarlyCheckWithCooldown() {
        var s = RecognitionScheduler(recheckInterval: 120)
        s.attempted(at: t)
        s.matched(at: after(1), songEnd: after(300), isNewSong: true)
        s.gapHeard(at: after(5)) // soon after the last request: delayed, not dropped
        XCTAssertFalse(s.isDue(at: after(19)))
        XCTAssertTrue(s.isDue(at: after(20)))
        s.attempted(at: after(20))
        s.matched(at: after(21), songEnd: after(300), isNewSong: true)
        s.gapHeard(at: after(50))
        XCTAssertTrue(s.isDue(at: after(56)))
        s.attempted(at: after(56))
        s.matched(at: after(57), songEnd: after(300), isNewSong: false)
        s.gapHeard(at: after(60)) // cooldown doubled to 40 s
        XCTAssertFalse(s.isDue(at: after(95)))
        XCTAssertTrue(s.isDue(at: after(96)))
    }

    func testChangeDuringRequestIsKept() {
        var s = RecognitionScheduler(recheckInterval: 120)
        s.audioBegan(at: t)
        s.attempted(at: after(6))
        s.audioBegan(at: after(7))
        s.matched(at: after(8), songEnd: after(300), isNewSong: true)
        XCTAssertTrue(s.isDue(at: after(13)))
    }

    /// Feeds 0.1 s chunks with the given amplitudes and returns the chunk indexes where a gap ended.
    private func gaps(_ amplitudes: [Int16]) -> [Int] {
        var detector = GapDetector(sampleRate: 1000)
        return amplitudes.enumerated().compactMap { i, a in
            detector.process([Int16](repeating: a, count: 100)) ? i : nil
        }
    }

    func testGapDetector() {
        let song = [Int16](repeating: 4000, count: 50)
        XCTAssertEqual(gaps(song + [0, 0, 0, 0] + song), [54])
        XCTAssertEqual(gaps(song + [0, 0] + song), [], "a drum break is too short")
        XCTAssertEqual(gaps(song + [2000, 2000, 2000, 2000, 2000] + song), [], "a quieter bar is not a gap")
        XCTAssertEqual(gaps(song + [400, 400, 400, 400] + song), [54], "works above steady noise")
        XCTAssertEqual(gaps(song + [Int16](repeating: 300, count: 200) + song), [250], "pause then resume")
    }

    func testMultipart() {
        var form = MultipartForm(boundary: "b")
        form.add("a", "1")
        form.add("f", filename: "x.wav", data: Data("Z".utf8))
        XCTAssertEqual(String(decoding: form.encoded(), as: UTF8.self),
            "--b\r\nContent-Disposition: form-data; name=\"a\"\r\n\r\n1\r\n--b\r\nContent-Disposition: form-data; name=\"f\"; filename=\"x.wav\"\r\nContent-Type: application/octet-stream\r\n\r\nZ\r\n--b--\r\n")
    }
}
