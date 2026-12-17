import AVFoundation
import Foundation

/// Molten Merge sound effects synthesized at runtime as PCM WAV data.
/// No audio assets, no downloads, works fully offline. Merge pitch rises
/// with the tier so bigger merges sound bigger.
final class SoundManager {
    static let shared = SoundManager()

    enum Effect {
        case click
        /// Busy-tool reject tick (audit2 follow-up): ONE muted
        /// metallic tick for an intentional tap on a busy plate.
        /// Never a success cue, never paired with a haptic.
        case busyTick
        case drop
        case merge(tier: Int, chainStep: Int = 1)
        /// One Drop seat cue (ChatGPT pass 1): low soft thud ~155 Hz,
        /// -10 dB (~0.32 amplitude). Played ONLY on a falling orb's
        /// first contact when that contact does not merge — fuse
        /// (.merge) wins the same event, never both.
        case seat(pitch: Double = 1.0)
        case combo
        case gameOver
        case resume
        /// Package H (review A3-16): a Prism is created — the shimmer
        /// arpeggio path, implemented but never called until now.
        case prism
        /// Package H (review A3-16): a Supernova — descending-then-
        /// rising sweep.
        case supernova
    }

    var enabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: MergeGame.soundEnabledKey) == nil {
                return true // default on for first launch
            }
            return UserDefaults.standard.bool(forKey: MergeGame.soundEnabledKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: MergeGame.soundEnabledKey) }
    }

    // MARK: - Test hooks (acceptance; written on every play() call,
    // before the enabled guard, so the suite can assert cue order and
    // chain steps deterministically even with sound toggled off).
    private(set) var lastMergeChainStep = 0
    private(set) var lastMergePitchMultiplier = 1.0
    private(set) var lastPlayedEffectName = ""
    private(set) var seatPlayCount = 0
    private(set) var mergePlayCount = 0
    /// Every requested effect (plates/busy audit): acceptance
    /// proves a rejected tool input played no click/cue.
    private(set) var playRequestCount = 0
    private(set) var busyTickPlayCount = 0

    func resetTestHooks() {
        lastMergeChainStep = 0
        lastMergePitchMultiplier = 1.0
        lastPlayedEffectName = ""
        seatPlayCount = 0
        mergePlayCount = 0
    }

    /// Chain-step pitch lift (One Drop): chain 1 = x1.0, chain 2 =
    /// x1.12, ... capped x1.48 at chain 5+. The chain cue's extra
    /// brightness comes from this base shift plus harmonics, not
    /// raw loudness (ChatGPT pass 1 audio table).
    static func chainPitchMultiplier(chainStep: Int) -> Double {
        1.0 + 0.12 * Double(min(max(chainStep - 1, 0), 4))
    }

    private var players: [AVAudioPlayer] = []
    private let maxPlayers = 6
    private let sampleRate: Double = 44100

    private init() {}

    func play(_ effect: Effect) {
        // Test hooks first: a cue that was requested is recorded
        // even when the toggle mutes actual playback.
        playRequestCount += 1
        switch effect {
        case .merge(_, let step):
            lastPlayedEffectName = "merge"
            lastMergeChainStep = step
            lastMergePitchMultiplier = Self.chainPitchMultiplier(chainStep: step)
            mergePlayCount += 1
        case .seat:
            lastPlayedEffectName = "seat"
            seatPlayCount += 1
        case .click: lastPlayedEffectName = "click"
        case .busyTick:
            lastPlayedEffectName = "busyTick"
            busyTickPlayCount += 1
        case .drop: lastPlayedEffectName = "drop"
        case .combo: lastPlayedEffectName = "combo"
        case .prism: lastPlayedEffectName = "prism"
        case .supernova: lastPlayedEffectName = "supernova"
        case .gameOver: lastPlayedEffectName = "gameOver"
        case .resume: lastPlayedEffectName = "resume"
        }
        guard enabled else { return }
        let data: Data
        switch effect {
        case .click:
            // Latch/click: -12 dB (~0.25 amplitude, pass-1 table).
            data = Self.wav(samples: tone(freq: 880, dur: 0.06, amplitude: 0.25))
        case .busyTick:
            // Muted metal: two inharmonic partials, 45ms, well
            // under the click's level — a dull "tock", not a chime.
            var samples = tone(freq: 1900, dur: 0.045, amplitude: 0.10)
            let partial = tone(freq: 2630, dur: 0.045, amplitude: 0.05)
            for i in samples.indices { samples[i] += partial[i] }
            data = Self.wav(samples: samples)
        case .drop:
            // Soft glassy "plip" falling in pitch. Fall cue at
            // -20 dB (~0.10 amplitude, pass-1 table).
            data = Self.wav(samples: tone(freq: 320, dur: 0.09, slideTo: 170, amplitude: 0.10))
        case .seat(let pitch):
            // Seat thud: ~155 Hz, -10 dB (~0.32 amplitude).
            data = Self.wav(samples: tone(freq: 155 * pitch, dur: 0.08, slideTo: 118 * pitch, amplitude: 0.32))
        case .merge(let tier, let chainStep):
            // Pop that rises with the tier: sparks blip, prisms sing.
            // Fuse at -6 dB (~0.50 amplitude). Chain steps lift the
            // base by chainPitchMultiplier and add octave + fifth
            // partials at lower amplitude — brighter, not louder.
            let mult = Self.chainPitchMultiplier(chainStep: chainStep)
            let base = (440.0 + Double(max(0, min(tier, 5))) * 110.0) * mult
            var samples = tone(freq: base, dur: 0.14, slideTo: base * 1.7, amplitude: 0.5)
            if chainStep >= 2 {
                let octave = tone(freq: base * 2.0, dur: 0.14, slideTo: base * 3.4, amplitude: 0.18)
                let fifth = tone(freq: base * 1.5, dur: 0.14, slideTo: base * 2.55, amplitude: 0.12)
                for i in samples.indices {
                    samples[i] += octave[i] + fifth[i]
                }
            }
            data = Self.wav(samples: samples)
        case .combo:
            data = Self.wav(samples: arpeggio(notes: [659.25, 830.61, 987.77], noteDur: 0.10))
        case .prism:
            // Bright five-note shimmer run — the arpeggio(shimmer:)
            // path, implemented but never called until Package H.
            data = Self.wav(samples: arpeggio(notes: [523.25, 659.25, 783.99, 1046.50, 1318.51], noteDur: 0.08, shimmer: true))
        case .supernova:
            // Descending-then-rising sweep: down into the forge, then
            // up past the top of the scale.
            data = Self.wav(samples: tone(freq: 880, dur: 0.18, slideTo: 220) + tone(freq: 220, dur: 0.22, slideTo: 1760))
        case .gameOver:
            data = Self.wav(samples: tone(freq: 330, dur: 0.50, slideTo: 110))
        case .resume:
            data = Self.wav(samples: arpeggio(notes: [523.25, 659.25, 783.99], noteDur: 0.12))
        }
        guard let player = try? AVAudioPlayer(data: data) else { return }
        player.prepareToPlay()
        player.play()
        players.append(player)
        // Retire the oldest players past the cap, but release them on a
        // delay, never immediately: AVAudioPlayer schedules a
        // finishedPlaying: perform on the main run loop when a sound ends,
        // and deallocating the player while that perform is still queued
        // crashes (objc_msgSend to the freed player). The old eager
        // `filter { $0.isPlaying }` did exactly that — the acceptance
        // suite calls play() many times while the run loop is blocked, so
        // finished players were freed with their performs still pending,
        // and the run loop crashed firing them (two deterministic CI
        // crashes, both finishedPlaying: to a freed player). Holding
        // retired players 1s covers the perform, which fires on the next
        // run-loop pass after the sound ends.
        let overflow = players.count - maxPlayers
        if overflow > 0 {
            let retired = Array(players.prefix(overflow))
            players.removeFirst(overflow)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { _ = retired }
        }
    }

    // MARK: - Synthesis

    /// Sine tone with fast attack and exponential decay.
    /// `amplitude` defaults to 0.5 (the historical level) so
    /// existing calls are unchanged; pass-1 gains pass it explicitly.
    private func tone(freq: Double, dur: Double, slideTo: Double? = nil, amplitude: Double = 0.5) -> [Float] {
        let n = Int(dur * sampleRate)
        var out = [Float](repeating: 0, count: n)
        var phase = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let f = slideTo.map { freq + ($0 - freq) * (t / dur) } ?? freq
            phase += 2.0 * .pi * f / sampleRate
            let env = exp(-4.0 * t / dur) * min(1.0, t / 0.008)
            out[i] = Float(sin(phase) * env * amplitude)
        }
        return out
    }

    /// Ascending note run with slight overlap between notes.
    private func arpeggio(notes: [Double], noteDur: Double, shimmer: Bool = false) -> [Float] {
        var out: [Float] = []
        let overlap = Int(noteDur * sampleRate * 0.25)
        for f in notes {
            var note = tone(freq: f, dur: noteDur * 1.6)
            if shimmer {
                let octave = tone(freq: f * 2.0, dur: noteDur * 1.6)
                for j in 0..<min(note.count, octave.count) {
                    note[j] += octave[j] * 0.25
                }
            }
            if out.isEmpty {
                out = note
            } else {
                for j in 0..<overlap {
                    out[out.count - overlap + j] += note[j] * 0.6
                }
                out += note[overlap...]
            }
        }
        return out
    }

    private static func wav(samples: [Float], sampleRate: Int = 44100) -> Data {
        var data = Data()
        func u16(_ v: Int) {
            data.append(UInt8(v & 0xFF))
            data.append(UInt8((v >> 8) & 0xFF))
        }
        func u32(_ v: Int) {
            u16(v & 0xFFFF)
            u16((v >> 16) & 0xFFFF)
        }
        data.append(contentsOf: "RIFF".utf8); u32(36 + samples.count * 2)
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8); u32(16)
        u16(1); u16(1); u32(sampleRate); u32(sampleRate * 2); u16(2); u16(16)
        data.append(contentsOf: "data".utf8); u32(samples.count * 2)
        for s in samples {
            let v = Int(max(-1.0, min(1.0, s)) * 32767.0)
            u16(v & 0xFFFF)
        }
        return data
    }
}
