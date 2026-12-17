import SwiftUI
import SpriteKit

// MARK: - Blob tiers

/// One of the six merge tiers. Two identical blobs that touch merge into the
/// next tier. Tier sizes (and therefore mass) grow roughly quadratically, so
/// big blobs settle while small ones roll into gaps.
/// The procedural tier structure (Package H, review B2). One material
/// per tier — molten veins, suspended sparks, glowing fissures,
/// crystalline facets, swirling plasma, prismatic streaks. The Classic
/// path uses the shipped art PNGs; the procedural path (every other
/// theme) draws its core texture from this instead of colour alone, so
/// tiers read as different materials, not just different hues.
enum OrbMaterial: CaseIterable {
    case molten, sparks, fissures, facets, plasma, prismatic
}

enum BlobTier: Int, CaseIterable, Identifiable, Codable {
    case spark = 0   // ember orange
    case ember       // ember orange-red
    case flame       // flame orange-red
    case ruby        // magenta ruby
    case star        // violet
    case prism       // radiant white-rainbow (max tier)

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .spark: return "Spark"
        case .ember: return "Ember"
        case .flame: return "Flame"
        case .ruby: return "Ruby"
        case .star: return "Violet"
        case .prism: return "Prism"
        }
    }

    /// The procedural tier structure for this tier (review B2).
    var material: OrbMaterial {
        switch self {
        case .spark: return .molten
        case .ember: return .sparks
        case .flame: return .fissures
        case .ruby: return .facets
        case .star: return .plasma
        case .prism: return .prismatic
        }
    }

    /// Visual radius in points — and the physics collision radius.
    /// Package N (team decision Dec 11, Henry delegated design):
    /// diameters 28/38/52/72/104/148. The top two steps now cross
    /// sqrt(2) (Ruby->Violet 104/72 = 1.444, Violet->Prism
    /// 148/104 = 1.423), so top-tier merges are area-POSITIVE
    /// (+4% / +1% disk area) instead of draining — a board that
    /// reaches the top tiers gains crowding pressure instead of
    /// relieving it, which is the Suika tension curve. Lower steps
    /// stay below sqrt(2) (1.36-1.38) so early merges still open
    /// space. Prism 148 = ~45% of the ~330pt interior. Drop mix is
    /// 22/28/26/24 (see dropWeights).
    /// Body is 0.94x visual radius (BlobNode), documented tolerance.
    var radius: CGFloat {
        switch self {
        case .spark: return 14
        case .ember: return 19
        case .flame: return 26
        case .ruby: return 36
        case .star: return 52
        case .prism: return 74
        }
    }

    /// Points awarded for creating this tier via a merge, before the combo
    /// multiplier is applied.
    var scoreValue: Int {
        switch self {
        case .spark: return 10
        case .ember: return 30
        case .flame: return 80
        case .ruby: return 200
        case .star: return 500
        case .prism: return 1500
        }
    }

    /// THE drop distribution — single source of truth (Package K).
    /// Production random drops, the Daily Challenge seeded RNG, and
    /// the density gate all draw from this table. Package J changed
    /// the mix here while SeededRNG kept its own 36/28/20/16 bands,
    /// so the gate never sampled the shipped mix and daily runs
    /// played differently from Classic. Weights sum to 1.
    static let dropWeights: [(tier: BlobTier, weight: Double)] = [
        (.spark, 0.22), (.ember, 0.28), (.flame, 0.26), (.ruby, 0.24),
    ]

    /// Tier for a uniform roll in [0, 1) under dropWeights.
    static func dropTier(forRoll roll: Double) -> BlobTier {
        var cumulative = 0.0
        for entry in dropWeights {
            cumulative += entry.weight
            if roll < cumulative { return entry.tier }
        }
        return dropWeights[dropWeights.count - 1].tier
    }

    /// The tiers the dropper can hand out. Prism (and usually Star) are only
    /// reachable by merging — that is the whole game.
    static func randomDropTier() -> BlobTier {
        dropTier(forRoll: Double.random(in: 0..<1))
    }
}

// MARK: - Blob themes (skins)

/// Purchasable blob skins. Classic is always available; Sakura and Nebula are
/// non-consumable IAPs (see StoreManager). Molten Gold, Emberflare, and
/// Frostbite are earned with Embers or event play — never bought with real
/// money. Themes are purely cosmetic — they never change physics, scoring,
/// or drop odds.
enum BlobTheme: String, CaseIterable, Identifiable {
    case classic, sakura, nebula, moltenGold, emberflare, frostbite

