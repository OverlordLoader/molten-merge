import SwiftUI

/// Collection book: every tier plus the Supernova. Discovered entries show
/// the real orb; undiscovered ones are silhouettes. First discovery pays
/// Embers (handled when the entry is discovered, not here).
struct CodexView: View {
    @ObservedObject var viewModel: GameViewModel
    @EnvironmentObject var store: StoreManager

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(CodexEntry.allCases) { entry in
                        let discovered = viewModel.discoveredCodex.contains(entry.rawValue)
                        VStack(spacing: 8) {
                        if discovered {
                            if entry == .supernova, let latest = viewModel.supernovaRecords.last {
                                // EXCEED 1: a Supernova is recorded with its
                                // unique glass-shard pattern — the latest
                                // record's pattern, gold when Masterwork.
                                ShardPatternView(seed: latest.patternSeed,
                                                 masterwork: latest.masterwork, size: 72)
                            } else {
                                // Supernova has no tier past Prism: show the
                                // Prism orb at full radiance. (A save that
                                // discovered the Supernova before patterns
                                // existed has no record yet — the next
                                // Supernova records one.)
                                BlobPreviewView(tier: entry.tier ?? .prism,
                                                theme: store.selectedTheme, size: 72).equatable()
                            }
                        } else {
                            ZStack {
                                Circle()
                                    .fill(Color(white: 0.2))
                                    .frame(width: 72, height: 72)
                                Text("?")
                                    .font(.system(size: 30, weight: .bold))
                                    .foregroundColor(.white.opacity(0.4))
                            }
                        }
                        Text(discovered ? entry.name : "???")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                        Text(discovered ? entry.blurb : "Undiscovered — keep merging.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                        if entry == .supernova, discovered {
                            Text("Recorded ×\(viewModel.supernovaRecords.count) · first of the day +\(Reforge.firstSupernovaOfDayBonus) Embers")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(Palette.best.swiftUIColor)
                            if viewModel.supernovaRecords.contains(where: \.masterwork) {
                                Text("Includes a Masterwork Supernova")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(Palette.best.swiftUIColor)
                            }
                            if viewModel.masterworkPendingCount > 0 {
                                Text("Next Supernova will be Masterwork")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(Palette.best.swiftUIColor)
                            }
                        } else {
                            Text(discovered ? "Discovered" : "First discovery +\(entry.discoveryEmbers) Embers")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(discovered ? Palette.best.swiftUIColor : .white.opacity(0.45))
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(Color(white: 0.12))
                    .cornerRadius(16)
                    .id(entry.rawValue)
                }
            }
            .padding(20)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Orb Codex")
        .onAppear {
            #if DEBUG
            // DEBUG-only screenshot framing: the --show-codex launch
            // scrolls the Supernova card (last row) into view. The
            // harness captures without scrolling, so without this the
            // record text sits below the fold. No effect in release.
            if ProcessInfo.processInfo.arguments.contains("--show-codex") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    proxy.scrollTo(CodexEntry.supernova.rawValue, anchor: .top)
                }
            }
            #endif
        }
    }
}
}
