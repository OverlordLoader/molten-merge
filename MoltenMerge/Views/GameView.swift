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
    /// Last aim column in content points, for CHAIN pill
    /// placement (mirrors right at left aim, r23 P2).
    @Published var aimX: CGFloat = 196.5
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
    /// Per-tool uses spent this run (authored levels may allow
    /// more than one use; Classic allows one — JarTool budget).
    /// usedTools mirrors "no uses remaining" for plate state.
    @Published var toolUseCounts: [JarTool: Int] = [:]
    /// Charges available right now per tool (r24, Codex P2-4):
    /// a level's startingCount GRANTS that many charges at run
    /// start; earning the tool in play adds ONE more; the
    /// level's maxUses caps the total. toolUsesRemaining reads
    /// this balance — before r24 it read maxUses - spent, so
    /// startingCount acted as a mere unlock flag and 1 vs 2
    /// granted identical runs.
    @Published var toolCharges: [JarTool: Int] = [:]
    /// Tools earned by play this run (starting grants are not
    /// "earned"; each tool can be earned once per run).
    private var toolsEarnedByPlay: Set<JarTool> = []
    // MARK: - Authored level state (r23 phase B)
    /// The level this run plays (bundled Levels/*.json data).
    /// Classic by default; selection persists across relaunch.
    /// Applying a level sets theme/banner/target/drop weights/
    /// tool rules/timer/chain in the actual run (applyLevel).
    @Published var activeLevel: LevelDefinition = .classicFallback
    /// True once this run met the level target (score/chain/tier).
    @Published var levelTargetMet = false
    /// Authored countdown remaining; nil = untimed level.
    @Published var levelTimeRemaining: TimeInterval?
    /// DEBUG demo mode (--show-demo): tools/chain/board granted
    /// for end-to-end gameplay checks. Never set in release,
    /// never persisted, never touches purchases.
    @Published var isDemoMode = false
    // MARK: - First-run intro + guidance (r28 item 5)
    /// Story panels (max 3) then contextual guidance steps,
    /// shown only until the persisted completion flag is set.
    @Published var introPhase: IntroPhase = .notStarted
    var introCompleted: Bool {
        defaults.bool(forKey: MergeGame.introCompletedKey)
    }
    var introActive: Bool {
        switch introPhase {
        case .story, .guidance: return true
        case .notStarted, .done: return false
        }
    }
    /// Starts the intro on a true first run. Acceptance
    /// launches never call this (the harness drives staging
    /// explicitly), and a completed flag short-circuits to
    /// .done so the intro can never re-show.
    func beginIntroIfNeeded() {
        guard introPhase == .notStarted else { return }
        if introCompleted {
            introPhase = .done
            return
        }
        introPhase = .story(panel: 0)
        updateSuspension()
    }
    func advanceIntro() {
        switch introPhase {
        case .story(let panel):
            introPhase = panel + 1 < IntroContent.storyPanels.count
                ? .story(panel: panel + 1) : .guidance(step: 0)
        case .guidance(let step):
            if step + 1 < IntroContent.guidanceSteps.count {
                introPhase = .guidance(step: step + 1)
            } else {
                completeIntro()
                return
            }
        case .notStarted, .done:
            return
        }
        updateSuspension()
    }
    /// Skip: from the story it jumps straight to guidance
    /// (the learn-by-playing part); from guidance it ends
    /// the intro. Either way the player is never trapped.
    func skipIntro() {
        switch introPhase {
        case .story:
            introPhase = .guidance(step: 0)
            updateSuspension()
        case .guidance:
            completeIntro()
        case .notStarted, .done:
            return
        }
    }
    func completeIntro() {
        defaults.set(true, forKey: MergeGame.introCompletedKey)
        introPhase = .done
        updateSuspension()
    }
    /// DEBUG staging only: show a phase for captures without
    /// touching the persisted flag.
    func stageIntroPhase(_ phase: IntroPhase) {
        introPhase = phase
        updateSuspension()
    }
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
    /// Player pause (design-kit HUD pause plate). Suspends the
    /// scene exactly like a sheet does — chain/heat clear on
    /// suspend, the run saves — and blocks drops/tools until resumed.
    @Published var isPlayerPaused = false {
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
    private var settlementCount = 0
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

    // MARK: - Persistence transaction (Dec 17 audit)
    //
    // Credits (Embers/XP/quests/weekly/codex/milestones/
    // achievements/best/records) and the run pile used to
    // persist on different clocks: credits instantly on a
    // merge, the pile on a 2s checkpoint. A hard kill between
    // them returned the pre-merge pile with the credits kept,
    // and the re-merge paid again.
    //
    // Now every merge, settle and restart is ONE transaction:
    // while it is open, every persistent write is buffered as
    // an absolute value; at commit the buffered writes plus
    // the final run snapshot are stored as a single journal
    // record (one Data value, one key), then applied, then
    // the journal is cleared. Crash windows:
    //   * kill before the journal write — nothing persisted;
    //     the old pile and old credits return together.
    //   * kill after the journal, mid-apply — the next launch
    //     re-applies the whole journal (absolute values, so
    //     replay is idempotent) before reading anything.
    //   * kill after apply, before the clear — recovery sees
    //     the transaction id already applied and just clears.
    // There is no window where credits persist without the
    // pile that earned them. Honest limit: this is process-
    // kill atomicity through UserDefaults/cfprefsd, not an
    // fsync-proven power-loss guarantee.
    private var transactionDepth = 0
    private var pendingWrites: [String: PersistedValue] = [:]
    /// Stable logical run identity + event receipts (see
    /// RunSnapshot.runID). The serial is only ever advanced
    /// in memory and persisted by the journal carrying that
    /// event, which is what makes the ids stable across a
    /// kill-and-retry.
    private var runID = UUID().uuidString
    private var eventSerial = 0
    private var appliedReceipts: [String] = []
    private var transactionEventIDs: [String] = []
    #if DEBUG
    /// Acceptance fault injection: simulate a hard kill at an
    /// exact transaction boundary (consumed by one commit).
    enum DebugTransactionFault {
        case dropBeforeJournal
        case stopAfterJournal
        /// Exit after commit, before acknowledgement: writes
        /// and the last-transaction id landed, the journal
        /// was never cleared.
        case stopAfterApplyBeforeClear
        /// Exit DURING the apply: half the journal's keys
        /// landed, the journal itself still present.
        case stopMidApply
    }
    var debugTransactionFault: DebugTransactionFault?
    #endif

    private static func apply(_ value: PersistedValue,
                              forKey key: String,
                              to defaults: UserDefaults) {
        switch value {
        case .int(let v): defaults.set(v, forKey: key)
        case .bool(let v): defaults.set(v, forKey: key)
        case .double(let v): defaults.set(v, forKey: key)
        case .string(let v): defaults.set(v, forKey: key)
        case .data(let v): defaults.set(v, forKey: key)
        case .removed: defaults.removeObject(forKey: key)
        }
    }

    /// The one write path for run/credit state. Inside a
    /// transaction the write buffers; outside it lands
    /// immediately, exactly as before.
    private func writePersisted(_ value: PersistedValue, forKey key: String) {
        if transactionDepth > 0 {
            pendingWrites[key] = value
        } else {
            Self.apply(value, forKey: key, to: defaults)
        }
    }

    private func beginPersistenceTransaction(eventID: String? = nil) {
        transactionDepth += 1
        if let eventID, !appliedReceipts.contains(eventID),
           !transactionEventIDs.contains(eventID) {
            transactionEventIDs.append(eventID)
        }
    }

    private func commitPersistenceTransaction() {
        guard transactionDepth > 0 else { return }
        transactionDepth -= 1
        // Nested transactions (a Rescue win settling inside
        // the merge that cleared the jar) commit once, at the
        // outermost close, with the final pile.
        guard transactionDepth == 0 else { return }
        let eventIDs = transactionEventIDs
        transactionEventIDs = []
        // Receipts land in the snapshot BEFORE it is encoded,
        // so the journal's one record carries receipt +
        // checkpoint + wallet writes + remaining tools
        // together — no subset can persist without the rest.
        for eventID in eventIDs where !appliedReceipts.contains(eventID) {
            appliedReceipts.append(eventID)
        }
        appliedReceipts = Array(appliedReceipts.suffix(64))
        if let data = encodedRunSnapshot() {
            pendingWrites[saveKey] = .data(data)
        }
        guard !pendingWrites.isEmpty else { return }
        let writes = pendingWrites
        pendingWrites = [:]
        #if DEBUG
        if debugTransactionFault == .dropBeforeJournal {
            debugTransactionFault = nil
            return
        }
        #endif
        let journal = PersistenceJournal(
            transactionID: eventIDs.first ?? UUID().uuidString,
            writes: writes)
        guard let data = try? JSONEncoder().encode(journal) else {
            // Encoding absolute values cannot realistically
            // fail; if it ever did, applying directly still
            // beats dropping the player's credits.
            for (key, value) in writes {
                Self.apply(value, forKey: key, to: defaults)
            }
            return
        }
        defaults.set(data, forKey: MergeGame.persistenceJournalKey)
        #if DEBUG
        if debugTransactionFault == .stopAfterJournal {
            debugTransactionFault = nil
            return
        }
        #endif
        #if DEBUG
        if debugTransactionFault == .stopMidApply {
            debugTransactionFault = nil
            let keys = journal.writes.keys.sorted()
            for key in keys.prefix(max(1, keys.count / 2)) {
                if let value = journal.writes[key] {
                    Self.apply(value, forKey: key, to: defaults)
                }
            }
            return
        }
        if debugTransactionFault == .stopAfterApplyBeforeClear {
            debugTransactionFault = nil
            for (key, value) in journal.writes {
                Self.apply(value, forKey: key, to: defaults)
            }
            defaults.set(journal.transactionID,
                         forKey: MergeGame.persistenceLastTransactionKey)
            return
        }
        #endif
        Self.applyJournal(journal, to: defaults)
    }

    private static func applyJournal(_ journal: PersistenceJournal,
                                     to defaults: UserDefaults) {
        for (key, value) in journal.writes {
            apply(value, forKey: key, to: defaults)
        }
        defaults.set(journal.transactionID,
                     forKey: MergeGame.persistenceLastTransactionKey)
        defaults.removeObject(forKey: MergeGame.persistenceJournalKey)
    }

    /// Launch recovery, before anything is read: a journal
    /// left by a hard kill is re-applied whole (idempotent
    /// absolute writes), recognised as already applied, or —
    /// when undecodable — preserved under the rejected key
    /// rather than silently dropped. Returns true when a
    /// corrupt journal was set aside.
    private static func recoverPersistenceJournal(
        defaults: UserDefaults) -> Bool {
        guard let data = defaults.data(
            forKey: MergeGame.persistenceJournalKey) else { return false }
        guard let journal = try? JSONDecoder().decode(
            PersistenceJournal.self, from: data) else {
            defaults.set(data,
                         forKey: MergeGame.persistenceRejectedJournalKey)
            defaults.removeObject(forKey: MergeGame.persistenceJournalKey)
            return true
        }
        if defaults.string(forKey: MergeGame.persistenceLastTransactionKey)
            == journal.transactionID {
            defaults.removeObject(forKey: MergeGame.persistenceJournalKey)
            return false
        }
        applyJournal(journal, to: defaults)
        return false
    }
    private var pendingSnapshot: RunSnapshot?
    @Published var continueUsed = false

    private var scene: MergeScene?
    private var sceneSize: CGSize = .zero

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Dec 17 audit: finish any transaction a hard kill
        // interrupted BEFORE reading a single value, so
        // credits and pile are always read from the same side
        // of the merge that produced them.
        let corruptJournal = Self.recoverPersistenceJournal(defaults: defaults)
        if corruptJournal {
            recoveryNotice = "Your last save could not be fully restored. Your best score and preferences are safe."
        }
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
        activeLevel = LevelCatalog.level(
            id: defaults.string(forKey: "moltenmerge.level.selected"))
        levelTimeRemaining = activeLevel.timeLimit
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
            // V2 bookkeeping (or the v1 migration) lands now,
            // before the scene exists: tools, stats, ledger,
            // Daily identity and target are run state, not
            // scene state.
            applyPersistedRunState(saved)
        } else if let data = defaults.data(forKey: saveKey) {
            defaults.set(data, forKey: "moltenmerge.run.rejected")
            recoveryNotice = "Your last run could not be restored. Your best score and preferences are safe. A new run is ready."
        }
    }

    func setAppActive(_ active: Bool) {
        appActive = active
        // An interrupted gesture never delivers onEnded;
        // inactivity is a cancellation boundary for the
        // gesture state machine (Codex r28 round-3 B4).
        if !active { resetGestureState() }
        if !active { oneDropAudioBank.stopAll() }
        updateSuspension()
        if !active { saveRun() }
    }

    private func updateSuspension() {
        // Bomb targeting pauses the scene too (review §4D: pause during
        // Bomb target selection). The scene stays paused while ANY of
        // these is true; closing the last one resumes it.
        // The story panels suspend the scene (a modal beat);
        // guidance deliberately does NOT — it is contextual
        // help shown DURING first play (learn-by-playing).
        let storyShowing: Bool = {
            if case .story = introPhase { return true }
            return false
        }()
        if showSettings || showForge || !appActive || isPlayerPaused {
            oneDropAudioBank.stopAll()
        }
        scene?.setSuspended(showSettings || showForge || !appActive || isBombTargeting || isPlayerPaused || storyShowing)
    }

    func saveRun() {
        // Inside a transaction the commit captures the final
        // snapshot; a mid-transaction save would journal a
        // half-landed merge (credits buffered, score not yet
        // added) and break the very invariant the journal
        // exists for.
        guard transactionDepth == 0 else { return }
        if let data = encodedRunSnapshot() {
            defaults.set(data, forKey: saveKey)
        }
    }

    /// The v2 run snapshot, encoded: scene state (pile with
    /// marble identity, chain, Daily position) plus every
    /// piece of run bookkeeping the view model owns. Nil when
    /// there is no scene yet or the snapshot is out of
    /// contract even after clamping wild orbs back into the
    /// valid ranges (one flung orb must not silently drop the
    /// whole save — and with it, a merge's pile).
    private func encodedRunSnapshot() -> Data? {
        guard let scene else { return nil }
        var saved = scene.snapshot(continueUsed: continueUsed, isNewBest: isNewBest)
        saved.version = 2
        // EXCEED 4: the Quench state rides in the snapshot so a relaunch
        // does not re-grant it (the scene does not own this bookkeeping).
        saved.quenchEarned = quenchEarned
        // Package K mid-drag save loophole: if an orb has been
        // grabbed/moved, the snapshot preserves the moved orb, so
        // the use is spent in the save even if the drag never ends.
        saved.quenchUsed = quenchUsed || (quenchActive && quenchDragInProgress)
        saved.tools = JarTool.allCases.map { tool in
            let rule = activeLevel.toolRule(for: tool)
            return RunSnapshot.ToolState(
                tool: tool.rawValue,
                earned: earnedTools.contains(tool),
                earnedByPlay: toolsEarnedByPlay.contains(tool),
                charges: toolCharges[tool] ?? 0,
                usedCount: toolUseCounts[tool] ?? 0,
                startingCount: rule.startingCount,
                maxUses: isDemoMode ? max(rule.maxUses, 3) : rule.maxUses)
        }
        saved.runStats = RunSnapshot.RunStats(
            merges: runMerges,
            mergesByTier: Dictionary(uniqueKeysWithValues:
                runMergesByTier.map { ($0.key.rawValue, $0.value) }),
            prisms: runPrisms,
            supernovas: runSupernovas,
            maxChain: runMaxChain,
            embersEarned: lastRunEmbersEarned,
            rankAtRunStart: rankAtRunStart)
        saved.settlement = RunSnapshot.SettlementLedger(
            lastSettledScore: lastSettledScore,
            settledThisRun: settledThisRun,
            settledForCurrentGameOver: settledForCurrentGameOver,
            settlementCount: settlementCount)
        saved.levelTargetMet = levelTargetMet
        saved.runID = runID
        saved.eventSerial = eventSerial
        saved.receipts = appliedReceipts
        // The scene carries the Daily position; the view model
        // owns whether this run IS a Daily. A Classic run
        // never saves a stale seed.
        if !isDailyRun { saved.daily = nil }
        saved.blobs = saved.blobs.map { blob in
            var blob = blob
            blob.x = min(1.2, max(-0.2, blob.x.isFinite ? blob.x : 0.5))
            blob.y = min(1.5, max(-0.2, blob.y.isFinite ? blob.y : 0))
            blob.vx = min(10_000, max(-10_000, blob.vx.isFinite ? blob.vx : 0))
            blob.vy = min(10_000, max(-10_000, blob.vy.isFinite ? blob.vy : 0))
            return blob
        }
        guard saved.isValid else { return nil }
        return try? JSONEncoder().encode(saved)
    }

    /// Applies the view-model half of a loaded run: tools,
    /// stats, settlement ledger, Daily identity, level target
    /// and clock. V1 saves migrate here — what v1 never
    /// recorded cannot be invented, so migration restores the
    /// level's starting tool grants (the run was dealt them),
    /// infers settlement from the persisted settled score (a
    /// migrated Continue still pays delta only), and starts
    /// stats/target/Daily clean. The one-time cost, stated
    /// plainly: a tool spent or earned in a v1 run is unknown,
    /// so that single in-flight run may regain a starting
    /// charge or re-earn a tool once. Every save written
    /// after the migration is exact v2.
    private func applyPersistedRunState(_ saved: RunSnapshot) {
        forgeFiredThisRun = saved.forgeFired
        quenchEarned = saved.quenchEarned
        quenchUsed = saved.quenchUsed
        if let remaining = saved.levelTimeRemaining,
           activeLevel.timeLimit != nil {
            levelTimeRemaining = remaining
        }
        if let tools = saved.tools {
            earnedTools = []
            toolsEarnedByPlay = []
            usedTools = []
            toolCharges = [:]
            toolUseCounts = [:]
            for state in tools {
                guard let tool = JarTool(rawValue: state.tool)
                else { continue }
                if state.earned { earnedTools.insert(tool) }
                if state.earnedByPlay { toolsEarnedByPlay.insert(tool) }
                toolCharges[tool] = state.charges
                if state.usedCount > 0 {
                    toolUseCounts[tool] = state.usedCount
                    if state.charges == 0 { usedTools.insert(tool) }
                }
            }
        } else {
            // V1 migration: the starting grants the old init
            // never re-dealt (the vanish-on-relaunch bug).
            resetLevelToolState()
        }
        if let stats = saved.runStats {
            runMerges = stats.merges
            runMergesByTier = Dictionary(uniqueKeysWithValues:
                stats.mergesByTier.compactMap { key, value in
                    BlobTier(rawValue: key).map { ($0, value) }
                })
            runPrisms = stats.prisms
            runSupernovas = stats.supernovas
            runMaxChain = stats.maxChain
            lastRunEmbersEarned = stats.embersEarned
            rankAtRunStart = stats.rankAtRunStart
        }
        if let ledger = saved.settlement {
            lastSettledScore = ledger.lastSettledScore
            settledThisRun = ledger.settledThisRun
            settledForCurrentGameOver = ledger.settledForCurrentGameOver
            settlementCount = ledger.settlementCount
        } else {
            // V1 migration: the settled score key was the only
            // ledger v1 kept. A positive settled score means
            // this run already settled once, so a Continue
            // after relaunch pays the delta, never the full
            // score again.
            settledThisRun = lastSettledScore > 0
            settledForCurrentGameOver = saved.gameOver && lastSettledScore > 0
            settlementCount = settledThisRun ? 1 : 0
        }
        if let daily = saved.daily {
            isDailyRun = true
            dailySeed = daily.seed
        }
        levelTargetMet = saved.levelTargetMet ?? false
        if let savedRunID = saved.runID { runID = savedRunID }
        eventSerial = saved.eventSerial ?? 0
        appliedReceipts = saved.receipts ?? []
        // The scene delegate is wired after restore, so the
        // HUD's chain state is applied here from the same
        // record the scene restores from.
        if let chain = saved.chain, chain.comboCount > 0,
           chain.secondsSinceLastMerge
               < activeLevel.chain.comboWindowSeconds {
            combo = chain.comboCount
            chainHot = chain.chainHeat > 0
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
        if oneDropAudioBank.allSamplesLoaded {
            let bank = oneDropAudioBank
            scene.oneDropAudio = { [weak bank] event, tier in
                bank?.play(event, tier: tier)
            }
        }
        scene.oneDropAvailabilityChanged = { [weak self] ready in
            self?.oneDropReady = ready
        }
        scene.dropTransactionChanged = { [weak self] busy in
            self?.dropTransactionActive = busy
        }
        scene.heldOrbSeatedChanged = { [weak self] seated in
            self?.heldOrbSeated = seated
        }
        oneDropReady = scene.oneDropReady
        dropTransactionActive = scene.dropTransactionActive
        heldOrbSeated = scene.heldOrbSeated
        scene.scaleMode = .resizeFill
        scene.theme = activeLevel.id == "classic"
            ? StoreManager.shared.selectedTheme
            : (activeLevel.blobTheme ?? .classic)
        scene.designVariant = levelVariant(
            selectedTheme: StoreManager.shared.selectedTheme)
        scene.applyLevelRules(activeLevel)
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

    /// One Drop ready state, bound from scene.oneDropReady via
    /// scene.oneDropAvailabilityChanged (ZIP host wiring).
    @Published var oneDropReady = true
    /// Tool busy window, bound from scene.dropTransactionActive
    /// (travel/opening/flight until first contact — see the
    /// scene for the window and why). Drives the BUSY plates.
    @Published var dropTransactionActive = false
    /// Held-orb seat, bound from scene.heldOrbSeated (Swap-at-
    /// seat; the seat edge lands mid-transaction).
    @Published var heldOrbSeated = true

    /// An operation is running that tools must not interrupt: a
    /// drop transaction, Bomb targeting, or a Quench freeze.
    var toolsBusy: Bool {
        dropTransactionActive || isBombTargeting || quenchActive
    }
    /// Per-tool busy: board tools (Shuffle/Bomb) wait for the
    /// whole transaction; Swap only needs the seat (it touches
    /// held + preview, never an airborne orb — scene audit in
    /// MergeScene.heldOrbSeated). Bomb targeting / Quench
    /// freeze lock every tool regardless.
    func toolBusy(_ tool: JarTool) -> Bool {
        if isBombTargeting || quenchActive { return true }
        return tool == .swap ? !heldOrbSeated : dropTransactionActive
    }
    private var lastBusyTapAt: [JarTool: Double] = [:]
    /// INTENTIONAL tap on a busy plate (audit2 follow-up) — the
    /// only reject that gets a presentation. One muted metallic
    /// tick, no haptic/success sound/flash/charge, once per
    /// 300ms per tool. Returns true when the view should also
    /// run the 60ms / 2pt shake; Reduce Motion keeps the tick
    /// and omits the movement. Programmatic rejects never call
    /// this and stay silent (acceptance-pinned).
    @discardableResult
    func handleBusyToolTap(
        _ tool: JarTool,
        now: Double = Date().timeIntervalSinceReferenceDate
    ) -> Bool {
        guard toolPlateState(tool) == .busy else { return false }
        if let last = lastBusyTapAt[tool],
           now - last < ToolFeedback.busyTapRateLimit {
            return false
        }
        lastBusyTapAt[tool] = now
        SoundManager.shared.play(.busyTick)
        return !effectiveReduceMotion
    }
    /// Input is off for a non-operation reason.
    var toolsDisabled: Bool {
        isGameOver || showSettings || showForge || !appActive
            || isPlayerPaused
    }
    /// THE live plate state for one tool (view and acceptance
    /// read this same derivation).
    func toolPlateState(_ tool: JarTool) -> ToolPlateState {
        ToolPlateState.live(earned: earnedTools.contains(tool),
                            used: usedTools.contains(tool),
                            busy: toolBusy(tool),
                            disabled: toolsDisabled)
    }
    /// One Drop cue bank, retained for the host's life (ZIP
    /// OneDropPresentation). Its enabled closure reads the real
    /// SoundManager setting; the scene uses the bank for
    /// latch/fall/seat/fuse/chain when all samples loaded, and
    /// SoundManager keeps the special Prism/Supernova/heat cues.
    let oneDropAudioBank = OneDropAudioBank(
        isEnabled: { SoundManager.shared.enabled })

    #if DEBUG
    /// One Drop test-scene controls (DEBUG --show-one-drop only):
    /// feel toggle + restage, driven from the in-scene plate
    /// buttons. Never reachable in normal play.
    func setOneDropFeel(heavy: Bool, in size: CGSize) {
        scene(for: size).dropFeel = heavy ? .heavy : .crisp
    }
    func oneDropFeelIsHeavy(in size: CGSize) -> Bool {
        scene(for: size).dropFeel == .heavy
    }
    func restageOneDrop(in size: CGSize) {
        startClassicRun()
        setAppActive(true)
        scene(for: size).stageOneDropFixture()
    }
    func oneDropResolved(in size: CGSize) -> Bool {
        let scene = scene(for: size)
        guard scene.oneDropTrialActive, !scene.oneDropHasActiveFall else {
            return false
        }
        return scene.densityGateMetrics().maxSpeed < 45
    }
    #endif

    /// Drops a blob at a SwiftUI view point (origin top-left).
    func drop(at point: CGPoint, in size: CGSize) {
        // Package K: VoiceOver drop must not bypass a frozen Quench.
        guard !isGameOver, !showSettings, !showForge, appActive, !quenchActive, !isPlayerPaused else { return }
        scene?.dropBlob(atX: point.x)
    }

    /// Tap-to-drop (r28 claw priority): the primary input.
    /// Same guards as a drag-release drop; the scene slides
    /// the claw to the tapped column on its easing and drops
    /// through the shared dropBlob path. Drag-aim (aim/drop
    /// below) stays available in the same run, no toggle.
    func tapDrop(at point: CGPoint, in size: CGSize) {
        guard !isGameOver, !showSettings, !showForge, appActive, !quenchActive, !isPlayerPaused else { return }
        aimX = point.x
        scene?.tapDrop(atX: point.x)
    }

    /// Moves the drop guide line without dropping (drag-aim).
    func aim(at point: CGPoint, in size: CGSize) {
        guard !isGameOver, !showSettings, !showForge, appActive, !isPlayerPaused else { return }
        aimX = point.x
        scene?.setAimX(point.x, supersedeOpening: true)
    }

    // MARK: - Gesture input state machine (r28 re-review B1)
    //
    // The scene's tapDrop can only defer a drop for travel
    // the TAP initiates — but the raw DragGesture fires
    // onChanged (aim) from the first pixel, so by release
    // time the claw was already "in flight" from the SAME
    // gesture and every ordinary tap took the immediate
    // mid-slide branch. This state machine is the actual
    // dispatch the gesture uses: translation is tracked,
    // and until the gesture's MAX translation reaches the
    // 10pt drag threshold it is a pending tap — the aim is
    // NOT moved. Crossing the threshold latches drag mode
    // (aim follows; release drops), and the latch is by
    // max translation, so an out-and-back drag still ends
    // as a drag. A pending tap therefore reaches tapDrop
    // with the claw in exactly its pre-gesture state: idle
    // (deferred slide-then-drop) or genuinely already
    // sliding from before the gesture (displayed-column
    // release, the r24 rule).
    private var gestureMaxTranslation: CGFloat = 0
    private var gestureDragLatched = false
    /// How the last completed gesture was classified
    /// (acceptance observability, Codex round-3 B6: the
    /// release branch must be provable, not inferred from
    /// side effects that two branches share).
    private(set) var lastGestureReleaseWasDrag: Bool?

    /// Cancellation boundary for the gesture machine
    /// (Codex round-3 B4): a gesture interrupted without
    /// onEnded — app inactivity, restart, the view going
    /// away — must not leak its latch into the next tap.
    func resetGestureState() {
        gestureMaxTranslation = 0
        gestureDragLatched = false
    }

    /// The view calls this when it disappears mid-gesture.
    func cancelGesture() {
        resetGestureState()
    }

    func dragAimChanged(at point: CGPoint,
                        translation: CGSize, in size: CGSize) {
        let magnitude = hypot(translation.width, translation.height)
        gestureMaxTranslation = max(gestureMaxTranslation, magnitude)
        if gestureMaxTranslation >= 10 && !gestureDragLatched {
            gestureDragLatched = true
            // Supersession (policy decided in the round-3
            // fix loop): committing to a drag supersedes a
            // tap queued earlier — the held drag must not
            // fire the stale tap while passing its column.
            scene?.cancelPendingTapDrop()
        }
        guard gestureDragLatched else { return }
        aim(at: point, in: size)
    }

    func dragAimEnded(at point: CGPoint,
                      translation: CGSize, in size: CGSize) {
        // A threshold crossing delivered only in the final
        // value still counts (round-3 B6 coverage note).
        let magnitude = hypot(translation.width, translation.height)
        gestureMaxTranslation = max(gestureMaxTranslation, magnitude)
        let newlyCommitted = !gestureDragLatched && gestureMaxTranslation >= 10
        if gestureMaxTranslation >= 10 {
            gestureDragLatched = true
        }
        if newlyCommitted {
            // r28 B8: drag commitment first recognized in the
            // final value supersedes a queued tap NOW — the
            // release drop below may be rejected by a VM guard
            // (pause/inactive/sheet), and the queued tap must
            // not survive a committed drag either way. Mirrors
            // the changed-value latch path.
            scene?.cancelPendingTapDrop()
        }
        let wasDrag = gestureDragLatched
        lastGestureReleaseWasDrag = wasDrag
        resetGestureState()
        if wasDrag {
            drop(at: point, in: size)
        } else {
            tapDrop(at: point, in: size)
        }
    }

    /// Records a lifetime milestone the first time it happens. Persists
    /// immediately; restart never clears it. First achievement pays Embers
    /// (and the same Forge Rank XP) once, ever.
    func markMilestone(_ milestone: ScoreMilestone) {
        guard !achievedMilestones.contains(milestone) else { return }
        achievedMilestones.insert(milestone)
        writePersisted(.bool(true), forKey: milestone.persistenceKey)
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
        writePersisted(.int(embers), forKey: MergeGame.embersKey)
        writePersisted(.int(lifetimeEmbersEarned), forKey: MergeGame.lifetimeEmbersKey)
        writePersisted(.int(forgeXP), forKey: MergeGame.forgeXPKey)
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
            writePersisted(.data(data), forKey: MergeGame.codexKey)
        }
    }

    private func persistQuests() {
        if let data = try? JSONEncoder().encode(activeQuests) {
            writePersisted(.data(data), forKey: MergeGame.questsKey)
        }
    }

    private func persistLifetimeQuestStats() {
        if let data = try? JSONEncoder().encode(lifetimeQuestStats) {
            writePersisted(.data(data), forKey: MergeGame.lifetimeQuestStatsKey)
        }
    }

    // MARK: - Package C persistence

    private func persistCosmetics() {
        if let data = try? JSONEncoder().encode(Array(ownedCosmetics)) {
            writePersisted(.data(data), forKey: MergeGame.cosmeticsOwnedKey)
        }
    }

    private func persistForgePieces() {
        if let data = try? JSONEncoder().encode(Array(forgePiecesOwned)) {
            writePersisted(.data(data), forKey: MergeGame.forgePiecesKey)
        }
    }

    private func persistDaily() {
        if let data = try? JSONEncoder().encode(dailyResults) {
            writePersisted(.data(data), forKey: MergeGame.dailyResultsKey)
        }
        writePersisted(.int(dailyStreak), forKey: MergeGame.dailyStreakKey)
        if let key = dailyLastPlayedKey {
            writePersisted(.string(key), forKey: MergeGame.dailyLastPlayedKey)
        }
    }

    private func persistAchievements() {
        if let data = try? JSONEncoder().encode(Array(unlockedAchievements)) {
            writePersisted(.data(data), forKey: MergeGame.achievementsKey)
        }
    }

    private func persistToolsEarnedEver() {
        if let data = try? JSONEncoder().encode(Array(toolsEarnedEver)) {
            writePersisted(.data(data), forKey: MergeGame.toolsEarnedEverKey)
        }
    }

    private func persistWeeklyTotals() {
        if let data = try? JSONEncoder().encode(weeklyTotals) {
            writePersisted(.data(data), forKey: MergeGame.weeklyTotalsKey)
        }
    }

    private func persistEventCompletion() {
        if let data = try? JSONEncoder().encode(eventCompletion) {
            writePersisted(.data(data), forKey: MergeGame.eventCompletedKey)
        }
    }

    // MARK: - Package D persistence

    private func persistModes() {
        writePersisted(.string(mode.rawValue), forKey: MergeGame.modeKey)
        writePersisted(.int(bestRushScore), forKey: MergeGame.bestRushScoreKey)
        writePersisted(.double(bestRescueTime), forKey: MergeGame.bestRescueTimeKey)
    }

    // MARK: - Package E, EXCEED 1 persistence

    private func persistSupernovaRecords() {
        if let data = try? JSONEncoder().encode(supernovaRecords) {
            writePersisted(.data(data), forKey: MergeGame.supernovaRecordsKey)
        }
    }

    private func persistMasterworkShards() {
        if let data = try? JSONEncoder().encode(masterworkShards) {
            writePersisted(.data(data), forKey: MergeGame.masterworkShardsKey)
        }
    }

    private func persistMasterworkPending() {
        writePersisted(.int(masterworkPendingCount), forKey: MergeGame.masterworkPendingKey)
    }

    private func persistLastSupernovaBonus() {
        if let key = lastSupernovaBonusDateKey {
            writePersisted(.string(key), forKey: MergeGame.lastSupernovaBonusKey)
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
        writePersisted(.int(embers), forKey: MergeGame.embersKey)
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
        writePersisted(.int(embers), forKey: MergeGame.embersKey)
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
        writePersisted(.int(embers), forKey: MergeGame.embersKey)
        ownedCosmetics.insert(item.id)
        shopPurchaseCount += 1
        if let theme = item.theme { StoreManager.shared.unlockEmberTheme(theme) }
        persistCosmetics()
        writePersisted(.int(shopPurchaseCount), forKey: MergeGame.shopPurchaseCountKey)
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
            writePersisted(.string(item.id), forKey: MergeGame.equippedJarKey)
        case .background:
            equippedBackgroundID = item.id
            writePersisted(.string(item.id), forKey: MergeGame.equippedBackgroundKey)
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
            writePersisted(.removed, forKey: MergeGame.equippedJarKey)
        case .background:
            equippedBackgroundID = nil
            writePersisted(.removed, forKey: MergeGame.equippedBackgroundKey)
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
        // Daily is a Classic-level run: authored level rules
        // (timer/weights/tools) never leak into the seeded deal.
        applyLevel(LevelCatalog.level(id: "classic"))
        restart()
    }

    /// Leaves the Daily Challenge for Classic random drops.
    func startClassicRun() {
        isDailyRun = false
        dailySeed = 0
        mode = .classic
        persistModes()
        showForge = false
        applyLevel(LevelCatalog.level(id: "classic"))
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
        // Modes play on the Classic level (Rescue deal / Rush
        // best keep their shipped rules).
        applyLevel(LevelCatalog.level(id: "classic"))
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
            writePersisted(.int(eventSetsCompleted), forKey: MergeGame.eventSetsCompletedKey)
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
        // Authored level rules: an unavailable tool cannot be
        // earned this level (demo mode grants all, DEBUG only).
        guard isDemoMode || activeLevel.toolRule(for: tool).available
        else { return }
        guard !toolsEarnedByPlay.contains(tool) else { return }
        toolsEarnedByPlay.insert(tool)
        earnedTools.insert(tool)
        // One earned charge, capped by the level's maxUses
        // (demo mode's 3-charge grant is set by applyDemoMode).
        let cap = isDemoMode
            ? 3 : activeLevel.toolRule(for: tool).maxUses
        toolCharges[tool] = min(cap, (toolCharges[tool] ?? 0) + 1)
        if toolsEarnedEver.insert(tool.rawValue).inserted {
            persistToolsEarnedEver()
        }
    }

    /// Uses left for one tool this run. THE single enforcement point
    /// for the tool budget (Package F delegated decision: one use of
    /// each tool per run — JarTool.maxUsesPerToolPerRun). Nothing else
    /// in the app counts tool uses.
    func toolUsesRemaining(_ tool: JarTool) -> Int {
        // The charge balance is the single source (r24):
        // starting grants + earned charges - spends, set up by
        // resetLevelToolState / earnTool / applyDemoMode.
        max(0, toolCharges[tool] ?? 0)
    }

    /// Spends one use and refreshes the used-plate mirror.
    private func spendToolUse(_ tool: JarTool) {
        toolUseCounts[tool, default: 0] += 1
        toolCharges[tool] = max(0, (toolCharges[tool] ?? 0) - 1)
        if toolUsesRemaining(tool) == 0 {
            usedTools.insert(tool)
        }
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
        // Plates/busy audit: the drop transaction is in the SAME
        // guard, before any effect, charge, click, or haptic —
        // Swap mid-travel used to cancel the pending drop and
        // spend the charge, Shuffle mid-flight impulsed the
        // falling marble. The scene re-checks its own window
        // (dropTransactionActive, not this published mirror), so
        // a stale mirror can never let a tool through.
        guard earnedTools.contains(tool), toolUsesRemaining(tool) > 0,
              !isGameOver, !showSettings, !showForge, appActive,
              !isBombTargeting, !quenchActive, !isPlayerPaused,
              let scene
        else { return false }
        // Scene-authoritative window, per tool (not the published
        // mirrors): Swap needs the seat, board tools need no
        // transaction at all. A programmatic reject here is
        // silent — presentation belongs only to the intentional
        // busy tap (handleBusyToolTap).
        guard tool == .swap ? scene.heldOrbSeated
                            : !scene.dropTransactionActive
        else { return false }
        switch tool {
        case .shuffle:
            // Charge only on an applied effect (an empty-jar
            // Shuffle used to spend the charge on a reject).
            guard scene.shuffleJar() else { return false }
            spendToolUse(tool)
        case .swap:
            guard scene.swapNextTier() else { return false }
            spendToolUse(tool)
        case .bomb:
            // Enter target selection; the budget is consumed on confirm,
            // not on entry — a cancelled Bomb costs nothing.
            // r28 B4: entering a tool mode cancels any in-flight
            // normal gesture — the view routes later callbacks
            // to the tool branch, so the normal gesture's end
            // may never reach the dispatcher.
            resetGestureState()
            isBombTargeting = true
            bombSelectedPoint = nil
            updateSuspension()
            // Feedback only on the accepted entry (Shuffle/Swap
            // sound inside the scene, after their own guards).
            SoundManager.shared.play(.click)
            Haptics.selection()
            return true
        }
        checkRescueWin()
        // The spent charge and the board it changed persist
        // together, now — not at the next 2s checkpoint.
        saveRun()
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
        // Charge only on an applied removal, never on a reject.
        guard scene.applyBomb(to: blob) else { return false }
        spendToolUse(.bomb)
        resetGestureState()
        isBombTargeting = false
        bombSelectedPoint = nil
        updateSuspension()
        checkRescueWin()
        saveRun()
        return true
    }

    /// Cancels Bomb target selection: nothing is removed, nothing is
    /// consumed, the scene resumes.
    func cancelBomb() {
        guard isBombTargeting else { return }
        resetGestureState()
        scene?.clearBombTarget()
        isBombTargeting = false
        bombSelectedPoint = nil
        updateSuspension()
    }

    /// Whether the Quench is available right now: earned by a Prism
    /// this run, not used yet, pile crowded, run live. (EXCEED 4.)
    /// Earned, unspent, crowded, run live, no other mode — the
    /// eligibility the busy window then gates.
    var quenchEligible: Bool {
        quenchEarned && !quenchUsed && !isGameOver
            && !showSettings && !showForge && appActive && !isPlayerPaused
            && (scene?.isCrowded ?? false) && !quenchActive
            && !isBombTargeting  // Package L: exclusive modes
    }
    var quenchAvailable: Bool {
        quenchEligible && !(scene?.dropTransactionActive ?? false)
    }
    /// Eligible but a drop transaction is running: the button
    /// stays visible, disabled and labelled BUSY, instead of
    /// vanishing or reading ready (plates/busy audit).
    var quenchBusy: Bool {
        quenchEligible && dropTransactionActive
    }

    /// Starts a Quench (EXCEED 4): freezes physics while the
    /// player drags one orb. Returns false when unavailable.
    func useQuench() -> Bool {
        guard quenchAvailable, let scene else { return false }
        // r28 B4: entering Quench cancels any in-flight normal
        // gesture (same routing argument as Bomb entry). The
        // scene re-checks the busy window; a reject here leaves
        // no half-entered Quench and fires no feedback.
        guard scene.startQuench() else { return false }
        resetGestureState()
        quenchActive = true
        return true
    }

    /// The Quench ended (drag done or cancelled): the use is spent,
    /// physics has resumed. Called by the scene delegate.
    func mergeSceneQuenchDidEnd(_ scene: MergeScene) {
        resetGestureState()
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
        resetGestureState()
        quenchActive = false
        quenchDragInProgress = false
        saveRun()
    }

    /// Cancel button on the Quench hint (Package K).
    func cancelQuench() {
        guard quenchActive, let scene else { return }
        resetGestureState()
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
        settlementCount += 1
        writePersisted(.int(lastSettledScore), forKey: MergeGame.settledScoreKey)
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
        writePersisted(.int(maxChainEver), forKey: MergeGame.maxChainEverKey)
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
        // Non-Classic levels pin their authored theme for the
        // run; the equipped cosmetic applies to Classic (and is
        // still persisted by StoreManager for when it returns).
        guard activeLevel.id == "classic" else { return }
        scene?.applyTheme(theme)
    }

    /// HUD pause plate: toggles player pause. No-op once the run
    /// is over (the game-over overlay owns that state).
    func togglePlayerPause() {
        guard !isGameOver else { return }
        isPlayerPaused.toggle()
    }

    // MARK: - Authored levels (r23 phase B)

    /// The design variant the chrome renders for the active
    /// level. Classic follows the equipped theme cosmetic and
    /// run-context banner (daily/rescue/rush/theme family);
    /// every other level pins its authored theme, banner cloth
    /// and palette overrides from JSON data.
    func levelVariant(selectedTheme: BlobTheme) -> LevelVariant {
        let background = Cosmetics.backgroundStyle(
            forEquippedBackgroundID: equippedBackgroundID)
        if activeLevel.id == "classic" {
            let banner: String
            if isDailyRun {
                banner = "DAILY\nFORGE"
            } else if mode == .rescue {
                banner = "RESCUE\nFORGE"
            } else if mode == .rush {
                banner = "RUSH\nFORGE"
            } else {
                switch DesignThemeKind(theme: selectedTheme) {
                case .gold: banner = "GOLDEN\nFORGE"
                case .frost: banner = "FROST\nFORGE"
                case .classic: banner = "MOLTEN\nFORGE"
                }
            }
            var variant = LevelVariant.from(
                level: activeLevel, themeOverride: selectedTheme,
                backgroundStyle: background,
                glowLevel: forgePiecesOwned.count)
            variant.backdrop.bannerText = banner
            variant.backdrop.eventBanner = false
            return variant
        }
        return LevelVariant.from(
            level: activeLevel, backgroundStyle: background,
            glowLevel: forgePiecesOwned.count)
    }

    /// HUD mode segment for the active level: authored label;
    /// value is the countdown for timed levels, else the untimed
    /// Rush best (Rescue keeps its best clear time).
    var levelModeLabel: String {
        mode == .rescue ? "RESCUE" : activeLevel.modeLabel
    }

    /// Applies an authored level to the actual run (production
    /// path — Forge level list and launch restore both land
    /// here): theme + event banner via the design variant, drop
    /// weights / chain / timer via scene rules, tool starting
    /// counts, target reset. Does not restart the pile; use
    /// startLevelRun for a fresh run in the level.
    func applyLevel(_ level: LevelDefinition, persist: Bool = true) {
        activeLevel = level
        if persist {
            writePersisted(.string(level.id),
                         forKey: "moltenmerge.level.selected")
        }
        levelTargetMet = false
        levelTimeRemaining = level.timeLimit
        resetLevelToolState()
        if let scene {
            scene.applyLevelRules(level)
            scene.applyDesignVariant(levelVariant(
                selectedTheme: StoreManager.shared.selectedTheme))
        }
    }

    /// Starts a fresh run in an authored level (Forge Play).
    /// Levels play in Classic mode shape (endless jar, level
    /// rules on top); Rescue/Daily stay their own entries.
    func startLevelRun(_ level: LevelDefinition) {
        isDailyRun = false
        dailySeed = 0
        mode = .classic
        persistModes()
        showForge = false
        applyLevel(level)
        restart()
    }

    /// Tool state for a fresh run in the active level: starting
    /// counts pre-earned, uses unspent. Demo mode re-grants in
    /// restart() after this.
    private func resetLevelToolState() {
        earnedTools = Set(JarTool.allCases.filter {
            activeLevel.toolRule(for: $0).startingCount > 0
        })
        usedTools = []
        toolUseCounts = [:]
        toolCharges = Dictionary(uniqueKeysWithValues:
            JarTool.allCases.map {
                ($0, activeLevel.toolRule(for: $0).startingCount)
            })
        toolsEarnedByPlay = []
    }

    /// Level target evaluation: score / chain / created tier.
    /// Fires once per run with a notification pill; no payout
    /// change (Embers/XP economy is untouched by targets).
    private func evaluateLevelTarget(score: Int? = nil,
                                     chain: Int? = nil,
                                     createdTier: BlobTier? = nil) {
        guard !levelTargetMet else { return }
        let met: Bool
        switch activeLevel.target.type {
        case "score":
            met = (score ?? self.score)
                >= (activeLevel.target.value ?? .max)
        case "chain":
            met = (chain ?? combo)
                >= (activeLevel.target.value ?? .max)
        case "tier":
            guard let createdTier,
                  let target = activeLevel.targetTier else { return }
            met = createdTier.rawValue >= target.rawValue
        default:
            return
        }
        if met {
            levelTargetMet = true
            showNotification(
                "TARGET MET · \(activeLevel.name.uppercased())",
                priority: 3)
        }
    }

    func mergeScene(_ scene: MergeScene,
                    didChangeLevelTime remaining: TimeInterval?) {
        levelTimeRemaining = remaining
    }

    #if DEBUG
    /// Demo/test mode (DEBUG --show-demo): a populated board,
    /// every tool ready with 3 uses, a live chain and Quench
    /// earned, so gameplay can be checked end to end without
    /// grinding. Grants are run-scoped and in-memory only:
    /// nothing persists, the level selection is not written,
    /// and purchases stay disabled (StoreManager guard).
    func applyDemoMode(populated: Bool = true) {
        isDemoMode = true
        applyLevel(LevelCatalog.level(id: "emerald-fever"),
                   persist: false)
        earnedTools = Set(JarTool.allCases)
        usedTools = []
        toolUseCounts = [:]
        toolCharges = Dictionary(uniqueKeysWithValues:
            JarTool.allCases.map { ($0, 3) })
        quenchEarned = true
        quenchUsed = false
        if populated, let scene {
            let layout = scene.playLayout
            let jarSpan = layout.right - layout.left
            let jarHeight = layout.mouth - layout.floor
            scene.restore(RunSnapshot(
                score: 12_500, current: .flame, next: .ruby,
                gameOver: false, continueUsed: false,
                isNewBest: false,
                blobs: scene.reviewFixturePositions().map {
                    .init(tier: $0.tier,
                          x: Double(($0.position.x - layout.left)
                                    / jarSpan),
                          y: Double(($0.position.y - layout.floor)
                                    / jarHeight),
                          vx: 0, vy: 0)
                }))
            currentTier = .flame
            nextTier = .ruby
        }
        combo = 4
        showNotification("DEMO MODE · TOOLS READY", priority: 2)
    }

    /// Grip staging (DEBUG --show-grip-<tier>): hold the tier
    /// in the claw over the current board for pad-contact
    /// captures. Same production grip derivation.
    func applyGripStaging(_ tier: BlobTier) {
        currentTier = tier
        scene?.setHeldTiers(current: tier, next: nextTier)
    }
    #endif

    /// Design-kit variant staging (DEBUG --show-design-kit-*):
    /// applies the variant to the scene and substitutes its staging
    /// values, so a capture proves the same components with known
    /// parameters. Never called in production play.
    func applyDesignStaging(_ variant: LevelVariant) {
        let staging = variant.staging
        // Unpause BEFORE substituting values: the didSet suspend
        // path must never run after the staged chain is set
        // (r23 staged-check root cause; setSuspended now also
        // only clears the chain when actually suspending).
        isPlayerPaused = false
        score = staging.score
        best = staging.best
        bestRushScore = staging.rushBest
        combo = staging.chain
        currentTier = staging.currentTier
        nextTier = staging.nextTier
        earnedTools = Set(JarTool.allCases.filter {
            staging.state(for: $0) == .ready || staging.state(for: $0) == .used
        })
        usedTools = Set(JarTool.allCases.filter {
            staging.state(for: $0) == .used
        })
        toolUseCounts = Dictionary(uniqueKeysWithValues:
            JarTool.allCases.map {
                ($0, staging.state(for: $0) == .used ? 1 : 0)
            })
        toolCharges = Dictionary(uniqueKeysWithValues:
            JarTool.allCases.map {
                ($0, staging.state(for: $0) == .ready ? 1 : 0)
            })
        scene?.applyDesignVariant(variant)
        // Sync the scene's held/next tiers too — staging the
        // view model alone left the claw holding the live tier
        // (r23 live-binding note).
        scene?.setHeldTiers(current: staging.currentTier,
                            next: staging.nextTier)
    }

    func restart() {
        // One transaction: quest/settled-score resets and the
        // fresh pile land together, never a reset ledger over
        // the old run.
        runID = UUID().uuidString
        eventSerial = 0
        appliedReceipts = []
        beginPersistenceTransaction(eventID: "\(runID)/restart")
        defer { commitPersistenceTransaction() }
        resetGestureState()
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
        settlementCount = 0
        lastRunEmbersEarned = 0
        lastRunCompletedQuests = []
        newlyDiscoveredThisRun = []
        newAchievementsThisRun = []
        resetLevelToolState()
        levelTargetMet = false
        levelTimeRemaining = activeLevel.timeLimit
        if isDemoMode {
            // Demo grants survive restart (DEBUG only).
            earnedTools = Set(JarTool.allCases)
            toolCharges = Dictionary(uniqueKeysWithValues:
                JarTool.allCases.map { ($0, 3) })
            quenchEarned = true
        }
        // Package F: Bomb targeting and Quench are run-scoped too — a
        // fresh run starts with neither active, and the Quench un-earned.
        isBombTargeting = false
        bombSelectedPoint = nil
        isPlayerPaused = false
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
        writePersisted(.int(0), forKey: MergeGame.settledScoreKey)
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
        // there is no clock to set. Authored level rules re-apply
        // before reset so the fresh next-tier draw and timer use
        // the level's data.
        scene?.applyLevelRules(activeLevel)
        scene?.reset()
        if mode == .rescue { scene?.dealRescuePile() }
        updateSuspension()
        saveRun()
    }

    func continueAfterReward() {
        // One Continue per run, by flag AND by receipt: a
        // retry after a kill that landed the Continue but
        // lost the acknowledgement is recognised, not re-run.
        let eventID = "\(runID)/continue/1"
        guard isGameOver, !continueUsed,
              !appliedReceipts.contains(eventID) else { return }
        beginPersistenceTransaction(eventID: eventID)
        continueUsed = true
        isGameOver = false
        settledForCurrentGameOver = false
        scene?.resumeByClearingTopRows()
        updateSuspension()
        commitPersistenceTransaction()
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
            writePersisted(.int(best), forKey: MergeGame.bestScoreKey)
        }
        // Score milestones unlock on one run's score reaching the target.
        for milestone in ScoreMilestone.allCases {
            if let target = milestone.scoreTarget, score >= target {
                markMilestone(milestone)
            }
        }
        evaluateLevelTarget(score: score)
    }

    func mergeScene(_ scene: MergeScene, didChangeTiers current: BlobTier, next: BlobTier) {
        if currentTier != current { currentTier = current }
        if nextTier != next { nextTier = next }
    }

    func mergeScene(_ scene: MergeScene, didChangeCombo combo: Int) {
        if self.combo != combo { self.combo = combo }
        runMaxChain = max(runMaxChain, combo)
        evaluateLevelTarget(chain: combo)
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
            evaluateLevelTarget(createdTier: tier)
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

    /// Merge transaction brackets (Dec 17 audit): every
    /// credit the merge pays buffers, and the commit journals
    /// credits + post-merge pile as one record. This is the
    /// save-on-merge that replaces the 2s checkpoint window
    /// (the checkpoint still covers pure physics drift).
    func mergeSceneWillMerge(_ scene: MergeScene) {
        eventSerial += 1
        beginPersistenceTransaction(
            eventID: "\(runID)/merge/\(eventSerial)")
    }

    func mergeSceneDidFinishMerge(_ scene: MergeScene) {
        commitPersistenceTransaction()
    }

    func mergeSceneDidEnd(_ scene: MergeScene) {
        // Settlement is a transaction too: run-score Embers/
        // XP, quests, Daily/weekly records and the ended pile
        // with its ledger land together. Nested inside a merge
        // (Rescue win), the merge's commit is the one that
        // writes.
        beginPersistenceTransaction(eventID:
            "\(runID)/settle/\(settlementCount + (settledForCurrentGameOver ? 0 : 1))")
        settleRun()
        isGameOver = true
        if !AcceptanceMode.enabled {
            AdsManager.shared.recordGameOver()
            // A due interstitial shows now, while the run is over — never
            // mid-run, and never gating the Play Again tap (MATCH 5: the
            // restart itself is one instant tap, no ad wait).
            AdsManager.shared.showInterstitialIfDue {}
        }
        commitPersistenceTransaction()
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
    /// Design-kit variant staging (DEBUG --show-design-kit-* only;
    /// nil in production). When staged, every chrome component
    /// renders that variant with its staging values.
    @State private var stagedVariant: LevelVariant? = DesignKit.stagedVariant

    /// The variant every design-kit component renders from: the
    /// staged variant when staging, else the live variant for the
    /// selected theme / equipped background / Forge glow.
    private var designVariant: LevelVariant {
        if let stagedVariant { return stagedVariant }
        // Authored level variant (JSON data): Classic follows the
        // equipped theme + run-context banner; other levels pin
        // their theme/banner/palette. See GameViewModel.
        return viewModel.levelVariant(selectedTheme: store.selectedTheme)
    }
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                // Painted kit forge backdrop behind a transparent
                // SpriteView (furnace left, banner right, bench
                // bottom-anchored, sparks — BackdropParams).
                DesignBackdropView(variant: designVariant,
                                   safeTop: geo.safeAreaInsets.top)
                    .ignoresSafeArea()
                SpriteView(scene: viewModel.scene(for: geo.size, safeTop: geo.safeAreaInsets.top, safeBottom: geo.safeAreaInsets.bottom),
                           options: [.allowsTransparency])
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
                                    viewModel.dragAimChanged(
                                        at: value.location,
                                        translation: value.translation,
                                        in: geo.size)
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
                                    // Tap vs drag is decided by
                                    // the view model's gesture
                                    // state machine (max
                                    // translation latch; a
                                    // pending tap never moved
                                    // the aim — see
                                    // dragAimChanged).
                                    viewModel.dragAimEnded(
                                        at: value.location,
                                        translation: value.translation,
                                        in: geo.size)
                                }
                            }
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Glass jar")
                    .accessibilityValue("Drop \(viewModel.currentTier.name), next \(viewModel.nextTier.name), position \(Int(accessibleDropPosition * 100)) percent")
                    .accessibilityHint("Tap a column to drop there, or drag to aim and release to drop.")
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
                HUDView(viewModel: viewModel, variant: designVariant,
                        stagedVariant: stagedVariant,
                        screenWidth: geo.size.width)
                    .fixedSize(horizontal: false, vertical: true)
                // Transient occupants (Bomb bar, Quench, event
                // notification, fired/status pill) overlay below
                // the HUD band only while active — no permanent
                // row-2 strip in the gameplay composition.
                TransientHUDOverlay(viewModel: viewModel,
                                    variant: designVariant,
                                    screenWidth: geo.size.width)
                    .padding(.top, KitLayout.hudHeight(
                        screenWidth: geo.size.width) + 6)
                    .fixedSize(horizontal: false, vertical: true)
                if viewModel.isPlayerPaused && !viewModel.isGameOver {
                    PauseOverlay(viewModel: viewModel,
                                 variant: designVariant)
                }
                // Painted CHAIN pill at its manifest position
                // (top-anchored below the HUD band, left), live
                // from the combo count, visible at the kit
                // threshold. EXCEED 2's rising flame column stays
                // removed; the pill never covers the pile centre.
                let chainCount = stagedVariant?.staging.chain
                    ?? viewModel.combo
                if designVariant.hud.chainPillVisible(chain: chainCount) {
                    DesignChainPill(variant: designVariant,
                                    chain: chainCount,
                                    screenWidth: geo.size.width,
                                    aimX: viewModel.aimX)
                        .fixedSize(horizontal: false, vertical: true)
                        // Appear/update animation (r23 phase B):
                        // pill scales+fades in, count changes and
                        // the left/right mirror glide instead of
                        // snapping. Reduce Motion: no motion.
                        .transition(reduceMotion
                            ? .opacity
                            : .scale(scale: 0.85, anchor: .topLeading)
                                .combined(with: .opacity))
                }
                // Footer is frame scale: 317*s (146.2pt at
                // 393pt), painted tool plates + tier rail as one
                // bottom-anchored group (KitLayout.board); the
                // jar foot sits 14pt clear of the chrome. Jar tools: all
                // three, always visible during a run — a locked
                // tool shows the locked plate + padlock and
                // tapping it explains its earning rule; a ready
                // tool is highlighted; a used one is dimmed with
                // a check. Per-tool state, never a shared badge.
                VStack(spacing: 0) {
                    Spacer()
                    DesignBottomChromeView(
                        variant: designVariant,
                        screenWidth: geo.size.width,
                        showTools: !viewModel.isGameOver,
                        state: { tool in
                            stagedVariant?.staging.state(for: tool)
                                ?? viewModel.toolPlateState(tool)
                        },
                        usesRemaining: { tool in
                            viewModel.toolUsesRemaining(tool)
                        },
                        accessibilityLabel: { tool in
                            let earned = viewModel.earnedTools
                                .contains(tool)
                            let used = viewModel.usedTools.contains(tool)
                            let plate = viewModel.toolPlateState(tool)
                            let stateText = used ? "Used."
                                : !earned ? "Locked. " + tool.earningRule
                                : plate == .busy
                                    ? "Busy, unavailable until the drop lands."
                                : plate == .disabled ? "Disabled."
                                : "Ready."
                            return tool.name + " tool: " + tool.detail
                                + " " + stateText
                        },
                        action: { tool in
                            // Guard first, feedback after
                            // (plates/busy audit): busy/disabled/
                            // used plates are SwiftUI-disabled and
                            // never reach here; an accepted tool
                            // sounds inside useTool/the scene. The
                            // only click in this closure is the
                            // locked plate's explanation, which is
                            // an accepted info tap, not a reject.
                            let earned = viewModel.earnedTools
                                .contains(tool)
                            let used = viewModel.usedTools.contains(tool)
                            if viewModel.toolPlateState(tool) == .busy {
                                // Intentional busy tap: bounded
                                // reject presentation only. The use
                                // is never attempted here, and the
                                // guards would refuse it anyway.
                                return viewModel.handleBusyToolTap(tool)
                            }
                            if !earned {
                                SoundManager.shared.play(.click)
                                Haptics.selection()
                                let rule = viewModel.activeLevel
                                    .toolRule(for: tool)
                                viewModel.showNotification(
                                    rule.available || viewModel.isDemoMode
                                        ? tool.earningRule
                                        : "\(tool.name) is not available in \(viewModel.activeLevel.name).",
                                    priority: 1)
                            } else if !used {
                                _ = viewModel.useTool(tool)
                            }
                            return false
                        })
                }
                #if DEBUG
                if DesignKit.oneDropRequested {
                    OneDropDebugOverlay(viewModel: viewModel,
                                        size: geo.size)
                }
                #endif
                // First-run intro (story) + guidance overlay
                // (r28 item 5): kit-styled, DM Sans, skippable.
                // Inserted AFTER the footer chrome (r31 Codex
                // P3-2 fix): the story phase is modal, so its
                // dim must cover the footer too and footer
                // taps must not fire during the story. The
                // guidance card restores hit-testing only on
                // itself, so play continues around it.
                if viewModel.introActive {
                    IntroOverlay(viewModel: viewModel,
                                 variant: designVariant,
                                 screenWidth: geo.size.width)
                }
            }
            .onDisappear {
                // A gesture interrupted by the view going
                // away never delivers onEnded (Codex B4).
                viewModel.cancelGesture()
            }
            .onAppear {
                let scene = viewModel.scene(for: geo.size, safeTop: geo.safeAreaInsets.top, safeBottom: geo.safeAreaInsets.bottom)
                viewModel.systemReduceMotion = reduceMotion
                viewModel.applyReduceMotion()
                // First run only; acceptance launches drive
                // intro staging explicitly and must not have
                // the story appear over their captures.
                if !AcceptanceMode.enabled {
                    viewModel.beginIntroIfNeeded()
                }
                let saved = scene.snapshot(continueUsed: viewModel.continueUsed, isNewBest: viewModel.isNewBest)
                viewModel.currentTier = saved.current
                viewModel.nextTier = saved.next
                if let stagedVariant {
                    viewModel.applyDesignStaging(stagedVariant)
                }
                #if DEBUG
                if DesignKit.demoRequested, !viewModel.isDemoMode {
                    viewModel.applyDemoMode()
                }
                if let gripTier = DesignKit.gripStagingTier {
                    viewModel.applyGripStaging(gripTier)
                }
                #endif
            }
            .onChange(of: reduceMotion) { _, value in
                viewModel.systemReduceMotion = value
                viewModel.applyReduceMotion()
            }
            .animation(reduceMotion ? nil
                       : .spring(response: 0.32, dampingFraction: 0.8),
                       value: viewModel.combo)
            .animation(reduceMotion ? nil
                       : .easeInOut(duration: 0.25),
                       value: viewModel.aimX < geo.size.width / 2)
        }
        .background(Color(hex: designVariant.palette.ink).ignoresSafeArea())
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

