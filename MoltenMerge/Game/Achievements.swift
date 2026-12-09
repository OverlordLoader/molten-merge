import Foundation

// MARK: - Achievements (MATCH 17)

/// Lifetime totals the achievement list reads. Built by the view model from
/// persisted state so the definitions stay pure and testable.
struct AchievementStats {
    var totalMerges = 0
    var totalPrisms = 0
    var totalSupernovas = 0
    var maxChainEver = 0
    var codexDiscovered = 0
    var forgeRank = 1
    var dailyStreak = 0
    var dailyDaysPlayed = 0
    var bestDailyScore = 0
    var toolsEarnedEver = 0
    var bombEarnedEver = false
    var shopPurchases = 0
    var forgePiecesOwned = 0
    var eventSetsCompleted = 0
    /// Best Rush score ever (0 = no Rush run yet) and best Rescue clear
    /// time in seconds (0 = never cleared). Package D: MATCH 18.
    var bestRushScore = 0
    var bestRescueTime: TimeInterval = 0
}

/// One achievement: a named feat, its Ember + XP reward (paid once, ever,
/// when it unlocks), and the condition on lifetime stats. Feats already paid
/// by milestones or Codex discovery (first Prism, first Supernova) are NOT
/// repeated here — achievements cover the axes those systems don't.
struct Achievement: Identifiable {
    let id: String
    let title: String
    let detail: String
    let emberReward: Int
    let xpReward: Int
    let isUnlocked: (AchievementStats) -> Bool

    /// Progress text for the list, e.g. "12 / 25". Nil when the feat is
    /// binary (earn it once) rather than counted.
    let progressText: (AchievementStats) -> String?

