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

    /// The buffer as a WAV file, or nil until it is full.
    public func wav() -> Data? {
        guard samples.count == capacity else { return nil }
        return Self.wav(samples, sampleRate: sampleRate)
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