/// Painted HUD band only (r23 phase A): 56pt at 393pt width,
/// responsive, fused score | best | mode plates + NEXT + pause
/// + gear at manifest bounds. The permanent row-2
/// TARGET/RANK/QUEST/STREAK strip is removed from gameplay —
/// that information lives in the pause overlay and the Forge
/// sheet (rank/quests). Bomb/Quench/notification/status are
/// transient overlays below the band, present only while active.
/// Mode segment: Rush is untimed, so it shows the Rush best
/// score (trophy glyph); Rescue shows best clear time (clock).
enum HUDLayout {
    static let outerPadding: CGFloat = 12
    /// Width budget for a transient status pill at a screen
    /// width (centred, outer padding both sides).
    static func statusWidth(screenWidth: CGFloat) -> CGFloat {
        screenWidth - 2 * outerPadding
    }
    /// One transient status-pill variant with the exact font the
    /// view renders, for the acceptance text-fit check. TARGET
    /// lines are gone from gameplay (pause overlay instead).
    struct StatusVariant {
        let text: String
        let fontSize: CGFloat
        let weight: UIFont.Weight
        let iconAllowance: CGFloat
    }
    static var statusVariants: [StatusVariant] {
        [
            StatusVariant(text: "FIRED ×2", fontSize: 11,
                          weight: .black, iconAllowance: 18),
            StatusVariant(text: "RESCUE · CLEAR JAR", fontSize: 11,
                          weight: .black, iconAllowance: 0),
            StatusVariant(text: "DAILY CHALLENGE", fontSize: 11,
                          weight: .black, iconAllowance: 0),
        ]
    }
}

