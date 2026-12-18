import Foundation

@main
struct AudioTests {
    static func main() {
        let sampleRate = 48000.0
        func analyze(frequency: Double, amplitude: Double) -> AudioEnergy {
            let analyzer = AudioEnergyAnalyzer()
            var result = AudioEnergy()
            for index in 0..<48000 {
                let sample = Float(sin(Double(index) * 2 * .pi * frequency / sampleRate) * amplitude)
                if let value = analyzer.consume(sample, sampleRate: sampleRate, time: Double(index) / sampleRate) { result = value }
            }
            return result
        }
        let silent = analyze(frequency: 80, amplitude: 0)
        precondition(silent.level == 0 && silent.bass == 0 && silent.treble == 0)
        let bass = analyze(frequency: 100, amplitude: 0.3)
        let treble = analyze(frequency: 5000, amplitude: 0.3)
        precondition(bass.level > 0.4 && treble.level > 0.4)
        precondition(bass.bass > bass.treble * 20)
        precondition(treble.treble > treble.bass * 20)
        let stereo = StereoAudioEnergyAnalyzer()
        var antiPhase = AudioEnergy()
        for index in 0..<48000 {
            let sample = Float(sin(Double(index) * 2 * .pi * 100 / sampleRate) * 0.3)
            if let value = stereo.consume(left: sample, right: -sample, sampleRate: sampleRate, time: Double(index) / sampleRate) { antiPhase = value }
        }
        precondition(antiPhase.level > 0.4 && antiPhase.bass > 0.3)
        print("Audio analysis: silence, RMS, bass, treble, anti-phase stereo passed")
    }
}
