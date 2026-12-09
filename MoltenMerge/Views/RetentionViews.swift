import SwiftUI

// MARK: - Package C between-runs screens (MATCH 11-17)
//
// Cosmetic shop, Daily Challenge, weekly event, achievements, and the Game
// Center friends leaderboard. All live in the Forge sheet's NavigationStack
// and never appear during a run's play. Every button does something: buy,
// equip, play, refresh, sign in, or share.

// MARK: - MATCH 12: Cosmetic unlock shop (Embers only)

struct ShopView: View {
    @ObservedObject var viewModel: GameViewModel
    @EnvironmentObject var store: StoreManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                embersHeader
                ForEach([CosmeticKind.jar, .background, .skin], id: \.self) { kind in
                    shopSection(kind)
                }
                Text("Everything here is bought or earned with Embers from playing. Nothing costs real money, and nothing changes gameplay — jars, backgrounds, and orb skins only.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            }
            .padding(20)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Cosmetic Shop")
    }

    private var embersHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "flame.fill")
                .foregroundColor(Palette.best.swiftUIColor)
            Text("\(viewModel.embers) Embers")
                .font(.title3.weight(.bold))
                .foregroundColor(.white)
            Spacer()
            Text("Earned by playing")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.12))
        .cornerRadius(16)
    }

    private func shopSection(_ kind: CosmeticKind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(kind.label.uppercased() + "S")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            ForEach(CosmeticShopItem.all.filter { $0.kind == kind }) { item in
                shopRow(item)
            }
        }
    }

    private func isEquipped(_ item: CosmeticShopItem) -> Bool {
        switch item.kind {
        case .jar: return viewModel.equippedJarID == item.id
        case .background: return viewModel.equippedBackgroundID == item.id
        case .skin: return item.theme.map { store.selectedTheme == $0 } ?? false
        }
    }

    private func shopRow(_ item: CosmeticShopItem) -> some View {
        let owned = viewModel.ownedCosmetics.contains(item.id)
        let equipped = isEquipped(item)
        let rankReached = viewModel.forgeRank >= item.requiredRank
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Text(item.blurb)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
                Spacer()
                if equipped {
                    Label("Equipped", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.green)
                } else if owned {
                    Button("Equip") {
                        SoundManager.shared.play(.click)
                        Haptics.selection()
                        _ = viewModel.equipCosmetic(item)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Palette.score.swiftUIColor)
                } else if !item.isBuyable {
                    Text("Complete \(item.eventWeek?.title ?? "the event")")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white.opacity(0.55))
                } else if !rankReached {
                    Text("Rank \(item.requiredRank)")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white.opacity(0.55))
                } else {
                    Button {
                        SoundManager.shared.play(.click)
                        Haptics.selection()
                        _ = viewModel.buyCosmetic(item)
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "flame.fill")
                            Text("\(item.emberCost)")
                        }
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(Palette.best.swiftUIColor)
                    }
                    .disabled(viewModel.embers < item.emberCost)
                }
            }
            if owned, !equipped, item.kind == .skin, let theme = item.theme {
                Text("Skin: \(theme.displayName)")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.45))
            }
        }
        .padding(12)
        .background(Color(white: 0.08))
        .cornerRadius(12)
    }
}

// MARK: - MATCH 13: Daily Challenge + streak