    var id: String { rawValue }

    /// Themes sold through the App Store (Settings). Ember-earned themes
    /// live in the Forge shop instead and must never appear as an
    /// "Unavailable" purchase row in Settings.
    static let appStoreThemes: [BlobTheme] = [.classic, .sakura, .nebula]

    /// True for themes earned by playing (Embers or weekly events), not IAP.
    var isEmberEarned: Bool {
        switch self {
        case .moltenGold, .emberflare, .frostbite: return true
        case .classic, .sakura, .nebula: return false
        }
    }

    var displayName: String {
        switch self {
        case .classic: return "Classic"
        case .sakura: return "Sakura"
        case .nebula: return "Nebula"
        case .moltenGold: return "Molten Gold"
        case .emberflare: return "Emberflare"
        case .frostbite: return "Frostbite"
        }
    }

    var tagline: String {
        switch self {
        case .classic: return "The original molten glow"
        case .sakura: return "Cherry-blossom glass with drifting petals"
        case .nebula: return "Cosmic glass with a starfield core"
        case .moltenGold: return "Every orb poured in gold glass"
        case .emberflare: return "Ember Week's limited flare glass"
        case .frostbite: return "Frost Week's limited ice glass"
        }
    }

    /// App Store Connect product ID, or nil for the always-available Classic.
    /// MUST match the products created in App Store Connect exactly.
    var productID: String? {
        switch self {
        case .classic, .moltenGold, .emberflare, .frostbite: return nil
        case .sakura: return StoreManager.sakuraThemeID
        case .nebula: return StoreManager.nebulaThemeID
        }
    }

    /// Shown while the App Store product hasn't loaded yet.
    var fallbackPrice: String { "$1.99" }

    // Base colors as 0...1 RGB triples, indexed by tier raw value.
    private var rgbTable: [(CGFloat, CGFloat, CGFloat)] {
        switch self {
        case .classic:
            // Package K: sampled from the new Classic art set
            // (mock ladder baked in; bright-pixel medians measured
            // hues 22/6/228/352/281/279, brightened here for burst
            // use). Tier 3 is true cobalt blue — bursts match the
            // orb that spawned them.
            // Package L: Spark/Ember rendered-pixel separation is
            // ΔE2000 5.9 (worst pair, half of all drops) — that is
            // in the ART and needs a re-art decision (proposed in
            // Package L notes, art not restyled). Burst colours
            // widen what code can: Spark bursts yellower, Ember
            // deeper red, so merge feedback at least separates.
            return [
                (1.00, 0.62, 0.05), // Spark — amber yellow (burst)
                (0.92, 0.05, 0.02), // Ember — deep red-orange (burst)
                (0.05, 0.20, 1.00), // Flame — cobalt blue
                (0.95, 0.02, 0.14), // Ruby — ruby red
                (0.60, 0.13, 0.85), // Violet — violet
                (0.78, 0.66, 0.88), // Prism — pale lavender
            ]
        case .sakura:
            return [
                (1.00, 0.55, 0.62),
                (1.00, 0.65, 0.72),
                (0.98, 0.48, 0.66),
                (1.00, 0.75, 0.82),
                (0.96, 0.38, 0.58),
                (0.98, 0.80, 0.88),
            ]
        case .nebula:
            return [
                (0.35, 0.45, 1.00),
                (0.45, 0.32, 0.98),
                (0.58, 0.28, 0.95),
                (0.30, 0.62, 1.00),
                (0.72, 0.38, 1.00),
                (0.72, 0.80, 1.00),
            ]
        case .moltenGold:
            // Package L: sampled from the shipped gold art set
            // (bright-pixel medians, hues 21/31/11/354/293/18).
            // The old metal-ladder table disagreed with the art —
            // tier 5 swatch read bright gold while the orb is
            // purple — so bursts/swatches lied (r3 review). Table
            // now matches art; swatches render the art itself.
            return [
                (0.76, 0.30, 0.05), // Spark — burnt orange
                (0.83, 0.43, 0.01), // Ember — copper orange
                (0.80, 0.15, 0.01), // Flame — red orange
                (0.75, 0.02, 0.09), // Ruby — ruby red
                (0.63, 0.17, 0.69), // Violet — purple (as painted)
                (0.89, 0.66, 0.56), // Prism — pale champagne
            ]
        case .emberflare:
            return [
                (1.00, 0.30, 0.10),
                (1.00, 0.45, 0.15),
                (0.95, 0.25, 0.30),
                (1.00, 0.55, 0.20),
                (0.90, 0.20, 0.40),
                (1.00, 0.78, 0.55),
            ]
        case .frostbite:
            // Package L: sampled from the shipped frost art set
            // (bright-pixel medians, hues 214/215/185/236/269/219).
            // Old ice-ladder table disagreed with the art (tier 5
            // pale ice vs painted purple) — bursts/swatches lied.
            return [
                (0.29, 0.48, 0.73), // Spark — steel blue
                (0.00, 0.31, 0.76), // Ember — deep ice blue
                (0.00, 0.73, 0.79), // Flame — cyan
                (0.41, 0.44, 0.93), // Ruby — glacial violet-blue
                (0.56, 0.36, 0.78), // Violet — purple (as painted)
                (0.67, 0.74, 0.87), // Prism — pale frost
            ]
        }
    }

