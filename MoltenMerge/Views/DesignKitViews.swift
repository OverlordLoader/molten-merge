import SwiftUI
import UIKit

// MARK: - Design kit components (painted kit-01, Dec 15, 2026)
//
// SwiftUI half of the design kit: painted HUD plates with live
// text, CHAIN pill, tool plates + tier rail, forge backdrop.
// Every part draws at its manifest bounds at frame scale
// s = screenWidth / 852 (KitLayout) — footer included (317*s,
// r23 phase A; the old 94pt fit-scale is gone). HUD band is
// 56pt at 393pt width, responsive. Jar/HUD/footer geometry all
// come from the shared KitLayout.board registration. The
// SpriteKit claw is in GlassRenderer.dropperContents.

// MARK: - Shapes / procedural chrome helpers

/// Octagonal plate outline for the remaining procedural chrome
/// (pause-overlay buttons).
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

    /// Bevelled plate chrome for procedural overlays (pause
    /// panel, transient pills): glass gradient fill, brass edge,
    /// plate shadow.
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
    /// Extra frame-px x shift (padlock glyph recentring, CHAIN
    /// pill mirror).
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
    /// Extra frame-px x shift (CHAIN pill mirror).
    var frameOffsetX: CGFloat = 0

    var body: some View {
        if let spec = KitLayout.textFields[field] {
            Text(text)
                // Kit lettering is DM Sans Bold (bundled); system
                // bold was a second substitution (r23 P2).
                .font(.custom(DesignTokens.kitFontName,
                              size: spec.sizePx * scale))
                .tracking(spec.trackingPx * scale)
                .foregroundColor(Color(
                    hex: colorOverride
                        ?? palette.hex(forTextToken: spec.colorToken)))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: spec.maxWidth * scale)
                .shadow(color: Color(hex: 0x150705).opacity(0.85),
                        radius: 1, x: 0, y: 1)
                .position(x: origin.x + (spec.centerX + frameOffsetX) * scale,
                          y: origin.y + spec.inkCenterY * scale)
                .allowsHitTesting(false)
        }
    }
}

/// Pressed state for painted plate buttons: dip + flash applied
/// to the WHOLE visible plate. The button label IS the painted
/// plate + glyph + text (r23 P2: previously the label was a
/// transparent rect and only it dipped/flashed). The flash is
/// clipped to the plate silhouette (octagon for tools, rounded
/// rect for pause/gear), inset to the physical plate rect
/// inside the label's PNG-sized frame.
struct KitPressStyle: ButtonStyle {
    enum Silhouette { case octagon, rounded }
    var silhouette: Silhouette = .octagon
    /// Physical plate rect inside the label frame, in points.
    var flashRect: CGRect
    var cut: CGFloat = 14
    /// Busy plates receive the tap (reject presentation) but
    /// must never dip or flash like a success.
    var pressEnabled: Bool = true
    /// DEBUG capture only: render the production pressed branch
    /// without a touch (isPressed cannot be set externally).
    var forcedPressed: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = forcedPressed
            || (pressEnabled && configuration.isPressed)
        return configuration.label
            .overlay(alignment: .topLeading) {
                if pressed {
                    flashShape
                        .frame(width: flashRect.width,
                               height: flashRect.height)
                        .offset(x: flashRect.minX, y: flashRect.minY)
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(pressed ? 0.97 : 1)
            // Pass-1 forge-plate press state: pressed plates dip
            // translateY +2pt over 70ms (the scale/flash above are
            // the pre-existing r23 states, kept). Audit2
            // follow-up: the RETURN duration is the switchable
            // A/B (70ms current vs 110ms, ToolFeedback) — down
            // and return are no longer forced equal.
            .offset(y: pressed ? 2 : 0)
            .animation(.easeOut(duration: pressed
                ? ToolFeedback.pressDownDuration
                : ToolFeedback.pressReturnDuration()),
                       value: pressed)
    }

    @ViewBuilder private var flashShape: some View {
        switch silhouette {
        case .octagon: OctagonShape(cut: cut).fill(Color.white.opacity(0.18))
        case .rounded:
            RoundedRectangle(cornerRadius: cut)
                .fill(Color.white.opacity(0.18))
        }
    }
}

// MARK: - HUD bar

/// The painted HUD: fused score | best | mode plates, NEXT plate
/// with the live next orb in its slot, pause and gear plates.
/// Band height is KitLayout.hudHeight(width) — 56pt at 393pt,
/// responsive; no permanent row-2 strip (r23 phase A). All
/// parts share one origin (shared registration): plate row top
/// (frame y=67) is centred in the band, so at 430pt the plate
/// bottom (pad + 114*s = 59.4) stays inside the 61.3pt band —
/// the old fixed 54pt row overlapped row 2 there.
/// Mode segment semantics: Rush/FEVER are untimed — the value is
/// the Rush best score under a trophy glyph, never a clock.
/// Rescue shows the best clear time under the painted clock.
struct DesignHUDView: View {
    var variant: LevelVariant
    var screenWidth: CGFloat
    var score: Int
    var best: Int
    var modeLabel: String
    var modeValueText: String
    /// True only for Rescue (a real best time). False hides the
    /// painted clock glyph and shows a trophy instead.
    var modeValueIsTime: Bool
    var nextTier: BlobTier
    var isPaused: Bool
    var onPause: () -> Void
    var onSettings: () -> Void

