import SwiftUI
import SpriteKit

/// Bridges the SpriteKit scene and SwiftUI. Owns score/best/run state and
/// forwards taps into the scene. All scene callbacks arrive on the main thread.
@MainActor
final class GameViewModel: ObservableObject, MergeSceneDelegate {
    @Published var recoveryNotice: String?
    @Published var score = 0
    @Published var best: Int
    @Published var currentTier: BlobTier = .spark
    @Published var nextTier: BlobTier = .droplet
    /// Live cascade multiplier: 1 = single merge, 2+ = chain, 0 = no chain.
    @Published var combo = 0
    /// Lifetime named milestones (first Prism / Supernova / score targets).
    /// Never resets on restart; persists one boolean per milestone.
    @Published var achievedMilestones: Set<ScoreMilestone> = []
    /// Embers balance: soft currency earned by play only, never bought.
    @Published var embers = 0
    @Published var lifetimeEmbersEarned = 0
    /// Lifetime Forge Rank XP.
    @Published var forgeXP = 0
    /// Discovered Codex entries, by CodexEntry raw value.
    @Published var discoveredCodex: Set<String> = []
    /// The three always-active quests.
    @Published var activeQuests: [QuestInstance] = []
    /// Embers earned during the current run, for the game-over screen.
    @Published var lastRunEmbersEarned = 0
    /// Quests completed when this run ended, for the game-over screen.
    @Published var lastRunCompletedQuests: [QuestDefinition] = []
    /// Codex entries first discovered during this run, for game-over.
    @Published var newlyDiscoveredThisRun: [CodexEntry] = []
    /// Achievements first unlocked during this run, for the game-over screen.
    @Published var newAchievementsThisRun: [Achievement] = []
    /// Forge Rank-up during this run: (from, to), for the game-over screen.
    @Published var rankUpThisRun: (from: Int, to: Int)?
    // MARK: - Package C state (MATCH 11-17 + earned jar tools)
    /// Cosmetics owned with Embers or event play, by shop item id.
    @Published var ownedCosmetics: Set<String> = []
    /// Equipped shop jar / background, by shop item id (nil = Classic).
    @Published var equippedJarID: String?
    @Published var equippedBackgroundID: String?
    /// Cosmetics bought in the shop (event skins are earned, not bought).
    @Published var shopPurchaseCount = 0
    /// Forge pieces restored with Embers, by piece id.
    @Published var forgePiecesOwned: Set<String> = []
    /// Daily Challenge: best score per UTC date key, current streak, and
    /// the last day a daily run was completed.
    @Published var dailyResults: [String: Int] = [:]
    @Published var dailyStreak = 0
    @Published var dailyLastPlayedKey: String?
    /// True while playing today's seeded Daily Challenge run.
    @Published var isDailyRun = false
    /// Seed for the current daily run (0 when not a daily run).
    var dailySeed: UInt64 = 0
    /// This week's banked totals (merges / Supernovas / Prisms).
    /// Defaulted here so init may call self methods (e.g. persistQuests)
    /// before the saved totals are loaded below.
    var weeklyTotals: WeeklyTotals = WeeklyTotals(weekKey: WeeklyEvent.weekKey(for: Date()))
    /// This week's event-quest completions and set-reward state.
    private var eventCompletion: EventCompletionState = EventCompletionState(weekKey: WeeklyEvent.weekKey(for: Date()))
    /// Weekly event sets completed, lifetime.
    @Published var eventSetsCompleted = 0
    /// Achievements unlocked, by achievement id.
    @Published var unlockedAchievements: Set<String> = []
    /// Jar tools earned in the current run, and the ones already used.
    /// At most one of each per run; unused tools are lost on restart.
    @Published var earnedTools: Set<JarTool> = []
    @Published var usedTools: Set<JarTool> = []
    /// Tools earned across all runs, by tool raw value.
    private var toolsEarnedEver: Set<String> = []
    /// Best chain ever reached, across runs.
    private var maxChainEver = 0
    /// Forge sheet (the between-runs surface). Pauses the scene like
    /// Settings; never opens unprompted, never during a run's play.
    @Published var showForge = false {
        didSet { updateSuspension(); saveRun() }
    }

    /// The single sheet the app may present. Settings and Forge share one
    /// `.sheet(item:)` modifier (see GameView): iOS presents only one
    /// sheet per view, so a second `.sheet(isPresented:)` modifier leaves
    /// the Forge sheet unpresented on iOS 18 while its flag stays true —
    /// and the failed presentation leaves the SpriteKit scene blank grey
    /// behind the HUD. Both flags route through this one item instead.
    enum ActiveSheet: Identifiable {
        case settings, forge
        var id: Self { self }
    }

    /// Which sheet is up, if any. Settings wins when both flags are set —
    /// the same precedence the two-modifier layout gave the first sheet.
    var activeSheet: ActiveSheet? {
        if showSettings { return .settings }
        if showForge { return .forge }
        return nil
    }

