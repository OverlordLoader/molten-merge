import SwiftUI
import UIKit

// MARK: - Design kit components (painted kit-01, Dec 15, 2026)
//
// SwiftUI half of the design kit: painted HUD plates with live
// text, CHAIN pill, tool plates + tier rail, forge backdrop.
// Every part draws at its manifest bounds scaled by
// s = screenWidth / 852 (KitLayout), top-anchored for backdrop /
// HUD / chain, bottom-anchored for bench, and the tools+tier
// group fit-scaled uniformly into the locked 94pt footer band.
// Layout anchors are the locked ones: HUD 82pt, footer 94pt.
// The SpriteKit claw is in GlassRenderer.dropperContents.

// MARK: - Shapes / procedural chrome helpers

/// Octagonal plate outline for the remaining procedural chrome
/// (Forge button in the HUD row-2 slot).
struct OctagonShape: Shape {
    var cut: CGFloat = DesignTokens.octagonCut

    func path(in rect: CGRect) -> Path {
        let c = min(cut, min(rect.width, rect.height) / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + c, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - c, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + c))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - c))
        path.addLine(to: CGPoint(x: rect.maxX - c, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + c, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - c))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + c))
        path.closeSubpath()
        return path
    }
}

extension View {
    func designShadow(_ shadow: DesignShadow) -> some View {
        self.shadow(color: Color(hex: shadow.colorHex).opacity(shadow.opacity),
                    radius: shadow.radius, x: shadow.x, y: shadow.y)
    }

    /// Bevelled plate chrome for the procedural row-2 slot: glass
    /// gradient fill, brass edge, plate shadow.
    func designPlate(palette: DesignPalette,
                     cornerRadius: CGFloat = DesignTokens.plateCornerRadius)
        -> some View {
        self
            .background {
                DesignTokens.bevelGradient(palette)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(DesignTokens.brassGradient(palette),
                            lineWidth: DesignTokens.bevelWidth)
            }
            .designShadow(DesignTokens.plateShadow(palette))
    }
}

// MARK: - Painted part / live text primitives

/// One painted kit part drawn at its manifest bounds: top-left at
/// origin + (x, y) * scale, size (w, h) * scale, gutter included.
/// `origin` is where frame (0, 0) lands in the parent's coordinate
/// space — top-anchored groups pass (0, topOffset), the
/// bottom-anchored bench passes (0, screenHeight - 1846*s), the
/// footer group passes its centred fit origin. Missing art draws
/// nothing (live text and hit targets still render).
struct KitPartView: View {
    var theme: DesignThemeKind
    var id: String
    var scale: CGFloat
    var origin: CGPoint = .zero
    /// Extra frame-px x shift (padlock glyph recentring).
    var frameOffsetX: CGFloat = 0

    var body: some View {
        if let spec = KitLayout.part(id),
           let image = KitLayout.image(theme: theme, id: id) {
            Image(uiImage: image)
                .resizable()
                .frame(width: spec.w * scale, height: spec.h * scale)
                .position(
                    x: origin.x + (spec.x + frameOffsetX + spec.w / 2) * scale,
                    y: origin.y + (spec.y + spec.h / 2) * scale)
                .allowsHitTesting(false)
        }
    }
}

/// Live text over a blank plate at its manifest text position:
/// centred on (centerX, inkCenterY), size/tracking/max-width in
/// frame px scaled by the same factor as the plates.
struct KitTextView: View {
    var text: String
    var field: String
    var scale: CGFloat
    var origin: CGPoint = .zero
    var palette: DesignPalette
    var colorOverride: UInt32? = nil

    var body: some View {
        if let spec = KitLayout.textFields[field] {
            Text(text)
                .font(.system(size: spec.sizePx * scale, weight: .bold))
                .tracking(spec.trackingPx * scale)
                .foregroundColor(Color(
                    hex: colorOverride
                        ?? palette.hex(forTextToken: spec.colorToken)))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: spec.maxWidth * scale)
                .shadow(color: Color(hex: 0x150705).opacity(0.85),
                        radius: 1, x: 0, y: 1)
                .position(x: origin.x + spec.centerX * scale,
                          y: origin.y + spec.inkCenterY * scale)
                .allowsHitTesting(false)
        }
    }
}

/// Pressed overlay for painted plate buttons: a light flash and
/// slight dip over the plate (the kit has no pressed art; the
/// overlay is the pressed state).
private struct KitPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed
                        ? Color.white.opacity(0.16) : Color.clear)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

// MARK: - HUD bar

