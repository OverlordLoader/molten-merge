import SwiftUI
import SpriteKit
import UIKit

/// Bridges the SpriteKit scene and SwiftUI. Owns score/best/run state and
/// forwards taps into the scene. All scene callbacks arrive on the main thread.
@MainActor
final class GameViewModel: ObservableObject, MergeSceneDelegate {
    @Published var recoveryNotice: String?
    @Published var score = 0
    @Published var best: Int
    @Published var currentTier: BlobTier = .spark
    @Published var nextTier: BlobTier = .ember
    /// Live cascade multiplier: 1 = single merge, 2+ = chain, 0 = no chain.
    @Published var combo = 0
    // MARK: - Look fix: single-slot notification + view-layer shake
    /// The one compact event notification shown in the HUD's second
    /// row (the separate layout zone). Only one notification is ever
    /// shown: the event-priority system (Supernova 5 > Prism 4 >
    /// Chain HOT 2) decides which, and simultaneous info combines
    /// into one pill ("SUPERNOVA · ×24 CHAIN"). Ordinary merges show
    /// no pill — the scene's small "+points" popup is the feedback.
    /// The pill auto-clears after ~1.6s; the hook strip returns
    /// underneath it, so the row never changes height.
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
    /// Package H (review B1): the in-app Reduce Motion override (nil =
    /// follow the system switch). The effective value is applied to
    /// GlassRenderer, the scene, and this view model by
    /// applyReduceMotion(). The view sets systemReduceMotion from the
    /// accessibility environment on appear/change; Settings writes the
    /// override through this property, which re-applies immediately.
    var systemReduceMotion = false
    var reduceMotionOverride: Bool? {
        get { defaults.object(forKey: MergeGame.reduceMotionKey) as? Bool }
        set {
            defaults.set(newValue, forKey: MergeGame.reduceMotionKey)
            applyReduceMotion()
        }
    }
    var effectiveReduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    func applyReduceMotion() {
        let value = effectiveReduceMotion
        GlassRenderer.reduceMotion = value
        scene?.reduceMotion = value
        reduceMotion = value
    }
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
    /// Classic best: a Rush score attack is not an endless run. Rush is
    /// untimed (Package F — the 120s countdown is removed, review §2 Q1)
    /// and hidden from the mode picker until Henry defines an untimed
    /// Rush rule; the mode, its unlock, and its best survive.
    @Published var bestRushScore = 0
    /// Best Rescue clear time in seconds (0 = never cleared). Lower wins.
    @Published var bestRescueTime: TimeInterval = 0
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
    /// One use of each tool per run (Package F delegated decision —
    /// see JarTool.maxUsesPerToolPerRun); unused tools are lost on
    /// restart. Enforced in exactly one place (useTool, via
    /// toolUsesRemaining).
    @Published var earnedTools: Set<JarTool> = []
    @Published var usedTools: Set<JarTool> = []
    /// Bomb target selection (Package F, review §4D): true while the
    /// player is picking the orb to remove. The scene is paused and
    /// taps select instead of dropping. Confirm removes the orb and
    /// consumes the Bomb; cancel consumes nothing.
    @Published var isBombTargeting = false
    /// The orb the player picked for the Bomb (scene coordinates), or
    /// nil while no orb is picked yet.
    var bombSelectedPoint: CGPoint?
    /// EXCEED 4: Quench. Earned by creating a Prism this run; usable
    /// once, only while the pile is crowded. Run-scoped, cleared by
    /// restart(), carried in the snapshot so a relaunch does not
    /// re-grant it.
    @Published var quenchEarned = false
    @Published var quenchUsed = false
    /// True while a Quench is running (physics frozen, one orb being
    /// dragged). The scene owns the timer; this mirrors it for the UI.
    @Published var quenchActive = false
    /// True once the Quench drag has grabbed an orb (the drag gesture
    /// calls begin once, then moves). Reset on drag end / quench end.
    var quenchDragInProgress = false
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
        // Bomb targeting pauses the scene too (review §4D: pause during
        // Bomb target selection). The scene stays paused while ANY of
        // these is true; closing the last one resumes it.
        scene?.setSuspended(showSettings || showForge || !appActive || isBombTargeting)
    }

    func saveRun() {
        guard let scene else { return }
        var saved = scene.snapshot(continueUsed: continueUsed, isNewBest: isNewBest)
        // EXCEED 4: the Quench state rides in the snapshot so a relaunch
        // does not re-grant it (the scene does not own this bookkeeping).
        saved.quenchEarned = quenchEarned
        // Package K mid-drag save loophole: if an orb has been
        // grabbed/moved, the snapshot preserves the moved orb, so
        // the use is spent in the save even if the drag never ends.
        saved.quenchUsed = quenchUsed || (quenchActive && quenchDragInProgress)
        if saved.isValid, let data = try? JSONEncoder().encode(saved) {
            defaults.set(data, forKey: saveKey)
        }
    }

    /// Returns the (cached) scene for this view size, creating it on first call.
    /// The safe-area insets come from the SwiftUI host (the scene is
    /// full-screen); the layout reserves them explicitly (review §4A).
    func scene(for size: CGSize, safeTop: CGFloat = 0, safeBottom: CGFloat = 0) -> MergeScene {
        if let scene {
            if sceneSize != size || scene.safeTop != safeTop || scene.safeBottom != safeBottom {
                scene.safeTop = safeTop
                scene.safeBottom = safeBottom
                scene.resizePreservingRun(to: size)
                sceneSize = size
            }
            return scene
        }
        let scene = MergeScene(size: size)
        scene.scaleMode = .resizeFill
        scene.theme = StoreManager.shared.selectedTheme
        scene.safeTop = safeTop
        scene.safeBottom = safeBottom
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
            // EXCEED 4: a relaunched run keeps its Quench state — an
            // earned Quench stays earned, a used one stays used.
            quenchEarned = saved.quenchEarned
            quenchUsed = saved.quenchUsed
            pendingSnapshot = nil
        } else if mode == .rescue {
            // A fresh Rescue launch (no run to restore) starts packed.
            scene.dealRescuePile()
        }
        scene.gameDelegate = self
        updateSuspension()
        return scene
    }

    /// Drops a blob at a SwiftUI view point (origin top-left).
    func drop(at point: CGPoint, in size: CGSize) {
        // Package K: VoiceOver drop must not bypass a frozen Quench.
        guard !isGameOver, !showSettings, !showForge, appActive, !quenchActive else { return }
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

    /// Unequips the jar/background cosmetic (back to Classic).
    func unequipCosmetic(kind: CosmeticKind) {
        switch kind {
        case .jar:
            equippedJarID = nil
            defaults.removeObject(forKey: MergeGame.equippedJarKey)
        case .background:
            equippedBackgroundID = nil
            defaults.removeObject(forKey: MergeGame.equippedBackgroundKey)
        case .skin:
            StoreManager.shared.selectTheme(.classic)
        }
        applyEquippedCosmeticsToScene()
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

    /// Uses left for one tool this run. THE single enforcement point
    /// for the tool budget (Package F delegated decision: one use of
    /// each tool per run — JarTool.maxUsesPerToolPerRun). Nothing else
    /// in the app counts tool uses.
    func toolUsesRemaining(_ tool: JarTool) -> Int {
        JarTool.maxUsesPerToolPerRun - (usedTools.contains(tool) ? 1 : 0)
    }

    /// Uses an earned, unused tool. Returns false when nothing is
    /// available, the run is over, or a sheet is open. Tools work the same
    /// in every mode — earned only by play in that run, one use of each
    /// per run, never bought, never touching the score multiplier — and
    /// a Bomb that clears the last Rescue orb can win the run (a merge
    /// is not the only way the pile shrinks). Bomb does NOT remove
    /// anything here: it enters target selection (review §4D) — the
    /// removal happens on confirm, and cancel consumes nothing.
    @discardableResult
    func useTool(_ tool: JarTool) -> Bool {
        // Package L: tool modes are mutually exclusive. During Bomb
        // targeting the scene is paused, so Shuffle/Swap used to be
        // spent with no effect; Bomb could also start during a
        // Quench and hide its Cancel (r3 review). Any active mode
        // rejects every tool, use unspent.
        guard earnedTools.contains(tool), toolUsesRemaining(tool) > 0,
              !isGameOver, !showSettings, !showForge, appActive,
              !isBombTargeting, !quenchActive,
              let scene else { return false }
        switch tool {
        case .shuffle:
            scene.shuffleJar()
            usedTools.insert(tool)
        case .swap:
            scene.swapNextTier()
            usedTools.insert(tool)
        case .bomb:
            // Enter target selection; the budget is consumed on confirm,
            // not on entry — a cancelled Bomb costs nothing.
            isBombTargeting = true
            bombSelectedPoint = nil
            updateSuspension()
            return true
        }
        checkRescueWin()
        return true
    }

    /// Picks the Bomb target at a SwiftUI view point (origin top-left).
    /// Returns true when an orb was picked (the ring shows it).
    func selectBombTarget(at point: CGPoint, in size: CGSize) -> Bool {
        guard isBombTargeting, let scene else { return false }
        // Convert the SwiftUI point to scene coordinates (y flipped).
        let scenePoint = CGPoint(x: point.x, y: size.height - point.y)
        guard let blob = scene.bombTarget(at: scenePoint) else { return false }
        bombSelectedPoint = blob.position
        return true
    }

    /// Confirms the Bomb: removes the picked orb (one atomic removal,
    /// no score, no blast damage) and consumes the Bomb budget.
    func confirmBomb() -> Bool {
        guard isBombTargeting, let scene, let point = bombSelectedPoint else { return false }
        // Re-resolve the orb at the picked point (the scene paused, so
        // it has not moved since selection).
        guard let blob = scene.bombTarget(at: point) else { return false }
        scene.applyBomb(to: blob)
        usedTools.insert(.bomb)
        isBombTargeting = false
        bombSelectedPoint = nil
        updateSuspension()
        checkRescueWin()
        return true
    }

    /// Cancels Bomb target selection: nothing is removed, nothing is
    /// consumed, the scene resumes.
    func cancelBomb() {
        guard isBombTargeting else { return }
        scene?.clearBombTarget()
        isBombTargeting = false
        bombSelectedPoint = nil
        updateSuspension()
    }

    /// Whether the Quench is available right now: earned by a Prism
    /// this run, not used yet, pile crowded, run live. (EXCEED 4.)
    var quenchAvailable: Bool {
        quenchEarned && !quenchUsed && !isGameOver
            && !showSettings && !showForge && appActive
            && (scene?.isCrowded ?? false) && !quenchActive
            && !isBombTargeting  // Package L: exclusive modes
    }

    /// Starts a Quench (EXCEED 4): freezes physics while the
    /// player drags one orb. Returns false when unavailable.
    func useQuench() -> Bool {
        guard quenchAvailable, let scene else { return false }
        scene.startQuench()
        quenchActive = true
        return true
    }

    /// The Quench ended (drag done or cancelled): the use is spent,
    /// physics has resumed. Called by the scene delegate.
    func mergeSceneQuenchDidEnd(_ scene: MergeScene) {
        quenchActive = false
        quenchDragInProgress = false
        quenchUsed = true
        saveRun()
    }

    /// Quench cancelled: orb restored by the scene, use NOT spent.
    /// Package L: persist immediately — a mid-drag save followed
    /// by cancel + reload used to restore the moved orb AND the
    /// spent use, because cancel never saved (r3 review).
    func mergeSceneQuenchDidCancel(_ scene: MergeScene) {
        quenchActive = false
        quenchDragInProgress = false
        saveRun()
    }

    /// Cancel button on the Quench hint (Package K).
    func cancelQuench() {
        guard quenchActive, let scene else { return }
        quenchDragInProgress = false
        scene.cancelQuench()
    }

    /// Begins the Quench drag at a SwiftUI view point. Returns true
    /// when an orb was grabbed.
    func beginQuenchDrag(at point: CGPoint, in size: CGSize) -> Bool {
        guard quenchActive, let scene else { return false }
        let scenePoint = CGPoint(x: point.x, y: size.height - point.y)
        let grabbed = scene.beginQuenchDrag(at: scenePoint)
        quenchDragInProgress = grabbed
        return grabbed
    }

    /// Moves the dragged Quench orb to a SwiftUI view point.
    func moveQuenchDrag(to point: CGPoint, in size: CGSize) {
        guard quenchActive, quenchDragInProgress, let scene else { return }
        let scenePoint = CGPoint(x: point.x, y: size.height - point.y)
        scene.moveQuenchDrag(to: scenePoint)
    }

    /// Ends the Quench drag (the one move is spent).
    func endQuenchDrag() {
        guard quenchActive, let scene else { return }
        quenchDragInProgress = false
        scene.endQuenchDrag()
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
    /// Rush shares its score and best (Package F: Rush is untimed — no
    /// "120 seconds" anywhere); Rescue shares its clear time and best
    /// (or the score when the jar overflowed instead).
    var runShareText: String {
        if isDailyRun {
            return "Molten Merge Daily \(DailyChallenge.todayKey()): \(score) pts · \(dailyStreak)-day streak · Best \(best) · Forge Rank \(forgeRank) \(ForgeRank.title(for: forgeRank))"
        }
        switch mode {
        case .rush:
            return "Molten Merge Rush — I scored \(score) (Best Rush \(bestRushScore)) · Forge Rank \(forgeRank) \(ForgeRank.title(for: forgeRank)) · Can you beat it?"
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

    /// First active quest that is not yet complete (Package F, defect
    /// e). The retention strip shows this one — never a completed quest
    /// at 13/5 (over target). Nil when every active quest is complete.
    var firstIncompleteQuest: QuestInstance? {
        activeQuests.first { instance in
            guard let def = instance.definition else { return false }
            return progress(for: def) < def.target
        }
    }

    /// Today's Daily status for the retention strip: "1/1 done" once
    /// today's Daily has a result, "0/1 today" before that. A streak
    /// is recognition only — a missed day never removes anything.
    var dailyStatusText: String {
        dailyResults[DailyChallenge.todayKey()] != nil ? "1/1 done" : "0/1 today"
    }

    /// Progress toward one unlock, as a whole percent, in the rank
    /// interval that leads to it (review §4F: earned XP within the
    /// relevant unlock interval divided by its XP span). The interval
    /// for an unlock at rank R is [totalXP(R-1), totalXP(R)].
    func unlockProgressPercent(for unlock: ForgeUnlock) -> Int {
        let lo = ForgeRank.totalXP(for: unlock.requiredRank - 1)
        let hi = ForgeRank.totalXP(for: unlock.requiredRank)
        guard hi > lo else { return 100 }
        let pct = Double(forgeXP - lo) / Double(hi - lo) * 100
        return max(0, min(100, Int(pct)))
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
        // Package F: Bomb targeting and Quench are run-scoped too — a
        // fresh run starts with neither active, and the Quench un-earned.
        isBombTargeting = false
        bombSelectedPoint = nil
        scene?.clearBombTarget()
        quenchEarned = false
        quenchUsed = false
        quenchActive = false
        quenchDragInProgress = false
        rankUpThisRun = nil
        rankAtRunStart = forgeRank
        // Package D: a fresh run resets the mode win state. The selected
        // mode itself survives restart (and relaunch).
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
        // Package D: the mode configures the scene before reset — a
        // Rescue run gets a fresh deal after reset (reset clears the
        // pile; the deal is the run). Rush is untimed (Package F), so
        // there is no clock to set.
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
        // The Classic best is Classic-only: a Rush score or a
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
                // EXCEED 4: creating a Prism earns the Quench for this
                // run (usable once, only while the pile is crowded).
                quenchEarned = true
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
                SpriteView(scene: viewModel.scene(for: geo.size, safeTop: geo.safeAreaInsets.top, safeBottom: geo.safeAreaInsets.bottom))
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
                        // Bomb targeting only: a tap picks the orb to
                        // remove, it never drops. Drops come from the
                        // drag's onEnded (Package H, review A3-19) —
                        // the old tap-drop path let the claw teleport
                        // at release without ever aiming.
                        if viewModel.isBombTargeting {
                            _ = viewModel.selectBombTarget(at: location, in: geo.size)
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                // Quench drag: move the one grabbed orb.
                                // The drag begins only after 8pt of
                                // movement, so a tap during a Quench
                                // never grabs-and-releases (which would
                                // waste the Quench). Bomb targeting:
                                // drags do not aim (taps select).
                                // Otherwise aim on every move — the claw
                                // tracks the finger while held, and the
                                // drop on release lands where it aimed.
                                if viewModel.quenchActive {
                                    if !viewModel.quenchDragInProgress,
                                       hypot(value.translation.width, value.translation.height) > 8 {
                                        _ = viewModel.beginQuenchDrag(at: value.startLocation, in: geo.size)
                                    }
                                    if viewModel.quenchDragInProgress {
                                        viewModel.moveQuenchDrag(to: value.location, in: geo.size)
                                    }
                                } else if !viewModel.isBombTargeting {
                                    viewModel.aim(at: value.location, in: geo.size)
                                }
                            }
                            .onEnded { value in
                                if viewModel.quenchActive {
                                    // Only end a drag that began — a tap
                                    // during a Quench must not end it.
                                    if viewModel.quenchDragInProgress {
                                        viewModel.endQuenchDrag()
                                    }
                                } else if !viewModel.isBombTargeting {
                                    viewModel.drop(at: value.location, in: geo.size)
                                }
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
                // EXCEED 2's rising flame column is REMOVED (Package F,
                // defect f — it was clipped at the right screen edge).
                // The chain lives in the headspace badge (scene, left of
                // the claw) and the status line; the flame column's job
                // is done by those two, without covering the pile.
                // Package H (review A2-2): the Bomb bar and Quench
                // button lived here and grew the footer upward into
                // the jar (the scene reserves only 78pt). They now
                // live in the HUD row-2 notification slot, so the
                // footer is ALWAYS tools 44 + gap 4 + stack 2 + tier
                // 22 + bottom 4 = 76pt + safeBottom, 2pt clear of the
                // floor, and no conditional row can cover physics.
                // (Count-gate fix, Package G: the old footer was 92pt
                // + safeBottom — the default 8pt VStack spacing + 8pt
                // paddings were uncounted — so the tools row sat 14pt
                // above the physics floor and clipped floor-resting
                // large orbs. Spacing 2 + the trims below fixed it.)
                VStack(spacing: 2) {
                    Spacer()
                    // Jar tools (review §4A): all three, always visible
                    // during a run — never covering physics, below the
                    // jar. Each 120x44 at the 390 reference (proportional
                    // here: (width - 30) / 3). A locked tool is dimmed
                    // with a lock; tapping it explains its earning rule
                    // in the notification slot (review §4D). A ready
                    // tool is highlighted; a used one shows a checkmark.
                    // Per-tool state, never a shared "1 USE LEFT" badge
                    // (Package F delegated decision: one use of EACH
                    // tool per run — the mock's shared badge was drawn
                    // under the overridden one-total reading).
                    if !viewModel.isGameOver {
                        let toolWidth = (geo.size.width - 30) / 3
                        HStack(spacing: 5) {
                            ForEach(JarTool.allCases) { tool in
                                let earned = viewModel.earnedTools.contains(tool)
                                let used = viewModel.usedTools.contains(tool)
                                let ready = earned && !used
                                let stateText = used ? "Used." : (earned ? "Ready." : "Locked. " + tool.earningRule)
                                Button {
                                    SoundManager.shared.play(.click)
                                    Haptics.selection()
                                    if !earned {
                                        viewModel.showNotification(tool.earningRule, priority: 1)
                                    } else if ready {
                                        _ = viewModel.useTool(tool)
                                    }
                                } label: {
                                    // Package H (review A1-5): no
                                    // READY/LOCKED/USED caption under
                                    // every tool — state rides on the
                                    // icon + background tint. The full
                                    // sentence stays in accessibilityLabel.
                                    VStack(spacing: 1) {
                                        HStack(spacing: 4) {
                                            Image(systemName: used ? "checkmark.circle.fill" : (earned ? tool.systemImage : "lock.fill"))
                                            Text(tool.name)
                                        }
                                        .font(.subheadline.weight(.bold))
                                        Text(used ? "USED" : (earned ? "READY" : "LOCKED"))
                                            .font(.system(size: 9, weight: .black))
                                            .foregroundColor(.white.opacity(0.65))
                                    }
                                    .foregroundColor(.white.opacity(earned ? 0.95 : 0.45))
                                    .frame(width: toolWidth, height: 44)
                                    .background(ready ? (store.selectedTheme == .frostbite
                                        ? Color(red: 0.10, green: 0.28, blue: 0.48)
                                        : Color(red: 0.32, green: 0.22, blue: 0.08))
                                        : Color(red: 0.07, green: 0.06, blue: 0.08))
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12)
                                        .stroke((store.selectedTheme == .frostbite
                                            ? Color(red: 0.45, green: 0.75, blue: 1.0)
                                            : Color(red: 0.9, green: 0.65, blue: 0.25)).opacity(ready ? 0.9 : 0.5), lineWidth: 1))
                                }
                                .disabled(used)
                                .accessibilityLabel(tool.name + " tool: " + tool.detail + " " + stateText)
                            }
                        }
                        .padding(.bottom, 2)
                    }
                    // Tier strip: the miniature progression ladder.
                    // Package K: bottom padding is 4, NOT safeBottom+4
                    // — the GeometryReader already sits inside the
                    // safe area, so adding the inset again pushed the
                    // tools row 18pt into the playfield and sliced
                    // floor orbs. Footer is now 78pt from the safe-
                    // area bottom; scene floor reserve is 92.
                    HStack(spacing: 4) {
                        Text("TIERS")
                            .font(.caption2.weight(.black))
                            .foregroundColor(.white.opacity(0.55))
                        ForEach(BlobTier.allCases) { tier in
                            BlobPreviewView(tier: tier, theme: store.selectedTheme,
                                            size: 24, proportionalAnchor: .prism).equatable()
                            if tier != .prism {
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(.white.opacity(0.4))
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 1)
                    .background(Color(red: 0.07, green: 0.06, blue: 0.08))
                    .clipShape(Capsule())
                    .padding(.bottom, 4)
                }
            }
            .onAppear {
                let scene = viewModel.scene(for: geo.size, safeTop: geo.safeAreaInsets.top, safeBottom: geo.safeAreaInsets.bottom)
                viewModel.systemReduceMotion = reduceMotion
                viewModel.applyReduceMotion()
                let saved = scene.snapshot(continueUsed: viewModel.continueUsed, isNewBest: viewModel.isNewBest)
                viewModel.currentTier = saved.current
                viewModel.nextTier = saved.next
            }
            .onChange(of: reduceMotion) { _, value in
                viewModel.systemReduceMotion = value
                viewModel.applyReduceMotion()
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
                SettingsView(viewModel: viewModel)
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

/// Compact top band (Package F, review §4A; Package H trims it to
/// 82pt below the safe area: score row 42 + gap 2 + row 2 36 + top
/// padding 2 — Package H1: row 2 is 36pt, not 28pt, because the
/// retention strip needs two lines to read in full; Package H's
/// one-line cells truncated mid-word, "QUEST 3/5 me…", "STRE…",
/// "NEXT…"). Row 1 is the score strip (42pt): SCORE / BEST / NEXT /
/// Forge / Settings, all in one line — the review's "Score, best, next,
/// Forge and settings" (x=10–380, y=47–89). Row 2 is the single
/// notification slot (36pt): Bomb bar > Quench > event pill >
/// retention strip, one occupant at a time. The strip's five equal
/// cells — RANK, QUEST, DAILY, STREAK, NEXT UNLOCK — are live model
/// values, never decorative text (review §2 Q1). The strip replaces the
/// old hook strip (defect a: "RANK 8 PRISM MAST…" truncated — five
/// equal cells with scaled text cannot truncate; defect h, the mock's
/// "DAILY 1/1 done" crowding the STREAK column, is fixed by the equal
/// widths + gutters). The DROP preview is gone: the dropper claw inside
/// the jar shows the current orb. Row 2 holds ONE occupant — never two,
/// so the row never changes height and no banner ever overlaps the
/// play area.
/// Package M: HUD row-1 layout budget, shared by the view and the
/// acceptance text-fit check so the check measures the same widths
/// the view actually allocates (r4: SE rendered "TARGET FIRS…" at
/// the 0.5 scale floor — minimumScaleFactor alone cannot fix a
/// width budget that starves the status line; the Spacer took the
/// slack and the text truncated anyway).
enum HUDLayout {
    static let outerPadding: CGFloat = 12   // each side
    static let innerPadding: CGFloat = 10   // each side
    static let spacing: CGFloat = 6
    static let scoreColumnWidth: CGFloat = 72
    static let nextWidth: CGFloat = 82      // "NEXT" + 40pt orb
    static let buttonWidth: CGFloat = 34    // Forge, Settings
    /// Width left for the status line at a given screen width:
    /// total minus paddings, the four fixed columns, and the four
    /// inter-column gaps. SE (375) -> 85pt; 360 -> 70pt.
    static func statusWidth(screenWidth: CGFloat) -> CGFloat {
        screenWidth - 2 * outerPadding - 2 * innerPadding
            - scoreColumnWidth - nextWidth - 2 * buttonWidth
            - 4 * spacing
    }
    /// One status-line variant with the exact font the view
    /// renders it in, so the text-fit check measures the real
    /// string at the real size/weight (Package N, r5: the old
    /// check measured the longest WORD at a fixed 11pt black for
    /// every variant — necessary, not sufficient for a 2-line
    /// wrap, and the wrong font for FIRED/TARGET).
    struct StatusVariant {
        let text: String
        let fontSize: CGFloat
        let weight: UIFont.Weight
        /// Extra first-line width for the FIRED flame icon +
        /// HStack spacing (the icon is not text).
        let iconAllowance: CGFloat
    }
    /// Every status-line variant the HUD can show. TARGET lines
    /// are DERIVED from ScoreMilestone so a new/renamed milestone
    /// enters the fit check automatically (r5 drift finding).
    static var statusVariants: [StatusVariant] {
        var variants = [
            // .caption2 (11pt) black + flame icon, GameView
            // statusLine. (Caption 12pt could not fit the HStack
            // on one line at 360pt even at the 0.85 floor.)
            StatusVariant(text: "FIRED ×2", fontSize: 11, weight: .black,
                          iconAllowance: 18),
            // .caption2 (11pt) black.
            StatusVariant(text: "RESCUE · CLEAR JAR", fontSize: 11,
                          weight: .black, iconAllowance: 0),
            StatusVariant(text: "DAILY CHALLENGE", fontSize: 11,
                          weight: .black, iconAllowance: 0),
        ]
        // .caption2 (11pt) semibold.
        variants += ScoreMilestone.allCases.map {
            StatusVariant(text: "TARGET \($0.title.uppercased())",
                          fontSize: 11, weight: .semibold,
                          iconAllowance: 0)
        }
        return variants
    }
}

private struct HUDView: View {
    @ObservedObject var viewModel: GameViewModel
    @EnvironmentObject var store: StoreManager
    var body: some View {
        VStack(spacing: 2) {
            HStack(alignment: .center, spacing: HUDLayout.spacing) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("SCORE")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(store.selectedTheme == .frostbite
                            ? Color(red: 0.45, green: 0.75, blue: 1.0)
                            : Palette.score.swiftUIColor)
                    Text(viewModel.score.formatted())
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .lineLimit(1)
                        // Package N: 0.5 floor so a 7-digit score
                        // fits the 72pt column (fit check proves it).
                        .minimumScaleFactor(0.5)
                        .foregroundColor(.white)
                        .contentTransition(.numericText())
                    HStack(spacing: 4) {
                        Text("BEST")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.white.opacity(0.55))
                        Text(viewModel.best.formatted())
                            .font(.caption2.weight(.bold))
                            .foregroundColor(store.selectedTheme == .frostbite
                                ? Color(red: 0.55, green: 0.80, blue: 1.0)
                                : Palette.best.swiftUIColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                .frame(width: HUDLayout.scoreColumnWidth, alignment: .leading)
                // One status line, highest priority wins: the fired
                // Forge, the mode, then the next target. Never a stack
                // of chips. The chain is NOT here — it lives in the
                // headspace badge (scene, left of the claw, review §4A)
                // and the ignition pill. NO vertical Spacer here: a
                // Spacer inside the HUD makes the whole HUD flexible,
                // and the ZStack's full-height proposal then stretches
                // it to fill the screen — the status line landed
                // mid-screen and the strip at the bottom (CI
                // 48290179491). The line is a fixed child of the row,
                // optically centered on the score value.
                // Package M: the status line owns all remaining
                // row width (no Spacer competing for it — that is
                // what starved it into "TARGET FIRS…" on SE) and
                // wraps to two lines instead of truncating. The
                // acceptance check hud_status_text_fits_all_widths
                // measures every status variant's full 2-line wrap
                // against HUDLayout.statusWidth at 360...430pt.
                // ZStack+Color.clear: when no status applies the
                // line is EmptyView, whose frame collapses and
                // shrank the whole row to a centred pill (Package
                // M classic capture). The clear layer always owns
                // the flexible width.
                ZStack(alignment: .leading) {
                    Color.clear
                    statusLine
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 5) {
                    Text("NEXT")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white.opacity(0.75))
                        .lineLimit(1)
                        .fixedSize()
                    // Package K: NEXT orb is a real 40pt disc (was
                    // ~17-20pt through proportional scaling).
                    BlobPreviewView(tier: viewModel.nextTier,
                                    theme: store.selectedTheme, size: 40,
                                    orbDiameter: 40).equatable()
                }
                .frame(width: HUDLayout.nextWidth)
                Button {
                    SoundManager.shared.play(.click)
                    Haptics.selection()
                    viewModel.showForge = true
                } label: {
                    Image(systemName: "flame.fill")
                        .font(.title3)
                        .foregroundColor(.white.opacity(0.9))
                        .frame(width: HUDLayout.buttonWidth, height: HUDLayout.buttonWidth)
                        .background(.white.opacity(0.12))
                        .clipShape(Circle())
                }
                .accessibilityLabel("Forge, rank \(viewModel.forgeRank), \(viewModel.embers) embers")
                Button {
                    SoundManager.shared.play(.click)
                    Haptics.selection()
                    viewModel.showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.title3)
                        .foregroundColor(.white.opacity(0.9))
                        .frame(width: HUDLayout.buttonWidth, height: HUDLayout.buttonWidth)
                        .background(.white.opacity(0.12))
                        .clipShape(Circle())
                }
                .accessibilityLabel("Settings")
            }
            // Package N: padding from HUDLayout, not literals — the
            // fit check's budget and the view cannot drift (r5).
            .padding(.horizontal, HUDLayout.innerPadding)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(Color(red: 0.07, green: 0.06, blue: 0.08).opacity(0.94))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .stroke((store.selectedTheme == .frostbite
                    ? Color(red: 0.35, green: 0.60, blue: 0.95)
                    : Color(red: 0.66, green: 0.45, blue: 0.23)).opacity(0.55), lineWidth: 1))
            // Row 2: the single notification slot (Package H, review
            // A2-2 — moved here from the footer, where the conditional
            // rows grew upward into the jar). One occupant at a time,
            // priority order: Bomb bar while targeting > Quench button
            // while available (or the active hint while frozen) >
            // notification pill > retention strip. The row is 36pt
            // (Package H1: the strip is two lines); the 28pt occupants
            // (Bomb bar, Quench, pill) centre in it. The row never
            // changes height and the HUD stays 82pt below the safe
            // area (42 + gap 2 + 36 + top padding 2).
            Group {
                if viewModel.isBombTargeting {
                    bombBar
                } else if viewModel.quenchAvailable {
                    quenchButton
                } else if viewModel.quenchActive {
                    quenchHint
                } else if let note = viewModel.activeNotification {
                    Text(note)
                        .font(.caption.weight(.black))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Color(red: 0.35, green: 0.2, blue: 0.08).opacity(0.92))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color(red: 0.9, green: 0.65, blue: 0.25), lineWidth: 1))
                        .transition(.scale.combined(with: .opacity))
                } else {
                    // One readable line (other-guys review): the five-cell
                    // strip shrank to ~6pt. Rank/quest/streak at 12pt.
                    Text(retentionLine)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.92))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, HUDLayout.innerPadding)
            .frame(height: 36)
            .background(Color(red: 0.07, green: 0.06, blue: 0.08).opacity(0.94))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                // Package N: row-2 border follows the theme like
                // row 1 (r5 residual: amber border on frost board).
                .stroke((store.selectedTheme == .frostbite
                    ? Color(red: 0.35, green: 0.60, blue: 0.95)
                    : Color(red: 0.66, green: 0.45, blue: 0.23)).opacity(0.55), lineWidth: 1))
        }
        .padding(.horizontal, HUDLayout.outerPadding)
        // Fixed-height HUD (42+36pt rows): cap Dynamic Type at the
        // default size the fit check measures, instead of letting
        // accessibility sizes silently truncate inside a fixed
        // frame. VoiceOver labels carry the same information.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.top, 2)
        .animation(.easeInOut(duration: 0.15), value: viewModel.combo)
    }

    /// Bomb target selection bar (review §4D), compact 28pt: appears
    /// only while picking. REMOVE is disabled until an orb is picked;
    /// CANCEL costs nothing. Moved here from the footer (Package H).
    private var retentionLine: String {
        var parts = ["RANK \(viewModel.forgeRank)"]
        if let instance = viewModel.firstIncompleteQuest, let def = instance.definition {
            parts.append("QUEST \(min(viewModel.progress(for: def), def.target))/\(def.target)")
        }
        parts.append("STREAK \(viewModel.dailyStreak)d")
        return parts.joined(separator: "  ·  ")
    }

    @ViewBuilder
    private var bombBar: some View {
        HStack(spacing: 10) {
            Text(viewModel.bombSelectedPoint == nil
                 ? "BOMB — tap an orb to remove it"
                 : "BOMB — orb picked. Remove it?")
                .font(.caption.weight(.bold))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer()
            Button("REMOVE") {
                SoundManager.shared.play(.click)
                _ = viewModel.confirmBomb()
            }
            .font(.caption.weight(.black))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Color(red: 0.85, green: 0.3, blue: 0.2))
            .clipShape(Capsule())
            .disabled(viewModel.bombSelectedPoint == nil)
            .opacity(viewModel.bombSelectedPoint == nil ? 0.5 : 1)
            .accessibilityLabel("Remove picked orb")
            Button("CANCEL") {
                SoundManager.shared.play(.click)
                viewModel.cancelBomb()
            }
            .font(.caption.weight(.bold))
            .foregroundColor(.white.opacity(0.9))
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(.white.opacity(0.15))
            .clipShape(Capsule())
            .accessibilityLabel("Cancel Bomb")
        }
        .frame(maxWidth: .infinity)
    }

    /// Quench button (EXCEED 4), compact 28pt: appears only while the
    /// Quench is available (Prism earned, pile crowded). One button,
    /// one use — it starts the freeze. Moved here from the footer
    /// (Package H). The full sentence stays in accessibilityLabel.
    @ViewBuilder
    private var quenchButton: some View {
        Button {
            SoundManager.shared.play(.click)
            Haptics.medium()
            _ = viewModel.useQuench()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "snowflake")
                Text("QUENCH")
            }
            .font(.subheadline.weight(.bold))
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .frame(height: 28)
            .background(Color(red: 0.25, green: 0.5, blue: 0.75).opacity(0.9))
            .clipShape(Capsule())
        }
        .accessibilityLabel("Quench: freeze the jar and drag one orb")
    }

    /// Quench active hint with a hit-testable CANCEL (Package K):
    /// the freeze has no timer, so it must always have an exit that
    /// costs nothing. Cancelling restores a grabbed orb.
    @ViewBuilder
    private var quenchHint: some View {
        HStack(spacing: 10) {
            Text("QUENCH — drag one orb to safety")
                .font(.caption.weight(.bold))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Button("CANCEL") {
                SoundManager.shared.play(.click)
                viewModel.cancelQuench()
            }
            .font(.caption.weight(.black))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(.white.opacity(0.2))
            .clipShape(Capsule())
            .accessibilityLabel("Cancel Quench, keep the use")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color(red: 0.25, green: 0.5, blue: 0.75).opacity(0.9))
        .clipShape(Capsule())
    }

    /// Package L: HUD accents follow the theme — frostbite reads
    /// cold in the chrome too, not amber on a blue board.
    private var statusColor: Color {
        store.selectedTheme == .frostbite
            ? Color(red: 0.55, green: 0.80, blue: 1.0)
            : Palette.best.swiftUIColor
    }

    @ViewBuilder
    private var statusLine: some View {
        if viewModel.forgeFiredThisRun {
            HStack(spacing: 4) {
                Image(systemName: "flame.fill")
                Text("FIRED ×2")
            }
            .font(.caption2.weight(.black))
            .foregroundColor(statusColor)
        } else if viewModel.mode == .rescue {
            // Count-gate fix: the old "RESCUE · CLEAR THE JAR" truncated
            // to "RESCUE · CLEAR THE…" in the HUD row (the status line
            // shares the row with SCORE/BEST, NEXT, Forge, Settings).
            // Shorter copy + scale-to-fit, so the full line always shows.
            Text("RESCUE · CLEAR JAR")
                .font(.caption2.weight(.black))
                .foregroundColor(statusColor)
        } else if viewModel.isDailyRun {
            Text("DAILY CHALLENGE")
                .font(.caption2.weight(.black))
                .foregroundColor(statusColor)
        } else if let next = viewModel.nextMilestone {
            Text("TARGET \(next.title.uppercased())")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
        }
    }
}

