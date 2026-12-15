import SwiftUI
import UIKit

// MARK: - Molten Merge design kit (Dec 15, 2026)
//
// Henry's call: a flat generated image does nothing — the game needs an
// exact, reproducible design that levels and variants can be built on.
// This file is that design as DATA: tokens (palette / gradients /
// shadows / type / spacing / radii), component parameter structs, and
// texture-slot definitions. The SwiftUI components live in
// Views/DesignKitViews.swift; the SpriteKit claw lives in
// GlassRenderer.dropperContents. Every surface (HUD, tools, tier
// strip, backdrop, claw) renders from a LevelVariant — a new level or
// event is new parameters, never new art or new layout code.
//
// Locked anchors this kit must never move (Package P geometry):
// HUD total 82pt below the safe area, footer 94pt, jar interior /
// mouth / floor / dropY exactly as MergeScene.layoutJar computes
// them, claw half-width 44pt, claw top at dropY + 0.88r + 26.
// The kit restyles inside those anchors; it does not resize them.

// MARK: - Theme kind

/// The three design-kit palette families. BlobTheme has six cases;
/// the kit maps them onto three chrome families (sakura / nebula /
/// emberflare keep the classic brass chrome — their orbs carry the
/// theme, the forge stays the forge).
enum DesignThemeKind: String, CaseIterable {
    case classic
    case gold
    case frost

    init(theme: BlobTheme) {
        switch theme {
        case .moltenGold: self = .gold
        case .frostbite: self = .frost
        case .classic, .sakura, .nebula, .emberflare: self = .classic
        }
    }
}

// MARK: - Palette tokens

/// One chrome palette. All colours are hex tokens so a variant can
/// override a single role (e.g. an event banner tint) without forking
/// the palette. SwiftUI and UIKit accessors are derived, never stored.
struct DesignPalette: Equatable {
    var ink: UInt32          // deepest backdrop / plate shadow colour
    var panelTop: UInt32     // plate gradient, top
    var panelBottom: UInt32  // plate gradient, bottom
    var brassLight: UInt32   // bevel highlight edge
    var brassMid: UInt32     // bevel / border
    var brassDark: UInt32    // bevel shadow edge
    var accent: UInt32       // score / chain / ready glow
    var accentSoft: UInt32   // labels, secondary emphasis
    var danger: UInt32       // rush segment, danger, hot chain
    var text: UInt32         // primary value text
    var muted: UInt32        // secondary label text
    var furnace: UInt32      // furnace glow core
    var banner: UInt32       // banner cloth
    var bannerTrim: UInt32   // banner trim / emblem

    static let classic = DesignPalette(
        ink: 0x0B0705, panelTop: 0x2A1D12, panelBottom: 0x120B07,
        brassLight: 0xF2C063, brassMid: 0xB07C2E, brassDark: 0x5C3D14,
        accent: 0xFFB53A, accentSoft: 0xE8A33D, danger: 0xC93A1E,
        text: 0xFFF6E8, muted: 0xC9B299, furnace: 0xFF7A1A,
        banner: 0x6E1420, bannerTrim: 0xE8A33D)

    static let gold = DesignPalette(
        ink: 0x0D0803, panelTop: 0x33200C, panelBottom: 0x170D04,
        brassLight: 0xFFE08A, brassMid: 0xD9A441, brassDark: 0x7A5518,
        accent: 0xFFC94D, accentSoft: 0xF2C063, danger: 0xD94F1E,
        text: 0xFFF9EA, muted: 0xD8BE8F, furnace: 0xFF9A1F,
        banner: 0x7A4A08, bannerTrim: 0xFFE08A)

    static let frost = DesignPalette(
        ink: 0x050B14, panelTop: 0x14263D, panelBottom: 0x081120,
        brassLight: 0xCDEBFF, brassMid: 0x6FA8D8, brassDark: 0x2C4E73,
        accent: 0x7FD4FF, accentSoft: 0xA8DCFF, danger: 0xFF7A5C,
        text: 0xF2FAFF, muted: 0xA9C4DC, furnace: 0x5CC8FF,
        banner: 0x14365E, bannerTrim: 0xCDEBFF)

    static func palette(for kind: DesignThemeKind) -> DesignPalette {
        switch kind {
        case .classic: return .classic
        case .gold: return .gold
        case .frost: return .frost
        }
    }

