import SwiftUI
import UIKit

// MARK: - Molten Merge design kit (painted kit-01, Dec 15, 2026)
//
// Henry's call: a flat generated image does nothing — the game needs
// an exact, reproducible design that levels and variants can be
// built on. Kit-01 is that design as painted parts: 141 transparent
// PNGs (47 ids x classic/gold/frost) in the asset catalog as
// kit-<theme>-<id>, with manifest.json as the coordinate contract
// (852x1846 frame, top-left origin, draw top-left at x,y including
// the 2px gutter, sort by z, rotate about frameAnchor). Provenance
// docs live in DesignKit/kit-01/; scripts/import-design-kit.py
// re-imports a kit revision and regenerates the tables below.
//
// The jar / held orb / NEXT orb / tier orbs are NOT kit parts: the
// game supplies the locked jar and glossy orbs byte-identical, in
// the kit's empty slots (jarBox, grip, next, tiers). Every chrome
// surface (backdrop, HUD, CHAIN pill, tools, tier rail, claw)
// renders painted parts from a LevelVariant — a new level or event
// is new parameters, never new art or new layout code. Live text
// renders over the blank plates at the manifest text positions.
//
// Anchoring (s = screenWidth / 852), r23 phase A: ONE shared
// registration (KitLayout.board) drives the scene jar, HUD band,
// footer and acceptance geometry — no per-surface fit scales.
// - Footer (tools + tier rail): frame scale, height
//   317*s (146.2pt at 393pt width). The r23 review found the old
//   94pt fit-scale rendered bottom chrome at ~64% size.
// - HUD band: 56pt at 393pt width, responsive (56*W/393); the
//   permanent TARGET/RANK/QUEST/STREAK row-2 strip is removed
//   from gameplay (rehomed to the pause overlay + Forge sheet).
// - Jar: uniform fit at locked interior H/W 1.20, sized by the
//   space between HUD band and footer with ~14pt foot clearance
//   and ~10pt claw-mount-to-HUD clearance (393x759: interior
//   302.2x362.7). Short screens shrink the jar uniformly; they
//   never squash it.
// - Backdrop furnace/wall/banner/sparks, HUD plates, CHAIN pill:
//   top-anchored, y' = y*s. Bench: bottom-anchored,
//   y' = y*s + (screenHeight - 1846*s).
// - Claw: frame scale s about the grip centre; prongs rotate about
//   their manifest frameAnchors for the held tier's ACTUAL displayed
//   diameter (r23 phase B grip registration: pose range extended
//   44...160px so every droppable tier at 360...430pt width grips
//   with nominal pad contact, no clamp gap). Aim/drop geometry and
//   clearance contracts are unchanged: held orb centre is dropY,
//   spawn point and clamps untouched. The painted post runs behind
//   the HUD plate, as in the kit frame.

// MARK: - Theme kind

/// The three painted kit families. BlobTheme has six cases; the kit
/// maps them onto three chrome families (sakura / nebula /
/// emberflare keep the classic painted chrome — their orbs carry
/// the theme, the forge stays the forge).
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

/// One chrome palette. Painted parts carry their own colour; the
/// palette drives live text (title/ink/soft/electric are the kit
/// manifest text tokens per theme), transient chrome, and the
/// procedural fallbacks.
struct DesignPalette: Equatable {
    var ink: UInt32          // deepest backdrop / plate shadow colour
    var panelTop: UInt32     // plate gradient, top (fallback chrome)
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
    var titleText: UInt32    // kit text token "title"
    var softText: UInt32     // kit text token "soft"
    var electric: UInt32     // kit text token "electric" (chain count)

    static let classic = DesignPalette(
        ink: 0x0B0705, panelTop: 0x2A1D12, panelBottom: 0x120B07,
        brassLight: 0xF2C063, brassMid: 0xB07C2E, brassDark: 0x5C3D14,
        accent: 0xFF8B22, accentSoft: 0xE8A33D, danger: 0xC93A1E,
        text: 0xFFF5DD, muted: 0xC9B299, furnace: 0xFF7A1A,
        banner: 0x8C1121, bannerTrim: 0xE8A33D,
        titleText: 0xFFE080, softText: 0xDFD5F2, electric: 0xFFBD06)

    static let gold = DesignPalette(
        ink: 0x0D0803, panelTop: 0x33200C, panelBottom: 0x170D04,
        brassLight: 0xFFE08A, brassMid: 0xD9A441, brassDark: 0x7A5518,
        accent: 0xFFB60A, accentSoft: 0xF2C063, danger: 0xD94F1E,
        text: 0xFFF8DF, muted: 0xD8BE8F, furnace: 0xFF9A1F,
        banner: 0xCA7104, bannerTrim: 0xFFE08A,
        titleText: 0xFFDB3C, softText: 0xFFE497, electric: 0xFFDB26)

    static let frost = DesignPalette(
        ink: 0x050B14, panelTop: 0x14263D, panelBottom: 0x081120,
        brassLight: 0xCDEBFF, brassMid: 0x6FA8D8, brassDark: 0x2C4E73,
        accent: 0x36D8FF, accentSoft: 0xA8DCFF, danger: 0xFF7A5C,
        text: 0xF0FCFF, muted: 0xA9C4DC, furnace: 0x5CC8FF,
        banner: 0x174FC0, bannerTrim: 0xCDEBFF,
        titleText: 0x9DEEFF, softText: 0xC4CEFF, electric: 0x8DEAFF)

    static func palette(for kind: DesignThemeKind) -> DesignPalette {
        switch kind {
        case .classic: return .classic
        case .gold: return .gold
        case .frost: return .frost
        }
    }

    /// Kit manifest text colour token -> palette hex.
    func hex(forTextToken token: String) -> UInt32 {
        switch token {
        case "title": return titleText
        case "soft": return softText
        case "electric": return electric
        default: return text   // "ink"
        }
    }

    func color(_ hex: UInt32) -> Color { Color(hex: hex) }
    func uiColor(_ hex: UInt32) -> UIColor { UIColor(hex: hex) }
}

// MARK: - Gradient / shadow / spacing tokens

struct DesignShadow: Equatable {
    var colorHex: UInt32
    var opacity: Double
    var radius: CGFloat
    var x: CGFloat
    var y: CGFloat
}

enum DesignTokens {
    // Spacing (points). HUD/footer heights are width-derived
    // (KitLayout.hudHeight / footerHeight), not fixed anchors:
    // HUD 56pt and footer 146.2pt at the 393pt reference width.
    // The kit's live text is DM Sans Bold (manifest layout.fontFile
    // DMSans_700Bold.ttf, bundled + UIAppFonts); the compositor
    // registers it as "Molten" at weight 700.
    static let kitFontName = "DMSans-Bold"
    static let kitFontFile = "DMSans_700Bold.ttf"

    // Radii / bevels for the remaining procedural chrome (pause
    // slot, Forge button, notification pill).
    static let plateCornerRadius: CGFloat = 12
    static let octagonCut: CGFloat = 14
    static let bevelWidth: CGFloat = 1.5

    static func plateShadow(_ palette: DesignPalette) -> DesignShadow {
        DesignShadow(colorHex: palette.ink, opacity: 0.65, radius: 6, x: 0, y: 3)
    }
    static func readyGlow(_ palette: DesignPalette) -> DesignShadow {
        DesignShadow(colorHex: palette.accent, opacity: 0.55, radius: 8, x: 0, y: 0)
    }
    static func chainGlow(_ palette: DesignPalette) -> DesignShadow {
        DesignShadow(colorHex: palette.danger, opacity: 0.6, radius: 8, x: 0, y: 0)
    }

    /// Brass bevel gradient for procedural chrome.
    static func brassGradient(_ palette: DesignPalette) -> LinearGradient {
        LinearGradient(
            colors: [Color(hex: palette.brassLight),
                     Color(hex: palette.brassMid),
                     Color(hex: palette.brassDark)],
            startPoint: .top, endPoint: .bottom)
    }