    private var palette: DesignPalette { variant.palette }

    var body: some View {
        GeometryReader { geo in
            let s = KitLayout.scale(screenWidth: geo.size.width)
            let band = KitLayout.hudHeight(screenWidth: geo.size.width)
            let pad = (band - 114 * s) / 2
            let origin = CGPoint(x: 0, y: pad - 67 * s)
            ZStack {
                ForEach(KitLayout.hudPartIDs.filter {
                    $0 != "icon_pause" && $0 != "icon_gear"
                        && (modeValueIsTime || $0 != "icon_clock")
                }, id: \.self) { id in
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
                KitTextView(text: modeValueText, field: "timer",
                            scale: s, origin: origin, palette: palette)
                KitTextView(text: "NEXT", field: "NEXT", scale: s,
                            origin: origin, palette: palette)
                if !modeValueIsTime {
                    // Trophy where the clock would lie about an
                    // untimed Rush best score.
                    Image(systemName: "trophy.fill")
                        .font(.system(size: 34 * s, weight: .bold))
                        .foregroundColor(Color(hex: palette.accentSoft))
                        .position(x: origin.x + 449 * s,
                                  y: origin.y + 139 * s)
                        .allowsHitTesting(false)
                }
                // NEXT orb in the kit slot (centre 632,138,
                // diameter 40px): the game's glossy orb art.
                let nextDiameter = KitLayout.nextSlot.diameter * s
                BlobPreviewView(tier: nextTier, theme: variant.theme,
                                size: nextDiameter,
                                orbDiameter: nextDiameter).equatable()
                    .id(nextTier)
                    .transition(.scale(scale: 0.7)
                        .combined(with: .opacity))
                    .position(x: origin.x + KitLayout.nextSlot.x * s,
                              y: origin.y + KitLayout.nextSlot.y * s)
                    .allowsHitTesting(false)
                plateButton(partID: "hud_pause", glyphID: "icon_pause",
                            hitRectPx: KitLayout.pauseHitRectPx,
                            scale: s, origin: origin,
                            label: isPaused ? "Resume" : "Pause",
                            action: onPause) {
                    // ONE glyph: play replaces pause, never both
                    // superimposed (r23 P2).
                    if isPaused {
                        Image(systemName: "play.fill")
                            .font(.system(size: 34 * s, weight: .bold))
                            .foregroundColor(Color(hex: palette.text))
                    }
                }
                plateButton(partID: "hud_gear", glyphID: "icon_gear",
                            hitRectPx: KitLayout.gearHitRectPx,
                            scale: s, origin: origin,
                            label: "Settings", action: onSettings) {
                    EmptyView()
                }
            }
        }
        .frame(height: variant.hud.totalHeight(screenWidth: screenWidth))
        .animation(.easeOut(duration: 0.18), value: nextTier)
        .accessibilityElement(children: .contain)
    }

    /// Painted plate button: the label is the whole visible
    /// plate + glyph, so pressed dip/flash move the hardware;
    /// the hit rect is the physical bounds (disjoint, spill
    /// excluded), not the PNG rect.
    private func plateButton<Glyph: View>(
        partID: String, glyphID: String, hitRectPx: CGRect,
        scale s: CGFloat, origin: CGPoint, label: String,
        action: @escaping () -> Void,
        @ViewBuilder glyphOverlay: () -> Glyph) -> some View {
        let spec = KitLayout.part(partID)
        let glyph = KitLayout.part(glyphID)
        let w = (spec?.w ?? 90) * s
        let h = (spec?.h ?? 89) * s
        // Physical rect inside the label frame (points).
        let hit = CGRect(
            x: (hitRectPx.minX - (spec?.x ?? 0)) * s,
            y: (hitRectPx.minY - (spec?.y ?? 0)) * s,
            width: hitRectPx.width * s, height: hitRectPx.height * s)
        return Button {
            SoundManager.shared.play(.click)
            Haptics.selection()
            action()
        } label: {
            ZStack {
                if let spec,
                   let image = KitLayout.image(theme: variant.kind,
                                               id: partID) {
                    Image(uiImage: image).resizable()
                        .frame(width: w, height: h)
                }
                if partID != "hud_pause" || !isPaused {
                    if let glyph,
                       let image = KitLayout.image(theme: variant.kind,
                                                   id: glyphID) {
                        Image(uiImage: image).resizable()
                            .frame(width: glyph.w * s, height: glyph.h * s)
                            .offset(x: (glyph.x + glyph.w / 2
                                        - ((spec?.x ?? 0)
                                           + (spec?.w ?? 0) / 2)) * s,
                                    y: (glyph.y + glyph.h / 2
                                        - ((spec?.y ?? 0)
                                           + (spec?.h ?? 0) / 2)) * s)
                    }
                }
                glyphOverlay()
            }
            .frame(width: w, height: h)
            .contentShape(Path(CGRect(
                x: hit.minX, y: hit.minY,
                width: hit.width, height: hit.height)))
        }
        .buttonStyle(KitPressStyle(silhouette: .rounded,
                                   flashRect: hit, cut: 12 * s))
        .position(x: origin.x + ((spec?.x ?? 0) + (spec?.w ?? 0) / 2) * s,
                  y: origin.y + ((spec?.y ?? 0) + (spec?.h ?? 0) / 2) * s)
        .accessibilityLabel(label)
    }
}

/// The painted CHAIN pill below the HUD band: link glyph, CHAIN,
/// live multiplier, at its manifest position (frame x 1...301,
/// y 199...303) — mirrored to the right edge while aiming in
/// the left half, so it never covers the claw mount at left aim
/// (r23 P2). Visible at chain >= HUDParams.chainThreshold; the
/// caller gates it.
struct DesignChainPill: View {
    var variant: LevelVariant
    var chain: Int
    var screenWidth: CGFloat
    /// Current aim column in points (content space).
    var aimX: CGFloat