    func color(_ hex: UInt32) -> Color { Color(hex: hex) }
    func uiColor(_ hex: UInt32) -> UIColor { UIColor(hex: hex) }
}

// MARK: - Gradient / shadow / type / spacing tokens

struct DesignShadow: Equatable {
    var colorHex: UInt32
    var opacity: Double
    var radius: CGFloat
    var x: CGFloat
    var y: CGFloat
}

enum DesignTokens {
    // Spacing (points). The HUD/footer totals are locked anchors.
    static let hudHeight: CGFloat = 82
    static let hudRow1Height: CGFloat = 48
    static let hudRow2Height: CGFloat = 30
    static let hudTopPadding: CGFloat = 2
    static let hudRowGap: CGFloat = 2
    static let hudOuterPadding: CGFloat = 12
    static let hudSpacing: CGFloat = 6
    static let footerHeight: CGFloat = 94
    static let toolPlateHeight: CGFloat = 52
    static let tierStripHeight: CGFloat = 34

    // Radii / bevels.
    static let plateCornerRadius: CGFloat = 12
    static let octagonCut: CGFloat = 14
    static let pillCornerRadius: CGFloat = 15
    static let bevelWidth: CGFloat = 1.5

    // Type scale (points, rounded design for values).
    static let labelSize: CGFloat = 10
    static let scoreSize: CGFloat = 21
    static let segmentValueSize: CGFloat = 16
    static let chainSize: CGFloat = 15
    static let toolNameSize: CGFloat = 17
    static let toolStateSize: CGFloat = 9
    static let bannerSize: CGFloat = 10

    static func plateShadow(_ palette: DesignPalette) -> DesignShadow {
        DesignShadow(colorHex: palette.ink, opacity: 0.65, radius: 6, x: 0, y: 3)
    }
    static func readyGlow(_ palette: DesignPalette) -> DesignShadow {
        DesignShadow(colorHex: palette.accent, opacity: 0.55, radius: 8, x: 0, y: 0)
    }
    static func chainGlow(_ palette: DesignPalette) -> DesignShadow {
        DesignShadow(colorHex: palette.danger, opacity: 0.6, radius: 8, x: 0, y: 0)
    }

    /// Brass bevel gradient: light at the top edge, dark at the
    /// bottom — the same ramp the claw's metal uses, so chrome and
    /// mechanism read as one material.
    static func brassGradient(_ palette: DesignPalette) -> LinearGradient {
        LinearGradient(
            colors: [Color(hex: palette.brassLight),
                     Color(hex: palette.brassMid),
                     Color(hex: palette.brassDark)],
            startPoint: .top, endPoint: .bottom)
    }

    /// Dark glass plate gradient (HUD segments, tool plates).
    static func glassGradient(_ palette: DesignPalette) -> LinearGradient {
        LinearGradient(
            colors: [Color(hex: palette.panelTop),
                     Color(hex: palette.panelBottom)],
            startPoint: .top, endPoint: .bottom)
    }

    /// Bevelled plate fill: glass with a warm centre lift, so a plate
    /// reads as a raised casting instead of a flat rectangle (the
    /// Dec 15 defect: flat tan / flat tools).
    static func bevelGradient(_ palette: DesignPalette) -> LinearGradient {
        LinearGradient(
            colors: [Color(hex: palette.panelTop),
                     Color(hex: palette.brassDark).opacity(0.55),
                     Color(hex: palette.panelBottom)],
            startPoint: .top, endPoint: .bottom)
    }