    /// Applies a sheet change from the single `.sheet(item:)` binding:
    /// dismissal (nil) clears both flags; selecting a sheet sets its flag.
    /// The flags stay the source of truth for suspension (updateSuspension
    /// reads them, not this property).
    func setActiveSheet(_ sheet: ActiveSheet?) {
        switch sheet {
        case .settings: showSettings = true
        case .forge: showForge = true
        case nil:
            showSettings = false
            showForge = false
        }
    }
    /// Current Forge Rank from lifetime XP.
    var forgeRank: Int { ForgeRank.rank(forLifetimeXP: forgeXP) }
    var forgeRankProgress: (rank: Int, intoRank: Int, needed: Int) {
        ForgeRank.progress(forLifetimeXP: forgeXP)
    }
    /// This run's merge stats, for quest progress. Reset on restart.
    private var runMerges = 0
    private var runMergesByTier: [BlobTier: Int] = [:]
    private var runPrisms = 0
    private var runSupernovas = 0
    private var runMaxChain = 0
    /// Score already settled for Embers/XP this run; a Continued run
    /// settles twice, so only the score delta pays the second time.
    private var lastSettledScore = 0
    private var settledThisRun = false
    /// Settle-once guard per game over; cleared by Continue.
    private var settledForCurrentGameOver = false
    private var rankAtRunStart = 1
    private var lifetimeQuestStats = LifetimeQuestStats()
    @Published var isGameOver = false
    @Published var isNewBest = false
    @Published var showSettings = false {
        didSet { updateSuspension(); saveRun() }
    }
    @Published var appActive = true
    private let defaults: UserDefaults
    private let saveKey = "moltenmerge.run.v1"
    private var pendingSnapshot: RunSnapshot?
    @Published var continueUsed = false