/// The painted HUD: fused score | best | mode/timer plates, NEXT
/// plate with the live next orb in its slot, pause and gear
/// plates (row 1, 54pt at frame scale), and the row-2 slot
/// (24pt) whose occupant the caller supplies. Total height is
/// the locked 82pt anchor. Live text sits at the manifest text
/// positions; icons are the kit glyph parts.
struct DesignHUDView<Row2: View>: View {
    var variant: LevelVariant
    var score: Int
    var best: Int
    var modeLabel: String
    var timerText: String
    var nextTier: BlobTier
    var isPaused: Bool
    var onPause: () -> Void
    var onSettings: () -> Void
    @ViewBuilder var row2: () -> Row2

    private var palette: DesignPalette { variant.palette }

    var body: some View {
        VStack(spacing: DesignTokens.hudRowGap) {
            GeometryReader { geo in
                let s = KitLayout.scale(screenWidth: geo.size.width)
                // Plate row top (frame y=67) lands 1pt into row 1;
                // plate bottom (y=181) at 1 + 114*s = 53.6pt at
                // 393pt width, inside the 54pt row.
                let origin = CGPoint(x: 0, y: 1 - 67 * s)
                ZStack {
                    ForEach(KitLayout.hudPartIDs, id: \.self) { id in
                        KitPartView(theme: variant.kind, id: id,
                                    scale: s, origin: origin)
                    }
                    KitTextView(text: "SCORE", field: "SCORE", scale: s,
                                origin: origin, palette: palette)
                    KitTextView(text: score.formatted(), field: "score",
                                scale: s, origin: origin, palette: palette)
                    KitTextView(text: "BEST", field: "BEST", scale: s,
                                origin: origin, palette: palette)
                    KitTextView(text: best.formatted(), field: "best",
                                scale: s, origin: origin, palette: palette)
                    KitTextView(text: modeLabel, field: "mode", scale: s,
                                origin: origin, palette: palette)
                    KitTextView(text: timerText, field: "timer", scale: s,
                                origin: origin, palette: palette)
                    KitTextView(text: "NEXT", field: "NEXT", scale: s,
                                origin: origin, palette: palette)
                    // NEXT orb in the kit slot (centre 632,138,
                    // diameter 40px): the game's glossy orb art.
                    let nextDiameter = KitLayout.nextSlot.diameter * s
                    BlobPreviewView(tier: nextTier, theme: variant.theme,
                                    size: nextDiameter,
                                    orbDiameter: nextDiameter).equatable()
                        .position(x: origin.x + KitLayout.nextSlot.x * s,
                                  y: origin.y + KitLayout.nextSlot.y * s)
                        .allowsHitTesting(false)
                    if isPaused {
                        Image(systemName: "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Color(hex: palette.text))
                            .position(x: origin.x + 729 * s,
                                      y: origin.y + 122 * s)
                    }
                    plateButton(partID: "hud_pause", scale: s, origin: origin,
                                label: isPaused ? "Resume" : "Pause",
                                action: onPause)
                    plateButton(partID: "hud_gear", scale: s, origin: origin,
                                label: "Settings", action: onSettings)
                }
            }
            .frame(height: variant.hud.row1Height)
            row2()
                .frame(height: variant.hud.row2Height)
                .frame(maxWidth: .infinity)
                .designPlate(palette: palette)
        }
        .padding(.top, DesignTokens.hudTopPadding)
        .accessibilityElement(children: .contain)
    }

    private func plateButton(partID: String, scale s: CGFloat,
                             origin: CGPoint, label: String,
                             action: @escaping () -> Void) -> some View {
        let spec = KitLayout.part(partID)
        return Button {
            SoundManager.shared.play(.click)
            Haptics.selection()
            action()
        } label: {
            Color.clear
                .frame(width: (spec?.w ?? 90) * s,
                       height: (spec?.h ?? 89) * s)
                .contentShape(Rectangle())
        }
        .buttonStyle(KitPressStyle())
        .position(x: origin.x + ((spec?.x ?? 0) + (spec?.w ?? 0) / 2) * s,
                  y: origin.y + ((spec?.y ?? 0) + (spec?.h ?? 0) / 2) * s)
        .accessibilityLabel(label)
    }
}

/// The painted CHAIN pill at its manifest position (frame
/// x 1...301, y 199...303, top-anchored below the HUD band):
/// link glyph, CHAIN, live multiplier. Visible at
/// chain >= HUDParams.chainThreshold; the caller gates it.
struct DesignChainPill: View {
    var variant: LevelVariant
    var chain: Int
    var screenWidth: CGFloat

