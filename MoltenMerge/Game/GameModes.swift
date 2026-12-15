import Foundation

// MARK: - Game modes (Package D: MATCH 18)
//
// Classic is the endless run. Rush and Rescue are extra modes unlocked by
// PLAY ONLY: a Classic best score at or above the threshold. Never by
// purchase, never by Embers — there is nothing to buy that unlocks a mode.
//
// Unlock thresholds, grounded in the existing milestone ladder (First
// Prism, 10k / 25k / 50k) and the quest pool:
// - Rush at Classic best 1,000: the "Score 1,000 in one run" quest target.
//   A first real run scores in the hundreds; a second or third run that
//   strings a few merges together clears 1,000. Rush opens in the first
//   sessions, while the player is still learning the jar.
// - Rescue at Classic best 10,000: the first named score milestone and
//   the "Score 10,000 in one run" starter quest. A 10k run has made a
//   Prism or two and survived a full jar, which is the merging skill a
//   pre-packed jar demands. Rescue opens later, after the player has
//   proved they can merge under pressure.

enum GameMode: String, CaseIterable, Codable, Identifiable {
    case classic
    case rush
    case rescue

    var id: String { rawValue }

    var name: String {
        switch self {
        case .classic: return "Classic"
        case .rush: return "Rush"
        case .rescue: return "Rescue"
        }
    }

    var blurb: String {
        switch self {
        case .classic: return "Endless. Drop, merge, don't overflow."
        case .rush: return "Untimed. Score as much as you can before the jar overflows."
        case .rescue: return "The jar starts packed. Merge it clear as fast as you can."
        }
    }

    /// SF Symbol for the mode row / chip.
    var systemImage: String {
        switch self {
        case .classic: return "infinity"
        case .rush: return "bolt.fill"
        case .rescue: return "lifepreserver.fill"
        }
    }

    /// Classic best score needed to unlock this mode. Classic is always open.
    var unlockBestScore: Int {
        switch self {
        case .classic: return 0
        case .rush: return 1_000
        case .rescue: return 10_000
        }
    }

    /// "Best 350 / 1,000" style lock text for a locked mode.
    func lockText(bestClassicScore: Int) -> String {
        "Unlock: Classic best \(bestClassicScore) / \(unlockBestScore)"
    }

    func isUnlocked(bestClassicScore: Int) -> Bool {
        bestClassicScore >= unlockBestScore
    }

    // Package F (review §4E): Rush is untimed — the 120-second clock is
    // gone entirely, so the duration constant is gone with it. Rush is
    // still an extra mode (unlocked by a Classic best of 1,000), still
    // settles like Classic, and is still hidden from the mode picker
    // until Henry's decision on whether Rush is shown at all.
}

// MARK: - Rescue rules (Package D: MATCH 18)

/// Rescue win condition: the pile is reduced to at most one orb.
///
/// Why ≤1 is achievable, not a grind: every merge removes exactly one orb
/// from the pile (two in, one out), and a Supernova removes two outright.
/// The deal below totals 64 Spark-equivalents of mass — exactly two
/// Prisms — so a perfect clear ends in a Supernova that wipes the last
/// two orbs, leaving zero. In general, dropped orbs let the player pair
/// any leftover singletons (dropping Sparks is binary addition: a pair
/// always cascades upward), and two Prisms annihilating means no
/// leftover pair is permanently stuck. Zero orbs also wins: the final two Prisms vanishing is the
/// cleanest possible clear.
enum RescueRules {
    static let winBlobCount = 1

    static func isWin(blobCount: Int) -> Bool { blobCount <= winBlobCount }
}

// MARK: - Rescue deal (Package D: MATCH 18)

/// The pre-packed Rescue jar: a DETERMINISTIC deal, the same for every
/// Rescue run, so a clear is a skill feat on a known pile, not a lucky
/// deal. 13 orbs in three rows, stacked inside the jar:
///
/// - No two same-tier orbs touch at spawn (checked numerically by the
///   acceptance suite): the deal is stable while it settles and merges
///   only when the player makes them happen. Every tier from Spark to
///   Violet is present, with mergeable pairs separated by other tiers.
/// - Lifts are ABSOLUTE points above the floor, not normalized heights:
///   a normalized deal sinks the bottom Violet into the floor on the
///   shorter 375x667 scene (mouthY-floorY is only 439pt there, so a
///   0.12 row puts a Star's bottom below floorY). Absolute lifts fit
///   every scene: every orb's bottom sits above the floor and every
///   top sits below the danger line even on the shortest scene
///   (floorY 96, dangerY 430 at 667pt tall; floorY 114, dangerY 489
///   at 759pt tall). Re-validated for the Dec 9 radii (18/24/30/36/
///   44/52) and the look-fix jar: the smaller radii only widen the
///   clearances, and the tier layout — hence winnability — is
///   unchanged.
/// - x is a normalized snapshot coordinate across the jar width
///   (jarLeft...jarRight), exactly as RunSnapshot stores it; lift is
///   points above floorY.
///
/// Mass: Spark 4 + Ember 2 + Flame 4 + Ruby 1 + Violet 2 = 4 + 4 + 16 + 8
/// + 32 = 64 Spark-equivalents (see RescueRules for the clear line).
enum RescueDeal {
    struct Orb: Equatable {
        let tier: BlobTier
        /// Normalized x across the jar width.
        let x: Double
        /// Points above the floor (floorY). Row lifts: 60 / 150 / 240.
        let lift: Double
    }

    static let orbs: [Orb] = [
        // Bottom row (lift 60): Violet, Spark, Ember, Flame, Spark.
        Orb(tier: .star, x: 0.175, lift: 60), // r20: was 0.157, 3pt through left wall at 375
        Orb(tier: .spark, x: 0.394, lift: 60),
        Orb(tier: .ember, x: 0.554, lift: 60),
        Orb(tier: .flame, x: 0.757, lift: 60),
        Orb(tier: .spark, x: 0.939, lift: 60),
        // Middle row (lift 150): Ember, Flame, Ruby, Violet.
        Orb(tier: .ember, x: 0.078, lift: 150),
        Orb(tier: .flame, x: 0.281, lift: 150),
        Orb(tier: .ruby, x: 0.533, lift: 150),
        Orb(tier: .star, x: 0.825, lift: 150), // r20: was 0.841, 2.4pt through right wall at 375
        // Top row (lift 240): Flame, Spark, Flame, Spark. Small orbs only,
        // so the top stays below the danger line on the shortest scene.
        Orb(tier: .flame, x: 0.101, lift: 240),
        Orb(tier: .spark, x: 0.284, lift: 240),
        Orb(tier: .flame, x: 0.467, lift: 240),
        Orb(tier: .spark, x: 0.650, lift: 240),
    ]

    /// Total mass in Spark-equivalents (tier t is worth 2^t Sparks).
    static var totalMass: Int {
        orbs.reduce(0) { $0 + (1 << $1.tier.rawValue) }
    }
}

/// "42.5s" for a Rescue time, "—" when there is no time yet.
func formatRescueTime(_ time: TimeInterval) -> String {
    guard time > 0 else { return "—" }
    return String(format: "%.1fs", time)
}
