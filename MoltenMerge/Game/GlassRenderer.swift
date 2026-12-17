import SpriteKit
import CoreImage
import UIKit

/// Procedural visual core for Molten Merge, adapted from Molten's
/// GlassRenderer: studio backdrop, glowing glass blobs with rim light and
/// halo, merge bursts, combo popups, and the glass jar.
/// Everything is generated in code via UIGraphicsImageRenderer -> SKTexture.
enum GlassRenderer {

    /// Package H (review B1): the effective Reduce Motion value. Set by
    /// GameViewModel.applyReduceMotion() from the system switch plus
    /// the in-app override (MergeGame.reduceMotionKey); defaults to the
    /// system value. Every effect in this file reads this flag — never
    /// reduceMotion directly, so the in-app
    /// toggle actually works.
    static var reduceMotion = UIAccessibility.isReduceMotionEnabled

    // MARK: - Texture helpers

    /// Cached soft round particle dot (white core fading to transparent).
    private static let softDotTexture: SKTexture = {
        let size = CGSize(width: 32, height: 32)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            let colors = [
                UIColor(white: 1, alpha: 1).cgColor,
                UIColor(white: 1, alpha: 0.4).cgColor,
                UIColor(white: 1, alpha: 0).cgColor,
            ] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: colors,
                                      locations: [0, 0.4, 1])!
            c.drawRadialGradient(gradient,
                                 startCenter: CGPoint(x: 16, y: 16), startRadius: 0,
                                 endCenter: CGPoint(x: 16, y: 16), endRadius: 16,
                                 options: [])
        }
        return SKTexture(image: image)
    }()

    private static func radialTexture(size: CGSize,
                                      stops: [(CGFloat, UIColor)],
                                      radius: CGFloat? = nil) -> SKTexture {
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let r = radius ?? max(size.width, size.height) * 0.5
            let colors = stops.map { $0.1.cgColor } as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: colors,
                                      locations: stops.map { $0.0 })!
            c.drawRadialGradient(gradient,
                                 startCenter: center, startRadius: 0,
                                 endCenter: center, endRadius: r,
                                 options: [])
        }
        return SKTexture(image: image)
    }

    /// Cached cherry-blossom petal used by the Sakura theme.
    private static let petalTexture: SKTexture = {
        let size = CGSize(width: 24, height: 24)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            let colors = [
                UIColor(red: 1, green: 0.85, blue: 0.9, alpha: 1).cgColor,
                UIColor(red: 1, green: 0.6, blue: 0.72, alpha: 0.9).cgColor,
                UIColor(red: 1, green: 0.6, blue: 0.72, alpha: 0).cgColor,
            ] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: colors,
                                      locations: [0, 0.55, 1])!
            c.drawRadialGradient(gradient,
                                 startCenter: CGPoint(x: 12, y: 12), startRadius: 0,
                                 endCenter: CGPoint(x: 12, y: 12), endRadius: 12,
                                 options: [])
        }
        return SKTexture(image: image)
    }()

    // MARK: - Batch 1 art (wired Dec 9)

    /// Batch 1 art (Dec 8, verified): forge backdrop, glass jar, six tier
    /// orbs, burst shards, drop guide. Loaded by asset-catalog name; nil
    /// when the asset is missing, so every call site falls back to the
    /// procedural renderer instead of crashing or drawing nothing.
    static func artTexture(named name: String) -> SKTexture? {
        guard let image = UIImage(named: name) else { return nil }
        return SKTexture(image: image)
    }

    /// Frostbite cold recolour of a named asset, cached (Package K
    /// frost whole-screen; Package M selective remap). A plain hue
    /// rotation cannot make the warm jar blue: r4 measured the
    /// 170-degree rotation landing the amber body (source hue ~18)
    /// at 188 (teal, 64% of rim pixels) and magenta highlights
    /// (~320) at ~130 (green bands on the right wall) — residuals
    /// from opposite sides of the wheel, so no single rotation
    /// fixes both. Package M rotates 192 degrees (amber body ->
    /// ~210 blue), then pulls every hue toward 215 with a tanh
    /// compression and desaturates by distance from blue, so
    /// off-hue reflections read as pale ice instead of teal/green/
    /// olive bands. Simulated on the r4 capture's rim pixels:
    /// median hue 185 -> 208, teal (180-195) share 63% -> 3%.
    /// CI re-measures the rendered rim (measure-frost-rim.py).
    /// Alpha and value are preserved; nil on failure so callers
    /// fall back to the original texture.
    static let frostHueRotation: CGFloat = 192  // degrees
    static let frostSaturation: CGFloat = 0.55
    private static var frostCache: [String: SKTexture] = [:]
    static func frostTexture(named name: String) -> SKTexture? {
        if let cached = frostCache[name] { return cached }
        guard let image = UIImage(named: name), let cg = image.cgImage else { return nil }
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = CGFloat(pixels[i + 3]) / 255
            guard a > 0 else { continue }
            // Unpremultiply (clamped), transform in HSV, repremultiply.
            var r = min(1, CGFloat(pixels[i]) / 255 / a)
            var g = min(1, CGFloat(pixels[i + 1]) / 255 / a)
            var b = min(1, CGFloat(pixels[i + 2]) / 255 / a)
            let mx = max(r, g, b), mn = min(r, g, b), delta = mx - mn
            var hue: CGFloat = 0
            if delta > 0 {
                if mx == r { hue = 60 * ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
                else if mx == g { hue = 60 * ((b - r) / delta + 2) }
                else { hue = 60 * ((r - g) / delta + 4) }
                if hue < 0 { hue += 360 }
            }
            let sat = mx > 0 ? delta / mx : 0
            let rotated = (hue + Self.frostHueRotation).truncatingRemainder(dividingBy: 360)
            var d = rotated - 215
            if d > 180 { d -= 360 } else if d < -180 { d += 360 }
            let newHue = 215 + 70 * tanh(d / 70)
            let falloff = 0.35 + 0.65 * exp(-(d / 70) * (d / 70))
            let newSat = sat * Self.frostSaturation * falloff
            let c = mx * newSat
            let x = c * (1 - abs((newHue / 60).truncatingRemainder(dividingBy: 2) - 1))
            let m = mx - c
            switch newHue {
            case ..<60: (r, g, b) = (c, x, 0)
            case ..<120: (r, g, b) = (x, c, 0)
            case ..<180: (r, g, b) = (0, c, x)
            case ..<240: (r, g, b) = (0, x, c)
            case ..<300: (r, g, b) = (x, 0, c)
            default: (r, g, b) = (c, 0, x)
            }
            pixels[i] = UInt8(min(255, (r + m) * a * 255))
            pixels[i + 1] = UInt8(min(255, (g + m) * a * 255))
            pixels[i + 2] = UInt8(min(255, (b + m) * a * 255))
        }
        guard let rendered = context.makeImage() else { return nil }
        let texture = SKTexture(cgImage: rendered)
        frostCache[name] = texture
        return texture
    }

    /// Jar glass texture for a theme: frostbite gets the recoloured
    /// cold jar; every other theme the original warm glass.
    static func jarTexture(theme: BlobTheme) -> SKTexture? {
        if theme == .frostbite, let cold = frostTexture(named: "jar-glass") {
            return cold
        }
        return artTexture(named: "jar-glass")
    }

    /// The orb art texture for a tier in an art-backed theme, or nil
    /// when the asset is missing / the theme is procedural. Classic is
    /// the Batch 1 set; Molten Gold and Frostbite are the glossy sets
    /// Henry thumbs-upped Dec 11 (locked — wired as-is, not restyled).
    /// Exact tier -> catalog asset mapping for the art-backed sets.
    /// Gold/Frost are the locked masters Henry thumbs-upped; this
    /// table is the mapping acceptance pins, and
    /// scripts/verify-locked-jar.py hash-pins the files behind
    /// these names so a swapped/extracted replacement fails CI.
    static func orbArtAssetName(for tier: BlobTier,
                                theme: BlobTheme = .classic) -> String? {
        let prefix: String
        switch theme {
        case .classic: prefix = "orb"
        case .moltenGold: prefix = "orb-gold"
        case .frostbite: prefix = "orb-frost"
        case .sakura, .nebula, .emberflare: return nil
        }
        switch tier {
        case .spark: return "\(prefix)-tier1-spark"
        case .ember: return "\(prefix)-tier2-ember"
        case .flame:
            // Painted masters round 2 (Henry approved integration
            // Dec 16, 2026): classic tier 3 is the new jade orb, so
            // the classic ladder renders v17's green slot. The
            // shipped cobalt master stays in the catalog untouched
            // (orb-tier3-flame); Gold/Frost tier 3 are the locked
            // masters and keep their names.
            return theme == .classic ? "orb-tier3-jade"
                : "\(prefix)-tier3-flame"
        case .ruby: return "\(prefix)-tier4-ruby"
        case .star: return "\(prefix)-tier5-violet"
        case .prism:
            // Painted masters round 2: classic Prism is the faceted
            // crystal, not the shipped pearlescent swirl. The
            // pearlescent master stays in the catalog untouched
            // (orb-tier6-prism, the alternate/skin source);
            // Gold/Frost prisms are locked and unchanged.
            return theme == .classic ? "orb-tier6-prism-faceted"
                : "\(prefix)-tier6-prism"
        }
    }

    static func orbArtTexture(for tier: BlobTier, theme: BlobTheme = .classic) -> SKTexture? {
        guard let name = orbArtAssetName(for: tier, theme: theme) else { return nil }
        return artTexture(named: name)
    }

    /// Fraction of the 256px orb PNG the painted disc actually fills.
    /// Measured from the PNGs' alpha bboxes (disc px / 256): the discs
    /// grow with the tier (134 -> 240), so each tier's sprite must be
    /// scaled by its own fraction for the painted disc to equal the
    /// physics diameter (2r). Displaying every PNG at 2r x 2r would
    /// shrink Spark to half its collision size and leave Prism nearly
    /// right — the pile would read wrong and merges would look like
    /// orbs touching before their visuals meet.
    static func orbArtDiscFraction(for tier: BlobTier, theme: BlobTheme = .classic) -> CGFloat {
        // All three glossy sets (Classic mock-ladder, Gold,
        // Frostbite): every disc is 942px of the 1024 canvas,
        // centred (measured alpha bbox 41...983 on all eighteen).
        return 942 / 1024
    }

    /// The drop-guide art texture, or nil when the asset is missing.
    static func dropGuideArtTexture() -> SKTexture? {
        artTexture(named: "drop-guide")
    }

    // MARK: - Studio background

    /// Foreground glass: the Batch 1 jar art with its body interior cut
    /// out at runtime, so orbs render BETWEEN the rear glass (z -2) and
    /// this frame (z 5) — the review's "separate rear-glass + foreground-
    /// glass layers" rule. A single opaque jar image over the physics
    /// arena is forbidden; this is the split that makes it legal.
    ///
    /// The interior is cleared in image space (y-down), x 0.185..0.815,
    /// y 0.16..0.81 — the physics interior: bandedJar maps image
    /// x 0.185..0.815 to jarLeft..jarRight, so the cleared
    /// interior matches the playfield and no frame column sits over a
    /// wall-hugging orb. (The old 0.26..0.74 cutout left a 0.30-alpha
    /// near-white column over the outer 37pt of the interior on each
    /// side — Package H, review A2-3.) What remains is the rim, the
    /// outer wall columns, and the base foot — the frame around the
    /// pile, never a sheet over it. The frame is drawn at alpha 0.45:
    /// the Batch 1 columns are near-white, and at full opacity they
    /// would wash out the wall-adjacent orbs; 0.45 is safe now that the
    /// cutout matches the interior (Package F used 0.30 because the
    /// old cutout left the columns over the orbs). The texture is
    /// built once and cached; the node is rebuilt per layout like the
    /// rear jar, and takes the same shop tint.
    private static func jarFrameTexture(theme: BlobTheme) -> SKTexture? {
        // Frostbite: frame cut from the recoloured cold jar so rim,
        // walls, and base match the rear glass.
        let source: UIImage?
        if theme == .frostbite, let cold = frostTexture(named: "jar-glass") {
            source = UIImage(cgImage: cold.cgImage())
        } else {
            source = UIImage(named: "jar-glass")
        }
        guard let image = source else { return nil }
        let size = image.size
        let frame = UIGraphicsImageRenderer(size: size).image { ctx in
            image.draw(at: .zero)
            ctx.cgContext.setBlendMode(.clear)
            ctx.cgContext.fill(CGRect(x: size.width * 0.185, y: size.height * 0.16,
                                      width: size.width * 0.63, height: size.height * 0.65))
        }
        return SKTexture(image: frame)
    }

    /// The foreground glass node. Uses jarSpriteGeometry, so the frame
    /// aligns exactly with the rear jar. Returns an empty node when the
    /// art is missing; the rear jar's procedural fallback covers it.
    /// Package J: the jar art is drawn in three horizontal bands —
    /// rim, wall columns, base — so a tall jar stretches only the
    /// straight columns. Whole-sprite scaling distorted the vessel
    /// ~20% on short/wide phones and would squash the rim/base now
    /// that the jar is its intended height. Band heights use the
    /// native 1024x1280 aspect exactly (rim/base within 2% native);
    /// the mid band absorbs the height difference. The foreground
    /// cutout starts at image y 0.16 so no 0.45-alpha sheet sits
    /// over the danger zone (other-guys review).
    static func bandedJar(texture: SKTexture, rect: CGRect, z: CGFloat,
                          alpha: CGFloat, tint: UIColor?, name: String,
                          minBaseY: CGFloat = -18) -> SKNode {
        let root = SKNode()
        root.name = name
        let jarLeft = rect.minX + 12, jarRight = rect.maxX - 12
        let floorY = rect.minY + 12, mouthY = rect.maxY - 24
        let spriteW = (jarRight - jarLeft) / 0.63
        let scale = spriteW / 1024
        let topH = 0.20 * 1280 * scale
        let topBandTop = mouthY + 0.013 * 1280 * scale
        let botBandTop = floorY + 0.005 * 1280 * scale
        // Package K: cap the base band so the jar foot keeps a real
        // screen margin. Package L: minBaseY is now the footer
        // shelf (80pt), so the base band is short; it CROPS the
        // top slice of the base texture instead of squashing the
        // whole foot curve into a few points — the wall columns
        // end cleanly on the footer, TIERS/tools no longer sit
        // on the vessel.
        let nativeBotH = 0.19 * 1280 * scale
        let botH = min(nativeBotH, max(8, botBandTop - minBaseY))
        let botFrac = botH / nativeBotH
        // Texture rects are y-up: top band image y 0...0.20 is
        // texture y 0.80...1.0, and so on.
        let bands: [(CGRect, CGFloat, CGFloat)] = [
            (CGRect(x: 0, y: 0.80, width: 1, height: 0.20), topH, topBandTop - topH / 2),
            (CGRect(x: 0, y: 0.19, width: 1, height: 0.61),
             (topBandTop - topH) - botBandTop, (topBandTop - topH + botBandTop) / 2),
            (CGRect(x: 0, y: 0.19 - 0.19 * botFrac, width: 1, height: 0.19 * botFrac),
             botH, botBandTop - botH / 2),
        ]
        for (texRect, height, centerY) in bands {
            let sprite = SKSpriteNode(texture: SKTexture(rect: texRect, in: texture))
            sprite.size = CGSize(width: spriteW, height: height)
            sprite.position = CGPoint(x: (jarLeft + jarRight) / 2, y: centerY)
            sprite.zPosition = z
            sprite.alpha = alpha
            if let tint {
                sprite.color = tint
                sprite.colorBlendFactor = 0.35
            }
            root.addChild(sprite)
        }
        return root
    }

    // MARK: - Locked v17 jar (Package O, Henry thumbs-up Dec 12)

    /// Locked Molten v17 static jar, wired as-is: game layers
    /// 01 (rear) + 03/04/05/06 (front) ship byte-identical to the
    /// v17 pack (hash-pinned by scripts/verify-locked-jar.py).
    /// Layer 02 (baked contents/sparks) is deliberately NOT shipped:
    /// the live physics orbs are the contents, rendering between
    /// the rear glass (z -2) and the front glass (z 40), so moving
    /// orbs replace the baked pile instead of sitting under it.
    /// No tint (shop jarTint is ignored on the locked jar — a
    /// tinted lock is a restyle; tint still applies to backdrop),
    /// no alpha reduction, no recolour — except Frostbite,
    /// whose whole-screen cold theme recolours the same layers via
    /// frostTexture (the locked warm look is Classic/Gold).
    ///
    /// Geometry: the art canvas is 852x1846, jar interior x 71...780,
    /// rim y 471...660, straight wall 660...1322, foot 1322...1457
    /// (measured alpha runs). The interior maps exactly onto the
    /// physics interior (jarLeft...jarRight, floorY); rim and foot
    /// keep native aspect at that scale; only the straight wall
    /// band stretches vertically to the taller physics jar (the
    /// locked frame's jar is ~53% of frame height, the game's is
    /// ~71%). That wall stretch is the one named adaptation —
    /// everything else is the locked pixels at uniform scale.
    static let lockedJarRearAsset = "jar-v17-rear"
    static let lockedJarFrontAssets = [
        "jar-v17-frame", "jar-v17-front-tint",
        "jar-v17-foot", "jar-v17-highlights",
    ]
    /// Art-space constants (px, 852x1846 canvas, y down).
    static let lockedJarCanvas = CGSize(width: 852, height: 1846)
    static let lockedJarInnerLeft: CGFloat = 71
    static let lockedJarInnerRight: CGFloat = 780
    static let lockedJarBands: [(top: CGFloat, bottom: CGFloat)] = [
        (471, 660), (660, 1322), (1322, 1457),
    ]

    static func lockedJarTexture(named name: String, theme: BlobTheme) -> SKTexture? {
        if theme == .frostbite, let cold = frostTexture(named: name) {
            return cold
        }
        return artTexture(named: name)
    }

    static var lockedJarAssetsLoad: Bool {
        ([lockedJarRearAsset] + lockedJarFrontAssets).allSatisfy {
            artTexture(named: $0) != nil
        }
    }

    /// One locked layer as three band sprites (rim / wall / foot)
    /// sharing the interior mapping. `rect` is the same jar rect
    /// jarNode/jarForegroundNode receive (physics interior inset
    /// by 12pt on each side, mouth 24pt below rect top).
    static func lockedJarLayer(texture: SKTexture, rect: CGRect,
                               z: CGFloat, name: String,
                               minBaseY: CGFloat = -18) -> SKNode {
        let root = SKNode()
        root.name = name
        let jarLeft = rect.minX + 12, jarRight = rect.maxX - 12
        let floorY = rect.minY + 12, mouthY = rect.maxY - 24
        let scale = (jarRight - jarLeft)
            / (lockedJarInnerRight - lockedJarInnerLeft)
        let spriteW = lockedJarCanvas.width * scale
        let centerX = (jarLeft + jarRight) / 2
            + (lockedJarCanvas.width / 2
               - (lockedJarInnerLeft + lockedJarInnerRight) / 2) * scale
        let rimTop = mouthY + 10
        let rimH = (lockedJarBands[0].bottom - lockedJarBands[0].top) * scale
        // Foot crops at the footer shelf (minBaseY), like the old
        // banded base: the locked foot sits ABOVE the tool buttons,
        // so it must not slide under the SwiftUI footer chrome.
        // Only the top slice of the foot band shows; the crop is a
        // named adaptation alongside the wall stretch.
        let footNativeH = (lockedJarBands[2].bottom - lockedJarBands[2].top) * scale
        let footH = min(footNativeH, max(8, floorY - minBaseY))
        let spans: [(top: CGFloat, bottom: CGFloat)] = [
            (rimTop, rimTop - rimH),
            (rimTop - rimH, floorY),
            (floorY, floorY - footH),
        ]
        for (index, (band, span)) in zip(lockedJarBands, spans).enumerated() {
            // Foot band texture crops proportionally from its top.
            let bandBottom = index == 2
                ? band.top + (band.bottom - band.top) * (footH / footNativeH)
                : band.bottom
            let texRect = CGRect(
                x: 0,
                y: 1 - bandBottom / lockedJarCanvas.height,
                width: 1,
                height: (bandBottom - band.top) / lockedJarCanvas.height)
            let sprite = SKSpriteNode(texture: SKTexture(rect: texRect, in: texture))
            sprite.size = CGSize(width: spriteW, height: span.top - span.bottom)
            sprite.position = CGPoint(x: centerX, y: (span.top + span.bottom) / 2)
            sprite.zPosition = z
            sprite.name = name
            root.addChild(sprite)
        }
        return root
    }

    static func jarForegroundNode(rect: CGRect, tint: UIColor? = nil,
                                  theme: BlobTheme = .classic,
                                  minBaseY: CGFloat = -18) -> SKNode {
        // Locked v17 front glass (03 frame/walls, 04 front tint,
        // 05 foot/lip, 06 highlights) in pack order over the orbs.
        if lockedJarAssetsLoad {
            let root = SKNode()
            root.name = "jarFrame"
            for (index, asset) in lockedJarFrontAssets.enumerated() {
                guard let texture = lockedJarTexture(named: asset, theme: theme)
                else { continue }
                root.addChild(lockedJarLayer(
                    texture: texture, rect: rect,
                    z: ZLayer.jarFrame + CGFloat(index) * 0.1,
                    name: asset, minBaseY: minBaseY))
            }
            return root
        }
        guard let frame = jarFrameTexture(theme: theme) else { return SKNode() }
        return bandedJar(texture: frame, rect: rect, z: ZLayer.jarFrame,
                         alpha: 0.45, tint: theme == .frostbite ? nil : tint,
                         name: "jarFrame", minBaseY: minBaseY)
    }

    // MARK: - Dropper claw (look fix)

    /// The dropper claw holding the current orb. Painted kit-01
    /// mechanism by default: post / mount / left+right prongs /
    /// hub sprites at frame scale s = frameWidth / 852, prongs
    /// rotating about their manifest shoulder frameAnchors for
    /// the held tier's ACTUAL displayed diameter (grip
    /// registration, KitLayout.gripPose — staging and production
    /// share this contract; there is no staged grip diameter).
    /// Local origin is the held orb's
    /// centre (the grip centre), so aim/drop geometry is
    /// unchanged: the orb spawns where the claw held it, at 0.88
    /// display scale. The painted post runs up behind the HUD
    /// plate, as in the kit frame. Prong pivots are named
    /// "prongL"/"prongR" and carry the grip pose as their resting
    /// zRotation; the release animation opens relative to it.
    /// Only if painted parts fail to resolve, use the existing
    /// articulated procedural brass mechanism below.
    static func dropperContents(radius: CGFloat, tier: BlobTier, theme: BlobTheme,
                                variant: LevelVariant? = nil,
                                frameWidth: CGFloat = 393) -> SKNode {
        let root = SKNode()
        let params = variant?.claw ?? .standard
        let palette = (variant != nil && variant!.theme == theme)
            ? variant!.palette
            : DesignPalette.palette(for: DesignThemeKind(theme: theme))
        let brass = palette.uiColor(palette.brassMid)
        let brassLight = palette.uiColor(palette.brassLight)
        let brassDark = palette.uiColor(palette.brassDark)
        let obsidian = palette.uiColor(palette.ink)
        let accent = palette.uiColor(palette.accent)
        let displayRadius = radius * params.gripScale
        let hubY = displayRadius + 6
        // Held orb, at 0.88 scale — glossy game art, never a kit
        // part. Keep the pads in front of its edges so the loaded
        // orb reads as seated in the physical grip.
        let held = mergeBlobNode(radius: radius, tier: tier, theme: theme)
        held.setScale(params.gripScale)
        held.name = "heldOrb"
        if let painted = paintedClawContents(
            kind: variant?.kind ?? DesignThemeKind(theme: theme),
            displayDiameter: displayRadius * 2,
            frameWidth: frameWidth) {
            root.addChild(painted)
            held.zPosition = 21.5 // pads occlude the orb edges, not vice versa
            root.addChild(held)
            return root
        }
        root.addChild(held)
        // A single flat plate cannot articulate. If the kit parts are
        // unavailable, fall back to the existing articulated mechanism.
        // Production sign-off requires all painted kit textures resolve.
        // Post: the vertical rod the claw hangs from, with a collar.
        // Post top = hubY + 20 = displayRadius + 26 (locked top).
        let post = SKShapeNode(rectOf: CGSize(width: params.postWidth, height: 12),
                               cornerRadius: 3)
        post.position = CGPoint(x: 0, y: hubY + 14)
        post.fillColor = brassDark
        post.strokeColor = obsidian
        post.lineWidth = 1
        post.zPosition = 2
        post.name = "clawPost"
        root.addChild(post)
        let postHighlight = SKShapeNode(rectOf: CGSize(width: 3, height: 11),
                                        cornerRadius: 1.5)
        postHighlight.position = CGPoint(x: -2, y: hubY + 14)
        postHighlight.fillColor = brassLight
        postHighlight.strokeColor = .clear
        postHighlight.zPosition = 3
        root.addChild(postHighlight)
        let collar = SKShapeNode(rectOf: CGSize(width: 20, height: 6),
                                 cornerRadius: 3)
        collar.position = CGPoint(x: 0, y: hubY + 9)
        collar.fillColor = brass
        collar.strokeColor = brassDark
        collar.lineWidth = 1
        collar.zPosition = 3
        collar.name = "clawCollar"
        root.addChild(collar)
        // Stem: hub up to the mount plate.
        let stem = SKShapeNode(rectOf: CGSize(width: 9, height: 12))
        stem.position = CGPoint(x: 0, y: hubY + 5)
        stem.fillColor = obsidian
        stem.strokeColor = .clear
        stem.zPosition = 2
        root.addChild(stem)
        // Mount plate: octagonal brass casting spanning the hub,
        // inner plate + rivets so it reads as machined metal, not
        // the flat tan bar of the Dec 15 capture.
        let mountPath = UIBezierPath()
        let mw = params.mountWidth / 2, mh = params.mountHeight / 2
        let cut: CGFloat = 6
        mountPath.move(to: CGPoint(x: -mw + cut, y: -mh))
        mountPath.addLine(to: CGPoint(x: mw - cut, y: -mh))
        mountPath.addLine(to: CGPoint(x: mw, y: -mh + cut))
        mountPath.addLine(to: CGPoint(x: mw, y: mh - cut))
        mountPath.addLine(to: CGPoint(x: mw - cut, y: mh))
        mountPath.addLine(to: CGPoint(x: -mw + cut, y: mh))
        mountPath.addLine(to: CGPoint(x: -mw, y: mh - cut))
        mountPath.addLine(to: CGPoint(x: -mw, y: -mh + cut))
        mountPath.close()
        let mount = SKShapeNode(path: mountPath.cgPath)
        mount.position = CGPoint(x: 0, y: hubY + 11)
        mount.fillColor = brass
        mount.strokeColor = brassDark
        mount.lineWidth = 1.5
        mount.zPosition = 2
        mount.name = "clawMount"
        root.addChild(mount)
        let mountInner = SKShapeNode(
            rectOf: CGSize(width: params.mountWidth - 14, height: 5),
            cornerRadius: 2.5)
        mountInner.position = CGPoint(x: 0, y: hubY + 11)
        mountInner.fillColor = brassDark
        mountInner.strokeColor = brassLight
        mountInner.lineWidth = 0.75
        mountInner.zPosition = 3
        root.addChild(mountInner)
        for side: CGFloat in [-1, 1] {
            let rivet = SKShapeNode(circleOfRadius: 2.4)
            rivet.position = CGPoint(x: side * (mw - 7), y: hubY + 11)
            rivet.fillColor = brassLight
            rivet.strokeColor = brassDark
            rivet.lineWidth = 0.75
            rivet.zPosition = 4
            root.addChild(rivet)
        }
        // Hub: layered brass discs, obsidian core, accent gem,
        // rivet ring — the mechanism's centre, in front of the orb.
        let hubOuter = SKShapeNode(circleOfRadius: params.hubRadius + 2)
        hubOuter.position = CGPoint(x: 0, y: hubY)
        hubOuter.fillColor = brassDark
        hubOuter.strokeColor = obsidian
        hubOuter.lineWidth = 1
        hubOuter.zPosition = 2
        hubOuter.name = "clawHub"
        root.addChild(hubOuter)
        let hub = SKShapeNode(circleOfRadius: params.hubRadius)
        hub.position = CGPoint(x: 0, y: hubY)
        hub.fillColor = brass
        hub.strokeColor = brassLight
        hub.lineWidth = 1.25
        hub.zPosition = 3
        root.addChild(hub)
        let hubCore = SKShapeNode(circleOfRadius: 7)
        hubCore.position = CGPoint(x: 0, y: hubY)
        hubCore.fillColor = obsidian
        hubCore.strokeColor = brassDark
        hubCore.lineWidth = 1
        hubCore.zPosition = 4
        root.addChild(hubCore)
        let gem = SKShapeNode(circleOfRadius: 4.5)
        gem.position = CGPoint(x: 0, y: hubY)
        gem.fillColor = accent
        gem.strokeColor = brassLight
        gem.lineWidth = 0.75
        gem.zPosition = 5
        gem.name = "clawGem"
        root.addChild(gem)
        for index in 0..<6 {
            let angle = CGFloat(index) * .pi / 3
            let rivet = SKShapeNode(circleOfRadius: 1.6)
            rivet.position = CGPoint(
                x: cos(angle) * (params.hubRadius - 1.5),
                y: hubY + sin(angle) * (params.hubRadius - 1.5))
            rivet.fillColor = brassLight
            rivet.strokeColor = .clear
            rivet.zPosition = 4
            root.addChild(rivet)
        }
        // Prongs: from the hub, curving out then in to grip the orb's
        // upper half. Paths are drawn relative to the prong node's
        // position (the hub), so a rotation opens the claw around it.
        // Sized for Ruby (radius 36, display 31.7): tip at hubY - 52
        // lands below a Ruby orb's equator, higher on smaller tiers
        // (Spark tip = mouth + 4.3, above the rim).
        // Four prongs: an outer pair (the locked 88pt span, max
        // |x| 40 + stroke/2 = 44) and an inner pair gripping closer
        // to the orb, so any droppable tier reads as held, not
        // floating inside a Ruby-sized cage. Each prong is three
        // layered strokes — dark outline, brass body, offset
        // highlight — with joint discs at elbow and tip and a grip
        // pad at the tip. Prong nodes pivot at the hub; the release
        // animation rotates all four open around it.
        let outerPath = { (side: CGFloat) -> UIBezierPath in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: side * 6, y: -2))
            path.addQuadCurve(to: CGPoint(x: side * 36, y: -20),
                              controlPoint: CGPoint(x: side * 40, y: -3))
            path.addQuadCurve(to: CGPoint(x: side * 27, y: -52),
                              controlPoint: CGPoint(x: side * 36, y: -36))
            return path
        }
        let innerPath = { (side: CGFloat) -> UIBezierPath in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: side * 4, y: -6))
            path.addQuadCurve(to: CGPoint(x: side * 24, y: -18),
                              controlPoint: CGPoint(x: side * 26, y: -8))
            path.addQuadCurve(to: CGPoint(x: side * 17, y: -44),
                              controlPoint: CGPoint(x: side * 23, y: -32))
            return path
        }
        func makeProng(name: String, side: CGFloat, inner: Bool) -> SKNode {
            let pivot = SKNode()
            pivot.name = name
            pivot.position = CGPoint(x: 0, y: hubY)
            pivot.zPosition = inner ? 3 : 4
            let path = inner ? innerPath(side) : outerPath(side)
            let width = inner ? params.prongWidth - 1.5 : params.prongWidth
            let outline = SKShapeNode(path: path.cgPath)
            outline.strokeColor = brassDark
            outline.lineWidth = width + 2
            outline.lineCap = .round
            outline.lineJoin = .round
            outline.fillColor = .clear
            pivot.addChild(outline)
            let body = SKShapeNode(path: path.cgPath)
            body.strokeColor = brass
            body.lineWidth = width
            body.lineCap = .round
            body.lineJoin = .round
            body.fillColor = .clear
            pivot.addChild(body)
            let highlight = SKShapeNode(path: path.cgPath)
            highlight.strokeColor = brassLight
            highlight.lineWidth = 2
            highlight.lineCap = .round
            highlight.lineJoin = .round
            highlight.fillColor = .clear
            highlight.position = CGPoint(x: -side * 1.6, y: 1.2)
            pivot.addChild(highlight)
            let elbow = inner ? CGPoint(x: side * 24, y: -18)
                              : CGPoint(x: side * 36, y: -20)
            let tip = inner ? CGPoint(x: side * 17, y: -44)
                            : CGPoint(x: side * 27, y: -52)
            for joint in [elbow, tip] {
                let disc = SKShapeNode(circleOfRadius: inner ? 3.6 : 4.4)
                disc.position = joint
                disc.fillColor = brass
                disc.strokeColor = brassDark
                disc.lineWidth = 1
                disc.zPosition = 1
                pivot.addChild(disc)
                let pin = SKShapeNode(circleOfRadius: 1.5)
                pin.position = joint
                pin.fillColor = accent
                pin.strokeColor = .clear
                pin.zPosition = 2
                pivot.addChild(pin)
            }
            // Grip pad: dark pad just inside the tip, against the orb.
            let pad = SKShapeNode(rectOf: CGSize(width: 5, height: 11),
                                  cornerRadius: 2.5)
            pad.position = CGPoint(x: tip.x - side * 4, y: tip.y + 3)
            pad.zRotation = side * 0.35
            pad.fillColor = obsidian
            pad.strokeColor = brassDark
            pad.lineWidth = 0.75
            pad.zPosition = 1
            pivot.addChild(pad)
            return pivot
        }
        root.addChild(makeProng(name: "prongInnerL", side: -1, inner: true))
        root.addChild(makeProng(name: "prongInnerR", side: 1, inner: true))
        root.addChild(makeProng(name: "prongL", side: -1, inner: false))
        root.addChild(makeProng(name: "prongR", side: 1, inner: false))
        return root
    }

    /// Opening is absolute relative to each manifest shoulder pose, never
    /// incremental. In y-up coordinates the left opens negative, right
    /// positive. Smoothstep travels monotonically without overshoot.
    static func setClawOpening(_ dropper: SKNode?, fraction: CGFloat) {
        let t = max(0, min(1, fraction))
        let eased = t * t * (3 - 2 * t)
        let prongs: [(String, CGFloat)] = [
            ("prongL", -0.53), ("prongR", 0.53),
            ("prongInnerL", -0.34), ("prongInnerR", 0.34)
        ]
        for (name, swing) in prongs {
            guard let node = dropper?.childNode(withName: "//" + name) else { continue }
            if node.userData == nil { node.userData = NSMutableDictionary() }
            let key = "oneDropRestAngle"
            if node.userData?[key] == nil {
                node.userData?[key] = NSNumber(value: Double(node.zRotation))
            }
            let rest = (node.userData?[key] as? NSNumber)?.doubleValue ?? 0
            node.zRotation = CGFloat(rest) + swing * eased
        }
    }

    /// Painted kit claw assembly, or nil when any part is
    /// missing (caller falls back). Origin = grip centre; frame
    /// px map to local points by (frameX - 425.5) * s,
    /// (orbCenterY - frameY) * s (SpriteKit y-up).
    private static func paintedClawContents(
        kind: DesignThemeKind, displayDiameter: CGFloat,
        frameWidth: CGFloat) -> SKNode? {
        let s = KitLayout.scale(screenWidth: frameWidth)
        // Grip registration: pose diameter = displayed held-orb
        // diameter, every droppable tier, staging or production.
        let gripPx = KitLayout.gripDiameterPx(
            displayDiameter: displayDiameter, scale: s)
        let pose = KitLayout.gripPose(
            diameterPx: gripPx,
            angleOffset: KitLayout.gripAngleOffset(for: kind))
        let root = SKNode()
        root.name = "paintedClaw"
        let nodeNames = ["claw_post": "clawPost",
                         "claw_mount": "clawMount",
                         "claw_hub": "clawHub"]
        for id in KitLayout.clawPartIDs {
            guard let spec = KitLayout.part(id),
                  let image = KitLayout.image(theme: kind, id: id)
            else { return nil }
            let sprite = SKSpriteNode(texture: SKTexture(image: image))
            sprite.size = CGSize(width: spec.w * s, height: spec.h * s)
            sprite.anchorPoint = CGPoint(x: spec.anchorX / spec.w,
                                         y: 1 - spec.anchorY / spec.h)
            sprite.name = id
            let pivotPoint = CGPoint(
                x: (spec.frameAnchorX - 425.5) * s,
                y: (pose.orbCenterY - spec.frameAnchorY) * s)
            if id == "claw_left" || id == "claw_right" {
                // Pivot at the shoulder frameAnchor; the sprite's
                // anchor sits on the pivot, so zRotation is the
                // grip pose rotation about that bearing.
                let pivot = SKNode()
                pivot.name = id == "claw_left" ? "prongL" : "prongR"
                pivot.position = pivotPoint
                pivot.zRotation = id == "claw_left"
                    ? pose.leftAngle : pose.rightAngle
                pivot.zPosition = spec.z
                pivot.addChild(sprite)
                root.addChild(pivot)
            } else {
                sprite.position = pivotPoint
                sprite.zPosition = spec.z
                sprite.name = nodeNames[id] ?? id
                root.addChild(sprite)
            }
        }
        return root
    }

    /// Backdrop: the Batch 1 forge image (opaque dark ember forge), dimmed
    /// so the furnace core never washes the orbs out, with a vignette and
    /// ambient ember emitters. Children are laid out around the node's
    /// center (caller positions the returned node, e.g. at the scene
    /// center). `glowLevel` is the number of restored Forge pieces
    /// (0...6): each one brightens the forge (less dim). `style` is the
    /// equipped shop background — a tint over the same forge image, so
    /// the forge never disappears when a background is equipped. Falls
    /// back to the old procedural gradient + furnace glow when the
    /// asset is missing.
    /// `includeOpaqueBackdrop` false = the SwiftUI design-kit
    /// backdrop (DesignBackdropView) owns the base layer behind a
    /// transparent SpriteView; the scene keeps only the vignette
    /// and ambient embers as an overlay. True keeps the legacy
    /// opaque forge painting for direct scene use.
    static func studioBackground(size: CGSize, glowLevel: Int = 0,
                                 style: ForgeBackgroundStyle = .classic,
                                 theme: BlobTheme = .classic,
                                 includeOpaqueBackdrop: Bool = true) -> SKNode {
        let root = SKNode()
        let level = min(max(glowLevel, 0), ForgePiece.all.count)

        // 1. The Batch 1 forge backdrop (opaque 1170x2532). Cover-scale it
        // and shift it down so the furnace mouth sits behind the jar
        // floor instead of behind the bottom orbs: un-dimmed, the
        // near-white furnace core washes the orange tiers out. The dim
        // is the brightness control — restored Forge pieces brighten it
        // (the old procedural furnace glow is gone; the image IS the
        // furnace). Shop backgrounds tint the same image instead of
        // swapping it, so an equipped background stays visibly different
        // and the forge never disappears.
        // Package K: the backdrop (including what shows through the
        // jar) is theme-driven. Frostbite recolours the forge cold;
        // an equipped background cosmetic no longer overrides it.
        let forgeTexture = theme == .frostbite
            ? (frostTexture(named: "background-forge")
               ?? artTexture(named: "background-forge"))
            : artTexture(named: "background-forge")
        if includeOpaqueBackdrop, let forge = forgeTexture {
            let scale = max(size.width / 1170, size.height / 2532)
            let sprite = SKSpriteNode(texture: forge)
            sprite.size = CGSize(width: 1170 * scale, height: 2532 * scale)
            sprite.position = CGPoint(x: 0, y: -size.height * 0.066)
            sprite.zPosition = ZLayer.backdrop
            sprite.name = "forgeBackdrop"
            root.addChild(sprite)
            let dimAlpha: CGFloat
            let tint: UIColor?
            if theme == .frostbite {
                dimAlpha = 0.22
                tint = UIColor(red: 0.15, green: 0.35, blue: 0.75, alpha: 0.16)
            } else { switch style {
            case .classic:
                dimAlpha = 0.32
                tint = nil
            case .emberGlow:
                dimAlpha = 0.18
                tint = UIColor(red: 1.0, green: 0.5, blue: 0.15, alpha: 0.10)
            case .prismHall:
                dimAlpha = 0.30
                tint = UIColor(red: 0.55, green: 0.45, blue: 1.0, alpha: 0.14)
            } }
            let dim = SKSpriteNode(color: .black, size: size)
            dim.alpha = max(0.05, dimAlpha - 0.03 * CGFloat(level))
            dim.zPosition = ZLayer.backdropDim
            root.addChild(dim)
            if let tint {
                let tintNode = SKSpriteNode(color: tint, size: size)
                tintNode.zPosition = -9.4
                root.addChild(tintNode)
            }
        } else if includeOpaqueBackdrop {
            // Fallback when the asset is missing: the old procedural
            // gradient + furnace glow, so the game still has a backdrop.
            let top: UIColor
            let bottom: UIColor
            switch style {
            case .classic:
                top = UIColor(red: 0x0A / 255.0, green: 0x0A / 255.0, blue: 0x14 / 255.0, alpha: 1)
                bottom = UIColor(red: 0x1A / 255.0, green: 0x0F / 255.0, blue: 0x08 / 255.0, alpha: 1)
            case .emberGlow:
                top = UIColor(red: 0x12 / 255.0, green: 0x0A / 255.0, blue: 0x08 / 255.0, alpha: 1)
                bottom = UIColor(red: 0x2A / 255.0, green: 0x12 / 255.0, blue: 0x05 / 255.0, alpha: 1)
            case .prismHall:
                top = UIColor(red: 0x10 / 255.0, green: 0x0C / 255.0, blue: 0x22 / 255.0, alpha: 1)
                bottom = UIColor(red: 0x1E / 255.0, green: 0x14 / 255.0, blue: 0x30 / 255.0, alpha: 1)
            }
            let bgImage = UIGraphicsImageRenderer(size: size).image { ctx in
                let c = ctx.cgContext
                let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                          colors: [top.cgColor, bottom.cgColor] as CFArray,
                                          locations: [0, 1])!
                // Image space is y-down: y = 0 is the top of the screen.
                c.drawLinearGradient(gradient,
                                     start: CGPoint(x: size.width / 2, y: 0),
                                     end: CGPoint(x: size.width / 2, y: size.height),
                                     options: [])
            }
            let bg = SKSpriteNode(texture: SKTexture(image: bgImage), size: size)
            bg.zPosition = ZLayer.backdrop
            root.addChild(bg)

            // 2. Warm furnace glow near bottom-center. Restored Forge pieces
            // brighten it; the Prism Hall style cools it to white-violet.
            let glowCore: UIColor
            let glowMid: UIColor
            switch style {
            case .classic, .emberGlow:
                glowCore = UIColor(red: 1.0, green: 0.45, blue: 0.12, alpha: 0.55 + 0.06 * CGFloat(level))
                glowMid = UIColor(red: 0.9, green: 0.30, blue: 0.08, alpha: 0.18)
            case .prismHall:
                glowCore = UIColor(red: 0.85, green: 0.80, blue: 1.0, alpha: 0.55 + 0.06 * CGFloat(level))
                glowMid = UIColor(red: 0.55, green: 0.45, blue: 1.0, alpha: 0.18)
            }
            let glow = SKSpriteNode(texture: radialTexture(
                size: CGSize(width: size.width * 1.1, height: size.height * 0.55),
                stops: [
                    (0.0, glowCore),
                    (0.5, glowMid),
                    (1.0, UIColor(red: 0.9, green: 0.30, blue: 0.08, alpha: 0.0)),
                ]))
            glow.position = CGPoint(x: 0, y: -size.height * 0.32)
            glow.blendMode = .add
            glow.zPosition = ZLayer.backdropGlow
            root.addChild(glow)
        }

        // 3. Vignette: darkened edges. Radius uses the full diagonal so corners are covered.
        let vignette = SKSpriteNode(texture: radialTexture(
            size: size,
            stops: [
                (0.0, UIColor(white: 0, alpha: 0.0)),
                (0.55, UIColor(white: 0, alpha: 0.0)),
                (1.0, UIColor(white: 0, alpha: 0.7)),
            ],
            radius: hypot(size.width, size.height) / 2))
        vignette.zPosition = ZLayer.vignette
        vignette.name = "designBackdropOverlay"
        root.addChild(vignette)

        // 4. Two ambient ember emitters low on screen. Restored pieces
        // quicken them.
        for x in [-size.width * 0.28, size.width * 0.28] {
            let emitter = emberEmitter()
            if theme == .frostbite {
                emitter.particleColor = UIColor(red: 0.65, green: 0.85, blue: 1.0, alpha: 0.8)
            }
            emitter.particleBirthRate = 10 + CGFloat(3 * level)
            emitter.position = CGPoint(x: x, y: -size.height * 0.38)
            emitter.zPosition = ZLayer.backdropEmber
            root.addChild(emitter)
        }

        if reduceMotion {
            root.enumerateChildNodes(withName: "//*") { node, _ in
                node.removeAllActions()
                (node as? SKEmitterNode)?.particleBirthRate = 0
            }
        }
        return root
    }

    // MARK: - Merge blob

    /// A glowing glass blob. Classic theme: the Batch 1 orb art, scaled so
    /// the painted disc equals the physics diameter, with NO additive glow
    /// layers under it (Job Zero — the art carries its own light). Other
    /// themes: the procedural blob — small hot point, saturated
    /// theme-colored body with a dark outline and a thin rim-light
    /// crescent, a tight colored glow haze, a specular dot, plus
    /// per-theme dressing (sakura petals, nebula starfield, prism heat
    /// sparks).
    ///
    /// Readability (Job Zero): the old build reused the core texture for
    /// the glow layers, so the white core and the rim crescent were drawn
    /// three times at 1x/1.7x/2.6x — the white flood and the giant floating
    /// arcs in the Package D screenshots. The glow now uses a separate
    /// plain-color texture, the white core is a small point, and the edge
    /// is opaque with a baked-in dark outline, so each tier reads as a
    /// distinct hue + edge at a glance instead of a glowing blob.
    static func mergeBlobNode(radius: CGFloat, tier: BlobTier, theme: BlobTheme) -> SKNode {
        let root = SKNode()
        let base: UIColor = theme.uiColor(for: tier)
        let d = radius * 2
        let box = CGSize(width: d, height: d)

        // Batch 1 art path (Classic theme only): the orb PNG replaces the
        // procedural core. Job Zero discipline is preserved by what is NOT
        // here — no mid/halo additive glow layers under the art, no second
        // specular dot. The art carries its own swirl, rim light, and
        // specular; layering the old glow under it would reintroduce the
        // blowout. Non-Classic themes keep the procedural core (they are
        // alternate skins; the Batch 1 art IS the Classic look).
        if let art = orbArtTexture(for: tier, theme: theme) {
            let spriteSize = d / orbArtDiscFraction(for: tier, theme: theme)
            let artSprite = SKSpriteNode(texture: art)
            artSprite.size = CGSize(width: spriteSize, height: spriteSize)
            artSprite.zPosition = 2
            // Package K: Classic art has the mock hue ladder baked
            // in (tier 3 true cobalt blue) — no tint, no pips. The
            // old tint could not reach blue from orange art and the
            // pips made identity a counting task.
            root.addChild(artSprite)
            if tier == .prism {
                let sparks = emberEmitter()
                sparks.particleColor = SKColor(white: 1, alpha: 1)
                sparks.particleBirthRate = reduceMotion ? 0 : 6
                root.addChild(sparks)
            }
            return root
        }

        // Core sprite: small white-hot point -> saturated body -> darkened
        // rim, opaque all the way to the edge. The old gradient faded to
        // transparent at the rim, so the orb dissolved into its own glow
        // and neighboring tiers blurred into one mass.
        let coreTexture: SKTexture = {
            let image = UIGraphicsImageRenderer(size: box).image { ctx in
                let c = ctx.cgContext
                let center = CGPoint(x: d / 2, y: d / 2)
                // Package J (Henry: "too flat... hard to see the
                // different colors"): the old centred white-core
                // gradient washed every tier toward the same pale
                // disc. Light now comes from the upper-left like the
                // jar art's rim light, the body stays saturated to
                // ~70% of the radius, and the edge falls to a deep
                // shade of the tier colour — gloss and identity from
                // the same gradient.
                let colors = [
                    base.lightened(0.42).cgColor,
                    base.lightened(0.16).cgColor,
                    base.cgColor,
                    base.cgColor,
                    base.darkened(0.38).cgColor,
                ] as CFArray
                let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                          colors: colors,
                                          locations: [0, 0.22, 0.52, 0.78, 1])!
                let lightCenter = CGPoint(x: center.x - radius * 0.38,
                                          y: center.y - radius * 0.42)
                c.saveGState()
                c.addArc(center: center, radius: radius, startAngle: 0,
                         endAngle: CGFloat.pi * 2, clockwise: false)
                c.clip()
                c.drawRadialGradient(gradient,
                                     startCenter: lightCenter, startRadius: 0,
                                     endCenter: center, endRadius: radius * 1.25,
                                     options: [.drawsAfterEndLocation])
                // Inner shadow along the lower-right edge: the orb
                // turns away from the light, it does not end flat.
                c.setStrokeColor(UIColor(white: 0, alpha: 0.28).cgColor)
                c.setLineWidth(max(2, radius * 0.16))
                c.setLineCap(.round)
                c.addArc(center: center, radius: radius * 0.92,
                         startAngle: CGFloat.pi * 0.05, endAngle: CGFloat.pi * 0.62,
                         clockwise: false)
                c.strokePath()
                c.restoreGState()
                // Dark outline: the readability edge, baked into the
                // texture so the glow layers below can never smear it.
                c.saveGState()
                c.setStrokeColor(UIColor(white: 0, alpha: 0.72).cgColor)
                c.setLineWidth(max(2, radius * 0.055))
                c.addArc(center: center, radius: radius * 0.97,
                         startAngle: 0, endAngle: CGFloat.pi * 2, clockwise: false)
                c.strokePath()
                c.restoreGState()
                // Rim light: thin white crescent along the upper-left edge.
                // (Angles are in image space, y-down: 0.75pi..1.35pi is upper-left.)
                c.saveGState()
                c.setStrokeColor(UIColor(white: 1, alpha: 0.5).cgColor)
                c.setLineWidth(max(1.5, radius * 0.06))
                c.setLineCap(.round)
                c.addArc(center: center, radius: radius * 0.80,
                         startAngle: CGFloat.pi * 0.75, endAngle: CGFloat.pi * 1.35,
                         clockwise: false)
                c.strokePath()
                c.restoreGState()
                // Tier structure (Package H, review B2): the material
                // of this tier, drawn into the core so tiers differ by
                // structure, not just colour. Classic never reaches
                // this closure (art path above), so this is the
                // procedural themes only.
                drawTierStructure(c, material: tier.material, center: center, radius: radius)
                // Nebula starfield speckles.
                if theme == .nebula {
                    c.setFillColor(UIColor(white: 1, alpha: 0.9).cgColor)
                    let seeds: [(CGFloat, CGFloat, CGFloat)] = [
                        (0.32, 0.40, 0.035), (0.62, 0.30, 0.025), (0.55, 0.62, 0.040),
                        (0.38, 0.68, 0.028), (0.70, 0.55, 0.022), (0.28, 0.58, 0.030),
                    ]
                    for (fx, fy, fr) in seeds {
                        c.fillEllipse(in: CGRect(x: d * fx - d * fr, y: d * fy - d * fr,
                                                 width: d * fr * 2, height: d * fr * 2))
                    }
                }
            }
            return SKTexture(image: image)
        }()

        // Glow haze: a SEPARATE texture — plain base color fading to
        // transparent, no white core, no rim crescent. Reusing the core
        // texture here tripled the white core and blew the crescent up to
        // 1.7x/2.6x arcs floating outside the orb.
        let glowTexture: SKTexture = {
            let image = UIGraphicsImageRenderer(size: box).image { ctx in
                let c = ctx.cgContext
                let center = CGPoint(x: d / 2, y: d / 2)
                let colors = [
                    base.withAlphaComponent(0.55).cgColor,
                    base.withAlphaComponent(0.18).cgColor,
                    base.withAlphaComponent(0).cgColor,
                ] as CFArray
                let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                          colors: colors,
                                          locations: [0, 0.55, 1])!
                c.drawRadialGradient(gradient,
                                     startCenter: center, startRadius: 0,
                                     endCenter: center, endRadius: radius,
                                     options: [])
            }
            return SKTexture(image: image)
        }()

        let core = SKSpriteNode(texture: coreTexture)
        core.zPosition = 2

        let mid = SKSpriteNode(texture: glowTexture)
        mid.setScale(1.3)
        mid.blendMode = .add
        mid.alpha = 0.13
        mid.zPosition = 1

        let halo = SKSpriteNode(texture: glowTexture)
        halo.setScale(1.65)
        halo.blendMode = .add
        halo.alpha = 0.05
        halo.zPosition = 0

        root.addChild(halo)
        root.addChild(mid)
        root.addChild(core)

        // Specular highlight dot, upper-left — smaller and dimmer than
        // before (it was a second white-hot core at 0.85 alpha).
        let spec = SKSpriteNode(texture: softDotTexture)
        spec.setScale((radius * 0.26) / 32.0)
        spec.position = CGPoint(x: -radius * 0.30, y: radius * 0.34)
        spec.blendMode = .add
        spec.alpha = 0.75
        spec.zPosition = 3
        root.addChild(spec)

        // Heat shimmer: glow layers breathe on slightly different periods.
        mid.run(.repeatForever(.sequence([
            SKAction.scale(to: 1.3 * 1.06, duration: 0.45),
            SKAction.scale(to: 1.3, duration: 0.45),
        ])))
        halo.run(.repeatForever(.sequence([
            SKAction.scale(to: 1.65 * 1.06, duration: 0.7),
            SKAction.scale(to: 1.65, duration: 0.7),
        ])))
        mid.run(.repeatForever(.sequence([
            SKAction.fadeAlpha(to: 0.17, duration: 0.55),
            SKAction.fadeAlpha(to: 0.17, duration: 0.55),
        ])))

        // Theme dressing.
        if theme == .sakura {
            let spinner = SKNode()
            for i in 0..<3 {
                let petal = SKSpriteNode(texture: petalTexture)
                let angle = CGFloat(i) * (2 * .pi / 3)
                petal.position = CGPoint(x: cos(angle) * radius * 1.15,
                                         y: sin(angle) * radius * 1.15)
                petal.setScale(0.9)
                petal.zPosition = 1
                spinner.addChild(petal)
            }
            spinner.run(.repeatForever(.rotate(byAngle: .pi * 2, duration: 9)))
            root.addChild(spinner)
        }
        if tier == .prism {
            let sparks = emberEmitter()
            sparks.particleColor = SKColor(white: 1, alpha: 1)
            sparks.particleBirthRate = 6
            root.addChild(sparks)
        }

        if reduceMotion {
            root.enumerateChildNodes(withName: "//*") { node, _ in
                node.removeAllActions()
                (node as? SKEmitterNode)?.particleBirthRate = 0
            }
        }
        return root
    }

    // MARK: - Jar, danger line, popups

    /// EXCEED 1: the fired-Forge wash — a big warm radial glow that spills
    /// light across the jar once a Supernova fires the Forge. Additive, so
    /// it lights the pile instead of covering it. Alpha is driven by the
    /// scene's forgeHeat scalar; the node itself is created once (in
    /// MergeScene.prepareIfNeeded) and never rebuilt per merge.
    static func firedForgeGlow(size: CGSize) -> SKSpriteNode {
        let glow = SKSpriteNode(texture: radialTexture(
            size: size,
            stops: [
                (0.0, UIColor(red: 1.0, green: 0.85, blue: 0.55, alpha: 0.85)),
                (0.45, UIColor(red: 1.0, green: 0.5, blue: 0.15, alpha: 0.35)),
                (1.0, UIColor(red: 1.0, green: 0.4, blue: 0.1, alpha: 0.0)),
            ]))
        glow.blendMode = .add
        glow.zPosition = -1
        return glow
    }

    /// EXCEED 2: the chain-heat shimmer — a red-orange wash that hangs
    /// around the danger line while the jar is hot (chain x5+). Deeper red
    /// than the fired-Forge gold so heat reads as danger, not reward.
    /// Additive, so it lights the pile instead of covering it. Alpha is
    /// driven by the scene's chainHeat scalar; the node is created once
    /// (in MergeScene.prepareIfNeeded) and never rebuilt per merge.
    static func chainHeatShimmer(size: CGSize) -> SKSpriteNode {
        let shimmer = SKSpriteNode(texture: radialTexture(
            size: size,
            stops: [
                (0.0, UIColor(red: 1.0, green: 0.25, blue: 0.10, alpha: 0.70)),
                (0.45, UIColor(red: 1.0, green: 0.45, blue: 0.10, alpha: 0.28)),
                (1.0, UIColor(red: 1.0, green: 0.40, blue: 0.10, alpha: 0.0)),
            ]))
        shimmer.blendMode = .add
        shimmer.zPosition = -1
        return shimmer
    }

    /// Batch 1 glass jar (1024x1280, transparent interior), replacing the
    /// procedural outline. `rect` is in the caller's coordinate space; the
    /// node is positioned so children span the rect. `tint` recolors the
    /// jar for an equipped shop jar (nil = Classic).
    ///
    /// Anchor math, measured from the PNG: the inner wall faces span x
    /// 0.185..0.815 of the image (Package J — mapping 0.20..0.80 to the
    /// old edge-to-edge interior pushed the vessel outer, x
    /// 0.13..0.87, past both screen edges: Henry's "jars look cut
    /// off"), the rim top sits at y 0.013, and the
    /// vessel's inner bottom at y 0.815. Scale X so the rim spans the
    /// physics mouth (jarLeft..jarRight); scale Y so rim-top ->
    /// inner-bottom spans mouthY -> floorY. The image jar is narrower
    /// than the game jar, so the sprite renders ~16% wider than the
    /// source — a wider jar, not a visibly stretched one. The sprite
    /// sits BEHIND the orbs (z -2): the art's bright wall columns would
    /// otherwise cover wall-adjacent orbs, the exact readability loss
    /// Job Zero fixed. The jar reads as the frame around the pile; the
    /// orbs stay fully readable. The base lands just below the floor
    /// line, so the bright glass foot never covers the bottom row.
    ///
    /// The sprite geometry (size + position) is shared with
    /// jarForegroundNode so the rear and foreground glass align exactly.
    static func jarSpriteGeometry(rect: CGRect) -> (size: CGSize, position: CGPoint) {
        let jarLeft = rect.minX + 12
        let jarRight = rect.maxX - 12
        let floorY = rect.minY + 12
        let mouthY = rect.maxY - 24
        let spriteW = (jarRight - jarLeft) / 0.63
        let spriteH = (mouthY - floorY) / 0.8016
        return (CGSize(width: spriteW, height: spriteH),
                CGPoint(x: (jarLeft + jarRight) / 2, y: mouthY - 0.4867 * spriteH))
    }

    static func jarNode(rect: CGRect, tint: UIColor? = nil,
                        theme: BlobTheme = .classic,
                        minBaseY: CGFloat = -18) -> SKNode {
        let root = SKNode()
        // Locked v17 rear glass (layer 01) behind the moving orbs.
        if lockedJarAssetsLoad,
           let rear = lockedJarTexture(named: lockedJarRearAsset, theme: theme) {
            root.addChild(lockedJarLayer(texture: rear, rect: rect,
                                         z: ZLayer.rearJar,
                                         name: lockedJarRearAsset,
                                         minBaseY: minBaseY))
            return root
        }
        if let jarArt = jarTexture(theme: theme) {
            root.addChild(bandedJar(texture: jarArt, rect: rect, z: ZLayer.rearJar,
                                    alpha: 1, tint: theme == .frostbite ? nil : tint,
                                    name: "jarArt", minBaseY: minBaseY))
            return root
        }
        // Fallback when the asset is missing: the old procedural outline.
        let path = UIBezierPath()
        let bl = CGPoint(x: rect.minX, y: rect.minY)
        let br = CGPoint(x: rect.maxX, y: rect.minY)
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: bl)
        path.addQuadCurve(to: br, controlPoint: CGPoint(x: rect.midX, y: rect.minY - rect.width * 0.08))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))

        let glass = SKShapeNode(path: path.cgPath)
        glass.strokeColor = tint ?? SKColor(white: 1, alpha: 0.28)
        glass.lineWidth = 5
        glass.lineCap = .round
        glass.zPosition = 4
        root.addChild(glass)

        // Faint inner fill for the frosted look.
        let fillPath = UIBezierPath()
        fillPath.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        fillPath.addLine(to: bl)
        fillPath.addQuadCurve(to: br, controlPoint: CGPoint(x: rect.midX, y: rect.minY - rect.width * 0.08))
        fillPath.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        fillPath.close()
        let fill = SKShapeNode(path: fillPath.cgPath)
        fill.fillColor = SKColor(white: 1, alpha: 0.045)
        fill.strokeColor = .clear
        fill.zPosition = -1
        root.addChild(fill)

        if reduceMotion {
            root.enumerateChildNodes(withName: "//*") { node, _ in
                node.removeAllActions()
                (node as? SKEmitterNode)?.particleBirthRate = 0
            }
        }
        return root
    }

    /// Package H (review B2): the procedural tier structure, drawn into
    /// the core texture so tiers read as different materials, not just
    /// different colours. All positions are fixed fractions of the
    /// radius — deterministic, no randomness — so the same tier always
    /// looks the same. Drawn after the rim light, before theme dressing.
    private static func drawTierStructure(_ c: CGContext, material: OrbMaterial,
                                          center: CGPoint, radius: CGFloat) {
        let r = radius
        switch material {
        case .molten:
            // Three wavy lighter veins across the body.
            c.saveGState()
            c.setStrokeColor(UIColor(white: 1, alpha: 0.20).cgColor)
            c.setLineWidth(max(1.5, r * 0.05))
            c.setLineCap(.round)
            for (y0, amp) in [(-0.35, 0.12), (0.05, 0.15), (0.4, 0.10)] {
                let y = center.y + r * y0
                let path = CGMutablePath()
                path.move(to: CGPoint(x: center.x - r * 0.6, y: y))
                path.addCurve(to: CGPoint(x: center.x + r * 0.6, y: y + r * amp),
                              control1: CGPoint(x: center.x - r * 0.2, y: y - r * amp),
                              control2: CGPoint(x: center.x + r * 0.2, y: y + r * amp * 2))
                c.addPath(path)
                c.strokePath()
            }
            c.restoreGState()
        case .sparks:
            // Five bright dots suspended in the glass.
            c.setFillColor(UIColor(white: 1, alpha: 0.85).cgColor)
            let seeds: [(CGFloat, CGFloat, CGFloat)] = [
                (-0.35, -0.30, 0.07), (0.30, -0.35, 0.06), (0.0, 0.05, 0.08),
                (-0.30, 0.35, 0.06), (0.35, 0.30, 0.07),
            ]
            for (fx, fy, fr) in seeds {
                c.fillEllipse(in: CGRect(x: center.x + r * fx - r * fr,
                                         y: center.y + r * fy - r * fr,
                                         width: r * fr * 2, height: r * fr * 2))
            }
        case .fissures:
            // Three jagged dark cracks with bright cores.
            c.saveGState()
            c.setLineCap(.round)
            c.setLineJoin(.round)
            let cracks: [[CGPoint]] = [
                [CGPoint(x: -0.5, y: -0.5), CGPoint(x: -0.2, y: -0.1), CGPoint(x: -0.45, y: 0.3)],
                [CGPoint(x: 0.5, y: -0.4), CGPoint(x: 0.15, y: 0.0), CGPoint(x: 0.4, y: 0.45)],
                [CGPoint(x: -0.1, y: -0.6), CGPoint(x: 0.05, y: -0.2), CGPoint(x: -0.05, y: 0.2)],
            ]
            for points in cracks {
                let path = CGMutablePath()
                path.move(to: CGPoint(x: center.x + r * points[0].x, y: center.y + r * points[0].y))
                for p in points.dropFirst() {
                    path.addLine(to: CGPoint(x: center.x + r * p.x, y: center.y + r * p.y))
                }
                c.setStrokeColor(UIColor(white: 0, alpha: 0.45).cgColor)
                c.setLineWidth(max(2, r * 0.07))
                c.addPath(path)
                c.strokePath()
                c.setStrokeColor(UIColor(white: 1, alpha: 0.5).cgColor)
                c.setLineWidth(max(1, r * 0.025))
                c.addPath(path)
                c.strokePath()
            }
            c.restoreGState()
        case .facets:
            // Straight chords, white at low alpha — cut glass.
            c.saveGState()
            c.setStrokeColor(UIColor(white: 1, alpha: 0.16).cgColor)
            c.setLineWidth(max(1.5, r * 0.04))
            let chords: [(CGPoint, CGPoint)] = [
                (CGPoint(x: -0.6, y: -0.3), CGPoint(x: 0.2, y: -0.7)),
                (CGPoint(x: 0.2, y: -0.7), CGPoint(x: 0.7, y: 0.1)),
                (CGPoint(x: -0.6, y: -0.3), CGPoint(x: -0.1, y: 0.6)),
                (CGPoint(x: -0.1, y: 0.6), CGPoint(x: 0.7, y: 0.1)),
                (CGPoint(x: -0.6, y: -0.3), CGPoint(x: 0.7, y: 0.1)),
            ]
            for (a, b) in chords {
                c.move(to: CGPoint(x: center.x + r * a.x, y: center.y + r * a.y))
                c.addLine(to: CGPoint(x: center.x + r * b.x, y: center.y + r * b.y))
                c.strokePath()
            }
            c.restoreGState()
        case .plasma:
            // Two offset arcs, white at low alpha — swirling plasma.
            c.saveGState()
            c.setStrokeColor(UIColor(white: 1, alpha: 0.20).cgColor)
            c.setLineWidth(max(2, r * 0.08))
            c.setLineCap(.round)
            c.addArc(center: CGPoint(x: center.x - r * 0.15, y: center.y + r * 0.1),
                     radius: r * 0.55, startAngle: .pi * 0.9, endAngle: .pi * 1.7, clockwise: false)
            c.strokePath()
            c.addArc(center: CGPoint(x: center.x + r * 0.15, y: center.y - r * 0.1),
                     radius: r * 0.5, startAngle: .pi * 1.9, endAngle: .pi * 0.7, clockwise: false)
            c.strokePath()
            c.restoreGState()
        case .prismatic:
            // Three short radial streaks in different hues.
            c.saveGState()
            c.setLineWidth(max(2, r * 0.06))
            c.setLineCap(.round)
            let streaks: [(CGFloat, UIColor)] = [
                (0.0, UIColor(red: 1, green: 0.4, blue: 0.4, alpha: 0.7)),
                (2.1, UIColor(red: 0.4, green: 1, blue: 0.5, alpha: 0.7)),
                (4.2, UIColor(red: 0.5, green: 0.6, blue: 1, alpha: 0.7)),
            ]
            for (angle, color) in streaks {
                c.setStrokeColor(color.cgColor)
                let a = CGPoint(x: center.x + cos(angle) * r * 0.25, y: center.y + sin(angle) * r * 0.25)
                let b = CGPoint(x: center.x + cos(angle) * r * 0.75, y: center.y + sin(angle) * r * 0.75)
                c.move(to: a)
                c.addLine(to: b)
                c.strokePath()
            }
            c.restoreGState()
        }
    }

    /// Dashed red danger line texture, rendered at the exact pixel width so
    /// the dashes never stretch.
    static func dashedLineTexture(width: CGFloat) -> SKTexture {
        let h: CGFloat = 6
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: h)).image { ctx in
            let c = ctx.cgContext
            c.setStrokeColor(UIColor(red: 1, green: 0.35, blue: 0.4, alpha: 0.85).cgColor)
            c.setLineWidth(3)
            c.setLineDash(phase: 0, lengths: [14, 10])
            c.setLineCap(.round)
            c.move(to: CGPoint(x: 0, y: h / 2))
            c.addLine(to: CGPoint(x: width, y: h / 2))
            c.strokePath()
        }
        return SKTexture(image: image)
    }

    /// Vertical dashed white guide line, rendered at the exact pixel height
    /// so the dashes never stretch. Used for the drop guide in the jar.
    static func verticalDashedLineTexture(height: CGFloat) -> SKTexture {
        let w: CGFloat = 6
        let image = UIGraphicsImageRenderer(size: CGSize(width: w, height: height)).image { ctx in
            let c = ctx.cgContext
            c.setStrokeColor(UIColor(white: 1, alpha: 0.55).cgColor)
            c.setLineWidth(3)
            c.setLineDash(phase: 0, lengths: [12, 9])
            c.setLineCap(.round)
            c.move(to: CGPoint(x: w / 2, y: 0))
            c.addLine(to: CGPoint(x: w / 2, y: height))
            c.strokePath()
        }
        return SKTexture(image: image)
    }

    /// Floating score/combo text. Rises, pops, fades, and removes itself.
    static func popupLabel(text: String, color: SKColor, fontSize: CGFloat = 30) -> SKLabelNode {
        let label = SKLabelNode(text: text)
        label.fontName = "AvenirNext-Bold" // falls back to the system font if missing
        label.fontSize = fontSize
        label.fontColor = color
        label.verticalAlignmentMode = .center
        // Review §4E layer table: score popups above the front glass
        // (40) and the claw (45), so a popup is never covered by the jar.
        label.zPosition = ZLayer.popup
        if reduceMotion {
            label.run(.sequence([.wait(forDuration: 0.6), .fadeOut(withDuration: 0.2), .removeFromParent()]))
            return label
        }
        label.setScale(0.6)
        // Package H (review A3-14): the ordinary +points popup was
        // ~1.15s; the rise is now 0.30s and the fade 0.20s, so the
        // whole effect is ~0.5s and never stacks into a slow crawl.
        label.run(.sequence([
            .group([
                .scale(to: 1.15, duration: 0.16),
                .moveBy(x: 0, y: 26, duration: 0.30),
            ]),
            .group([
                .scale(to: 1.0, duration: 0.12),
                .fadeOut(withDuration: 0.20),
            ]),
            .removeFromParent(),
        ]))
        return label
    }

    // MARK: - Particles

    /// Ambient rising sparks: small soft dots drifting upward.
    static func emberEmitter() -> SKEmitterNode {
        let e = SKEmitterNode()
        e.particleTexture = softDotTexture
        e.particleBirthRate = 10
        e.particleLifetime = 2.6
        e.particleLifetimeRange = 1.0
        e.emissionAngle = .pi / 2
        e.emissionAngleRange = 0.5
        e.particleSpeed = 65
        e.particleSpeedRange = 25
        e.xAcceleration = 8
        e.particleScale = 0.05
        e.particleScaleSpeed = -0.015
        e.particleColor = SKColor(red: 1.0, green: 0.55, blue: 0.2, alpha: 1.0)
        e.particleColorBlendFactor = 1.0
        e.particleAlpha = 0.9
        e.particleAlphaSpeed = -0.3
        e.particleBlendMode = .add
        e.particlePositionRange = CGVector(dx: 50, dy: 8)
        return e
    }

    /// One-shot merge burst: the Batch 1 shard starburst over the colored
    /// particle spray. The caller positions the returned node; it removes
    /// itself after firing. The shards sprite is a normal-blend sprite,
    /// NOT additive — its bright white core would blow out on `.add`
    /// (Job Zero again). `tier` drives the effect scale (Package H,
    /// review A3-14): particle lifetime 0.25 + 0.12 * tier and count
    /// 14 + 6 * tier, so a small merge lands in ~150–300ms of visible
    /// motion and a big one reads bigger. The old fixed 0.9s lifetime
    /// with a 1.4s cleanup was 3–5x too slow. Tiers 3+ add two offset
    /// emitters hue-shifted ±0.06 for a chromatic burst (A3-17).
    /// Reduce Motion collapses the burst to a single static particle.
    static func burst(at point: CGPoint, color: SKColor, tier: BlobTier) -> SKNode {
        let root = SKNode()
        root.position = point
        let lifetime: CGFloat = 0.25 + 0.12 * CGFloat(tier.rawValue)
        let count = 14 + 6 * tier.rawValue
        let e = SKEmitterNode()
        e.particleTexture = softDotTexture
        e.numParticlesToEmit = reduceMotion ? 1 : count
        e.particleBirthRate = 300
        e.emissionAngleRange = .pi * 2
        e.particleSpeed = reduceMotion ? 0 : 130
        e.particleSpeedRange = reduceMotion ? 0 : 130
        e.particleLifetime = lifetime
        e.particleScale = 0.1
        e.particleScaleSpeed = -0.09
        e.particleColor = color
        e.particleColorBlendFactor = 1.0
        e.particleAlpha = 1.0
        e.particleAlphaSpeed = -1.0
        e.particleBlendMode = .add
        e.yAcceleration = -120
        root.addChild(e)
        // Chromatic burst (A3-17): tiers 3+ spray two extra additive
        // emitters offset ±2pt with the hue shifted ±0.06.
        if !reduceMotion, tier.rawValue >= 3 {
            for (offset, shift) in [(-2, 0.06), (2, -0.06)] {
                let extra = SKEmitterNode()
                extra.particleTexture = softDotTexture
                extra.numParticlesToEmit = count / 2
                extra.particleBirthRate = 300
                extra.emissionAngleRange = .pi * 2
                extra.particleSpeed = 100
                extra.particleSpeedRange = 100
                extra.particleLifetime = lifetime
                extra.particleScale = 0.08
                extra.particleScaleSpeed = -0.07
                extra.particleColor = color.shiftedHue(by: CGFloat(shift))
                extra.particleColorBlendFactor = 1.0
                extra.particleAlpha = 0.9
                extra.particleAlphaSpeed = -1.0
                extra.particleBlendMode = .add
                extra.yAcceleration = -120
                extra.position = CGPoint(x: CGFloat(offset), y: 0)
                root.addChild(extra)
            }
        }
        if let shards = artTexture(named: "burst-shards") {
            let sprite = SKSpriteNode(texture: shards)
            let d = tier.radius * 2 * 1.6
            sprite.size = CGSize(width: d, height: d)
            sprite.zPosition = 1
            if reduceMotion {
                sprite.run(.sequence([
                    .fadeOut(withDuration: 0.4),
                    .removeFromParent(),
                ]))
            } else {
                sprite.setScale(0.7)
                sprite.run(.sequence([
                    .group([
                        .scale(to: 1.1, duration: 0.18),
                        .fadeAlpha(to: 0.9, duration: 0.18),
                    ]),
                    .fadeOut(withDuration: 0.3),
                    .removeFromParent(),
                ]))
            }
            root.addChild(sprite)
        }
        // Self-cleanup: the longest-lived particle (Prism, 0.85s) is
        // out well before lifetime + 0.3s.
        root.run(.sequence([
            SKAction.wait(forDuration: lifetime + 0.3),
            SKAction.removeFromParent(),
        ]))
        return root
    }

    /// Brief merge glow behind a newborn orb (r23 phase B
    /// animation pass): additive soft dot, alpha 0.35, expands
    /// 1.5x and fades in 0.28s, then removes itself. Sits under
    /// the orb (z -1 relative to the world) so it reads as light
    /// from the merge, never a cover over the pile. Caller
    /// positions it; Reduce Motion callers skip it entirely.
    static func mergeGlow(radius: CGFloat, color: SKColor) -> SKNode {
        let glow = SKSpriteNode(
            texture: softDotTexture,
            size: CGSize(width: radius * 2.6, height: radius * 2.6))
        glow.color = color
        glow.colorBlendFactor = 1
        glow.blendMode = .add
        glow.alpha = 0.35
        glow.zPosition = -1
        glow.name = "mergeGlow"
        let expand = SKAction.scale(to: 1.5, duration: 0.28)
        expand.timingMode = .easeOut
        glow.run(.sequence([
            .group([expand, .fadeOut(withDuration: 0.28)]),
            .removeFromParent(),
        ]))
        return glow
    }

    /// Expanding Supernova ring (Package H, review A3-15): a circle
    /// that scales to 3.2x over 0.45s while its line thins to 0 and it
    /// fades out. Fired from the Supernova branch alongside the bursts.
    static func shockwaveRing(radius: CGFloat, color: SKColor) -> SKNode {
        let ring = SKShapeNode(circleOfRadius: radius)
        ring.strokeColor = color
        ring.fillColor = .clear
        ring.lineWidth = 6
        ring.zPosition = ZLayer.shockwaveRing
        if reduceMotion {
            ring.run(.sequence([.fadeOut(withDuration: 0.2), .removeFromParent()]))
            return ring
        }
        ring.run(.sequence([
            .group([
                .scale(to: 3.2, duration: 0.45),
                .fadeOut(withDuration: 0.45),
                .customAction(withDuration: 0.45) { node, elapsed in
                    (node as? SKShapeNode)?.lineWidth = max(0, 6 * (1 - elapsed / 0.45))
                },
            ]),
            .removeFromParent(),
        ]))
        return ring
    }

    /// Cached rainbow band for the Prism sweep: a horizontal rainbow
    /// gradient, so the swept band reads as hue-cycling light.
    private static let rainbowBandTexture: SKTexture = {
        let size = CGSize(width: 24, height: 64)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            let colors = [UIColor.red, UIColor.orange, UIColor.yellow,
                          UIColor.green, UIColor.blue, UIColor.purple].map(\.cgColor) as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: colors,
                                      locations: [0, 0.2, 0.4, 0.6, 0.8, 1])!
            c.drawLinearGradient(gradient,
                                 start: CGPoint(x: 0, y: 0),
                                 end: CGPoint(x: size.width, y: 0),
                                 options: [])
        }
        return SKTexture(image: image)
    }()

    /// Prism sweep (Package H, review A3-16): a rainbow band swept
    /// across the jar width over ~0.5s when a Prism is created.
    /// Additive, so it reads as light passing through the glass. The
    /// caller positions the node at the jar's left edge (its centre
    /// starts at jarLeft); it moves +width and fades out.
    static func prismSweep(width: CGFloat, height: CGFloat) -> SKNode {
        let band = SKSpriteNode(texture: rainbowBandTexture)
        band.size = CGSize(width: 24, height: height)
        band.blendMode = .add
        band.zPosition = ZLayer.shockwaveRing
        if reduceMotion {
            band.alpha = 0.4
            band.run(.sequence([.fadeOut(withDuration: 0.2), .removeFromParent()]))
            return band
        }
        band.alpha = 0
        band.run(.sequence([
            .group([
                .fadeAlpha(to: 0.85, duration: 0.12),
                .moveBy(x: width, y: 0, duration: 0.5),
            ]),
            .fadeOut(withDuration: 0.15),
            .removeFromParent(),
        ]))
        return band
    }
}