    var body: some View {
        let s = KitLayout.scale(screenWidth: screenWidth)
        ZStack {
            ForEach(KitLayout.chainPartIDs, id: \.self) { id in
                KitPartView(theme: variant.kind, id: id, scale: s)
            }
            KitTextView(text: "CHAIN", field: "CHAIN", scale: s,
                        palette: variant.palette)
            KitTextView(text: "×\(chain)", field: "chain", scale: s,
                        palette: variant.palette)
        }
        .frame(width: screenWidth, height: 303 * s)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chain times \(chain)")
    }
}

// MARK: - Tool plates + tier rail (bottom chrome)

/// Painted tool plates (ready/locked art per state, kit glyphs,
/// live name + state caption) over the painted tier rail (wells,
/// chevrons, glossy tier orbs at the well diameters), as one
/// bottom-anchored group fit-scaled uniformly into the locked
/// 94pt footer band and centred. Used tools render the locked
/// plate dimmed with a check; pressed flashes/dips via the
/// button overlay. Hit targets are the plate bounds.
struct DesignBottomChromeView: View {
    var variant: LevelVariant
    var showTools: Bool
    var state: (JarTool) -> ToolPlateState
    var accessibilityLabel: (JarTool) -> String
    var action: (JarTool) -> Void

    var body: some View {
        GeometryReader { geo in
            let scale = KitLayout.bottomChromeScale(
                screenWidth: geo.size.width,
                bandHeight: variant.tools.bandHeight)
            let origin = CGPoint(
                x: (geo.size.width - KitLayout.frameWidth * scale) / 2,
                y: -KitLayout.bottomGroupTopPx * scale)
            ZStack {
                if showTools {
                    ForEach(JarTool.allCases) { tool in
                        KitPartView(
                            theme: variant.kind,
                            id: KitLayout.toolPlateID(
                                tool: tool, state: state(tool)),
                            scale: scale, origin: origin)
                    }
                }
                ForEach(KitLayout.tierPartIDs, id: \.self) { id in
                    KitPartView(theme: variant.kind, id: id,
                                scale: scale, origin: origin)
                }
                // Tier orbs in the wells (game-supplied glossy art).
                ForEach(Array(BlobTier.allCases.enumerated()),
                        id: \.offset) { index, tier in
                    let slot = KitLayout.tierSlots[index]
                    let diameter = slot.2 * scale
                    BlobPreviewView(tier: tier, theme: variant.theme,
                                    size: diameter,
                                    orbDiameter: diameter).equatable()
                        .position(x: origin.x + slot.0 * scale,
                                  y: origin.y + slot.1 * scale)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
                if showTools {
                    ForEach(JarTool.allCases) { tool in
                        toolOverlay(tool: tool, scale: scale, origin: origin)
                            .accessibilityHidden(true)
                    }
                    ForEach(JarTool.allCases) { tool in
                        toolButton(tool: tool, scale: scale, origin: origin)
                    }
                }
            }
        }
        .frame(height: variant.tools.bandHeight)
    }

    @ViewBuilder
    private func toolOverlay(tool: JarTool, scale: CGFloat,
                             origin: CGPoint) -> some View {
        let toolState = state(tool)
        let iconID = KitLayout.toolIconID(tool: tool, state: toolState)
        // Padlock art is authored at the Shuffle centre; shift it
        // to this tool's centre (kit README).
        let lockShift = toolState == .locked
            ? KitLayout.toolCenterX(tool) - KitLayout.toolCenterX(.shuffle)
            : 0
        KitPartView(theme: variant.kind, id: iconID, scale: scale,
                    origin: origin, frameOffsetX: lockShift)
            .opacity(toolState == .used ? 0.45 : 1)
        KitTextView(
            text: tool.name, field: tool.rawValue, scale: scale,
            origin: origin, palette: variant.palette,
            colorOverride: toolState == .locked ? 0xB6B3B7 : nil)
            .opacity(toolState == .used ? 0.55 : 1)
        // State caption under the name (kit plates carry no state
        // lettering; the caption is live text like the name).
        Text(stateCaption(toolState))
            .font(.system(size: 24 * scale, weight: .black))
            .tracking(1)
            .foregroundColor(Color(hex: toolState == .ready
                                       ? variant.palette.accent
                                       : variant.palette.muted))
            .position(x: origin.x + KitLayout.toolCenterX(tool) * scale,
                      y: origin.y + 1622 * scale)
        if toolState == .used {
            // Dim the locked plate and badge the spent use.
            if let spec = KitLayout.part(
                KitLayout.toolPlateID(tool: tool, state: toolState)) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.black.opacity(0.35))
                    .frame(width: spec.w * scale, height: spec.h * scale)
                    .position(
                        x: origin.x + (spec.x + spec.w / 2) * scale,
                        y: origin.y + (spec.y + spec.h / 2) * scale)
                    .allowsHitTesting(false)
            }
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 46 * scale, weight: .bold))
                .foregroundColor(Color(hex: variant.palette.accent))
                .position(
                    x: origin.x + (KitLayout.toolCenterX(tool) + 92) * scale,
                    y: origin.y + 1518 * scale)
        }
    }

    private func toolButton(tool: JarTool, scale: CGFloat,
                            origin: CGPoint) -> some View {
        let spec = KitLayout.part(
            KitLayout.toolPlateID(tool: tool, state: state(tool)))
        return Button {
            action(tool)
        } label: {
            Color.clear
                .frame(width: (spec?.w ?? 285) * scale,
                       height: (spec?.h ?? 181) * scale)
                .contentShape(Rectangle())
        }
        .buttonStyle(KitPressStyle())
        .disabled(state(tool) == .used)
        .position(x: origin.x + ((spec?.x ?? 0) + (spec?.w ?? 0) / 2) * scale,
                  y: origin.y + ((spec?.y ?? 0) + (spec?.h ?? 0) / 2) * scale)
        .accessibilityLabel(accessibilityLabel(tool))
    }

    private func stateCaption(_ state: ToolPlateState) -> String {
        switch state {
        case .ready, .pressed: return "READY"
        case .locked: return "LOCKED"
        case .used: return "USED"
        }
    }
}

