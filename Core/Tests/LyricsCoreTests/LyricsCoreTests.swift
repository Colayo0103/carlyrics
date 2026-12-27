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
            LRCLibTrack(trackName: nil, artistName: nil, duration: d, syncedLyrics: s)
        }
        let tracks = [track(200, "x"), track(269, nil), track(265, "y")]
        XCTAssertEqual(LRCLib.best(tracks, duration: 269)?.syncedLyrics, "y")
        let mixed = [track(11, "clip"), track(269, "song"), track(270, "song2"), track(268, "song0"), track(2887, "mix")]
        XCTAssertEqual(LRCLib.best(mixed, duration: nil)?.syncedLyrics, "song")
        XCTAssertNil(LRCLib.best(tracks, duration: 400))
    }

    func testBufferAndWAV() {
        var buffer = SampleBuffer(sampleRate: 4, seconds: 1)
        buffer.append([1, 2, 3])
        XCTAssertNil(buffer.wav())
        buffer.append([4, 5])
        let wav = [UInt8](buffer.wav()!)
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

    func testScheduler() {
        let t = Date(timeIntervalSince1970: 0)
        func after(_ s: Double) -> Date { t.addingTimeInterval(s) }
        var s = RecognitionScheduler(recheckInterval: nil)
        XCTAssertFalse(s.isDue(at: after(9999)))
        s.audioBegan(at: t)
        XCTAssertFalse(s.isDue(at: after(9)))
        XCTAssertTrue(s.isDue(at: after(10)))
        s.matched(at: after(10), songEnd: after(200))
        XCTAssertFalse(s.isDue(at: after(210)))
        XCTAssertTrue(s.isDue(at: after(211)))
        s.recheckInterval = 60
        s.matched(at: after(10), songEnd: after(200))
        XCTAssertTrue(s.isDue(at: after(70)))
        s.missed(at: t); XCTAssertTrue(s.isDue(at: after(15)))
        s.missed(at: t); XCTAssertFalse(s.isDue(at: after(29)))
    }

    func testMultipart() {
        var form = MultipartForm(boundary: "b")
        form.add("a", "1")
        form.add("f", filename: "x.wav", data: Data("Z".utf8))
        XCTAssertEqual(String(decoding: form.encoded(), as: UTF8.self),
            "--b\r\nContent-Disposition: form-data; name=\"a\"\r\n\r\n1\r\n--b\r\nContent-Disposition: form-data; name=\"f\"; filename=\"x.wav\"\r\nContent-Type: application/octet-stream\r\n\r\nZ\r\n--b--\r\n")
    }
}
