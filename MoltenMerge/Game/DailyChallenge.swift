import Foundation

// MARK: - Seeded drops (MATCH 13: Daily Challenge)

/// Deterministic RNG for the Daily Challenge: the same seed deals the same
/// drop sequence for everyone. xorshift64star; tiers come from
/// BlobTier.dropWeights — the same table production drops use — so a
/// daily run is no easier or harder than a Classic run by distribution.
struct SeededRNG {
    private var state: UInt64

    init(seed: UInt64) {
        // Zero is a fixed point for xorshift; fold it away.
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    /// Exact internal state after the draws made so far, for
    /// the v2 run snapshot. Restoring this (never re-seeding)
    /// is what makes a relaunched Daily CONTINUE its sequence
    /// instead of replaying it from the first orb.
    var currentState: UInt64 { state }

    init(restoringState restored: UInt64) {
        state = restored == 0 ? 0x9E3779B97F4A7C15 : restored
    }

    mutating func next() -> UInt64 {
        var x = state
        x ^= x >> 12
        x ^= x << 25
        x ^= x >> 27
        state = x
        return x &* 0x2545F4914F6CDD1D
    }

    /// Next drop tier, from BlobTier.dropWeights (single source).
    mutating func nextTier() -> BlobTier {
        BlobTier.dropTier(forRoll: Double(next() % 10_000) / 10_000)
    }

    /// Next drop tier under an authored level's drop weights
    /// (r23 phase B). Same seeded roll, level mix — a daily run
    /// on a non-Classic level stays reproducible.
    mutating func nextTier(
        weights: [(tier: BlobTier, weight: Double)]) -> BlobTier {
        let roll = Double(next() % 10_000) / 10_000
        var cumulative = 0.0
        for entry in weights {
            cumulative += entry.weight
            if roll < cumulative { return entry.tier }
        }
        return weights[weights.count - 1].tier
    }
}

// MARK: - Daily Challenge (MATCH 13)

/// One seeded run per day, same for everyone, with a streak. A daily run is
/// still endless until the jar overflows — the seed only fixes the drop
/// order. Only the day's BEST score counts; replaying the same day never
/// lowers it. Streak counts consecutive days with a completed daily run.
/// Every 7th day in a row pays a +100 Ember bonus.
enum DailyChallenge {
    /// UTC calendar: the daily flips at midnight UTC for everyone.
    static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    /// "yyyy-MM-dd" in UTC — the day's key for seeds, results, and streaks.
    static func dateKey(for date: Date) -> String {
        let c = utcCalendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Today's key.
    static func todayKey() -> String { dateKey(for: Date()) }

    /// FNV-1a 64-bit hash of the date key. Same date -> same seed, everywhere.
    static func seed(forDateKey key: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }
        return hash
    }

    static func seed(for date: Date) -> UInt64 { seed(forDateKey: dateKey(for: date)) }

    /// The date key for the day before `key`. Returns nil for a malformed key.
    static func previousDayKey(before key: String) -> String? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = utcCalendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let previous = utcCalendar.date(byAdding: .day, value: -1, to: date)
        else { return nil }
        return dateKey(for: previous)
    }

    /// Streak after completing a daily run today. Same-day replays keep the
    /// streak; yesterday keeps it climbing; any missed day restarts at 1.
    static func streakAfter(lastPlayedKey: String?, currentStreak: Int, todayKey: String) -> Int {
        guard let last = lastPlayedKey else { return 1 }
        if last == todayKey { return max(currentStreak, 1) }
        if previousDayKey(before: todayKey) == last { return currentStreak + 1 }
        return 1
    }

    /// Embers paid when a streak lands on a multiple of 7.
    static let streakWeekBonus = 100
}
