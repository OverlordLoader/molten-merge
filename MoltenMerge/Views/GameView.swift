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
    // MARK: - Look fix: single-slot notification + view-layer shake
    /// The one compact event notification shown in the HUD's second
    /// row (the separate layout zone). Only one notification is ever
    /// shown: the event-priority system (Supernova 5 > Prism 4 > Forge
    /// activation 3 > Chain HOT 2) decides which, and simultaneous
    /// info combines into one pill ("SUPERNOVA · ×24 CHAIN"). Ordinary
    /// merges show no pill — the scene's small "+points" popup is the
    /// feedback. The pill auto-clears after ~1.6s; the hook strip
    /// returns underneath it, so the row never changes height.
    @Published var activeNotification: String?
    private var activeNotificationPriority = 0
    private var notificationTask: Task<Void, Never>?
    /// View-layer shake trigger: increments only on exceptional events
    /// (Supernova, Prism creation) and only when Reduce Motion is off.
    /// The SwiftUI view shakes the SpriteView on this nonce — the
    /// physics world and the scene never shake (see
    /// lookfix_shake_is_view_layer_only). `reduceMotion` is set by the
    /// view from the accessibility environment, alongside the scene's.
    @Published var shakeNonce = 0
    var reduceMotion = false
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
    // MARK: - Package D state (MATCH 18: Rush + Rescue)
    /// The mode this run is playing. Persists across relaunch.
    @Published var mode: GameMode = .classic
    /// Best Rush score ever (0 = no Rush run yet). Separate from the
    /// Classic best: a 120-second score attack is not an endless run.
    @Published var bestRushScore = 0
    /// Best Rescue clear time in seconds (0 = never cleared). Lower wins.
    @Published var bestRescueTime: TimeInterval = 0
    /// Rush countdown: seconds left, reported by the scene once per second.
    @Published var rushTimeRemaining: TimeInterval = GameMode.rushDuration
    /// This Rescue run's clear time, when it was won (nil on a loss).
    @Published var lastRescueTime: TimeInterval?
    /// True when this run set a new Rush best / Rescue best time.
    @Published var isNewBestRush = false
    @Published var isNewBestRescue = false
    /// True when this run ended as a Rescue WIN (pile cleared), not an
    /// overflow. The game-over screen says so.
    @Published var rescueWinThisRun = false
    /// When the current Rescue run started (nil outside Rescue). The win
    /// time is measured from here; tests override it for exact times.
    var rescueRunStartDate: Date?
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
    // MARK: - Package E, EXCEED 1 state (Supernova Forge + Reforge)
    /// True once a Supernova has fired the Forge this run: merge points
    /// x2 for the rest of the run. Run-scoped — cleared by restart().
    @Published var forgeFiredThisRun = false
    // MARK: - Package E, EXCEED 2 state (Cascade Composer)
    /// True while the jar is hot (chain x5+): orbs fall faster and the
    /// danger line sits lower. Run-scoped — cleared by restart(). The
    /// heat shimmer itself lives in the scene; the HUD only needs on/off
    /// for the HOT chip and the flame color. A risk state, never a bought
    /// one: nothing in the game buys the heat off.
    @Published var chainHot = false
    /// Every Supernova ever recorded, with its unique shard pattern.
    @Published var supernovaRecords: [SupernovaRecord] = []
    /// Permanent Masterwork shards forged by Reforge.
    @Published var masterworkShards: [MasterworkShard] = []
    /// Reforges whose Masterwork Supernova hasn't happened yet. A purchased
    /// flag, not run state: it survives restarts and relaunches.
    @Published var masterworkPendingCount = 0
    /// UTC date key of the last day a first-Supernova bonus was paid.
    /// Internal (like rescueRunStartDate) so the acceptance suite can
    /// assert it persists across view models.
    var lastSupernovaBonusDateKey: String?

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
        // Package D: selected mode + per-mode records. A missing mode key
        // (saves from before this package) means Classic, as before.
        if let savedMode = defaults.string(forKey: MergeGame.modeKey),
           let parsed = GameMode(rawValue: savedMode) {
            mode = parsed
        }
        bestRushScore = defaults.integer(forKey: MergeGame.bestRushScoreKey)
        bestRescueTime = defaults.double(forKey: MergeGame.bestRescueTimeKey)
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
        // Package E, EXCEED 1: Supernova records, Masterwork shards, the
        // pending-Masterwork count, and the last first-of-day bonus day.
        // Every load tolerates a missing key (fresh install or a save from
        // before this package existed).
        if let data = defaults.data(forKey: MergeGame.supernovaRecordsKey),
           let saved = try? JSONDecoder().decode([SupernovaRecord].self, from: data) {
            supernovaRecords = saved
        }
        if let data = defaults.data(forKey: MergeGame.masterworkShardsKey),
           let saved = try? JSONDecoder().decode([MasterworkShard].self, from: data) {
            masterworkShards = saved
        }
        masterworkPendingCount = defaults.integer(forKey: MergeGame.masterworkPendingKey)
        lastSupernovaBonusDateKey = defaults.string(forKey: MergeGame.lastSupernovaBonusKey)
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
            // EXCEED 1: a relaunched run keeps its fired state (the scene
            // restores its own flag from the same snapshot).
            forgeFiredThisRun = saved.forgeFired
            pendingSnapshot = nil
        } else if mode == .rescue {
            // A fresh Rescue launch (no run to restore) starts packed.
            scene.dealRescuePile()
        }
        scene.setRushDuration(mode == .rush ? GameMode.rushDuration : nil)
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

    // MARK: - Package D persistence

    private func persistModes() {
        defaults.set(mode.rawValue, forKey: MergeGame.modeKey)
        defaults.set(bestRushScore, forKey: MergeGame.bestRushScoreKey)
        defaults.set(bestRescueTime, forKey: MergeGame.bestRescueTimeKey)
    }

    // MARK: - Package E, EXCEED 1 persistence

    private func persistSupernovaRecords() {
        if let data = try? JSONEncoder().encode(supernovaRecords) {
            defaults.set(data, forKey: MergeGame.supernovaRecordsKey)
        }
    }

    private func persistMasterworkShards() {
        if let data = try? JSONEncoder().encode(masterworkShards) {
            defaults.set(data, forKey: MergeGame.masterworkShardsKey)
        }
    }

    private func persistMasterworkPending() {
        defaults.set(masterworkPendingCount, forKey: MergeGame.masterworkPendingKey)
    }

    private func persistLastSupernovaBonus() {
        if let key = lastSupernovaBonusDateKey {
            defaults.set(key, forKey: MergeGame.lastSupernovaBonusKey)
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

    // MARK: - EXCEED 1: Reforge the Prism

    /// True when every Forge piece is restored — the gate for Reforge.
    var forgeIsFullyRestored: Bool { forgePiecesOwned.count == ForgePiece.all.count }

    /// Embers the NEXT Reforge costs: 1000, then x2 each time.
    var nextReforgeCost: Int { Reforge.cost(forReforgeCount: masterworkShards.count) }

    /// Reforge the Prism: spend Embers to forge a permanent Masterwork
    /// shard, and mark the NEXT Supernova as a Masterwork one (it draws a
    /// unique gold shard pattern in the Codex). Returns false when the
    /// Forge isn't fully restored or the Embers are short. NO progress
    /// reset: rank, XP, Forge pieces, and Codex are untouched — only the
    /// Embers balance moves, and the collections grow.
    @discardableResult
    func reforgeMasterwork() -> Bool {
        guard forgeIsFullyRestored, embers >= nextReforgeCost else { return false }
        embers -= nextReforgeCost
        defaults.set(embers, forKey: MergeGame.embersKey)
        let index = masterworkShards.count + 1
        let todayKey = DailyChallenge.todayKey()
        masterworkShards.append(MasterworkShard(
            index: index, dateKey: todayKey,
            patternSeed: ShardPattern.seed(forIndex: index, dateKey: todayKey)))
        persistMasterworkShards()
        masterworkPendingCount += 1
        persistMasterworkPending()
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
        mode = .classic
        persistModes()
        showForge = false
        restart()
    }

    /// Leaves the Daily Challenge for Classic random drops.
    func startClassicRun() {
        isDailyRun = false
        dailySeed = 0
        mode = .classic
        persistModes()
        showForge = false
        restart()
    }

    // MARK: - MATCH 18: Rush + Rescue

    /// Switches to a mode and starts a run in it. Returns false when the
    /// mode is still locked (Classic best below the threshold) — the run
    /// keeps playing in the current mode. A mode switch always leaves the
    /// Daily Challenge: the daily's seeded run is a Classic run, and Rush
    /// / Rescue scores never count toward it.
    @discardableResult
    func startMode(_ newMode: GameMode) -> Bool {
        guard newMode.isUnlocked(bestClassicScore: best) else { return false }
        mode = newMode
        persistModes()
        isDailyRun = false
        dailySeed = 0
        showForge = false
        restart()
        return true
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
            eventSetsCompleted: eventSetsCompleted,
            bestRushScore: bestRushScore,
            bestRescueTime: bestRescueTime)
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
    /// available, the run is over, or a sheet is open. Tools work the same
    /// in every mode — earned only by play in that run, max one of each,
    /// never bought, never touching the score multiplier — and a Bomb that
    /// clears the last Rescue orb can win the run (a merge is not the only
    /// way the pile shrinks).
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
        checkRescueWin()
        return true
    }

    /// Rescue win check: the pile is at or under the win line. Runs after
    /// every merge and every tool use in Rescue. Deliberately NOT run
    /// after a rewarded Continue: clearing the top rows is a rescue from
    /// overflow, not a merge-clear, and must not itself win the run.
    private func checkRescueWin() {
        guard mode == .rescue, !isGameOver, let scene,
              RescueRules.isWin(blobCount: scene.blobCount()) else { return }
        rescueWin()
    }

    /// Records a Rescue win: the clear time (rounded to tenths) and the
    /// best time when it improves, then ends the run as a win. The run
    /// still settles normally (Embers + XP + quests) via mergeSceneDidEnd.
    /// The win time is measured from the run start — which is only known
    /// while this process started the run. After a relaunch the run
    /// resumes without a start date (it isn't persisted), so no time is
    /// recorded: a 0 must never overwrite a real best time, and the win
    /// still counts (the game-over screen just shows no clear time).
    private func rescueWin() {
        if let start = rescueRunStartDate {
            let elapsed = Date().timeIntervalSince(start)
            let rounded = (elapsed * 10).rounded() / 10
            lastRescueTime = rounded
            if bestRescueTime == 0 || rounded < bestRescueTime {
                bestRescueTime = rounded
                isNewBestRescue = true
                persistModes()
            }
        }
        rescueWinThisRun = true
        scene?.completeRescueWin()
    }

    // MARK: - MATCH 14 + 16: leaderboard + shareable results

    /// Shareable run result. A daily run shares the daily card (score,
    /// streak, best) instead; neither card ever includes the daily seed.
    /// Rush shares its 120-second score and best; Rescue shares its clear
    /// time and best (or the score when the jar overflowed instead).
    var runShareText: String {
        if isDailyRun {
            return "Molten Merge Daily \(DailyChallenge.todayKey()): \(score) pts · \(dailyStreak)-day streak · Best \(best) · Forge Rank \(forgeRank) \(ForgeRank.title(for: forgeRank))"
        }
        switch mode {
        case .rush:
            return "Molten Merge Rush — I scored \(score) in 120 seconds (Best Rush \(bestRushScore)) · Forge Rank \(forgeRank) \(ForgeRank.title(for: forgeRank)) · Can you beat it?"
        case .rescue where rescueWinThisRun:
            return "Molten Merge Rescue — I cleared the jar in \(formatRescueTime(lastRescueTime ?? 0)) (Best \(formatRescueTime(bestRescueTime))) · Forge Rank \(forgeRank) \(ForgeRank.title(for: forgeRank)) · Can you beat it?"
        case .rescue:
            return "Molten Merge Rescue — I scored \(score) before the jar overflowed · Forge Rank \(forgeRank) \(ForgeRank.title(for: forgeRank)) · Can you clear it?"
        case .classic:
            return "Molten Merge — I scored \(score) (Best \(best)) · Forge Rank \(forgeRank) \(ForgeRank.title(for: forgeRank)) · Can you beat it?"
        }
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
        // Package D settlement rule: Rush / Rescue settle EXACTLY like
        // Classic — same run-score Embers (score/100, min 5) + Forge XP +
        // quest progress — EXCEPT the Daily Challenge stays Classic-only
        // (a Rush/Rescue run is never a daily run, so recordDailyResult
        // above never fires for it) and the per-mode record is kept
        // separate: a Rush score is a Rush best, never the Classic best.
        // The Rush best is recorded before achievements so Rush 5K can
        // unlock on the run that earned it. (A Rescue best time is
        // recorded at the win itself, not here — a loss has no time.)
        if mode == .rush, score > bestRushScore {
            bestRushScore = score
            isNewBestRush = true
            persistModes()
        }
        checkAchievements()
        if mode == .classic, score > 0, score >= best {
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
        // EXCEED 1: a fresh run starts with a cold Forge. Records, shards,
        // and the pending-Masterwork count are permanent and survive.
        forgeFiredThisRun = false
        // EXCEED 2: a fresh run starts with a cold jar. (The scene's
        // reset() also reports heat 0 through the delegate; this covers
        // the no-scene-yet path.)
        chainHot = false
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
        // Package D: a fresh run resets the mode clock and win state. The
        // selected mode itself survives restart (and relaunch).
        rushTimeRemaining = GameMode.rushDuration
        lastRescueTime = nil
        isNewBestRush = false
        isNewBestRescue = false
        rescueWinThisRun = false
        rescueRunStartDate = mode == .rescue ? Date() : nil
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
        // Package D: the mode configures the scene before reset — a Rush
        // run gets a full 120s clock, a Rescue run gets a fresh deal after
        // reset (reset clears the pile; the deal is the run).
        scene?.setRushDuration(mode == .rush ? GameMode.rushDuration : nil)
        scene?.reset()
        if mode == .rescue { scene?.dealRescuePile() }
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

    /// Shows the single notification pill, replacing the current one
    /// only when the new event's priority is at least as high. A lower-
    /// priority event never overwrites a higher one, and two events
    /// never stack. The pill clears itself after ~1.6s.
    func showNotification(_ text: String, priority: Int) {
        guard priority >= activeNotificationPriority else { return }
        activeNotification = text
        activeNotificationPriority = priority
        notificationTask?.cancel()
        notificationTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            activeNotification = nil
            activeNotificationPriority = 0
        }
    }

    /// The chain suffix appended to event pills when a chain is live:
    /// " · ×24 CHAIN". Empty when the combo is below 2.
    private var chainSuffix: String {
        combo >= 2 ? " · ×\(combo) CHAIN" : ""
    }

    /// Increments the view-layer shake trigger, unless Reduce Motion
    /// is on. Called only for exceptional events (Supernova, Prism).
    private func requestShake() {
        guard !reduceMotion else { return }
        shakeNonce += 1
    }

    func mergeScene(_ scene: MergeScene, didChangeScore score: Int) {
        if self.score != score { self.score = score }
        // The Classic best is Classic-only: a Rush score (120s) or a
        // Rescue score (a clearing run) must never overwrite it, and the
        // Game Center board reports Classic best. (Daily runs are Classic
        // runs, so they still count.) Rush keeps its own best, recorded
        // at settle; Rescue keeps a best time, recorded at the win.
        // Score milestones below stay active in every mode: a 10k Rush
        // run is a genuine one-run score feat.
        if mode == .classic, score > best {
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

    /// EXCEED 2: the chain-heat state (1.0 = just went hot at x5+, 0.0 =
    /// burned out). Drives the HOT chip and the flame color; the shimmer
    /// itself lives in the scene. Look fix: ignition also fires the
    /// Chain HOT notification (priority 2) — one pill, never a banner.
    func mergeScene(_ scene: MergeScene, didChangeChainHeat heat: CGFloat) {
        chainHot = heat > 0
        if heat > 0 {
            showNotification("CHAIN ×\(combo) · HOT", priority: 2)
        }
    }

    /// Rush countdown, once per second from the scene. The HUD reads this.
    func mergeScene(_ scene: MergeScene, didChangeRushTimeRemaining remaining: TimeInterval) {
        if rushTimeRemaining != remaining { rushTimeRemaining = remaining }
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
            // EXCEED 1: the Forge fires for the rest of this run (the
            // scene doubles merge points from here on), the Supernova is
            // recorded in the Codex with a unique shard pattern, and the
            // first Supernova of the day pays 25 bonus Embers.
            forgeFiredThisRun = true
            // Look fix: the Supernova is the top-priority event (5) —
            // one pill combining the Forge firing and the live chain,
            // plus the view-layer shake. No in-scene banner.
            showNotification("SUPERNOVA · FORGE FIRED ×2" + chainSuffix, priority: 5)
            requestShake()
            let todayKey = DailyChallenge.todayKey()
            let isMasterwork = masterworkPendingCount > 0
            if isMasterwork {
                masterworkPendingCount -= 1
                persistMasterworkPending()
            }
            supernovaRecords.append(SupernovaRecord(
                index: supernovaRecords.count + 1, dateKey: todayKey,
                patternSeed: ShardPattern.seed(forIndex: supernovaRecords.count + 1, dateKey: todayKey),
                masterwork: isMasterwork))
            persistSupernovaRecords()
            if lastSupernovaBonusDateKey != todayKey {
                lastSupernovaBonusDateKey = todayKey
                persistLastSupernovaBonus()
                grant(embers: Reforge.firstSupernovaOfDayBonus,
                      xp: Reforge.firstSupernovaOfDayBonus)
            }
        }
        persistLifetimeQuestStats()
        persistWeeklyTotals()
        checkAchievements()
        // A merge in Rescue can clear the pile to the win line.
        checkRescueWin()
    }

    func mergeScene(_ scene: MergeScene, didReachMilestone milestone: ScoreMilestone) {
        markMilestone(milestone)
        // Look fix: a Prism creation is priority 4 — one "PRISM!" pill
        // (with the live chain suffix) plus the view-layer shake. The
        // first-Supernova milestone has no pill of its own: the
        // Supernova pill from didMerge already announced it. Score
        // milestones stay silent (the game-over screen lists them).
        if milestone == .firstPrism {
            showNotification("PRISM!" + chainSuffix, priority: 4)
            requestShake()
        }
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
    /// View-layer shake phase: 0 = still, animated 0 → 1 on each
    /// shakeNonce bump (Supernova / Prism), then reset. The SpriteView
    /// shakes; the HUD and the physics world never do.
    @State private var shakePhase: CGFloat = 0
    @EnvironmentObject var store: StoreManager
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                SpriteView(scene: viewModel.scene(for: geo.size))
                    .modifier(ShakeEffect(animatableData: shakePhase))
                    .onChange(of: viewModel.shakeNonce) { _, _ in
                        guard !reduceMotion else { return }
                        shakePhase = 0
                        withAnimation(.easeOut(duration: 0.4)) { shakePhase = 1 }
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(450))
                            shakePhase = 0
                        }
                    }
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
                // fixedSize: the HUD must stay its ideal height. Without
                // it, any flexible view inside lets the ZStack's
                // full-height proposal stretch the HUD to fill the screen
                // (status mid-screen, hook strip at the bottom).
                HUDView(viewModel: viewModel)
                    .fixedSize(horizontal: false, vertical: true)
                // EXCEED 2: the Cascade Composer's rising flame, beside
                // the jar. One flame per chain level (capped at 6 shown),
                // stacked hottest-on-top and reddening from x5 — the chain
                // you are holding, at a glance, without leaving the jar.
                // Overlay only: it never takes taps.
                if viewModel.combo >= 1 && !viewModel.isGameOver {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            VStack(spacing: 0) {
                                ForEach((0..<min(viewModel.combo, 6)).reversed(), id: \.self) { level in
                                    Image(systemName: "flame.fill")
                                        .font(.system(size: 12 + CGFloat(level) * 3.5, weight: .black))
                                        .foregroundColor(level >= 4 ? Palette.danger.swiftUIColor : Palette.best.swiftUIColor)
                                }
                                Text("×\(viewModel.combo)")
                                    .font(.caption2.weight(.black))
                                    .foregroundColor(.white.opacity(0.9))
                            }
                            .padding(.trailing, 2)
                        }
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .animation(.easeInOut(duration: 0.15), value: viewModel.combo)
                }
                VStack {
                    Spacer()
                    // Earned jar tools: wide rounded-rect buttons below
                    // the jar (look fix, review §1A), thumb-reachable,
                    // never covering physics. They appear only once
                    // earned, and only during a run.
                    if !viewModel.earnedTools.isEmpty && !viewModel.isGameOver {
                        HStack(spacing: 12) {
                            ForEach(JarTool.allCases) { tool in
                                if viewModel.earnedTools.contains(tool) {
                                    let used = viewModel.usedTools.contains(tool)
                                    Button {
                                        SoundManager.shared.play(.click)
                                        Haptics.selection()
                                        _ = viewModel.useTool(tool)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: used ? "checkmark.circle.fill" : tool.systemImage)
                                            Text(tool.name)
                                        }
                                        .font(.subheadline.weight(.bold))
                                        .foregroundColor(.white.opacity(used ? 0.45 : 0.95))
                                        .frame(minWidth: 100, minHeight: 54)
                                        .background(.white.opacity(0.12))
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12)
                                            .stroke(Color(red: 0.9, green: 0.65, blue: 0.25).opacity(0.5), lineWidth: 1))
                                    }
                                    .disabled(used)
                                    .accessibilityLabel("\(tool.name) tool: \(tool.detail)")
                                }
                            }
                        }
                        .padding(.bottom, 8)
                    }
                    // Tier strip: the miniature progression ladder — our
                    // actual six tiers up to Prism, Batch 1 art, each
                    // orb sized by its real radius (Prism anchors the
                    // strip). Display-only; the dropper holds the orb.
                    HStack(spacing: 4) {
                        ForEach(BlobTier.allCases) { tier in
                            BlobPreviewView(tier: tier, theme: store.selectedTheme,
                                            size: 26, proportionalAnchor: .prism).equatable()
                            if tier != .prism {
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(.white.opacity(0.4))
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.35))
                    .clipShape(Capsule())
                    .padding(.bottom, 20)
                }
            }
            .onAppear {
                let scene = viewModel.scene(for: geo.size)
                scene.reduceMotion = reduceMotion
                viewModel.reduceMotion = reduceMotion
                let saved = scene.snapshot(continueUsed: viewModel.continueUsed, isNewBest: viewModel.isNewBest)
                viewModel.currentTier = saved.current
                viewModel.nextTier = saved.next
            }
            .onChange(of: reduceMotion) { _, value in
                viewModel.scene(for: geo.size).reduceMotion = value
                viewModel.reduceMotion = value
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

/// Compact top band (look fix, review §1A): ~96pt tall, ~40% narrower
/// than the old HUD. Row 1 is score / one status line / NEXT preview /
/// Forge + Settings. Row 2 is a fixed-height (36pt) slot holding EITHER
/// the hook strip (active quest + progress, Forge Rank + XP, streak,
/// next unlock) OR the single event-notification pill — never both, so
/// the row never changes height and no banner ever overlaps the play
/// area. The DROP preview is gone: the dropper claw above the jar
/// shows the current orb.
private struct HUDView: View {
    @ObservedObject var viewModel: GameViewModel
    @EnvironmentObject var store: StoreManager
    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("SCORE")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(Palette.score.swiftUIColor)
                    Text("\(viewModel.score)")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundColor(.white)
                        .contentTransition(.numericText())
                    HStack(spacing: 4) {
                        Text("BEST")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.white.opacity(0.55))
                        Text("\(viewModel.best)")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(Palette.best.swiftUIColor)
                    }
                }
                // One status line, highest priority wins: the chain you
                // are holding, the fired Forge, the mode clock, then the
                // next target. Never a stack of chips.
                // NO vertical Spacer here: a Spacer inside the HUD makes
                // the whole HUD flexible, and the ZStack's full-height
                // proposal then stretches it to fill the screen — the
                // status line landed mid-screen and the hook strip at the
                // bottom (CI 48290179491). The line is a fixed child of
                // the row, optically centered on the score value.
                statusLine
                    .padding(.top, 16)
                Spacer()
                VStack(spacing: 2) {
                    Text("NEXT")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white.opacity(0.55))
                    BlobPreviewView(tier: viewModel.nextTier,
                                    theme: store.selectedTheme, size: 34,
                                    proportionalAnchor: .bloom).equatable()
                }
                Button {
                    SoundManager.shared.play(.click)
                    Haptics.selection()
                    viewModel.showForge = true
                } label: {
                    Image(systemName: "flame.fill")
                        .font(.title3)
                        .foregroundColor(.white.opacity(0.9))
                        .padding(8)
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
                        .font(.title3)
                        .foregroundColor(.white.opacity(0.9))
                        .padding(8)
                        .background(.white.opacity(0.12))
                        .clipShape(Circle())
                }
                .accessibilityLabel("Settings")
                .padding(.top, 2)
            }
            // Row 2: the separate layout zone. Notification pill wins
            // while an event is live; the hook strip owns the slot the
            // rest of the time.
            if let note = viewModel.activeNotification {
                Text(note)
                    .font(.caption.weight(.black))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color(red: 0.35, green: 0.2, blue: 0.08).opacity(0.92))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color(red: 0.9, green: 0.65, blue: 0.25), lineWidth: 1))
                    .frame(height: 36)
                    .transition(.scale.combined(with: .opacity))
            } else {
                HookStripView(viewModel: viewModel)
                    .frame(height: 36)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .animation(.easeInOut(duration: 0.15), value: viewModel.combo)
    }

    @ViewBuilder
    private var statusLine: some View {
        if viewModel.chainHot && viewModel.combo >= 2 {
            HStack(spacing: 4) {
                Image(systemName: "flame.fill")
                Text("CHAIN ×\(viewModel.combo) · HOT")
            }
            .font(.caption.weight(.black))
            .foregroundColor(Palette.danger.swiftUIColor)
        } else if viewModel.combo >= 2 {
            HStack(spacing: 4) {
                Image(systemName: "flame.fill")
                Text("CHAIN ×\(viewModel.combo)")
            }
            .font(.caption.weight(.black))
            .foregroundColor(Palette.best.swiftUIColor)
        } else if viewModel.forgeFiredThisRun {
            HStack(spacing: 4) {
                Image(systemName: "flame.fill")
                Text("FORGE FIRED · ×2")
            }
            .font(.caption.weight(.black))
            .foregroundColor(Palette.best.swiftUIColor)
        } else if viewModel.mode == .rush {
            let remaining = viewModel.rushTimeRemaining
            HStack(spacing: 4) {
                Image(systemName: "timer")
                Text("\(Int(remaining) / 60):\(String(format: "%02d", Int(remaining) % 60))")
            }
            .font(.title3.weight(.black))
            .foregroundColor(remaining <= 30 ? Palette.danger.swiftUIColor : .white)
        } else if viewModel.mode == .rescue {
            Text("RESCUE · CLEAR THE JAR")
                .font(.caption2.weight(.black))
                .foregroundColor(Palette.best.swiftUIColor)
        } else if viewModel.isDailyRun {
            Text("DAILY CHALLENGE")
                .font(.caption2.weight(.black))
                .foregroundColor(Palette.best.swiftUIColor)
        } else if let next = viewModel.nextMilestone {
            Text("TARGET \(next.title.uppercased())")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
                .lineLimit(1)
        }
    }
}

