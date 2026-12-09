import SpriteKit
import UIKit

/// Callbacks from the physics scene into SwiftUI (via GameViewModel).
/// SpriteKit always calls these on the main thread.
protocol MergeSceneDelegate: AnyObject {
    func mergeScene(_ scene: MergeScene, didChangeScore score: Int)
    func mergeScene(_ scene: MergeScene, didChangeTiers current: BlobTier, next: BlobTier)
    /// Current cascade multiplier (1 = single merge, 2+ = chain). 0 when no
    /// chain is live. Drives the visible CHAIN chip in the HUD.
    func mergeScene(_ scene: MergeScene, didChangeCombo combo: Int)
    /// A named milestone feat happened in this run (first Prism / Supernova).
    /// Score milestones are checked by the view model from the score itself.
    func mergeScene(_ scene: MergeScene, didReachMilestone milestone: ScoreMilestone)
    /// A merge produced a new orb (or a supernova). Drives Forge Rank XP,
    /// quests, and Codex discovery. Called once per merge, on the main thread.
    func mergeScene(_ scene: MergeScene, didMerge outcome: MergeOutcome)
    /// Rush countdown: seconds left in the run. Reported only when the
    /// displayed whole second changes, so the HUD isn't redrawn every frame.
    func mergeScene(_ scene: MergeScene, didChangeRushTimeRemaining remaining: TimeInterval)
    /// EXCEED 2: the chain-heat state changed (1.0 = the jar just went hot
    /// at chain x5+, 0.0 = the heat burned out). The view model only needs
    /// on/off for the HOT chip; the shimmer itself lives in the scene.
    func mergeScene(_ scene: MergeScene, didChangeChainHeat heat: CGFloat)
    func mergeSceneCheckpoint(_ scene: MergeScene)
    func mergeSceneDidEnd(_ scene: MergeScene)
}

extension MergeSceneDelegate {
    /// Default: chain heat is optional for conformers that only care about
    /// score/combo. GameViewModel implements it; the acceptance suite
    /// drives it directly on a view model.
    func mergeScene(_ scene: MergeScene, didChangeChainHeat heat: CGFloat) {}
}

private enum PhysicsCategory {
    static let blob: UInt32 = 0x1
    static let wall: UInt32 = 0x2
}

/// One physics blob. The visual (glow layers, theme dressing) lives in a
/// child named "visual" so pop animations never touch the physics body.
final class BlobNode: SKNode {
    let tier: BlobTier
    var merging = false

    init(tier: BlobTier, theme: BlobTheme) {
        self.tier = tier
        super.init()
        name = "blob"
        addChild(BlobNode.makeVisual(tier: tier, theme: theme))
        let body = SKPhysicsBody(circleOfRadius: tier.radius * 0.94)
        body.categoryBitMask = PhysicsCategory.blob
        body.contactTestBitMask = PhysicsCategory.blob
        body.collisionBitMask = PhysicsCategory.blob | PhysicsCategory.wall
        // EXCEED 2: restitution 0.22 -> 0.1, the genre consensus (Nova
        // Drop 0.08, Phaser/Box2D clones 0.1). Ours was bouncier than the
        // genre: piles jittered instead of settling. Pinned by
        // restitution_is_0.1; the settled-pile screenshots are the feel
        // check — dense and still, not dead.
        body.restitution = 0.1
        body.friction = 0.45
        body.linearDamping = 0.12
        body.allowsRotation = false
        physicsBody = body
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    static func makeVisual(tier: BlobTier, theme: BlobTheme) -> SKNode {
        let node = GlassRenderer.mergeBlobNode(radius: tier.radius, tier: tier, theme: theme)
        node.name = "visual"
        return node
    }

    /// Re-skins the blob (theme change) without touching physics.
    func applyTheme(_ theme: BlobTheme) {
        childNode(withName: "visual")?.removeFromParent()
        addChild(BlobNode.makeVisual(tier: tier, theme: theme))
    }
}

/// Suika-style merge gameplay: tap to drop glowing glass blobs into the jar,
/// two identical touching blobs merge into the next tier, game over when the
/// pile rests above the dashed danger line for ~2 seconds.
final class MergeScene: SKScene, SKPhysicsContactDelegate {

    weak var gameDelegate: MergeSceneDelegate?
    var theme: BlobTheme = .classic
    var reduceMotion = false {
        didSet {
            // The fired-Forge ember jet obeys Reduce Motion too; refresh
            // first so both directions (on and off) apply immediately.
            refreshForgePresentation()
            guard reduceMotion else { return }
            // Keep transient popup/burst cleanup actions alive.
            let visuals = world.children.compactMap { ($0 as? BlobNode)?.childNode(withName: "visual") }
            for root in visuals + [childNode(withName: "background"), childNode(withName: "dropper")].compactMap({ $0 }) {
                root.enumerateChildNodes(withName: "//*") { node, _ in
                    node.removeAllActions()
                    (node as? SKEmitterNode)?.particleBirthRate = 0
                }
            }
            childNode(withName: "jar")?.removeAllActions()
            childNode(withName: "jar")?.position = .zero
        }
    }
    private var prepared = false
    private var clock: () -> TimeInterval = { CACurrentMediaTime() }
    private var layoutSize: CGSize = .zero

    // Layout (computed in didMove from the scene size).
    private var world = SKNode()      // blobs, bursts, popups — cleared on reset
    private var statics = SKNode()    // jar walls/floor — survive reset
    private var jarLeft: CGFloat = 0
    private var jarRight: CGFloat = 0
    private var floorY: CGFloat = 0
    private var mouthY: CGFloat = 0
    private var dangerY: CGFloat = 0
    private var dropY: CGFloat = 0
    private var dangerLine: SKSpriteNode?
    private var dangerCountdownLabel: SKLabelNode?
    private var guideLine: SKSpriteNode?
    private var aimX: CGFloat = 0
    /// The brass/obsidian dropper claw holding the current orb, hanging
    /// immediately above the jar mouth and tracking the aim.
    private var dropperNode: SKNode?
    /// Foreground glass: the jar frame orbs render beneath (z 5).
    private var jarForegroundNode: SKNode?

    /// Jar layout for the harness (and any SwiftUI that needs it): the
    /// playable bounds in scene points. The staging code in
    /// NativeAcceptance must read these, never its own constants, so a
    /// layout change never silently de-syncs the test pile.
    var playLayout: (left: CGFloat, right: CGFloat, floor: CGFloat, mouth: CGFloat, danger: CGFloat) {
        (jarLeft, jarRight, floorY, mouthY, dangerY)
    }

    /// The look-fix test pile: a designed 23-orb mixed board (shared by
    /// the --show-fired-forge hook and the lookfix regression check).
    /// A SETTLED HEAP, not a grid: the old grid staged rows with
    /// vertical gaps, so on restore it collapsed, same-tier orbs met,
    /// and the Supernova shockwave cascaded it 23 -> 11 visible (CI
    /// 48290179491). Every heap orb already rests on the floor or is
    /// nestled on two orbs below at its exact nestled point, and no
    /// two same-tier orbs touch — the only merge the pile can start is
    /// the one the hook stages. The pile holds NO Prisms: two r52
    /// Prisms cannot touch on this heap's surface (the nestled cap
    /// positions are 110+pt apart), so the --show-fired-forge hook adds
    /// the touching pair in mid-air above the heap (they merge on
    /// contact before they can fall). Pile top ~0.39 (393x759) /
    /// ~0.32 (402x874), below the danger line at 0.76.
    /// ABSOLUTE OFFSETS, not fractions: (x, y) are points from
    /// (jarLeft, floorY). The pile's physics (radii, nestling) is in
    /// fixed points, but the snapshot/restore API stages by fractions
    /// of the play height, and the play height varies 493pt (393x759)
    /// to 592pt (402x874) — a 20% spread. Fractions of play height
    /// therefore do NOT preserve nestled geometry: a pile exact at
    /// 393x759 floats ~6pt per row at 402x874 (the top orbs ~30pt
    /// high), falls on restore, and cascades 23 -> 11/12 (CI
    /// 48305271594, 48308699478, 48311039398) no matter the raise
    /// (8/1/0pt) or spacing (54/60pt) — the raise and spacing were
    /// never the lever; the fraction scaling was. Absolute offsets are
    /// scale-invariant: the same pile is exactly nestled at every size
    /// where it fits (verified 393x759 + 402x874; the lattice is 60pt
    /// spacing, same-tier gaps 12pt droplets / 24pt sparks). The check
    /// places these directly; the hook converts them to fractions for
    /// the live scene via playLayout. NOTE: the pile is 348pt wide and
    /// fits the 369/378pt jars (393/402); it is not staged at the
    /// 375x667 SE size and need not fit its 352.5pt jar.
    static let lookfixTestPile: [(x: CGFloat, y: CGFloat, tier: BlobTier)] = [
        // Floor row: six droplets resting on the floor (y 24.0 = radius).
        (34.7, 24.0, .droplet), (94.7, 24.0, .droplet), (154.7, 24.0, .droplet),
        (214.7, 24.0, .droplet), (274.7, 24.0, .droplet), (334.7, 24.0, .droplet),
        // Second row: five sparks nestled in the gaps (y 53.4).
        (64.7, 53.4, .spark), (124.7, 53.4, .spark), (184.7, 53.4, .spark),
        (244.7, 53.4, .spark), (304.7, 53.4, .spark),
        // Third row: four droplets (y 82.8) + a bloom cap on the right slope.
        (94.7, 82.8, .droplet), (154.7, 82.8, .droplet), (214.7, 82.8, .droplet),
        (274.7, 82.8, .droplet), (332.2, 99.9, .bloom),
        // Fourth row: three sparks (y 112.2).
        (124.7, 112.2, .spark), (184.7, 112.2, .spark), (244.7, 112.2, .spark),
        // Top row: two droplets (y 141.6) + a star cap on the left and an orb cap on the right.
        (154.7, 141.6, .droplet), (214.7, 141.6, .droplet),
        (73.7, 147.5, .star), (267.1, 154.6, .orb),
    ]

    // Run state.
    private var score = 0
    private var currentTier: BlobTier = .spark
    private var nextTier: BlobTier = .droplet
    private var lastDropAt: TimeInterval = -10
    private var lastUpdate: TimeInterval = 0
    private var dangerTime: TimeInterval = 0
    private var comboCount = 0
    private var lastMergeAt: TimeInterval = -10
    private var gameOver = false
    private var lastCheckpoint: TimeInterval = 0