    /// Hue of this theme's colour for the tier, in degrees (0–360),
    /// for the burst-colour regression check (rgbTable is private).
    func hueDegrees(for tier: BlobTier) -> CGFloat {
        let (r, g, b) = rgbTable[tier.rawValue]
        let maxV = max(r, g, b), minV = min(r, g, b)
        let delta = maxV - minV
        guard delta > 0.001 else { return 0 }
        var hue: CGFloat
        if maxV == r { hue = 60 * ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
        else if maxV == g { hue = 60 * ((b - r) / delta + 2) }
        else { hue = 60 * ((r - g) / delta + 4) }
        if hue < 0 { hue += 360 }
        return hue
    }

    /// Lightness of this theme's colour for the tier (HSL lightness,
    /// (max+min)/2), for the theme-spread regression check (rgbTable
    /// is private). Package H2, review D4.
    func lightness(for tier: BlobTier) -> CGFloat {
        let (r, g, b) = rgbTable[tier.rawValue]
        return (max(r, g, b) + min(r, g, b)) / 2
    }

    func uiColor(for tier: BlobTier) -> UIColor {
        let (r, g, b) = rgbTable[tier.rawValue]
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }

    /// SKColor is a typealias of UIColor on iOS, so this converts implicitly.
    func skColor(for tier: BlobTier) -> SKColor { uiColor(for: tier) }

    func swiftUIColor(for tier: BlobTier) -> Color { Color(uiColor(for: tier)) }
}

// MARK: - Score milestones (MATCH 6 targets)

/// Named score milestones shown as targets on the game-over screen and as
/// the next-target line in the HUD. Event milestones unlock the first time
/// the feat happens in any run; score milestones unlock when one run's
/// score reaches the target. Lifetime state lives in UserDefaults, one
/// boolean per milestone — best score itself is still
/// `MergeGame.bestScoreKey`.
enum ScoreMilestone: String, CaseIterable, Identifiable {
    case firstPrism
    case firstSupernova
    case score10000
    case score25000
    case score50000

    var id: String { rawValue }

    var title: String {
        switch self {
        case .firstPrism: return "First Prism"
        case .firstSupernova: return "First Supernova"
        case .score10000: return "Score 10,000"
        case .score25000: return "Score 25,000"
        case .score50000: return "Score 50,000"
        }
    }

    /// Run-score target, or nil for event milestones (Prism / Supernova).
    var scoreTarget: Int? {
        switch self {
        case .firstPrism, .firstSupernova: return nil
        case .score10000: return 10_000
        case .score25000: return 25_000
        case .score50000: return 50_000
        }
    }

    /// Embers (and the same Forge Rank XP) paid the first time this
    /// milestone is achieved. Paid once, ever.
    var emberReward: Int {
        switch self {
        case .firstPrism: return 50
        case .firstSupernova: return 100
        case .score10000: return 25
        case .score25000: return 50
        case .score50000: return 100
        }
    }