/// The live hook strip: the first active quest with its progress bar,
/// the Forge Rank with XP progress, the daily streak, and the next
/// unlock. Compact, on the gameplay screen, never a sheet — the
/// standing continuous-play rule. Shows only while no event
/// notification owns the slot.
private struct HookStripView: View {
    @ObservedObject var viewModel: GameViewModel
    var body: some View {
        HStack(spacing: 10) {
            if let instance = viewModel.activeQuests.first,
               let def = instance.definition {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(def.title) \(viewModel.progress(for: def))/\(def.target)")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.white.opacity(0.9))
                        .lineLimit(1)
                    ProgressView(value: Double(min(viewModel.progress(for: def), def.target)),
                                 total: Double(def.target))
                        .progressViewStyle(.linear)
                        .tint(Palette.best.swiftUIColor)
                        .frame(height: 3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 2) {
                let progress = viewModel.forgeRankProgress
                Text("RANK \(progress.rank) \(ForgeRank.title(for: progress.rank).uppercased())")
                    .font(.caption2.weight(.black))
                    .foregroundColor(Palette.best.swiftUIColor)
                    .lineLimit(1)
                Text("\(progress.intoRank)/\(progress.needed) XP")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.55))
                    .lineLimit(1)
            }
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 3) {
                    Image(systemName: "flame.fill")
                    Text("\(viewModel.dailyStreak)")
                }
                .font(.caption2.weight(.bold))
                .foregroundColor(.white.opacity(0.9))
                if let unlock = ForgeUnlock.all.first(where: { !$0.isUnlocked(atRank: viewModel.forgeRank) }) {
                    Text("NEXT: \(unlock.name.uppercased())")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                } else {
                    Text("ALL UNLOCKED")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
        }
    }
}