// MARK: - Backdrop

/// Painted forge backdrop: furnace left, wall right, banner
/// (standard or event cloth), sparks — top-anchored at frame
/// scale below the safe area — and the bench bottom-anchored,
/// behind the transparent SpriteView. The jar slot stays clear:
/// the scene's locked jar and orbs render over the centre. A
/// live furnace-glow overlay follows BackdropParams intensity
/// (restored Forge pieces); the vignette sits over the scenery.
/// Falls back to the shipped forge painting when kit parts are
/// missing.
struct DesignBackdropView: View {
    var variant: LevelVariant
    var safeTop: CGFloat = 0

    private var palette: DesignPalette { variant.palette }
    private var params: BackdropParams { variant.backdrop }

    var body: some View {
        GeometryReader { geo in
            let s = KitLayout.scale(screenWidth: geo.size.width)
            ZStack {
                LinearGradient(
                    colors: [Color(hex: palette.ink),
                             Color(hex: palette.panelBottom),
                             Color(hex: palette.ink)],
                    startPoint: .top, endPoint: .bottom)
                if KitLayout.image(theme: variant.kind,
                                   id: "forge_furnace") != nil {
                    paintedBackdrop(size: geo.size, scale: s)
                } else if let base = DesignTextureSlot.backdropBase
                    .resolveImage() {
                    Image(uiImage: base)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width,
                               height: geo.size.height)
                        .clipped()
                        .opacity(0.5)
                }
                RadialGradient(
                    colors: [.clear,
                             Color.black.opacity(params.vignetteAlpha)],
                    center: .center,
                    startRadius: geo.size.width * 0.42,
                    endRadius: geo.size.height * 0.72)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func paintedBackdrop(size: CGSize, scale s: CGFloat)
        -> some View {
        let topOrigin = CGPoint(x: 0, y: safeTop)
        // Bench bottom-anchored: y' = y*s + (H - 1846*s).
        let benchOrigin = CGPoint(
            x: 0, y: size.height - KitLayout.frameHeight * s)
        if params.showFurnace {
            KitPartView(theme: variant.kind, id: "forge_furnace",
                        scale: s, origin: topOrigin)
        }
        KitPartView(theme: variant.kind, id: "forge_wall",
                    scale: s, origin: topOrigin)
        if params.showBench {
            KitPartView(theme: variant.kind, id: "forge_bench",
                        scale: s, origin: benchOrigin)
        }
        if params.showBanner {
            KitPartView(
                theme: variant.kind,
                id: params.eventBanner
                    ? "forge_banner_event" : "forge_banner",
                scale: s, origin: topOrigin)
        }
        KitPartView(theme: variant.kind, id: "forge_sparks",
                    scale: s, origin: topOrigin)
        // Live furnace glow over the painted firebox (frame
        // ~60,440): restored Forge pieces stoke it.
        Ellipse()
            .fill(RadialGradient(
                colors: [Color(hex: palette.furnace)
                            .opacity(0.10 + 0.28 * params.furnaceIntensity),
                         .clear],
                center: .center, startRadius: 2, endRadius: 90 * s))
            .frame(width: 260 * s, height: 200 * s)
            .blendMode(.screen)
            .position(x: 70 * s, y: safeTop + 450 * s)
    }
}
