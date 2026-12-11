import SwiftUI

/// Settings: Remove Ads purchase, theme shop (Sakura / Nebula), Restore
/// Purchases, and sound/haptics toggles. Every row is live — no dead buttons.
struct SettingsView: View {
    @EnvironmentObject var store: StoreManager
    @Environment(\.dismiss) private var dismiss
    @State private var showError = false
    /// The game view model, for the Reduce Motion toggle (Package H,
    /// review B1). Nil when presented without a game (the toggle hides).
    var viewModel: GameViewModel? = nil

    var body: some View {
        NavigationStack {
            List {
                if StoreManager.purchasesEnabled {
                Section {
                    removeAdsRow
                    ForEach(BlobTheme.appStoreThemes) { theme in
                        themeRow(theme)
                    }
                } header: {
                    Text("Premium")
                } footer: {
                    Text("One-time purchases restore through your Apple ID. Refunded purchases are removed. Ember-earned themes (Molten Gold, Emberflare, Frostbite) live in the Forge shop, not here.")
                }

                }
                Section("Preferences") {
                    Toggle("Sound Effects", isOn: Binding(
                        get: { SoundManager.shared.enabled },
                        set: { SoundManager.shared.enabled = $0 }
                    ))
                    Toggle("Haptics", isOn: Binding(
                        get: { Haptics.enabled },
                        set: { Haptics.enabled = $0 }
                    ))
                    // Package H (review B1): in-app Reduce Motion.
                    // Follows the system switch until changed here;
                    // once set, the toggle rules. Takes effect
                    // immediately (the setter re-applies to
                    // GlassRenderer + the scene).
                    if let viewModel {
                        Toggle("Reduce Motion", isOn: Binding(
                            get: { viewModel.effectiveReduceMotion },
                            set: { viewModel.reduceMotionOverride = $0 }
                        ))
                    }
                }

                if StoreManager.purchasesEnabled {
                Section {
                    Button("Restore Purchases") {
                        Task { await store.restorePurchases() }
                    }
                    .disabled(store.purchaseInProgress)
                } footer: {
                    Text("Already bought Remove Ads or a theme on another device? Restore them here.")
                }

                }
                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0")
                            .foregroundColor(.secondary)
                    }
                    Text("Match two glass orbs to grow through Spark, Ember, Flame, Ruby, Violet and Prism. Merge two Prisms for a Supernova. Keep the pile below the danger line.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await store.requestProducts()
            }
            .onChange(of: store.lastError) { _, newValue in
                showError = newValue != nil
            }
            .alert("Store", isPresented: $showError) {
                Button("OK", role: .cancel) {
                    store.lastError = nil
                }
            } message: {
                Text(store.lastError ?? "Something went wrong.")
            }
        }
    }

    // MARK: - Rows

    private var removeAdsRow: some View {
        Button {
            guard !store.removeAds, !store.purchaseInProgress,
                  let product = store.removeAdsProduct else { return }
            SoundManager.shared.play(.click)
            Task { await store.purchase(product) }
        } label: {
            HStack {
                Image(systemName: "nosign")
                    .foregroundColor(Palette.premium.swiftUIColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remove Ads")
                        .foregroundColor(.primary)
                    Text("No more interstitials or reward prompts")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if store.removeAds {
                    Label("Owned", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.green)
                } else if let product = store.removeAdsProduct {
                    Text(product.displayPrice)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Palette.premium.swiftUIColor)
                } else {
                    Text("Unavailable")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .disabled(store.removeAds || store.purchaseInProgress || store.removeAdsProduct == nil)
    }

    private func themeRow(_ theme: BlobTheme) -> some View {
        let owned = store.isThemeOwned(theme)
        let selected = store.selectedTheme == theme
        return Button {
            SoundManager.shared.play(.click)
            Haptics.selection()
            if owned {
                store.selectTheme(theme)
            } else if let product = store.themeProduct(theme), !store.purchaseInProgress {
                Task { await store.purchase(product) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(theme.displayName) Theme")
                    .font(.headline)
                    .foregroundColor(.primary)
                // Name and description get the full row width. A separate
                // status line avoids compressing "Selected" into fragments.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        themeSwatches(theme)
                        Spacer(minLength: 8)
                        themeStatus(theme, owned: owned, selected: selected)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        themeSwatches(theme)
                        themeStatus(theme, owned: owned, selected: selected)
                    }
                }
                Text(theme.tagline)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .disabled(!owned && (store.purchaseInProgress || store.themeProduct(theme) == nil))
    }

    @ViewBuilder
    private func themeStatus(_ theme: BlobTheme, owned: Bool, selected: Bool) -> some View {
        if selected {
            Label("Selected", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.green)
        } else if owned {
            Text("Select")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Palette.score.swiftUIColor)
        } else if let product = store.themeProduct(theme) {
            Text(product.displayPrice)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Palette.premium.swiftUIColor)
        } else {
            Text("Unavailable")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.secondary)
        }
    }

    private func themeSwatches(_ theme: BlobTheme) -> some View {
        HStack(spacing: -8) {
            ForEach(BlobTier.allCases) { tier in
                Circle()
                    .fill(theme.swiftUIColor(for: tier))
                    .frame(width: 24, height: 24)
                    .overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 1))
            }
        }
        .fixedSize()
    }
}