private struct HUDView: View {
    @ObservedObject var viewModel: GameViewModel
    var variant: LevelVariant
    var stagedVariant: LevelVariant?
    var screenWidth: CGFloat
    @EnvironmentObject var store: StoreManager

    private var score: Int { stagedVariant?.staging.score ?? viewModel.score }
    private var best: Int { stagedVariant?.staging.best ?? viewModel.best }
    private var modeLabel: String {
        if let stagedVariant { return stagedVariant.staging.modeLabel }
        return viewModel.levelModeLabel
    }
    /// Untimed levels: Rush best score under a trophy. Timed
    /// authored levels: the real countdown under the clock.
    /// Rescue: best clear time. Staged variants show their Rush
    /// best, never a fake countdown.
    private var modeValueText: String {
        if let stagedVariant { return stagedVariant.staging.modeValueText }
        if viewModel.mode == .rescue {
            return viewModel.bestRescueTime > 0
                ? formatRescueTime(viewModel.bestRescueTime) : "--:--"
        }
        if let remaining = viewModel.levelTimeRemaining {
            let total = max(0, Int(ceil(remaining)))
            return String(format: "%d:%02d", total / 60, total % 60)
        }
        return HUDValueFormat.compactScore(viewModel.bestRushScore)
    }
    private var modeValueIsTime: Bool {
        stagedVariant == nil
            && (viewModel.mode == .rescue
                || viewModel.levelTimeRemaining != nil)
    }
    private var nextTier: BlobTier {
        stagedVariant?.staging.nextTier ?? viewModel.nextTier
    }