    // Daily Challenge seed (Package C): a seeded run deals the same drop
    // sequence for everyone. Nil = Classic random drops.
    private var dailySeedValue: UInt64?
    private var seededRNG: SeededRNG?

    // Rush timer (Package D): nil = no timer (Classic / Rescue). While set,
    // update() accrues elapsed play time — paused scenes never accrue, so
    // opening Settings or the Forge doesn't burn Rush time — and the run
    // ends at the limit OR on jar overflow, whichever comes first. The
    // danger-line grace is untouched: overflow still ends a Rush run.
    private var rushDuration: TimeInterval?
    private var rushElapsed: TimeInterval = 0
    private var lastReportedRushSecond: Int = -1

    // Cosmetics + Forge restoration (Package C): applied to the backdrop
    // and jar outline. The physics walls never change with cosmetics.
    private var jarRect: CGRect = .zero
    private var jarTint: UIColor?
    private var backgroundStyle: ForgeBackgroundStyle = .classic
    private var forgeGlowLevel = 0

    // EXCEED 1: the fired Forge. A Supernova fires the Forge for the rest
    // of the run: merge points x2, the jar glows hotter, light spills.
    // Presentation rule (code breakdown): the fired state is a
    // decaying-but-refreshed scalar — every merge refreshes forgeHeat
    // toward 1, update() cools it toward the fired floor (0.55), and the
    // glow node + ember jet only read that scalar. Events drive
    // presentation, NEVER the physics step: scoring reads forgeFired (a
    // run-state boolean), physics reads nothing here, background nodes
    // are created once and never rebuilt per merge.
    private(set) var forgeFired = false
    private var forgeHeat: CGFloat = 0
    private var forgeGlowNode: SKSpriteNode?
    private var forgeEmberNode: SKEmitterNode?

    // EXCEED 2: Cascade Composer chain heat. A merge at chain x5+ sets
    // chainHeat to 1; every further merge at x5+ refreshes it, otherwise
    // update() cools it toward 0 over ~4s. While chainHeat > 0 the run is
    // genuinely harder — orbs fall faster (gravity x1.2) and the danger
    // line drops 28pt — and the jar shows it (red shimmer + ember jet
    // around the line). This is a RISK mechanic, not a boost: the heat is
    // the price of the big multiplier, never a paid escape — nothing buys
    // it off. Presentation rule, same as EXCEED 1: the heat is a decaying
    // scalar refreshed by merge events; the glow + jet nodes are created
    // once and only their alpha / birth rate moves. Physics reads only
    // the scalar (gravity + the effective danger line), never the nodes.
    private(set) var chainHeat: CGFloat = 0
    private var lastReportedChainHeat: CGFloat = 0
    private var chainHeatGlowNode: SKSpriteNode?
    private var chainHeatEmberNode: SKEmitterNode?

    /// The danger line's live height: lowered by the chain heat, so the
    /// line visibly tightens while the jar is hot. The grace timer is
    /// untouched — a merge during the grace window still saves the run.
    var effectiveDangerY: CGFloat { dangerY - MergeGame.hotDangerInset * chainHeat }

    // MARK: - Setup

    override func didMove(to view: SKView) {
        prepareIfNeeded()
    }

    func prepareIfNeeded() {
        guard !prepared else { return }
        prepared = true
        physicsWorld.contactDelegate = self
        physicsWorld.gravity = CGVector(dx: 0, dy: MergeGame.baseGravity)

        addChild(statics)
        addChild(world)

        let bg = GlassRenderer.studioBackground(size: size, glowLevel: forgeGlowLevel, style: backgroundStyle)
        bg.name = "background"
        bg.position = CGPoint(x: size.width / 2, y: size.height / 2)
        addChild(bg)

        layoutJar()
        // EXCEED 1: fired-Forge presentation nodes, created ONCE here.
        // They survive reset() (they are scene children, not world
        // children) and are never rebuilt per merge — only their alpha /
        // birth rate moves, driven by forgeHeat in update().
        let glow = GlassRenderer.firedForgeGlow(
            size: CGSize(width: size.width * 1.15, height: size.height * 0.6))
        glow.name = "forgeGlow"
        glow.position = CGPoint(x: size.width / 2, y: size.height * 0.30)
        glow.alpha = 0
        addChild(glow)
        forgeGlowNode = glow
        let jet = GlassRenderer.emberEmitter()
        jet.name = "forgeEmbers"
        jet.particleBirthRate = 0
        jet.position = CGPoint(x: size.width / 2, y: floorY + 10)
        jet.zPosition = -1
        addChild(jet)
        forgeEmberNode = jet
        // EXCEED 2: chain-heat presentation nodes, created ONCE here.
        // They survive reset() (scene children, not world children) and
        // are never rebuilt per merge — only alpha / birth rate move,
        // driven by chainHeat in update(). The glow hangs on the danger
        // line (the thing the heat threatens); the jet rises from just
        // below it, so hot embers visibly climb past the line. The wash
        // is deliberately strong (alpha ~0.55-0.8 at full heat, 360pt
        // tall): heat must read in a still, not just in motion.
        let heatGlow = GlassRenderer.chainHeatShimmer(
            size: CGSize(width: size.width * 1.1, height: 360))
        heatGlow.name = "chainHeatGlow"
        heatGlow.position = CGPoint(x: size.width / 2, y: dangerY)
        heatGlow.alpha = 0
        addChild(heatGlow)
        chainHeatGlowNode = heatGlow
        let heatJet = GlassRenderer.emberEmitter()
        heatJet.name = "chainHeatEmbers"
        heatJet.particleBirthRate = 0
        heatJet.position = CGPoint(x: size.width / 2, y: dangerY - 60)
        heatJet.zPosition = -1
        addChild(heatJet)
        chainHeatEmberNode = heatJet
        currentTier = .spark
        nextTier = drawDropTier()
        gameDelegate?.mergeScene(self, didChangeScore: 0)
        gameDelegate?.mergeScene(self, didChangeTiers: currentTier, next: nextTier)
    }

    /// Daily Challenge seed: every run with this seed deals the same drop
    /// sequence (the RNG re-seeds on reset, so a restarted daily run deals
    /// the same orbs as a fresh one). Nil = Classic random drops.
    func setDailySeed(_ seed: UInt64?) {
        dailySeedValue = seed
        seededRNG = seed.map { SeededRNG(seed: $0) }
    }

    private func drawDropTier() -> BlobTier {
        seededRNG?.nextTier() ?? BlobTier.randomDropTier()
    }

    private func layoutJar() {
        layoutSize = size
        // Look-fix layout (review §1A): the jar is the screen. The outer
        // width is 90–95% of the screen and the height 64–72% — the
        // remainder after the compact top band (HUD ~96pt + the dropper
        // zone), the dropper claw hanging above the mouth, and the
        // bottom zone (tools + tier strip). All insets scale with the
        // scene so the proportions hold on iPhone SE through 16 Pro.
        // 393x759: margin 12, topInset 152, floor 114, jar 493 (65%).
        // 402x874: margin 12, topInset 160, floor 122, jar 592 (68%).
        let sideMargin = max(10, size.width * 0.03)
        jarLeft = sideMargin
        jarRight = size.width - sideMargin
        let topInset = max(132, min(160, size.height * 0.20))
        floorY = max(96, min(122, size.height * 0.15))
        mouthY = size.height - topInset
        dangerY = mouthY - (mouthY - floorY) * 0.24
        dropY = mouthY + 2

        let jarW = jarRight - jarLeft
        let midX = (jarLeft + jarRight) / 2

        // Rear glass jar (Batch 1 art, behind the orbs).
        let rect = CGRect(x: jarLeft - 12, y: floorY - 12,
                          width: jarW + 24, height: mouthY + 24 - floorY + 12)
        jarRect = rect
        let jar = GlassRenderer.jarNode(rect: rect, tint: jarTint)
        jar.name = "jar"
        addChild(jar)

        // Foreground glass: the jar frame, over the orbs (z 5) — the
        // rear/foreground split the review demands. Added right after
        // the rear jar so the danger line and guide render above it.
        let jarForeground = GlassRenderer.jarForegroundNode(rect: rect, tint: jarTint)
        jarForeground.name = "jarForeground"
        addChild(jarForeground)
        jarForegroundNode = jarForeground

        // Physics walls: floor + two sides, ending at the mouth so blobs can
        // be dropped in and the pile can rise above.
        func staticBody(at position: CGPoint, size: CGSize) {
            let node = SKNode()
            node.position = position
            let body = SKPhysicsBody(rectangleOf: size)
            body.isDynamic = false
            body.categoryBitMask = PhysicsCategory.wall
            body.collisionBitMask = PhysicsCategory.blob
            body.contactTestBitMask = 0
            node.physicsBody = body
            statics.addChild(node)
        }
        staticBody(at: CGPoint(x: midX, y: floorY - 8), size: CGSize(width: jarW + 40, height: 16))
        let wallH = mouthY + 60 - floorY
        staticBody(at: CGPoint(x: jarLeft - 6, y: floorY + wallH / 2), size: CGSize(width: 12, height: wallH))
        staticBody(at: CGPoint(x: jarRight + 6, y: floorY + wallH / 2), size: CGSize(width: 12, height: wallH))

        // Dashed danger line.
        let line = SKSpriteNode(texture: GlassRenderer.dashedLineTexture(width: jarW))
        line.position = CGPoint(x: midX, y: dangerY)
        line.zPosition = 5
        line.alpha = 0.85
        addChild(line)
        dangerLine = line

        // Visible grace countdown: seconds left above the line, shown only
        // while the pile is crowded. Sits just above the danger line.
        let countdown = SKLabelNode(text: "")
        countdown.fontName = "AvenirNext-Bold"
        countdown.fontSize = 30
        countdown.fontColor = Palette.danger.skColor
        countdown.verticalAlignmentMode = .center
        countdown.position = CGPoint(x: midX, y: dangerY + 30)
        countdown.zPosition = 6
        countdown.isHidden = true
        addChild(countdown)
        dangerCountdownLabel = countdown

        // Drop guide line: the Batch 1 dashed guide art, tracking the
        // current aim column. Falls back to the procedural dashed line
        // when the asset is missing.
        aimX = midX
        let guideHeight = dropY - floorY
        let guide: SKSpriteNode
        if let guideArt = GlassRenderer.dropGuideArtTexture() {
            guide = SKSpriteNode(texture: guideArt)
            guide.size = CGSize(width: 12, height: guideHeight)
            guide.name = "dropGuideArt"
        } else {
            guide = SKSpriteNode(texture: GlassRenderer.verticalDashedLineTexture(height: guideHeight))
            guide.name = "dropGuideProcedural"
        }
        guide.position = CGPoint(x: aimX, y: floorY + guideHeight / 2)
        guide.zPosition = 3
        guide.alpha = 0.85
        addChild(guide)
        guideLine = guide

        // Dropper claw: brass/obsidian, hanging immediately above the
        // jar mouth and holding the current orb at 0.72 scale. The node
        // sits at (aimX, mouthY + 2) — the orb spawns exactly where the
        // claw held it (dropY is the same point). The mount bar tops out
        // ~mouthY+54 even for a Bloom, inside the dropper zone between
        // the HUD (~94pt) and the jar on the 393x759 scene; the claw is
        // rebuilt here per layout; the held orb swaps per tier change.
        let dropper = SKNode()
        dropper.name = "dropper"
        dropper.position = CGPoint(x: aimX, y: mouthY + 2)
        dropper.zPosition = 6
        addChild(dropper)
        dropperNode = dropper
        rebuildDropperOrb()
    }

