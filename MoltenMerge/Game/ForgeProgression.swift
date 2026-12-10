import Foundation

// MARK: - Merge outcome (MATCH 7-10 feed)

/// What a merge produced. Reported once per merge by the scene so Forge
/// Rank XP, quests, and Codex discovery can track it. Separate from the
/// score/combo callbacks: this is the progression feed, not the HUD feed.
enum MergeOutcome {
    /// A merge created this tier (two Sparks -> Ember, and so on).
    case tier(BlobTier)
    /// Two Prisms annihilated. There is no tier above Prism.
    case supernova
}

// MARK: - Forge Rank (MATCH 7)

/// Permanent rank climbing from lifetime XP earned across runs. Never
/// called a "level": the game is endless and has no levels, so progression
/// is a Forge Rank. Rank 1 is where everyone starts.
///
/// Curve: going from rank R to R+1 costs 100 * R XP (100, 200, 300...).
/// Total XP to reach rank R from rank 1 is 50 * R * (R - 1).
enum ForgeRank {
    /// Titles for ranks 1-7. Rank 8 and up is Prism Master.
    static let titles = ["Copper", "Bronze", "Iron", "Steel", "Silver", "Gold", "Prism"]

    static func title(for rank: Int) -> String {
        guard rank >= 1 else { return titles[0] }
        if rank <= titles.count { return titles[rank - 1] }
        return "Prism Master"
    }

    /// XP needed to go from `rank` to `rank + 1`.
    static func xpToNextRank(from rank: Int) -> Int { 100 * max(rank, 1) }

    /// Total lifetime XP needed to reach `rank` from rank 1.
    static func totalXP(for rank: Int) -> Int {
        let r = max(rank, 1)
        return 50 * (r - 1) * r
    }

    static func rank(forLifetimeXP xp: Int) -> Int {
        var rank = 1
        while xp >= totalXP(for: rank + 1) { rank += 1 }
        return rank
    }

    /// Rank plus progress inside it: XP earned since this rank started and
    /// XP needed to reach the next rank.
    static func progress(forLifetimeXP xp: Int) -> (rank: Int, intoRank: Int, needed: Int) {
        let rank = rank(forLifetimeXP: xp)
        return (rank, xp - totalXP(for: rank), xpToNextRank(from: rank))
    }
}

// MARK: - Embers (MATCH 8)

/// Soft currency earned by playing only. Embers are never bought with real
/// money, never sold, and never gate energy (there is no energy). Sources
/// in this package: run score, quests, milestones, first Codex discovery.
/// Spending (Forge upgrades, cosmetics) is Package C.
enum Retention {
    /// Embers from one run's score. Proportional, no cap.
    static func embersForRunScore(_ score: Int) -> Int { max(0, score) / 100 }

    /// Forge Rank XP from one run's score.
    static func xpForRunScore(_ score: Int) -> Int { max(0, score) / 100 }

    /// Forge Rank XP for a merge that created `tier`.
    static func xpForMerge(creating tier: BlobTier) -> Int { 5 * (tier.rawValue + 1) }

    /// Forge Rank XP for triggering a Supernova.
    static let supernovaXP = 50
}

// MARK: - Forge unlock gates (MATCH 7)

/// What a Forge Rank unlocks. This is the gating DATA MODEL only: the
/// actual jars, backgrounds, and orb skins — and the shop that offers
/// them — are Package C. These rows exist so the rank has visible stakes
/// now and the shop can read one list later.
enum ForgeUnlockKind: String {
    case jar, background, orbSkin

    var label: String {
        switch self {
        case .jar: return "Jar"
        case .background: return "Background"
        case .orbSkin: return "Orb skin"
        }
    }
}

struct ForgeUnlock: Identifiable {
    let id: String
    let name: String
    let kind: ForgeUnlockKind
    let requiredRank: Int
    let blurb: String

    func isUnlocked(atRank rank: Int) -> Bool { rank >= requiredRank }