    var body: some View {
        DesignHUDView(
            variant: variant, screenWidth: screenWidth,
            score: score, best: best,
            modeLabel: modeLabel, modeValueText: modeValueText,
            modeValueIsTime: modeValueIsTime,
            nextTier: nextTier,
            isPaused: viewModel.isPlayerPaused,
            onPause: { viewModel.togglePlayerPause() },
            onSettings: { viewModel.showSettings = true })
        .dynamicTypeSize(...DynamicTypeSize.large)
        .animation(.easeInOut(duration: 0.15), value: viewModel.combo)
    }
}

/// Transient HUD occupants, one at a time, overlaying below the
/// HUD band only while active: Bomb bar > Quench > event
/// notification > fired/status pill. Nothing here is permanent
/// gameplay chrome.
private struct TransientHUDOverlay: View {
    @ObservedObject var viewModel: GameViewModel
    var variant: LevelVariant
    var screenWidth: CGFloat

    var body: some View {
        Group {
            if viewModel.isBombTargeting {
                bombBar
            } else if viewModel.quenchAvailable {
                quenchButton
            } else if viewModel.quenchBusy {
                quenchBusyButton
            } else if viewModel.quenchActive {
                quenchHint
            } else if let note = viewModel.activeNotification {
                Text(note)
                    .font(.caption.weight(.black))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(Color(hex: variant.palette.danger)
                        .opacity(0.85))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(
                        DesignTokens.brassGradient(variant.palette),
                        lineWidth: 1))
                    .transition(.scale.combined(with: .opacity))
            } else {
                statusPill
            }
        }
        .padding(.horizontal, HUDLayout.outerPadding)
    }

    /// Live-state pill only (FIRED / RESCUE / DAILY). TARGET is
    /// pause-overlay information now, not gameplay chrome.
    @ViewBuilder private var statusPill: some View {
        if viewModel.forgeFiredThisRun {
            pill {
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                    Text("FIRED ×2")
                }
                .font(.caption2.weight(.black))
                .foregroundColor(Color(hex: variant.palette.accentSoft))
            }
        } else if viewModel.mode == .rescue {
            pill {
                Text("RESCUE · CLEAR JAR")
                    .font(.caption2.weight(.black))
                    .foregroundColor(Color(hex: variant.palette.accentSoft))
            }
        } else if viewModel.isDailyRun {
            pill {
                Text("DAILY CHALLENGE")
                    .font(.caption2.weight(.black))
                    .foregroundColor(Color(hex: variant.palette.accentSoft))
            }
        }
    }

    private func pill<Content: View>(
        @ViewBuilder content: () -> Content) -> some View {
        content()
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(Color.black.opacity(0.45))
            .clipShape(Capsule())
    }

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
                // No pre-click: an applied Bomb sounds in the
                // scene; a rejected confirm stays silent.
                _ = viewModel.confirmBomb()
            }
            .font(.caption.weight(.black))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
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
            .frame(minHeight: 44)
            .background(.white.opacity(0.15))
            .clipShape(Capsule())
            .accessibilityLabel("Cancel Bomb")
        }
        .padding(.horizontal, 12)
        .background(Color.black.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    /// Quench during a drop transaction: visible, disabled,
    /// drained and labelled — never ready-looking, never a
    /// silent reject with a click on top.
    private var quenchBusyButton: some View {
        HStack(spacing: 6) {
            Image(systemName: "snowflake")
            Text("QUENCH \u{00B7} BUSY")
        }
        .font(.subheadline.weight(.bold))
        .foregroundColor(.white.opacity(0.55))
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(Color(red: 0.25, green: 0.5, blue: 0.75)
            .opacity(0.35))
        .saturation(0.12)
        .clipShape(Capsule())
        .accessibilityLabel(
            "Quench busy, unavailable until the drop lands")
    }

    private var quenchButton: some View {
        Button {
            // Guard first: startQuench sounds only on entry.
            _ = viewModel.useQuench()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "snowflake")
                Text("QUENCH")
            }
            .font(.subheadline.weight(.bold))
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Color(red: 0.25, green: 0.5, blue: 0.75)
                .opacity(0.9))
            .clipShape(Capsule())
        }
        .accessibilityLabel("Quench: freeze the jar and drag one orb")
    }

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
            .frame(minHeight: 44)
            .background(.white.opacity(0.2))
            .clipShape(Capsule())
            .accessibilityLabel("Cancel Quench, keep the use")
        }
        .padding(.horizontal, 12)
        .background(Color(red: 0.25, green: 0.5, blue: 0.75)
            .opacity(0.9))
        .clipShape(Capsule())
    }
}