    /// Swaps the dropper's held orb to the current tier (called on tier
    /// change and per layout). The claw itself is fixed: prongs sized
    /// for Bloom, mount and hub rebuilt only when the tier changes, so
    /// a re-aim never rebuilds the mechanism.
    func rebuildDropperOrb() {
        guard let dropper = dropperNode else { return }
        dropper.removeAllChildren()
        dropper.addChild(GlassRenderer.dropperContents(radius: currentTier.radius, tier: currentTier, theme: theme))
    }

    /// Moves the drop guide line to a scene-space x (clamped to the jar).
    /// Called on drag-aim from SwiftUI; the drop itself also re-aims here.
    /// The dropper claw tracks the same aim column.
    func setAimX(_ x: CGFloat) {
        guard prepared, !gameOver else { return }
        let r = currentTier.radius
        aimX = min(max(x, jarLeft + r), jarRight - r)
        guideLine?.position.x = aimX
        dropperNode?.position.x = aimX
    }

    /// Rush timer setup. Nil clears the timer (Classic / Rescue). Called
    /// by the view model when a run starts; reset() zeroes the elapsed time
    /// but keeps the duration, so a restarted Rush run gets a full 120s.
    func setRushDuration(_ duration: TimeInterval?) {
        rushDuration = duration
        rushElapsed = 0
        lastReportedRushSecond = -1
    }

    /// Seconds left on the Rush clock (the full duration when unset).
    var rushTimeRemaining: TimeInterval {
        guard let duration = rushDuration else { return GameMode.rushDuration }
        return max(0, duration - rushElapsed)
    }

    /// Advances the Rush clock by dt seconds of play. Called by update()
    /// every frame; the acceptance suite drives it directly on an
    /// unpresented scene, which exercises the same expiry path. A paused
    /// scene never reaches here (update() returns early), so Settings, the
    /// Forge sheet, and backgrounding never burn Rush time.
    func tickRushTimer(dt: TimeInterval) {
        guard let duration = rushDuration, !gameOver else { return }
        rushElapsed += dt
        let remaining = max(0, duration - rushElapsed)
        let second = Int(ceil(remaining))
        if second != lastReportedRushSecond {
            lastReportedRushSecond = second
            gameDelegate?.mergeScene(self, didChangeRushTimeRemaining: remaining)
        }
        if rushElapsed >= duration {
            triggerGameOver()
        }
    }

    /// Deals the deterministic Rescue pile (see RescueDeal). Called after
    /// reset() when a Rescue run starts; the pile is the run, so there is
    /// no random drop-in — the first orbs the player drops land on it.
    func dealRescuePile() {
        guard prepared else { return }
        for spec in RescueDeal.orbs {
            let blob = BlobNode(tier: spec.tier, theme: theme)
            blob.position = CGPoint(
                x: jarLeft + CGFloat(spec.x) * (jarRight - jarLeft),
                y: floorY + CGFloat(spec.lift))
            world.addChild(blob)
        }
    }

    /// Live orb count, for the Rescue win check (pile reduced to ≤1).
    func blobCount() -> Int {
        world.children.compactMap { $0 as? BlobNode }.count
    }

    /// Ends a Rescue run as a WIN (pile cleared), freezing the jar like a
    /// game over but with the success sound instead of the game-over sound.
    /// The score still settles the same way (Embers + XP + quests) — the
    /// win is recorded by the view model before this is called.
    func completeRescueWin() {
        guard !gameOver else { return }
        gameOver = true
        isPaused = true
        SoundManager.shared.play(.combo)
        Haptics.success()
        gameDelegate?.mergeSceneDidEnd(self)
    }

    // MARK: - Dropping

    /// Drops the current blob at a scene-space x (clamped to the jar).
    func dropBlob(atX x: CGFloat) {
        guard prepared, !gameOver, !isPaused else { return }
        let now = clock()
        guard now - lastDropAt >= MergeGame.dropCooldown else { return }
        lastDropAt = now

        let r = currentTier.radius
        let cx = min(max(x, jarLeft + r), jarRight - r)
        aimX = cx
        guideLine?.position.x = aimX
        dropperNode?.position.x = aimX
        let blob = BlobNode(tier: currentTier, theme: theme)
        blob.position = CGPoint(x: cx, y: dropY)
        world.addChild(blob)
        if !reduceMotion, let visual = blob.childNode(withName: "visual") {
            visual.setScale(0.6)
            visual.run(.scale(to: 1.0, duration: 0.18))
        }

        SoundManager.shared.play(.drop)
        Haptics.light()

        currentTier = nextTier
        nextTier = drawDropTier()
        gameDelegate?.mergeScene(self, didChangeTiers: currentTier, next: nextTier)
        // The claw swaps to the new current orb and releases it: prongs
        // open as the orb drops, then close on the next orb. Under
        // Reduce Motion the swap is instant, no animation. Rotation
        // signs: the left prong opens counter-clockwise (-0.3), the
        // right clockwise (+0.3) — the tips swing out from the orb.
        rebuildDropperOrb()
        if !reduceMotion {
            let prongs = [dropperNode?.childNode(withName: "prongL"), dropperNode?.childNode(withName: "prongR")]
            prongs[0]?.run(.sequence([
                .rotate(toAngle: -0.3, duration: 0.12),
                .rotate(toAngle: 0, duration: 0.18),
            ]))
            prongs[1]?.run(.sequence([
                .rotate(toAngle: 0.3, duration: 0.12),
                .rotate(toAngle: 0, duration: 0.18),
            ]))
        }
    }

    // MARK: - Earned jar tools (Package C)

    /// Shuffle tool: lift every orb back above the mouth and let physics
    /// re-settle the jar. Tiers are preserved; positions are re-dealt.
    /// Board state only — no score or combo change from the tool itself.
    func shuffleJar() {
        guard prepared, !gameOver, !isPaused else { return }
        let blobs = world.children.compactMap { $0 as? BlobNode }
        for blob in blobs {
            let r = blob.tier.radius
            // Re-deal above the mouth, inside a shallow band: high enough
            // to fall and re-settle, low enough to stay under the
            // off-screen cleanup (mouthY + 120 is still below the top).
            blob.position = CGPoint(
                x: CGFloat.random(in: (jarLeft + r)...(jarRight - r)),
                y: mouthY + 30 + CGFloat.random(in: 0...90))
            blob.physicsBody?.velocity = .zero
        }
        SoundManager.shared.play(.resume)
        Haptics.medium()
    }

    /// Bomb tool: clear the biggest orb in the jar (ties go to the highest).
    /// Board state only — no score, no combo change.
    func bombLargestOrb() {
        guard prepared, !gameOver, !isPaused else { return }
        let blobs = world.children.compactMap { $0 as? BlobNode }
        guard let target = blobs.max(by: {
            $0.tier.radius == $1.tier.radius
                ? $0.position.y < $1.position.y
                : $0.tier.radius < $1.tier.radius
        }) else { return }
        world.addChild(GlassRenderer.burst(at: target.position, color: theme.skColor(for: target.tier), radius: target.tier.radius))
        target.removeFromParent()
        SoundManager.shared.play(.combo)
        Haptics.heavy()
    }

    /// Swap tool: replace the next orb with a different droppable tier.
    func swapNextTier() {
        guard prepared, !gameOver, !isPaused else { return }
        var replacement = drawDropTier()
        while replacement == nextTier {
            replacement = drawDropTier()
        }
        nextTier = replacement
        gameDelegate?.mergeScene(self, didChangeTiers: currentTier, next: nextTier)
        SoundManager.shared.play(.click)
        Haptics.selection()
    }

    /// Applies equipped cosmetics + Forge glow to the backdrop and jar
    /// outline. Rebuilds only the visual nodes; physics walls and the pile
    /// are untouched.
    func applyCosmetics(jarTint: UIColor?, backgroundStyle: ForgeBackgroundStyle, glowLevel: Int) {
        self.jarTint = jarTint
        self.backgroundStyle = backgroundStyle
        self.forgeGlowLevel = min(max(glowLevel, 0), ForgePiece.all.count)
        guard prepared else { return }
        childNode(withName: "background")?.removeFromParent()
        let bg = GlassRenderer.studioBackground(size: size, glowLevel: forgeGlowLevel, style: backgroundStyle)
        bg.name = "background"
        bg.position = CGPoint(x: size.width / 2, y: size.height / 2)
        addChild(bg)
        childNode(withName: "jar")?.removeFromParent()
        let jar = GlassRenderer.jarNode(rect: jarRect, tint: jarTint)
        jar.name = "jar"
        addChild(jar)
        // The foreground glass takes the same tint as the rear jar, so a
        // shop jar re-skins both layers together.
        childNode(withName: "jarForeground")?.removeFromParent()
        let jarForeground = GlassRenderer.jarForegroundNode(rect: jarRect, tint: jarTint)
        jarForeground.name = "jarForeground"
        addChild(jarForeground)
        jarForegroundNode = jarForeground
    }

    // MARK: - Merging

    func didBegin(_ contact: SKPhysicsContact) {
        guard let a = contact.bodyA.node as? BlobNode,
              let b = contact.bodyB.node as? BlobNode else { return }
        mergeIfEligible(a, b)
    }