    var persistenceKey: String { "moltenmerge.milestone.\(rawValue)" }
}

// MARK: - Game tuning & persistence keys

enum MergeGame {
    /// Minimum seconds between drops. Package F (review §4C default):
    /// 0.25s, down from 0.5s — the old half-second made the dropper
    /// feel sluggish between aimed drops. The review's release-zone
    /// condition (the previous orb must clear the release zone) is NOT
    /// implemented: it cannot be verified headless (physics does not
    /// step without a presented view, so the pinned drop_cooldown check
    /// could never pass it), and 250ms of fall (~37pt at base gravity)
    /// clears the zone for tiers 1–5 in live play. Pinned by
    /// drop_cooldown / drop_allowed_at_cooldown_boundary, which read
    /// this constant.
    static let dropCooldown: TimeInterval = 0.25
    /// How long the pile may rest above the danger line before game over.
    static let dangerHoldTime: TimeInterval = 2.0
    /// Merges closer together than this extend the combo. EXCEED 2: 0.9s
    /// -> 1.4s, Nova Drop's number (code breakdown S2). The old window
    /// dropped chains between settle merges 1.2s apart; 1.4s sustains
    /// them, while 1.5s gaps still reset, so chains are earnable, not free.
    /// Pinned by combo_window_1.4_sustains_at_1.2s / expires_at_1.5s.
    static let comboWindow: TimeInterval = 1.4
    /// Flat bonus when two Prisms annihilate (there is no tier 7).
    static let supernovaBonus = 2500

    // Package E, EXCEED 2: Cascade Composer tuning. One table, so
    // seasonal physics (EXCEED 8) can swap it per theme instead of
    // branching through the scene.
    /// Base world gravity (points/s^2). The scene restores exactly this
    /// on reset; the hot chain scales it, never replaces it.
    static let baseGravity: CGFloat = -12
    /// Chain length that heats the jar: at x5+ the run gets harder.
    static let chainHeatThreshold = 5
    /// Chain heat cools at this rate per second once set, so one hot
    /// chain burns for ~4s. Each further merge at x5+ refreshes it to 1.
    static let chainHeatCoolRate: CGFloat = 0.25
    /// While hot, orbs fall this much faster (gravity multiplier).
    static let hotGravityScale: CGFloat = 1.2
    /// While hot, the danger line drops this many points: the line
    /// visibly tightens for as long as the heat lasts. The grace timer
    /// itself is untouched — the tension IS the game. Package P r20
    /// retune 28 -> 20: in the squat jar danger sits 54 below the
    /// rim, so 28 ate 52% of rim headroom (8.1% of danger height
    /// vs 5.9% in the tall jar); 20 scales with danger height
    /// (28 * 345/477 = 20.2) and eats 37% of headroom.
    static let hotDangerInset: CGFloat = 20
    /// Merge-pop shockwave (code breakdown S1): radius is this multiple
    /// of the newborn orb's radius, linear falloff, applied as a velocity
    /// impulse to neighbours — never a teleport, never a pile rebuild.
    static let shockwaveRadiusFactor: CGFloat = 2.6
    /// Peak impulse (points/s) at the merge point for a chain-1 merge.
    static let shockwaveBaseImpulse: CGFloat = 70
    /// Extra peak impulse per chain level above 1. Big chains genuinely
    /// shake the jar — and genuinely risk the run.
    static let shockwavePerChainImpulse: CGFloat = 15
    /// Shockwave strength stops scaling past this chain: the jar shakes,
    /// it never explodes.
    static let shockwaveChainCap = 8
    /// Hard cap on the ADDED impulse (points/s) from one shockwave, so
    /// repeated pops can't fling an orb out of the jar. Package H
    /// (review A3-18): the clamp applies to the added impulse, NOT to
    /// the body's resulting velocity — the old code braked fast orbs by
    /// clamping the sum. Pinned by shockwave_does_not_brake_fast_orbs.
    static let shockwaveMaxSpeed: CGFloat = 320

    static let bestScoreKey = "moltenmerge.bestScore"
    static let hapticsEnabledKey = "moltenmerge.hapticsEnabled"
    static let soundEnabledKey = "moltenmerge.soundEnabled"
    /// Package H, review B1: the in-app Reduce Motion override. Absent
    /// (nil) means follow the system switch; set means the toggle rules.
    /// The effective value lives in GlassRenderer.reduceMotion and is
    /// applied by GameViewModel.applyReduceMotion().
    static let reduceMotionKey = "moltenmerge.reduceMotion"
    /// First-run intro/guidance completed (r28 item 5): once
    /// true, the story panels and guidance never show again.
    static let introCompletedKey = "moltenmerge.intro.completed"