    /// Bevelled plate fill for procedural chrome.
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

// MARK: - Painted kit layout (manifest contract)

/// One painted part's manifest geometry, shared by all three
/// themes (only pixels differ). Coordinates are frame px, top-left
/// origin; (x, y) is where the PNG's top-left draws, gutter
/// included; anchor is the local pivot inside the PNG;
/// frameAnchor = (x + anchorX, y + anchorY) is the rotation pivot
/// in frame space.
struct KitPartSpec: Equatable {
    var id: String
    var x: CGFloat
    var y: CGFloat
    var w: CGFloat
    var h: CGFloat
    var anchorX: CGFloat
    var anchorY: CGFloat
    var frameAnchorX: CGFloat
    var frameAnchorY: CGFloat
    var z: CGFloat
    var state: String
}

/// One live-text field over a blank plate: centre, ink centre,
/// size and max width in frame px, colour token, tracking.
struct KitTextSpec: Equatable {
    var centerX: CGFloat
    var inkCenterY: CGFloat
    var sizePx: CGFloat
    var maxWidth: CGFloat
    var colorToken: String
    var trackingPx: CGFloat
}

/// Shared board geometry (see KitLayout.board). Jar values are
/// scene points (y-up, origin at content bottom-left); hudHeight
/// is measured down from the content top, footerHeight up from
/// the content bottom.
struct BoardLayout: Equatable {
    var width: CGFloat
    var height: CGFloat
    var scale: CGFloat
    var footerHeight: CGFloat
    var hudHeight: CGFloat
    var jarLeft: CGFloat
    var jarRight: CGFloat
    var interiorWidth: CGFloat
    var footY: CGFloat
    var floorY: CGFloat
    var mouthY: CGFloat
    var dangerY: CGFloat
    var dropY: CGFloat
    var footClearance: CGFloat
    var clawClearance: CGFloat
    var interiorHeight: CGFloat { mouthY - floorY }
}

enum KitLayout {
    static let frameWidth: CGFloat = 852
    static let frameHeight: CGFloat = 1846

    /// Frame scale for a screen width: s = screenWidth / 852.
    static func scale(screenWidth: CGFloat) -> CGFloat {
        screenWidth / frameWidth
    }

    static func part(_ id: String) -> KitPartSpec? {
        parts.first { $0.id == id }
    }

    /// Asset-catalog name for a painted part.
    static func imageName(theme: DesignThemeKind, id: String) -> String {
        "kit-\(theme.rawValue)-\(id)"
    }

    static func image(theme: DesignThemeKind, id: String) -> UIImage? {
        UIImage(named: imageName(theme: theme, id: id))
    }

    /// True when every painted part resolves for a theme — the
    /// painted chrome is the default; procedural rendering is the
    /// fallback only when art is missing.
    static func allPartsResolve(theme: DesignThemeKind) -> Bool {
        parts.allSatisfy { image(theme: theme, id: $0.id) != nil }
    }

    // Surface part lists, in manifest z order (draw order).
    static func backdropPartIDs(eventBanner: Bool) -> [String] {
        ["forge_furnace", "forge_wall", "forge_bench",
         eventBanner ? "forge_banner_event" : "forge_banner",
         "forge_sparks"]
    }
    static let clawPartIDs = ["claw_post", "claw_mount", "claw_left",
                              "claw_right", "claw_hub"]
    static let hudPartIDs = ["hud_next", "hud_pause", "hud_gear",
                             "hud_score", "hud_best", "hud_rush",
                             "hud_bar_rim", "hud_dividers",
                             "icon_fire", "icon_clock",
                             "icon_pause", "icon_gear"]
    static let chainPartIDs = ["hud_chain", "icon_chain"]
    static let tierPartIDs = ["tier_rail", "tier_well_1", "tier_well_2",
                              "tier_well_3", "tier_well_4", "tier_well_5",
                              "tier_well_6", "icon_chevron_1",
                              "icon_chevron_2", "icon_chevron_3",
                              "icon_chevron_4", "icon_chevron_5"]

    /// Painted plate for a tool state. Used reuses the locked
    /// plate under a dim/check overlay; pressed is a transient
    /// dim/scale over the ready plate (no separate art in the kit).
    static func toolPlateID(tool: JarTool, state: ToolPlateState) -> String {
        switch state {
        // Busy/disabled keep the painted READY plate (the tool
        // IS earned; its icon stays legible) under a runtime
        // transform — Kit 01 has no painted busy/disabled state
        // (ONE-DROP.md inventory), and borrowing the locked
        // plate would say "not earned", which is false.
        case .ready, .pressed, .busy, .disabled:
            return "tool_\(tool.rawValue)_ready"
        case .locked, .used: return "tool_\(tool.rawValue)_locked"
        }
    }

    /// Painted glyph for a tool state. Locked substitutes the
    /// padlock (authored at the Shuffle centre; callers shift it
    /// by the tool-centre difference, per the kit README).
    static func toolIconID(tool: JarTool, state: ToolPlateState) -> String {
        state == .locked ? "icon_lock" : "icon_\(tool.rawValue)"
    }

    /// Tool plate centres in frame px (manifest layout.tools).
    static func toolCenterX(_ tool: JarTool) -> CGFloat {
        switch tool {
        case .shuffle: return 183.5
        case .swap: return 425.5
        case .bomb: return 670.5
        }
    }

    // Bottom chrome group (tools + tier rail) frame bounds.
    static let bottomGroupTopPx: CGFloat = 1469
    static let bottomGroupBottomPx: CGFloat = 1786
    static var bottomGroupHeightPx: CGFloat {
        bottomGroupBottomPx - bottomGroupTopPx
    }

    /// Footer height at frame scale: the 317px bottom group
    /// (tools + tier rail) at s = screenWidth / 852. 146.2pt at
    /// 393pt width, 160.0pt at 430, 139.5pt at 375.
    static func footerHeight(screenWidth: CGFloat) -> CGFloat {
        bottomGroupHeightPx * scale(screenWidth: screenWidth)
    }

    /// HUD band height: 56pt at the 393pt reference width,
    /// responsive with width (61.3pt at 430, 53.4pt at 375).
    /// The painted plate row (114px) fits inside it at every
    /// width: 114*s <= 56*W/393, with the slack split as padding.
    static func hudHeight(screenWidth: CGFloat) -> CGFloat {
        56 * screenWidth / 393
    }

    // Board solve constants (r23 phase A candidate, Codex r23):
    // foot-to-footer clearance, claw-mount-to-HUD clearance, the
    // existing 36pt drop offset, locked interior H/W, and the
    // painted mount top above the grip centre (grip y339 -
    // mount y173 = 166px).
    // r24 re-derivation (Codex r24 P2-1), measured on the
    // locked v17 frame itself (852x1846, values converted at
    // 393/852): the held orb's bottom clears the rim top by
    // 80px = 36.9pt; the jar foot nearly touches the footer
    // plates (~2px = 0.9pt); the claw mount rises INTO the HUD
    // band (mount top above the HUD bottom edge). The r23
    // constants (foot 14, claw 10, drop 36) bought clearances
    // v17 does not have and paid for them with jar size and a
    // 22pt rim gap. New budget: foot 4 (still 4x v17's), claw
    // 0 (mount stops at the HUD bottom edge; v17 overlaps
    // further, our HUD plates are opaque so 0 is the safe
    // bound), drop 51 — which also returns ~4pt of interior
    // width (306 vs 302). Rim gap for the largest droppable
    // (Ruby, displayed radius 31.68): 51 - 31.68 + 17.7 rim
    // inset (measured: rim top sits 17.7pt below mouthY in
    // captures) = 37.0pt vs v17's 36.9.
    // r25 correction (Codex r25 P2): the r24 rim inset was
    // measured to the rim's FRONT lip; the painted rim's back
    // top actually sits ABOVE mouthY by 0.0133 x spriteH
    // (GlassRenderer.jarSpriteGeometry: rim top at image
    // y 0.013, spriteH = interiorH / 0.8016) = +6.1pt at the
    // reference interior — so the r24 gap landed at ~13pt,
    // not 37. True budget for v17's 36.9pt back-edge gap:
    // dropOffset = 36.9 + 31.68 (Ruby displayed radius)
    // + 6.1 (rim above mouth) = 74.7 -> 75. The 24pt is
    // funded the way v17 funds it: its mount pipe rises
    // INTO the HUD band behind the plates (mount top above
    // the HUD bottom edge), so clawClearance goes to -20
    // (mount hidden behind the opaque HUD plates, never
    // above the band), and footClearance 4 -> 2 (v17: 0.9).
    static let footClearance: CGFloat = 2
    static let clawClearance: CGFloat = -20
    static let dropOffset: CGFloat = 75
    static let jarAspect: CGFloat = 1.20
    static let mountRisePx: CGFloat = 166
    /// Locked jar foot band below the interior floor (art px at
    /// interior scale interiorWidth/709).
    static let jarFootBandPx: CGFloat = 135
    static let jarInteriorPx: CGFloat = 709