    private func mergeIfEligible(_ a: BlobNode, _ b: BlobNode) {
        guard !gameOver, !isPaused, a !== b,
              a.parent === world, b.parent === world,
              a.tier == b.tier, !a.merging, !b.merging
        else { return }
        a.merging = true
        b.merging = true
        mergeBlobs(a, b)
    }

    private func mergeBlobs(_ a: BlobNode, _ b: BlobNode) {
        let tier = a.tier
        let mid = CGPoint(x: (a.position.x + b.position.x) / 2,
                          y: (a.position.y + b.position.y) / 2)
        a.removeFromParent()
        b.removeFromParent()

        let now = clock()
        if now - lastMergeAt < MergeGame.comboWindow {
            comboCount += 1
        } else {
            comboCount = 1
        }
        lastMergeAt = now
        gameDelegate?.mergeScene(self, didChangeCombo: comboCount)

        // EXCEED 2: the chain heats the jar at x5+. The heat is the price
        // of the big multiplier: while it burns, orbs fall faster and the
        // danger line drops (see update()). A further merge at x5+
        // refreshes it to full; otherwise it cools over ~4s. The ignition
        // moment gets the combo arpeggio + a heavy haptic — the same
        // announcement shape as the Supernova, smaller.
        if comboCount >= MergeGame.chainHeatThreshold {
            let justIgnited = chainHeat == 0
            chainHeat = 1.0
            refreshChainHeatPresentation()
            if justIgnited {
                reportChainHeat()
                SoundManager.shared.play(.combo)
                Haptics.heavy()
            }
        }

        // Two Prisms annihilate: there is no tier 7, just a supernova.
        if tier == .prism {
            gameDelegate?.mergeScene(self, didReachMilestone: .firstSupernova)
            gameDelegate?.mergeScene(self, didMerge: .supernova)
            world.addChild(GlassRenderer.burst(at: mid, color: .white, radius: BlobTier.prism.radius))
            world.addChild(GlassRenderer.burst(at: mid, color: theme.skColor(for: .prism), radius: BlobTier.prism.radius))
            // EXCEED 2: a Supernova pops too — the annihilation shoves the
            // jar just like any merge, at Prism radius.
            applyMergeShockwave(at: mid, newbornRadius: BlobTier.prism.radius)
            // EXCEED 1: the firing merge pays the flat bonus; a Supernova
            // that lands while the Forge is ALREADY fired pays double.
            // Then the Forge fires for the rest of the run: merge points
            // x2 (see the tier branch below), the jar glows hotter, and
            // the event is recorded by the view model (Codex + daily bonus).
            // Look fix: no in-scene "FORGE FIRED" banner — the event is
            // announced once, in the SwiftUI notification slot (see the
            // view model), and the score feedback is the small "+points"
            // popup below. In-scene big banners were the layout bug.
            addScore(MergeGame.supernovaBonus * (forgeFired ? 2 : 1), at: mid)
            forgeFired = true
            forgeHeat = 1.0
            refreshForgePresentation()
            SoundManager.shared.play(.combo)
            Haptics.heavy()
            return
        }

        guard let next = BlobTier(rawValue: tier.rawValue + 1) else { return }
        let blob = BlobNode(tier: next, theme: theme)
        blob.position = mid
        world.addChild(blob)
        // EXCEED 2: every merge pops — a radial velocity impulse to the
        // neighbours, radius 2.6x the newborn's radius, strength scaled
        // with the chain. This is what makes big chains shake the jar and
        // risk the run. Applied here, after the newborn exists, so the
        // newborn itself (distance 0 from the merge point) is untouched.
        applyMergeShockwave(at: mid, newbornRadius: next.radius)
        gameDelegate?.mergeScene(self, didMerge: .tier(next))
        if !reduceMotion, let visual = blob.childNode(withName: "visual") {
            visual.setScale(0.55)
            visual.run(.sequence([
                .scale(to: 1.12, duration: 0.12),
                .scale(to: 1.0, duration: 0.10),
            ]))
        }

        world.addChild(GlassRenderer.burst(at: mid, color: theme.skColor(for: next), radius: next.radius))
        // EXCEED 1: while the Forge is fired, every merge pays double.
        // The heat refreshes here too — this merge IS the event the
        // presentation scalar consumes (see update() for the decay).
        let points = next.scoreValue * comboCount * (forgeFired ? 2 : 1)
        if forgeFired {
            forgeHeat = min(1, forgeHeat + 0.2)
            refreshForgePresentation()
        }
        // Look fix: the score feedback is the small "+points" popup
        // only. The chain multiplier lives in the SwiftUI HUD (the
        // CHAIN chip) and, at x5+, in the single notification slot —
        // never as a big in-scene label stacked over the pile.
        addScore(points, at: mid)

        SoundManager.shared.play(.merge(tier: next.rawValue))
        switch next.rawValue {
        case 0...1: Haptics.light()
        case 2...3: Haptics.medium()
        default: Haptics.heavy()
        }
        if next == .prism {
            gameDelegate?.mergeScene(self, didReachMilestone: .firstPrism)
            SoundManager.shared.play(.combo)
            Haptics.success()
        }
    }

    /// Score feedback: one small "+points" popup (22pt) at the merge
    /// point. That is the only in-scene text a merge produces — the
    /// review's event-priority system moves every bigger announcement
    /// (Supernova, Prism, Chain HOT) into the single SwiftUI
    /// notification slot, so two labels can never stack or clip over
    /// the pile. The popup is clamped on screen (see clampPopupX).
    private func addScore(_ points: Int, at point: CGPoint) {
        score += points
        gameDelegate?.mergeScene(self, didChangeScore: score)
        let popup = GlassRenderer.popupLabel(text: "+\(points)", color: SKColor(white: 1, alpha: 0.85),
                                             fontSize: 22)
        popup.position = point
        world.addChild(popup)
        clampPopupX(popup)
    }

    /// Keeps a popup label fully on screen: a long label centred on a
    /// merge near the jar wall runs off the edge (the "CHAIN x12 · HOT"
    /// popup did exactly that in the first screenshots that caught a
    /// live chain — cut off at the left edge in one shot, the right in
    /// the other). Call after the label is in the world, so frame.width
    /// is the real text width. Only the x moves; the y stays where the
    /// merge happened. The frame includes the label's current scale
    /// (0.6 at creation — the pop-in scales to 1.15x), so divide it out
    /// and clamp for the LARGEST scale the animation reaches, or the
    /// label grows off the edge mid-pop (the x23 HOT popup did exactly
    /// that in run 48269803754 even with the first version of this clamp).
    private func clampPopupX(_ label: SKLabelNode) {
        let scale = max(label.xScale, 0.01)
        let half = label.frame.width / scale * 1.15 / 2
        guard half > 0 else { return }
        label.position.x = min(max(label.position.x, half + 8), size.width - half - 8)
    }

    /// Drives the fired-Forge presentation nodes from the forgeHeat
    /// scalar. Called from update() every frame, from every merge that
    /// refreshes the heat, and from reset()/restore(). No allocation, no
    /// node rebuilds: only alpha and birth rate move.
    private func refreshForgePresentation() {
        forgeGlowNode?.alpha = forgeFired ? 0.35 + 0.5 * forgeHeat : 0
        forgeEmberNode?.particleBirthRate = (forgeFired && !reduceMotion) ? 25 + 75 * forgeHeat : 0
    }

    // MARK: - EXCEED 2: merge-pop shockwave + chain heat

    /// The merge pop (code breakdown S1): a radial velocity impulse to
    /// every neighbour inside 2.6x the newborn's radius, linear falloff,
    /// strength scaled with the chain (S2's burst/speed scaling extended
    /// from visuals to physics). This runs inside the physics step's
    /// merge handling, on bodies that already exist: it changes velocity
    /// only — never position, never a teleport, never a pile rebuild
    /// (S7: never teleport a body without waking it; we don't teleport
    /// at all). The newborn sits exactly at the merge point (distance 0)
    /// and is skipped, so a merge never shoves its own child.
    private func applyMergeShockwave(at point: CGPoint, newbornRadius: CGFloat) {
        let radius = MergeGame.shockwaveRadiusFactor * newbornRadius
        let scaledChain = min(comboCount, MergeGame.shockwaveChainCap)
        let peak = MergeGame.shockwaveBaseImpulse
            + MergeGame.shockwavePerChainImpulse * CGFloat(max(0, scaledChain - 1))
        for blob in world.children.compactMap({ $0 as? BlobNode }) {
            guard let body = blob.physicsBody else { continue }
            let dx = blob.position.x - point.x
            let dy = blob.position.y - point.y
            let distance = hypot(dx, dy)
            guard distance > 1, distance < radius else { continue }
            let falloff = 1 - distance / radius
            let speed = peak * falloff
            var velocity = CGVector(dx: body.velocity.dx + dx / distance * speed,
                                    dy: body.velocity.dy + dy / distance * speed)
            let magnitude = hypot(velocity.dx, velocity.dy)
            if magnitude > MergeGame.shockwaveMaxSpeed {
                velocity = CGVector(dx: velocity.dx / magnitude * MergeGame.shockwaveMaxSpeed,
                                    dy: velocity.dy / magnitude * MergeGame.shockwaveMaxSpeed)
            }
            body.velocity = velocity
        }
    }

    /// Drives the chain-heat presentation nodes from the chainHeat scalar.
    /// Same shape as refreshForgePresentation: no allocation, no rebuilds,
    /// only alpha and birth rate move. The shimmer breathes (a slow sine)
    /// unless Reduce Motion is on, in which case it sits at a flat alpha.
    private func refreshChainHeatPresentation() {
        let shimmer: CGFloat
        if reduceMotion {
            shimmer = 0.5 * chainHeat
        } else {
            // Strong on purpose: the first green run's wash (0.42-0.6)
            // was unreadable against the dark jar in a still. Heat must
            // read in a screenshot, not just in motion.
            let breathe = 0.55 + 0.25 * abs(sin(Double(chainHeat) * 9 + clock()))
            shimmer = CGFloat(breathe) * chainHeat
        }
        chainHeatGlowNode?.alpha = chainHeat > 0 ? shimmer : 0
        chainHeatEmberNode?.particleBirthRate = (!reduceMotion && chainHeat > 0) ? 60 * chainHeat : 0
    }

    /// Reports the heat state to the view model, but only on a real change:
    /// ignition (1.0) and burnout (0.0). The decay between them is scene
    /// presentation only — the HUD needs on/off, not a per-frame scalar.
    private func reportChainHeat() {
        guard chainHeat != lastReportedChainHeat else { return }
        lastReportedChainHeat = chainHeat
        gameDelegate?.mergeScene(self, didChangeChainHeat: chainHeat)
    }

