import Foundation

// MARK: - Weekly themed events (MATCH 15)

/// One themed week at a time. The theme rotates by ISO week number (even
/// weeks burn, odd weeks freeze) so everyone plays the same event. Events
/// are playable inside the normal endless loop — no energy-gated event
/// board. Each week has three event quests; completing all three unlocks
/// that week's limited orb skin and pays the event-set reward.
enum WeeklyTheme: String, CaseIterable {
    case ember
    case frost

    var title: String {
        switch self {
        case .ember: return "Ember Week"
        case .frost: return "Frost Week"
        }
    }

    var blurb: String {
        switch self {
        case .ember: return "The forge burns hotter. Chase big scores and Supernovas."
        case .frost: return "Cold glass, same hot merges. Prisms pay the week."
        }
    }

    /// The limited orb skin this week's set unlocks.
    var limitedSkinID: String {
        switch self {
        case .ember: return "skin-emberflare"
        case .frost: return "skin-frostbite"
        }
    }
}

/// What an event quest counts. Single-run kinds read the run that just
/// ended; weekly kinds read totals banked across the whole week.
enum EventQuestKind {
    case scoreInRun(target: Int)
    case maxChainInRun(chain: Int)
    case mergesThisWeek(count: Int)
    case supernovasThisWeek(count: Int)
    case prismsThisWeek(count: Int)

    var target: Int {
        switch self {
        case .scoreInRun(let target): return target
        case .maxChainInRun(let chain): return chain
        case .mergesThisWeek(let count): return count
        case .supernovasThisWeek(let count): return count
        case .prismsThisWeek(let count): return count
        }
    }
}

struct EventQuest: Identifiable {
    let id: String
    let title: String
    let detail: String
    let kind: EventQuestKind
    let emberReward: Int
    let xpReward: Int

    var target: Int { kind.target }
}

/// Weekly totals banked across runs, keyed by ISO week so they reset when
/// the week rolls over. Persisted as JSON.
struct WeeklyTotals: Codable {
    var weekKey: String
    var merges: Int = 0
    var supernovas: Int = 0
    var prisms: Int = 0
}

/// Which event quests are done this week, and whether the set reward
/// (limited skin + event-set count) was already paid. Persisted as JSON.
struct EventCompletionState: Codable {
    var weekKey: String
    var completedIDs: [String] = []
    var setRewarded: Bool = false
}

enum WeeklyEvent {
    private static var isoCalendar: Calendar {
        Calendar(identifier: .iso8601)
    }

    /// ISO week number (1...53) for a date.
    static func weekNumber(for date: Date) -> Int {
        isoCalendar.component(.weekOfYear, from: date)
    }

    /// "yyyy-Www" for a date, e.g. 2026-W50.
    static func weekKey(for date: Date) -> String {
        let year = isoCalendar.component(.yearForWeekOfYear, from: date)
        return String(format: "%04d-W%02d", year, weekNumber(for: date))
    }

    /// Even ISO weeks burn, odd weeks freeze.
    static func theme(forWeekNumber week: Int) -> WeeklyTheme {
        week % 2 == 0 ? .ember : .frost
    }

    static func theme(for date: Date) -> WeeklyTheme {
        theme(forWeekNumber: weekNumber(for: date))
    }

    /// The three event quests for a theme. Rewards match quest scale:
    /// 50 for a week's grind, 100 for the hard single-run feat.
    static func quests(for theme: WeeklyTheme) -> [EventQuest] {
        switch theme {
        case .ember:
            return [
                EventQuest(id: "ember-score-15000", title: "Score 15,000 in one run",
                           detail: "Score 15,000 points before the jar overflows.",
                           kind: .scoreInRun(target: 15_000), emberReward: 100, xpReward: 100),
                EventQuest(id: "ember-supernova-2", title: "Trigger 2 Supernovas this week",
                           detail: "Merge two pairs of Prisms across the week.",
                           kind: .supernovasThisWeek(count: 2), emberReward: 50, xpReward: 50),
                EventQuest(id: "ember-merge-150", title: "Merge 150 orbs this week",
                           detail: "Merge any 150 orbs across the week.",
                           kind: .mergesThisWeek(count: 150), emberReward: 50, xpReward: 50),
            ]
        case .frost:
            return [
                EventQuest(id: "frost-score-10000", title: "Score 10,000 in one run",
                           detail: "Score 10,000 points before the jar overflows.",
                           kind: .scoreInRun(target: 10_000), emberReward: 50, xpReward: 50),
                EventQuest(id: "frost-prism-10", title: "Create 10 Prisms this week",
                           detail: "Create a Prism 10 times across the week.",
                           kind: .prismsThisWeek(count: 10), emberReward: 100, xpReward: 100),
                EventQuest(id: "frost-chain-8", title: "Reach a ×8 chain",
                           detail: "Chain 8 merges inside the combo window.",
                           kind: .maxChainInRun(chain: 8), emberReward: 50, xpReward: 50),
            ]
        }
    }
}
