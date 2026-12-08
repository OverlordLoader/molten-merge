import SwiftUI

/// Collection book: every tier plus the Supernova. Discovered entries show
/// the real orb; undiscovered ones are silhouettes. First discovery pays
/// Embers (handled when the entry is discovered, not here).
struct CodexView: View {
    @ObservedObject var viewModel: GameViewModel
    @EnvironmentObject var store: StoreManager

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(CodexEntry.allCases) { entry in
                    let discovered = viewModel.discoveredCodex.contains(entry.rawValue)
                    VStack(spacing: 8) {
                        if discovered {
                            // Supernova has no tier past Prism: show the
                            // Prism orb at full radiance.
                            BlobPreviewView(tier: entry.tier ?? .prism,
                                            theme: store.selectedTheme, size: 72).equatable()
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
                        Text(discovered ? "Discovered" : "First discovery +\(entry.discoveryEmbers) Embers")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(discovered ? Palette.best.swiftUIColor : .white.opacity(0.45))
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(Color(white: 0.12))
                    .cornerRadius(16)
                }
            }
            .padding(20)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Orb Codex")
    }
}
