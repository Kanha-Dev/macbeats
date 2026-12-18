import Foundation
import Accelerate

struct AudioEnergy: Sendable {
    var level: Double = 0
    var bass: Double = 0
    var treble: Double = 0
    var beat: Double = 0
    var timestamp: Double = 0
}

/// Analyze channels separately: out-of-phase stereo must still drive the light.
final class StereoAudioEnergyAnalyzer {
    private let left = AudioEnergyAnalyzer()
    private let right = AudioEnergyAnalyzer()
    func consume(left a: Float, right b: Float, sampleRate: Double, time: Double) -> AudioEnergy? {
        let l = left.consume(a, sampleRate: sampleRate, time: time)
        let r = right.consume(b, sampleRate: sampleRate, time: time)
        guard let l, let r else { return nil }
        func power(_ a: Double, _ b: Double) -> Double { sqrt((a * a + b * b) / 2) }
        return AudioEnergy(level: power(l.level, r.level), bass: power(l.bass, r.bass),
                           treble: power(l.treble, r.treble), beat: max(l.beat, r.beat), timestamp: time)
    }
}

/// A local, bounded analysis window. No audio samples leave this object or are saved.
final class AudioEnergyAnalyzer {
    private let size = 1024
    private var samples = [Float](repeating: 0, count: 1024)
    private var cursor = 0
    private var real = [Float](repeating: 0, count: 512)
    private var imaginary = [Float](repeating: 0, count: 512)
    private var magnitudes = [Float](repeating: 0, count: 512)
    private var window = [Float](repeating: 0, count: 1024)
    private let fft: FFTSetup
    private var previousBass = 0.0
    private var averageBass = 0.01
    private var lastBeat = -1.0
    private var smoothed = AudioEnergy()

    init() {
        fft = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2))!
        vDSP_hann_window(&window, 1024, Int32(vDSP_HANN_NORM))
    }
    deinit { vDSP_destroy_fftsetup(fft) }

    func consume(_ sample: Float, sampleRate: Double, time: Double) -> AudioEnergy? {
        samples[cursor] = sample.isFinite ? min(1, max(-1, sample)) : 0
        cursor += 1
        guard cursor == size else { return nil }
        cursor = 0
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(size))
        vDSP_vmul(samples, 1, window, 1, &samples, 1, vDSP_Length(size))
        real.withUnsafeMutableBufferPointer { r in
            imaginary.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                samples.withUnsafeBytes { bytes in
                    vDSP_ctoz(bytes.baseAddress!.assumingMemoryBound(to: DSPComplex.self), 2, &split, 1, vDSP_Length(size / 2))
                }
                vDSP_fft_zrip(fft, &split, 1, 10, FFTDirection(FFT_FORWARD))
                // DC and Nyquist share element zero in the packed real FFT.
                split.realp[0] = 0; split.imagp[0] = 0
                vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(size / 2))
            }
        }
        let rate = max(8000, sampleRate)
        func band(_ low: Double, _ high: Double) -> Double {
            let first = max(1, Int(low * Double(size) / rate))
            let last = min(size / 2 - 1, Int(high * Double(size) / rate))
            guard first <= last else { return 0 }
            let power = magnitudes[first...last].reduce(0.0) { $0 + Double($1) }
            return min(1, sqrt(power) / Double(size) * 2.5)
        }
        let bass = band(35, 240), treble = band(2200, 10000)
        averageBass += (bass - averageBass) * 0.025
        let onset = bass > max(0.035, averageBass * 1.45) && bass > previousBass * 1.12 && time - lastBeat > 0.18
        if onset { lastBeat = time }
        previousBass = bass
        let target = min(1, pow(Double(rms) * 2, 0.7))
        smoothed.level += (target - smoothed.level) * (target > smoothed.level ? 0.65 : 0.12)
        smoothed.bass += (bass - smoothed.bass) * 0.4
        smoothed.treble += (treble - smoothed.treble) * 0.3
        smoothed.beat = onset ? 1 : smoothed.beat * 0.83
        smoothed.timestamp = time
        return smoothed
    }
}