    static let all: [Achievement] = [
        Achievement(id: "supernova-5-total", title: "Supernova ×5",
                    detail: "Trigger 5 Supernovas across all runs.",
                    emberReward: 100, xpReward: 100,
                    isUnlocked: { $0.totalSupernovas >= 5 },
                    progressText: { "\($0.totalSupernovas) / 5" }),
        Achievement(id: "prism-25-total", title: "Prism Smith",
                    detail: "Create 25 Prisms across all runs.",
                    emberReward: 100, xpReward: 100,
                    isUnlocked: { $0.totalPrisms >= 25 },
                    progressText: { "\($0.totalPrisms) / 25" }),
        Achievement(id: "merges-100-total", title: "Century of Merges",
                    detail: "Merge 100 orbs across all runs.",
                    emberReward: 25, xpReward: 25,
                    isUnlocked: { $0.totalMerges >= 100 },
                    progressText: { "\($0.totalMerges) / 100" }),
        Achievement(id: "merges-1000-total", title: "Merge Master",
                    detail: "Merge 1,000 orbs across all runs.",
                    emberReward: 100, xpReward: 100,
                    isUnlocked: { $0.totalMerges >= 1000 },
                    progressText: { "\($0.totalMerges) / 1,000" }),
        Achievement(id: "chain-8", title: "Chain ×8",
                    detail: "Reach a ×8 chain in one run.",
                    emberReward: 75, xpReward: 75,
                    isUnlocked: { $0.maxChainEver >= 8 },
                    progressText: { "\($0.maxChainEver) / 8" }),
        Achievement(id: "chain-12", title: "Chain ×12",
                    detail: "Reach a ×12 chain in one run.",
                    emberReward: 150, xpReward: 150,
                    isUnlocked: { $0.maxChainEver >= 12 },
                    progressText: { "\($0.maxChainEver) / 12" }),
        Achievement(id: "streak-7", title: "Week of Fire",
                    detail: "Complete the Daily Challenge 7 days in a row.",
                    emberReward: 150, xpReward: 150,
                    isUnlocked: { $0.dailyStreak >= 7 },
                    progressText: { "\($0.dailyStreak) / 7 days" }),
        Achievement(id: "codex-complete", title: "Codex Complete",
                    detail: "Discover every entry in the Orb Codex.",
                    emberReward: 200, xpReward: 200,
                    isUnlocked: { $0.codexDiscovered >= CodexEntry.allCases.count },
                    progressText: { "\($0.codexDiscovered) / \(CodexEntry.allCases.count)" }),
        Achievement(id: "forge-rank-5", title: "Steel Rank",
                    detail: "Reach Forge Rank 5.",
                    emberReward: 100, xpReward: 100,
                    isUnlocked: { $0.forgeRank >= 5 },
                    progressText: { "Rank \($0.forgeRank) / 5" }),
        Achievement(id: "first-tool", title: "Toolbelt",
                    detail: "Earn a jar tool by playing.",
                    emberReward: 25, xpReward: 25,
                    isUnlocked: { $0.toolsEarnedEver >= 1 },
                    progressText: { _ in nil }),
        Achievement(id: "bomb-earned", title: "Prism Breaker",
                    detail: "Earn a Bomb from a Supernova.",
                    emberReward: 50, xpReward: 50,
                    isUnlocked: { $0.bombEarnedEver },
                    progressText: { _ in nil }),
        Achievement(id: "shop-first-buy", title: "First Fitting",
                    detail: "Buy a cosmetic in the shop.",
                    emberReward: 50, xpReward: 50,
                    isUnlocked: { $0.shopPurchases >= 1 },
                    progressText: { _ in nil }),
        Achievement(id: "forge-restored", title: "Forge Restored",
                    detail: "Restore all six Forge pieces.",
                    emberReward: 250, xpReward: 250,
                    isUnlocked: { $0.forgePiecesOwned >= ForgePiece.all.count },
                    progressText: { "\($0.forgePiecesOwned) / \(ForgePiece.all.count)" }),
        Achievement(id: "event-complete", title: "Event Smith",
                    detail: "Complete a weekly event set.",
                    emberReward: 100, xpReward: 100,
                    isUnlocked: { $0.eventSetsCompleted >= 1 },
                    progressText: { _ in nil }),
        Achievement(id: "daily-10000", title: "Daily 10K",
                    detail: "Score 10,000 in a Daily Challenge run.",
                    emberReward: 75, xpReward: 75,
                    isUnlocked: { $0.bestDailyScore >= 10_000 },
                    progressText: { "\($0.bestDailyScore) / 10,000" }),
        Achievement(id: "daily-3-days", title: "Daily Regular",
                    detail: "Play the Daily Challenge on 3 different days.",
                    emberReward: 50, xpReward: 50,
                    isUnlocked: { $0.dailyDaysPlayed >= 3 },
                    progressText: { "\($0.dailyDaysPlayed) / 3 days" }),
        // Package D (MATCH 18): time-based Rescue achievements, in My
        // Suika's lenient Rescue ladder (under 3/4/5 min) scaled to our
        // 13-orb pile, plus a Rush score feat. A best time of 0 means the
        // jar was never cleared — it must never unlock on "no time".
        Achievement(id: "rescue-3min", title: "Rescue Crew",
                    detail: "Clear the Rescue jar in under 3 minutes.",
                    emberReward: 50, xpReward: 50,
                    isUnlocked: { $0.bestRescueTime > 0 && $0.bestRescueTime < 180 },
                    progressText: { $0.bestRescueTime > 0 ? "Best \(formatRescueTime($0.bestRescueTime))" : "Not cleared yet" }),
        Achievement(id: "rescue-90s", title: "Rescue Ace",
                    detail: "Clear the Rescue jar in under 90 seconds.",
                    emberReward: 100, xpReward: 100,
                    isUnlocked: { $0.bestRescueTime > 0 && $0.bestRescueTime < 90 },
                    progressText: { $0.bestRescueTime > 0 ? "Best \(formatRescueTime($0.bestRescueTime))" : "Not cleared yet" }),
        Achievement(id: "rush-5000", title: "Rush 5K",
                    detail: "Score 5,000 in a single Rush run.",
                    emberReward: 75, xpReward: 75,
                    isUnlocked: { $0.bestRushScore >= 5_000 },
                    progressText: { "\($0.bestRushScore) / 5,000" }),
    ]

    static func byID(_ id: String) -> Achievement? {
        all.first { $0.id == id }
    }
}
