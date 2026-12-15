import SwiftUI
import UIKit

// MARK: - Design kit components (Dec 15, 2026)
//
// SwiftUI half of the design kit: HUD bar, CHAIN pill, octagonal tool
// plates, tier strip, procedural forge backdrop. Every component
// renders from a LevelVariant (Game/DesignKit.swift) — parameters
// only, no per-level art or layout forks. Layout anchors are the
// locked Package P ones: HUD 82pt, tools 52pt, tier strip 34pt,
// footer 94pt total. The SpriteKit claw is in GlassRenderer.

// MARK: - Shapes

/// Octagonal plate outline — the tool-plate / button silhouette from
/// the locked v17 frame (cut corners, brass bevel edge).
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

/// Furnace arch: straight sides, semicircular top.
private struct ArchShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = rect.width / 2
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addArc(center: CGPoint(x: rect.midX, y: rect.minY + radius),
                    radius: radius,
                    startAngle: .degrees(180), endAngle: .degrees(0),
                    clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Hanging banner: rectangle with a swallow-tail notch.
private struct BannerShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.14))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Workbench top: trapezoid widening toward the viewer.
private struct BenchShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let inset = rect.width * 0.06
        path.move(to: CGPoint(x: rect.minX + inset, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

extension View {
    func designShadow(_ shadow: DesignShadow) -> some View {
        self.shadow(color: Color(hex: shadow.colorHex).opacity(shadow.opacity),
                    radius: shadow.radius, x: shadow.x, y: shadow.y)
    }

    /// Bevelled plate chrome: glass/bevel gradient fill (or the
    /// texture-slot art when a slot resolves), brass gradient edge,
    /// top highlight, plate shadow. One modifier so HUD, NEXT,
    /// buttons, tools, and the tier rail share one material.
    func designPlate(palette: DesignPalette,
                     cornerRadius: CGFloat = DesignTokens.plateCornerRadius,
                     slot: DesignTextureSlot? = nil,
                     glow: Bool = false) -> some View {
        self
            .background {
                ZStack {
                    if let image = slot?.resolveImage() {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        DesignTokens.bevelGradient(palette)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(DesignTokens.brassGradient(palette),
                            lineWidth: DesignTokens.bevelWidth)
            }
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(Color.white.opacity(0.14), lineWidth: 1)
                    .padding(1.5)
                    .mask {
                        LinearGradient(colors: [.white, .clear],
                                       startPoint: .top, endPoint: .center)
                    }
            }
            .designShadow(glow ? DesignTokens.readyGlow(palette)
                               : DesignTokens.plateShadow(palette))
    }
}

// MARK: - HUD bar

/// The fused HUD: score | best | rush segments in one bevelled
/// plate, NEXT plate, pause and gear plates (row 1, 48pt), and the
/// row-2 slot (30pt) whose occupant the caller supplies — CHAIN
/// pill, notification, Bomb/Quench controls, or the retention line.
/// Total height is the locked 82pt anchor.
struct DesignHUDView<Row2: View>: View {
    var variant: LevelVariant
    var score: Int
    var best: Int
    var rushBest: Int
    var nextTier: BlobTier
    var isPaused: Bool
    var onPause: () -> Void
    var onSettings: () -> Void
    @ViewBuilder var row2: () -> Row2

    private var palette: DesignPalette { variant.palette }
    private var params: HUDParams { variant.hud }

    var body: some View {
        VStack(spacing: DesignTokens.hudRowGap) {
            HStack(spacing: params.spacing) {
                fusedPlate
                nextPlate
                plateButton(systemImage: isPaused ? "play.fill" : "pause.fill",
                            label: isPaused ? "Resume" : "Pause",
                            action: onPause)
                plateButton(systemImage: "gearshape.fill",
                            label: "Settings",
                            action: onSettings)
            }
            .frame(height: params.row1Height)
            row2()
                .frame(height: params.row2Height)
                .frame(maxWidth: .infinity)
                .designPlate(palette: palette)
        }
        .padding(.horizontal, params.outerPadding)
        .padding(.top, DesignTokens.hudTopPadding)
    }

    private var fusedPlate: some View {
        GeometryReader { geo in
            let widths = params.segmentWidths(
                screenWidth: geo.size.width + 2 * params.outerPadding
                    + params.nextPlateWidth + 2 * params.buttonPlateWidth
                    + 3 * params.spacing)
            HStack(spacing: 0) {
                segment(label: "SCORE", value: score,
                        width: widths.score, isScore: true)
                divider
                segment(label: "BEST", value: best,
                        width: widths.best, isScore: false)
                divider
                segment(label: "RUSH", value: rushBest,
                        width: widths.rush, isScore: false, isRush: true)
            }
        }
        .frame(height: params.row1Height)
        .designPlate(palette: palette, slot: DesignTextureSlot.hudPlate)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Score \(score.formatted()), best \(best.formatted()), "
            + "rush best \(rushBest.formatted())")
    }

    private var divider: some View {
        Rectangle()
            .fill(Color(hex: palette.brassMid).opacity(0.55))
            .frame(width: 1, height: params.row1Height - 14)
    }

    private func segment(label: String, value: Int, width: CGFloat,
                         isScore: Bool, isRush: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                if isRush {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 9, weight: .black))
                }
                Text(label)
                    .font(.system(size: DesignTokens.labelSize, weight: .black))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundColor(Color(hex: isRush ? palette.accent
                                            : palette.accentSoft))
            Text(value.formatted())
                .font(.system(size: isScore ? DesignTokens.scoreSize
                                            : DesignTokens.segmentValueSize,
                              weight: .bold, design: .rounded))
                .foregroundColor(Color(hex: palette.text))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
        }
        .frame(width: width, height: params.row1Height)
        .background {
            if isRush {
                DesignTokens.dangerGradient(palette).opacity(0.55)
            } else if !isScore {
                Color.white.opacity(0.03)
            }
        }
    }

    private var nextPlate: some View {
        VStack(spacing: 0) {
            Text("NEXT")
                .font(.system(size: DesignTokens.labelSize, weight: .black))
                .foregroundColor(Color(hex: palette.accentSoft))
                .lineLimit(1)
            BlobPreviewView(tier: nextTier, theme: variant.theme,
                            size: 28, orbDiameter: 28).equatable()
        }
        .frame(width: params.nextPlateWidth, height: params.row1Height)
        .designPlate(palette: palette)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Next orb: \(nextTier.name)")
    }

    private func plateButton(systemImage: String, label: String,
                             action: @escaping () -> Void) -> some View {
        Button {
            SoundManager.shared.play(.click)
            Haptics.selection()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(Color(hex: palette.text).opacity(0.95))
                .frame(width: params.buttonPlateWidth,
                       height: params.row1Height)
                .background {
                    OctagonShape(cut: 9)
                        .fill(DesignTokens.bevelGradient(palette))
                        .overlay {
                            OctagonShape(cut: 9)
                                .stroke(DesignTokens.brassGradient(palette),
                                        lineWidth: DesignTokens.bevelWidth)
                        }
                }
                .contentShape(OctagonShape(cut: 9))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The CHAIN pill: link icon, CHAIN, multiplier in accent — the
/// locked frame's pill, live from the combo count. Visible at
/// chain >= HUDParams.chainThreshold.
struct DesignChainPill: View {
    var variant: LevelVariant
    var chain: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "link")
                .font(.system(size: 13, weight: .black))
                .foregroundColor(Color(hex: variant.palette.accent))
            Text("CHAIN")
                .font(.system(size: DesignTokens.chainSize, weight: .black))
                .foregroundColor(Color(hex: variant.palette.text))
            Text("×\(chain)")
                .font(.system(size: DesignTokens.chainSize + 3,
                              weight: .black, design: .rounded))
                .foregroundColor(Color(hex: variant.palette.accent))
        }
        .frame(width: variant.hud.chainPillWidth, height: 26)
        .background {
            Capsule().fill(DesignTokens.dangerGradient(variant.palette))
        }
        .overlay {
            Capsule().stroke(DesignTokens.brassGradient(variant.palette),
                             lineWidth: DesignTokens.bevelWidth)
        }
        .designShadow(DesignTokens.chainGlow(variant.palette))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chain times \(chain)")
    }
}