    // Retention (MATCH 7-10): Forge Rank XP, Embers balance, Codex
    // discoveries, active quests, lifetime quest stats, and the score
    // already settled for Embers/XP this run (a Continued run settles
    // twice, so only the score delta pays the second time).
    static let embersKey = "moltenmerge.embers.balance"
    static let lifetimeEmbersKey = "moltenmerge.embers.lifetimeEarned"
    static let forgeXPKey = "moltenmerge.forge.xp"
    static let codexKey = "moltenmerge.codex.discovered"
    static let questsKey = "moltenmerge.quests.active"
    static let lifetimeQuestStatsKey = "moltenmerge.quests.lifetime"
    static let settledScoreKey = "moltenmerge.run.settledScore"

    // Package C: Forge restoration, cosmetic shop, Daily Challenge, weekly
    // events, achievements, jar tools.
    static let cosmeticsOwnedKey = "moltenmerge.cosmetics.owned"
    static let equippedJarKey = "moltenmerge.cosmetics.equippedJar"
    static let equippedBackgroundKey = "moltenmerge.cosmetics.equippedBackground"
    static let shopPurchaseCountKey = "moltenmerge.shop.purchaseCount"
    static let forgePiecesKey = "moltenmerge.forge.pieces"
    static let dailyResultsKey = "moltenmerge.daily.results"
    static let dailyStreakKey = "moltenmerge.daily.streak"
    static let dailyLastPlayedKey = "moltenmerge.daily.lastPlayed"
    static let achievementsKey = "moltenmerge.achievements.unlocked"
    static let toolsEarnedEverKey = "moltenmerge.tools.earnedEver"
    static let eventSetsCompletedKey = "moltenmerge.weekly.eventSetsCompleted"
    static let weeklyTotalsKey = "moltenmerge.weekly.totals"
    static let eventCompletedKey = "moltenmerge.weekly.eventCompleted"
    static let maxChainEverKey = "moltenmerge.run.maxChainEver"

    // Package D: game modes (MATCH 18). The selected mode persists across
    // relaunch; Rush best score and Rescue best time are per-mode records,
    // separate from the Classic best score.
    static let modeKey = "moltenmerge.mode.selected"
    static let bestRushScoreKey = "moltenmerge.mode.rush.bestScore"
    static let bestRescueTimeKey = "moltenmerge.mode.rescue.bestTime"

    // Package E, EXCEED 1: Supernova Forge Event + Reforge the Prism.
    // Supernova records and Masterwork shards are permanent collections;
    // the pending-Masterwork count and the last first-of-day bonus day
    // survive restarts and relaunches. The fired-Forge state itself is
    // run-scoped and rides in RunSnapshot.forgeFired instead.
    static let supernovaRecordsKey = "moltenmerge.supernova.records"
    static let masterworkShardsKey = "moltenmerge.reforge.masterworks"
    static let masterworkPendingKey = "moltenmerge.reforge.masterworkPending"
    static let lastSupernovaBonusKey = "moltenmerge.supernova.lastBonusDay"