    /// Rush / danger segment fill.
    static func dangerGradient(_ palette: DesignPalette) -> LinearGradient {
        LinearGradient(
            colors: [Color(hex: palette.danger).opacity(0.85),
                     Color(hex: palette.panelBottom)],
            startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - Texture slots

/// A named place a painted texture may replace the procedural
/// rendering. `size` is the design size in points the texture is
/// authored for; `anchor` is the unit anchor the component pins it
/// by. Resolution order: explicit UIImage override, then the asset
/// catalog name, then nil — and nil always means the procedural
/// fallback renders. No slot is required to have art; the kit is
/// complete without any.
struct DesignTextureSlot {
    var name: String
    var size: CGSize
    var anchor: UnitPoint
    var assetName: String?
    var overrideImage: UIImage?

    func resolveImage() -> UIImage? {
        if let overrideImage { return overrideImage }
        guard let assetName else { return nil }
        return UIImage(named: assetName)
    }

    var hasArt: Bool { resolveImage() != nil }

    static let clawPlate = DesignTextureSlot(
        name: "claw-plate", size: CGSize(width: 88, height: 64),
        anchor: .center, assetName: "design-claw-plate", overrideImage: nil)
    static let hudPlate = DesignTextureSlot(
        name: "hud-plate", size: CGSize(width: 369, height: 48),
        anchor: .center, assetName: "design-hud-plate", overrideImage: nil)
    static let toolPlate = DesignTextureSlot(
        name: "tool-plate", size: CGSize(width: 121, height: 52),
        anchor: .center, assetName: "design-tool-plate", overrideImage: nil)
    static let backdropBanner = DesignTextureSlot(
        name: "backdrop-banner", size: CGSize(width: 72, height: 168),
        anchor: .top, assetName: "design-backdrop-banner", overrideImage: nil)
    static let backdropFurnace = DesignTextureSlot(
        name: "backdrop-furnace", size: CGSize(width: 150, height: 210),
        anchor: .bottomLeading, assetName: "design-backdrop-furnace",
        overrideImage: nil)
    /// The shipped Batch 1 forge painting, used as the backdrop base
    /// layer under the procedural furnace / banner / bench. This is
    /// the one slot with art today; every other slot falls back.
    static let backdropBase = DesignTextureSlot(
        name: "backdrop-base", size: CGSize(width: 393, height: 852),
        anchor: .center, assetName: "background-forge", overrideImage: nil)

    static let all: [DesignTextureSlot] = [
        .clawPlate, .hudPlate, .toolPlate,
        .backdropBanner, .backdropFurnace, .backdropBase,
    ]
}

// MARK: - Component parameters

/// SpriteKit claw parameters. Geometry invariants (asserted in
/// NativeAcceptance): prongCount == 4, halfWidth <= 44 (the locked
/// claw span), topOffset <= 26 above the held orb's display radius
/// (the HUD clearance contract in MergeScene.layoutJar).
struct ClawParams: Equatable {
    var prongCount: Int = 4
    var halfWidth: CGFloat = 44
    var topOffset: CGFloat = 26
    var postWidth: CGFloat = 10
    var mountWidth: CGFloat = 52
    var mountHeight: CGFloat = 12
    var hubRadius: CGFloat = 11
    var prongWidth: CGFloat = 7
    var gripScale: CGFloat = 0.88   // held orb display scale (locked)
    var textureSlot: String = DesignTextureSlot.clawPlate.name

    static let standard = ClawParams()
}

/// HUD bar parameters. The bar is one fused plate (score | best |
/// rush segments with brass dividers), a NEXT plate, pause and gear
/// plates, and the CHAIN pill in row 2. Heights sum to the locked
/// 82pt HUD anchor.
struct HUDParams: Equatable {
    var row1Height: CGFloat = DesignTokens.hudRow1Height
    var row2Height: CGFloat = DesignTokens.hudRow2Height
    var outerPadding: CGFloat = DesignTokens.hudOuterPadding
    var spacing: CGFloat = DesignTokens.hudSpacing
    var nextPlateWidth: CGFloat = 56
    var buttonPlateWidth: CGFloat = 36
    /// Fused segment proportions (score : best : rush).
    var scoreWeight: CGFloat = 1.18
    var bestWeight: CGFloat = 1.0
    var rushWeight: CGFloat = 0.92
    var chainThreshold: Int = 2
    var chainPillWidth: CGFloat = 118
    var textureSlot: String = DesignTextureSlot.hudPlate.name

    var totalHeight: CGFloat {
        DesignTokens.hudTopPadding + row1Height
            + DesignTokens.hudRowGap + row2Height
    }

    /// Segment widths for a screen width, after outer padding, the
    /// NEXT plate, pause + gear plates, and inter-plate spacing.
    /// The acceptance text-fit check measures against these exact
    /// widths, so the view and the check cannot drift.
    func segmentWidths(screenWidth: CGFloat)
        -> (score: CGFloat, best: CGFloat, rush: CGFloat) {
        // Minus 2 for the two 1pt brass dividers between segments.
        let fused = screenWidth - 2 * outerPadding - nextPlateWidth
            - 2 * buttonPlateWidth - 3 * spacing - 2
        let total = scoreWeight + bestWeight + rushWeight
        return (fused * scoreWeight / total,
                fused * bestWeight / total,
                fused * rushWeight / total)
    }

    func chainPillVisible(chain: Int) -> Bool { chain >= chainThreshold }

    static let standard = HUDParams()
}

enum ToolPlateState: String, Equatable {
    case ready
    case locked
    case used
    case pressed

    /// Live state from run bookkeeping. Pressed is transient and
    /// layered on ready by the button style, never stored here.
    static func live(earned: Bool, used: Bool) -> ToolPlateState {
        if used { return .used }
        return earned ? .ready : .locked
    }
}

struct ToolParams: Equatable {
    var plateHeight: CGFloat = DesignTokens.toolPlateHeight
    var octagonCut: CGFloat = DesignTokens.octagonCut
    var spacing: CGFloat = 5
    var sideInset: CGFloat = 10
    var textureSlot: String = DesignTextureSlot.toolPlate.name

    func plateWidth(screenWidth: CGFloat) -> CGFloat {
        (screenWidth - 2 * sideInset - 2 * spacing) / 3
    }

    static let standard = ToolParams()
}

/// Tier strip parameters: large orbs on a brass rail with chevrons.
/// Diameters grow with the tier (the Dec 15 defect was tiny orbs
/// through proportional sqrt scaling — Prism rendered ~19pt). The
/// strip stays inside the locked 34pt footer band.
struct TierStripParams: Equatable {
    var stripHeight: CGFloat = DesignTokens.tierStripHeight
    var orbDiameters: [CGFloat] = [20, 22, 24, 26, 28, 30]
    var chevronSize: CGFloat = 10
    var spacing: CGFloat = 3

    func diameter(for tier: BlobTier) -> CGFloat {
        orbDiameters[min(tier.rawValue, orbDiameters.count - 1)]
    }

    /// Total strip content width (label + orbs + chevrons + spacing),
    /// asserted to fit the narrowest phone (360pt) in acceptance.
    func contentWidth(labelWidth: CGFloat) -> CGFloat {
        let orbs = orbDiameters.reduce(0, +)
        let chevrons = CGFloat(max(0, orbDiameters.count - 1)) * chevronSize
        let gaps = CGFloat(orbDiameters.count * 2) * spacing
        return labelWidth + orbs + chevrons + gaps + 20
    }

    static let standard = TierStripParams()
}

/// Procedural forge backdrop parameters: furnace glow on the left,
/// banner on the right (variant tint + text), workbench along the
/// bottom, vignette over everything. Parameterised by theme/level —
/// an event variant changes bannerTintHex / bannerText / intensity
/// and nothing else.
struct BackdropParams: Equatable {
    var bannerText: String = "MOLTEN\nFORGE"
    var bannerTintHex: UInt32? = nil   // nil = palette banner colour
    var furnaceIntensity: CGFloat = 0.75  // 0...1, Forge pieces raise it
    var benchHeight: CGFloat = 128
    var vignetteAlpha: CGFloat = 0.62
    var showFurnace: Bool = true
    var showBanner: Bool = true
    var showBench: Bool = true
    var baseImageOpacity: CGFloat = 0.5

    static let standard = BackdropParams()
}

// MARK: - Staging values (variant proof)

/// The live values a staged variant renders with. In production the
/// HUD/tools read the view model; a staged variant (DEBUG launch
/// argument) substitutes these so a capture proves the components
/// with known values — same components, parameters only.
struct DesignStagingValues: Equatable {
    var score: Int
    var best: Int
    var rushBest: Int
    var chain: Int
    var nextTier: BlobTier
    var currentTier: BlobTier
    /// Tool states by tool raw value ("shuffle" / "swap" / "bomb").
    var toolStates: [String: ToolPlateState]

    func state(for tool: JarTool) -> ToolPlateState {
        toolStates[tool.rawValue] ?? .locked
    }
}

// MARK: - Level variant

/// One reproducible level/event look: theme + palette + every
/// component's parameters + staging values. Building a level is
/// writing one of these; the components never change.
struct LevelVariant: Equatable {
    var id: String
    var name: String
    var theme: BlobTheme
    var palette: DesignPalette
    var claw: ClawParams = .standard
    var hud: HUDParams = .standard
    var tools: ToolParams = .standard
    var tierStrip: TierStripParams = .standard
    var backdrop: BackdropParams = .standard
    var staging: DesignStagingValues

    var kind: DesignThemeKind { DesignThemeKind(theme: theme) }

    static let classic = LevelVariant(
        id: "classic", name: "Classic Forge", theme: .classic,
        palette: .classic,
        backdrop: BackdropParams(bannerText: "MOLTEN\nFORGE"),
        staging: DesignStagingValues(
            score: 189_440, best: 189_440, rushBest: 72_300, chain: 8,
            nextTier: .ember, currentTier: .star,
            toolStates: ["shuffle": .ready, "swap": .ready, "bomb": .locked]))

    static let gold = LevelVariant(
        id: "gold", name: "Golden Forge", theme: .moltenGold,
        palette: .gold,
        backdrop: BackdropParams(bannerText: "GOLDEN\nFORGE",
                                 furnaceIntensity: 0.9),
        staging: DesignStagingValues(
            score: 96_210, best: 121_000, rushBest: 48_900, chain: 5,
            nextTier: .flame, currentTier: .ruby,
            toolStates: ["shuffle": .ready, "swap": .used, "bomb": .locked]))

    static let frost = LevelVariant(
        id: "frost", name: "Frost Forge", theme: .frostbite,
        palette: .frost,
        backdrop: BackdropParams(bannerText: "FROST\nFORGE",
                                 furnaceIntensity: 0.55),
        staging: DesignStagingValues(
            score: 54_780, best: 88_400, rushBest: 31_200, chain: 3,
            nextTier: .spark, currentTier: .flame,
            toolStates: ["shuffle": .locked, "swap": .ready, "bomb": .ready]))

    /// Event variant proof: same components, parameters only —
    /// banner tint/text, HUD values, mixed tool states, chain x8.
    static let emberFestival = LevelVariant(
        id: "ember-festival", name: "Ember Festival", theme: .classic,
        palette: {
            var palette = DesignPalette.classic
            palette.banner = 0x8C1D04
            palette.bannerTrim = 0xFFC94D
            palette.accent = 0xFF8A1E
            return palette
        }(),
        backdrop: BackdropParams(bannerText: "EMBER\nFESTIVAL",
                                 bannerTintHex: 0x8C1D04,
                                 furnaceIntensity: 1.0),
        staging: DesignStagingValues(
            score: 212_650, best: 212_650, rushBest: 90_100, chain: 8,
            nextTier: .ruby, currentTier: .star,
            toolStates: ["shuffle": .used, "swap": .ready, "bomb": .ready]))

    static let all: [LevelVariant] = [.classic, .gold, .frost, .emberFestival]

    /// The live (non-staged) variant for the player's selected theme,
    /// equipped background, and restored Forge pieces. Banner text
    /// follows the run context; everything else is the theme family.
    static func live(theme: BlobTheme,
                     backgroundStyle: ForgeBackgroundStyle,
                     glowLevel: Int,
                     bannerText: String) -> LevelVariant {
        let kind = DesignThemeKind(theme: theme)
        var variant: LevelVariant
        switch kind {
        case .gold: variant = .gold
        case .frost: variant = .frost
        case .classic: variant = .classic
        }
        variant.theme = theme
        variant.backdrop.bannerText = bannerText
        // Restored Forge pieces stoke the furnace; the Ember Glow
        // background burns brighter, Prism Hall cools the vignette.
        let base: CGFloat = backgroundStyle == .emberGlow ? 0.85 : 0.65
        variant.backdrop.furnaceIntensity =
            min(1, base + 0.05 * CGFloat(min(max(glowLevel, 0), 6)))
        if backgroundStyle == .prismHall {
            variant.backdrop.vignetteAlpha = 0.45
            variant.backdrop.bannerTintHex = 0x3D2A6E
        }
        return variant
    }

    /// DEBUG staging route: --show-design-kit-<id> launch arguments,
    /// the same mechanism as the other --show-* captures.
    var stagingArgument: String { "--show-design-kit-\(id)" }

    static func staged(from arguments: [String]) -> LevelVariant? {
        all.first { arguments.contains($0.stagingArgument) }
    }
}

enum DesignKit {
    /// The staged variant for this launch, if any. DEBUG only — a
    /// release build never stages, whatever the arguments say.
    static var stagedVariant: LevelVariant? {
        #if DEBUG
        return LevelVariant.staged(from: ProcessInfo.processInfo.arguments)
        #else
        return nil
        #endif
    }
}
