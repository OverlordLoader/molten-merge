import SwiftUI

/// Settings: theme/cosmetic equip surface (Package K — owned and
/// ember-earned themes equip here, OUTSIDE the purchase guard; the
/// old ShopView is deleted), plus Premium purchases (hidden while
/// purchases are disabled) and sound/haptics toggles. Every row is
/// live — no dead buttons.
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
                    Text("One-time purchases restore through your Apple ID. Refunded purchases are removed. Ember-earned themes equip in the Themes section below.")
                }

                }
                // Package K (other-guys r2 P0): the non-shop equip
                // surface. Removing the Shop also removed every
                // player's route to equip a theme — gold/frost were
                // reachable only by the acceptance harness. Owned and
                // ember-earned themes equip here regardless of the
                // purchase guard; ember unlocks spend Embers (earned
                // by play), never money.
                Section {
                    ForEach(equippableThemes) { theme in
                        equipThemeRow(theme)
                    }
                } header: {
                    Text("Themes")
                } footer: {
                    Text("Themes are earned by playing — Embers and weekly events. Nothing here costs real money.")
                }

                if let viewModel {
                    Section {
                        classicCosmeticRow(kind: .jar, name: "Classic Jar", viewModel: viewModel)
                        ForEach(CosmeticShopItem.all.filter { $0.kind == .jar }) { item in
                            cosmeticRow(item, viewModel: viewModel)
                        }
                        classicCosmeticRow(kind: .background, name: "Classic Background", viewModel: viewModel)
                        ForEach(CosmeticShopItem.all.filter { $0.kind == .background }) { item in
                            cosmeticRow(item, viewModel: viewModel)
                        }
                    } header: {
                        Text("Jar & Background")
                    } footer: {
                        Text("\(viewModel.embers) Embers · Forge Rank \(viewModel.forgeRank). Earned by playing.")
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
        // Package L: swatches are the actual orb art (BlobPreviewView
        // renders the same sprite the game uses), not flat palette
        // circles — the circles drifted from the art (gold tier 5
        // yellow swatch, purple orb; r3 review).
        HStack(spacing: -8) {
            ForEach(BlobTier.allCases) { tier in
                BlobPreviewView(tier: tier, theme: theme, size: 24,
                                proportionalAnchor: .prism).equatable()
                    .overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 1))
            }
        }
        .fixedSize()
    }

    // MARK: - Equip rows (Package K)

    /// Classic + ember-earned themes always; App Store themes only
    /// when already owned (unowned ones stay in Premium, hidden
    /// while purchases are disabled — never an "Unavailable" row).
    private var equippableThemes: [BlobTheme] {
        BlobTheme.allCases.filter {
            $0 == .classic || $0.isEmberEarned || store.isThemeOwned($0)
        }
    }

    private func cosmeticItem(for theme: BlobTheme) -> CosmeticShopItem? {
        CosmeticShopItem.all.first { $0.theme == theme }
    }

    private func equipThemeRow(_ theme: BlobTheme) -> some View {
        let item = cosmeticItem(for: theme)
        let owned = store.isThemeOwned(theme)
            || (item.map { viewModel?.ownedCosmetics.contains($0.id) ?? false } ?? false)
        let selected = store.selectedTheme == theme
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(theme.displayName) Theme")
                    .font(.headline)
                    .foregroundColor(.primary)
                themeSwatches(theme)
                Text(theme.tagline)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if selected {
                Label("Equipped", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.green)
            } else if owned {
                Button("Equip") {
                    SoundManager.shared.play(.click)
                    Haptics.selection()
                    if let item, let viewModel,
                       viewModel.ownedCosmetics.contains(item.id) {
                        _ = viewModel.equipCosmetic(item)
                    } else {
                        store.selectTheme(theme)
                    }
                }
                .font(.subheadline.weight(.semibold))
            } else if let item, item.isBuyable, let viewModel {
                if viewModel.forgeRank < item.requiredRank {
                    Text("Rank \(item.requiredRank)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.secondary)
                } else {
                    Button {
                        SoundManager.shared.play(.click)
                        Haptics.selection()
                        if viewModel.buyCosmetic(item) {
                            _ = viewModel.equipCosmetic(item)
                        }
                    } label: {
                        Label("\(item.emberCost)", systemImage: "flame.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .disabled(viewModel.embers < item.emberCost)
                    .accessibilityLabel("Unlock \(theme.displayName) for \(item.emberCost) Embers")
                }
            } else if let item {
                Text("Complete \(item.eventWeek?.title ?? "the weekly event")")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.vertical, 4)
    }

    private func classicCosmeticRow(kind: CosmeticKind, name: String,
                                    viewModel: GameViewModel) -> some View {
        let equipped = kind == .jar
            ? viewModel.equippedJarID == nil
            : viewModel.equippedBackgroundID == nil
        return HStack {
            Text(name).foregroundColor(.primary)
            Spacer()
            if equipped {
                Label("Equipped", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.green)
            } else {
                Button("Equip") {
                    SoundManager.shared.play(.click)
                    Haptics.selection()
                    viewModel.unequipCosmetic(kind: kind)
                }
                .font(.subheadline.weight(.semibold))
            }
        }
    }

    private func cosmeticRow(_ item: CosmeticShopItem,
                             viewModel: GameViewModel) -> some View {
        let owned = viewModel.ownedCosmetics.contains(item.id)
        let equipped = item.kind == .jar
            ? viewModel.equippedJarID == item.id
            : viewModel.equippedBackgroundID == item.id
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).foregroundColor(.primary)
                Text(item.blurb)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            if equipped {
                Label("Equipped", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.green)
            } else if owned {
                Button("Equip") {
                    SoundManager.shared.play(.click)
                    Haptics.selection()
                    _ = viewModel.equipCosmetic(item)
                }
                .font(.subheadline.weight(.semibold))
            } else if viewModel.forgeRank < item.requiredRank {
                Text("Rank \(item.requiredRank)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.secondary)
            } else {
                Button {
                    SoundManager.shared.play(.click)
                    Haptics.selection()
                    if viewModel.buyCosmetic(item) {
                        _ = viewModel.equipCosmetic(item)
                    }
                } label: {
                    Label("\(item.emberCost)", systemImage: "flame.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .disabled(viewModel.embers < item.emberCost)
                .accessibilityLabel("Unlock \(item.name) for \(item.emberCost) Embers")
            }
        }
        .padding(.vertical, 2)
    }
}