    var body: some View {
        let s = KitLayout.scale(screenWidth: screenWidth)
        let offset = KitLayout.chainPillOffsetPx(
            aimX: aimX, screenWidth: screenWidth)
        ZStack {
            ForEach(KitLayout.chainPartIDs, id: \.self) { id in
                KitPartView(theme: variant.kind, id: id, scale: s,
                            frameOffsetX: offset)
            }
            KitTextView(text: "CHAIN", field: "CHAIN", scale: s,
                        palette: variant.palette, frameOffsetX: offset)
            KitTextView(text: "×\(chain)", field: "chain", scale: s,
                        palette: variant.palette, frameOffsetX: offset)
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
/// bottom-anchored group at FRAME scale: height 317*s (146.2pt
/// at 393pt), full width, no fit-scale/centring. Each tool is a
/// button whose label is the whole visible plate, with a
/// disjoint physical hit rect (spill excluded). Used tools
/// render the locked plate dimmed with a check.
/// Busy-reject shake: one full sine over the animation, so
/// travel 0->1 in 60ms gives +2pt -> -2pt -> 0 and can never
/// exceed ToolFeedback.busyShakeMaxOffset.
struct BusyShakeEffect: GeometryEffect {
    var travel: CGFloat
    var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        let x = ToolFeedback.busyShakeMaxOffset
            * sin(travel * 2 * .pi)
        return ProjectionTransform(
            CGAffineTransform(translationX: x, y: 0))
    }
}

struct DesignBottomChromeView: View {
    var variant: LevelVariant
    var screenWidth: CGFloat
    var showTools: Bool
    var state: (JarTool) -> ToolPlateState
    /// Uses left per tool (authored levels / demo may allow
    /// more than one); caption shows READY xN when N > 1.
    var usesRemaining: (JarTool) -> Int = { _ in 1 }
    var accessibilityLabel: (JarTool) -> String
    /// Returns true ONLY when an intentional busy tap earned the
    /// shake presentation (rate limit + Reduce Motion decided
    /// by the view model). Every other tap returns false.
    var action: (JarTool) -> Bool
    @State private var shakeTravel: [JarTool: CGFloat] = [:]

    var body: some View {
        GeometryReader { geo in
            let scale = KitLayout.scale(screenWidth: geo.size.width)
            let origin = CGPoint(x: 0,
                                 y: -KitLayout.bottomGroupTopPx * scale)
            ZStack {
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
                        toolButton(tool: tool, scale: scale, origin: origin)
                    }
                }
            }
        }
        .frame(height: variant.tools.bandHeight(screenWidth: screenWidth))
    }

