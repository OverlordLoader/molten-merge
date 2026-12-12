import Foundation
import SwiftUI

// MARK: - EXCEED 1: Supernova Forge Event + Reforge the Prism
//
// The Supernova (two Prisms annihilating) is the signature moment. It was
// score-only (flat +2500, Codex discovery, a Bomb). Now it is systemic:
// the first Supernova of a run "fires" the Forge for the REST of that run
// (merge points x2, hotter jar — see MergeScene.forgeHeat), the first
// Supernova of the day pays bonus Embers, and every Supernova is recorded
// in the Codex with a unique glass-shard pattern derived from its seed.
//
// Reforge the Prism is the repeatable Embers sink (Decisions #5): once the
// Forge is fully restored, the Forge sheet offers Reforge — spend Embers
// (1000, doubling each time) to forge a permanent Masterwork shard, and
// the NEXT Supernova carries a unique Masterwork pattern. NO progress
// reset: rank, XP, pieces, and Codex are untouched. Cosmetic-only, like
// the rest of the Package E sink (rotating seasonal stock and Showroom
// polish are separate EXCEED pieces, not built here).

/// One recorded Supernova: the run it happened in is gone, the record is
/// permanent. The pattern seed is deterministic from (index, day), so the
/// same record always draws the same shards.
struct SupernovaRecord: Codable, Identifiable, Equatable {
    var id: String
    /// Lifetime Supernova number, 1-based. Drives the pattern seed.
    var index: Int
    /// UTC date key ("yyyy-MM-dd") of the day it happened.
    var dateKey: String
    /// Deterministic shard-pattern seed for this record.
    var patternSeed: UInt64
    /// True when this Supernova was a Masterwork one (a Reforge was
    /// pending when it fired). Masterwork records draw gold shards.
    var masterwork: Bool

    init(id: String = UUID().uuidString, index: Int, dateKey: String, patternSeed: UInt64, masterwork: Bool) {
        self.id = id
        self.index = index
        self.dateKey = dateKey
        self.patternSeed = patternSeed
        self.masterwork = masterwork
    }
}

/// One permanent Masterwork shard, forged by a Reforge. Visible as a
/// collection in the Forge sheet; never spent, never reset.
struct MasterworkShard: Codable, Identifiable, Equatable {
    var id: String
    /// Reforge number, 1-based ("Masterwork I", "Masterwork II", ...).
    var index: Int
    /// UTC date key of the day it was forged.
    var dateKey: String
    /// Deterministic shard-pattern seed for this shard.
    var patternSeed: UInt64

    init(id: String = UUID().uuidString, index: Int, dateKey: String, patternSeed: UInt64) {
        self.id = id
        self.index = index
        self.dateKey = dateKey
        self.patternSeed = patternSeed
    }

    /// "Masterwork I" / "Masterwork II" / ...; plain numbers past X.
    var displayName: String {
        let numerals = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
        if index >= 1 && index <= numerals.count { return "Masterwork \(numerals[index - 1])" }
        return "Masterwork \(index)"
    }
}

/// Reforge pricing + the first-of-day Supernova bonus. Pure values, so the
/// acceptance suite can pin them without a view model.
enum Reforge {
    /// First Reforge costs 1,000 Embers.
    static let baseCost = 1000
    /// Embers paid for the first Supernova of the day — the same scale as
    /// the 10,000-point score milestone (25 Embers).
    static let firstSupernovaOfDayBonus = 25

    /// Cost of the NEXT Reforge when `count` have already been forged:
    /// 1000, 2000, 4000, 8000, ... (x2 each time). Clamped so the shift
    /// can never overflow an Int.
    static func cost(forReforgeCount count: Int) -> Int {
        baseCost * (1 << min(max(count, 0), 20))
    }