    /// The one shared board registration for a content size
    /// (safe-area points, y-up scene space for jar values).
    /// Interior width is the smaller of the width cap (existing
    /// side-margin rule) and the height cap that keeps H/W 1.20
    /// with the clearances above; on phone heights the height
    /// cap binds, so the jar shrinks uniformly instead of
    /// squashing. HUD/footer/chrome read the same numbers.
    static func board(width: CGFloat, height: CGFloat) -> BoardLayout {
        let s = scale(screenWidth: width)
        let footer = footerHeight(screenWidth: width)
        let hud = hudHeight(screenWidth: width)
        let mouthMax = height - hud - clawClearance - dropOffset
            - mountRisePx * s
        let heightCap = (mouthMax - footer - footClearance)
            / (jarAspect + jarFootBandPx / jarInteriorPx)
        let widthCap = width - 2 * max(30, width * 0.0965)
        let interior = min(widthCap, heightCap)
        let footY = footer + footClearance
        let floorY = footY + jarFootBandPx * interior / jarInteriorPx
        let mouthY = floorY + jarAspect * interior
        let dropY = mouthY + dropOffset
        return BoardLayout(
            width: width, height: height, scale: s,
            footerHeight: footer, hudHeight: hud,
            jarLeft: (width - interior) / 2,
            jarRight: (width + interior) / 2,
            interiorWidth: interior,
            footY: footY, floorY: floorY, mouthY: mouthY,
            dangerY: mouthY - 54, dropY: dropY,
            footClearance: footY - footer,
            clawClearance: (height - hud) - (dropY + mountRisePx * s))
    }

    /// Physical tool plate rect in frame px (manifest
    /// layout.tools centre + size; excludes glow/spill, per the
    /// kit README hit-testing guidance). The three rects are
    /// disjoint (15px / 18px gaps); the PNG rects overlap.
    static func toolHitRectPx(_ tool: JarTool) -> CGRect {
        switch tool {
        case .shuffle: return CGRect(x: 69, y: 1492, width: 229, height: 127)
        case .swap: return CGRect(x: 313, y: 1492, width: 225, height: 127)
        case .bomb: return CGRect(x: 556, y: 1492, width: 229, height: 127)
        }
    }

    /// Pause/gear hit rects in frame px: manifest occupied
    /// bounds, clipped at the centre midpoint (x 767.75) so the
    /// two targets are disjoint (raw bounds overlap by 8px).
    static let pauseHitRectPx = CGRect(x: 686, y: 80, width: 81.75, height: 85)
    static let gearHitRectPx = CGRect(x: 767.75, y: 80, width: 81.25, height: 85)

    /// CHAIN pill placement: manifest position (left) unless the
    /// aim column is in the left half, where the fixed pill
    /// covered the claw mount (r23 P2) — then it mirrors to the
    /// right edge. Returns the frame-px x offset to add to the
    /// pill parts/text (0 = manifest, 551 = mirrored: pill
    /// x 1...301 -> 552...852).
    static func chainPillOffsetPx(aimX: CGFloat, screenWidth: CGFloat) -> CGFloat {
        aimX < screenWidth / 2 ? frameWidth - 301 : 0
    }

    /// Bottom-anchored y for a part at frame scale:
    /// y' = y*s + (screenHeight - 1846*s).
    static func bottomAnchoredY(_ part: KitPartSpec, scale s: CGFloat,
                                screenHeight: CGFloat) -> CGFloat {
        part.y * s + (screenHeight - frameHeight * s)
    }

    // MARK: Claw grip pose (claw-guide.md, extended r23 phase B)

    /// Supported grip diameter range in frame px. The kit guide
    /// tested 78...112px; the pose formula itself is exact for
    /// any diameter whose pad point stays on the shoulder circle
    /// (|41 - d/2| <= hypot(15, 104)), so the range extends to
    /// cover every droppable tier's displayed diameter
    /// (tier radius x 2 x 0.88 gripScale) at phone widths:
    /// Spark 24.64pt = 58.3px at 360pt width, 48.8px at 430;
    /// Ruby 63.36pt = 150.0px at 360, 125.5px at 430. Inside
    /// this range the grip diameter EQUALS the displayed orb
    /// diameter — pads register on the orb equator (nominal gap
    /// 0), instead of the old clamp leaving Spark ~5.7pt of free
    /// space per side and tucking Ruby's pads under the orb.
    static let gripDiameterRange: ClosedRange<CGFloat> = 44...160

    /// Grip diameter in frame px for a held orb display diameter
    /// in points at frame scale s: the displayed diameter itself,
    /// clamped only to the supported pose range above.
    static func gripDiameterPx(displayDiameter: CGFloat,
                               scale s: CGFloat) -> CGFloat {
        min(max(displayDiameter / s, gripDiameterRange.lowerBound),
            gripDiameterRange.upperBound)
    }

    /// Nominal pad gap per side in points for a held orb: half
    /// the difference between the grip span and the displayed
    /// orb diameter. 0 = pads on the equator; positive = loose,
    /// negative = pads tucked under the orb. Acceptance asserts
    /// |gap| <= 0.5pt for every droppable tier at 360/393/430.
    static func gripPadGapPt(displayDiameter: CGFloat,
                             scale s: CGFloat) -> CGFloat {
        (gripDiameterPx(displayDiameter: displayDiameter, scale: s) * s
            - displayDiameter) / 2
    }

    /// Prong pose for a grip diameter: rotation about each
    /// shoulder frameAnchor plus the seated orb centre Y in frame
    /// px. Angles are SpriteKit zRotations (y-up): the guide's
    /// canvas angles are clockwise-positive in y-down space, so
    /// left = +a, right = -a here. Formula from claw-guide.md:
    /// a = asin((41 - d/2) / hypot(15, 104)) + atan2(15, 104),
    /// orbY = 235 + 104*cos(a) + 15*sin(a). By construction the
    /// pad contact point lands at (centre +/- d/2, orbY) — the
    /// orb equator — for every d in gripDiameterRange, which is
    /// what makes the extended range a registration, not a guess.
    static func gripPose(diameterPx: CGFloat,
                         angleOffset: CGFloat = 0)
        -> (leftAngle: CGFloat, rightAngle: CGFloat, orbCenterY: CGFloat) {
        let d = min(max(diameterPx, gripDiameterRange.lowerBound),
                    gripDiameterRange.upperBound)
        let a = asin((41 - d / 2) / hypot(15, 104)) + atan2(15, 104)
        return (leftAngle: a + angleOffset,
                rightAngle: -a - angleOffset,
                orbCenterY: 235 + 104 * cos(a) + 15 * sin(a))
    }

    /// Per-theme grip calibration (Codex r24 P2-2): the pose
    /// formula registers the NOMINAL pad point from the claw
    /// guide, which the classic and frost paintings follow
    /// (frost Spark capture: pad tips measured 1px from the
    /// orb edge). The gold painting's prongs are longer and
    /// their tips stop ~9 frame px short of the orb (native
    /// crops, CI 49607113935) — a closing offset of 0.065 rad
    /// moves the tip ~9px at the gold prong's ~135px lever.
    /// Classic/frost/emerald chrome keeps 0.
    /// Bounded gold calibration (r28 item 3, replacing the r24
    /// "any positive offset" acceptance): the gold painting's
    /// prong tips stop ~9 frame px short of the nominal pad
    /// point (native crops, CI 49607113935). At the gold
    /// prong's ~135 frame px lever, closing that gap needs
    /// 9/135 = 0.0667 rad. The justified range 0.050...0.080
    /// rad moves the tip 6.8...10.8 frame px — it must close
    /// most of the measured 9px shortfall but must NOT exceed
    /// it by more than ~2px, or the pads would penetrate the
    /// orb painting instead of touching it. The nominal value
    /// sits at the measured centre of that range.
    static let goldGripOffsetNominal: CGFloat = 0.065
    static let goldGripOffsetRange: ClosedRange<CGFloat> = 0.050...0.080
    /// Gold prong lever length in frame px (shoulder anchor to
    /// pad tip in the painted claw_left/claw_right parts).
    static let goldGripLeverPx: CGFloat = 135
    /// Tip travel in frame px for a closing offset.
    static func goldGripTipTravelPx(offset: CGFloat) -> CGFloat {
        offset * goldGripLeverPx
    }

