import SwiftUI

/// Game-over overlay: score, best, named targets, rewarded-ad Continue
/// (once per run), and Play Again — one tap, instant restart, no ad wait.
/// Any interstitial due for this game over already showed when the run
/// ended; the restart tap itself never waits on an ad.
struct GameOverView: View {
    @ObservedObject var viewModel: GameViewModel
    @EnvironmentObject var ads: AdsManager
    @EnvironmentObject var store: StoreManager
    @State private var adUnavailable = false
    @State private var awaitingAd = false

    private static let numberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter
    }()

    private func formatted(_ value: Int) -> String {
        Self.numberFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private var gameOverTitle: String {
        if viewModel.rescueWinThisRun { return "RESCUE CLEAR!" }
        return "GAME OVER"
    }

    private func milestoneProgress(_ milestone: ScoreMilestone) -> String {
        if viewModel.achievedMilestones.contains(milestone) { return "Done" }
        if let target = milestone.scoreTarget {
            return "Best \(formatted(viewModel.best)) / \(formatted(target))"
        }
        return "Not yet"
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 16) {
                Text(gameOverTitle)
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .foregroundColor(.white)

                if viewModel.isNewBest {
                    Text("NEW BEST!")
                        .font(.headline.weight(.bold))
                        .foregroundColor(Palette.best.swiftUIColor)
                }
                if viewModel.isNewBestRush {
                    Text("NEW RUSH BEST!")
                        .font(.headline.weight(.bold))
                        .foregroundColor(Palette.best.swiftUIColor)
                }
                if viewModel.isNewBestRescue {
                    Text("NEW BEST CLEAR!")
                        .font(.headline.weight(.bold))
                        .foregroundColor(Palette.best.swiftUIColor)
                }

                Text("\(viewModel.score)")
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .foregroundColor(Palette.score.swiftUIColor)

                Text("Best \(viewModel.best)")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.7))

                // Per-mode result: Rush best, Rescue clear time.
                if viewModel.mode == .rush {
                    Text("Best Rush \(viewModel.bestRushScore)")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white.opacity(0.85))
                }
                if viewModel.rescueWinThisRun, let clearTime = viewModel.lastRescueTime {
                    Text("Cleared in \(formatRescueTime(clearTime)) · Best \(formatRescueTime(viewModel.bestRescueTime))")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(Palette.best.swiftUIColor)
                }

                // What this run earned: Embers, rank-up, completed quests,
                // new Codex discoveries. Shown between runs, never mid-run.
                if viewModel.lastRunEmbersEarned > 0 || viewModel.rankUpThisRun != nil
                    || !viewModel.lastRunCompletedQuests.isEmpty || !viewModel.newlyDiscoveredThisRun.isEmpty
                    || !viewModel.newAchievementsThisRun.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "flame.fill")
                                .foregroundColor(Palette.best.swiftUIColor)
                            Text("+\(viewModel.lastRunEmbersEarned) Embers earned")
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(.white)
                        }
                        if let rankUp = viewModel.rankUpThisRun {
                            Text("Forge Rank up! \(ForgeRank.title(for: rankUp.from)) → \(ForgeRank.title(for: rankUp.to))")
                                .font(.caption.weight(.bold))
                                .foregroundColor(Palette.best.swiftUIColor)
                        }
                        ForEach(viewModel.lastRunCompletedQuests) { quest in
                            Text("Quest complete: \(quest.title) (+\(quest.emberReward) Embers)")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.85))
                        }
                        ForEach(viewModel.newlyDiscoveredThisRun) { entry in
                            Text("New in Codex: \(entry.name) (+\(entry.discoveryEmbers) Embers)")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.85))
                        }
                        ForEach(viewModel.newAchievementsThisRun) { achievement in
                            Text("Achievement: \(achievement.title) (+\(achievement.emberReward) Embers)")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.85))
                        }
                        if viewModel.isDailyRun {
                            Text("Daily: best today \(viewModel.dailyBestToday) · \(viewModel.dailyStreak)-day streak")
                                .font(.caption.weight(.bold))
                                .foregroundColor(Palette.best.swiftUIColor)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Shareable result (MATCH 16): a text card, never the daily seed.
                ShareLink(item: viewModel.runShareText) {
                    Label("Share Result", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.white.opacity(0.12))
                        .cornerRadius(14)
                }
                .disabled(awaitingAd)

                // Named score targets (MATCH 6): what to chase next run.
                VStack(alignment: .leading, spacing: 6) {
                    Text("TARGETS")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white.opacity(0.55))
                    ForEach(ScoreMilestone.allCases) { milestone in
                        let achieved = viewModel.achievedMilestones.contains(milestone)
                        HStack(spacing: 8) {
                            Image(systemName: achieved ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(achieved ? Palette.best.swiftUIColor : .white.opacity(0.4))
                            Text(milestone.title)
                                .font(.subheadline.weight(achieved ? .bold : .regular))
                                .foregroundColor(achieved ? .white : .white.opacity(0.85))
                            Spacer()
                            Text(milestoneProgress(milestone))
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.6))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Everyone retains the same once-per-run Continue mechanic.
                // Remove Ads owners skip the ad, not the gameplay option.
                if !viewModel.continueUsed {
                    Button {
                        SoundManager.shared.play(.click)
                        if store.removeAds {
                            viewModel.continueAfterReward()
                            return
                        }
                        awaitingAd = true
                        ads.showRewarded { earned in
                            awaitingAd = false
                            if earned {
                                viewModel.continueAfterReward()
                            } else {
                                adUnavailable = true
                            }
                        }
                    } label: {
                        Label(store.removeAds ? "Continue" : "Continue — Watch Ad", systemImage: "play.rectangle.fill")
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background((store.removeAds || ads.rewardedReady) ? Palette.premium.swiftUIColor : .gray.opacity(0.5))
                            .cornerRadius(14)
                    }
                    .disabled((!store.removeAds && !ads.rewardedReady) || awaitingAd)

                    if adUnavailable && !store.removeAds {
                        Text("No ad available right now — check your connection.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.7))
                    } else if !store.removeAds && !ads.rewardedReady {
                        Text("Reward ad unavailable. You can play again now.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                    } else {
                        Text("Clears the top 3 rows. Once per run.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                    }
                }

                Button {
                    // Instant one-tap restart: no confirmation, no ad wait.
                    // (A due interstitial already showed when the run ended.)
                    SoundManager.shared.play(.click)
                    Haptics.selection()
                    viewModel.restart()
                } label: {
                    Label("Play Again", systemImage: "arrow.counterclockwise")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Palette.score.swiftUIColor)
                        .cornerRadius(14)
                }
                .disabled(awaitingAd)

                // Mode switch, between runs only. The current mode's chip
                // is disabled (it is already selected); a locked mode's
                // chip is disabled with its threshold. Every enabled chip
                // starts a run in that mode immediately. Package F: Rush
                // is hidden here as in the Forge picker (review §4E).
                HStack(spacing: 6) {
                    ForEach(GameMode.allCases.filter { $0 != .rush }) { mode in
                        let unlocked = mode.isUnlocked(bestClassicScore: viewModel.best)
                        let isCurrent = viewModel.mode == mode
                        Button {
                            SoundManager.shared.play(.click)
                            Haptics.selection()
                            _ = viewModel.startMode(mode)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: unlocked ? mode.systemImage : "lock.fill")
                                Text(mode.name)
                                    // The three chips + spacing are wider
                                    // than the overlay at subheadline size:
                                    // the names wrapped mid-word, then
                                    // truncated ("Clas…"). Footnote + tight
                                    // padding fits all three names whole.
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                            .font(.footnote.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 10)
                            .background(isCurrent ? Palette.best.swiftUIColor : .white.opacity(0.12))
                            .cornerRadius(10)
                        }
                        .disabled(awaitingAd || isCurrent || !unlocked)
                        .accessibilityLabel(unlocked
                            ? "\(mode.name) mode"
                            : "\(mode.name) mode, locked. \(mode.lockText(bestClassicScore: viewModel.best))")
                    }
                }

                Button {
                    SoundManager.shared.play(.click)
                    Haptics.selection()
                    viewModel.showForge = true
                } label: {
                    Label("Forge — Rank, Shop, Daily", systemImage: "flame.fill")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.white.opacity(0.12))
                        .cornerRadius(14)
                }
                .disabled(awaitingAd)
            }
            .padding(28)
            .background(Color(white: 0.12))
            .cornerRadius(24)
            .overlay(
                RoundedRectangle(cornerRadius: 24)
                    .stroke(.white.opacity(0.15), lineWidth: 1)
            )
            .padding(.horizontal, 40)
        }
    }
}