    private var scene: MergeScene?
    private var sceneSize: CGSize = .zero

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        best = defaults.integer(forKey: MergeGame.bestScoreKey)
        achievedMilestones = Set(ScoreMilestone.allCases.filter { defaults.bool(forKey: $0.persistenceKey) })
        embers = defaults.integer(forKey: MergeGame.embersKey)
        lifetimeEmbersEarned = defaults.integer(forKey: MergeGame.lifetimeEmbersKey)
        forgeXP = defaults.integer(forKey: MergeGame.forgeXPKey)
        if let data = defaults.data(forKey: MergeGame.codexKey),
           let saved = try? JSONDecoder().decode([String].self, from: data) {
            discoveredCodex = Set(saved)
        }
        if let data = defaults.data(forKey: MergeGame.questsKey),
           let saved = try? JSONDecoder().decode([QuestInstance].self, from: data), !saved.isEmpty {
            activeQuests = saved
        } else {
            activeQuests = QuestDefinition.initialIDs.map { QuestInstance(definitionID: $0) }
            persistQuests()
        }
        if let data = defaults.data(forKey: MergeGame.lifetimeQuestStatsKey),
           let saved = try? JSONDecoder().decode(LifetimeQuestStats.self, from: data) {
            lifetimeQuestStats = saved
        }
        // Package C: Forge restoration, shop, daily, events, achievements,
        // jar tools. Every load tolerates a missing key (fresh install or
        // a save from before this package existed).
        if let data = defaults.data(forKey: MergeGame.cosmeticsOwnedKey),
           let saved = try? JSONDecoder().decode([String].self, from: data) {
            ownedCosmetics = Set(saved)
        }
        equippedJarID = defaults.string(forKey: MergeGame.equippedJarKey)
        equippedBackgroundID = defaults.string(forKey: MergeGame.equippedBackgroundKey)
        shopPurchaseCount = defaults.integer(forKey: MergeGame.shopPurchaseCountKey)
        if let data = defaults.data(forKey: MergeGame.forgePiecesKey),
           let saved = try? JSONDecoder().decode([String].self, from: data) {
            forgePiecesOwned = Set(saved)
        }
        if let data = defaults.data(forKey: MergeGame.dailyResultsKey),
           let saved = try? JSONDecoder().decode([String: Int].self, from: data) {
            dailyResults = saved
        }
        dailyStreak = defaults.integer(forKey: MergeGame.dailyStreakKey)
        dailyLastPlayedKey = defaults.string(forKey: MergeGame.dailyLastPlayedKey)
        if let data = defaults.data(forKey: MergeGame.achievementsKey),
           let saved = try? JSONDecoder().decode([String].self, from: data) {
            unlockedAchievements = Set(saved)
        }
        if let data = defaults.data(forKey: MergeGame.toolsEarnedEverKey),
           let saved = try? JSONDecoder().decode([String].self, from: data) {
            toolsEarnedEver = Set(saved)
        }
        eventSetsCompleted = defaults.integer(forKey: MergeGame.eventSetsCompletedKey)
        maxChainEver = defaults.integer(forKey: MergeGame.maxChainEverKey)
        weeklyTotals = WeeklyTotals(weekKey: WeeklyEvent.weekKey(for: Date()))
        if let data = defaults.data(forKey: MergeGame.weeklyTotalsKey),
           let saved = try? JSONDecoder().decode(WeeklyTotals.self, from: data) {
            weeklyTotals = saved
        }
        eventCompletion = EventCompletionState(weekKey: WeeklyEvent.weekKey(for: Date()))
        if let data = defaults.data(forKey: MergeGame.eventCompletedKey),
           let saved = try? JSONDecoder().decode(EventCompletionState.self, from: data) {
            eventCompletion = saved
        }
        ensureCurrentWeek()
        lastSettledScore = defaults.integer(forKey: MergeGame.settledScoreKey)
        rankAtRunStart = ForgeRank.rank(forLifetimeXP: forgeXP)
        // Spark is the drop orb from the first run: discovered on arrival.
        discover(.spark)
        if let data = defaults.data(forKey: saveKey),
           let saved = try? JSONDecoder().decode(RunSnapshot.self, from: data), saved.isValid {
            pendingSnapshot = saved
            score = saved.score
            isGameOver = saved.gameOver
            continueUsed = saved.continueUsed
            isNewBest = saved.isNewBest
            currentTier = saved.current
            nextTier = saved.next
        } else if let data = defaults.data(forKey: saveKey) {
            defaults.set(data, forKey: "moltenmerge.run.rejected")
            recoveryNotice = "Your last run could not be restored. Your best score and preferences are safe. A new run is ready."
        }
    }

    func setAppActive(_ active: Bool) {
        appActive = active
        updateSuspension()
        if !active { saveRun() }
    }

    private func updateSuspension() {
        scene?.setSuspended(showSettings || showForge || !appActive)
    }

    func saveRun() {
        guard let scene else { return }
        let saved = scene.snapshot(continueUsed: continueUsed, isNewBest: isNewBest)
        if saved.isValid, let data = try? JSONEncoder().encode(saved) {
            defaults.set(data, forKey: saveKey)
        }
    }

    /// Returns the (cached) scene for this view size, creating it on first call.
    func scene(for size: CGSize) -> MergeScene {
        if let scene {
            if sceneSize != size {
                scene.resizePreservingRun(to: size)
                sceneSize = size
            }
            return scene
        }
        let scene = MergeScene(size: size)
        scene.scaleMode = .resizeFill
        scene.theme = StoreManager.shared.selectedTheme
        self.scene = scene
        self.sceneSize = size
        scene.prepareIfNeeded()
        scene.setDailySeed(isDailyRun ? dailySeed : nil)
        scene.applyCosmetics(
            jarTint: Cosmetics.jarTint(forEquippedJarID: equippedJarID),
            backgroundStyle: Cosmetics.backgroundStyle(forEquippedBackgroundID: equippedBackgroundID),
            glowLevel: forgePiecesOwned.count)
        if let saved = pendingSnapshot {
            scene.restore(saved)
            isNewBest = saved.isNewBest
            pendingSnapshot = nil
        }
        scene.gameDelegate = self
        updateSuspension()
        return scene
    }

    /// Drops a blob at a SwiftUI view point (origin top-left).
    func drop(at point: CGPoint, in size: CGSize) {
        guard !isGameOver, !showSettings, !showForge, appActive else { return }
        scene?.dropBlob(atX: point.x)
    }

    /// Moves the drop guide line without dropping (drag-aim).
    func aim(at point: CGPoint, in size: CGSize) {
        guard !isGameOver, !showSettings, !showForge, appActive else { return }
        scene?.setAimX(point.x)
    }

    /// Records a lifetime milestone the first time it happens. Persists
    /// immediately; restart never clears it. First achievement pays Embers
    /// (and the same Forge Rank XP) once, ever.
    func markMilestone(_ milestone: ScoreMilestone) {
        guard !achievedMilestones.contains(milestone) else { return }
        achievedMilestones.insert(milestone)
        defaults.set(true, forKey: milestone.persistenceKey)
        grant(embers: milestone.emberReward, xp: milestone.emberReward)
    }

    /// Next unachieved target, in spec order, or nil when all are cleared.
    var nextMilestone: ScoreMilestone? {
        ScoreMilestone.allCases.first { !achievedMilestones.contains($0) }
    }

    // MARK: - Retention: Embers, Forge Rank, quests, Codex (MATCH 7-10)

    /// Awards Embers and/or Forge Rank XP, persisting immediately. Every
    /// award also counts toward this run's game-over total.
    private func grant(embers amount: Int, xp: Int) {
        guard amount > 0 || xp > 0 else { return }
        embers += amount
        lifetimeEmbersEarned += amount
        forgeXP += xp
        lastRunEmbersEarned += amount
        defaults.set(embers, forKey: MergeGame.embersKey)
        defaults.set(lifetimeEmbersEarned, forKey: MergeGame.lifetimeEmbersKey)
        defaults.set(forgeXP, forKey: MergeGame.forgeXPKey)
    }

    /// First discovery of a Codex entry pays Embers + the same XP, once ever.
    private func discover(_ entry: CodexEntry) {
        guard !discoveredCodex.contains(entry.rawValue) else { return }
        discoveredCodex.insert(entry.rawValue)
        newlyDiscoveredThisRun.append(entry)
        grant(embers: entry.discoveryEmbers, xp: entry.discoveryEmbers)
        persistCodex()
    }

    private func persistCodex() {
        if let data = try? JSONEncoder().encode(Array(discoveredCodex)) {
            defaults.set(data, forKey: MergeGame.codexKey)
        }
    }

    private func persistQuests() {
        if let data = try? JSONEncoder().encode(activeQuests) {
            defaults.set(data, forKey: MergeGame.questsKey)
        }
    }

    private func persistLifetimeQuestStats() {
        if let data = try? JSONEncoder().encode(lifetimeQuestStats) {
            defaults.set(data, forKey: MergeGame.lifetimeQuestStatsKey)
        }
    }

    // MARK: - Package C persistence

    private func persistCosmetics() {
        if let data = try? JSONEncoder().encode(Array(ownedCosmetics)) {
            defaults.set(data, forKey: MergeGame.cosmeticsOwnedKey)
        }
    }

    private func persistForgePieces() {
        if let data = try? JSONEncoder().encode(Array(forgePiecesOwned)) {
            defaults.set(data, forKey: MergeGame.forgePiecesKey)
        }
    }

    private func persistDaily() {
        if let data = try? JSONEncoder().encode(dailyResults) {
            defaults.set(data, forKey: MergeGame.dailyResultsKey)
        }
        defaults.set(dailyStreak, forKey: MergeGame.dailyStreakKey)
        if let key = dailyLastPlayedKey {
            defaults.set(key, forKey: MergeGame.dailyLastPlayedKey)
        }
    }

    private func persistAchievements() {
        if let data = try? JSONEncoder().encode(Array(unlockedAchievements)) {
            defaults.set(data, forKey: MergeGame.achievementsKey)
        }
    }

    private func persistToolsEarnedEver() {
        if let data = try? JSONEncoder().encode(Array(toolsEarnedEver)) {
            defaults.set(data, forKey: MergeGame.toolsEarnedEverKey)
        }
    }

    private func persistWeeklyTotals() {
        if let data = try? JSONEncoder().encode(weeklyTotals) {
            defaults.set(data, forKey: MergeGame.weeklyTotalsKey)
        }
    }

    private func persistEventCompletion() {
        if let data = try? JSONEncoder().encode(eventCompletion) {
            defaults.set(data, forKey: MergeGame.eventCompletedKey)
        }
    }

    // MARK: - MATCH 11: Restore the Forge

    /// Buys a Forge piece with Embers. Returns false when the rank isn't
    /// reached, the Embers are short, or the piece is already restored.
    /// Each piece brightens the furnace glow behind the jar.
    @discardableResult
    func buyForgePiece(_ piece: ForgePiece) -> Bool {
        guard !forgePiecesOwned.contains(piece.id),
              forgeRank >= piece.requiredRank, embers >= piece.emberCost else { return false }
        embers -= piece.emberCost
        defaults.set(embers, forKey: MergeGame.embersKey)
        forgePiecesOwned.insert(piece.id)
        persistForgePieces()
        applyEquippedCosmeticsToScene()
        checkAchievements()
        return true
    }

    /// Rebuilds the scene backdrop/jar from the equipped cosmetics and the
    /// restored-piece glow level. No-op before the scene exists.
    private func applyEquippedCosmeticsToScene() {
        scene?.applyCosmetics(
            jarTint: Cosmetics.jarTint(forEquippedJarID: equippedJarID),
            backgroundStyle: Cosmetics.backgroundStyle(forEquippedBackgroundID: equippedBackgroundID),
            glowLevel: forgePiecesOwned.count)
    }

    // MARK: - MATCH 12: Cosmetic unlock shop (Embers only)

    /// Buys a buyable cosmetic with Embers. Returns false when the rank
    /// isn't reached, the Embers are short, or it's already owned. Event
    /// skins are never buyable — they unlock by completing their week.
    @discardableResult
    func buyCosmetic(_ item: CosmeticShopItem) -> Bool {
        guard item.isBuyable, !ownedCosmetics.contains(item.id),
              forgeRank >= item.requiredRank, embers >= item.emberCost else { return false }
        embers -= item.emberCost
        defaults.set(embers, forKey: MergeGame.embersKey)
        ownedCosmetics.insert(item.id)
        shopPurchaseCount += 1
        if let theme = item.theme { StoreManager.shared.unlockEmberTheme(theme) }
        persistCosmetics()
        defaults.set(shopPurchaseCount, forKey: MergeGame.shopPurchaseCountKey)
        checkAchievements()
        return true
    }

    /// Equips an owned cosmetic. Skins go through StoreManager (the orb
    /// theme); jars and backgrounds apply to the scene. False when not owned.
    @discardableResult
    func equipCosmetic(_ item: CosmeticShopItem) -> Bool {
        guard ownedCosmetics.contains(item.id) else { return false }
        switch item.kind {
        case .skin:
            guard let theme = item.theme else { return false }
            StoreManager.shared.unlockEmberTheme(theme)
            StoreManager.shared.selectTheme(theme)
        case .jar:
            equippedJarID = item.id
            defaults.set(item.id, forKey: MergeGame.equippedJarKey)
        case .background:
            equippedBackgroundID = item.id
            defaults.set(item.id, forKey: MergeGame.equippedBackgroundKey)
        }
        persistCosmetics()
        applyEquippedCosmeticsToScene()
        return true
    }

    /// Records an event-only skin as owned (weekly set completed). The
    /// StoreManager side unlocks when the player equips it.
    private func unlockCosmeticSkin(_ itemID: String) {
        guard CosmeticShopItem.byID(itemID) != nil else { return }
        ownedCosmetics.insert(itemID)
        persistCosmetics()
    }

    // MARK: - MATCH 13: Daily Challenge + streak

    /// Today's best daily score, 0 when the daily hasn't been played yet.
    var dailyBestToday: Int { dailyResults[DailyChallenge.todayKey()] ?? 0 }

    /// Starts today's seeded Daily Challenge run.
    func startDailyChallenge() {
        isDailyRun = true
        dailySeed = DailyChallenge.seed(for: Date())
        showForge = false
        restart()
    }

    /// Leaves the Daily Challenge for Classic random drops.
    func startClassicRun() {
        isDailyRun = false
        dailySeed = 0
        showForge = false
        restart()
    }

    /// Records a finished daily run: best score for the day, streak update,
    /// and the every-7th-day +100 Ember bonus. `date` is injectable so the
    /// streak math is testable without waiting a day.
    func recordDailyResult(score: Int, on date: Date = Date()) {
        let key = DailyChallenge.dateKey(for: date)
        dailyResults[key] = max(dailyResults[key] ?? 0, score)
        let newStreak = DailyChallenge.streakAfter(lastPlayedKey: dailyLastPlayedKey,
                                                   currentStreak: dailyStreak, todayKey: key)
        if newStreak > dailyStreak, newStreak % 7 == 0 {
            grant(embers: DailyChallenge.streakWeekBonus, xp: DailyChallenge.streakWeekBonus)
        }
        dailyStreak = newStreak
        dailyLastPlayedKey = key
        persistDaily()
    }

    // MARK: - MATCH 15: Weekly themed events

    /// This week's theme and quests, from today's date.
    var currentWeeklyTheme: WeeklyTheme { WeeklyEvent.theme(for: Date()) }
    var currentWeekQuests: [EventQuest] { WeeklyEvent.quests(for: currentWeeklyTheme) }

    /// Event quests already completed this week.
    var eventCompletedIDs: Set<String> { Set(eventCompletion.completedIDs) }

    /// Resets weekly totals and event completions when the ISO week rolls over.
    func ensureCurrentWeek() {
        let key = WeeklyEvent.weekKey(for: Date())
        if weeklyTotals.weekKey != key {
            weeklyTotals = WeeklyTotals(weekKey: key)
            persistWeeklyTotals()
        }
        if eventCompletion.weekKey != key {
            eventCompletion = EventCompletionState(weekKey: key)
            persistEventCompletion()
        }
    }

    /// Current progress toward an event quest's target: the run that just
    /// ended for single-run kinds, banked weekly totals for weekly kinds.
    func eventProgress(for quest: EventQuest) -> Int {
        switch quest.kind {
        case .scoreInRun: return score
        case .maxChainInRun: return runMaxChain
        case .mergesThisWeek: return weeklyTotals.merges
        case .supernovasThisWeek: return weeklyTotals.supernovas
        case .prismsThisWeek: return weeklyTotals.prisms
        }
    }

    /// Evaluates this week's event quests against the run that just ended.
    /// Completing all three unlocks the week's limited skin and counts one
    /// event set. `theme`/`weekKey` default to the current week; tests pass
    /// a fixed week (the stored totals must carry that week's key).
    func evaluateWeeklyEvents(theme: WeeklyTheme? = nil, weekKey: String? = nil) {
        let key: String
        let resolvedTheme: WeeklyTheme
        if let weekKey, let theme {
            key = weekKey
            resolvedTheme = theme
        } else {
            ensureCurrentWeek()
            key = WeeklyEvent.weekKey(for: Date())
            resolvedTheme = WeeklyEvent.theme(for: Date())
        }
        guard weeklyTotals.weekKey == key else { return }
        for quest in WeeklyEvent.quests(for: resolvedTheme) {
            guard !eventCompletion.completedIDs.contains(quest.id) else { continue }
            guard eventProgress(for: quest) >= quest.target else { continue }
            eventCompletion.completedIDs.append(quest.id)
            grant(embers: quest.emberReward, xp: quest.xpReward)
        }
        persistEventCompletion()
        let allDone = WeeklyEvent.quests(for: resolvedTheme)
            .allSatisfy { eventCompletion.completedIDs.contains($0.id) }
        if allDone, !eventCompletion.setRewarded {
            eventCompletion.setRewarded = true
            persistEventCompletion()
            eventSetsCompleted += 1
            defaults.set(eventSetsCompleted, forKey: MergeGame.eventSetsCompletedKey)
            unlockCosmeticSkin(resolvedTheme.limitedSkinID)
        }
    }

    // MARK: - MATCH 17: Achievements

    /// Lifetime stats for the achievement list. The run's live chain counts
    /// toward the ever-best immediately, so a ×8 chain unlocks mid-run.
    func achievementStats() -> AchievementStats {
        AchievementStats(
            totalMerges: lifetimeQuestStats.mergesByTier.values.reduce(0, +) + lifetimeQuestStats.lifetimeSupernovas,
            totalPrisms: lifetimeQuestStats.prisms,
            totalSupernovas: lifetimeQuestStats.lifetimeSupernovas,
            maxChainEver: max(maxChainEver, runMaxChain),
            codexDiscovered: discoveredCodex.count,
            forgeRank: forgeRank,
            dailyStreak: dailyStreak,
            dailyDaysPlayed: dailyResults.count,
            bestDailyScore: dailyResults.values.max() ?? 0,
            toolsEarnedEver: toolsEarnedEver.count,
            bombEarnedEver: toolsEarnedEver.contains(JarTool.bomb.rawValue),
            shopPurchases: shopPurchaseCount,
            forgePiecesOwned: forgePiecesOwned.count,
            eventSetsCompleted: eventSetsCompleted)
    }

    /// Unlocks newly satisfied achievements, paying Embers + XP once each.
    /// Called after merges, at settle, and after purchases and events.
    func checkAchievements() {
        let stats = achievementStats()
        for achievement in Achievement.all where !unlockedAchievements.contains(achievement.id) {
            guard achievement.isUnlocked(stats) else { continue }
            unlockedAchievements.insert(achievement.id)
            newAchievementsThisRun.append(achievement)
            grant(embers: achievement.emberReward, xp: achievement.xpReward)
        }
        persistAchievements()
    }

    /// Progress text for one achievement in the list, if it is counted.
    func achievementProgress(_ achievement: Achievement) -> String? {
        achievement.progressText(achievementStats())
    }

    // MARK: - Earned jar tools

    /// Earns a tool for this run (at most one of each). Also records it
    /// lifetime for the Toolbelt / Prism Breaker achievements.
    private func earnTool(_ tool: JarTool) {
        guard !earnedTools.contains(tool) else { return }
        earnedTools.insert(tool)
        if toolsEarnedEver.insert(tool.rawValue).inserted {
            persistToolsEarnedEver()
        }
    }

    /// Uses an earned, unused tool. Returns false when nothing is
    /// available, the run is over, or a sheet is open.
    @discardableResult
    func useTool(_ tool: JarTool) -> Bool {
        guard earnedTools.contains(tool), !usedTools.contains(tool),
              !isGameOver, !showSettings, !showForge, appActive,
              let scene else { return false }
        switch tool {
        case .shuffle: scene.shuffleJar()
        case .swap: scene.swapNextTier()
        case .bomb: scene.bombLargestOrb()
        }
        usedTools.insert(tool)
        return true
    }

    // MARK: - MATCH 14 + 16: leaderboard + shareable results

    /// Shareable run result. A daily run shares the daily card (score,
    /// streak, best) instead; neither card ever includes the daily seed.
    var runShareText: String {
        if isDailyRun {
            return "Molten Merge Daily \(DailyChallenge.todayKey()): \(score) pts · \(dailyStreak)-day streak · Best \(best) · Forge Rank \(forgeRank) \(ForgeRank.title(for: forgeRank))"
        }
        return "Molten Merge — I scored \(score) (Best \(best)) · Forge Rank \(forgeRank) \(ForgeRank.title(for: forgeRank)) · Can you beat it?"
    }

    /// Shareable daily card: today's best, streak, best score, rank.
    var dailyShareText: String {
        "Molten Merge Daily \(DailyChallenge.todayKey()): \(dailyBestToday) pts · \(dailyStreak)-day streak · Best \(best) · Forge Rank \(forgeRank)"
    }

    /// Current progress toward a quest's target: this run's stats for
    /// single-run quests, lifetime totals for lifetime quests.
    func progress(for definition: QuestDefinition) -> Int {
        switch definition.kind {
        case .mergesInRun: return runMerges
        case .mergesOfTierInRun(let tier, _): return runMergesByTier[tier] ?? 0
        case .prismsInRun: return runPrisms
        case .supernovasInRun: return runSupernovas
        case .scoreInRun: return score
        case .maxChainInRun: return runMaxChain
        case .mergesOfTierTotal(let tier, _): return lifetimeQuestStats.mergesByTier[tier.rawValue] ?? 0
        case .prismsTotal: return lifetimeQuestStats.prisms
        }
    }

    /// Pays out everything a finished run earned: run-score Embers/XP and
    /// quest completion (with a replacement rolled in so 3 stay active).
    /// Runs once per game over; a Continued run settles again when it ends
    /// a second time, but only the score delta pays twice.
    private func settleRun() {
        guard !settledForCurrentGameOver else { return }
        settledForCurrentGameOver = true
        let scoreEmbers = settledThisRun
            ? max(0, Retention.embersForRunScore(score) - Retention.embersForRunScore(lastSettledScore))
            : max(5, Retention.embersForRunScore(score))
        let scoreXP = max(0, Retention.xpForRunScore(score) - Retention.xpForRunScore(lastSettledScore))
        grant(embers: scoreEmbers, xp: scoreXP)
        lastSettledScore = score
        settledThisRun = true
        defaults.set(lastSettledScore, forKey: MergeGame.settledScoreKey)
        persistLifetimeQuestStats()

        var completed: [QuestDefinition] = []
        var completedIDs: [String] = []
        var next: [QuestInstance] = []
        for instance in activeQuests {
            guard let definition = instance.definition else { continue }
            let progress = progress(for: definition)
            if progress >= definition.target {
                completed.append(definition)
                completedIDs.append(definition.id)
                grant(embers: definition.emberReward, xp: definition.xpReward)
            } else {
                next.append(QuestInstance(definitionID: definition.id, progress: progress))
            }
        }
        for _ in completed {
            if let replacement = QuestDefinition.randomReplacement(
                excluding: completedIDs + next.map(\.definitionID),
                activeIDs: next.map(\.definitionID),
                lifetimeProgress: { progress(for: $0) }) {
                // A fresh single-run quest starts at zero; a lifetime
                // quest keeps the lifetime total it genuinely has.
                let initialProgress = replacement.kind.isLifetime ? progress(for: replacement) : 0
                next.append(QuestInstance(definitionID: replacement.id,
                                          progress: initialProgress))
            }
        }
        lastRunCompletedQuests = completed
        activeQuests = next
        persistQuests()

        // Package C settles with the run: the Daily Challenge result, the
        // weekly event quests, the ever-best chain, achievements, and the
        // Game Center best-score report (a no-op when not signed in).
        if isDailyRun { recordDailyResult(score: score) }
        evaluateWeeklyEvents()
        maxChainEver = max(maxChainEver, runMaxChain)
        defaults.set(maxChainEver, forKey: MergeGame.maxChainEverKey)
        persistWeeklyTotals()
        checkAchievements()
        if score > 0, score >= best {
            GameCenterManager.shared.reportBestScore(score)
        }

        let rank = forgeRank
        if rank > rankAtRunStart { rankUpThisRun = (rankAtRunStart, rank) }
    }

    func applyTheme(_ theme: BlobTheme) {
        scene?.applyTheme(theme)
    }

    func restart() {
        score = 0
        isNewBest = false
        isGameOver = false
        continueUsed = false
        runMerges = 0
        runMergesByTier = [:]
        runPrisms = 0
        runSupernovas = 0
        runMaxChain = 0
        lastSettledScore = 0
        settledThisRun = false
        settledForCurrentGameOver = false
        lastRunEmbersEarned = 0
        lastRunCompletedQuests = []
        newlyDiscoveredThisRun = []
        newAchievementsThisRun = []
        earnedTools = []
        usedTools = []
        rankUpThisRun = nil
        rankAtRunStart = forgeRank
        defaults.set(0, forKey: MergeGame.settledScoreKey)
        // Single-run quest progress resets with the run; lifetime
        // quest progress carries across runs.
        activeQuests = activeQuests.map { instance in
            guard let definition = instance.definition, !definition.kind.isLifetime else { return instance }
            return QuestInstance(definitionID: instance.definitionID, progress: 0)
        }
        persistQuests()
        SoundManager.shared.play(.click)
        Haptics.selection()
        // A daily run re-deals the same seeded sequence after a restart.
        scene?.setDailySeed(isDailyRun ? dailySeed : nil)
        scene?.reset()
        updateSuspension()
        saveRun()
    }

    func continueAfterReward() {
        guard isGameOver, !continueUsed else { return }
        continueUsed = true
        isGameOver = false
        settledForCurrentGameOver = false
        scene?.resumeByClearingTopRows()
        updateSuspension()
        saveRun()
    }

    // MARK: - MergeSceneDelegate

    func mergeScene(_ scene: MergeScene, didChangeScore score: Int) {
        if self.score != score { self.score = score }
        if score > best {
            best = score
            isNewBest = true
            defaults.set(best, forKey: MergeGame.bestScoreKey)
        }
        // Score milestones unlock on one run's score reaching the target.
        for milestone in ScoreMilestone.allCases {
            if let target = milestone.scoreTarget, score >= target {
                markMilestone(milestone)
            }
        }
    }

    func mergeScene(_ scene: MergeScene, didChangeTiers current: BlobTier, next: BlobTier) {
        if currentTier != current { currentTier = current }
        if nextTier != next { nextTier = next }
    }

    func mergeScene(_ scene: MergeScene, didChangeCombo combo: Int) {
        if self.combo != combo { self.combo = combo }
        runMaxChain = max(runMaxChain, combo)
    }

    /// One merge happened: counts it for quests, pays Forge Rank XP, and
    /// discovers the created tier (or the Supernova) in the Codex. Also
    /// banks weekly totals, earns jar tools, and checks achievements.
    func mergeScene(_ scene: MergeScene, didMerge outcome: MergeOutcome) {
        // Weekly totals bank on every merge; they reset when the week
        // rolls over.
        ensureCurrentWeek()
        weeklyTotals.merges += 1
        switch outcome {
        case .tier(let tier):
            runMerges += 1
            runMergesByTier[tier, default: 0] += 1
            lifetimeQuestStats.mergesByTier[tier.rawValue, default: 0] += 1
            if tier == .prism {
                runPrisms += 1
                weeklyTotals.prisms += 1
            }
            grant(embers: 0, xp: Retention.xpForMerge(creating: tier))
            if let entry = CodexEntry(tier: tier) { discover(entry) }
            if let tool = JarTool.earnedByMerge(creating: tier) { earnTool(tool) }
        case .supernova:
            runMerges += 1
            runSupernovas += 1
            lifetimeQuestStats.lifetimeSupernovas += 1
            weeklyTotals.supernovas += 1
            grant(embers: 0, xp: Retention.supernovaXP)
            discover(.supernova)
            earnTool(.bomb)
        }
        persistLifetimeQuestStats()
        persistWeeklyTotals()
        checkAchievements()
    }

    func mergeScene(_ scene: MergeScene, didReachMilestone milestone: ScoreMilestone) {
        markMilestone(milestone)
    }

    func mergeSceneCheckpoint(_ scene: MergeScene) { saveRun() }

    func mergeSceneDidEnd(_ scene: MergeScene) {
        settleRun()
        isGameOver = true
        if !AcceptanceMode.enabled {
            AdsManager.shared.recordGameOver()
            // A due interstitial shows now, while the run is over — never
            // mid-run, and never gating the Play Again tap (MATCH 5: the
            // restart itself is one instant tap, no ad wait).
            AdsManager.shared.showInterstitialIfDue {}
        }
        saveRun()
    }
}

