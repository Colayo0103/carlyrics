import CryptoKit
import Foundation
import LyricsCore

struct HTTPError: LocalizedError {
    let status: Int
    var errorDescription: String? { "伺服器回應 HTTP \(status)" }
}

enum Recognizer {
    struct MissingCredentials: LocalizedError {
        var errorDescription: String? { "請先到設定填入辨識服務的金鑰" }
    }

    static func request(wav: Data) throws -> (URLRequest, (Data) throws -> SongMatch?) {
        let defaults = UserDefaults.standard
        func text(_ key: String) -> String {
            (defaults.string(forKey: key) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var form = MultipartForm()
        let url: URL?
        let parse: (Data) throws -> SongMatch?

        switch Provider(rawValue: text(SettingKey.provider)) ?? .acrCloud {
        case .acrCloud:
            let host = text(SettingKey.acrHost), key = text(SettingKey.acrKey), secret = Secret.acrSecret.load()
            guard !host.isEmpty, !key.isEmpty, !secret.isEmpty else { throw MissingCredentials() }
            let timestamp = Int(Date().timeIntervalSince1970)
            let signature = HMAC<Insecure.SHA1>.authenticationCode(
                for: Data(ACRCloud.stringToSign(accessKey: key, timestamp: timestamp).utf8),
                using: SymmetricKey(data: Data(secret.utf8)))
            form.add("access_key", key)
            form.add("sample_bytes", String(wav.count))
            form.add("timestamp", String(timestamp))
            form.add("signature", Data(signature).base64EncodedString())
            form.add("data_type", "audio")
            form.add("signature_version", "1")
            form.add("sample", filename: "sample.wav", data: wav)
            url = URL(string: "https://\(host)\(ACRCloud.path)")
            parse = ACRCloud.parse
        case .audD:
            let token = Secret.audDToken.load()
            guard !token.isEmpty else { throw MissingCredentials() }
            form.add("api_token", token)
            form.add("file", filename: "sample.wav", data: wav)
            url = URL(string: "https://api.audd.io/")
            parse = AudD.parse
        }

        guard let url else { throw MissingCredentials() }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.encoded()
        return (request, parse)
    }
}

enum Network {
    static func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw HTTPError(status: status) }
        return data
    }

    static func lyrics(for song: SongMatch) async throws -> SyncedLyrics? {
        var request = URLRequest(url: LRCLib.searchURL(title: song.title, artist: song.artist), timeoutInterval: 15)
        request.setValue("CarLyrics/0.1", forHTTPHeaderField: "User-Agent")
        let tracks = try JSONDecoder().decode([LRCLibTrack].self, from: await data(for: request))
        return LRCLib.best(tracks, duration: song.duration)?.syncedLyrics.map(SyncedLyrics.init(lrc:))
    }
}