/// Pause overlay: the rehome for the removed row-2 strip
/// (TARGET / RANK / QUEST / STREAK) and the Forge entry
/// (>= 44pt target). Gameplay composition carries none of it.
private struct PauseOverlay: View {
    @ObservedObject var viewModel: GameViewModel
    var variant: LevelVariant

    private var retentionLine: String {
        var parts: [String] = []
        // Authored level + its target (JSON data), met or not.
        let level = viewModel.activeLevel
        parts.append("\(level.name.uppercased()) · TARGET "
            + level.targetText.uppercased()
            + (viewModel.levelTargetMet ? " ✓" : ""))
        if let milestone = viewModel.nextMilestone {
            parts.append("TARGET \(milestone.title.uppercased())")
        }
        parts.append("RANK \(viewModel.forgeRank)")
        if let instance = viewModel.firstIncompleteQuest,
           let def = instance.definition {
            parts.append("QUEST \(min(viewModel.progress(for: def), def.target))/\(def.target)")
        }
        parts.append("STREAK \(viewModel.dailyStreak)d")
        return parts.joined(separator: "  ·  ")
    }

    var body: some View {
        VStack(spacing: 14) {
            Text("PAUSED")
                .font(.custom(DesignTokens.kitFontName, size: 28))
                .foregroundColor(Color(hex: variant.palette.accent))
            Text(retentionLine)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white.opacity(0.92))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
            Button {
                SoundManager.shared.play(.click)
                Haptics.selection()
                viewModel.togglePlayerPause()
            } label: {
                Label("Resume", systemImage: "play.fill")
                    .font(.headline.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            Button {
                SoundManager.shared.play(.click)
                Haptics.selection()
                viewModel.showForge = true
            } label: {
                Label("Forge — Rank \(viewModel.forgeRank), \(viewModel.embers) Embers",
                      systemImage: "flame.fill")
                    .font(.headline.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(
                "Forge, rank \(viewModel.forgeRank), \(viewModel.embers) embers")
        }
        .padding(20)
        .frame(maxWidth: 320)
        .designPlate(palette: variant.palette, cornerRadius: 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.45))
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

// MARK: - First-run intro + learn-by-playing guidance (r28 item 5)

/// Intro flow phases. Story is a short modal beat (3 panels
/// max, forge/claw/chain framing in the locked v17 language);
/// guidance is contextual and non-modal, shown during the
/// first run's play and dismissible at any step.
enum IntroPhase: Equatable {
    case notStarted
    case story(panel: Int)
    case guidance(step: Int)
    case done
}

enum IntroContent {
    struct Panel { let title: String; let body: String }
    static let storyPanels: [Panel] = [
        Panel(title: "THE FORGE SLEEPS",
              body: "Embers cool in the great jar. Above it, the claw waits — hungry for fire."),
        Panel(title: "FEED THE CHAIN",
              body: "Drop two orbs of a tier together and they merge into the next — Spark to Prism, chain by chain, the forge burns hotter."),
        Panel(title: "MIND THE LINE",
              body: "If the pile rests above the DANGER line, the run is lost. Merge fast, keep the pile low, and feed the forge."),
    ]
    static let guidanceSteps: [String] = [
        "Tap a column to drop the orb there.",
        "Or drag to aim, then release to drop.",
        "Match two of a tier to merge upward.",
        "Keep the pile below the DANGER line.",
    ]
    /// Reduce Motion: intro transitions are instant (0s).
    static func transitionDuration(reduceMotion: Bool) -> Double {
        reduceMotion ? 0 : 0.25
    }
}

/// Kit-styled intro overlay: painted-kit palette, bundled
/// DM Sans Bold, forge theme. Story panels centre on a dim;
/// guidance is a slim card under the HUD that leaves the jar
/// fully touchable (learn-by-playing, not a tutorial wall).
private struct IntroOverlay: View {
    @ObservedObject var viewModel: GameViewModel
    var variant: LevelVariant
    var screenWidth: CGFloat
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    private var reduceMotion: Bool {
        viewModel.effectiveReduceMotion || envReduceMotion
    }

    var body: some View {
        switch viewModel.introPhase {
        case .story(let panel):
            ZStack {
                Color.black.opacity(0.62).ignoresSafeArea()
                VStack(spacing: 14) {
                    Text(IntroContent.storyPanels[panel].title)
                        .font(.custom(DesignTokens.kitFontName,
                                      size: 24))
                        .foregroundStyle(
                            Color(hex: variant.palette.accentSoft))
                        .multilineTextAlignment(.center)
                    Text(IntroContent.storyPanels[panel].body)
                        .font(.custom(DesignTokens.kitFontName,
                                      size: 15))
                        .foregroundStyle(.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        ForEach(0..<IntroContent.storyPanels.count,
                                id: \.self) { index in
                            Circle()
                                .fill(index == panel
                                    ? Color(hex: variant.palette.accent)
                                    : Color.white.opacity(0.3))
                                .frame(width: 8, height: 8)
                        }
                    }
                    HStack(spacing: 16) {
                        Button("SKIP") { viewModel.skipIntro() }
                        Button(panel + 1 < IntroContent.storyPanels.count
                               ? "NEXT" : "TO THE FORGE") {
                            viewModel.advanceIntro()
                        }
                        .font(.custom(DesignTokens.kitFontName, size: 15))
                    }
                    .font(.custom(DesignTokens.kitFontName, size: 13))
                    .foregroundStyle(
                        Color(hex: variant.palette.accentSoft))
                }
                .padding(24)
                .frame(maxWidth: min(screenWidth - 48, 340))
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(hex: variant.palette.ink)
                            .opacity(0.94))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color(hex: variant.palette.accent)
                                    .opacity(0.55), lineWidth: 1)))
            }
            .transition(.opacity)
            .animation(reduceMotion ? nil
                       : .easeInOut(duration:
                            IntroContent.transitionDuration(
                                reduceMotion: reduceMotion)),
                       value: panel)
        case .guidance(let step):
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text(IntroContent.guidanceSteps[step])
                        .font(.custom(DesignTokens.kitFontName,
                                      size: 13))
                        .foregroundStyle(.white.opacity(0.95))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("NEXT") { viewModel.advanceIntro() }
                    Button("SKIP") { viewModel.skipIntro() }
                }
                .font(.custom(DesignTokens.kitFontName, size: 12))
                .foregroundStyle(
                    Color(hex: variant.palette.accentSoft))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(hex: variant.palette.ink)
                            .opacity(0.92))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color(hex: variant.palette.accent)
                                    .opacity(0.55), lineWidth: 1)))
                .padding(.horizontal, 12)
                .padding(.top, KitLayout.hudHeight(
                    screenWidth: screenWidth) + 44)
                .allowsHitTesting(true)
                Spacer()
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        case .notStarted, .done:
            EmptyView()
        }
    }
}