    static func gripAngleOffset(
        for kind: DesignThemeKind) -> CGFloat {
        kind == .gold ? goldGripOffsetNominal : 0
    }
}

// BEGIN GENERATED KIT TABLE (scripts/import-design-kit.py; do not hand-edit)
extension KitLayout {
    static let parts: [KitPartSpec] = [
        KitPartSpec(id: "forge_furnace", x: -2, y: -2, w: 430, h: 1391, anchorX: 2, anchorY: 2, frameAnchorX: 0, frameAnchorY: 0, z: 1, state: "base"),
        KitPartSpec(id: "forge_wall", x: 424, y: -2, w: 430, h: 1391, anchorX: 428, anchorY: 2, frameAnchorX: 852, frameAnchorY: 0, z: 2, state: "base"),
        KitPartSpec(id: "forge_bench", x: -2, y: 1385, w: 856, h: 463, anchorX: 428, anchorY: 72, frameAnchorX: 426, frameAnchorY: 1457, z: 3, state: "base"),
        KitPartSpec(id: "forge_banner", x: 698, y: 157, w: 156, h: 296, anchorX: 85, anchorY: 27, frameAnchorX: 783, frameAnchorY: 184, z: 6, state: "standard"),
        KitPartSpec(id: "forge_banner_event", x: 698, y: 157, w: 156, h: 296, anchorX: 85, anchorY: 27, frameAnchorX: 783, frameAnchorY: 184, z: 6, state: "event"),
        KitPartSpec(id: "forge_sparks", x: 13, y: 37, w: 828, h: 1811, anchorX: -13, anchorY: -37, frameAnchorX: 0, frameAnchorY: 0, z: 7, state: "base"),
        KitPartSpec(id: "claw_post", x: 393, y: -2, w: 65, h: 195, anchorX: 32.5, anchorY: 2, frameAnchorX: 425.5, frameAnchorY: 0, z: 20, state: "base"),
        KitPartSpec(id: "claw_mount", x: 375, y: 173, w: 101, h: 114, anchorX: 50.5, anchorY: 11, frameAnchorX: 425.5, frameAnchorY: 184, z: 21, state: "base"),
        KitPartSpec(id: "claw_left", x: 326, y: 212, w: 72, h: 151, anchorX: 58.5, anchorY: 23, frameAnchorX: 384.5, frameAnchorY: 235, z: 22, state: "base"),
        KitPartSpec(id: "claw_right", x: 453, y: 212, w: 72, h: 151, anchorX: 13.5, anchorY: 23, frameAnchorX: 466.5, frameAnchorY: 235, z: 23, state: "base"),
        KitPartSpec(id: "claw_hub", x: 408, y: 195, w: 35, h: 66, anchorX: 17.5, anchorY: 33, frameAnchorX: 425.5, frameAnchorY: 228, z: 24, state: "base"),
        KitPartSpec(id: "hud_next", x: 569, y: 56, w: 129, h: 136, anchorX: 64.5, anchorY: 67.5, frameAnchorX: 633.5, frameAnchorY: 123.5, z: 40, state: "base"),
        KitPartSpec(id: "hud_pause", x: 684, y: 78, w: 90, h: 89, anchorX: 45, anchorY: 44, frameAnchorX: 729, frameAnchorY: 122, z: 40, state: "base"),
        KitPartSpec(id: "hud_gear", x: 762, y: 78, w: 89, h: 89, anchorX: 44.5, anchorY: 44, frameAnchorX: 806.5, frameAnchorY: 122, z: 40, state: "base"),
        KitPartSpec(id: "hud_chain", x: 1, y: 199, w: 300, h: 104, anchorX: 150, anchorY: 51.5, frameAnchorX: 151, frameAnchorY: 250.5, z: 40, state: "base"),
        KitPartSpec(id: "tool_shuffle_ready", x: 41, y: 1469, w: 285, h: 181, anchorX: 142.5, anchorY: 86.5, frameAnchorX: 183.5, frameAnchorY: 1555.5, z: 40, state: "ready"),
        KitPartSpec(id: "tool_shuffle_locked", x: 41, y: 1469, w: 285, h: 181, anchorX: 142.5, anchorY: 86.5, frameAnchorX: 183.5, frameAnchorY: 1555.5, z: 40, state: "locked"),
        KitPartSpec(id: "tool_swap_ready", x: 285, y: 1469, w: 281, h: 181, anchorX: 140.5, anchorY: 86.5, frameAnchorX: 425.5, frameAnchorY: 1555.5, z: 40, state: "ready"),
        KitPartSpec(id: "tool_swap_locked", x: 285, y: 1469, w: 281, h: 181, anchorX: 140.5, anchorY: 86.5, frameAnchorX: 425.5, frameAnchorY: 1555.5, z: 40, state: "locked"),
        KitPartSpec(id: "tool_bomb_ready", x: 528, y: 1469, w: 285, h: 181, anchorX: 142.5, anchorY: 86.5, frameAnchorX: 670.5, frameAnchorY: 1555.5, z: 40, state: "ready"),
        KitPartSpec(id: "tool_bomb_locked", x: 528, y: 1469, w: 285, h: 181, anchorX: 142.5, anchorY: 86.5, frameAnchorX: 670.5, frameAnchorY: 1555.5, z: 40, state: "locked"),
        KitPartSpec(id: "tier_rail", x: 44, y: 1644, w: 764, h: 142, anchorX: 382, anchorY: 68.5, frameAnchorX: 426, frameAnchorY: 1712.5, z: 40, state: "base"),
        KitPartSpec(id: "hud_score", x: 14, y: 67, w: 233, h: 114, anchorX: 115.5, anchorY: 57, frameAnchorX: 129.5, frameAnchorY: 124, z: 41, state: "base"),
        KitPartSpec(id: "hud_best", x: 243, y: 67, w: 171, h: 114, anchorX: 85.5, anchorY: 57, frameAnchorX: 328.5, frameAnchorY: 124, z: 41, state: "base"),
        KitPartSpec(id: "hud_rush", x: 410, y: 67, w: 163, h: 114, anchorX: 82.5, anchorY: 57, frameAnchorX: 492.5, frameAnchorY: 124, z: 41, state: "base"),
        KitPartSpec(id: "hud_bar_rim", x: -2, y: 51, w: 594, h: 151, anchorX: 295.5, anchorY: 73, frameAnchorX: 293.5, frameAnchorY: 124, z: 44, state: "base"),
        KitPartSpec(id: "tier_well_1", x: 97, y: 1681, w: 66, h: 66, anchorX: 33, anchorY: 33, frameAnchorX: 130, frameAnchorY: 1714, z: 45, state: "base"),
        KitPartSpec(id: "tier_well_2", x: 206, y: 1676, w: 72, h: 72, anchorX: 36, anchorY: 36, frameAnchorX: 242, frameAnchorY: 1712, z: 45, state: "base"),
        KitPartSpec(id: "tier_well_3", x: 320, y: 1674, w: 74, h: 74, anchorX: 37, anchorY: 37, frameAnchorX: 357, frameAnchorY: 1711, z: 45, state: "base"),
        KitPartSpec(id: "tier_well_4", x: 433, y: 1672, w: 80, h: 80, anchorX: 40, anchorY: 40, frameAnchorX: 473, frameAnchorY: 1712, z: 45, state: "base"),
        KitPartSpec(id: "tier_well_5", x: 549, y: 1666, w: 90, h: 90, anchorX: 45, anchorY: 45, frameAnchorX: 594, frameAnchorY: 1711, z: 45, state: "base"),
        KitPartSpec(id: "tier_well_6", x: 674, y: 1659, w: 98, h: 98, anchorX: 49, anchorY: 49, frameAnchorX: 723, frameAnchorY: 1708, z: 45, state: "base"),
        KitPartSpec(id: "hud_dividers", x: 241, y: 75, w: 175, h: 99, anchorX: 88, anchorY: 49, frameAnchorX: 329, frameAnchorY: 124, z: 46, state: "base"),
        KitPartSpec(id: "icon_pause", x: 710, y: 102, w: 38, h: 43, anchorX: 19, anchorY: 19.5, frameAnchorX: 729, frameAnchorY: 121.5, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_gear", x: 782, y: 100, w: 48, h: 47, anchorX: 24, anchorY: 21.5, frameAnchorX: 806, frameAnchorY: 121.5, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_chain", x: 31, y: 220, w: 62, h: 62, anchorX: 31, anchorY: 31, frameAnchorX: 62, frameAnchorY: 251, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_fire", x: 427, y: 72, w: 46, h: 49, anchorX: 23, anchorY: 24, frameAnchorX: 450, frameAnchorY: 96, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_clock", x: 427, y: 116, w: 44, h: 49, anchorX: 22, anchorY: 23, frameAnchorX: 449, frameAnchorY: 139, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_shuffle", x: 150, y: 1506, w: 72, h: 58, anchorX: 36, anchorY: 27, frameAnchorX: 186, frameAnchorY: 1533, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_swap", x: 393, y: 1505, w: 66, h: 60, anchorX: 33, anchorY: 28, frameAnchorX: 426, frameAnchorY: 1533, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_bomb", x: 644, y: 1498, w: 57, h: 71, anchorX: 28, anchorY: 35, frameAnchorX: 672, frameAnchorY: 1533, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_lock", x: 160, y: 1507, w: 47, h: 56, anchorX: 23.5, anchorY: 26, frameAnchorX: 183.5, frameAnchorY: 1533, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_chevron_1", x: 173, y: 1698, w: 26, h: 34, anchorX: 13, anchorY: 15, frameAnchorX: 186, frameAnchorY: 1713, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_chevron_2", x: 288, y: 1698, w: 26, h: 34, anchorX: 13, anchorY: 15, frameAnchorX: 301, frameAnchorY: 1713, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_chevron_3", x: 403, y: 1698, w: 26, h: 34, anchorX: 13, anchorY: 15, frameAnchorX: 416, frameAnchorY: 1713, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_chevron_4", x: 520, y: 1698, w: 26, h: 34, anchorX: 13, anchorY: 15, frameAnchorX: 533, frameAnchorY: 1713, z: 68, state: "overlay"),
        KitPartSpec(id: "icon_chevron_5", x: 646, y: 1698, w: 26, h: 34, anchorX: 13, anchorY: 15, frameAnchorX: 659, frameAnchorY: 1713, z: 68, state: "overlay"),
    ]
    static let textFields: [String: KitTextSpec] = [
        "SCORE": KitTextSpec(centerX: 126, inkCenterY: 95, sizePx: 26, maxWidth: 111, colorToken: "title", trackingPx: 0.85),
        "score": KitTextSpec(centerX: 130, inkCenterY: 143, sizePx: 46, maxWidth: 199, colorToken: "ink", trackingPx: 0.1),
        "BEST": KitTextSpec(centerX: 328, inkCenterY: 97, sizePx: 24, maxWidth: 93, colorToken: "soft", trackingPx: 1.45),
        "best": KitTextSpec(centerX: 330, inkCenterY: 139, sizePx: 32, maxWidth: 145, colorToken: "soft", trackingPx: 0.2),
        "mode": KitTextSpec(centerX: 508, inkCenterY: 97, sizePx: 27, maxWidth: 85, colorToken: "title", trackingPx: 1),
        "timer": KitTextSpec(centerX: 515, inkCenterY: 140, sizePx: 35, maxWidth: 89, colorToken: "ink", trackingPx: 2.5),
        "NEXT": KitTextSpec(centerX: 633, inkCenterY: 94, sizePx: 23, maxWidth: 80, colorToken: "ink", trackingPx: 1.65),
        "CHAIN": KitTextSpec(centerX: 143, inkCenterY: 250, sizePx: 32, maxWidth: 103, colorToken: "ink", trackingPx: 0.65),
        "chain": KitTextSpec(centerX: 231, inkCenterY: 250, sizePx: 45, maxWidth: 62, colorToken: "electric", trackingPx: 0),
        "shuffle": KitTextSpec(centerX: 186, inkCenterY: 1579, sizePx: 32, maxWidth: 174, colorToken: "ink", trackingPx: 0.14),
        "swap": KitTextSpec(centerX: 426, inkCenterY: 1582, sizePx: 32, maxWidth: 159, colorToken: "ink", trackingPx: 0.35),
        "bomb": KitTextSpec(centerX: 672, inkCenterY: 1579, sizePx: 32, maxWidth: 170, colorToken: "ink", trackingPx: 0.35),
    ]
    /// Tier well slots: (centerX, centerY, orbDiameterPx).
    static let tierSlots: [(CGFloat, CGFloat, CGFloat)] = [(130, 1714, 54), (242, 1712, 60), (357, 1711, 62), (473, 1712, 69), (594, 1711, 79), (723, 1708, 87)]
    static let gripSlot = (x: CGFloat(425.5), y: CGFloat(339), diameter: CGFloat(112))
    static let nextSlot = (x: CGFloat(632), y: CGFloat(138), diameter: CGFloat(40))
}
// END GENERATED KIT TABLE

// MARK: - Texture slots (procedural fallback)

/// A named place a painted texture may replace procedural
/// rendering. Kit-01 parts are the default chrome; these slots
/// remain as the fallback contract (backdropBase is the shipped
/// forge painting used when kit parts are missing; clawPlate
/// overrides the claw metal when present and kit claw parts are
/// absent). Resolution: explicit override, then catalog name,
/// then nil = procedural fallback renders.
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
    /// The shipped Batch 1 forge painting: backdrop fallback base
    /// when the painted kit parts do not resolve.
    static let backdropBase = DesignTextureSlot(
        name: "backdrop-base", size: CGSize(width: 393, height: 852),
        anchor: .center, assetName: "background-forge", overrideImage: nil)

