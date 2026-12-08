import SwiftUI

/// Between-runs surface: Forge Rank + XP, Embers balance, quests, rank
/// unlocks, and the Orb Codex. Reached from the HUD Forge button or the
/// game-over screen. Never shown unprompted and never during a run's play:
/// opening it pauses the scene, like Settings. Quests are listed only once
/// a run has ended — the run itself stays task-free. No shop here: spending
/// Embers (Forge upgrades, cosmetics) is Package C.
struct ForgeView: View {
    @ObservedObject var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    rankSection
                    embersSection
                    if viewModel.isGameOver {
                        questsSection
                    }
                    unlocksSection
                    codexSection
                }
                .padding(20)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Forge")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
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
                    Text(unlocked ? "Unlocked" : "Rank \(unlock.requiredRank)")
                        .font(.caption.weight(.bold))
                        .foregroundColor(unlocked ? Palette.best.swiftUIColor : .white.opacity(0.55))
                }
                .padding(12)
                .background(Color(white: 0.08))
                .cornerRadius(12)
            }
        }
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
}
