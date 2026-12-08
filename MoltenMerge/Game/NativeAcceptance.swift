#if DEBUG
import Foundation
import SpriteKit

/// Debug-only integration checks run inside the real iOS application.
/// The simulator script also kills/relaunches the process and checks the saved run.
@MainActor
enum NativeAcceptance {
    private static var ran = false

    static func run(viewModel live: GameViewModel) async {
        guard !ran else { return }
        ran = true
        var checks: [String: Bool] = [:]
        let relaunch = ProcessInfo.processInfo.arguments.contains("--acceptance-relaunch")
        let liveScene = live.scene(for: CGSize(width: 393, height: 759))
        if relaunch {
            let saved = liveScene.snapshot(continueUsed: live.continueUsed, isNewBest: live.isNewBest)
            checks["process_relaunch_preserves_score"] = saved.score == 2500
            checks["process_relaunch_preserves_pile"] = saved.blobs.count == 3
            checks["process_relaunch_preserves_continue"] = saved.continueUsed
            checks["process_relaunch_preserves_revocation_cache"] = StoreManager.shared.beginEntitlementRefresh().revokedIDs.isSuperset(of: [101, 102])
        } else {
            checks.merge(MergeScene.regressionChecks()) { _, new in new }
            checks.merge(AdsManager.regressionChecks()) { _, new in new }
            let suite = "moltenmerge.acceptance.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let vm = GameViewModel(defaults: defaults)
            let scene = vm.scene(for: CGSize(width: 393, height: 759))
            scene.dropBlob(atX: 170)
            vm.showSettings = true
            checks["settings_pauses_scene"] = scene.isPaused
            let count = scene.snapshot(continueUsed: false, isNewBest: false).blobs.count
            vm.drop(at: CGPoint(x: 220, y: 200), in: scene.size)
            checks["settings_blocks_drop"] = scene.snapshot(continueUsed: false, isNewBest: false).blobs.count == count
            vm.setAppActive(false)
            vm.showSettings = false
            checks["closing_settings_in_background_stays_paused"] = scene.isPaused
            vm.setAppActive(true)
            checks["foreground_resumes_scene"] = !scene.isPaused
            let resized = vm.scene(for: CGSize(width: 375, height: 667))
            checks["resize_keeps_scene_and_pile"] = resized === scene && scene.snapshot(continueUsed: false, isNewBest: false).blobs.count == count
            var end = scene.snapshot(continueUsed: false, isNewBest: false)
            end.gameOver = true
            end.score = 500
            scene.restore(end)
            vm.isGameOver = true
            _ = vm.scene(for: CGSize(width: 393, height: 759))
            checks["gameover_resize_stays_frozen"] = scene.isPaused && vm.isGameOver && vm.score == 500
            vm.continueAfterReward()
            let continued = scene.snapshot(continueUsed: vm.continueUsed, isNewBest: false)
            vm.continueAfterReward()
            checks["continue_exactly_once"] = vm.continueUsed && !vm.isGameOver && scene.snapshot(continueUsed: true, isNewBest: false).blobs.count == continued.blobs.count
            vm.saveRun()
            let restored = GameViewModel(defaults: defaults)
            _ = restored.scene(for: scene.size)
            checks["run_round_trip"] = restored.score == 500 && restored.continueUsed
            vm.restart()
            checks["restart_resets_run_preserves_best"] = vm.score == 0 && !vm.continueUsed && vm.best == 500
            // MATCH 1 + 6: combo state flows scene -> view model, and named
            // milestones unlock from score thresholds and Prism/Supernova
            // events, persisting across view models on the same defaults.
            // A separate suite keeps this from polluting the best-score
            // checks above.
            let milestoneSuite = "moltenmerge.acceptance.milestones.\(UUID().uuidString)"
            let milestoneDefaults = UserDefaults(suiteName: milestoneSuite)!
            defer { milestoneDefaults.removePersistentDomain(forName: milestoneSuite) }
            let milestoneVM = GameViewModel(defaults: milestoneDefaults)
            let milestoneScene = milestoneVM.scene(for: CGSize(width: 393, height: 759))
            milestoneVM.mergeScene(milestoneScene, didChangeCombo: 3)
            checks["combo_state_flows_to_view_model"] = milestoneVM.combo == 3
            milestoneVM.mergeScene(milestoneScene, didChangeCombo: 0)
            checks["combo_clears_to_zero"] = milestoneVM.combo == 0
            milestoneVM.mergeScene(milestoneScene, didChangeScore: 12_000)
            checks["milestone_score_threshold"] = milestoneVM.achievedMilestones.contains(.score10000)
                && !milestoneVM.achievedMilestones.contains(.score25000)
            checks["milestone_next_target"] = milestoneVM.nextMilestone == .firstPrism
            milestoneVM.mergeScene(milestoneScene, didReachMilestone: .firstPrism)
            milestoneVM.mergeScene(milestoneScene, didReachMilestone: .firstSupernova)
            checks["milestone_events_unlock"] = milestoneVM.achievedMilestones.contains(.firstPrism)
                && milestoneVM.achievedMilestones.contains(.firstSupernova)
                && milestoneVM.nextMilestone == .score25000
            let milestoneReloaded = GameViewModel(defaults: milestoneDefaults)
            checks["milestone_persists"] = milestoneReloaded.achievedMilestones == milestoneVM.achievedMilestones
                && milestoneReloaded.nextMilestone == .score25000
            // MATCH 7-10: Forge Rank, Embers, quests, Codex. Fresh suites
            // keep this from polluting the best-score checks above.
            checks["forge_rank_thresholds"] = ForgeRank.rank(forLifetimeXP: 0) == 1
                && ForgeRank.rank(forLifetimeXP: 99) == 1
                && ForgeRank.rank(forLifetimeXP: 100) == 2
                && ForgeRank.rank(forLifetimeXP: 299) == 2
                && ForgeRank.rank(forLifetimeXP: 300) == 3
            let rankProgress = ForgeRank.progress(forLifetimeXP: 150)
            checks["forge_rank_progress"] = rankProgress.rank == 2 && rankProgress.intoRank == 50 && rankProgress.needed == 200
            checks["forge_rank_titles"] = ForgeRank.title(for: 1) == "Copper" && ForgeRank.title(for: 7) == "Prism"
            let emberJar = ForgeUnlock.all.first { $0.id == "jar-ember" }
            checks["forge_unlock_gating"] = emberJar?.requiredRank == 2
                && emberJar?.isUnlocked(atRank: 1) == false
                && emberJar?.isUnlocked(atRank: 2) == true
                && ForgeUnlock.all.map(\.requiredRank).max() == 7
            // Run-score Embers: a 2,500-point run pays 25 Embers + 25 XP
            // on top of the 10-Ember Spark discovery from first launch.
            let scoreSuite = "moltenmerge.acceptance.retention.score.\(UUID().uuidString)"
            let scoreDefaults = UserDefaults(suiteName: scoreSuite)!
            defer { scoreDefaults.removePersistentDomain(forName: scoreSuite) }
            let scoreVM = GameViewModel(defaults: scoreDefaults)
            let scoreScene = scoreVM.scene(for: CGSize(width: 393, height: 759))
            checks["embers_start_with_spark_discovery"] = scoreVM.embers == CodexEntry.spark.discoveryEmbers
                && scoreVM.discoveredCodex.contains(CodexEntry.spark.rawValue)
            scoreVM.mergeScene(scoreScene, didChangeScore: 2500)
            scoreVM.mergeSceneDidEnd(scoreScene)
            checks["embers_run_score_payout"] = scoreVM.embers == CodexEntry.spark.discoveryEmbers + 25
                && scoreVM.forgeXP == CodexEntry.spark.discoveryEmbers + 25
                && scoreVM.isGameOver
            checks["embers_persist_across_view_models"] = GameViewModel(defaults: scoreDefaults).embers == scoreVM.embers
                && GameViewModel(defaults: scoreDefaults).forgeXP == scoreVM.forgeXP
            // Merges pay Forge Rank XP, discover Codex entries, and drive
            // quests; settling pays the quest and rolls a replacement.
            let questSuite = "moltenmerge.acceptance.retention.quests.\(UUID().uuidString)"
            let questDefaults = UserDefaults(suiteName: questSuite)!
            defer { questDefaults.removePersistentDomain(forName: questSuite) }
            let questVM = GameViewModel(defaults: questDefaults)
            let questScene = questVM.scene(for: CGSize(width: 393, height: 759))
            checks["quests_start_with_spec_examples"] = questVM.activeQuests.map(\.definitionID) == QuestDefinition.initialIDs
            for _ in 0..<10 {
                questVM.mergeScene(questScene, didMerge: .tier(.droplet))
            }
            // Discovery also pays XP (not just Embers): the first Droplet
            // merge pays +20 XP on top of the +100 merge XP.
            checks["forge_xp_from_merges"] = questVM.forgeXP == CodexEntry.spark.discoveryEmbers + 10 * Retention.xpForMerge(creating: .droplet) + CodexEntry.droplet.discoveryEmbers
            checks["codex_discovers_merged_tier"] = questVM.discoveredCodex.contains(CodexEntry.droplet.rawValue)
                && !questVM.discoveredCodex.contains(CodexEntry.prism.rawValue)
            checks["codex_silhouette_state"] = CodexEntry.allCases.filter { !questVM.discoveredCodex.contains($0.rawValue) }.count == 5
            questVM.mergeScene(questScene, didMerge: .supernova)
            checks["codex_supernova_discovery_pays"] = questVM.discoveredCodex.contains(CodexEntry.supernova.rawValue)
                && questVM.embers == CodexEntry.spark.discoveryEmbers + CodexEntry.droplet.discoveryEmbers + CodexEntry.supernova.discoveryEmbers
            questVM.mergeSceneDidEnd(questScene)
            checks["quest_completes_pays_and_refreshes"] = questVM.lastRunCompletedQuests.map(\.id).contains("merge-5-flames")
                && questVM.activeQuests.count == 3
                && !questVM.activeQuests.map(\.definitionID).contains("merge-5-flames")
                && Set(questVM.activeQuests.map(\.definitionID)).count == 3
            // Pre-settle forgeXP is 280, not 160: 10 spark discovery + 100 merge
            // XP + 20 Droplet discovery + 50 Supernova + 100 Supernova discovery.
            checks["quest_payout_adds_embers_and_xp"] = questVM.embers == 130 + 5 + 25 && questVM.forgeXP == 280 + 25
            // 305 XP reaches rank 3 (300 XP), not rank 2.
            checks["forge_rank_up_recorded"] = questVM.rankUpThisRun?.from == 1 && questVM.rankUpThisRun?.to == 3
            let embersBeforeMilestone = questVM.embers
            questVM.markMilestone(.firstPrism)
            questVM.markMilestone(.firstPrism)
            checks["milestone_pays_embers_once"] = questVM.embers == embersBeforeMilestone + ScoreMilestone.firstPrism.emberReward
                && questVM.achievedMilestones.contains(.firstPrism)
            // Settling the same game over twice (Continue path, no new
            // score or merges) pays nothing new.
            questVM.mergeSceneDidEnd(questScene)
            checks["second_settlement_pays_nothing_new"] = questVM.embers == embersBeforeMilestone + ScoreMilestone.firstPrism.emberReward
            let questReloaded = GameViewModel(defaults: questDefaults)
            checks["retention_state_persists"] = questReloaded.activeQuests.map(\.definitionID) == questVM.activeQuests.map(\.definitionID)
                && questReloaded.embers == questVM.embers
                && questReloaded.discoveredCodex == questVM.discoveredCodex
            // Fixed Spark quests are Droplet-creation quests now (a Spark
            // pair fuses INTO a Droplet, so the detail text stays
            // accurate), and a lifetime replacement is never an
            // already-reached target. Fresh suite keeps the numbers
            // independent of the quest block above.
            let dropletSuite = "moltenmerge.acceptance.retention.droplets.\(UUID().uuidString)"
            let dropletDefaults = UserDefaults(suiteName: dropletSuite)!
            defer { dropletDefaults.removePersistentDomain(forName: dropletSuite) }
            let dropVM = GameViewModel(defaults: dropletDefaults)
            let dropScene = dropVM.scene(for: CGSize(width: 393, height: 759))
            // Fresh VM: 10 Embers + 10 XP from the Spark discovery on arrival.
            dropVM.activeQuests = [
                QuestInstance(definitionID: "create-10-droplets-in-run"),
                QuestInstance(definitionID: "merge-5-flames"),
                QuestInstance(definitionID: "score-1000-in-run"),
            ]
            for _ in 0..<10 {
                dropVM.mergeScene(dropScene, didMerge: .tier(.droplet))
            }
            // 10 Droplet merges: +100 XP (10 x 5 x (1 + 1)), +20 Embers /
            // +20 XP for the first Droplet Codex discovery. Forge XP
            // 10 + 100 + 20 = 130, Embers 10 + 20 = 30. Run merges 10,
            // Droplets created this run 10.
            checks["droplet_quest_progress_counts_created_tier"] = dropVM.progress(for: QuestDefinition.byID("create-10-droplets-in-run")!) == 10
                && dropVM.forgeXP == 130 && dropVM.embers == 30
            dropVM.mergeSceneDidEnd(dropScene)
            // Settle, score 0: +5 Embers (run-score floor), +0 XP. Both
            // the Droplet quest and Merge 5 Flames complete: +25/+25 each.
            // Embers 30 + 5 + 50 = 85, Forge XP 130 + 50 = 180.
            checks["droplet_quest_completes_pays_and_refreshes"] = dropVM.lastRunCompletedQuests.map(\.id).contains("create-10-droplets-in-run")
                && dropVM.lastRunCompletedQuests.map(\.id).contains("merge-5-flames")
                && dropVM.activeQuests.count == 3
                && !dropVM.activeQuests.map(\.definitionID).contains("create-10-droplets-in-run")
                && !dropVM.activeQuests.map(\.definitionID).contains("merge-5-flames")
                && Set(dropVM.activeQuests.map(\.definitionID)).count == 3
            checks["droplet_quest_payout_adds_embers_and_xp"] = dropVM.embers == 85 && dropVM.forgeXP == 180
            // Lifetime Droplet quest: 10 Droplets banked in run 1, 5 more in run 2.
            dropVM.restart()
            dropVM.activeQuests = [
                QuestInstance(definitionID: "create-100-droplets-total"),
                QuestInstance(definitionID: "merge-5-flames"),
                QuestInstance(definitionID: "score-1000-in-run"),
            ]
            for _ in 0..<5 {
                dropVM.mergeScene(dropScene, didMerge: .tier(.droplet))
            }
            // Lifetime Droplets 10 + 5 = 15. Forge XP 180 + 5 x 10 = 230
            // (Droplet already discovered, so no discovery payout twice).
            checks["droplet_lifetime_quest_accumulates"] = dropVM.progress(for: QuestDefinition.byID("create-100-droplets-total")!) == 15
                && dropVM.forgeXP == 230
            dropVM.mergeSceneDidEnd(dropScene)
            // Second settle, score 0 again: +5 Embers, +25/+25 for Merge 5
            // Flames (5 merges this run). Embers 85 + 5 + 25 = 115,
            // Forge XP 230 + 25 = 255. The lifetime Droplet quest
            // (15 / 100) stays active, uncompleted.
            checks["droplet_lifetime_quest_not_complete_early"] = !dropVM.lastRunCompletedQuests.map(\.id).contains("create-100-droplets-total")
                && dropVM.activeQuests.map(\.definitionID).contains("create-100-droplets-total")
                && dropVM.activeQuests.first { $0.definitionID == "create-100-droplets-total" }?.progress == 15
                && dropVM.activeQuests.count == 3
                && dropVM.embers == 115 && dropVM.forgeXP == 255
            // randomReplacement never rolls in a lifetime quest already at
            // target, and falls back to single-run definitions when every
            // lifetime definition is already complete.
            let allSingleRunIDs = QuestDefinition.all.filter { !$0.kind.isLifetime }.map(\.id)
            let skippedLifetime = QuestDefinition.randomReplacement(
                excluding: ["merge-5-flames"], activeIDs: ["merge-5-flames"],
                lifetimeProgress: { $0.kind.isLifetime ? $0.target : 0 })
            checks["replacement_skips_completed_lifetime"] = skippedLifetime != nil && !skippedLifetime!.kind.isLifetime
            let fallbackPick = QuestDefinition.randomReplacement(
                excluding: allSingleRunIDs, activeIDs: [],
                lifetimeProgress: { $0.kind.isLifetime ? $0.target : 0 })
            checks["replacement_falls_back_to_single_run"] = fallbackPick != nil && !fallbackPick!.kind.isLifetime
            let onlyLifetimeLeft = QuestDefinition.randomReplacement(
                excluding: QuestDefinition.all.filter { $0.id != "create-100-droplets-total" }.map(\.id),
                activeIDs: [], lifetimeProgress: { _ in 0 })
            checks["replacement_can_pick_incomplete_lifetime"] = onlyLifetimeLeft?.id == "create-100-droplets-total"
            defaults.set(Data("broken".utf8), forKey: "moltenmerge.run.v1")
            let recovered = GameViewModel(defaults: defaults)
            checks["corrupt_run_keeps_best"] = recovered.score == 0 && recovered.best == 500
            checks["first_three_gameovers_have_no_interstitial"] = (0...3).allSatisfy { !AdsManager.interstitialDue(total: $0, since: 9) }
            checks["interstitial_cadence"] = AdsManager.interstitialDue(total: 4, since: 4) && !AdsManager.interstitialDue(total: 5, since: 1)
            let store = StoreManager.shared
            store.applyEntitlement(productID: StoreManager.sakuraThemeID, active: true)
            store.selectTheme(.sakura)
            checks["verified_theme_selectable"] = store.selectedTheme == .sakura
            store.applyEntitlement(productID: StoreManager.sakuraThemeID, active: false)
            checks["refund_revokes_and_returns_to_classic"] = !store.isThemeOwned(.sakura) && store.selectedTheme == .classic
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: true)
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: false)
            checks["remove_ads_refund_revoked"] = !store.removeAds
            let beforePurchase = store.beginEntitlementRefresh()
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: true)
            store.applyEntitlementSnapshot(removeAds: false, themes: [], refresh: beforePurchase)
            checks["stale_refresh_cannot_erase_new_purchase"] = store.removeAds
            store.applyEntitlement(productID: StoreManager.sakuraThemeID, active: true)
            let beforeRefund = store.beginEntitlementRefresh()
            store.recordRevocation(productID: StoreManager.sakuraThemeID, transactionID: 101)
            let afterRefund = store.beginEntitlementRefresh()
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: true)
            store.applyEntitlementSnapshot(removeAds: false, themes: [], refresh: afterRefund)
            checks["unrelated_purchase_does_not_block_theme_refund"] = store.removeAds && !store.isThemeOwned(.sakura)
            store.applyEntitlementSnapshot(removeAds: false, themes: [BlobTheme.sakura.rawValue], refresh: beforeRefund)
            checks["older_refresh_cannot_restore_refunded_theme"] = store.removeAds && !store.isThemeOwned(.sakura)
            store.recordRevocation(productID: StoreManager.removeAdsID, transactionID: 102)
            let beforeRepurchase = store.beginEntitlementRefresh()
            checks["refresh_retains_all_known_revocations"] = beforeRepurchase.revokedIDs.isSuperset(of: [101, 102])
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: true)
            store.applyEntitlementSnapshot(removeAds: false, themes: [], refresh: beforeRepurchase)
            checks["old_refund_snapshot_cannot_erase_repurchase"] = store.removeAds
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: false)
            store.applyVerifiedEntitlement(productID: StoreManager.removeAdsID, transactionID: 102)
            checks["revoked_transaction_redelivery_cannot_regrant"] = !store.removeAds
            store.applyVerifiedEntitlement(productID: StoreManager.removeAdsID, transactionID: 103)
            checks["distinct_repurchase_transaction_can_grant"] = store.removeAds
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: false)

            // Real SpriteKit contact callback: overlap two sparks in the rendered scene,
            // allow the actual physics loop to run, and inspect its resulting tier/score.
            liveScene.restore(RunSnapshot(score: 0, current: .spark, next: .droplet,
                gameOver: false, continueUsed: false, isNewBest: false,
                blobs: [.init(tier: .spark, x: 0.48, y: 0.4, vx: 0, vy: 0),
                        .init(tier: .spark, x: 0.52, y: 0.4, vx: 0, vy: 0)]))
            live.setAppActive(true)
            try? await Task.sleep(for: .seconds(3))
            let physics = liveScene.snapshot(continueUsed: false, isNewBest: false)
            checks["live_physics_contact_merges_sparks"] = physics.score == 30 && physics.blobs.count == 1 && physics.blobs.first?.tier == .droplet

            // Representative stable pile for screenshot and separate-process recovery.
            liveScene.restore(RunSnapshot(score: 2500, current: .orb, next: .bloom,
                gameOver: false, continueUsed: true, isNewBest: true,
                blobs: [.init(tier: .prism, x: 0.23, y: 0.12, vx: 0, vy: 0),
                        .init(tier: .star, x: 0.72, y: 0.11, vx: 0, vy: 0),
                        .init(tier: .bloom, x: 0.50, y: 0.36, vx: 0, vy: 0)]))
            live.continueUsed = true
            live.isNewBest = true
            live.saveRun()
        }
        if ProcessInfo.processInfo.arguments.contains("--show-settings") { live.showSettings = true }
        if ProcessInfo.processInfo.arguments.contains("--show-forge") { live.showForge = true }
        if ProcessInfo.processInfo.arguments.contains("--show-gameover") {
            var ended = liveScene.snapshot(continueUsed: false, isNewBest: true)
            ended.gameOver = true
            liveScene.restore(ended)
            live.continueUsed = false
            live.isGameOver = true
        }
        let report: [String: Any] = ["passed": checks.values.allSatisfy { $0 },
            "checks": checks, "count": checks.count, "phase": relaunch ? "relaunch" : "integration",
            "scope": "native integration and simulator physics; excludes live ads, real purchases and device acceptance"]
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let name = relaunch ? "acceptance-relaunch.json" : "acceptance.json"
        do {
            let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: folder.appendingPathComponent(name), options: .atomic)
        } catch {
            assertionFailure("Acceptance report could not be written: \(error)")
        }
    }
}
#endif