    static let all: [DesignTextureSlot] = [
        .clawPlate, .hudPlate, .toolPlate,
        .backdropBanner, .backdropFurnace, .backdropBase,
    ]
}

/// Painted-masters round 2 (Henry approved integration Dec 16,
/// 2026): the §6 `backdrop-furnace-left` slot, filled. 226×581
/// frame px at anchor [0,284] (arch [0,303,190,541], firebox
/// [0,363,120,151]); separable firebox-under-arch layers — the
/// `backdrop-furnace-left-<state>` imageset is the identical
/// composite of the two, kept for parity. States follow the
/// backdrop theme kind. The layers render OVER the kit
/// `forge_furnace` part at the contract anchor: the kit wall
/// stays the backdrop behind the silhouette (97% of the kit
/// part's own flame pixels fall under the slot painting), and
/// no kit part or layout geometry changes.
enum FurnaceSlot {
    static let frameX: CGFloat = 0
    static let frameY: CGFloat = 284
    static let width: CGFloat = 226
    static let height: CGFloat = 581

    static func stateName(_ kind: DesignThemeKind) -> String {
        switch kind {
        case .classic: return "classic"
        case .gold: return "gold-tint"
        case .frost: return "frost-tint"
        }
    }

    static func imageName(_ layer: String, kind: DesignThemeKind)
        -> String {
        "backdrop-furnace-\(layer)-\(stateName(kind))"
    }

    static func image(_ layer: String, kind: DesignThemeKind)
        -> UIImage? {
        UIImage(named: imageName(layer, kind: kind))
    }
}

// MARK: - Component parameters