// MARK: - Tool plates

/// Pressed state for tool plates: the plate brightens, glows, and
/// dips — layered on the live ready/locked/used state.
private struct DesignToolButtonStyle: ButtonStyle {
    var palette: DesignPalette
    var state: ToolPlateState
    var params: ToolParams

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && state == .ready
        return configuration.label
            .background {
                ZStack {
                    if let image = DesignTextureSlot.toolPlate.resolveImage() {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        DesignTokens.bevelGradient(palette)
                    }
                    if state == .ready {
                        Color(hex: palette.accent).opacity(pressed ? 0.30 : 0.12)
                    } else if state == .locked {
                        Color.black.opacity(0.45)
                    } else if state == .used {
                        Color.black.opacity(0.35)
                    }
                }
                .clipShape(OctagonShape(cut: params.octagonCut))
            }
            .overlay {
                OctagonShape(cut: params.octagonCut)
                    .stroke(state == .ready
                                ? Color(hex: palette.brassLight)
                                : Color(hex: palette.brassMid).opacity(0.5),
                            lineWidth: DesignTokens.bevelWidth)
            }
            .overlay(alignment: .top) {
                OctagonShape(cut: params.octagonCut)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
                    .padding(1.5)
                    .mask {
                        LinearGradient(colors: [.white, .clear],
                                       startPoint: .top, endPoint: .center)
                    }
            }
            .scaleEffect(pressed ? 0.97 : 1)
            .designShadow(state == .ready
                          ? DesignTokens.readyGlow(palette)
                          : DesignTokens.plateShadow(palette))
    }
}