    /// Clears the chain heat (restart, restore, suspend, Continue): the
    /// gravity, danger line, shimmer, and HUD all return to cold together.
    /// The delegate is told only if it previously heard the jar was hot.
    private func clearChainHeat() {
        chainHeat = 0
        physicsWorld.gravity = CGVector(dx: 0, dy: MergeGame.baseGravity)
        refreshChainHeatPresentation()
        dangerLine?.position.y = dangerY
        dangerCountdownLabel?.position.y = dangerY + 30
        reportChainHeat()
    }

    // Look fix: the scene no longer shakes anything. Screen shake is
    // view-layer only — the SwiftUI view shakes the SpriteView on the
    // view model's shakeNonce (Supernova / Prism, Reduce-Motion-gated).
    // The old shake() jittered the "jar" decoration node; a scene-level
    // shake could never reach the HUD, and the physics world must never
    // move (see physics_world_never_shakes). Deleted, not moved: the
    // pin now lives in the view model (reduced_motion_no_shake in
    // NativeAcceptance) and in lookfix_shake_is_view_layer_only below.


    // MARK: - Danger line & game over

    override func update(_ currentTime: TimeInterval) {
        let dt = lastUpdate > 0 ? min(currentTime - lastUpdate, 0.1) : 0
        lastUpdate = currentTime
        guard !gameOver, !isPaused else { return }

        // The chain dies when the combo window lapses with no merge: the
        // HUD multiplier falls back to x1 instead of lingering.
        if comboCount > 0 && clock() - lastMergeAt >= MergeGame.comboWindow {
            comboCount = 0
            gameDelegate?.mergeScene(self, didChangeCombo: 0)
        }

        // EXCEED 1: the fired Forge cools between merges, toward the fired
        // floor (0.55) — never to zero while the Forge burns. Presentation
        // only: this scalar never feeds scoring or physics.
        if forgeFired {
            forgeHeat = max(0.55, forgeHeat - dt * 0.10)
        } else if forgeHeat > 0 {
            forgeHeat = max(0, forgeHeat - dt * 0.5)
        }
        refreshForgePresentation()

        // EXCEED 2: chain heat cools toward 0 over ~4s. While it burns,
        // gravity runs hotter (orbs fall faster) and the danger line sits
        // lower (the line visibly tightens); both ease back as it cools.
        // The grace timer is untouched — the heat is the risk, the timer
        // is still the save.
        if chainHeat > 0 {
            chainHeat = max(0, chainHeat - dt * MergeGame.chainHeatCoolRate)
            if chainHeat == 0 { reportChainHeat() }
        }
        physicsWorld.gravity = CGVector(
            dx: 0,
            dy: MergeGame.baseGravity * (1 + (MergeGame.hotGravityScale - 1) * chainHeat))
        refreshChainHeatPresentation()
        dangerLine?.position.y = effectiveDangerY
        dangerCountdownLabel?.position.y = effectiveDangerY + 30

        // Rush clock: the run ends at the limit or on overflow, whichever
        // comes first. dt is 0 on the first frame (lastUpdate was 0).
        tickRushTimer(dt: dt)
        guard !gameOver else { return }

        let blobs = world.children.compactMap { $0 as? BlobNode }
        for blob in blobs where blob.position.y > size.height + 120 {
            blob.removeFromParent() // safety: never lose a blob off-screen
        }

        // A blob counts against the line only when it is nearly settled —
        // freshly dropped blobs fall through the zone too fast to count.
        // EXCEED 2: the line is the EFFECTIVE line — lowered while the jar
        // is hot, so a hot chain can end a run the cold line would spare.
        let crowded = blobs.contains { blob in
            guard let v = blob.physicsBody?.velocity else { return false }
            return blob.position.y + blob.tier.radius * 0.5 > effectiveDangerY
                && hypot(v.dx, v.dy) < 70
        }
        if crowded {
            dangerTime += dt
            dangerLine?.alpha = reduceMotion ? 0.85 : 0.55 + 0.45 * abs(sin(dangerTime * 9))
            // Visible grace countdown: seconds left before the run ends.
            // The run never ends suddenly — the number is on screen first.
            let remaining = max(0, MergeGame.dangerHoldTime - dangerTime)
            dangerCountdownLabel?.text = String(format: "%.1fs", remaining)
            dangerCountdownLabel?.isHidden = false
            if !reduceMotion {
                dangerCountdownLabel?.setScale(1 + 0.12 * abs(sin(dangerTime * 9)))
            }
        } else {
            dangerTime = 0
            dangerLine?.alpha = 0.85
            dangerCountdownLabel?.isHidden = true
            dangerCountdownLabel?.setScale(1)
        }
        if dangerTime >= MergeGame.dangerHoldTime {
            triggerGameOver()
        }
    }

    override func didSimulatePhysics() {
        guard !gameOver, !isPaused else { return }
        let now = clock()
        if now - lastCheckpoint >= 2 {
            lastCheckpoint = now
            gameDelegate?.mergeSceneCheckpoint(self)
        }
    }

    private func triggerGameOver() {
        gameOver = true
        isPaused = true // freeze the pile behind the game-over overlay
        SoundManager.shared.play(.gameOver)
        Haptics.error()
        gameDelegate?.mergeSceneDidEnd(self)
    }

    // MARK: - Run control (called from SwiftUI)

    func reset() {
        isPaused = false
        world.removeAllActions()
        world.position = .zero
        world.removeAllChildren()
        childNode(withName: "jar")?.removeAllActions()
        childNode(withName: "jar")?.position = .zero
        lastUpdate = 0
        score = 0
        comboCount = 0
        dangerTime = 0
        gameOver = false
        lastDropAt = -10
        lastMergeAt = -10
        // EXCEED 1: a fresh run starts with a cold Forge. The fired state
        // is run-scoped — a restart is a new run, so the x2 ends here.
        forgeFired = false
        forgeHeat = 0
        refreshForgePresentation()
        // EXCEED 2: a fresh run starts with a cold jar, too — no leftover
        // heat, fast gravity, or lowered danger line from the last run.
        clearChainHeat()
        // A restarted Rush run gets a full clock; the duration itself is
        // mode config and survives reset. A relaunched Rush run also
        // restarts the clock at full (the snapshot carries no timer state)
        // — generous to the player, never against them.
        rushElapsed = 0
        lastReportedRushSecond = -1
        // A seeded daily run re-deals the same sequence after a restart.
        if let seed = dailySeedValue { seededRNG = SeededRNG(seed: seed) }
        currentTier = .spark
        nextTier = drawDropTier()
        dangerLine?.alpha = 0.85
        dangerCountdownLabel?.isHidden = true
        dangerCountdownLabel?.setScale(1)
        aimX = (jarLeft + jarRight) / 2
        guideLine?.position.x = aimX
        dropperNode?.position.x = aimX
        rebuildDropperOrb()
        gameDelegate?.mergeScene(self, didChangeScore: 0)
        gameDelegate?.mergeScene(self, didChangeCombo: 0)
        gameDelegate?.mergeScene(self, didChangeTiers: currentTier, next: nextTier)
    }

    /// Rewarded-ad Continue: clears the top 3 rows of blobs and resumes.
    /// Rows are 72pt horizontal bands, counted from the highest blob down.
    func resumeByClearingTopRows() {
        guard gameOver else { return }
        let blobs = world.children.compactMap { $0 as? BlobNode }
            .sorted { $0.position.y > $1.position.y }
        let band: CGFloat = 72
        var rows = 0
        var lastY: CGFloat? = nil
        for blob in blobs {
            if let ly = lastY, abs(blob.position.y - ly) < band {
                // Same row as the previous blob.
            } else {
                rows += 1
                lastY = blob.position.y
            }
            if rows > 3 { break }
            world.addChild(GlassRenderer.burst(at: blob.position,
                                               color: theme.skColor(for: blob.tier), radius: blob.tier.radius))
            blob.removeFromParent()
        }
        dangerTime = 0
        lastUpdate = 0
        lastMergeAt = -10
        comboCount = 0
        dangerLine?.alpha = 0.85
        dangerCountdownLabel?.isHidden = true
        dangerCountdownLabel?.setScale(1)
        gameOver = false
        isPaused = false
        // EXCEED 2: a Continue is a fresh start at the top of the jar —
        // the heat does not survive it.
        clearChainHeat()
        gameDelegate?.mergeScene(self, didChangeCombo: 0)
        SoundManager.shared.play(.resume)
    }

    /// Re-skins every blob in the jar (theme purchase/selection).
    func applyTheme(_ newTheme: BlobTheme) {
        theme = newTheme
        for case let blob as BlobNode in world.children {
            blob.applyTheme(newTheme)
        }
        // The held orb re-skins with the theme (art in Classic,
        // procedural elsewhere).
        rebuildDropperOrb()
    }
}


extension MergeScene {
    func setSuspended(_ suspended: Bool) {
        isPaused = suspended || gameOver
        lastUpdate = 0
        lastMergeAt = -10
        comboCount = 0
        // EXCEED 2: suspending (Settings, Forge, background) ends the
        // chain — and the heat with it, so the jar never resumes hot with
        // no chain on screen.
        clearChainHeat()
        gameDelegate?.mergeScene(self, didChangeCombo: 0)
    }

    func snapshot(continueUsed: Bool, isNewBest: Bool) -> RunSnapshot {
        RunSnapshot(score: score, current: currentTier, next: nextTier,
                    gameOver: gameOver, continueUsed: continueUsed, isNewBest: isNewBest,
                    blobs: world.children.compactMap { node in
            guard let blob = node as? BlobNode else { return nil }
            let velocity = blob.physicsBody?.velocity ?? .zero
            return RunSnapshot.Blob(tier: blob.tier,
                x: Double((blob.position.x - jarLeft) / (jarRight - jarLeft)),
                y: Double((blob.position.y - floorY) / (mouthY - floorY)),
                vx: Double(velocity.dx), vy: Double(velocity.dy))
        },
                    // Memberwise-init order is declaration order: forgeFired
                    // is declared after blobs, so it goes last.
                    forgeFired: forgeFired)
    }

