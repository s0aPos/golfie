import Foundation
import AVFoundation
import Observation

/// Tempo metronome for the putting stroke.
/// One click per beat. A cycle is `backBeats + forwardBeats` beats long and starts with an accented click:
/// start the backswing on an accent, reach the top on beat `backBeats`, and hit the ball on the next accent.
@Observable
final class Metronome {
    var isOn = false { didSet { isOn ? start() : stop() } }
    var bpm: Double = 80 { didSet { bpm = min(max(bpm, 40), 200); if isOn { rebuild() } } }
    var backBeats = 2 { didSet { if isOn { rebuild() } } }
    var forwardBeats = 1 { didSet { if isOn { rebuild() } } }

    var beatSeconds: Double { 60 / bpm }
    var ratioText: String { "\(backBeats):\(forwardBeats)" }

    // All audio-engine work happens on this queue so turning the metronome on never blocks the UI.
    private let audioQueue = DispatchQueue(label: "puttlab.metronome", qos: .userInitiated)
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var attached = false

    func configure(bpm: Double, back: Int, forward: Int) {
        self.bpm = bpm; backBeats = back; forwardBeats = forward
    }

    /// Records the metronome settings on a finished stroke so the result can report tempo in beats.
    func tag(_ m: inout StrokeMetrics) {
        guard isOn else { return }
        m.metronomeBPM = bpm; m.metronomeBack = backBeats; m.metronomeForward = forwardBeats
    }

    private func start() {
        let snap = (bpm, backBeats, forwardBeats)
        audioQueue.async {
            try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            if !self.attached {
                self.engine.attach(self.player)
                self.engine.connect(self.player, to: self.engine.mainMixerNode, format: nil)
                self.attached = true
            }
            self.build(snap.0, snap.1, snap.2)
        }
    }

    private func stop() {
        audioQueue.async { self.player.stop(); self.engine.stop() }
    }

    private func rebuild() {
        let snap = (bpm, backBeats, forwardBeats)
        audioQueue.async { self.build(snap.0, snap.1, snap.2) }
    }

    private func build(_ bpm: Double, _ backBeats: Int, _ forwardBeats: Int) {
        player.stop()
        let format = engine.mainMixerNode.outputFormat(forBus: 0)
        let sr = format.sampleRate > 0 ? format.sampleRate : 44100
        let beatFrames = Int(sr * 60 / bpm)
        let cycleBeats = max(1, backBeats + forwardBeats)
        let total = beatFrames * cycleBeats
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total)) else { return }
        buffer.frameLength = AVAudioFrameCount(total)
        let channels = Int(format.channelCount)
        for ch in 0..<channels { if let p = buffer.floatChannelData?[ch] { for i in 0..<total { p[i] = 0 } } }
        for beat in 0..<cycleBeats {
            let accent = beat == 0
            let freq = accent ? 1500.0 : 900.0
            let amp: Float = accent ? 0.9 : 0.5
            let len = Int(sr * 0.035)
            for i in 0..<len {
                let env = Float(exp(-Double(i) / (sr * 0.008)))
                let sample = amp * env * Float(sin(2 * .pi * freq * Double(i) / sr))
                let idx = beat * beatFrames + i
                for ch in 0..<channels { buffer.floatChannelData?[ch][idx] = sample }
            }
        }
        if !engine.isRunning { try? engine.start() }
        player.scheduleBuffer(buffer, at: nil, options: .loops)
        player.play()
    }
}
