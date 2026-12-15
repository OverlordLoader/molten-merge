import SwiftUI

/// Between-runs surface: Forge Rank + XP, Embers balance, quests, rank
/// unlocks, and the Orb Codex. Reached from the HUD Forge button or the
/// game-over screen. Never shown unprompted and never during a run's play:
/// opening it pauses the scene, like Settings. Quests are listed only once
/// a run has ended — the run itself stays task-free. Package C adds Forge
/// restoration (buy pieces with Embers) and links to the shop, Daily
/// Challenge, weekly event, achievements, and leaderboard.
struct ForgeView: View {
    @EnvironmentObject var store: StoreManager
    @ObservedObject var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss
    // DEBUG-only screenshot deep-link: the --show-codex launch arg pushes
    // the Orb Codex on appear (see onAppear below). No effect in release.
    @State private var navPath = NavigationPath()

    var body: some View {
        NavigationStack(path: $navPath) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        levelsSection
                        modesSection
                        rankSection
                        embersSection
                        restorationSection
                        reforgeSection.id("reforge")
                        if viewModel.isGameOver {
                            questsSection
                        }
                        unlocksSection
                        moreSection
                        codexSection
                    }
                    .padding(20)
                }
                .background(Color.black.ignoresSafeArea())
                .navigationTitle("Forge")
                .navigationDestination(for: String.self) { value in
                    if value == "codex" {
                        CodexView(viewModel: viewModel)
                    }
                }
                .onAppear {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--show-codex"),
                       navPath.isEmpty {
                        navPath.append("codex")
                    }
                    // DEBUG-only screenshot framing: the --show-forge launch
                    // scrolls the Reforge offer into view (it sits below
                    // the fold on a phone). No effect in release.
                    if ProcessInfo.processInfo.arguments.contains("--show-forge") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            proxy.scrollTo("reforge", anchor: .top)
                        }
                    }
                    #endif
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
    }

    /// Mode select (MATCH 18): pick a run between runs, never inside one.
    /// Locked modes show their unlock threshold and current progress; there
    /// is no Play button on a locked mode, and every button here works —
    /// Play starts a run in that mode and closes the sheet.
    private var modesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("GAME MODES")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            // Package F (review §4E): Rush is hidden from the mode
            // picker — it is untimed now, and the picker shows only the
            // two modes Henry has approved as visible. The Rush mode,
            // its unlock, its best score, and its achievements still
            // exist and still work programmatically; this filter only
            // hides the row.
            ForEach(GameMode.allCases.filter { $0 != .rush }) { mode in
                let unlocked = mode.isUnlocked(bestClassicScore: viewModel.best)
                let isCurrent = viewModel.mode == mode
                HStack(spacing: 10) {
                    Image(systemName: unlocked ? mode.systemImage : "lock.fill")
                        .foregroundColor(isCurrent ? Palette.best.swiftUIColor : .white.opacity(0.6))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(mode.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                            if isCurrent {
                                Text("PLAYING")
                                    .font(.caption2.weight(.black))
                                    .foregroundColor(Palette.best.swiftUIColor)
                            }
                        }
                        Text(mode.blurb)
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                        Text(modeBestLine(mode))
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.white.opacity(0.55))
                        if !unlocked {
                            Text(mode.lockText(bestClassicScore: viewModel.best))
                                .font(.caption2.weight(.bold))
                                .foregroundColor(Palette.score.swiftUIColor)
                        }
                    }
                    Spacer()
                    if unlocked, !isCurrent {
                        Button {
                            SoundManager.shared.play(.click)
                            Haptics.selection()
                            _ = viewModel.startMode(mode)
                        } label: {
                            Text("Play")
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Palette.score.swiftUIColor)
                                .cornerRadius(10)
                        }
                    }
                }
                .padding(12)
                .background(Color(white: 0.08))
                .cornerRadius(12)
            }
            Text("Modes unlock by playing Classic — never by purchase. Rescue settles exactly like Classic, and its score never counts toward the Daily Challenge.")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
        }
    }

    /// Authored levels (r23 phase B): every bundled Levels/*.json
    /// is a playable run — theme, banner, target, drop mix, tool
    /// rules and timer all come from the data. Levels pinned to
    /// an earned theme (Gold/Frost) stay locked until that theme
    /// is owned; nothing here is purchasable.
    private var levelsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("LEVELS & EVENTS")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            ForEach(LevelCatalog.bundled) { level in
                let theme = level.blobTheme ?? .classic
                let unlocked = level.id == "classic"
                    || store.isThemeOwned(theme)
                let isCurrent = viewModel.activeLevel.id == level.id
                HStack(spacing: 10) {
                    Image(systemName: unlocked
                          ? (level.eventBanner
                             ? "flame.fill" : "hammer.fill")
                          : "lock.fill")
                        .foregroundColor(isCurrent
                            ? Palette.best.swiftUIColor
                            : .white.opacity(0.6))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(level.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                            if isCurrent {
                                Text("PLAYING")
                                    .font(.caption2.weight(.black))
                                    .foregroundColor(
                                        Palette.best.swiftUIColor)
                            }
                        }
                        Text(levelLine(level))
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                        if !unlocked {
                            Text("Earn the \(theme.displayName) theme to play")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(
                                    Palette.score.swiftUIColor)
                        }
                    }
                    Spacer()
                    if unlocked, !isCurrent {
                        Button {
                            SoundManager.shared.play(.click)
                            Haptics.selection()
                            viewModel.startLevelRun(level)
                            dismiss()
                        } label: {
                            Text("Play")
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Palette.score.swiftUIColor)
                                .cornerRadius(10)
                        }
                    }
                }
                .padding(12)
                .background(Color(white: 0.08))
                .cornerRadius(12)
            }
            Text("Levels are data: theme, target, drop mix, tools and timer come from the level file. Events stay untimed unless the level says otherwise.")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
        }
    }

    private func levelLine(_ level: LevelDefinition) -> String {
        var parts = ["Target: \(level.targetText)"]
        if level.isTimed, let seconds = level.timeLimit {
            parts.append("\(Int(seconds) / 60) min")
        } else {
            parts.append("Untimed")
        }
        if level.eventBanner { parts.append("Event") }
        return parts.joined(separator: " · ")
    }

    private func modeBestLine(_ mode: GameMode) -> String {
        switch mode {
        case .classic:
            return "Best \(viewModel.best)"
        case .rush:
            return viewModel.bestRushScore > 0 ? "Best Rush \(viewModel.bestRushScore)" : "No Rush run yet"
        case .rescue:
            return viewModel.bestRescueTime > 0
                ? "Best clear \(formatRescueTime(viewModel.bestRescueTime))"
                : "Not cleared yet"
        }
    }

    private var rankSection: some View {
        let progress = viewModel.forgeRankProgress
        return VStack(alignment: .leading, spacing: 8) {
            Text("FORGE RANK")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            HStack(spacing: 8) {
                Image(systemName: "flame.fill")
                    .foregroundColor(Palette.best.swiftUIColor)
                Text("Rank \(progress.rank) — \(ForgeRank.title(for: progress.rank))")
                    .font(.title3.weight(.bold))
                    .foregroundColor(.white)
            }
            ProgressView(value: Double(progress.intoRank), total: Double(progress.needed))
                .tint(Palette.best.swiftUIColor)
            Text("\(progress.intoRank) / \(progress.needed) XP to Rank \(progress.rank + 1)")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.12))
        .cornerRadius(16)
    }

    private var embersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("EMBERS")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            HStack(spacing: 8) {
                Image(systemName: "flame.fill")
                    .foregroundColor(Palette.best.swiftUIColor)
                Text("\(viewModel.embers)")
                    .font(.title3.weight(.bold))
                    .foregroundColor(.white)
            }
            Text("Earned by playing — runs, quests, milestones, Codex discoveries. Embers are never sold.")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.12))
        .cornerRadius(16)
    }

    /// Restore the Forge (MATCH 11): buy pieces with Embers. Each piece
    /// brightens the furnace glow behind the jar during play.
    private var restorationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("RESTORE THE FORGE")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            Text("\(viewModel.forgePiecesOwned.count) of \(ForgePiece.all.count) pieces restored — each one brightens the glow behind the jar.")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
            ProgressView(value: Double(viewModel.forgePiecesOwned.count),
                         total: Double(ForgePiece.all.count))
                .tint(Palette.best.swiftUIColor)
            ForEach(ForgePiece.all) { piece in
                let owned = viewModel.forgePiecesOwned.contains(piece.id)
                let rankReached = viewModel.forgeRank >= piece.requiredRank
                HStack(spacing: 10) {
                    Image(systemName: owned ? "checkmark.circle.fill" : "hammer.fill")
                        .foregroundColor(owned ? Palette.best.swiftUIColor : .white.opacity(0.4))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(piece.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                        Text(piece.blurb)
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                    }
                    Spacer()
                    if owned {
                        Text("Restored")
                            .font(.caption.weight(.bold))
                            .foregroundColor(Palette.best.swiftUIColor)
                    } else if !rankReached {
                        Text("Rank \(piece.requiredRank)")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.white.opacity(0.55))
                    } else {
                        Button {
                            SoundManager.shared.play(.click)
                            Haptics.selection()
                            _ = viewModel.buyForgePiece(piece)
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: "flame.fill")
                                Text("\(piece.emberCost)")
                            }
                            .font(.caption.weight(.bold))
                            .foregroundColor(Palette.best.swiftUIColor)
                        }
                        .disabled(viewModel.embers < piece.emberCost)
                    }
                }
                .padding(12)
                .background(Color(white: 0.08))
                .cornerRadius(12)
            }
        }
    }

    /// Reforge the Prism (EXCEED 1, Decisions #5): the repeatable Embers
    /// sink, cosmetic-only. Once the Forge is fully restored, spend Embers
    /// (1,000, doubling each time) to forge a permanent Masterwork shard —
    /// and the next Supernova draws a unique gold pattern. No progress
    /// reset: rank, XP, pieces, and Codex are untouched.
    private var reforgeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("REFORGE THE PRISM")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            if !viewModel.forgeIsFullyRestored {
                Text("Restore all \(ForgePiece.all.count) Forge pieces to unlock Reforge — \(viewModel.forgePiecesOwned.count) of \(ForgePiece.all.count) restored.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            } else {
                Text("Forge a permanent Masterwork shard. The next Supernova after a Reforge draws a unique gold shard pattern in the Codex. No progress resets — your Forge, rank, and Codex stay exactly as they are.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Next Reforge")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                        Text("\(Reforge.formattedEmbers(viewModel.nextReforgeCost)) Embers · doubles each time")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                        if viewModel.masterworkPendingCount > 0 {
                            Text("Next Supernova will be a Masterwork Supernova.")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(Palette.best.swiftUIColor)
                        }
                    }
                    Spacer()
                    Button {
                        SoundManager.shared.play(.click)
                        Haptics.selection()
                        _ = viewModel.reforgeMasterwork()
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "flame.fill")
                            Text("Reforge")
                        }
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Palette.score.swiftUIColor)
                        .cornerRadius(10)
                    }
                    .disabled(viewModel.embers < viewModel.nextReforgeCost)
                }
                .padding(12)
                .background(Color(white: 0.08))
                .cornerRadius(12)
                if viewModel.embers < viewModel.nextReforgeCost {
                    Text("Need \(Reforge.formattedEmbers(viewModel.nextReforgeCost - viewModel.embers)) more Embers.")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(Palette.score.swiftUIColor)
                }
            }
            Text("MASTERWORK SHARDS · \(viewModel.masterworkShards.count) forged")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            if viewModel.masterworkShards.isEmpty {
                Text("No Masterwork shards yet — Reforge to forge the first.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            } else {
                ForEach(viewModel.masterworkShards) { shard in
                    HStack(spacing: 10) {
                        ShardPatternView(seed: shard.patternSeed, masterwork: true, size: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(shard.displayName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                            Text("Forged \(shard.dateKey) · unique gold pattern")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.6))
                        }
                        Spacer()
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(Palette.best.swiftUIColor)
                    }
                    .padding(12)
                    .background(Color(white: 0.08))
                    .cornerRadius(12)
                }
            }
        }
    }

    private var questsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("QUESTS")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            ForEach(viewModel.activeQuests) { instance in
                if let definition = instance.definition {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(definition.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                            Spacer()
                            HStack(spacing: 2) {
                                Image(systemName: "flame.fill")
                                Text("+\(definition.emberReward)")
                            }
                            .font(.caption.weight(.bold))
                            .foregroundColor(Palette.best.swiftUIColor)
                        }
                        Text(definition.detail)
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                        ProgressView(value: Double(min(instance.progress, definition.target)),
                                     total: Double(definition.target))
                            .tint(Palette.score.swiftUIColor)
                        Text("\(min(instance.progress, definition.target)) / \(definition.target) · +\(definition.xpReward) XP")
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.55))
                    }
                    .padding(12)
                    .background(Color(white: 0.08))
                    .cornerRadius(12)
                }
            }
        }
    }

    private var unlocksSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("FORGE UNLOCKS")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            Text("Rank up to unlock new jars, backgrounds, and orb skins.")
                .font(.caption)
                .foregroundColor(.white.opacity(0.6))
            ForEach(ForgeUnlock.all) { unlock in
                let unlocked = unlock.isUnlocked(atRank: viewModel.forgeRank)
                HStack(spacing: 10) {
                    Image(systemName: unlocked ? "checkmark.circle.fill" : "lock.fill")
                        .foregroundColor(unlocked ? Palette.best.swiftUIColor : .white.opacity(0.4))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(unlock.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                        Text("\(unlock.kind.label) · \(unlock.blurb)")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                    }
                    Spacer()
                    // Package K: an "Unlocked" row must DO something —
                    // unlock with Embers / equip right here (the old
                    // ShopView route is deleted; Settings has the
                    // same surface for themes/jars/backgrounds).
                    unlockAction(unlock, rankReached: unlocked)
                }
                .padding(12)
                .background(Color(white: 0.08))
                .cornerRadius(12)
            }
        }
    }

    /// Links to the Package C between-runs screens. Quests and the daily
    /// challenge live here — never inside a run.
    private var moreSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MORE")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.55))
            // No Shop UI (standing constraint): cosmetics are earned
            // through Forge unlocks/events, never a shop surface.
            NavigationLink {
                DailyChallengeView(viewModel: viewModel)
            } label: {
                moreRow(icon: "calendar", title: "Daily Challenge",
                        detail: viewModel.dailyStreak > 0
                            ? "\(viewModel.dailyStreak)-day streak · best today \(viewModel.dailyBestToday)"
                            : "One seeded run a day, same for everyone",
                        tint: Palette.best.swiftUIColor)
            }
            NavigationLink {
                WeeklyEventView(viewModel: viewModel)
            } label: {
                moreRow(icon: "gift.fill", title: "Weekly Event — \(viewModel.currentWeeklyTheme.title)",
                        detail: "\(viewModel.eventCompletedIDs.count) of \(viewModel.currentWeekQuests.count) quests done this week",
                        tint: Palette.score.swiftUIColor)
            }
            NavigationLink {
                AchievementsView(viewModel: viewModel)
            } label: {
                moreRow(icon: "trophy.fill", title: "Achievements",
                        detail: "\(viewModel.unlockedAchievements.count) of \(Achievement.all.count) unlocked",
                        tint: Palette.best.swiftUIColor)
            }
            NavigationLink {
                LeaderboardView(viewModel: viewModel)
            } label: {
                moreRow(icon: "list.number", title: "Leaderboard",
                        detail: "Best \(viewModel.best) · Game Center friends",
                        tint: Palette.score.swiftUIColor)
            }
        }
    }

    private func moreRow(icon: String, title: String, detail: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundColor(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            }
            Spacer()
            Image(systemName: "chevron.right")
                .foregroundColor(.white.opacity(0.4))
        }
        .padding(16)
        .background(Color(white: 0.12))
        .cornerRadius(16)
    }

    private var codexSection: some View {
        NavigationLink {
            CodexView(viewModel: viewModel)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "book.fill")
                    .foregroundColor(Palette.score.swiftUIColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Orb Codex")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Text("\(viewModel.discoveredCodex.count) of \(CodexEntry.allCases.count) discovered")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundColor(.white.opacity(0.4))
            }
            .padding(16)
            .background(Color(white: 0.12))
            .cornerRadius(16)
        }
    }

    @ViewBuilder
    private func unlockAction(_ unlock: ForgeUnlock, rankReached: Bool) -> some View {
        if let item = CosmeticShopItem.byID(unlock.id) {
            let owned = viewModel.ownedCosmetics.contains(item.id)
            let equipped: Bool = {
                switch item.kind {
                case .jar: return viewModel.equippedJarID == item.id
                case .background: return viewModel.equippedBackgroundID == item.id
                case .skin: return item.theme.map { store.selectedTheme == $0 } ?? false
                }
            }()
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
                .font(.caption.weight(.bold))
                .foregroundColor(Palette.score.swiftUIColor)
            } else if !rankReached {
                Text("Rank \(unlock.requiredRank)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.white.opacity(0.55))
            } else {
                Button {
                    SoundManager.shared.play(.click)
                    Haptics.selection()
                    if viewModel.buyCosmetic(item) {
                        _ = viewModel.equipCosmetic(item)
                    }
                } label: {
                    Label("\(item.emberCost)", systemImage: "flame.fill")
                        .font(.caption.weight(.bold))
                        .foregroundColor(Palette.best.swiftUIColor)
                }
                .disabled(viewModel.embers < item.emberCost)
                .accessibilityLabel("Unlock \(item.name) for \(item.emberCost) Embers")
            }
        }
    }
}