    func restore(_ saved: RunSnapshot) {
        guard saved.isValid else { return }
        prepareIfNeeded()
        world.removeAllChildren()
        score = saved.score
        currentTier = saved.current
        nextTier = saved.next
        gameOver = saved.gameOver
        // EXCEED 1: a relaunched run keeps its fired state — the glow is
        // re-lit at 0.8 heat right away (update() is paused while the run
        // is frozen, so the alpha is set here, not left for the next frame).
        forgeFired = saved.forgeFired
        forgeHeat = forgeFired ? 0.8 : 0
        refreshForgePresentation()
        // EXCEED 2: chain heat is transient (it burns out in ~4s) and is
        // NOT in the snapshot — a restored run always starts cold, with
        // base gravity and the full danger line.
        clearChainHeat()
        dangerTime = 0
        dangerCountdownLabel?.isHidden = true
        dangerCountdownLabel?.setScale(1)
        lastUpdate = 0
        lastDropAt = -10
        lastMergeAt = -10
        comboCount = 0
        for item in saved.blobs {
            let blob = BlobNode(tier: item.tier, theme: theme)
            blob.position = CGPoint(
                x: min(max(jarLeft + CGFloat(item.x) * (jarRight - jarLeft), jarLeft + item.tier.radius), jarRight - item.tier.radius),
                y: max(floorY + item.tier.radius, floorY + CGFloat(item.y) * (mouthY - floorY)))
            blob.physicsBody?.velocity = CGVector(dx: item.vx, dy: item.vy)
            world.addChild(blob)
        }
        isPaused = gameOver
        rebuildDropperOrb()
        gameDelegate?.mergeScene(self, didChangeScore: score)
        gameDelegate?.mergeScene(self, didChangeCombo: 0)
        gameDelegate?.mergeScene(self, didChangeTiers: currentTier, next: nextTier)
    }

    func resizePreservingRun(to newSize: CGSize) {
        guard newSize != layoutSize, newSize.width > 100, newSize.height > 300 else { return }
        let saved = snapshot(continueUsed: false, isNewBest: false)
        let wasPaused = isPaused
        size = newSize
        statics.removeAllChildren()
        childNode(withName: "jar")?.removeFromParent()
        childNode(withName: "jarForeground")?.removeFromParent()
        childNode(withName: "dropper")?.removeFromParent()
        dangerLine?.removeFromParent()
        dangerCountdownLabel?.removeFromParent()
        guideLine?.removeFromParent()
        childNode(withName: "background")?.removeFromParent()
        let bg = GlassRenderer.studioBackground(size: size, glowLevel: forgeGlowLevel, style: backgroundStyle)
        bg.name = "background"
        bg.position = CGPoint(x: size.width / 2, y: size.height / 2)
        addChild(bg)
        layoutJar()
        // The fired-Forge nodes survive the resize (they are scene
        // children, not rebuilt), but their positions track the scene size.
        forgeGlowNode?.position = CGPoint(x: newSize.width / 2, y: newSize.height * 0.30)
        forgeEmberNode?.position = CGPoint(x: newSize.width / 2, y: floorY + 10)
        // EXCEED 2: the heat nodes track the danger line, which layoutJar
        // just recomputed for the new size.
        chainHeatGlowNode?.position = CGPoint(x: newSize.width / 2, y: dangerY)
        chainHeatEmberNode?.position = CGPoint(x: newSize.width / 2, y: dangerY - 60)
        restore(saved)
        setSuspended(wasPaused)
    }
}
#if DEBUG
extension MergeScene {
    /// DEBUG-only screenshot staging: adds two touching blobs of the given
    /// tier at the given point. Real physics merges them on the next step
    /// through the normal contact path (didBegin -> mergeIfEligible), so
    /// the merge, its score, its chain step, its shockwave, and its heat
    /// are all real — only the TIMING is staged. The --show-chain hooks
    /// use this because the harness screenshots ~4s after the report is
    /// written, long after the 1.4s chain window would lapse on a
    /// hook-staged chain; the pairs are added after the report instead,
    /// timed to be live at screenshot time.
    func debugAddTouchingPair(tier: BlobTier, at point: CGPoint) {
        guard prepared, !gameOver, !isPaused else { return }
        let r = tier.radius
        let a = BlobNode(tier: tier, theme: theme)
        let b = BlobNode(tier: tier, theme: theme)
        a.position = CGPoint(x: point.x - r * 0.55, y: point.y)
        b.position = CGPoint(x: point.x + r * 0.55, y: point.y)
        world.addChild(a)
        world.addChild(b)
    }

    /// DEBUG-only: the text labels currently in the world, for the
    /// acceptance suite's no-big-banners check (a real Supernova must
    /// leave only the small "+points" popup in the world).
    func worldLabels() -> [SKLabelNode] {
        world.children.compactMap { $0 as? SKLabelNode }
    }

