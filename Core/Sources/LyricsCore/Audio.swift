import Foundation

/// Keeps the most recent seconds of mono 16-bit audio.
public struct SampleBuffer {
    public let sampleRate: Int
    private let capacity: Int
    private var samples: [Int16] = []

    public init(sampleRate: Int, seconds: Int) {
        self.sampleRate = sampleRate
        capacity = sampleRate * seconds
    }

    public mutating func append(_ new: [Int16]) {
        samples += new
        if samples.count > capacity { samples.removeFirst(samples.count - capacity) }
    }

    /// The latest `seconds` of audio as a WAV file, or nil until that much was heard.
    public func wav(seconds: TimeInterval) -> Data? {
        let count = min(capacity, Int(seconds * Double(sampleRate)))
        guard count > 0, samples.count >= count else { return nil }
        return Self.wav(Array(samples.suffix(count)), sampleRate: sampleRate)
    }

    static func wav(_ samples: [Int16], sampleRate: Int) -> Data {
        var data = Data()
        func put<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let byteCount = UInt32(samples.count * 2)
        data += Data("RIFF".utf8); put(byteCount + 36); data += Data("WAVEfmt ".utf8)
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(sampleRate)); put(UInt32(sampleRate * 2)); put(UInt16(2)); put(UInt16(16))
        data += Data("data".utf8); put(byteCount)
        samples.forEach { put($0) }
        return data
    }
}

/// Reports when music stops and starts again, from audio loudness.
public struct SilenceDetector {
    public enum Change: Equatable, Sendable { case wentSilent, resumed }

    private let threshold: Double
    private let holdSamples: Int
    private var quietSamples = 0
    public private(set) var isSilent = false

    public init(sampleRate: Int, holdSeconds: Double = 2.5, thresholdDB: Double = -50) {
        threshold = 32768 * pow(10, thresholdDB / 20)
        holdSamples = Int(Double(sampleRate) * holdSeconds)
    }

    public mutating func process(_ samples: [Int16]) -> Change? {
        guard !samples.isEmpty else { return nil }
        let power = samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count)
        if power.squareRoot() >= threshold {
            quietSamples = 0
            defer { isSilent = false }
            return isSilent ? .resumed : nil
        }
        quietSamples += samples.count
        guard !isSilent, quietSamples >= holdSamples else { return nil }
        isSilent = true
        return .wentSilent
    }
}

/// Notices the short drop in loudness that usually separates two songs.
/// It compares with the recent level, so it can work over steady road noise.
public struct GapDetector {
    private let sampleRate: Double
    private let minimumGap: Double
    private var reference: Double?
    private var quietSeconds = 0.0
    private var inGap = false

    public init(sampleRate: Int, minimumGap: Double = 0.3) {
        self.sampleRate = Double(sampleRate)
        self.minimumGap = minimumGap
    }

    /// Returns true when sound returns after a gap.
    public mutating func process(_ samples: [Int16]) -> Bool {
        guard !samples.isEmpty else { return false }
        let power = samples.reduce(1.0) { $0 + Double($1) * Double($1) } / Double(samples.count)
        let seconds = Double(samples.count) / sampleRate
        guard let level = reference else {
            reference = power
            return false
        }
        // Enter 15 dB below the recent level, leave 8 dB below it.
        inGap = power < level * pow(10, inGap ? -0.8 : -1.5)
        // Adapt slowly inside a gap, so a pause is remembered but a lower volume is accepted in time.
        reference = level + (power - level) * min(1, seconds / (inGap ? 30 : 5))
        if inGap {
            quietSeconds += seconds
            return false
        }
        defer { quietSeconds = 0 }
        return quietSeconds >= minimumGap
    }
}