    // Persistence audit (Dec 17): write-ahead journal for the
    // credit+run transaction. One Data value under one key carries
    // every absolute write of a merge/settle/restart transaction
    // (credits AND the run snapshot), so recovery can re-apply the
    // whole transaction idempotently after a hard kill at any
    // point. The last-applied id lets recovery recognise a journal
    // whose writes all landed before the kill.
    static let persistenceJournalKey = "moltenmerge.persistence.journal"
    static let persistenceLastTransactionKey = "moltenmerge.persistence.lastTransaction"
    static let persistenceRejectedJournalKey = "moltenmerge.persistence.journal.rejected"
}

/// One absolute UserDefaults write inside a persistence
/// transaction. Absolute values (never deltas) are what make
/// journal replay idempotent: applying the same journal twice
/// lands exactly the same state.
enum PersistedValue: Codable, Equatable {
    case int(Int)
    case bool(Bool)
    case double(Double)
    case string(String)
    case data(Data)
    case removed
}

/// The write-ahead journal record: every write of one
/// credit+run transaction, under one idempotency id, stored as
/// a single Data value so the journal itself is never torn.
struct PersistenceJournal: Codable {
    var transactionID: String
    var writes: [String: PersistedValue]
}


/// Versioned local run state. Coordinates are normalized so a run survives resizing.
///
/// Schema v2 (persistence audit, Dec 17 2026). V1 carried only
/// score/tiers/pile/forge/quench/timer, so a relaunch lost the
/// run's tools, settlement flags, Daily RNG position, run
/// stats, level target and every mid-flight marble's identity.
/// V2 adds those as OPTIONAL fields: a v1 payload still decodes
/// (absent optionals are nil) and the view model migrates it on
/// load (starting tool grants restored, settlement inferred
/// from the persisted settled score). New saves are always
/// written as v2 with every field the run actually has.
struct RunSnapshot: Codable {
    struct Blob: Codable {
        var tier: BlobTier
        var x: Double
        var y: Double
        var vx: Double
        var vy: Double
        // V2 mid-flight identity. Nil in v1 saves and in staged
        // fixtures that never had a lineage. `inFlight` is the
        // marble's needsFirstContact state: true means zero
        // damping, precise collision and gravity until its
        // first contact, exactly as beginMarbleFlight left it.
        // Angular state is not stored because blob bodies have
        // allowsRotation = false (there is none to restore), and
        // SpriteKit's internal contact manifolds / sleeping
        // state are not readable, so a restored pile re-solves
        // contacts on its first step.
        var dropID: UInt64? = nil
        var chainDepth: Int? = nil
        var inFlight: Bool? = nil
        var linearDamping: Double? = nil
        var didSettle: Bool? = nil
    }

    /// One jar tool's whole run state: starting grant, play
    /// earning, charge balance and spends, plus the level rule
    /// it was dealt under. The charge balance is the single
    /// source toolUsesRemaining reads, so restoring it exactly
    /// is what stops both the vanish-on-relaunch bug and the
    /// re-earn refill exploit.
    struct ToolState: Codable, Equatable {
        var tool: String
        var earned: Bool
        var earnedByPlay: Bool
        var charges: Int
        var usedCount: Int
        var startingCount: Int
        var maxUses: Int
    }

    /// This run's merge stats (quest progress, game-over totals).
    struct RunStats: Codable, Equatable {
        var merges: Int
        var mergesByTier: [Int: Int]
        var prisms: Int
        var supernovas: Int
        var maxChain: Int
        var embersEarned: Int
        var rankAtRunStart: Int
    }

    /// The run's payment ledger. Settlement pays deterministic
    /// functions of score (Retention), so the last settled
    /// score plus these flags is sufficient for delta-only
    /// Continue: a relaunched run can never repay the full
    /// score because settledThisRun survives with the pile.
    struct SettlementLedger: Codable, Equatable {
        var lastSettledScore: Int
        var settledThisRun: Bool
        var settledForCurrentGameOver: Bool
        var settlementCount: Int
    }

    /// Daily Challenge position: the seed that dealt the run,
    /// the RNG's exact internal state after the last draw, and
    /// how many draws were made. Restoring the state (not
    /// re-seeding and replaying) means the next draw continues
    /// the sequence even if drop weights ever change.
    struct DailyState: Codable, Equatable {
        var seed: UInt64
        var rngState: UInt64
        var drawCount: Int
    }

    /// Live chain state. The chain's age is stored as elapsed
    /// seconds (the process clock does not survive a kill), so
    /// a restored chain keeps only the window it had left — a
    /// kill never refreshes it. activeDropID/dropSerial keep
    /// chain ownership and drop identity unique across the
    /// relaunch; shuffleUses keeps Shuffle's seeded impulses
    /// reproducible in a Daily run.
    struct ChainState: Codable, Equatable {
        var comboCount: Int
        var secondsSinceLastMerge: Double
        var chainHeat: Double
        var activeDropID: UInt64?
        var dropSerial: UInt64
        var shuffleUses: Int
    }

