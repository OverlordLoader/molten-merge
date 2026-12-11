import Foundation
import Combine
import StoreKit

/// StoreKit 2 purchases for Molten Merge. Everything goes through Apple — no
/// external billing, no web links. Works offline for owned entitlements
/// (persisted locally); purchases themselves need a network connection.
///
/// Products (must match App Store Connect exactly):
/// - app.moltenmerge.game.removeads ..... non-consumable $4.99 — Remove Ads
/// - app.moltenmerge.game.theme.sakura .. non-consumable $1.99 — Sakura Theme
/// - app.moltenmerge.game.theme.nebula .. non-consumable $1.99 — Nebula Theme
final class StoreManager: ObservableObject {
    /// Standing constraint (Henry): purchases disabled. Global guard —
    /// no product loading, no purchase, no restore anywhere until
    /// Henry explicitly enables it. Entitlement reads still work.
    static let purchasesEnabled = false
    static let shared = StoreManager()

    // Product IDs — these MUST match the products created in App Store Connect.
    static let removeAdsID = "app.moltenmerge.game.removeads"
    static let sakuraThemeID = "app.moltenmerge.game.theme.sakura"
    static let nebulaThemeID = "app.moltenmerge.game.theme.nebula"

    static let allProductIDs = [removeAdsID, sakuraThemeID, nebulaThemeID]

    @Published private(set) var removeAds = false
    @Published private(set) var ownedThemeIDs: Set<String> = []
    /// Ember-earned themes (Molten Gold, Emberflare, Frostbite): owned by
    /// playing, never bought. Persisted separately from IAP themes so a
    /// refund/revocation pass can never touch them.
    @Published private(set) var emberOwnedThemeIDs: Set<String> = []
    @Published private(set) var selectedThemeID: String = BlobTheme.classic.rawValue
    @Published private(set) var products: [Product] = []
    @Published var purchaseInProgress = false
    @Published var lastError: String?

    private var updateListener: Task<Void, Error>?
    @MainActor private var entitlementRevisions: [String: UInt64] = [:]
    @MainActor private var refreshRequest: UInt64 = 0
    @MainActor private var revokedTransactionIDs = Set<UInt64>()

    struct EntitlementRefresh {
        let request: UInt64
        let revisions: [String: UInt64]
        let revokedIDs: Set<UInt64>
    }

    private enum Keys {
        static let removeAds = "moltenmerge.store.removeAds"
        static let ownedThemes = "moltenmerge.store.ownedThemes"
        static let emberThemes = "moltenmerge.store.emberThemes"
        static let selectedTheme = "moltenmerge.store.selectedTheme"
        static let revokedTransactions = "moltenmerge.store.revokedTransactions"
    }

    private init() {
        let d = UserDefaults.standard
        removeAds = d.bool(forKey: Keys.removeAds)
        ownedThemeIDs = Set(d.stringArray(forKey: Keys.ownedThemes) ?? [])
        emberOwnedThemeIDs = Set(d.stringArray(forKey: Keys.emberThemes) ?? [])
        let saved = d.string(forKey: Keys.selectedTheme) ?? BlobTheme.classic.rawValue
        selectedThemeID = ownedThemeIDs.contains(saved) || emberOwnedThemeIDs.contains(saved)
            || saved == BlobTheme.classic.rawValue
            ? saved : BlobTheme.classic.rawValue
        // Listen for transactions that complete outside the app
        // (e.g. approved on another device, Ask to Buy, refunds).
        updateListener = Task.detached { [weak self] in
            for await result in Transaction.updates {
                await self?.handleUpdate(result)
            }
        }
        if !AcceptanceMode.enabled {
            Task {
                for await result in Transaction.unfinished { await handleUpdate(result) }
            }
            Task { await refreshEntitlements() }
        }
    }

    var selectedTheme: BlobTheme {
        BlobTheme(rawValue: selectedThemeID) ?? .classic
    }

    func isThemeOwned(_ theme: BlobTheme) -> Bool {
        theme == .classic || ownedThemeIDs.contains(theme.rawValue)
            || emberOwnedThemeIDs.contains(theme.rawValue)
    }