/// SpriteKit claw parameters. Painted mechanism: post / mount /
/// two prongs / hub at frame scale, prongs rotating about their
/// shoulder frameAnchors. Invariants (asserted in
/// NativeAcceptance): gripScale 0.88 (held orb display scale,
/// locked), aim half-width contract 44pt (MergeScene), grip pose
/// range 44...160px (grip registration). The painted
/// visual half-span is 98.5px
/// (45.5pt at 393pt width); prongs overhang the rim at edge aim
/// as in the locked frame and stay on screen.
struct ClawParams: Equatable {
    var prongCount: Int = 2
    var halfWidth: CGFloat = 44          // aim/clearance contract
    var paintedHalfSpanPx: CGFloat = 98.5
    var gripScale: CGFloat = 0.88        // held orb display scale (locked)
    // Procedural fallback dimensions (painted parts absent only).
    var postWidth: CGFloat = 10
    var mountWidth: CGFloat = 52
    var mountHeight: CGFloat = 12
    var hubRadius: CGFloat = 11
    var prongWidth: CGFloat = 7
    var textureSlot: String = DesignTextureSlot.clawPlate.name

    static let standard = ClawParams()
}

/// HUD parameters: painted fused plate row (score | best | mode
/// segment), NEXT plate, pause and gear plates at manifest
/// bounds, CHAIN pill below the HUD band. Band height is
/// width-derived (KitLayout.hudHeight: 56pt at 393pt); there is
/// no permanent row-2 strip in gameplay (r23 phase A).
struct HUDParams: Equatable {
    var chainThreshold: Int = 2
    var textureSlot: String = DesignTextureSlot.hudPlate.name

    func totalHeight(screenWidth: CGFloat) -> CGFloat {
        KitLayout.hudHeight(screenWidth: screenWidth)
    }

    func chainPillVisible(chain: Int) -> Bool { chain >= chainThreshold }

    static let standard = HUDParams()
}

/// Tool-plate feedback contract (audit2 follow-up, Dec 17
/// 2026). Intentional tap on a BUSY tool: one 60ms lateral
/// shake, max 2pt, plus ONE muted metallic tick — no success
/// haptic, sound, flash, dip, or charge — rate-limited to once
/// per 300ms per tool. Reduce Motion omits the movement and
/// keeps the tick only (the answer must not vanish entirely).
/// Programmatic rejects (direct useTool/scene calls) get NO
/// presentation at all: only the view's intentional-tap path
/// calls GameViewModel.handleBusyToolTap.
///
/// Press-return A/B: press-down stays 70ms; the RETURN is
/// switchable 70ms (current) vs 110ms via --press-return-110
/// (DEBUG launch argument) for on-device comparison. Neither
/// is assumed the winner. CI cannot record the comparison:
/// simctl screenshots take seconds each (measured in the
/// chain-capture notes), so a 70-vs-110ms return is below one
/// capture interval — acceptance pins the constants and the
/// switch, the feel call needs a device.
enum ToolFeedback {
    static let busyShakeDuration: Double = 0.060
    static let busyShakeMaxOffset: CGFloat = 2
    static let busyTapRateLimit: Double = 0.300
    static let pressDownDuration: Double = 0.070
    static let pressReturnCandidates: [Double] = [0.070, 0.110]
    static func pressReturnDuration(
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Double {
        #if DEBUG
        return arguments.contains("--press-return-110")
            ? 0.110 : 0.070
        #else
        return 0.070
        #endif
    }
}

enum ToolPlateState: String, Equatable {
    case ready
    case locked
    case used
    case pressed
    /// Earned with charges, but an operation is running (drop
    /// travel/opening/flight, Bomb targeting, Quench): clearly
    /// unavailable until it resolves, then a clean return to
    /// rest. Plates/busy audit, Dec 17 2026.
    case busy
    /// Earned with charges, but input is off for a non-operation
    /// reason (paused, sheet open, app inactive, run over).
    case disabled

    /// Live state from run bookkeeping. Pressed is transient and
    /// layered on ready by the button style, never stored here.
    /// Precedence: exhausted and locked keep their own identity
    /// during an operation (a spent tool must not read as merely
    /// busy, a locked one must not read as earned); busy wins
    /// over disabled so the running operation is what shows.
    static func live(earned: Bool, used: Bool,
                     busy: Bool = false,
                     disabled: Bool = false) -> ToolPlateState {
        if used { return .used }
        if !earned { return .locked }
        if busy { return .busy }
        if disabled { return .disabled }
        return .ready
    }

    /// Whether the plate receives taps at all. Locked explains
    /// its earning rule; BUSY is deliberately NOT SwiftUI-
    /// disabled (audit2 follow-up): an intentional tap on a
    /// busy tool must be detectable so it can answer with the
    /// bounded reject presentation (60ms shake + one muted
    /// tick, ToolFeedback) — .disabled swallowed it silently.
    /// Receiving the tap is not accepting the USE: the view
    /// model and scene guards stay authoritative and a busy
    /// tap never effects, charges, or fires success feedback.
    /// Disabled/used remain SwiftUI-disabled.
    var acceptsTap: Bool {
        switch self {
        case .ready, .pressed, .locked, .busy: return true
        case .disabled, .used: return false
        }
    }

    /// Caption under the tool name — every state names itself,
    /// so busy/locked/disabled/exhausted never rely on shading
    /// alone to be told apart.
    func caption(usesRemaining: Int) -> String {
        switch self {
        case .ready, .pressed:
            return usesRemaining > 1 ? "READY ×\(usesRemaining)" : "READY"
        case .locked: return "LOCKED"
        case .used: return "USED"
        case .busy: return "BUSY"
        case .disabled: return "DISABLED"
        }
    }

    /// Runtime transform over the painted plate (no painted
    /// busy/disabled/used state exists in Kit 01; never a
    /// gradient or shape substitute). Busy is the most drained
    /// (unavailable NOW), disabled is muted but warmer, used
    /// keeps its pre-existing 0.55 / -0.2 plus veil + check in
    /// the view, locked/ready are the painted art unmodified.
    var plateSaturation: Double {
        switch self {
        case .ready, .pressed, .locked: return 1
        case .busy: return 0.12
        case .disabled: return 0.45
        case .used: return 0.55
        }
    }

    var plateBrightness: Double {
        switch self {
        case .ready, .pressed, .locked: return 0
        case .busy: return -0.18
        case .disabled: return -0.08
        case .used: return -0.2
        }
    }

    var iconOpacity: Double {
        switch self {
        case .ready, .pressed, .locked: return 1
        case .busy: return 0.55
        case .disabled: return 0.7
        case .used: return 0.45
        }
    }
}

/// Tool + tier bottom chrome parameters: the painted group at
/// frame scale; band height is KitLayout.footerHeight(width).
struct ToolParams: Equatable {
    var octagonCut: CGFloat = DesignTokens.octagonCut
    var textureSlot: String = DesignTextureSlot.toolPlate.name

    func bandHeight(screenWidth: CGFloat) -> CGFloat {
        KitLayout.footerHeight(screenWidth: screenWidth)
    }

    static let standard = ToolParams()
}

/// Tier rail parameters: painted rail + wells + chevrons, orb
/// previews at the manifest well diameters (frame px at frame
/// scale in the view).
struct TierStripParams: Equatable {
    var orbDiametersPx: [CGFloat] = [54, 60, 62, 69, 79, 87]

    func diameterPx(for tier: BlobTier) -> CGFloat {
        orbDiametersPx[min(tier.rawValue, orbDiametersPx.count - 1)]
    }

    static let standard = TierStripParams()
}

/// Painted forge backdrop parameters: furnace left, banner right
/// (standard or event cloth), bench along the bottom, sparks.
/// An event variant flips eventBanner and nothing else in the
/// backdrop; furnaceIntensity modulates the live glow overlay
/// (restored Forge pieces stoke it), vignetteAlpha the scene
/// overlay. bannerText records the run context the banner
/// represents; the painted cloth carries the hammer emblem, no
/// lettering, per the kit.
struct BackdropParams: Equatable {
    var bannerText: String = "MOLTEN\nFORGE"
    var bannerTintHex: UInt32? = nil   // procedural fallback tint
    var eventBanner: Bool = false      // forge_banner_event part
    var furnaceIntensity: CGFloat = 0.75  // 0...1, Forge pieces raise it
    var vignetteAlpha: CGFloat = 0.62
    var showFurnace: Bool = true
    var showBanner: Bool = true
    var showBench: Bool = true