/// The persistent retention strip (review §4A): five equal cells —
/// RANK, QUEST, DAILY, STREAK, NEXT UNLOCK — all live model values.
/// Equal widths + gutters, so no cell can crowd or truncate its
/// neighbour (defects a and h). Values are 11pt or larger where they
/// fit, scaled down only when a long name (e.g. "Prism Master") needs
/// it. Shows only while no event notification owns the slot.
/// The QUEST cell shows the first INCOMPLETE quest (defect e: the old
/// strip showed a completed quest at 13/5 — over target); when every
/// quest is complete it shows "All done". Progress never exceeds its
/// target in this cell.
private struct RetentionStripView: View {
    @ObservedObject var viewModel: GameViewModel
    var body: some View {
        HStack(spacing: 6) {
            // RANK — the Forge Rank title (the rank number is in the
            // Forge sheet; the strip shows the name, as the mock does).
            stripCell(label: "RANK", value: ForgeRank.title(for: viewModel.forgeRank))
            // QUEST — first incomplete quest, or "All done".
            if let instance = viewModel.firstIncompleteQuest, let def = instance.definition {
                stripCell(label: "QUEST",
                          value: "\(min(viewModel.progress(for: def), def.target))/\(def.target) \(def.shortUnit)")
            } else {
                stripCell(label: "QUEST", value: "All done")
            }
            // DAILY — today's result (1/1 done when played, 0/1 today).
            stripCell(label: "DAILY", value: viewModel.dailyStatusText)
            // STREAK — consecutive days, recognition only.
            stripCell(label: "STREAK", value: "\(viewModel.dailyStreak) days")
            // NEXT UNLOCK — name + progress in its rank interval.
            if let unlock = ForgeUnlock.all.first(where: { !$0.isUnlocked(atRank: viewModel.forgeRank) }) {
                stripCell(label: "NEXT UNLOCK",
                          value: "\(unlock.shortName) \(viewModel.unlockProgressPercent(for: unlock))%")
            } else {
                stripCell(label: "NEXT UNLOCK", value: "All unlocked")
            }
        }
    }