    private static let emberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter
    }()

    /// "1,000" / "2,000" / "12,000" — costs are shown grouped, never bare.
    static func formattedEmbers(_ value: Int) -> String {
        emberFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

// MARK: - Glass-shard patterns

/// Deterministic shard geometry from a seed. SplitMix64: tiny, fast, and
/// identical on every run from the same seed, so a record's pattern never
/// changes between launches.
struct ShardPattern {
    struct Shard: Equatable {
        /// Rotation in degrees, roughly radial with jitter.
        var angle: Double
        /// Length as a fraction of the view size (0.45...0.95).
        var length: Double
        /// Width as a fraction of the view size (0.10...0.22).
        var width: Double
        /// Palette index into `ShardPattern.shardColor(index:masterwork:)`.
        var colorIndex: Int
    }

    /// Six shards per pattern. Pure: same seed -> same shards, always.
    static func specs(seed: UInt64) -> [Shard] {
        var rng = SplitMix64(state: seed == 0 ? 0x9E3779B97F4A7C15 : seed)
        return (0..<6).map { i in
            Shard(angle: Double(i) * 60 + rng.nextDouble() * 40 - 20,
                  length: 0.45 + rng.nextDouble() * 0.5,
                  width: 0.10 + rng.nextDouble() * 0.12,
                  colorIndex: Int(rng.next() % 6))
        }
    }

    /// Deterministic seed for a record/shard: FNV-1a of "dateKey#index".
    /// Same (index, day) -> same seed; a different index or day -> a
    /// different pattern. The seed is stored on the record, so the pattern
    /// survives even if this derivation ever changes.
    static func seed(forIndex index: Int, dateKey: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in "\(dateKey)#\(index)".utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }
        // One SplitMix round to diffuse the short input.
        var z = hash &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// Prism hues for a normal Supernova; golds + white for Masterwork.
    static func shardColor(index: Int, masterwork: Bool) -> Color {
        if masterwork {
            let golds: [Color] = [
                Color(hue: 0.08, saturation: 0.95, brightness: 1.0),
                Color(hue: 0.11, saturation: 0.9, brightness: 1.0),
                Color(hue: 0.13, saturation: 0.85, brightness: 0.95),
                .white,
                Color(hue: 0.09, saturation: 1.0, brightness: 0.9),
                Color(hue: 0.12, saturation: 0.7, brightness: 1.0),
            ]
            return golds[index % golds.count]
        }
        let prism: [Color] = [
            .white,
            Color(hue: 0.62, saturation: 0.6, brightness: 1.0),
            Color(hue: 0.95, saturation: 0.7, brightness: 1.0),
            Color(hue: 0.11, saturation: 0.9, brightness: 1.0),
            Color(hue: 0.75, saturation: 0.7, brightness: 1.0),
            Color(hue: 0.52, saturation: 0.7, brightness: 1.0),
        ]
        return prism[index % prism.count]
    }
}

private struct SplitMix64 {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func nextDouble() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }
}

/// The unique glass-shard pattern for one Supernova record or Masterwork
/// shard: six shards bursting from a hot center. Deterministic from the
/// seed — the same record always draws the same pattern.
struct ShardPatternView: View {
    let seed: UInt64
    let masterwork: Bool
    let size: CGFloat

    var body: some View {
        let specs = ShardPattern.specs(seed: seed)
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.9))
                .frame(width: size * 0.18, height: size * 0.18)
            ForEach(specs.indices, id: \.self) { i in
                let shard = specs[i]
                // The container rotates around the burst center; the shard
                // sits offset upward inside it, so each shard points
                // radially outward at its angle. (Rotating the shard itself
                // would only spin it in place.)
                ZStack {
                    RoundedRectangle(cornerRadius: size * shard.width / 2)
                        .fill(ShardPattern.shardColor(index: shard.colorIndex, masterwork: masterwork))
                        .frame(width: size * shard.width, height: size * shard.length)
                        .offset(y: -size * shard.length * 0.28)
                }
                .frame(width: size, height: size)
                .rotationEffect(.degrees(shard.angle))
            }
        }
        .frame(width: size, height: size)
    }
}
