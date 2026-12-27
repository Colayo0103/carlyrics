import Foundation

public struct SongMatch: Equatable, Sendable {
    public let title: String
    public let artist: String
    public let duration: TimeInterval?
    /// Position in the song reported by the service.
    public let position: TimeInterval

    public init(title: String, artist: String, duration: TimeInterval?, position: TimeInterval) {
        self.title = title
        self.artist = artist
        self.duration = duration
        self.position = position
    }

    public func isSameSong(as other: SongMatch) -> Bool {
        title == other.title && artist == other.artist
    }
}

public struct ServiceError: Error, Equatable, LocalizedError {
    public let code: Int
    public let message: String

    public init(code: Int, message: String) {
        self.code = code
        self.message = message
    }

    public var errorDescription: String? { "\(message)（代碼 \(code)）" }
}

/// Request signing input and response parsing for ACRCloud's /v1/identify.
public enum ACRCloud {
    public static let path = "/v1/identify"

    public static func stringToSign(accessKey: String, timestamp: Int) -> String {
        ["POST", path, accessKey, "audio", "1", String(timestamp)].joined(separator: "\n")
    }

    /// Returns nil when the service answered but recognised nothing.
    public static func parse(_ data: Data) throws -> SongMatch? {
        struct Response: Decodable {
            struct Status: Decodable { let code: Int; let msg: String }
            struct Artist: Decodable { let name: String }
            struct Music: Decodable {
                let title: String
                let artists: [Artist]?
                let duration_ms: Double?
                let play_offset_ms: Double?
            }
            struct Metadata: Decodable { let music: [Music]? }
            let status: Status
            let metadata: Metadata?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        if response.status.code == 1001 { return nil }
        guard response.status.code == 0 else {
            throw ServiceError(code: response.status.code, message: response.status.msg)
        }
        guard let music = response.metadata?.music?.first, let offset = music.play_offset_ms else { return nil }
        return SongMatch(
            title: music.title,
            artist: music.artists?.first?.name ?? "",
            duration: music.duration_ms.flatMap { $0 > 0 ? $0 / 1000 : nil },
            position: offset / 1000
        )
    }
}

/// Response parsing for AudD's standard endpoint.
public enum AudD {
    /// Returns nil when the service answered but recognised nothing.
    public static func parse(_ data: Data) throws -> SongMatch? {
        struct Response: Decodable {
            struct Failure: Decodable { let error_code: Int; let error_message: String }
            struct Song: Decodable { let title: String?; let artist: String?; let timecode: String? }
            let status: String
            let error: Failure?
            let result: Song?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        if let error = response.error {
            throw ServiceError(code: error.error_code, message: error.error_message)
        }
        guard response.status == "success" else {
            throw ServiceError(code: -1, message: "AudD 回應異常：\(response.status)")
        }
        guard let song = response.result, let title = song.title,
              let timecode = song.timecode, let position = seconds(timecode)
        else { return nil }
        return SongMatch(title: title, artist: song.artist ?? "", duration: nil, position: position)
    }

    static func seconds(_ timecode: String) -> TimeInterval? {
        let parts = timecode.split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, !parts.contains(nil) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }
}

public struct MultipartForm {
    public let boundary: String
    private var body = Data()

    public init(boundary: String = "carlyrics-\(UUID().uuidString)") {
        self.boundary = boundary
    }

    public var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    public mutating func add(_ name: String, _ value: String) {
        body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8)
    }

    public mutating func add(_ name: String, filename: String, data: Data) {
        body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8)
        body += data
        body += Data("\r\n".utf8)
    }

    public func encoded() -> Data { body + Data("--\(boundary)--\r\n".utf8) }
}