    /// One strip cell: label above value, equal width, scaled text.
    /// Package H1: this is the Package G two-line form, restored.
    /// Package H's one-line form truncated mid-word ("QUEST 3/5 me…",
    /// "STRE…", "NEXT…") because label + value on one line needs
    /// ~125pt in a ~69pt cell; two lines give each text the full cell
    /// width. The value is 11pt with a 0.55 floor (Package G used
    /// 12pt/0.65; the first H1 run failed its own check because the
    /// longest unlock values, e.g. "Molten Gold 99%", are ~108pt at
    /// 12pt — 0.6 of that is 64.8pt, over the 62.4pt cell on a 360pt
    /// phone. 11pt/0.55 clears it with margin — see the
    /// `retention_strip_cells_fit_full_text` check). The row is 36pt,
    /// so the HUD is 82pt below the safe area.
    @ViewBuilder
    private func stripCell(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(.white.opacity(0.55))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(value)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
    /// same-size orbs. Floored at size*0.22 so the smallest tier stays
    /// visible (Package H: the old 0.14 floor made the strip orbs
    /// unreadably small). Nil = the old fixed radius (Codex, settings).
    var proportionalAnchor: BlobTier? = nil
    /// Package K: exact orb disc diameter in points (NEXT preview).
    /// Overrides proportional scaling; cached like anchored previews.
    var orbDiameter: CGFloat? = nil

    /// Render cache for anchored previews (Package H, review A2-7):
    /// the tier strip + NEXT preview rendered 7 SKViews every frame.
    /// Anchored previews render once to a UIImage and reuse it; the
    /// SpriteView path stays for unanchored previews (Codex/settings),
    /// where the orb's motion matters, and as the fallback when the
    /// texture capture fails — so a capture failure can never blank
    /// the strip.
    private static var imageCache: [String: UIImage] = [:]

    var body: some View {
        Group {
            if let image = cachedImage() {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                SpriteView(scene: makeScene(), options: [.allowsTransparency])
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            }
        }
    }

    private func cacheKey() -> String? {
        if let orbDiameter {
            return "\(theme.rawValue)-\(tier.rawValue)-\(Int(size))-d\(Int(orbDiameter))"
        }
        guard let anchor = proportionalAnchor else { return nil }
        return "\(theme.rawValue)-\(tier.rawValue)-\(Int(size))-\(anchor.rawValue)"
    }

    /// The cached image for this anchored preview, rendering it on
    /// first use. Nil when there is no anchor (unanchored previews
    /// always use the SpriteView) or when the capture fails.
    private func cachedImage() -> UIImage? {
        guard let key = cacheKey() else { return nil }
        if let cached = Self.imageCache[key] { return cached }
        let scene = makeScene()
        let view = SKView(frame: CGRect(origin: .zero, size: CGSize(width: size, height: size)))
        view.allowsTransparency = true
        view.presentScene(scene)
        guard let texture = view.texture(from: scene) else { return nil }
        let image = UIImage(cgImage: texture.cgImage())
        Self.imageCache[key] = image
        return image
    }

    private func makeScene() -> SKScene {
        let scene = SKScene(size: CGSize(width: size, height: size))
        scene.scaleMode = .resizeFill
        scene.backgroundColor = .clear
        let radius: CGFloat
        if let orbDiameter {
            radius = orbDiameter / 2
        } else if let anchor = proportionalAnchor {
            radius = max(size * 0.22, size * 0.30 * sqrt(tier.radius / anchor.radius))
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