    private func toolButton(tool: JarTool, scale: CGFloat,
                            origin: CGPoint) -> some View {
        let toolState = state(tool)
        let plateID = KitLayout.toolPlateID(tool: tool, state: toolState)
        let spec = KitLayout.part(plateID)
        let iconID = KitLayout.toolIconID(tool: tool, state: toolState)
        let icon = KitLayout.part(iconID)
        // Padlock art is authored at the Shuffle centre; shift it
        // to this tool's centre (kit README).
        let lockShift = toolState == .locked
            ? KitLayout.toolCenterX(tool) - KitLayout.toolCenterX(.shuffle)
            : 0
        let w = (spec?.w ?? 285) * scale
        let h = (spec?.h ?? 181) * scale
        let centrePx = CGPoint(x: (spec?.x ?? 0) + (spec?.w ?? 0) / 2,
                               y: (spec?.y ?? 0) + (spec?.h ?? 0) / 2)
        // Physical plate rect inside the label frame (points):
        // the disjoint hit rect and the pressed-flash silhouette.
        let hitPx = KitLayout.toolHitRectPx(tool)
        let hit = CGRect(x: (hitPx.minX - (spec?.x ?? 0)) * scale,
                         y: (hitPx.minY - (spec?.y ?? 0)) * scale,
                         width: hitPx.width * scale,
                         height: hitPx.height * scale)
        return Button {
            if action(tool) {
                withAnimation(.linear(
                    duration: ToolFeedback.busyShakeDuration)) {
                    shakeTravel[tool, default: 0] += 1
                }
            }
        } label: {
            ZStack {
                if let image = KitLayout.image(theme: variant.kind,
                                               id: plateID) {
                    Image(uiImage: image).resizable()
                        .frame(width: w, height: h)
                        // State transform over the PAINTED plate
                        // (ToolPlateState.plateSaturation/
                        // Brightness): busy most drained,
                        // disabled muted, used 0.55 / -0.2 as
                        // before — painted texture retained,
                        // no gradient or flat substitute.
                        .saturation(toolState.plateSaturation)
                        .brightness(toolState.plateBrightness)
                }
                if let icon,
                   let image = KitLayout.image(theme: variant.kind,
                                               id: iconID) {
                    Image(uiImage: image).resizable()
                        .frame(width: icon.w * scale,
                               height: icon.h * scale)
                        .offset(x: (icon.x + lockShift + icon.w / 2
                                    - centrePx.x) * scale,
                                y: (icon.y + icon.h / 2 - centrePx.y) * scale)
                        .opacity(toolState.iconOpacity)
                }
                // Live name + state caption at manifest positions,
                // inside the label so pressed dip moves them too.
                KitTextView(
                    text: tool.name, field: tool.rawValue, scale: scale,
                    origin: CGPoint(x: -(spec?.x ?? 0) * scale,
                                    y: -(spec?.y ?? 0) * scale),
                    palette: variant.palette,
                    colorOverride: toolState == .locked ? 0xB6B3B7 : nil)
                    .opacity(toolState == .used ? 0.55
                             : toolState == .busy ? 0.7 : 1)
                Text(stateCaption(toolState, tool: tool))
                    // Caption sits INSIDE the plate's bottom
                    // edge (physical plate 1492..1619 frame px;
                    // name ink centre 1579). At y=1622/24px it
                    // straddled the plate edge in the phase C
                    // density capture — half on the bench.
                    .font(.custom(DesignTokens.kitFontName,
                                  size: 20 * scale))
                    .tracking(1)
                    .foregroundColor(Color(hex: toolState == .ready
                                           ? variant.palette.accent
                                           : variant.palette.muted))
                    .position(x: (KitLayout.toolCenterX(tool)
                                  - (spec?.x ?? 0)) * scale,
                              y: (1604 - (spec?.y ?? 0)) * scale)
                if toolState == .used {
                    OctagonShape(cut: 14 * scale)
                        .fill(Color.black.opacity(0.35))
                        .frame(width: hit.width, height: hit.height)
                        .position(x: hit.midX, y: hit.midY)
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 46 * scale, weight: .bold))
                        .foregroundColor(Color(hex: variant.palette.accent))
                        .position(
                            x: (KitLayout.toolCenterX(tool) + 92
                                - (spec?.x ?? 0)) * scale,
                            y: (1518 - (spec?.y ?? 0)) * scale)
                }
            }
            .frame(width: w, height: h)
            .contentShape(Path(CGRect(
                x: hit.minX, y: hit.minY,
                width: hit.width, height: hit.height)))
        }
        .buttonStyle(KitPressStyle(
            // Pale-corners fix (fable/molten-pale-corners-20261223,
            // Dec 23 2026): the painted tool plates' corner cut is
            // 32 frame px, measured from the kit PNGs' alpha (45-deg
            // edge, inset 28 at row 4 to 7 at row 25, all three
            // tools, all three themes). The old 14 * scale = 14
            // frame px (~6.5pt) was a frame-px/points mix-up with
            // DesignTokens.octagonCut (14 POINTS ~ 30.4 frame px),
            // leaving the flash's squarer corners visible past the
            // painted silhouette.
            silhouette: .octagon, flashRect: hit, cut: 32 * scale,
            pressEnabled: toolState != .busy,
            forcedPressed: DesignKit.platePressRequested
                && tool == .shuffle && toolState == .ready))
        .modifier(BusyShakeEffect(travel: shakeTravel[tool] ?? 0))
        // DEBUG rejected capture: shake held at its maximum.
        .offset(x: DesignKit.plateRejectedRequested
            && tool == .shuffle && toolState == .busy
            ? ToolFeedback.busyShakeMaxOffset : 0)
        .animation(.easeInOut(duration: 0.2), value: toolState)
        // Disabled/used take no tap. Busy DOES (reject
        // presentation only; guards stay authoritative, no
        // dip/flash via pressEnabled above).
        .disabled(!toolState.acceptsTap)
        .position(x: origin.x + centrePx.x * scale,
                  y: origin.y + centrePx.y * scale)
        .accessibilityLabel(accessibilityLabel(tool))
    }

    private func stateCaption(_ state: ToolPlateState,
                              tool: JarTool) -> String {
        state.caption(usesRemaining: usesRemaining(tool))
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
            // §6 slot backdrop-furnace-left (painted masters
            // round 2): firebox under arch at the contract
            // anchor [0,284], layered over the kit furnace
            // part — the v17-proportions furnace painting
            // supersedes the kit part's own furnace mouth;
            // its wall remains the backdrop behind the
            // silhouette. Same frame-scale convention as
            // KitPartView (top-left frame px, centred position).
            ForEach(["firebox", "arch"], id: \.self) { layer in
                if let image = FurnaceSlot.image(layer,
                                                 kind: variant.kind) {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: FurnaceSlot.width * s,
                               height: FurnaceSlot.height * s)
                        .position(
                            x: topOrigin.x + (FurnaceSlot.frameX
                                + FurnaceSlot.width / 2) * s,
                            y: topOrigin.y + (FurnaceSlot.frameY
                                + FurnaceSlot.height / 2) * s)
                        .allowsHitTesting(false)
                }
            }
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