struct DailyChallengeView: View {
    @ObservedObject var viewModel: GameViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("DAILY CHALLENGE")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white.opacity(0.55))
                    Text(DailyChallenge.todayKey())
                        .font(.title3.weight(.bold))
                        .foregroundColor(.white)
                    Text("One seeded jar for everyone today — same drops, same day. Replay as often as you like; only your best score counts.")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.12))
                .cornerRadius(16)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "flame.fill")
                            .foregroundColor(Palette.best.swiftUIColor)
                        Text("\(viewModel.dailyStreak)-day streak")
                            .font(.headline.weight(.bold))
                            .foregroundColor(.white)
                        Spacer()
                        Text("Best today: \(viewModel.dailyBestToday)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white.opacity(0.85))
                    }
                    ProgressView(value: Double(viewModel.dailyStreak % 7), total: 7)
                        .tint(Palette.best.swiftUIColor)
                    Text("\(viewModel.dailyStreak % 7) / 7 days to the +100 Ember streak bonus")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.12))
                .cornerRadius(16)

                Button {
                    SoundManager.shared.play(.click)
                    Haptics.selection()
                    viewModel.startDailyChallenge()
                } label: {
                    Label(viewModel.isDailyRun ? "Replay Today's Daily" : "Play Today's Daily",
                          systemImage: "calendar")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Palette.score.swiftUIColor)
                        .cornerRadius(14)
                }

                if viewModel.isDailyRun {
                    Button {
                        SoundManager.shared.play(.click)
                        Haptics.selection()
                        viewModel.startClassicRun()
                    } label: {
                        Label("Switch to Classic", systemImage: "arrow.counterclockwise")
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(.white.opacity(0.12))
                            .cornerRadius(14)
                    }
                }

                if viewModel.dailyBestToday > 0 {
                    ShareLink(item: viewModel.dailyShareText) {
                        Label("Share Daily Card", systemImage: "square.and.arrow.up")
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(.white.opacity(0.12))
                            .cornerRadius(14)
                    }
                }
            }
            .padding(20)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Daily Challenge")
    }
}

// MARK: - MATCH 15: Weekly themed event

struct WeeklyEventView: View {
    @ObservedObject var viewModel: GameViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                let theme = viewModel.currentWeeklyTheme
                VStack(alignment: .leading, spacing: 8) {
                    Text("THIS WEEK")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white.opacity(0.55))
                    Text(theme.title)
                        .font(.title3.weight(.bold))
                        .foregroundColor(.white)
                    Text(theme.blurb)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                    Text("Week \(WeeklyEvent.weekKey(for: Date())) · progress counts across all runs this week, inside the normal endless loop.")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.12))
                .cornerRadius(16)

                VStack(alignment: .leading, spacing: 10) {
                    Text("EVENT QUESTS")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white.opacity(0.55))
                    ForEach(viewModel.currentWeekQuests) { quest in
                        let done = viewModel.eventCompletedIDs.contains(quest.id)
                        let progress = viewModel.eventProgress(for: quest)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(done ? Palette.best.swiftUIColor : .white.opacity(0.4))
                                Text(quest.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.white)
                                Spacer()
                                HStack(spacing: 2) {
                                    Image(systemName: "flame.fill")
                                    Text("+\(quest.emberReward)")
                                }
                                .font(.caption.weight(.bold))
                                .foregroundColor(Palette.best.swiftUIColor)
                            }
                            Text(quest.detail)
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.6))
                            ProgressView(value: Double(min(progress, quest.target)), total: Double(quest.target))
                                .tint(Palette.score.swiftUIColor)
                            Text("\(min(progress, quest.target)) / \(quest.target) · +\(quest.xpReward) XP")
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.55))
                        }
                        .padding(12)
                        .background(Color(white: 0.08))
                        .cornerRadius(12)
                    }
                }

                let skinName = CosmeticShopItem.byID(theme.limitedSkinID)?.name ?? "limited skin"
                let setDone = viewModel.currentWeekQuests
                    .allSatisfy { viewModel.eventCompletedIDs.contains($0.id) }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: setDone ? "checkmark.circle.fill" : "gift.fill")
                            .foregroundColor(setDone ? Palette.best.swiftUIColor : Palette.score.swiftUIColor)
                        Text(setDone ? "\(skinName) earned!" : "Complete all 3 to earn the \(skinName) orb skin")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                    }
                    Text("The skin stays in your shop forever once earned. Event quests settle when a run ends.")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.12))
                .cornerRadius(16)
            }
            .padding(20)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Weekly Event")
    }
}

// MARK: - MATCH 17: Achievements