    /// Marks an Ember-earned theme owned (shop purchase or weekly-event
    /// reward). Only for themes with isEmberEarned; IAP themes go through
    /// verified transactions and never use this path.
    func unlockEmberTheme(_ theme: BlobTheme) {
        guard theme.isEmberEarned else { return }
        emberOwnedThemeIDs.insert(theme.rawValue)
        UserDefaults.standard.set(Array(emberOwnedThemeIDs), forKey: Keys.emberThemes)
    }

    /// Removes an Ember-earned theme (acceptance-test cleanup). Not used
    /// by the game itself: earned themes are never taken away.
    func revokeEmberTheme(_ theme: BlobTheme) {
        emberOwnedThemeIDs.remove(theme.rawValue)
        UserDefaults.standard.set(Array(emberOwnedThemeIDs), forKey: Keys.emberThemes)
        if !isThemeOwned(selectedTheme) { selectTheme(.classic) }
    }

    /// Selects an owned theme (Classic is always owned). No-op for locked themes.
    func selectTheme(_ theme: BlobTheme) {
        guard isThemeOwned(theme) else { return }
        selectedThemeID = theme.rawValue
        UserDefaults.standard.set(theme.rawValue, forKey: Keys.selectedTheme)
    }

    // MARK: - Products

    @MainActor
    func requestProducts() async {
        guard Self.purchasesEnabled, !AcceptanceMode.enabled else { return }
        do {
            products = try await Product.products(for: Self.allProductIDs)
            lastError = products.isEmpty ? "The store is unavailable right now. You can keep playing and try again later." : nil
        } catch {
            lastError = "Couldn't load store products. Check your connection and try again."
        }
    }

    func product(for id: String) -> Product? {
        products.first { $0.id == id }
    }

    var removeAdsProduct: Product? { product(for: Self.removeAdsID) }

    func themeProduct(_ theme: BlobTheme) -> Product? {
        guard let id = theme.productID else { return nil }
        return product(for: id)
    }

    // MARK: - Purchase

