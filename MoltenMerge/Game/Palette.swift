import SwiftUI
import SpriteKit

// MARK: - Color helpers

extension UIColor {
    convenience init(hex: UInt32) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }

    func darkened(_ amount: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: max(r - amount, 0), green: max(g - amount, 0),
                       blue: max(b - amount, 0), alpha: a)
    }

    func lightened(_ amount: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: min(r + amount, 1), green: min(g + amount, 1),
                       blue: min(b + amount, 1), alpha: a)
    }

    /// Returns this color with its hue shifted by `amount` (0–1, wraps).
    /// Used by the chromatic merge burst (Package H, review A3-17).
    func shiftedHue(by amount: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return self }
        var newH = h + amount
        if newH > 1 { newH -= 1 } else if newH < 0 { newH += 1 }
        return UIColor(hue: newH, saturation: s, brightness: b, alpha: a)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0)
    }
}

// MARK: - UI accent palette

/// Candy-bright accents for HUD text, buttons, and popups. The blobs
/// themselves get their colors from BlobTheme, not from here.
struct AccentColor: Identifiable, Equatable, Hashable {
    let id: Int
    let name: String
    let hex: UInt32

    var swiftUIColor: Color { Color(hex: hex) }
    var skColor: SKColor { SKColor(hex: hex) }
    var darkSK: SKColor { SKColor(hex: hex).darkened(0.30) }
    var lightSK: SKColor { SKColor(hex: hex).lightened(0.38) }
}

enum Palette {
    static let all: [AccentColor] = [
        AccentColor(id: 0, name: "Cherry", hex: 0xFF3B5C),
        AccentColor(id: 1, name: "Tangerine", hex: 0xFF8A00),
        AccentColor(id: 2, name: "Lemon", hex: 0xFFD60A),
        AccentColor(id: 3, name: "Lime", hex: 0x7ED957),
        AccentColor(id: 4, name: "Mint", hex: 0x00C2A8),
        AccentColor(id: 5, name: "Sky", hex: 0x3AB6FF),
        AccentColor(id: 6, name: "Blueberry", hex: 0x5B5FE9),
        AccentColor(id: 7, name: "Grape", hex: 0xA259FF),
        AccentColor(id: 8, name: "Bubblegum", hex: 0xFF5FD2),
        AccentColor(id: 9, name: "Lagoon", hex: 0x00B4D8),
    ]

    static func color(id: Int) -> AccentColor {
        all[id % all.count]
    }

    /// Signature accents used across the HUD. Package H (review A2-6):
    /// the 1999-flash candy set (Sky/Lemon/Cherry/Grape) is replaced by
    /// the forge set — warm amber for the hero score, bronze for best
    /// and premium, dark red for danger — and the saturated colour is
    /// left to the orbs. Charcoal 0x14100E is the forge background, not
    /// a foreground slot: as text on the dark HUD it would be
    /// illegible. `all` stays — it is still referenced by cosmetics.
    static let score = AccentColor(id: 100, name: "Amber", hex: 0xE8A33D)
    static let best = AccentColor(id: 101, name: "Bronze", hex: 0xA9743A)
    static let danger = AccentColor(id: 102, name: "Ember Red", hex: 0x8C2A1E)
    static let premium = AccentColor(id: 103, name: "Bronze", hex: 0xA9743A)
}

// MARK: - SpriteKit z-layers (Package H, review A2-12)

/// One table for the scene-level zPositions (review §4E layer table),
/// so the next "banner over the pile" regression is a compile-time
/// neighbour, not a magic-number hunt. Intra-node layering stays
/// literal: the blob core/mid/halo/spec (2/1/0/3), the claw parts
/// (2/3), the burst shard (1), and the jarNode fill/glass (−1/4) are
/// local to their own parent, not scene layers.
enum ZLayer {
    static let backdrop: CGFloat = -10
    static let backdropDim: CGFloat = -9.5
    static let backdropGlow: CGFloat = -9
    static let backdropEmber: CGFloat = -8
    static let rearJar: CGFloat = -2
    static let chainHeat: CGFloat = -1
    static let interiorDim: CGFloat = 1
    static let dangerLine: CGFloat = 41 // above front glass (40): rim band hid it at z1, capture-proven Dec 14
    static let guide: CGFloat = 1
    static let orb: CGFloat = 2
    static let pileDepth: CGFloat = 3
    static let shockwaveRing: CGFloat = 3
    static let vignette: CGFloat = 10
    static let bombRing: CGFloat = 30
    static let jarFrame: CGFloat = 40
    static let claw: CGFloat = 45
    static let chainBadge: CGFloat = 45
    static let chainBadgeLabel: CGFloat = 46
    static let popup: CGFloat = 50
}
