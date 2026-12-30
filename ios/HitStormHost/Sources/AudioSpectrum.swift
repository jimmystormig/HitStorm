import Accelerate
import AVFoundation
import MediaToolbox

/// Listens to a song while it plays and measures how loud each frequency band is, for the visualizer.
///
/// The player hands over the sound a little ahead of time, so every measurement is stored with its position
/// in the song and looked up when that position is heard.
final class AudioSpectrum: @unchecked Sendable {
    static let bandCount = 48
    private static let size = 2048
    private static let hop = 1024
    private static let maxFrames = 1500 // about 35 s

    private struct Frame {
        let time: Double
        let levels: [Float]
    }

    private let lock = NSLock()
    private var frames: [Frame] = []

    // Only used by the audio thread.
    private var format = AudioStreamBasicDescription()
    private var pending: [Float] = []
    private var pendingStart = 0.0
    private var loudest: Float = -20
    private let fft = vDSP.FFT(log2n: 11, radix: .radix2, ofType: DSPSplitComplex.self)
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)

    /// The level of each band from low to high, 0 to 1, or `nil` if that part of the song hasn't been measured.
    func levels(at time: Double) -> [Float]? {
        lock.withLock {
            guard let frame = frames.last(where: { $0.time <= time }), time - frame.time < 0.3 else { return nil }
            return frame.levels
        }
    }

    // MARK: - Listening

    @MainActor func attach(to item: AVPlayerItem) async {
        guard let track = try? await item.asset.loadTracks(withMediaType: .audio).first else { return }
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(self).toOpaque(),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: { tap in
                Unmanaged<AudioSpectrum>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in AudioSpectrum.of(tap).format = format.pointee },
            unprepare: nil,
            process: { tap, count, _, buffers, countOut, flagsOut in
                var range = CMTimeRange.invalid
                guard MTAudioProcessingTapGetSourceAudio(tap, count, buffers, flagsOut, &range, countOut) == noErr,
                      range.start.isNumeric else { return }
                AudioSpectrum.of(tap).add(buffers, count: countOut.pointee, at: range.start.seconds)
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                         kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr else {
            Unmanaged.passUnretained(self).release()
            return
        }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        item.audioMix = mix
    }

    private static func of(_ tap: MTAudioProcessingTap) -> AudioSpectrum {
        Unmanaged<AudioSpectrum>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    }

    private func add(_ list: UnsafeMutablePointer<AudioBufferList>, count: Int, at time: Double) {
        let rate = format.mSampleRate
        guard rate > 0, format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32,
              let buffer = UnsafeMutableAudioBufferListPointer(list).first,
              let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { return }
        if abs(pendingStart + Double(pending.count) / rate - time) > 0.05 { pending.removeAll(keepingCapacity: true) }
        if pending.isEmpty { pendingStart = time }
        // The first channel is enough to look at.
        let step = Int(buffer.mNumberChannels)
        for index in 0..<count { pending.append(samples[index * step]) }

        while pending.count >= Self.size {
            let levels = measure(Array(pending[0..<Self.size]), rate: Float(rate))
            let frame = Frame(time: pendingStart + Double(Self.size / 2) / rate, levels: levels)
            lock.withLock {
                // After a jump backwards the old measurements would be out of order.
                if let last = frames.last, last.time > frame.time { frames.removeAll() }
                frames.append(frame)
                if frames.count > Self.maxFrames { frames.removeFirst(frames.count - Self.maxFrames) }
            }
            pending.removeFirst(Self.hop)
            pendingStart += Double(Self.hop) / rate
        }
    }

    // MARK: - Measuring

    private func measure(_ samples: [Float], rate: Float) -> [Float] {
        let half = Self.size / 2
        let windowed = vDSP.multiply(samples, window)
        var real = [Float](repeating: 0, count: half), imaginary = real, power = real
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                windowed.withUnsafeBytes {
                    vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half))
                }
                fft?.forward(input: split, output: &split)
                vDSP.squareMagnitudes(split, result: &power)
            }
        }

        let binWidth = rate / Float(Self.size)
        let decibels = (0..<Self.bandCount).map { band -> Float in
            // Evenly spaced to the ear, from 45 Hz to 14 kHz.
            func edge(_ band: Int) -> Float { 45 * pow(14_000 / 45, Float(band) / Float(Self.bandCount)) / binWidth }
            let low = edge(band), high = min(edge(band + 1), Float(half - 2))
            var value: Float
            if high - low < 1 {
                let middle = (low + high) / 2, bin = Int(middle), part = middle - Float(bin)
                value = power[bin] * (1 - part) + power[bin + 1] * part
            } else {
                value = power[Int(low)...Int(high)].max() ?? 0
            }
            // Music gets quieter towards the treble, so lift it to use the whole range.
            value = 10 * log10(value + 1e-9) + 3 * log2(max(low * binWidth, 45) / 45)
            return value
        }
        // Follows the loudness of the song, so that quiet and loud songs look equally lively.
        loudest = max(decibels.max() ?? loudest, loudest - 0.03, -20)
        return decibels.map { min(max(($0 - loudest + 38) / 38, 0), 1) }
    }
}