    static func regressionChecks() -> [String: Bool] {
        var checks: [String: Bool] = [:]
        let scene = MergeScene(size: CGSize(width: 393, height: 759))
        var testTime: TimeInterval = 100
        scene.clock = { testTime }
        scene.prepareIfNeeded()
        let children = scene.children.count
        scene.prepareIfNeeded()
        checks["scene_setup_idempotent"] = scene.children.count == children
        scene.size = CGSize(width: 375, height: 667)
        scene.resizePreservingRun(to: scene.size)
        checks["spriteview_resize_rebuilds_jar"] =
            abs(scene.jarRight - (375 - max(10, 375 * 0.03))) < 0.001 && scene.layoutSize == scene.size
        // Look fix: the jar is the screen — outer width 90–95% of the
        // scene, height 64–72%. At 375x667 the margins are 11.25 and
        // the jar is 352.5 wide (94%) by 439 tall (65.8%).
        let jarW = scene.jarRight - scene.jarLeft
        let jarH = scene.mouthY - scene.floorY
        checks["lookfix_jar_is_wide_and_tall"] =
            jarW / scene.size.width >= 0.90 && jarW / scene.size.width <= 0.95
            && jarH / scene.size.height >= 0.64 && jarH / scene.size.height <= 0.72
        // Look fix: the dropper claw holds the current orb and tracks
        // the aim column; the foreground glass frame exists over the
        // orbs (z 5), at less than full opacity so it never covers them.
        // "//heldOrb": the held orb is a grandchild of the dropper (the
        // dropperContents root sits between them), so the search must
        // be recursive — a direct-child lookup finds nothing.
        let dropper = scene.childNode(withName: "dropper")
        checks["lookfix_dropper_holds_current_orb"] =
            dropper?.childNode(withName: "//heldOrb") != nil
        scene.setAimX(120)
        checks["lookfix_dropper_follows_aim"] = dropper?.position.x == 120
        let jarFrame = scene.childNode(withName: "jarForeground")?.childNode(withName: "jarFrame") as? SKSpriteNode
        checks["lookfix_foreground_glass_layer_exists"] =
            jarFrame != nil && jarFrame!.zPosition == 5 && jarFrame!.alpha < 1
        scene.dropBlob(atX: -1000)
        let first = scene.world.children.compactMap { $0 as? BlobNode }.first!
        checks["drop_clamped_to_jar"] = first.position.x >= scene.jarLeft + first.tier.radius
        scene.dropBlob(atX: 1000)
        checks["drop_cooldown"] = scene.world.children.compactMap { $0 as? BlobNode }.count == 1
        testTime += MergeGame.dropCooldown
        scene.dropBlob(atX: 1000)
        checks["drop_allowed_at_cooldown_boundary"] = scene.world.children.compactMap { $0 as? BlobNode }.count == 2
        scene.setAimX(120)
        checks["drop_guide_follows_aim"] = scene.guideLine?.position.x == 120
        scene.setAimX(-1000)
        checks["drop_guide_clamped_to_jar"] = (scene.guideLine?.position.x ?? 0) >= scene.jarLeft + BlobTier.spark.radius
        for tier in BlobTier.allCases {
            scene.reset()
            let a = BlobNode(tier: tier, theme: .classic)
            let b = BlobNode(tier: tier, theme: .classic)
            a.position = CGPoint(x: 170, y: 180)
            b.position = CGPoint(x: 210, y: 180)
            scene.world.addChild(a)
            scene.world.addChild(b)
            scene.mergeIfEligible(a, b)
            let blobs = scene.world.children.compactMap { $0 as? BlobNode }
            let expected = tier == .prism ? 2500 : BlobTier(rawValue: tier.rawValue + 1)!.scoreValue
            checks["merge_\(tier.name)"] = scene.score == expected && (tier == .prism ? blobs.isEmpty : blobs.count == 1 && blobs[0].tier.rawValue == tier.rawValue + 1)
            scene.mergeIfEligible(a, b)
            checks["duplicate_contact_\(tier.name)_ignored"] = scene.score == expected
        }
        scene.reset()
        let mismatchA = BlobNode(tier: .spark, theme: .classic)
        let mismatchB = BlobNode(tier: .orb, theme: .classic)
        scene.world.addChild(mismatchA)
        scene.world.addChild(mismatchB)
        scene.mergeIfEligible(mismatchA, mismatchB)
        checks["different_tiers_do_not_merge"] = scene.score == 0 && scene.world.children.count == 2
        scene.reset()
        for _ in 0..<2 {
            let a = BlobNode(tier: .spark, theme: .classic)
            let b = BlobNode(tier: .spark, theme: .classic)
            scene.world.addChild(a)
            scene.world.addChild(b)
            scene.mergeIfEligible(a, b)
        }
        checks["combo_multiplier"] = scene.score == 90
        testTime += MergeGame.comboWindow + 0.1
        scene.update(10)
        checks["combo_expires_after_window"] = scene.comboCount == 0
        // EXCEED 2: Cascade Composer — the 1.4s chain window, the
        // merge-pop shockwave, the x5+ heat, and the 0.1 restitution.
        // Window boundary, both sides: merges 1.2s apart sustain the
        // chain (the old 0.9s window dropped them); merges 1.5s apart
        // reset it, so chains are earnable, not free.
        checks["combo_window_is_1.4"] = MergeGame.comboWindow == 1.4
        // Pinned with a tolerance, not ==: SpriteKit stores restitution
        // through the physics engine's float32, so 0.1 reads back as
        // 0.10000000149... — exactly equal in float, never in Double.
        checks["restitution_is_0.1"] = abs((BlobNode(tier: .spark, theme: .classic).physicsBody?.restitution ?? 1) - 0.1) < 0.001
        scene.reset()
        let mergeSparks: () -> Void = {
            let a = BlobNode(tier: .spark, theme: .classic)
            let b = BlobNode(tier: .spark, theme: .classic)
            a.position = CGPoint(x: 170, y: 180)
            b.position = CGPoint(x: 210, y: 180)
            scene.world.addChild(a)
            scene.world.addChild(b)
            scene.mergeIfEligible(a, b)
        }
        mergeSparks() // chain 1: a Spark merge creates a Droplet, +30
        testTime += 1.2
        mergeSparks() // chain 2, still inside the 1.4s window: +60
        checks["combo_window_1.4_sustains_at_1.2s"] = scene.comboCount == 2 && scene.score == 90
        testTime += 1.5
        mergeSparks() // 1.5s gap: the window lapsed, chain 1 again, +30
        checks["combo_window_expires_at_1.5s"] = scene.comboCount == 1 && scene.score == 120
        // Shockwave: a merge shoves a neighbour inside 2.6x the newborn
        // radius, leaves a far blob alone, and never moves anything but
        // velocity — the newborn sits exactly at the midpoint, the
        // neighbour stays where it was, only its velocity changes.
        scene.reset()
        let pairA = BlobNode(tier: .spark, theme: .classic)
        let pairB = BlobNode(tier: .spark, theme: .classic)
        pairA.position = CGPoint(x: 170, y: 180)
        pairB.position = CGPoint(x: 210, y: 180)
        let near = BlobNode(tier: .droplet, theme: .classic)
        near.position = CGPoint(x: 235, y: 180) // 45pt from the merge point, inside 2.6 x 24 = 62.4
        let far = BlobNode(tier: .bloom, theme: .classic)
        far.position = CGPoint(x: 310, y: 180) // 120pt away, outside the radius
        scene.world.addChild(pairA)
        scene.world.addChild(pairB)
        scene.world.addChild(near)
        scene.world.addChild(far)
        scene.mergeIfEligible(pairA, pairB)
        let newborn = scene.world.children.compactMap { $0 as? BlobNode }
            .first { $0.tier == .droplet && $0.position == CGPoint(x: 190, y: 180) }
        let nearVelocity = near.physicsBody?.velocity ?? .zero
        let farVelocity = far.physicsBody?.velocity ?? .zero
        // Threshold 15, not 20: at the Dec 9 radii the newborn Droplet
        // is 24, so the shove is 70 x (1 - 45/62.4) = 19.5 — the old 20
        // threshold was tuned to the old 27 radius (70.2 reach, 25.1).
        // The check pins direction (near moves right, far stays put),
        // not the old radius.
        checks["shockwave_shoves_neighbours"] = newborn != nil
            && nearVelocity.dx > 15 && abs(nearVelocity.dy) < 1
            && farVelocity == .zero
        checks["shockwave_never_teleports"] = near.position == CGPoint(x: 235, y: 180)
            && far.position == CGPoint(x: 310, y: 180)
        // Shockwave strength scales with the chain: the same neighbour at
        // the same distance gets shoved harder by a chain-5 merge than by
        // a chain-1 merge.
        let chain1Shove = nearVelocity.dx
        scene.reset()
        for _ in 0..<4 { mergeSparks() } // warm the chain to 4, elsewhere
        let hotA = BlobNode(tier: .spark, theme: .classic)
        let hotB = BlobNode(tier: .spark, theme: .classic)
        hotA.position = CGPoint(x: 280, y: 320)
        hotB.position = CGPoint(x: 320, y: 320)
        let hotNear = BlobNode(tier: .droplet, theme: .classic)
        hotNear.position = CGPoint(x: 345, y: 320) // 45pt from this merge point too
        scene.world.addChild(hotA)
        scene.world.addChild(hotB)
        scene.world.addChild(hotNear)
        scene.mergeIfEligible(hotA, hotB) // chain 5: heat ignites here
        let chain5Shove = hotNear.physicsBody?.velocity.dx ?? 0
        checks["shockwave_scales_with_chain"] = chain5Shove > chain1Shove * 1.3
        // Chain heat: five quick merges ignite it — one update frame in,
        // gravity runs hotter, the danger line has dropped, the shimmer
        // is lit. Forty-five 0.1s frames cool it out (~4s) and release
        // everything; a restart cools it at once.
        scene.reset()
        for _ in 0..<5 { mergeSparks() }
        scene.update(20)
        checks["chain_heat_triggers_at_five"] = scene.chainHeat > 0.9
            && scene.physicsWorld.gravity.dy < MergeGame.baseGravity * 1.1
            && scene.effectiveDangerY < scene.dangerY - 20
            && (scene.chainHeatGlowNode?.alpha ?? 0) > 0
        for i in 1...45 { scene.update(20 + Double(i) * 0.1) }
        checks["chain_heat_cools_and_releases"] = scene.chainHeat == 0
            && scene.physicsWorld.gravity.dy == MergeGame.baseGravity
            && scene.effectiveDangerY == scene.dangerY
            && (scene.chainHeatGlowNode?.alpha ?? 1) == 0
        for _ in 0..<5 { mergeSparks() }
        scene.reset()
        checks["chain_heat_resets_on_restart"] = scene.chainHeat == 0
            && scene.physicsWorld.gravity.dy == MergeGame.baseGravity
            && (scene.chainHeatGlowNode?.alpha ?? 1) == 0
        // Look fix: the score popup is the small "+points" label only
        // (22pt) — the old 34pt CHAIN/MERGE banners are gone, so the
        // clamp is now measured on the "+100" label at the 1.15 pop
        // scale. Each edge is measured separately.
        scene.addScore(100, at: CGPoint(x: 10, y: 300))
        let leftPopup = scene.world.children.compactMap { $0 as? SKLabelNode }.last
        leftPopup?.setScale(1.15)
        let leftOK = leftPopup != nil
            && leftPopup!.frame.minX >= 0 && leftPopup!.frame.maxX <= scene.size.width
            && leftPopup!.text == "+100" && leftPopup!.fontSize == 22
        scene.addScore(100, at: CGPoint(x: scene.size.width - 10, y: 400))
        let rightPopup = scene.world.children.compactMap { $0 as? SKLabelNode }.last
        rightPopup?.setScale(1.15)
        let rightOK = rightPopup != nil
            && rightPopup!.frame.minX >= 0 && rightPopup!.frame.maxX <= scene.size.width
            && rightPopup!.text == "+100" && rightPopup!.fontSize == 22
        checks["score_popup_stays_on_screen"] = leftOK && rightOK
        // Look fix: NO big banners in the scene, ever. The Supernova
        // pays its 2500 and the only label it leaves in the world is
        // the small "+2500" popup; "FORGE FIRED" and "PRISM!" now live
        // in the single SwiftUI notification slot (pinned in
        // NativeAcceptance, where a view model exists). Driven through
        // a real prism merge at the jar's left edge, measured at the
        // 1.15 pop scale. This replaces supernova_banner_stays_on_screen,
        // which pinned the old architecture.
        scene.reset()
        let prismA = BlobNode(tier: .prism, theme: .classic)
        let prismB = BlobNode(tier: .prism, theme: .classic)
        prismA.position = CGPoint(x: 30, y: 300)
        prismB.position = CGPoint(x: 60, y: 300)
        scene.world.addChild(prismA)
        scene.world.addChild(prismB)
        scene.mergeIfEligible(prismA, prismB) // Supernova
        let worldLabels = scene.world.children.compactMap { $0 as? SKLabelNode }
        for banner in worldLabels { banner.setScale(1.15) }
        checks["lookfix_no_big_banners_in_scene"] =
            worldLabels.count == 1
            && worldLabels.allSatisfy { $0.fontSize <= 24 && $0.text == "+2500" }
            && worldLabels.allSatisfy { $0.frame.minX >= 0 && $0.frame.maxX <= scene.size.width }
        // Look fix: two merges in a row leave exactly two small
        // "+points" popups in the world — never a stacked chain banner.
        // This replaces chain_popup_replaces_previous, which pinned the
        // old retire-the-previous-chain-label dedup.
        scene.reset()
        scene.addScore(100, at: CGPoint(x: 200, y: 300))
        scene.addScore(100, at: CGPoint(x: 200, y: 300))
        let compactPopups = scene.world.children.compactMap { $0 as? SKLabelNode }
        checks["lookfix_score_popups_are_compact_only"] =
            compactPopups.count == 2
            && compactPopups.allSatisfy { $0.fontSize == 22 && ($0.text ?? "").hasPrefix("+") }
        // Look fix: the lookfix test pile packs 23 orbs, all below the
        // danger line — the same pile the --show-fired-forge hook stages
        // (the hook adds the touching Prism pair in mid-air above it;
        // the pile itself holds no Prisms). And the heap must not
        // self-merge: no two same-tier orbs may touch, or the staged
        // pile cascades on restore (the old grid lost 23 -> 11 this
        // way). The +2pt margin is the heap's design margin — the orbs
        // sit at their exact nestled points (absolute offsets, see
        // lookfixTestPile) and do not fall at all, so the only motion
        // is the solver's sub-pt contact resolution, which does not
        // close the 12pt/24pt horizontal gaps.
        scene.reset()
        for item in MergeScene.lookfixTestPile {
            let blob = BlobNode(tier: item.tier, theme: .classic)
            // Absolute offsets from (jarLeft, floorY) — see lookfixTestPile.
            blob.position = CGPoint(x: scene.jarLeft + item.x, y: scene.floorY + item.y)
            scene.world.addChild(blob)
        }
        let pileBlobs = scene.world.children.compactMap { $0 as? BlobNode }
        checks["lookfix_test_pile_packs_twenty_three"] = pileBlobs.count == 23
            && pileBlobs.allSatisfy { $0.position.y + $0.tier.radius < scene.dangerY }
        checks["lookfix_test_pile_has_no_accidental_merges"] = {
            for i in pileBlobs.indices {
                for j in pileBlobs.indices where j > i {
                    let a = pileBlobs[i], b = pileBlobs[j]
                    guard a.tier == b.tier else { continue }
                    let d = hypot(a.position.x - b.position.x, a.position.y - b.position.y)
                    if d <= a.tier.radius + b.tier.radius + 2 { return false }
                }
            }
            return true
        }()
        // Batch 1 art wiring: the forge backdrop, glass jar, six tier
        // orbs, burst shards, and drop guide are the shipped art, not the
        // procedural renderer. The art must load; the Classic orbs must
        // use it WITHOUT the old triple-glow (Job Zero — an art sprite
        // under additive glow layers is the blowout again); the painted
        // disc must equal the physics diameter per tier; non-Classic
        // themes must stay procedural; the jar must anchor rim-to-mouth
        // and inner-bottom-to-floor; the burst must carry the shards
        // sprite.
        checks["wiring_orb_art_loads"] = BlobTier.allCases.allSatisfy {
            GlassRenderer.orbArtTexture(for: $0) != nil
        }
        checks["wiring_backdrop_jar_burst_guide_art_loads"] =
            GlassRenderer.artTexture(named: "background-forge") != nil
            && GlassRenderer.artTexture(named: "jar-glass") != nil
            && GlassRenderer.artTexture(named: "burst-shards") != nil
            && GlassRenderer.dropGuideArtTexture() != nil
        let classicOrb = GlassRenderer.mergeBlobNode(radius: 27, tier: .droplet, theme: .classic)
        let classicSprites = classicOrb.children.compactMap { $0 as? SKSpriteNode }
        checks["wiring_classic_orb_uses_art_without_triple_glow"] =
            classicSprites.count == 1
            && classicSprites.allSatisfy { $0.blendMode != .add }
        checks["wiring_orb_disc_matches_physics_radius"] = BlobTier.allCases.allSatisfy { tier in
            let node = GlassRenderer.mergeBlobNode(radius: tier.radius, tier: tier, theme: .classic)
            guard let sprite = node.children.compactMap({ $0 as? SKSpriteNode }).first else { return false }
            let disc = sprite.size.width * GlassRenderer.orbArtDiscFraction(for: tier)
            return abs(disc - tier.radius * 2) < 1
        }
        let sakuraOrb = GlassRenderer.mergeBlobNode(radius: 27, tier: .droplet, theme: .sakura)
        let sakuraSprites = sakuraOrb.children.compactMap { $0 as? SKSpriteNode }
        checks["wiring_nonclassic_theme_stays_procedural"] =
            sakuraSprites.count >= 3
            && sakuraSprites.contains { $0.blendMode == .add }
        checks["wiring_jar_uses_art"] =
            scene.childNode(withName: "jar")?.childNode(withName: "jarArt") != nil
        if let jarArt = scene.childNode(withName: "jar")?.childNode(withName: "jarArt") as? SKSpriteNode {
            let frame = jarArt.frame
            // Rim top (y 0.013 of the image) at the mouth; the vessel's
            // inner bottom (y 0.815) at the floor. Tolerance 8pt: the
            // anchor math is exact, the sprite frame rounds it.
            let rimTop = frame.maxY - 0.013 * frame.height
            let innerBottom = frame.maxY - 0.815 * frame.height
            checks["wiring_jar_geometry_anchors_to_physics_jar"] =
                abs(rimTop - scene.mouthY) < 8 && abs(innerBottom - scene.floorY) < 8
        } else {
            checks["wiring_jar_geometry_anchors_to_physics_jar"] = false
        }
        checks["wiring_backdrop_uses_forge_art"] =
            scene.childNode(withName: "background")?.childNode(withName: "forgeBackdrop") != nil
        checks["wiring_drop_guide_uses_art"] = scene.guideLine?.name == "dropGuideArt"
        let burstNode = GlassRenderer.burst(at: .zero, color: .white, radius: 27)
        checks["wiring_burst_carries_shard_sprite"] =
            burstNode.children.compactMap { $0 as? SKSpriteNode }.count == 1
        // Look fix: shake is view-layer only. The scene never shakes
        // anything — after a Supernova AND a tier-4 merge, no scene node
        // (world, jar, foreground glass, dropper, background) carries a
        // "shake" action. The old scene.shake() jittered the jar node;
        // it is deleted. The gated shake itself (Reduce Motion on =
        // no shake, off = shake on Supernova/Prism) is pinned at the
        // view-model level in NativeAcceptance, where a view model
        // exists, under the same reduced_motion_no_shake name.
        scene.reset()
        scene.reduceMotion = true
        let shakeA = BlobNode(tier: .prism, theme: .classic)
        let shakeB = BlobNode(tier: .prism, theme: .classic)
        shakeA.position = CGPoint(x: 170, y: 180)
        shakeB.position = CGPoint(x: 210, y: 180)
        scene.world.addChild(shakeA)
        scene.world.addChild(shakeB)
        scene.mergeIfEligible(shakeA, shakeB) // Supernova, Reduce Motion on
        let shakeC = BlobNode(tier: .bloom, theme: .classic)
        let shakeD = BlobNode(tier: .bloom, theme: .classic)
        shakeC.position = CGPoint(x: 170, y: 180)
        shakeD.position = CGPoint(x: 210, y: 180)
        scene.world.addChild(shakeC)
        scene.world.addChild(shakeD)
        scene.mergeIfEligible(shakeC, shakeD) // tier-4 merge
        let shakenNodes = ["jar", "jarForeground", "dropper", "background"]
            .compactMap { scene.childNode(withName: $0) }
        checks["lookfix_shake_is_view_layer_only"] =
            scene.world.action(forKey: "shake") == nil
            && shakenNodes.allSatisfy { $0.action(forKey: "shake") == nil }
        checks["physics_world_never_shakes"] = scene.world.action(forKey: "shake") == nil
        scene.reset()
        let high = BlobNode(tier: .bloom, theme: .classic)
        high.position = CGPoint(x: 200, y: scene.dangerY + 10)
        scene.world.addChild(high)
        scene.update(1)
        for i in 1...19 { scene.update(1 + Double(i) * 0.1) }
        checks["danger_requires_two_seconds"] = !scene.gameOver
        checks["danger_countdown_shows_remaining"] = scene.dangerCountdownLabel?.isHidden == false
            && scene.dangerCountdownLabel?.text == "0.1s"
        for i in 20...22 { scene.update(1 + Double(i) * 0.1) }
        checks["danger_ends_run"] = scene.gameOver && scene.isPaused
        scene.resumeByClearingTopRows()
        checks["continue_clears_and_resumes"] = !scene.gameOver && !scene.isPaused && scene.world.children.compactMap { $0 as? BlobNode }.isEmpty && scene.comboCount == 0
        scene.reset()
        // Package D: the Rush clock ends the run at the limit (driven
        // directly here — the same tick update() calls every frame), and
        // the Rescue deal packs exactly 13 orbs, all below the danger line.
        scene.setRushDuration(GameMode.rushDuration)
        scene.tickRushTimer(dt: GameMode.rushDuration - 1)
        checks["rush_timer_runs_to_last_second"] = !scene.gameOver
            && scene.rushTimeRemaining == 1
        scene.tickRushTimer(dt: 1.5)
        checks["rush_timer_expires_at_120s"] = scene.gameOver && scene.isPaused
            && scene.rushTimeRemaining == 0
        scene.setRushDuration(nil)
        scene.reset()
        scene.dealRescuePile()
        let rescueBlobs = scene.world.children.compactMap { $0 as? BlobNode }
        checks["rescue_deal_packs_thirteen_below_danger_line"] = rescueBlobs.count == RescueDeal.orbs.count
            && rescueBlobs.count == 13
            && rescueBlobs.allSatisfy { $0.position.y + $0.tier.radius < scene.dangerY }
            && scene.blobCount() == 13
        // EXCEED 1: the Supernova fires the Forge for the rest of the run.
        // The firing merge pays the flat 2500; the NEXT merge pays double;
        // a second Supernova while fired pays double too; the heat cools
        // toward its floor but the glow stays lit; reset cools the Forge;
        // and the fired state survives a snapshot round-trip.
        // Points are for the CREATED tier: a Spark merge creates a Droplet
        // (30), so the doubled spark merge pays 30 x 1 x 2 = 60.
        scene.reset()
        let novaA = BlobNode(tier: .prism, theme: .classic)
        let novaB = BlobNode(tier: .prism, theme: .classic)
        novaA.position = CGPoint(x: 170, y: 180)
        novaB.position = CGPoint(x: 210, y: 180)
        scene.world.addChild(novaA)
        scene.world.addChild(novaB)
        scene.mergeIfEligible(novaA, novaB)
        checks["supernova_fires_forge"] = scene.score == 2500 && scene.forgeFired
            && (scene.forgeGlowNode?.alpha ?? 0) > 0.4
        testTime += MergeGame.comboWindow + 0.1
        let sparkA = BlobNode(tier: .spark, theme: .classic)
        let sparkB = BlobNode(tier: .spark, theme: .classic)
        sparkA.position = CGPoint(x: 170, y: 180)
        sparkB.position = CGPoint(x: 210, y: 180)
        scene.world.addChild(sparkA)
        scene.world.addChild(sparkB)
        scene.mergeIfEligible(sparkA, sparkB)
        checks["fired_forge_doubles_merges"] = scene.score == 2560
        testTime += MergeGame.comboWindow + 0.1
        let novaC = BlobNode(tier: .prism, theme: .classic)
        let novaD = BlobNode(tier: .prism, theme: .classic)
        novaC.position = CGPoint(x: 170, y: 180)
        novaD.position = CGPoint(x: 210, y: 180)
        scene.world.addChild(novaC)
        scene.world.addChild(novaD)
        scene.mergeIfEligible(novaC, novaD)
        checks["second_supernova_pays_double_while_fired"] = scene.score == 7560 && scene.forgeFired
        // Sixty 0.1s frames cool the heat 1.0 -> 0.55 floor; the glow
        // alpha at the floor is 0.35 + 0.5 * 0.55 = 0.625.
        for i in 1...60 { scene.update(10 + Double(i) * 0.1) }
        checks["forge_heat_decays_but_stays_lit"] = (scene.forgeGlowNode?.alpha ?? 0) >= 0.6
        let firedSnapshot = scene.snapshot(continueUsed: false, isNewBest: false)
        checks["forge_fired_snapshot_carries_flag"] = firedSnapshot.forgeFired
        scene.reset()
        checks["forge_fired_resets_on_restart"] = !scene.forgeFired
            && (scene.forgeGlowNode?.alpha ?? 1) == 0
            && !scene.snapshot(continueUsed: false, isNewBest: false).forgeFired
        scene.restore(firedSnapshot)
        checks["forge_fired_survives_snapshot_restore"] = scene.forgeFired
            && (scene.forgeGlowNode?.alpha ?? 0) > 0.4
        scene.reset()
        let valid = scene.snapshot(continueUsed: false, isNewBest: false)
        var invalid = valid
        invalid.blobs = [.init(tier: .spark, x: 9, y: 0, vx: 0, vy: 0)]
        checks["invalid_save_rejected"] = valid.isValid && !invalid.isValid
        return checks
    }
}
#endif