// MARK: - Game view

struct GameView: View {
    @StateObject var viewModel: GameViewModel
    @State private var accessibleDropPosition: CGFloat = 0.5
    @EnvironmentObject var store: StoreManager
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                SpriteView(scene: viewModel.scene(for: geo.size))
                    .onTapGesture { location in
                        viewModel.drop(at: location, in: geo.size)
                    }
                    .gesture(
                        DragGesture(minimumDistance: 12)
                            .onChanged { value in
                                viewModel.aim(at: value.location, in: geo.size)
                            }
                            .onEnded { value in
                                viewModel.drop(at: value.location, in: geo.size)
                            }
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Glass jar")
                    .accessibilityValue("Drop \(viewModel.currentTier.name), next \(viewModel.nextTier.name), position \(Int(accessibleDropPosition * 100)) percent")
                    .accessibilityHint("Swipe up or down to aim. Double tap to drop.")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: accessibleDropPosition = min(1, accessibleDropPosition + 0.1)
                        case .decrement: accessibleDropPosition = max(0, accessibleDropPosition - 0.1)
                        @unknown default: break
                        }
                        viewModel.aim(at: CGPoint(x: geo.size.width * accessibleDropPosition, y: 0), in: geo.size)
                    }
                    .accessibilityAction {
                        let point = CGPoint(x: geo.size.width * accessibleDropPosition, y: 0)
                        viewModel.aim(at: point, in: geo.size)
                        viewModel.drop(at: point, in: geo.size)
                    }
                HUDView(viewModel: viewModel)
                VStack {
                    Spacer()
                    // Earned jar tools: play controls, not a task list.
                    // They appear only once earned, and only during a run.
                    if !viewModel.earnedTools.isEmpty && !viewModel.isGameOver {
                        HStack(spacing: 16) {
                            ForEach(JarTool.allCases) { tool in
                                if viewModel.earnedTools.contains(tool) {
                                    let used = viewModel.usedTools.contains(tool)
                                    Button {
                                        SoundManager.shared.play(.click)
                                        Haptics.selection()
                                        _ = viewModel.useTool(tool)
                                    } label: {
                                        VStack(spacing: 2) {
                                            Image(systemName: used ? "checkmark.circle.fill" : tool.systemImage)
                                                .font(.title3)
                                            Text(tool.name)
                                                .font(.caption2.weight(.bold))
                                        }
                                        .foregroundColor(.white.opacity(used ? 0.45 : 0.95))
                                        .padding(10)
                                        .background(.white.opacity(0.12))
                                        .clipShape(Circle())
                                    }
                                    .disabled(used)
                                    .accessibilityLabel("\(tool.name) tool: \(tool.detail)")
                                }
                            }
                        }
                        .padding(.bottom, 8)
                    }
                    Text("Tap to drop · Match two to merge")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.bottom, 24)
                        .allowsHitTesting(false)
                }
            }
            .onAppear {
                let scene = viewModel.scene(for: geo.size)
                scene.reduceMotion = reduceMotion
                let saved = scene.snapshot(continueUsed: viewModel.continueUsed, isNewBest: viewModel.isNewBest)
                viewModel.currentTier = saved.current
                viewModel.nextTier = saved.next
            }
            .onChange(of: reduceMotion) { _, value in
                viewModel.scene(for: geo.size).reduceMotion = value
            }
        }
        .background(Color.black.ignoresSafeArea())
        .onChange(of: scenePhase) { _, phase in
            viewModel.setAppActive(phase == .active)
        }
        .task {
            #if DEBUG
            if AcceptanceMode.enabled { await NativeAcceptance.run(viewModel: viewModel) }
            #endif
        }
        .alert("Run recovery", isPresented: Binding(
            get: { viewModel.recoveryNotice != nil },
            set: { if !$0 { viewModel.recoveryNotice = nil } }
        )) {
            Button("OK") { viewModel.recoveryNotice = nil }
        } message: {
            Text(viewModel.recoveryNotice ?? "")
        }
        // One sheet modifier for both sheets: see activeSheet on the view
        // model. Two `.sheet(isPresented:)` modifiers on this view left
        // the Forge sheet unpresented on iOS 18 (Xcode 16.4 CI) while its
        // flag stayed true, and the SpriteKit scene behind it went blank
        // grey — Settings (the first modifier) presented, Forge never did.
        .sheet(item: Binding<GameViewModel.ActiveSheet?>(
            get: { viewModel.activeSheet },
            set: { viewModel.setActiveSheet($0) }
        )) { sheet in
            switch sheet {
            case .settings:
                SettingsView()
            case .forge:
                ForgeView(viewModel: viewModel)
            }
        }
        .onChange(of: store.selectedThemeID) { _, newValue in
            if let theme = BlobTheme(rawValue: newValue) {
                viewModel.applyTheme(theme)
            }
        }
        .overlay {
            if viewModel.isGameOver {
                GameOverView(viewModel: viewModel)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: viewModel.isGameOver)
    }
}