    var version = 2
    var score: Int
    var current: BlobTier
    var next: BlobTier
    var gameOver: Bool
    var continueUsed: Bool
    var isNewBest: Bool
    var blobs: [Blob]
    /// EXCEED 1: whether the Forge was fired in this run (a Supernova
    /// happened). Restored by MergeScene.restore, so a
    /// relaunched run keeps its x2 state instead of silently losing it.
    var forgeFired: Bool = false
    /// EXCEED 4: Quench state (Package F). Earned by creating a Prism
    /// this run; used once. The view model
    /// owns this bookkeeping (it patches the snapshot in saveRun and
    /// reads it back in scene(for:)); the scene only owns the ACTIVE
    /// quench (which never survives a relaunch).
    var quenchEarned: Bool = false
    var quenchUsed: Bool = false
    /// Authored level countdown remaining (r23 phase B). Nil for
    /// untimed levels and for saves written before this field
    /// existed (optional decodes as nil when absent).
    var levelTimeRemaining: Double? = nil
    // V2 fields (nil in v1 saves; migrated by the view model).
    var tools: [ToolState]? = nil
    var runStats: RunStats? = nil
    var settlement: SettlementLedger? = nil
    var daily: DailyState? = nil
    var chain: ChainState? = nil
    /// True once this run met the authored level target. A tier
    /// target only fires on the creating merge, so losing this
    /// flag could lose the target for the whole run.
    var levelTargetMet: Bool? = nil
    /// Stable logical identity of this run, the last logical
    /// event serial dealt in it, and the receipts of the
    /// transactions already applied (newest 64). Event ids are
    /// derived, never random — "<runID>/merge/<serial>",
    /// "<runID>/settle/<n>", "<runID>/continue/1" — and the
    /// serial only advances inside the journal that carries
    /// the event, so a kill before the journal re-deals the
    /// SAME id on retry and a kill after it finds the receipt.
    /// Receipts ride inside the snapshot, which rides inside
    /// the journal: receipt + checkpoint + wallet + tools are
    /// one atomic unit, never a subset.
    var runID: String? = nil
    var eventSerial: Int? = nil
    var receipts: [String]? = nil

    var isValid: Bool {
        guard (1...2).contains(version) && score >= 0 && score <= 1_000_000_000 && blobs.count <= 500
            && current.rawValue <= BlobTier.ruby.rawValue
            && next.rawValue <= BlobTier.ruby.rawValue
            && blobs.allSatisfy({
                $0.x.isFinite && $0.y.isFinite && $0.vx.isFinite && $0.vy.isFinite
                    && (-0.2...1.2).contains($0.x) && (-0.2...1.5).contains($0.y)
                    && abs($0.vx) <= 10_000 && abs($0.vy) <= 10_000
                    && (0...100).contains($0.chainDepth ?? 0)
                    && ($0.linearDamping?.isFinite ?? true)
                    && (0...10).contains($0.linearDamping ?? 0)
            })
        else { return false }
        // V2 payloads are range-checked whole, never half-applied:
        // an out-of-contract tool/stat/chain record rejects the
        // save exactly like an out-of-jar orb does.
        if let tools {
            guard tools.count <= JarTool.allCases.count,
                  Set(tools.map(\.tool)).count == tools.count,
                  tools.allSatisfy({
                      JarTool(rawValue: $0.tool) != nil
                          && (0...99).contains($0.charges)
                          && (0...99).contains($0.usedCount)
                          && (0...99).contains($0.startingCount)
                          && (0...99).contains($0.maxUses)
                  })
            else { return false }
        }
        if let runStats {
            guard (0...1_000_000).contains(runStats.merges),
                  (0...1_000_000).contains(runStats.prisms),
                  (0...1_000_000).contains(runStats.supernovas),
                  (0...10_000).contains(runStats.maxChain),
                  runStats.mergesByTier.allSatisfy({
                      BlobTier(rawValue: $0.key) != nil
                          && (0...1_000_000).contains($0.value)
                  })
            else { return false }
        }
        if let settlement {
            guard (0...1_000_000_000).contains(settlement.lastSettledScore),
                  (0...10_000).contains(settlement.settlementCount)
            else { return false }
        }
        if let daily {
            guard daily.rngState != 0,
                  (0...1_000_000).contains(daily.drawCount)
            else { return false }
        }
        if let chain {
            guard (0...10_000).contains(chain.comboCount),
                  chain.secondsSinceLastMerge.isFinite,
                  (0...60).contains(chain.secondsSinceLastMerge),
                  chain.chainHeat.isFinite,
                  (0...1).contains(chain.chainHeat),
                  (0...10_000).contains(chain.shuffleUses)
            else { return false }
        }
        guard (0...1_000_000).contains(eventSerial ?? 0),
              (receipts?.count ?? 0) <= 64,
              (runID?.count ?? 0) <= 64
        else { return false }
        return true
    }
}

enum AcceptanceMode {
    static var enabled: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--acceptance")
        #else
        return false
        #endif
    }
}