struct AchievementsView: View {
    @ObservedObject var viewModel: GameViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                let unlocked = viewModel.unlockedAchievements.count
                Text("\(unlocked) of \(Achievement.all.count) unlocked")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(white: 0.12))
                    .cornerRadius(16)

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Achievement.all) { achievement in
                        let done = viewModel.unlockedAchievements.contains(achievement.id)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Image(systemName: done ? "trophy.fill" : "trophy")
                                    .foregroundColor(done ? Palette.best.swiftUIColor : .white.opacity(0.4))
                                Text(achievement.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.white)
                                Spacer()
                                HStack(spacing: 2) {
                                    Image(systemName: "flame.fill")
                                    Text("+\(achievement.emberReward)")
                                }
                                .font(.caption.weight(.bold))
                                .foregroundColor(Palette.best.swiftUIColor)
                            }
                            Text(achievement.detail)
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.6))
                            if done {
                                Text("Unlocked · +\(achievement.xpReward) XP")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(Palette.best.swiftUIColor)
                            } else if let progress = viewModel.achievementProgress(achievement) {
                                Text(progress)
                                    .font(.caption2)
                                    .foregroundColor(.white.opacity(0.55))
                            }
                        }
                        .padding(12)
                        .background(Color(white: 0.08))
                        .cornerRadius(12)
                    }
                }
            }
            .padding(20)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Achievements")
    }
}

// MARK: - MATCH 14: Game Center friends-only leaderboard

struct LeaderboardView: View {
    @ObservedObject var viewModel: GameViewModel
    @ObservedObject var center = GameCenterManager.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("YOUR SCORES")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white.opacity(0.55))
                    HStack(spacing: 16) {
                        scoreStat("Best", "\(viewModel.best)")
                        scoreStat("Daily best", "\(viewModel.dailyBestToday)")
                        scoreStat("Streak", "\(viewModel.dailyStreak) days")
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.12))
                .cornerRadius(16)

                VStack(alignment: .leading, spacing: 10) {
                    Text("FRIENDS THIS WEEK")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white.opacity(0.55))
                    if center.isAuthenticated {
                        if center.friendEntries.isEmpty {
                            Text(center.isLoadingFriends
                                 ? "Loading friends' scores…"
                                 : "No friends' scores this week yet — play a run and check back.")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.6))
                        } else {
                            ForEach(center.friendEntries) { entry in
                                HStack {
                                    Text(entry.name)
                                        .font(.subheadline.weight(entry.isLocalPlayer ? .bold : .regular))
                                        .foregroundColor(.white)
                                    if entry.isLocalPlayer {
                                        Text("YOU")
                                            .font(.caption2.weight(.black))
                                            .foregroundColor(Palette.best.swiftUIColor)
                                    }
                                    Spacer()
                                    Text("\(entry.score)")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundColor(.white)
                                }
                                .padding(12)
                                .background(Color(white: 0.08))
                                .cornerRadius(12)
                            }
                        }
                        HStack(spacing: 12) {
                            Button("Refresh") {
                                SoundManager.shared.play(.click)
                                center.loadFriendsEntries()
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(Palette.score.swiftUIColor)
                            .disabled(center.isLoadingFriends)
                            Button("View in Game Center") {
                                SoundManager.shared.play(.click)
                                center.presentLeaderboard()
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(Palette.score.swiftUIColor)
                        }
                    } else if center.canPresentSignIn {
                        Text("Sign in to Game Center to compare this week's scores with friends. No account is created by the game, and playing never needs it.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                        Button("Sign in to Game Center") {
                            SoundManager.shared.play(.click)
                            center.presentSignIn()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Palette.score.swiftUIColor)
                    } else {
                        Text("Game Center isn't available right now — your best score above is still saved on this device. Sign in to Game Center in Settings to compare with friends.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.12))
                .cornerRadius(16)

                ShareLink(item: "Molten Merge — my best score is \(viewModel.best) · Forge Rank \(viewModel.forgeRank) \(ForgeRank.title(for: viewModel.forgeRank)) · Can you beat it?") {
                    Label("Share My Best", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.white.opacity(0.12))
                        .cornerRadius(14)
                }
            }
            .padding(20)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Leaderboard")
        .onAppear {
            if center.isAuthenticated { center.loadFriendsEntries() }
        }
    }

    private func scoreStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            Text(value)
                .font(.headline.weight(.bold))
                .foregroundColor(.white)
        }
    }
}