    static let standard = BackdropParams()
}

// MARK: - Staging values (variant proof)

/// The live values a staged variant renders with. In production
/// the HUD/tools read the view model; a staged variant (DEBUG
/// launch argument) substitutes these so a capture proves the
/// painted components with the kit level's known values — same
/// components, parameters only. The held tier is always a
/// droppable tier (Spark...Ruby) and the claw grip derives from
/// its displayed diameter — staging uses the production grip
/// contract, never an independent grip diameter (r23 P1).
struct DesignStagingValues: Equatable {
    var score: Int
    var best: Int
    var rushBest: Int
    var modeLabel: String
    var chain: Int
    var nextTier: BlobTier
    var currentTier: BlobTier
    /// Tool states by tool raw value ("shuffle" / "swap" / "bomb").
    var toolStates: [String: ToolPlateState]

    func state(for tool: JarTool) -> ToolPlateState {
        toolStates[tool.rawValue] ?? .locked
    }

    /// Mode-segment value: Rush/FEVER are untimed, so the staged
    /// value is the Rush best score — never a fake countdown
    /// (r23 P2 clock semantics).
    var modeValueText: String { rushBest.formatted() }
}

// MARK: - Level variant

/// One reproducible level/event look: theme + palette + every
/// component's parameters + staging values. The four presets
/// below are DEBUG capture fixtures; production levels are JSON
/// data (LevelDefinition, bundled Levels/ folder) converted by
/// LevelVariant.from(level:) — a new level is a new JSON file,
/// never new Swift. The painted components never change.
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
    /// True for the four staged proof variants; live() clears it
    /// so staging values (grip pose, HUD numbers) never leak into
    /// production play.
    var isStaged: Bool = false

    var kind: DesignThemeKind { DesignThemeKind(theme: theme) }

    // Kit-01 levels (manifest.json levels): classic warm, molten
    // gold, frostbite, and the emerald event on classic parts.
    static let classic = LevelVariant(
        id: "classic", name: "Classic Forge", theme: .classic,
        palette: .classic,
        backdrop: BackdropParams(bannerText: "MOLTEN\nFORGE"),
        staging: DesignStagingValues(
            score: 189_440, best: 189_440, rushBest: 72_300,
            modeLabel: "RUSH", chain: 8,
            nextTier: .flame, currentTier: .ruby,
            toolStates: ["shuffle": .ready, "swap": .ready, "bomb": .ready]),
        isStaged: true)

    static let gold = LevelVariant(
        id: "gold", name: "Golden Forge", theme: .moltenGold,
        palette: .gold,
        backdrop: BackdropParams(bannerText: "GOLDEN\nFORGE",
                                 furnaceIntensity: 0.9),
        staging: DesignStagingValues(
            score: 42_850, best: 224_600, rushBest: 48_900,
            modeLabel: "RUSH", chain: 5,
            nextTier: .ruby, currentTier: .flame,
            toolStates: ["shuffle": .ready, "swap": .ready, "bomb": .locked]),
        isStaged: true)

    static let frost = LevelVariant(
        id: "frost", name: "Frost Forge", theme: .frostbite,
        palette: .frost,
        backdrop: BackdropParams(bannerText: "FROST\nFORGE",
                                 furnaceIntensity: 0.55),
        staging: DesignStagingValues(
            score: 76_230, best: 246_400, rushBest: 31_200,
            modeLabel: "RUSH", chain: 3,
            nextTier: .ember, currentTier: .spark,
            toolStates: ["shuffle": .locked, "swap": .ready, "bomb": .ready]),
        isStaged: true)

    /// Emerald event: classic painted parts + forge_banner_event
    /// cloth, parameters only — banner, chain x8, mixed tool
    /// states, FEVER label over the Rush-best value (untimed). (Kit manifest proof chain is x12;
    /// the staged capture keeps x8 per the Dec 15 brief.)
    static let emerald = LevelVariant(
        id: "emerald", name: "Emerald Run", theme: .classic,
        palette: {
            var palette = DesignPalette.classic
            palette.banner = 0x00A084
            palette.accent = 0x00C896
            return palette
        }(),
        backdrop: BackdropParams(bannerText: "EMERALD\nRUN",
                                 bannerTintHex: 0x00A084,
                                 eventBanner: true,
                                 furnaceIntensity: 1.0),
        staging: DesignStagingValues(
            score: 318_750, best: 410_650, rushBest: 90_100,
            modeLabel: "FEVER", chain: 8,
            nextTier: .flame, currentTier: .ruby,
            toolStates: ["shuffle": .ready, "swap": .locked, "bomb": .ready]),
        isStaged: true)

    static let all: [LevelVariant] = [.classic, .gold, .frost, .emerald]

    /// Production variant for an authored level (LevelDefinition
    /// JSON): theme family chrome, event banner cloth, banner
    /// label, furnace intensity and palette accent overrides all
    /// come from the data. `themeOverride` is the equipped theme
    /// cosmetic, used only for the Classic level (which pins
    /// rules, not the skin — see LevelDefinition). Staging values
    /// are inert placeholders: isStaged is false, so production
    /// HUD/tools read the view model, never these.
    static func from(level: LevelDefinition,
                     themeOverride: BlobTheme? = nil,
                     backgroundStyle: ForgeBackgroundStyle,
                     glowLevel: Int) -> LevelVariant {
        let theme = themeOverride ?? level.blobTheme ?? .classic
        let kind = DesignThemeKind(theme: theme)
        var variant: LevelVariant
        switch kind {
        case .gold: variant = .gold
        case .frost: variant = .frost
        case .classic: variant = .classic
        }
        variant.id = level.id
        variant.name = level.name
        variant.theme = theme
        variant.isStaged = false
        variant.backdrop.bannerText = level.bannerText
        variant.backdrop.eventBanner = level.eventBanner
        variant.backdrop.bannerTintHex =
            LevelDefinition.hexValue(level.bannerTintHex)
        if let accent = LevelDefinition.hexValue(level.accentHex) {
            variant.palette.accent = accent
            variant.palette.banner =
                LevelDefinition.hexValue(level.bannerTintHex) ?? accent
        }
        // Restored Forge pieces stoke the furnace glow overlay on
        // top of the level's authored intensity.
        let base = level.furnaceIntensity.map { CGFloat($0) }
            ?? (backgroundStyle == .emberGlow ? 0.85 : 0.65)
        variant.backdrop.furnaceIntensity =
            min(1, base + 0.05 * CGFloat(min(max(glowLevel, 0), 6)))
        if backgroundStyle == .prismHall {
            variant.backdrop.vignetteAlpha = 0.45
        }
        variant.staging = DesignStagingValues(
            score: 0, best: 0, rushBest: 0,
            modeLabel: level.modeLabel, chain: 0,
            nextTier: .ember, currentTier: .spark,
            toolStates: Dictionary(uniqueKeysWithValues:
                JarTool.allCases.map { tool in
                    (tool.rawValue,
                     level.toolRule(for: tool).startingCount > 0
                        ? ToolPlateState.ready : .locked)
                }))
        return variant
    }

    /// The live (non-staged) variant for the player's selected
    /// theme, equipped background, and restored Forge pieces.
    /// Painted parts hot-swap by theme kind; banner text follows
    /// the run context; everything else is the theme family.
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
        variant.isStaged = false
        variant.backdrop.bannerText = bannerText
        variant.backdrop.eventBanner = false
        // Restored Forge pieces stoke the furnace glow overlay;
        // the Ember Glow background burns brighter, Prism Hall
        // cools the vignette.
        let base: CGFloat = backgroundStyle == .emberGlow ? 0.85 : 0.65
        variant.backdrop.furnaceIntensity =
            min(1, base + 0.05 * CGFloat(min(max(glowLevel, 0), 6)))
        if backgroundStyle == .prismHall {
            variant.backdrop.vignetteAlpha = 0.45
            variant.backdrop.bannerTintHex = 0x3D2A6E
        }
        return variant
    }

    /// DEBUG staging route: --show-design-kit-<id> launch
    /// arguments, the same mechanism as the other --show-* captures.
    var stagingArgument: String { "--show-design-kit-\(id)" }

    static func staged(from arguments: [String]) -> LevelVariant? {
        all.first { arguments.contains($0.stagingArgument) }
    }
}

