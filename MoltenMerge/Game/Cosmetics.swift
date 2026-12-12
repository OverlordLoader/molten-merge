import Foundation
import UIKit

// MARK: - Restore the Forge (MATCH 11)

/// One piece of the Forge scene, bought with Embers once the rank is
/// reached. Every piece is visible in the Forge sheet and raises the
/// furnace glow behind the jar during play. Restoring all six is the
/// Forge Restored achievement.
struct ForgePiece: Identifiable {
    let id: String
    let name: String
    let emberCost: Int
    let requiredRank: Int
    let blurb: String

    static let all: [ForgePiece] = [
        ForgePiece(id: "piece-furnace-mouth", name: "Furnace Mouth", emberCost: 150, requiredRank: 1,
                   blurb: "Rebuild the furnace mouth — the fire breathes again."),
        ForgePiece(id: "piece-anvil", name: "Anvil", emberCost: 200, requiredRank: 2,
                   blurb: "A solid anvil for the smith's work."),
        ForgePiece(id: "piece-bellows", name: "Bellows", emberCost: 250, requiredRank: 3,
                   blurb: "Pump air into the coals; the glow deepens."),
        ForgePiece(id: "piece-lantern", name: "Hanging Lantern", emberCost: 300, requiredRank: 4,
                   blurb: "A lantern over the workbench."),
        ForgePiece(id: "piece-crucible", name: "Crucible", emberCost: 400, requiredRank: 5,
                   blurb: "A fresh crucible, ready for the pour."),
        ForgePiece(id: "piece-chandelier", name: "Shard Chandelier", emberCost: 500, requiredRank: 7,
                   blurb: "Prism shards catch the light overhead."),
    ]

    static func byID(_ id: String) -> ForgePiece? {
        all.first { $0.id == id }
    }
}

// MARK: - Cosmetic shop (MATCH 12)

/// Which backdrop the jar plays against. Equipping a shop background swaps
/// the scene's gradient and furnace glow; Classic is the default.
enum ForgeBackgroundStyle: String {
    case classic
    case emberGlow
    case prismHall
}

enum CosmeticKind: String {
    case jar
    case background
    case skin

    var label: String {
        switch self {
        case .jar: return "Jar"
        case .background: return "Background"
        case .skin: return "Orb skin"
        }
    }
}

/// One cosmetic. Everything here is bought or earned with Embers — never
/// with real money, never a loot box, never gameplay. Rank gates mirror
/// ForgeUnlock for the five rank items (a test pins them equal). The two
/// event skins are NOT buyable: they unlock only by completing their
/// week's event set.
struct CosmeticShopItem: Identifiable {
    let id: String
    let name: String
    let kind: CosmeticKind
    let emberCost: Int
    let requiredRank: Int
    let blurb: String
    /// Non-nil for event-only skins: the week whose set unlocks this item.
    let eventWeek: WeeklyTheme?

    var isBuyable: Bool { eventWeek == nil }

    /// Orb-skin items map to a BlobTheme case when equipped.
    var theme: BlobTheme? {
        switch id {
        case "skin-molten-gold": return .moltenGold
        case "skin-emberflare": return .emberflare
        case "skin-frostbite": return .frostbite
        default: return nil
        }
    }

    static let all: [CosmeticShopItem] = [
        CosmeticShopItem(id: "jar-ember", name: "Ember Jar", kind: .jar, emberCost: 150, requiredRank: 2,
                         blurb: "A jar lined with banked coals.", eventWeek: nil),
        CosmeticShopItem(id: "jar-frost", name: "Frost Jar", kind: .jar, emberCost: 300, requiredRank: 4,
                         blurb: "Cold glass, same hot merges.", eventWeek: nil),
        CosmeticShopItem(id: "background-ember-glow", name: "Ember Glow", kind: .background,
                         emberCost: 200, requiredRank: 3,
                         blurb: "The forge burns brighter behind the jar.", eventWeek: nil),
        CosmeticShopItem(id: "background-prism-hall", name: "Prism Hall", kind: .background,
                         emberCost: 500, requiredRank: 7,
                         blurb: "The forge at full radiance.", eventWeek: nil),
        CosmeticShopItem(id: "skin-molten-gold", name: "Molten Gold", kind: .skin, emberCost: 250, requiredRank: 5,
                         blurb: "Every orb poured in gold glass.", eventWeek: nil),
        CosmeticShopItem(id: "skin-emberflare", name: "Emberflare", kind: .skin, emberCost: 0, requiredRank: 1,
                         blurb: "Ember Week's limited skin — complete the week's set to earn it.",
                         eventWeek: .ember),
        CosmeticShopItem(id: "skin-frostbite", name: "Frostbite", kind: .skin, emberCost: 0, requiredRank: 1,
                         blurb: "Frost Week's limited skin — complete the week's set to earn it.",
                         eventWeek: .frost),
    ]

    static func byID(_ id: String) -> CosmeticShopItem? {
        all.first { $0.id == id }
    }
}

// MARK: - Equipped-cosmetic mapping (view model -> scene)

enum Cosmetics {
    /// Jar outline tint for the equipped jar, or nil for Classic.
    static func jarTint(forEquippedJarID id: String?) -> UIColor? {
        switch id {
        case "jar-ember": return UIColor(red: 1.0, green: 0.55, blue: 0.2, alpha: 0.5)
        case "jar-frost": return UIColor(red: 0.6, green: 0.85, blue: 1.0, alpha: 0.5)
        default: return nil
        }
    }

    /// Backdrop style for the equipped background, or Classic.
    static func backgroundStyle(forEquippedBackgroundID id: String?) -> ForgeBackgroundStyle {
        switch id {
        case "background-ember-glow": return .emberGlow
        case "background-prism-hall": return .prismHall
        default: return .classic
        }
    }
}