    /// Short display name for the retention strip: the kind suffix
    /// (" background", " orb skin") is stripped, so "Ember Glow
    /// background" reads as "Ember Glow" and "Frost Jar" stays "Frost
    /// Jar". Package F: the strip's NEXT UNLOCK cell is narrow.
    var shortName: String {
        name.replacingOccurrences(of: " background", with: "")
            .replacingOccurrences(of: " orb skin", with: "")
    }

    static let all: [ForgeUnlock] = [
        ForgeUnlock(id: "jar-ember", name: "Ember Jar", kind: .jar, requiredRank: 2,
                    blurb: "A jar lined with banked coals."),
        ForgeUnlock(id: "background-ember-glow", name: "Ember Glow background", kind: .background,
                    requiredRank: 3, blurb: "The forge burns brighter behind the jar."),
        ForgeUnlock(id: "jar-frost", name: "Frost Jar", kind: .jar, requiredRank: 4,
                    blurb: "Cold glass, same hot merges."),
        ForgeUnlock(id: "skin-molten-gold", name: "Molten Gold orb skin", kind: .orbSkin,
                    requiredRank: 5, blurb: "Every orb poured in gold glass."),
        ForgeUnlock(id: "background-prism-hall", name: "Prism Hall background", kind: .background,
                    requiredRank: 7, blurb: "The forge at full radiance."),
    ]
}

// MARK: - Orb Codex (MATCH 10)

/// One Codex entry: every tier plus the Supernova, the fused variant past
/// Prism. Undiscovered entries show as silhouettes. First discovery pays
/// Embers (and the same amount of Forge Rank XP) once, ever.
enum CodexEntry: String, CaseIterable, Identifiable {
    case spark, droplet, orb, bloom, star, prism, supernova

    var id: String { rawValue }

    /// The tier this entry is, or nil for the Supernova (no tier past Prism).
    /// The CodexEntry case names (droplet/orb/bloom) are String raw
    /// values persisted in UserDefaults — they never change. Only the
    /// BlobTier they map to follows the Package H rename.
    var tier: BlobTier? {
        switch self {
        case .spark: return .spark
        case .droplet: return .ember
        case .orb: return .flame
        case .bloom: return .ruby
        case .star: return .star
        case .prism: return .prism
        case .supernova: return nil
        }
    }

    init?(tier: BlobTier) {
        switch tier {
        case .spark: self = .spark
        case .ember: self = .droplet
        case .flame: self = .orb
        case .ruby: self = .bloom
        case .star: self = .star
        case .prism: self = .prism
        }
    }

    var name: String {
        switch self {
        case .supernova: return "Supernova"
        default: return tier?.name ?? rawValue
        }
    }

    var blurb: String {
        switch self {
        case .spark: return "The first ember. Every run starts here."
        case .droplet: return "Two Sparks, fused into ember glass."
        case .orb: return "Flame glass, humming with heat."
        case .bloom: return "Ruby glass, grown from four merges."
        case .star: return "Violet glass. The jar starts to glow."
        case .prism: return "Radiant white-rainbow glass. The top tier."
        case .supernova: return "Two Prisms, annihilated. The jar goes supernova."
        }
    }

    /// Embers (and XP) paid the first time this entry is discovered.
    var discoveryEmbers: Int {
        switch self {
        case .supernova: return 100
        default: return 10 * ((tier?.rawValue ?? 0) + 1)
        }
    }
}

// MARK: - Quests (MATCH 9)

/// What a quest counts. Single-run kinds count the whole run's stats
/// (quests are only evaluated when a run ends); lifetime kinds count
/// total merges across all runs.
enum QuestKind: Codable, Equatable {
    case mergesInRun(count: Int)
    case mergesOfTierInRun(tier: BlobTier, count: Int)
    case prismsInRun(count: Int)
    case supernovasInRun(count: Int)
    case scoreInRun(target: Int)
    case maxChainInRun(chain: Int)
    case mergesOfTierTotal(tier: BlobTier, count: Int)
    case prismsTotal(count: Int)

    /// Target number shown on the progress bar.
    var target: Int {
        switch self {
        case .mergesInRun(let count): return count
        case .mergesOfTierInRun(_, let count): return count
        case .prismsInRun(let count): return count
        case .supernovasInRun(let count): return count
        case .scoreInRun(let target): return target
        case .maxChainInRun(let chain): return chain
        case .mergesOfTierTotal(_, let count): return count
        case .prismsTotal(let count): return count
        }
    }