    @MainActor
    func purchase(_ product: Product) async {
        guard Self.purchasesEnabled, !purchaseInProgress else { return }
        purchaseInProgress = true
        defer { purchaseInProgress = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                try await handleVerified(verification)
                lastError = nil
            case .userCancelled, .pending:
                break // no error to show; pending resolves via Transaction.updates
            @unknown default:
                break
            }
        } catch {
            lastError = "Purchase failed. Please try again."
        }
    }

    @MainActor
    func restorePurchases() async {
        guard Self.purchasesEnabled, !purchaseInProgress else { return }
        purchaseInProgress = true
        defer { purchaseInProgress = false }
        lastError = nil
        do {
            try await AppStore.sync()
            await refreshEntitlements()
        } catch {
            lastError = "Couldn't reach the App Store. Check your connection and try again."
        }
    }

    // MARK: - Verification & entitlements

    private func handleUpdate(_ result: VerificationResult<Transaction>) async {
        do {
            try await handleVerified(result)
        } catch {
            // Unverified transactions are ignored — never grant on them.
        }
    }

    private func handleVerified(_ verification: VerificationResult<Transaction>) async throws {
        switch verification {
        case .verified(let transaction):
            let active = transaction.revocationDate == nil && !transaction.isUpgraded
                && (transaction.expirationDate.map { $0 > Date() } ?? true)
            if active {
                await applyVerifiedEntitlement(productID: transaction.productID, transactionID: transaction.id)
            } else {
                // A refund for an older transaction must not revoke a later repurchase.
                // Exclude that specific transaction even if Apple's snapshot still includes it.
                await recordRevocation(productID: transaction.productID, transactionID: transaction.id)
                await refreshEntitlements()
            }
            await transaction.finish()
        case .unverified:
            throw StoreError.failedVerification
        }
    }

    @MainActor
    func applyVerifiedEntitlement(productID: String, transactionID: UInt64) {
        loadRevocationCache()
        guard !revokedTransactionIDs.contains(transactionID) else { return }
        applyEntitlement(productID: productID, active: true)
    }

    @MainActor
    func applyEntitlement(productID: String, active: Bool) {
        entitlementRevisions[productID, default: 0] += 1
        switch productID {
        case Self.removeAdsID:
            removeAds = active
            UserDefaults.standard.set(active, forKey: Keys.removeAds)
        case Self.sakuraThemeID:
            if active { ownedThemeIDs.insert(BlobTheme.sakura.rawValue) }
            else { ownedThemeIDs.remove(BlobTheme.sakura.rawValue) }
            UserDefaults.standard.set(Array(ownedThemeIDs), forKey: Keys.ownedThemes)
        case Self.nebulaThemeID:
            if active { ownedThemeIDs.insert(BlobTheme.nebula.rawValue) }
            else { ownedThemeIDs.remove(BlobTheme.nebula.rawValue) }
            UserDefaults.standard.set(Array(ownedThemeIDs), forKey: Keys.ownedThemes)
        default:
            break
        }
        if !isThemeOwned(selectedTheme) { selectTheme(.classic) }
    }

    /// Re-reads current entitlements (covers restores and refunds).
    /// A revoked Remove Ads (refund) brings ads back; a revoked theme is
    /// un-owned and un-selected.
    @MainActor
    func recordRevocation(productID: String, transactionID: UInt64) {
        loadRevocationCache()
        revokedTransactionIDs.insert(transactionID)
        UserDefaults.standard.set(revokedTransactionIDs.map(String.init), forKey: Keys.revokedTransactions)
        entitlementRevisions[productID, default: 0] += 1
    }

    @MainActor
    private func loadRevocationCache() {
        let saved = UserDefaults.standard.stringArray(forKey: Keys.revokedTransactions) ?? []
        revokedTransactionIDs.formUnion(saved.compactMap { UInt64($0) })
    }

    @MainActor
    func beginEntitlementRefresh() -> EntitlementRefresh {
        loadRevocationCache()
        refreshRequest += 1
        return EntitlementRefresh(request: refreshRequest, revisions: entitlementRevisions,
                                  revokedIDs: revokedTransactionIDs)
    }

    @MainActor
    func applyEntitlementSnapshot(removeAds: Bool, themes: Set<String>, refresh: EntitlementRefresh) {
        // Only the most recently requested snapshot may commit. A transaction
        // delivered while it was loading wins for its own product; unrelated
        // products still reconcile (e.g. a theme refund during an ad purchase).
        guard refresh.request == refreshRequest else { return }
        for productID in Self.allProductIDs {
            guard refresh.revisions[productID, default: 0] == entitlementRevisions[productID, default: 0] else { continue }
            let active: Bool
            switch productID {
            case Self.removeAdsID: active = removeAds
            case Self.sakuraThemeID: active = themes.contains(BlobTheme.sakura.rawValue)
            default: active = themes.contains(BlobTheme.nebula.rawValue)
            }
            applyEntitlement(productID: productID, active: active)
        }
    }

    @MainActor
    func refreshEntitlements() async {
        let refresh = beginEntitlementRefresh()
        var entitledRemoveAds = false
        var entitledThemes = Set<String>()
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               !refresh.revokedIDs.contains(transaction.id),
               transaction.revocationDate == nil, !transaction.isUpgraded,
               transaction.expirationDate.map({ $0 > Date() }) ?? true {
                switch transaction.productID {
                case Self.removeAdsID:
                    entitledRemoveAds = true
                case Self.sakuraThemeID:
                    entitledThemes.insert(BlobTheme.sakura.rawValue)
                case Self.nebulaThemeID:
                    entitledThemes.insert(BlobTheme.nebula.rawValue)
                default:
                    break
                }
            }
        }
        applyEntitlementSnapshot(removeAds: entitledRemoveAds, themes: entitledThemes, refresh: refresh)
    }
}

enum StoreError: Error {
    case failedVerification
}