/// One octagonal beveled tool plate: icon + name, state caption,
/// ready/locked/used/pressed rendering from ToolPlateState.
struct DesignToolPlate: View {
    var variant: LevelVariant
    var tool: JarTool
    var state: ToolPlateState
    var width: CGFloat
    var accessibilityLabel: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                HStack(spacing: 5) {
                    Image(systemName: iconName)
                    Text(tool.name)
                }
                .font(.system(size: DesignTokens.toolNameSize, weight: .bold))
                Text(stateCaption)
                    .font(.system(size: DesignTokens.toolStateSize, weight: .black))
                    .foregroundColor(Color(hex: variant.palette.muted)
                        .opacity(state == .ready ? 0.95 : 0.7))
            }
            .foregroundColor(Color(hex: variant.palette.text)
                .opacity(state == .locked ? 0.5 : 0.97))
            .frame(width: width, height: variant.tools.plateHeight)
            .contentShape(OctagonShape(cut: variant.tools.octagonCut))
        }
        .buttonStyle(DesignToolButtonStyle(palette: variant.palette,
                                           state: state,
                                           params: variant.tools))
        .disabled(state == .used)
        .accessibilityLabel(accessibilityLabel)
    }

    private var iconName: String {
        switch state {
        case .used: return "checkmark.circle.fill"
        case .locked: return "lock.fill"
        case .ready, .pressed: return tool.systemImage
        }
    }

    private var stateCaption: String {
        switch state {
        case .ready, .pressed: return "READY"
        case .locked: return "LOCKED"
        case .used: return "USED"
        }
    }
}

// MARK: - Tier strip

/// Large tier orbs on a brass rail with chevrons, inside the locked
/// 34pt footer band. Orbs use the existing orb assets through
/// BlobPreviewView at TierStripParams diameters.
struct DesignTierStrip: View {
    var variant: LevelVariant