// MARK: - Blob preview (tiny SpriteKit scene reusing the real renderer)

struct BlobPreviewView: View, Equatable {
    let tier: BlobTier
    let theme: BlobTheme
    let size: CGFloat
    /// When set, the orb renders at its real radius, scaled so the
    /// anchor tier fills the view (radius size*0.30) — the tier strip
    /// and the NEXT preview show the true size ladder, not six
    /// same-size orbs. Floored at size*0.14 so the smallest tier stays
    /// visible. Nil = the old fixed radius (Codex, settings).
    var proportionalAnchor: BlobTier? = nil

    var body: some View {
        SpriteView(scene: makeScene(), options: [.allowsTransparency])
            .frame(width: size, height: size)
            .clipShape(Circle())
    }

    private func makeScene() -> SKScene {
        let scene = SKScene(size: CGSize(width: size, height: size))
        scene.scaleMode = .resizeFill
        scene.backgroundColor = .clear
        let radius: CGFloat
        if let anchor = proportionalAnchor {
            radius = max(size * 0.14, tier.radius * (size * 0.30 / anchor.radius))
        } else {
            radius = size * 0.30
        }
        let node = GlassRenderer.mergeBlobNode(radius: radius, tier: tier, theme: theme)
        node.position = CGPoint(x: size / 2, y: size / 2)
        scene.addChild(node)
        return scene
    }
}

/// View-layer screen shake (look fix): a small jitter of the SpriteView
/// only — the HUD stays still, the physics world never moves, and it
/// only fires on the view model's shakeNonce (Supernova / Prism,
/// Reduce-Motion-gated). ~0.4s, ±7pt horizontal, ±3pt vertical.
private struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        let dx = 7 * sin(animatableData * .pi * 2 * 3)
        let dy = 3 * cos(animatableData * .pi * 2 * 3)
        return ProjectionTransform(CGAffineTransform(translationX: dx, y: dy))
    }
}
