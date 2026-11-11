import Foundation
import AppKit
import AVFoundation

/// Bağlanma/kopma sesi. "Cove": sentezlenmiş iki notalı kısa tını; aksi halde NSSound(named:).
@MainActor
final class ChimePlayer {
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var format: AVAudioFormat?
    private var buffers: [Bool: AVAudioPCMBuffer] = [:]
    private var stopWork: DispatchWorkItem?
    private static let sampleRate: Double = 44_100
    private static let volume: Float = 0.25

    func play(soundName: String, connected: Bool) {
        if soundName == "Cove" {
            playChime(rising: connected)
        } else if let sound = NSSound(named: NSSound.Name(soundName)) {
            sound.stop()
            sound.play()
        }
    }

    private func playChime(rising: Bool) {
        if engine == nil { setUp() }
        guard let engine, let player, let buffer = buffer(rising: rising) else { return }
        stopWork?.cancel()
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        player.stop()
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
        // Ses bitince motoru durdur (boşta CPU/güç harcamasın)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.player?.stop()
                self?.engine?.pause()
            }
        }
        stopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func setUp() {
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1) else { return }
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: fmt)
        player.volume = Self.volume
        self.engine = engine; self.player = player; self.format = fmt
    }

    private func buffer(rising: Bool) -> AVAudioPCMBuffer? {
        if let b = buffers[rising] { return b }
        guard let format else { return nil }
        // E5 → A5 (yükselen) / A5 → E5 (alçalan); toplam ~0.18 s + kısa sönüm kuyruğu
        let notes: [Double] = rising ? [659.25, 880.0] : [880.0, 659.25]
        let noteDur = 0.09, tail = 0.12
        let total = noteDur * Double(notes.count) + tail
        let frames = AVAudioFrameCount(total * Self.sampleRate)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let ch = buf.floatChannelData?[0] else { return nil }
        buf.frameLength = frames
        let sr = Self.sampleRate
        for i in 0..<Int(frames) {
            let t = Double(i) / sr
            var s = 0.0
            for (n, f) in notes.enumerated() {
                let start = Double(n) * noteDur
                let lt = t - start
                guard lt >= 0 else { continue }
                // Yumuşak zarf: 6 ms atak, üstel sönüm
                let attack = min(1, lt / 0.006)
                let decay = exp(-lt * 14)
                let env = attack * decay
                guard env > 0.0005 else { continue }
                // Temel + hafif üst harmonik (zil benzeri)
                s += env * (sin(2 * .pi * f * lt) + 0.25 * sin(2 * .pi * f * 2 * lt))
            }
            ch[i] = Float(s * 0.5)
        }
        // Sondaki tıklamayı önlemek için son 10 ms'yi sıfıra indir
        let fade = Int(0.01 * sr)
        for k in 0..<min(fade, Int(frames)) {
            let idx = Int(frames) - 1 - k
            ch[idx] *= Float(k) / Float(fade)
        }
        buffers[rising] = buf
        return buf
    }
}