    var body: some View {
        HStack(spacing: variant.tierStrip.spacing) {
            Text("TIERS")
                .font(.system(size: 11, weight: .black))
                .foregroundColor(Color(hex: variant.palette.muted))
            ForEach(BlobTier.allCases) { tier in
                let diameter = variant.tierStrip.diameter(for: tier)
                BlobPreviewView(tier: tier, theme: variant.theme,
                                size: diameter,
                                orbDiameter: diameter).equatable()
                if tier != .prism {
                    Image(systemName: "chevron.right")
                        .font(.system(size: variant.tierStrip.chevronSize,
                                      weight: .black))
                        .foregroundColor(Color(hex: variant.palette.brassMid))
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: variant.tierStrip.stripHeight)
        .designPlate(palette: variant.palette,
                     cornerRadius: variant.tierStrip.stripHeight / 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Tier ladder: "
            + BlobTier.allCases.map(\.name).joined(separator: ", "))
    }
}

// MARK: - Backdrop

/// Procedural forge backdrop: painted base layer (texture slot,
/// dimmed), furnace arch with glow on the left, hanging banner with
/// variant tint/text on the right, workbench along the bottom,
/// drifting ember dots, vignette. Parameterised by BackdropParams —
/// an event variant restyles it with parameters only.
struct DesignBackdropView: View {
    var variant: LevelVariant

    private var palette: DesignPalette { variant.palette }
    private var params: BackdropParams { variant.backdrop }

    // Deterministic ember positions (fractions of the frame), so the
    // backdrop is reproducible frame to frame and capture to capture.
    private static let embers: [(x: CGFloat, y: CGFloat, r: CGFloat)] = [
        (0.12, 0.22, 2.2), (0.30, 0.14, 1.6), (0.55, 0.20, 1.8),
        (0.78, 0.12, 2.4), (0.90, 0.30, 1.5), (0.06, 0.48, 1.7),
        (0.94, 0.55, 2.0), (0.22, 0.66, 1.4), (0.84, 0.72, 1.6),
        (0.45, 0.08, 1.3), (0.68, 0.42, 1.2), (0.16, 0.84, 1.8),
    ]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [Color(hex: palette.ink),
                             Color(hex: palette.panelBottom),
                             Color(hex: palette.ink)],
                    startPoint: .top, endPoint: .bottom)
                if let base = DesignTextureSlot.backdropBase.resolveImage() {
                    Image(uiImage: base)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .opacity(params.baseImageOpacity)
                        .colorMultiply(baseTint)
                }
                if params.showFurnace { furnace(in: geo.size) }
                if params.showBanner { banner(in: geo.size) }
                if params.showBench { bench(in: geo.size) }
                emberDots(in: geo.size)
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

    private var baseTint: Color {
        switch variant.kind {
        case .frost: return Color(red: 0.62, green: 0.80, blue: 1.0)
        case .gold: return Color(red: 1.0, green: 0.88, blue: 0.66)
        case .classic: return .white
        }
    }

    private func furnace(in size: CGSize) -> some View {
        let width: CGFloat = 150
        let height: CGFloat = 210
        return ZStack {
            ArchShape()
                .fill(Color(hex: palette.panelTop).opacity(0.9))
            ArchShape()
                .stroke(Color(hex: palette.brassDark).opacity(0.8),
                        style: StrokeStyle(lineWidth: 7, dash: [11, 6]))
            ArchShape()
                .fill(RadialGradient(
                    colors: [Color(hex: palette.furnace)
                                .opacity(0.95 * params.furnaceIntensity),
                             Color(hex: palette.danger)
                                .opacity(0.55 * params.furnaceIntensity),
                             .clear],
                    center: UnitPoint(x: 0.5, y: 0.78),
                    startRadius: 4, endRadius: width * 0.72))
                .padding(14)
            Ellipse()
                .fill(Color(hex: palette.furnace)
                    .opacity(0.75 * params.furnaceIntensity))
                .frame(width: 54, height: 30)
                .blur(radius: 9)
                .offset(y: height * 0.30)
        }
        .frame(width: width, height: height)
        .position(x: width * 0.30, y: size.height * 0.36)
    }

    private func banner(in size: CGSize) -> some View {
        let tint = Color(hex: params.bannerTintHex ?? palette.banner)
        return VStack(spacing: 0) {
            Capsule()
                .fill(DesignTokens.brassGradient(palette))
                .frame(width: 84, height: 5)
            ZStack {
                if let image = DesignTextureSlot.backdropBanner.resolveImage() {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 72, height: 168)
                        .clipShape(BannerShape())
                } else {
                    BannerShape().fill(tint.opacity(0.94))
                    BannerShape()
                        .stroke(Color(hex: palette.bannerTrim).opacity(0.9),
                                lineWidth: 2)
                        .padding(3)
                }
                VStack(spacing: 7) {
                    ZStack {
                        Image(systemName: "hammer.fill")
                            .rotationEffect(.degrees(-38))
                            .offset(x: -7)
                        Image(systemName: "hammer.fill")
                            .rotationEffect(.degrees(38))
                            .offset(x: 7)
                    }
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Color(hex: palette.bannerTrim))
                    Text(params.bannerText)
                        .font(.system(size: DesignTokens.bannerSize,
                                      weight: .black))
                        .multilineTextAlignment(.center)
                        .foregroundColor(Color(hex: palette.bannerTrim))
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                }
                .padding(.bottom, 18)
            }
            .frame(width: 72, height: 168)
        }
        .position(x: size.width - 52, y: size.height * 0.27)
    }

    private func bench(in size: CGSize) -> some View {
        ZStack(alignment: .top) {
            BenchShape()
                .fill(LinearGradient(
                    colors: [Color(hex: palette.panelTop),
                             Color(hex: palette.ink)],
                    startPoint: .top, endPoint: .bottom))
            Rectangle()
                .fill(Color(hex: palette.brassMid).opacity(0.75))
                .frame(height: 2)
                .padding(.horizontal, size.width * 0.06)
            Ellipse()
                .fill(Color(hex: palette.furnace)
                    .opacity(0.28 * params.furnaceIntensity))
                .frame(width: size.width * 0.55, height: 26)
                .blur(radius: 14)
                .offset(y: 8)
        }
        .frame(width: size.width, height: params.benchHeight)
        .position(x: size.width / 2,
                  y: size.height - params.benchHeight / 2)
    }

    private func emberDots(in size: CGSize) -> some View {
        ZStack {
            ForEach(Array(Self.embers.enumerated()), id: \.offset) { _, ember in
                Circle()
                    .fill(Color(hex: palette.furnace).opacity(0.75))
                    .frame(width: ember.r * 2, height: ember.r * 2)
                    .position(x: size.width * ember.x,
                              y: size.height * ember.y)
            }
        }
    }
}
