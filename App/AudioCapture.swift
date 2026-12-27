import AVFoundation
import LyricsCore

/// Listens through the microphone while other apps keep playing.
/// The engine runs continuously: iOS does not let a background app restart recording at will.
final class AudioCapture: @unchecked Sendable {
    private static let sampleRate = 8000

    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var buffer = SampleBuffer(sampleRate: sampleRate, seconds: Int(RecognitionScheduler.clipSeconds))
    private var silence = SilenceDetector(sampleRate: sampleRate)
    private var gap = GapDetector(sampleRate: sampleRate)
    private let onSilenceChange: @Sendable (SilenceDetector.Change) -> Void
    private let onGap: @Sendable () -> Void

    init(onSilenceChange: @escaping @Sendable (SilenceDetector.Change) -> Void,
         onGap: @escaping @Sendable () -> Void) {
        self.onSilenceChange = onSilenceChange
        self.onGap = onGap
    }

    func start(useBuiltInMic: Bool) throws {
        let session = AVAudioSession.sharedInstance()
        // No HFP Bluetooth option: it would drop car audio to phone-call quality.
        try session.setCategory(.playAndRecord, mode: .default,
                                options: [.mixWithOthers, .allowBluetoothA2DP, .defaultToSpeaker])
        try session.setActive(true)
        let builtIn = session.availableInputs?.first { $0.portType == .builtInMic }
        try session.setPreferredInput(useBuiltInMic ? builtIn : nil)
        try startEngine()
    }

    /// Also used after a route change or interruption, which stops the engine.
    func startEngine() throws {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        let input = engine.inputNode.outputFormat(forBus: 0)
        guard input.sampleRate > 0, input.channelCount > 0,
              let output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(Self.sampleRate),
                                         channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: input, to: output)
        else { throw CaptureError.noInput }

        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: input) { [weak self] pcm, _ in
            self?.receive(pcm, converter: converter, format: output)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func clip(seconds: TimeInterval) -> Data? {
        lock.withLock { buffer.wav(seconds: seconds) }
    }

    private func receive(_ pcm: AVAudioPCMBuffer, converter: AVAudioConverter, format: AVAudioFormat) {
        let capacity = AVAudioFrameCount(Double(pcm.frameLength) * format.sampleRate / pcm.format.sampleRate) + 32
        guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
        var supplied = false
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if supplied {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return pcm
        }
        guard error == nil, let channel = converted.int16ChannelData?[0] else { return }
        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(converted.frameLength)))
        let (change, gapEnded) = lock.withLock {
            buffer.append(samples)
            return (silence.process(samples), gap.process(samples))
        }
        // A return from full silence already starts a fresh recognition.
        if let change { onSilenceChange(change) } else if gapEnded { onGap() }
    }
}

enum CaptureError: LocalizedError {
    case noInput
    var errorDescription: String? { "目前無法使用麥克風" }
}