// MARK: - HUD

private struct HUDView: View {
    @ObservedObject var viewModel: GameViewModel
    @EnvironmentObject var store: StoreManager
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SCORE")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(Palette.score.swiftUIColor)
                Text("\(viewModel.score)")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundColor(.white)
                    .contentTransition(.numericText())
                HStack(spacing: 4) {
                    Text("BEST")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white.opacity(0.55))
                    Text("\(viewModel.best)")
                        .font(.caption.weight(.bold))
                        .foregroundColor(Palette.best.swiftUIColor)
                }
                // Visible cascade multiplier: climbs mid-cascade (x2, x3…)
                // and falls back when the chain window lapses.
                if viewModel.combo >= 2 {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                        Text("CHAIN ×\(viewModel.combo)")
                    }
                    .font(.caption.weight(.black))
                    .foregroundColor(Palette.best.swiftUIColor)
                    .transition(.scale.combined(with: .opacity))
                }
                // Next named target, so the run always has something to aim at.
                if let next = viewModel.nextMilestone {
                    Text("TARGET \(next.title.uppercased())")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                }
                // A daily run is seeded: same drops for everyone today.
                if viewModel.isDailyRun {
                    Text("DAILY CHALLENGE")
                        .font(.caption2.weight(.black))
                        .foregroundColor(Palette.best.swiftUIColor)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: viewModel.combo)
            Spacer()
            VStack(spacing: 4) {
                Text("DROP / NEXT")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.white.opacity(0.55))
                HStack(spacing: 6) {
                    BlobPreviewView(tier: viewModel.currentTier,
                                    theme: store.selectedTheme, size: 54).equatable()
                    BlobPreviewView(tier: viewModel.nextTier,
                                    theme: store.selectedTheme, size: 34).equatable()
                }
            }
            Button {
                SoundManager.shared.play(.click)
                Haptics.selection()
                viewModel.showForge = true
            } label: {
                Image(systemName: "flame.fill")
                    .font(.title2)
                    .foregroundColor(.white.opacity(0.9))
                    .padding(10)
                    .background(.white.opacity(0.12))
                    .clipShape(Circle())
            }
            .accessibilityLabel("Forge, rank \(viewModel.forgeRank), \(viewModel.embers) embers")
            .padding(.top, 2)
            Button {
                SoundManager.shared.play(.click)
                Haptics.selection()
                viewModel.showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title2)
                    .foregroundColor(.white.opacity(0.9))
                    .padding(10)
                    .background(.white.opacity(0.12))
                    .clipShape(Circle())
            }
            .accessibilityLabel("Settings")
            .padding(.top, 2)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }
}

// MARK: - Blob preview (tiny SpriteKit scene reusing the real renderer)

struct BlobPreviewView: View, Equatable {
    let tier: BlobTier
    let theme: BlobTheme
    let size: CGFloat

    var body: some View {
        SpriteView(scene: makeScene(), options: [.allowsTransparency])
            .frame(width: size, height: size)
            .clipShape(Circle())
    }

    private func makeScene() -> SKScene {
        let scene = SKScene(size: CGSize(width: size, height: size))
        scene.scaleMode = .resizeFill
        scene.backgroundColor = .clear
        let node = GlassRenderer.mergeBlobNode(radius: size * 0.30, tier: tier, theme: theme)
        node.position = CGPoint(x: size / 2, y: size / 2)
        scene.addChild(node)
        return scene
    }
}