    /// True when progress is allowed to span runs.
    var isLifetime: Bool {
        switch self {
        case .mergesOfTierTotal, .prismsTotal: return true
        default: return false
        }
    }

    /// Short unit for the retention strip ("6/8 merges", "12,450/15,000
    /// pts"). Package F: the strip shows the first incomplete quest as
    /// a compact "progress/target unit" value.
    var shortUnit: String {
        switch self {
        case .mergesInRun: return "merges"
        case .mergesOfTierInRun(let tier, _): return "\(tier.name.lowercased())s"
        case .prismsInRun: return "prisms"
        case .supernovasInRun: return "novas"
        case .scoreInRun: return "pts"
        case .maxChainInRun: return "chain"
        case .mergesOfTierTotal(let tier, _): return "\(tier.name.lowercased())s"
        case .prismsTotal: return "prisms"
        }
    }
}

/// One quest definition. Three are always active; completing one pays out
/// and rolls a replacement from the pool so three stay active.
struct QuestDefinition: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let kind: QuestKind
    let emberReward: Int
    let xpReward: Int

    var target: Int { kind.target }

    /// Short unit for the retention strip ("6/8 merges"). See QuestKind.
    var shortUnit: String { kind.shortUnit }

    static func byID(_ id: String) -> QuestDefinition? {
        all.first { $0.id == id }
    }

    /// The three quests a new player starts with. MATCH 19 audit
    /// (Package D): "Reach Prism 3 times in one run" was the hardest
    /// starter — three full tier ladders in a single run is an expert
    /// run, not a first-session goal. It stays in the pool as a later
    /// roll; the starter is now one Prism in a run, the natural
    /// first-Prism goal, completable in one or two normal runs.
    static let initialIDs = ["merge-5-flames", "prism-1-in-run", "score-10000-in-run"]

    static let all: [QuestDefinition] = [
        QuestDefinition(id: "merge-5-flames", title: "Merge 5 Flames",
                        detail: "Merge any 5 orbs in one run.",
                        kind: .mergesInRun(count: 5), emberReward: 25, xpReward: 25),
        QuestDefinition(id: "prism-3-in-run", title: "Reach Prism 3 times in one run",
                        detail: "Create a Prism 3 times in a single run.",
                        kind: .prismsInRun(count: 3), emberReward: 50, xpReward: 50),
        QuestDefinition(id: "score-10000-in-run", title: "Score 10,000 in one run",
                        detail: "Score 10,000 points before the jar overflows.",
                        kind: .scoreInRun(target: 10_000), emberReward: 100, xpReward: 100),
        QuestDefinition(id: "merge-20-in-run", title: "Merge 20 orbs in one run",
                        detail: "Merge any 20 orbs in a single run.",
                        kind: .mergesInRun(count: 20), emberReward: 50, xpReward: 50),
        QuestDefinition(id: "create-10-droplets-in-run", title: "Create 10 Embers",
                        detail: "Fuse 10 pairs of Sparks in a single run.",
                        kind: .mergesOfTierInRun(tier: .ember, count: 10), emberReward: 25, xpReward: 25),
        QuestDefinition(id: "merge-5-blooms-in-run", title: "Merge 5 Rubies in one run",
                        detail: "Create a Ruby 5 times in a single run.",
                        kind: .mergesOfTierInRun(tier: .ruby, count: 5), emberReward: 50, xpReward: 50),
        QuestDefinition(id: "star-5-in-run", title: "Reach Violet 5 times in one run",
                        detail: "Create a Violet 5 times in a single run.",
                        kind: .mergesOfTierInRun(tier: .star, count: 5), emberReward: 50, xpReward: 50),
        QuestDefinition(id: "score-5000-in-run", title: "Score 5,000 in one run",
                        detail: "Score 5,000 points before the jar overflows.",
                        kind: .scoreInRun(target: 5_000), emberReward: 50, xpReward: 50),
        // MATCH 19 audit (Package D): this was "Score 25,000 in one run".
        // 25,000 is the second-highest score milestone — an expert run of
        // 10+ careful minutes near overflow, not a quest completable in
        // one or two normal runs. 15,000 sits between the 10k starter and
        // the 25k milestone and completes in one good ~5-minute run. The
        // 25k target lives on as a milestone, not as a routine quest.
        QuestDefinition(id: "score-15000-in-run", title: "Score 15,000 in one run",
                        detail: "Score 15,000 points before the jar overflows.",
                        kind: .scoreInRun(target: 15_000), emberReward: 100, xpReward: 100),
        QuestDefinition(id: "supernova-1-in-run", title: "Trigger a Supernova",
                        detail: "Merge two Prisms in a single run.",
                        kind: .supernovasInRun(count: 1), emberReward: 100, xpReward: 100),
        QuestDefinition(id: "chain-5-in-run", title: "Reach a ×5 chain",
                        detail: "Chain 5 merges inside the combo window.",
                        kind: .maxChainInRun(chain: 5), emberReward: 50, xpReward: 50),
        QuestDefinition(id: "prism-1-in-run", title: "Reach Prism in one run",
                        detail: "Create a Prism before the jar overflows.",
                        kind: .mergesOfTierInRun(tier: .prism, count: 1), emberReward: 25, xpReward: 25),
        QuestDefinition(id: "score-1000-in-run", title: "Score 1,000 in one run",
                        detail: "Score 1,000 points before the jar overflows.",
                        kind: .scoreInRun(target: 1_000), emberReward: 25, xpReward: 25),
        QuestDefinition(id: "create-100-droplets-total", title: "Create 100 Embers",
                        detail: "Fuse 100 pairs of Sparks across all runs.",
                        kind: .mergesOfTierTotal(tier: .ember, count: 100), emberReward: 50, xpReward: 50),
        QuestDefinition(id: "prisms-10-total", title: "Reach Prism 10 times",
                        detail: "Create a Prism 10 times across all runs.",
                        kind: .prismsTotal(count: 10), emberReward: 100, xpReward: 100),
    ]

    /// A replacement quest: any definition not in `excluding`, except a
    /// lifetime quest the player has already reached the target of —
    /// rolling one in would complete it for free at the next settle
    /// without the player doing anything new. Falls back to single-run
    /// definitions not currently active (excluding only the active IDs,
    /// as before) so the list never runs dry.
    static func randomReplacement(
        excluding excludedIDs: [String],
        activeIDs: [String],
        lifetimeProgress: (QuestDefinition) -> Int = { _ in 0 }
    ) -> QuestDefinition? {
        let excluded = Set(excludedIDs)
        let candidates = all.filter { !excluded.contains($0.id) }
        let fresh = candidates.filter { definition in
            !definition.kind.isLifetime || lifetimeProgress(definition) < definition.target
        }
        if let pick = fresh.randomElement() { return pick }
        let active = Set(activeIDs)
        return all.filter { !$0.kind.isLifetime && !active.contains($0.id) }.randomElement()
    }
}

/// One active quest: its definition plus progress. Progress is refreshed
/// at run end from the run's stats (single-run quests) or lifetime totals
/// (lifetime quests), and reset on restart for single-run quests.
struct QuestInstance: Codable, Identifiable, Equatable {
    var definitionID: String
    var progress: Int

    var id: String { definitionID }

    var definition: QuestDefinition? { QuestDefinition.byID(definitionID) }

    init(definitionID: String, progress: Int = 0) {
        self.definitionID = definitionID
        self.progress = progress
    }
}

/// Lifetime merge counts, for lifetime quests. Keyed by tier raw value.
/// Supernovas are counted separately: two Prisms annihilating creates no
/// tier, so it never lands in mergesByTier.
struct LifetimeQuestStats: Codable {
    var mergesByTier: [Int: Int] = [:]
    /// Added in Package C; defaults to 0 for saves written before it existed.
    var lifetimeSupernovas: Int = 0

    var prisms: Int { mergesByTier[BlobTier.prism.rawValue] ?? 0 }
}
