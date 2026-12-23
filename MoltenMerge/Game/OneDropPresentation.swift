// Add to the existing iOS target. No changes to the locked game backdrop,
// art catalogue, orb textures, or main HUD layout are required.
import SwiftUI
import UIKit
import AVFoundation
import SpriteKit

/// Use the same enabled predicate as the production SoundManager. This bank
/// deliberately does NOT manage AVAudioSession, preferences, or background audio.
final class OneDropAudioBank {
    private var players: [String: [AVAudioPlayer]] = [:]
    private let isEnabled: () -> Bool

    init(bundle: Bundle = .main, isEnabled: @escaping () -> Bool) {
        self.isEnabled = isEnabled
        for key in ["latch", "fall", "seat", "fuse", "chain"] {
            guard let url = bundle.url(forResource: "od-" + key, withExtension: "wav") else { continue }
            players[key] = (0..<3).compactMap { _ in
                guard let p = try? AVAudioPlayer(contentsOf: url) else { return nil }
                p.prepareToPlay()
                return p
            }
        }
    }

    var allSamplesLoaded: Bool {
        ["latch", "fall", "seat", "fuse", "chain"].allSatisfy {
            players[$0]?.count == 3
        }
    }

    func play(_ event: MergeScene.OneDropEvent, tier: BlobTier?) {
        guard isEnabled() else { stopAll(); return }
        let key: String
        switch event {
        case .tap: key = "latch"
        case .fall: key = "fall"
        case .seat: key = "seat"
        case .fuse: key = "fuse"
        case .chain: key = "chain"
        default: return
        }
        guard let pool = players[key], let p = pool.first(where: { !$0.isPlaying }) ?? pool.first else { return }
        p.currentTime = 0
        p.play()
    }

    func stopAll() {
        for p in players.values.flatMap({ $0 }) {
            p.stop()
            p.currentTime = 0
            p.prepareToPlay()
        }
    }
}

// REMOVED (plates/busy audit, Dec 17 2026): OneDropForgePlateStyle.
// Its only user was the DEBUG trial Replay, which it dressed in the
// painted tool_swap plate (Swap's identity on a generic action)
// with minHeight: 48 and no width/height constraint — in the green
// CI capture the resizable plate stretched into a gigantic vertical
// plate covering the right half of the screen. The style also
// carried a gradient-drawn fake bronze plate as its no-art
// fallback, which Kit 01 rules forbid outright. Kit 01 has NO
// neutral/generic plate (every painted plate is identity-bearing:
// tool_*, hud_score/best/next/pause/gear/rush/chain), so the DEBUG
// Replay is now a plainly-labelled, fixed-frame debug control and
// the dedicated painted slot is specced in DesignKit/ONE-DROP.md.

// NOTE (integration): the ZIP also carried OneDropTrialModel /
// OneDropTrialControls — a second, standalone trial scene. They
// were REMOVED so exactly one trial implementation exists: the
// branch's DEBUG --show-one-drop staging + overlay, which drives
// this file's audio bank through the ZIP
// scene machinery. See DesignKit/ONE-DROP.md.