#if DEBUG
/// One Drop test-scene controls (DEBUG only): two small
/// plate-styled A/B feel buttons, always visible in the test
/// scene, plus a Replay button that appears once a drop's
/// cascade has resolved and restages the identical start.
/// No instruction text — the board itself is the question.
struct OneDropDebugOverlay: View {
    @ObservedObject var viewModel: GameViewModel
    var size: CGSize
    @State private var heavy = false
    @State private var resolved = false
    /// True once a drop has been attempted in this staging, so
    /// the plate button stays on screen — BUSY while the drop
    /// runs (disabled, desaturated plate treatment), READY at
    /// the cue — instead of popping in only after the resolve.
    @State private var attempted = false
    /// Fixed DEBUG Replay frame (acceptance-pinned): a small
    /// debug chip in the A/B row, never a screen-filling plate.
    static let replayFrameSize = CGSize(width: 124, height: 36)

    var body: some View {
        VStack {
            Spacer()
            HStack(spacing: 10) {
                feelButton(title: "A\u{00B7}Crisp", isHeavy: false)
                feelButton(title: "B\u{00B7}Heavy", isHeavy: true)
                if attempted {
                    // Plates/busy audit: a DEBUG control, plainly.
                    // Kit 01 has no neutral/generic painted plate,
                    // so Replay wears NO game plate (it used to
                    // borrow tool_swap, unconstrained, and covered
                    // half the CI capture). Fixed frame, same plain
                    // debug treatment as the A/B buttons beside it;
                    // disabled while the drop runs. Painted-slot
                    // spec for a real generic plate: ONE-DROP.md.
                    Button("DEBUG Replay") {
                        viewModel.restageOneDrop(in: size)
                        resolved = false
                        attempted = false
                    }
                    .font(.system(size: 13, weight: .semibold,
                                  design: .monospaced))
                    .frame(width: Self.replayFrameSize.width,
                           height: Self.replayFrameSize.height)
                    .background(Color.black.opacity(0.78))
                    .foregroundColor(Color(hex: 0xFFC85E))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(hex: 0xB08A3E), lineWidth: 1))
                    .disabled(!viewModel.oneDropReady || !resolved)
                    .opacity(!viewModel.oneDropReady || !resolved
                             ? 0.45 : 1)
                }
            }
            .padding(.bottom, KitLayout.footerHeight(
                screenWidth: size.width) + 10)
        }
        .task {
            heavy = viewModel.oneDropFeelIsHeavy(in: size)
            while !Task.isCancelled {
                resolved = viewModel.oneDropResolved(in: size)
                if !attempted {
                    let scene = viewModel.scene(for: size)
                    attempted = scene.oneDropLastCascadeMerges > 0
                        || scene.oneDropHasActiveFall
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func feelButton(title: String, isHeavy: Bool) -> some View {
        Button(title) {
            viewModel.setOneDropFeel(heavy: isHeavy, in: size)
            heavy = isHeavy
        }
        .font(.custom(DesignTokens.kitFontName, size: 13))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.black.opacity(heavy == isHeavy ? 0.78 : 0.5))
        .foregroundColor(Color(hex: heavy == isHeavy
                               ? 0xFFC85E : 0xCFC8BC))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .stroke(Color(hex: 0xB08A3E),
                    lineWidth: heavy == isHeavy ? 2 : 1))
    }
}
#endif