/// HUD value formatting for the narrow painted fields. The
/// mode-value ("timer") field is 89 frame-px wide at 35px type:
/// a 7-digit Rush best ("9,999,999", ~193px in DM Sans Bold
/// with tracking) cannot fit even at minimumScaleFactor 0.5
/// (96px > 89px, measured phase C). Scores >= 1,000,000 in
/// that field abbreviate to "9.99M" (~95px, fits at ~0.94
/// scale); the full value still shows in SCORE/BEST fields.
enum HUDValueFormat {
    static func compactScore(_ value: Int) -> String {
        guard value >= 1_000_000 else { return value.formatted() }
        let millions = Double(value) / 1_000_000
        return String(format: "%.2fM", millions)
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

    /// Grip-registration staging route (DEBUG only):
    /// --show-grip-{spark,ember,flame,ruby} holds that droppable
    /// tier in the claw over an empty jar, so a capture proves
    /// pad contact per tier (phase C contact sheet). Production
    /// grip derivation, no staged diameter.
    static var gripStagingTier: BlobTier? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        for tier in [BlobTier.spark, .ember, .flame, .ruby] {
            let key = LevelDefinition.tierKeys.first {
                $0.value == tier
            }?.key ?? ""
            if arguments.contains("--show-grip-\(key)") {
                return tier
            }
        }
        return nil
        #else
        return nil
        #endif
    }

    /// Demo/test mode route (DEBUG only): --show-demo starts a
    /// run with every tool ready (3 uses each), a live chain, a
    /// populated board and Quench earned, so gameplay can be
    /// checked end to end. It grants nothing persistent, never
    /// touches purchases (StoreManager.purchasesEnabled stays
    /// false), and a release build ignores the argument.
    /// Level-proof staging route (DEBUG only):
    /// --show-level-<id> applies that authored JSON level live
    /// (persist: false) so a capture proves the level data —
    /// banner, mode label, timer, tool rules — actually applied,
    /// not just parsed (r23 phase C capture matrix).
    static var levelStagingID: String? {
        #if DEBUG
        let prefix = "--show-level-"
        return ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }
        #else
        return nil
        #endif
    }

    /// Chain-pill left-aim staging route (DEBUG only):
    /// --show-chain-left holds a live chain with the claw aimed
    /// at the left edge, proving the pill mirrors right instead
    /// of covering the claw mount (r23 P2-10 capture).
    static var chainLeftRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments
            .contains("--show-chain-left")
        #else
        return false
        #endif
    }

    /// Animation-proof route (DEBUG only): --show-anim runs
    /// the claw sweep + merge demo (MergeScene.stageAnimDemo)
    /// so the smoke harness can capture a frame sequence and
    /// read the motion report (r23 round B).
    static var animRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments
            .contains("--show-anim")
        #else
        return false
        #endif
    }

    /// Danger-grace staging route (DEBUG only): --show-danger-grace
    /// stages a settled pile crossing the danger line so the
    /// grace/hot-chain behaviour can be captured (r28 item 4).
    static var dangerGraceRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments
            .contains("--show-danger-grace")
        #else
        return false
        #endif
    }

    /// Tap-drop staging route (DEBUG only): --show-tap-drop
    /// cycles tap-drops across left/centre/right columns so
    /// the tap -> slide -> prongs-open -> drop sequence can
    /// be captured as a contact sheet (r28 claw priority).
    static var tapDropRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments
            .contains("--show-tap-drop")
        #else
        return false
        #endif
    }

    /// Busy-plates capture route (DEBUG only, plates/busy audit):
    /// --show-plate-busy earns every tool, starts a real drop
    /// transaction, and freezes the SCENE mid-travel (direct
    /// isPaused, not setSuspended, which would cancel the drop)
    /// so the BUSY plates can be captured at leisure. The state
    /// is the production derivation; only the clock is staged.
    static var plateBusyRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments
            .contains("--show-plate-busy")
        #else
        return false
        #endif
    }

    /// Plate-state capture routes (DEBUG only, audit2
    /// follow-up). Press: tools READY, Shuffle rendered through
    /// the real KitPressStyle with its pressed branch forced
    /// (SwiftUI Button isPressed cannot be set externally and
    /// simctl has no touch injection here — the style code path
    /// is production, the touch is not; labelled as such).
    /// Rejected: the busy transaction with Shuffle's shake HELD
    /// at its +2pt maximum (a 60ms shake cannot be caught by a
    /// seconds-latency screenshot). Disabled: real player pause.
    static var platePressRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments
            .contains("--show-plate-press")
        #else
        return false
        #endif
    }
    static var plateRejectedRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments
            .contains("--show-plate-rejected")
        #else
        return false
        #endif
    }
    static var plateDisabledRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments
            .contains("--show-plate-disabled")
        #else
        return false
        #endif
    }

    /// One Drop test-scene route (DEBUG only): --show-one-drop
    /// stages the exemplar trial (Left Spark, Centre Ember+Spark,
    /// Right Ember, held Spark). The -drop-center / -drop-left /
    /// -drop-right variants additionally perform that column's
    /// drop after the fixture settles; -drop-heavy-center applies
    /// the Heavy feel first. Test scene only — normal play never
    /// stages, whatever the arguments say.
    static var oneDropRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains {
            $0 == "--show-one-drop" || $0.hasPrefix("--show-one-drop-")
        }
        #else
        return false
        #endif
    }

    /// Column index for the driven One Drop variants, if any.
    static var oneDropDropColumn: Int? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--show-one-drop-drop-center")
            || arguments.contains("--show-one-drop-drop-heavy-center")
            || arguments.contains("--show-one-drop-prod-drop-center") {
            return 1
        }
        if arguments.contains("--show-one-drop-drop-left")
            || arguments.contains("--show-one-drop-prod-drop-left") {
            return 0
        }
        if arguments.contains("--show-one-drop-drop-right") { return 2 }
        return nil
        #else
        return nil
        #endif
    }

    /// Production-path One Drop route (DEBUG only, fold-in
    /// Dec 16 01:09): --show-one-drop-prod stages the identical
    /// fixture in the production scene (trial machine OFF) so the
    /// cascade evidence is the actual game; the -drop-center
    /// variant performs the centre production tap after settle.
    static var oneDropProductionRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains {
            $0 == "--show-one-drop-prod"
                || $0.hasPrefix("--show-one-drop-prod-")
        }
        #else
        return false
        #endif
    }

    static var oneDropHeavyRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments
            .contains("--show-one-drop-drop-heavy-center")
        #else
        return false
        #endif
    }

    /// Gold grip staging route (DEBUG only):
    /// --show-grip-gold-{spark,ruby} holds the smallest and
    /// largest droppable tiers in the GOLD claw (r28 item 3).
    static var goldGripStagingTier: BlobTier? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--show-grip-gold-spark") { return .spark }
        if arguments.contains("--show-grip-gold-ruby") { return .ruby }
        return nil
        #else
        return nil
        #endif
    }

    /// Intro/guidance staging routes (DEBUG only):
    /// --show-intro[-2|-3] shows story panel 1/2/3,
    /// --show-guidance-<n> shows first-run guidance step n
    /// (r28 item 5). Production staging is driven by the
    /// persisted intro-completed flag, never by arguments.
    static var introStagingPanel: Int? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--show-intro") { return 0 }
        if arguments.contains("--show-intro-2") { return 1 }
        if arguments.contains("--show-intro-3") { return 2 }
        return nil
        #else
        return nil
        #endif
    }

    static var guidanceStagingStep: Int? {
        #if DEBUG
        let prefix = "--show-guidance-"
        return ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix(prefix) }
            .flatMap { Int($0.dropFirst(prefix.count)) }
        #else
        return nil
        #endif
    }

    static var demoRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments
            .contains("--show-demo")
        #else
        return false
        #endif
    }
}
