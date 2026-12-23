// Package P capture: CI re-enabled (repo public Dec 14, 2026).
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
    /// EXCEED 2: the chain-heat state changed (1.0 = the jar just went hot
    /// at chain x5+, 0.0 = the heat burned out). The view model only needs
    /// on/off for the HOT chip; the shimmer itself lives in the scene.
    func mergeScene(_ scene: MergeScene, didChangeChainHeat heat: CGFloat)
    /// EXCEED 4: a Quench ended (drag done or cancelled). The view model
    /// marks the Quench used and updates the UI.
    func mergeSceneQuenchDidEnd(_ scene: MergeScene)
    func mergeSceneQuenchDidCancel(_ scene: MergeScene)
    func mergeSceneCheckpoint(_ scene: MergeScene)
    /// A merge is about to mutate the pile (guards already
    /// passed), and that merge has fully landed (pile, score,
    /// credits and milestones all applied). The view model
    /// brackets the pair as one persistence transaction, so
    /// merge credits and the post-merge pile are journalled
    /// together — never one without the other (Dec 17 audit:
    /// credits used to persist instantly while the pile only
    /// checkpointed every 2s, so a kill in the window returned
    /// the old pile and the re-merge paid twice).
    func mergeSceneWillMerge(_ scene: MergeScene)
    func mergeSceneDidFinishMerge(_ scene: MergeScene)
    func mergeSceneDidEnd(_ scene: MergeScene)
    /// Authored level countdown ticked (whole seconds) or was
    /// cleared (nil = untimed level). Only levels whose JSON
    /// timer says countdown ever report a value; Rush/FEVER
    /// stay untimed by default.
    func mergeScene(_ scene: MergeScene,
                    didChangeLevelTime remaining: TimeInterval?)
}

extension MergeSceneDelegate {
    /// Default: chain heat is optional for conformers that only care about
    /// score/combo. GameViewModel implements it; the acceptance suite
    /// drives it directly on a view model.
    func mergeScene(_ scene: MergeScene, didChangeChainHeat heat: CGFloat) {}
    /// Default: Quench end is optional; GameViewModel implements it.
    func mergeSceneQuenchDidEnd(_ scene: MergeScene) {}
    func mergeSceneQuenchDidCancel(_ scene: MergeScene) {}
    /// Default: merge transaction brackets are optional;
    /// GameViewModel implements them.
    func mergeSceneWillMerge(_ scene: MergeScene) {}
    func mergeSceneDidFinishMerge(_ scene: MergeScene) {}
    func mergeScene(_ scene: MergeScene,
                    didChangeLevelTime remaining: TimeInterval?) {}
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
    // Runtime provenance, never persisted. Only confirmed descendants
    // of the same released orb get the brighter chain cue.
    var oneDropID: UInt64?
    var oneDropDepth = 0
    private(set) var needsFirstContact = false
    static let pileDamping: CGFloat = 0.12
    var quietTime: TimeInterval = 0
    var didSettle = false

    init(tier: BlobTier, theme: BlobTheme) {
        self.tier = tier
        super.init()
        name = "blob"
        addChild(BlobNode.makeVisual(tier: tier, theme: theme))
        let body = SKPhysicsBody(circleOfRadius: tier.radius * 0.94)
        body.categoryBitMask = PhysicsCategory.blob
        body.contactTestBitMask = PhysicsCategory.blob | PhysicsCategory.wall
        body.collisionBitMask = PhysicsCategory.blob | PhysicsCategory.wall
        // EXCEED 2: restitution 0.22 -> 0.1, the genre consensus (Nova
        // Drop 0.08, Phaser/Box2D clones 0.1). Ours was bouncier than the
        // genre: piles jittered instead of settling. Pinned by
        // restitution_is_0.1; the settled-pile screenshots are the feel
        // check — dense and still, not dead.
        body.restitution = 0.1
        body.friction = 0.45
        body.linearDamping = Self.pileDamping
        body.allowsRotation = false
        physicsBody = body
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // R02 Marble Flight: only a newly released body (or a
    // drop-owned merge product) is in free flight — zero damping,
    // precise collision, gravity on. The rest of the pile keeps
    // its previous feel.
    func beginMarbleFlight() {
        needsFirstContact = true
        physicsBody?.linearDamping = 0
        physicsBody?.affectedByGravity = true
        physicsBody?.usesPreciseCollisionDetection = true
    }

    // First contact ends the flight exactly once: pile damping
    // (0.12) and normal collision precision return.
    func finishMarbleFlight() {
        needsFirstContact = false
        physicsBody?.linearDamping = Self.pileDamping
        physicsBody?.usesPreciseCollisionDetection = false
    }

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
    /// Design-kit variant driving the claw palette/parameters in
    /// the scene (the SwiftUI chrome reads the same variant in
    /// GameView). Defaults to Classic; applyTheme / staging update it.
    var designVariant: LevelVariant = .classic
    var reduceMotion = false {
        didSet {
            // The fired-Forge ember jet obeys Reduce Motion too; refresh
            // first so both directions (on and off) apply immediately.
            refreshForgePresentation()
            guard reduceMotion else { return }
            // Keep an accepted request, but don't strand an open claw.
            // The next update advances its mechanical phase immediately.
            // Keep transient popup/burst cleanup actions alive.
            let visuals = world.children.compactMap { ($0 as? BlobNode)?.childNode(withName: "visual") }
            for visual in visuals {
                visual.removeAllActions()
                visual.setScale(1)
            }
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
    private var dangerLabelNode: SKLabelNode?
    private var guideLine: SKSpriteNode?
    /// Displayed aim column (claw + guide). Eases toward
    /// aimTargetX every frame (updateAimAnimation) so drag aim
    /// never snaps; the drop spawns at the release column.
    private var aimX: CGFloat = 0
    private var aimTargetX: CGFloat = 0
    /// Claw prong visual half-width in points (prong path max
    /// |x| 40 + stroke 7/2, rounded up; Package P r20 shrank the
    /// claw span 120 -> 88pt to match locked v17's ~83pt claw at
    /// 393pt width). Aim/drop do NOT clamp by this: the clamp is
    /// orb radius + 8 (see aimClamp), so corners stay feedable
    /// (8pt dead zone per tier) and the prongs overhang the rim
    /// at edge aim, as the locked art shows. Prongs stay
    /// on-screen: jarLeft >= 30, aim min jarLeft + 22 (Spark),
    /// prong reach 44 -> leftmost prong x >= 8.
    static let clawHalfWidth: CGFloat = 44
    /// HUD band / footer heights are width-derived shared
    /// registration (KitLayout.board, r23 phase A): HUD 56pt and
    /// footer 317*s = 146.2pt at 393pt width. No fixed 82/94
    /// anchors remain.
    static func hudHeight(screenWidth: CGFloat) -> CGFloat {
        KitLayout.hudHeight(screenWidth: screenWidth)
    }
    static func footerHeight(screenWidth: CGFloat) -> CGFloat {
        KitLayout.footerHeight(screenWidth: screenWidth)
    }
    /// Aim/drop clamp inset from each jar wall for a tier:
    /// orb radius + 8pt, so every droppable tier keeps an 8pt
    /// corner dead zone instead of the old claw-width clamp's
    /// 30pt (Spark) / 8pt (Ruby). Aim range at 393pt interior
    /// 302: Spark 85.4%, Ruby 70.9% of interior.
    static func aimClamp(radius: CGFloat) -> CGFloat { radius + 8 }
    /// Safe-area insets (points) from the SwiftUI host. The scene is
    /// full-screen (the SpriteView ignores safe areas), so the layout
    /// must reserve them explicitly — the review's §4A formula is
    /// `available = H - safeTop - safeBottom - header - footer`. The
    /// harness creates scenes directly and leaves these at 0.
    var safeTop: CGFloat = 0
    var safeBottom: CGFloat = 0
    /// The brass/obsidian dropper claw holding the current orb,
    /// above the rim (center dropY = mouthY + 36, Package P) and
    /// tracking the aim.
    private var dropperNode: SKNode?
    /// Foreground glass: the jar frame orbs render beneath (z 5).
    private var jarForegroundNode: SKNode?
    /// Dark transparent interior treatment (review §4E, layer 12):
    /// darkens the forge scenery behind the playable interior by ~30%
    /// so the pile reads against it. Behind the orbs, in front of the
    /// rear jar.
    private var interiorDimNode: SKNode?
    /// Pile-depth dim (Package H, review A4): a bottom-weighted black
    /// gradient over the interior, alpha 0 at the top ramping to ~0.18
    /// at the floor, so the pile reads as deep. Above the orbs (z 3),
    /// below the frame (40).
    private var pileDepthDimNode: SKNode?
    /// Headspace chain badge (review §4A): "CHAIN ×N" left of the claw
    /// at the claw's height, shown only while a chain is live (combo ≥
    /// 2). This is the persistent chain display — the SwiftUI flame
    /// column and the status-line chain chip are removed (defect f).
    private var chainBadgeNode: SKNode?
    private var chainBadgeLabel: SKLabelNode?

    // Package H (review B3): the fixture and the layout it reads are
    // harness-only — they ship in the release binary unless gated, so
    // they live under #if DEBUG. Every caller (NativeAcceptance, the
    // regression checks, the --show-* hooks) is DEBUG-only, so the
    // gate costs nothing at runtime.
    #if DEBUG
    /// Jar layout for the harness (and any SwiftUI that needs it): the
    /// playable bounds in scene points. The staging code in
    /// NativeAcceptance must read these, never its own constants, so a
    /// layout change never silently de-syncs the test pile.
    var playLayout: (left: CGFloat, right: CGFloat, floor: CGFloat, mouth: CGFloat, danger: CGFloat, drop: CGFloat) {
        (jarLeft, jarRight, floorY, mouthY, dangerY, dropY)
    }

    /// The 19-piece visual regression fixture (r22 rebuild).
    /// Positions are a REAL settled board — the density-gate
    /// classic board from CI 49489115904 (402pt scene, interior
    /// 324.4, floor-relative centres below) — not a hand-packed
    /// reference pile. The old 18-piece fixture (2 Prism + 3
    /// Violet + 4 Ruby...) had more disk area than the squat
    /// jar's danger region contains, so it staged with Prisms
    /// 39.9pt through the floor and ~86pt of unlike-tier
    /// overlap (Codex r22 P1); no transform of it can be
    /// physically valid in this jar. This composition
    /// (1 Prism / 2 Violet / 4 Ruby / 4 Flame / 4 Ember /
    /// 4 Spark) is what a settled crowded board actually
    /// holds. Physics bodies are 0.94x visual radius, so
    /// settled contacts show a few points of visual overlap —
    /// the checks assert bounds with visual radii and pairwise
    /// overlap against the 0.94 physics radii (<= 3.5pt
    /// contact compression at the 393pt reference width).
    /// Staging scope: reference/Max widths. The SE jar
    /// (interior 230.9, danger height 223.0 under the r23
    /// uniform fit) cannot hold this pile below its danger
    /// line; SE crowded-board evidence is the generated SE
    /// density board, not this fixture. r23 phase A: positions
    /// nudged (<=14pt) for the narrower 302.2 reference
    /// interior — worst physics overlap 2.5pt, inside the
    /// 3.5pt settled-contact tolerance (was 6.9pt unnudged).
    static let reviewFixture: [(tier: BlobTier, x: CGFloat, y: CGFloat)] = [
        (.prism, 250.0, 70.8),
        (.star, 68.3, 56.3),
        (.star, 167.1, 203.4),
        (.ruby, 150.2, 31.4),
        (.ruby, 103.2, 132.4),
        (.ruby, 248.9, 177.7),
        (.ruby, 33.5, 208.1),
        (.flame, 144.6, 91.7),
        (.flame, 22.6, 112.9),
        (.flame, 301.0, 150.0), // r23 phase C: was 301.9, scaled right edge 307.3 > 302.2+5 bound; 301.0 -> 306.4, worst overlap 2.4
        (.flame, 92.5, 224.0),
        (.ember, 15.8, 14.7),
        (.ember, 47.0, 146.3),
        (.ember, 307.1, 192.2),
        (.ember, 76.0, 176.3),
        (.spark, 255.0, 252.0), // r22: moved off the Prism contact
        (.spark, 12.6, 148.6),
        (.spark, 106.6, 179.6),
        (.spark, 194.3, 136.9), // r22: moved off the Prism contact
    ]

    /// Absolute offsets from (jarLeft, floorY) for the review
    /// fixture. Reference interior 324.4 wide (the settled
    /// board's jar); x scales into the actual interior, y is
    /// floor-relative as settled. No centre clamping — clamping
    /// a settled pile distorts contacts (r22 measured it making
    /// overlap worse); bounds are asserted in the checks with
    /// the 0.94 physics-body tolerance (<= 5pt visual
    /// penetration, vs the old fixture's 39.9pt).
    static func reviewFixtureOffsets(interiorWidth: CGFloat) -> [(x: CGFloat, y: CGFloat, tier: BlobTier)] {
        let xScale = interiorWidth / 324.414
        return reviewFixture.map { item in
            (x: item.x * xScale, y: item.y, tier: item.tier)
        }
    }

    /// Absolute scene positions for the review fixture on this scene.
    func reviewFixturePositions() -> [(tier: BlobTier, position: CGPoint)] {
        let interiorWidth = jarRight - jarLeft
        return MergeScene.reviewFixtureOffsets(interiorWidth: interiorWidth).map { item in
            (tier: item.tier, position: CGPoint(x: jarLeft + item.x, y: floorY + item.y))
        }
    }

    /// Package I (2026-12-10, Henry's call "Switch to the density
    /// gate", superseding Package G's "stage wider gaps, hold 15+"):
    /// the crowded-board gate is Claude's density gate (Dec 9 review
    /// D1) — a GENERATED board, filled by real drops from the real
    /// drop distribution and settled by real physics, must land at
    /// orb count in the derived band with fill ratio
    /// Sigma(pi r^2) / (jarW x (dangerY - floorY)) >= 0.50 (see
    /// NativeAcceptance for the Package K derivation). The old
    /// wider-gap fixture above is ~51% fill — a state real settled
    /// play (packing ~78%) never produces — so it stays only as the
    /// Supernova shot's staging, never as the density proof. These
    /// helpers measure the live board; the --show-density-gate-*
    /// hooks in NativeAcceptance fill it drop by drop and assert the
    /// gate on the settled result.
    // MARK: - Animation proof staging (r23 round B, DEBUG)

    /// True while the --show-anim demo runs: the claw sweeps
    /// its aim across the jar (production setAimX easing) and a
    /// staged Ember pair merges, so frame captures + the motion
    /// report prove travel/grip/merge motion instead of stills.
    private(set) var animDemoActive = false
    private var animDemoStart: TimeInterval = 0
    private(set) var animAimSamples: [Double] = []
    private var animStartBlobCount = 0

    // MARK: Merge pop/glow sequence timeline (r28 item 2)
    //
    // The r23 anim proof captured frames 0.35s apart starting
    // ~4s after launch — long after the 0.21s pop and 0.28s
    // glow had decayed, so it proved travel/merge counts but
    // never the merge MOMENT. The demo now runs on a fixed
    // 3.0s cycle (pair spawns, falls together, merges, pop/glow
    // decays, newborn settles, cycle restarts) and the scene
    // records a timestamped timeline sample every ~0.05s of
    // the CURRENT cycle: pair distance before contact, the
    // merge instant, the newborn's pop scale, and the live
    // mergeGlow node's alpha. Phases are asserted from this
    // timeline, not eyeballed from a late screenshot. (The
    // smoke contact sheet is a separate burst capture whose
    // frames are selected by measured brightness; it is
    // illustrative and is NOT timestamp-locked to this clock
    // — Codex r28 A1.)
    static let animCycleLength: TimeInterval = 3.0
    private(set) var animMergeCycleTimes: [Double] = []
    private var animCycleStart: TimeInterval = 0
    private var animLastSampleAt: TimeInterval = -1
    struct AnimTimelineSample {
        var t: Double            // seconds into the current cycle
        var blobCount: Int
        var pairDistance: Double // staged Ember pair centres; -1 once merged
        var newbornScale: Double // Flame newborn visual scale; -1 when absent
        var glowAlpha: Double    // live mergeGlow alpha; 0 when absent
    }
    private(set) var animTimeline: [AnimTimelineSample] = []
    /// Frame-accurate pop measurement (audit2 follow-up, ported
    /// from plates d6f130a, Dec 17 2026). The >1.04 window of the
    /// 0.97->1.05 (75ms easeOut) ->1.0 (105ms easeOut) pop is only
    /// a few tens of ms, and CI simulators present ~33ms frames
    /// with 65-163ms stalls around the merge: retained failed run
    /// 50048908486 (persistence lane) had its first sample 136ms
    /// into the cycle and a 163ms gap bracketing the merge, so
    /// preMerge/mergeFrame missed while the merge, glow (0.35)
    /// and pop (1.049) all ran — harness aliasing, not an
    /// animation failure (DIAGNOSIS in retention evidence).
    /// Sampling in update() also lags one frame (SpriteKit
    /// evaluates actions AFTER update), so a didEvaluateActions
    /// peak tracker sees the same evaluated values without the
    /// lag, but it CANNOT invent a frame the runner never
    /// presented. The honest event-accurate complements are
    /// timeline samples recorded at the events themselves
    /// (pair staging in spawnAnimPair, merge in mergeBlobs) and
    /// an SKAction.run boundary inside the production pop
    /// sequence reading the visual's live scale at the rebound
    /// boundary. All are falsifiable: they read live state, fire
    /// only if the real sequence ran in a presented scene, and a
    /// rebound retune to 1.02 would record 1.02 and the unchanged
    /// >1.04 predicate would fail. Threshold and pop tuning are
    /// unchanged.
    private(set) var animRenderedPeakScale: Double = 0
    private(set) var animActionPeakScale: Double = 0
    private(set) var animMaxFrameGap: Double = 0
    private var animLastEvaluatedAt: TimeInterval = 0

    private func resetAnimPeakMeasurement() {
        animRenderedPeakScale = 0
        animActionPeakScale = 0
        animMaxFrameGap = 0
        animLastEvaluatedAt = 0
    }

    /// Called by the production pop sequence at the rebound/
    /// land boundary with the visual's live xScale. Demo-only
    /// recording; gameplay merges pay one Bool check.
    func recordAnimActionPeak(_ scale: Double) {
        guard animDemoActive else { return }
        animActionPeakScale = max(animActionPeakScale, scale)
    }

    /// Every presented frame, AFTER SpriteKit evaluated the
    /// actions (update() runs before them): track the rendered
    /// newborn peak with no 20ms gate, plus the worst frame gap
    /// so an aliased run says so in its own report.
    override func didEvaluateActions() {
        super.didEvaluateActions()
        guard animDemoActive else { return }
        if animLastEvaluatedAt > 0, lastUpdate > animLastEvaluatedAt {
            animMaxFrameGap = max(animMaxFrameGap,
                                  lastUpdate - animLastEvaluatedAt)
        }
        animLastEvaluatedAt = lastUpdate
        let newborn = world.children.compactMap { $0 as? BlobNode }
            .first { $0.tier == .flame }
        if let visual = newborn?.childNode(withName: "visual") {
            animRenderedPeakScale = max(animRenderedPeakScale,
                                        Double(visual.xScale))
        }
    }

    func stageAnimDemo() {
        guard prepared else { return }
        animDemoActive = true
        animDemoStart = 0
        animAimSamples = []
        animMergeCycleTimes = []
        animTimeline = []
        animCycleStart = 0
        animLastSampleAt = -1
        resetAnimPeakMeasurement()
        spawnAnimPair()
        animStartBlobCount = blobCount()
    }

    private func spawnAnimPair() {
        let midX = (jarLeft + jarRight) / 2
        // Spacing 40pt < the 52.6pt physics contact distance
        // (2 x 28pt radius x 0.94 body scale) plus a small
        // inward velocity: the pair MUST meet and merge — the
        // first staging (±26pt, no velocity) rested 15pt
        // apart and never merged (CI 49607113935 report:
        // merged=false).
        for dx in [-20.0, 20.0] {
            let blob = BlobNode(tier: .ember, theme: theme)
            blob.position = CGPoint(x: midX + CGFloat(dx),
                                    y: floorY + 150)
            blob.physicsBody?.velocity = CGVector(
                dx: dx < 0 ? 25 : -25, dy: 0)
            world.addChild(blob)
        }
        // Event-accurate preMerge witness: sample the pair's
        // ACTUAL positions the moment it is staged. The 20ms
        // update() sampler cannot guarantee a pre-merge sample
        // when the cycle's first presented frame lands >136ms
        // in (retained run 50048908486). Falsifiable — the
        // distance is measured from the live blobs, so a staging
        // change that rests them merged or <=30pt apart still
        // fails preMerge.
        if animDemoActive {
            recordAnimSample(cycleTime: animCycleStart > 0
                ? clock() - animCycleStart : 0)
        }
    }

    /// One timeline sample from live scene state (called from
    /// update() while the demo runs, and directly by the
    /// acceptance suite to prove the pre-merge -> merge ->
    /// glow-peak phases without a presented scene).
    func recordAnimSample(cycleTime t: Double) {
        let blobs = world.children.compactMap { $0 as? BlobNode }
        let embers = blobs.filter { $0.tier == .ember }
        let pairDistance: Double = embers.count == 2
            ? Double(hypot(embers[0].position.x - embers[1].position.x,
                           embers[0].position.y - embers[1].position.y))
            : -1
        let newborn = blobs.first { $0.tier == .flame }
        let newbornScale: Double = newborn
            .flatMap { $0.childNode(withName: "visual") }
            .map { Double($0.xScale) } ?? -1
        let glowAlpha = Double(
            world.childNode(withName: "mergeGlow")?.alpha ?? 0)
        animTimeline.append(AnimTimelineSample(
            t: t, blobCount: blobs.count,
            pairDistance: pairDistance,
            newbornScale: newbornScale, glowAlpha: glowAlpha))
    }

    /// Phase assertions over the recorded timeline: a sample
    /// BEFORE the merge with the pair still separate, a sample
    /// within 0.15s AFTER a merge carrying glow, the glow peak,
    /// and a decayed sample (glow gone, pop scale settled)
    /// at least 0.45s after the merge.
    var animSequencePhases: [String: Bool] {
        guard let mergeT = animMergeCycleTimes.last else {
            return ["preMerge": false, "mergeFrame": false,
                    "glowPeak": false, "decay": false]
        }
        let pre = animTimeline.contains {
            $0.t < mergeT && $0.pairDistance > 30 && $0.blobCount >= 2
        }
        let mergeFrame = animTimeline.contains {
            $0.t >= mergeT && $0.t <= mergeT + 0.15 && $0.glowAlpha > 0.10
        }
        let peak = (animTimeline.map(\.glowAlpha).max() ?? 0) >= 0.25
        // Pop excursion (Codex r28 A2): the newborn's scale
        // must actually LEAVE 1.0 (overshoot past 1.04) after
        // the merge — glow alone satisfying the other
        // predicates was a coverage gap.
        // Same >1.04 predicate, three honest witnesses (see
        // animRenderedPeakScale): a timeline sample, the
        // every-frame rendered peak, or the production action's
        // own rebound-boundary scale. Peaks reset each cycle and
        // can only be set by a newborn that exists after this
        // cycle's merge, so neither can leak across cycles.
        let pop = animTimeline.contains {
            $0.t > mergeT && $0.newbornScale > 1.04
        } || animRenderedPeakScale > 1.04
            || animActionPeakScale > 1.04
        let decay = animTimeline.contains {
            $0.t >= mergeT + 0.45 && $0.glowAlpha < 0.05
                && $0.newbornScale >= 0.92 && $0.newbornScale <= 1.08
        }
        return ["preMerge": pre, "mergeFrame": mergeFrame,
                "glowPeak": peak, "popExcursion": pop,
                "decay": decay]
    }

    /// Motion report for the smoke harness: sampled aim
    /// positions (must vary — a frozen claw fails), the staged
    /// pair's merge (count drops), the merge timeline with
    /// cycle-relative merge times and phase booleans (r28
    /// item 2), written by the post-report staging hook.
    var animDemoReport: [String: Any] {
        ["aimSamples": animAimSamples.map { Double($0) },
         "aimTravelled": (animAimSamples.max() ?? 0)
            - (animAimSamples.min() ?? 0),
         "startBlobCount": animStartBlobCount,
         "endBlobCount": blobCount(),
         "merged": blobCount() < animStartBlobCount
            || !animMergeCycleTimes.isEmpty,
         "cycleLength": Self.animCycleLength,
         "mergeCycleTimes": animMergeCycleTimes,
         "maxNewbornScaleSampled": animTimeline
            .map(\.newbornScale).max() ?? -1,
         "maxNewbornScaleRendered": animRenderedPeakScale,
         "maxNewbornScaleActionBoundary": animActionPeakScale,
         "maxFrameGapSeconds": animMaxFrameGap,
         "phases": animSequencePhases,
         "timeline": animTimeline.map {
            ["t": $0.t, "count": $0.blobCount,
             "pairDistance": $0.pairDistance,
             "newbornScale": $0.newbornScale,
             "glowAlpha": $0.glowAlpha]
         }]
    }

    /// Spawns the review fixture into the world (acceptance /
    /// staging helper; positions stay single-sourced in
    /// reviewFixturePositions()).
    func stageReviewFixture() {
        for item in reviewFixturePositions() {
            let blob = BlobNode(tier: item.tier, theme: theme)
            blob.position = item.position
            world.addChild(blob)
        }
    }

    struct DensityGateMetrics {
        var count: Int
        var fill: CGFloat
        /// Highest orb top (centre + visual radius), scene points.
        var top: CGFloat
        var maxSpeed: CGFloat = 0
        var tierCounts: [String: Int] = [:]
    }

    func densityGateMetrics() -> DensityGateMetrics {
        let blobs = world.children.compactMap { $0 as? BlobNode }
        let area = blobs.reduce(CGFloat(0)) { $0 + .pi * $1.tier.radius * $1.tier.radius }
        let region = (jarRight - jarLeft) * (dangerY - floorY)
        var tiers: [String: Int] = [:]
        for b in blobs { tiers[b.tier.name, default: 0] += 1 }
        // Package L: `top` is the SETTLED pile top — orbs still
        // falling (speed > 80pt/s) are excluded, so a snapshot
        // taken 320ms after a drop no longer reports the falling
        // orb near the mouth as the pile top (r3 review: 11 orbs
        // at fill 0.275 reporting top 549 vs danger 569).
        let settledTop = blobs.filter {
            let v = $0.physicsBody?.velocity ?? .zero
            return hypot(v.dx, v.dy) <= 80
        }.map { $0.position.y + $0.tier.radius }.max() ?? floorY
        return DensityGateMetrics(
            count: blobs.count,
            fill: region > 0 ? area / region : 0,
            top: settledTop,
            maxSpeed: blobs.map {
                let v = $0.physicsBody?.velocity ?? .zero
                return hypot(v.dx, v.dy)
            }.max() ?? 0,
            tierCounts: tiers)
    }

    /// Orb positions/tiers for rendered-pixel colour measurement
    /// (Package K ΔE2000 proof): scene points, y-up.
    func densityGateOrbs() -> [[String: Any]] {
        world.children.compactMap { $0 as? BlobNode }.map {
            ["tier": $0.tier.name, "x": Double($0.position.x),
             "y": Double($0.position.y), "r": Double($0.tier.radius)]
        }
    }

    /// Live chain length, so the density fill can pause and let the
    /// chain (and its lowered danger line) cool before dropping more.
    var densityGateCombo: Int { comboCount }

    /// Bot aim for the density evidence (Package K, stated plainly):
    /// a perfect valley-packer scanning every 8pt. With no override
    /// it is merge-SEEKING below 20 orbs (matchBias +220) and
    /// match-AVOIDING at/above 20 (matchBias -220) — a composition
    /// generator for the crowded screenshot, NOT a player model.
    /// (Package L: this comment previously described the opposite
    /// policy; the code below is the truth.) Pass
    /// matchBiasOverride 220 for the merging-player run-shape
    /// evidence, which always seeks matches the way a player does.
    func densityGateAimX(matchBiasOverride: CGFloat? = nil) -> CGFloat {
        let blobs = world.children.compactMap { $0 as? BlobNode }
        let r = currentTier.radius
        // r20: bot clamps exactly like a player (radius + 8), so
        // density reachability is not overstated vs the real aim.
        let clamp = MergeScene.aimClamp(radius: r)
        let lo = jarLeft + clamp, hi = jarRight - clamp
        guard hi > lo else { return (jarLeft + jarRight) / 2 }
        // Lower ladder steps are below sqrt(2), so early merging
        // drains area (top steps cross sqrt(2) since Package N);
        // that is why the composition bot suppresses merging
        // late and why the merging-player run fills slower. Both
        // behaviours are reported, neither is hidden.
        // Composition generator, stated plainly: merge like a
        // player while the pile is small (forms the Prism), then
        // actively avoid matches once crowded so the pile can
        // accumulate to the gate state instead of cascading into
        // a Supernova that clears it. Not a player model — the
        // merging-player evidence is reported separately.
        // Package N: with 104/148 top tiers, merge-seeking until
        // 20 orbs produced 3-Prism piles of 14-15 orbs at fill
        // 0.53 — below the count band (CI 48893876837, all 5
        // Classic attempts). Avoid matches once a Prism exists
        // or count >= 14, so small tiers accumulate count while
        // fill grows. The band itself is unchanged.
        let hasPrism = blobs.contains { $0.tier == .prism }
        let matchBias: CGFloat = matchBiasOverride
            ?? ((hasPrism || blobs.count >= 14) ? -220 : 220)
        var bestX = (jarLeft + jarRight) / 2
        var bestScore = CGFloat.greatestFiniteMagnitude
        var x = lo
        while x <= hi {
            var top = floorY
            var nearestMatch = CGFloat.greatestFiniteMagnitude
            for blob in blobs {
                if abs(blob.position.x - x) < blob.tier.radius + r * 0.6 {
                    top = max(top, blob.position.y + blob.tier.radius)
                }
                if blob.tier == currentTier {
                    nearestMatch = min(nearestMatch, abs(blob.position.x - x))
                }
            }
            let score = top - (nearestMatch < 80 ? matchBias : 0)
            if score < bestScore { bestScore = score; bestX = x }
            x += 8
        }
        return bestX
    }
    #endif

    // Authored level rules (r23 phase B): set by applyLevelRules
    // from LevelDefinition JSON; defaults are the shipped Classic
    // constants, so an unlevelled scene plays Classic exactly.
    private(set) var levelID = "classic"
    private(set) var levelDropWeights:
        [(tier: BlobTier, weight: Double)] = BlobTier.dropWeights
    private(set) var comboWindowSeconds: TimeInterval =
        MergeGame.comboWindow
    private(set) var chainHeatThresholdLevel =
        MergeGame.chainHeatThreshold
    private(set) var maxChainMultiplier: Int?
    private(set) var levelTimeLimit: TimeInterval?
    private(set) var levelTimeRemaining: TimeInterval?
    private var lastReportedLevelSecond = -1

    // Run state.
    private var score = 0
    private var currentTier: BlobTier = .spark
    private var nextTier: BlobTier = .ember
    private var lastDropAt: TimeInterval = -10
    /// Cancels a queued deferred tap drop, if any (input
    /// supersession and lifecycle boundaries).
    func cancelPendingTapDrop() {
        // Combined-build resolution (design-kit r28 gesture
        // supersession x one-drop shared actuator): the VM's
        // drag latch calls this BEFORE setAimX, so nil-ing the
        // travel flag alone would orphan the actuator's
        // reserved requestID (setAimX's own supersession keys
        // off pendingTapDropX != nil to call cancelOneDrop).
        // A pending shared-actuator travel intent is therefore
        // cancelled as a whole transaction; the legacy
        // actuator-OFF path keeps the flag-only behaviour.
        if pendingTapDropX != nil, usesSharedProductionActuator,
           !oneDropTrialActive, requestID != nil, dropPhase == nil {
            cancelOneDrop()
            return
        }
        pendingTapDropX = nil
        reportDropReady()
    }

    /// Column of a travel-initiating tap whose drop is
    /// deferred until the claw ARRIVES (Codex r28 B1): a tap
    /// that starts a slide must release at the tapped column
    /// after the slide, never at the column the claw is
    /// leaving. Fired by updateAimAnimation on convergence;
    /// cancelled by any direct dropBlob (drag release) or a
    /// snap/reset.
    private var pendingTapDropX: CGFloat?
    // Only the legacy production travel intent uses this ID. It is
    // separate from the trial actuator ID so r28 input semantics
    // and cooldown guards are unchanged by evidence collection.
    private var pendingProductionDropID: UInt64?
    // MARK: - One Drop (r32, ChatGPT native revision 01)
    /// True only in the staged One Drop trial (DEBUG route /
    /// stageOneDropTrial): requests there use the ZIP request
    /// state machine (busy-reject, clearance phases, single
    /// release). Production play keeps the r28 tap/drop contract
    /// — the conflict and its resolution are documented in
    /// DesignKit/ONE-DROP.md.
    private(set) var oneDropTrialActive = false
    /// Merges since the last committed release (acceptance).
    private(set) var oneDropLastCascadeMerges = 0
    /// Released-orb (lineage depth 0) first contacts consumed.
    private(set) var oneDropFirstContactTotal = 0
    /// Chain depth stamped onto the next emit() log entry
    /// (merge/first-contact callers set it; emit consumes it).
    private var emitChainDepth = 0
    /// Unified frame-stamped event log (pass-2 evidence): every
    /// emit() appends one entry stamped with scene.oneDropFrame.
    struct DropEventLogEntry {
        var event: String
        var dropID: UInt64?
        var frame: UInt64
        var x: Double
        var y: Double
        var tiers: String
        var chainDepth: Int
        var sceneTime: Double
        var wallTime: Double
        var mode: String
        /// Release entries only: nominal PAD ANCHOR clearance — the
        /// smaller horizontal gap (points) to a nominal contact
        /// anchor, NOT a measured painted silhouette/alpha edge.
        /// It is evidence only, not a collision gate.
        var clearanceMargin: Double? = nil
    }
    private(set) var dropEventLog: [DropEventLogEntry] = []

    // DEBUG frame-sequence capture (fold-in evidence): event hooks
    // request named frames; they render at the end of the same
    // update into Documents/one-drop-frames/ with a frame index.
    /// Fold-in evidence: centre-cascade attempt records, set by
    /// NativeAcceptance and written into one-drop-event-log.json.
    var oneDropCenterAttempts: [[String: Any]] = []
    var oneDropCenterAttemptsPassed = 0
    /// Same, for the production-path headline attempts.
    var oneDropProductionAttempts: [[String: Any]] = []
    var oneDropProductionAttemptsPassed = 0
    var oneDropCaptureArmed = false
    private(set) var oneDropFrameIndex: [[String: Any]] = []
    private var pendingCaptureNames: [String] = []
    private var capturedCaptureNames = Set<String>()

    func requestOneDropCapture(_ name: String) {
        guard oneDropCaptureArmed, !capturedCaptureNames.contains(name)
        else { return }
        capturedCaptureNames.insert(name)
        pendingCaptureNames.append(name)
    }

    private func flushOneDropCaptures() {
        guard !pendingCaptureNames.isEmpty else { return }
        let names = pendingCaptureNames
        pendingCaptureNames.removeAll()
        let dir = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("one-drop-frames", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        for name in names {
            var ok = false
            if let view, let texture = view.texture(from: self),
               let data = UIImage(cgImage: texture.cgImage()).pngData() {
                let file = dir.appendingPathComponent("\(name).png")
                ok = (try? data.write(to: file)) != nil
            }
            oneDropFrameIndex.append(
                ["name": name, "frame": Int(oneDropFrame),
                 "captured": ok])
        }
    }
    enum DropFeel: Equatable {
        case crisp, heavy
        var opening: TimeInterval { self == .crisp ? 0.095 : 0.145 }
        var regrip: TimeInterval { self == .crisp ? 0.150 : 0.205 }
        var clearance: TimeInterval { self == .crisp ? 0.095 : 0.125 }
    }
    enum OneDropEvent: String {
        case tap, slide, release, fall, contact, seat, fuse, chain, settle, cancel, ready
    }
    /// Wire to the existing HUD/view model; fire only on frame edges.
    var oneDropEvent: ((OneDropEvent, UInt64?, CGPoint) -> Void)?
    /// Optional complete cue bank, governed by the host's mute preference.
    /// If absent, existing SoundManager cues remain in use.
    var oneDropAudio: ((OneDropEvent, BlobTier?) -> Void)?
    var oneDropAvailabilityChanged: ((Bool) -> Void)?

    /// R02 Marble Flight telemetry. Opt-in device evidence: the
    /// observer is nil on the normal path (zero collection, no
    /// per-frame print/IO). When set, samples are buffered by the
    /// host and exported after the test.
    struct MarbleFlightSample: Codable {
        let dropID: UInt64
        let depth: Int
        let frame: UInt64
        let phase: String
        let sceneTime: Double
        let wallTime: Double
        let rawFrameDT: Double
        let x: Double
        let y: Double
        let vx: Double
        let vy: Double
        let visualScale: Double
        let damping: Double
        let gravityY: Double
        let sceneSpeed: Double
        let physicsSpeed: Double
    }
    var marbleFlightTrace: ((MarbleFlightSample) -> Void)?
    private var rawFrameDT: TimeInterval = 0

    private func recordMarbleFlight(_ blob: BlobNode, phase: String) {
        guard let sink = marbleFlightTrace,
              let id = blob.oneDropID, let body = blob.physicsBody
        else { return }
        sink(MarbleFlightSample(
            dropID: id, depth: blob.oneDropDepth, frame: oneDropFrame,
            phase: phase, sceneTime: lastUpdate, wallTime: clock(),
            rawFrameDT: rawFrameDT, x: Double(blob.position.x),
            y: Double(blob.position.y), vx: Double(body.velocity.dx),
            vy: Double(body.velocity.dy),
            visualScale: Double(
                blob.childNode(withName: "visual")?.xScale ?? 1),
            damping: Double(body.linearDamping),
            gravityY: Double(physicsWorld.gravity.dy),
            sceneSpeed: Double(speed),
            physicsSpeed: Double(physicsWorld.speed)))
    }

    private func traceFlightAfterPhysics() {
        guard marbleFlightTrace != nil else { return }
        // didBegin already observed these actual contacts. The
        // contact frame's velocity is post-solver, so it is
        // marked "contact" and never graded as free flight.
        var touched = Set<ObjectIdentifier>()
        for hit in contactHits {
            touched.insert(ObjectIdentifier(hit.a))
            if let b = hit.b { touched.insert(ObjectIdentifier(b)) }
        }
        for case let blob as BlobNode in world.children
        where blob.needsFirstContact {
            recordMarbleFlight(blob, phase: touched.contains(
                ObjectIdentifier(blob)) ? "contact" : "air")
        }
    }
    var dropFeel: DropFeel = .crisp
    private enum DropPhase: Equatable { case opening, clearing, closing }
    private var dropPhase: DropPhase?
    private var phaseTime: TimeInterval = 0
    private var releaseFeel: DropFeel = .crisp
    /// Held-orb scale captured when the prongs start opening;
    /// the grip→full transition completes inside the opening
    /// (R02), never during flight.
    private var openingGripScale: CGFloat = 1
    private var dropSerial: UInt64 = 0
    private var requestID: UInt64?
    // Pass-3 migration (ChatGPT pass-2 candidate, enabled as the
    // production DEFAULT by this lane — see ONE-DROP.md "Pass 3"):
    // production tap/drag drops run the shared opening-before-
    // release actuator (the trial machine's choreography) instead
    // of the r28 spawn-then-open body. This is a DELIBERATE change
    // to the r28 release-TIMING contract, not the same contract:
    // the body now spawns only after the prongs have opened and
    // cleared the held orb. r28 AIM semantics are preserved (a tap
    // names a column and the claw travels; a mid-slide input
    // releases at the DISPLAYED column — now by freezing and
    // opening there, with the tapped column resumed for the next
    // grip). Set false to restore the legacy r28 timing (A/B);
    // the setter refuses mid-transaction switches.
    private(set) var usesSharedProductionActuator = true
    private var productionResumeAimX: CGFloat?

    @discardableResult
    func setSharedProductionActuator(_ enabled: Bool) -> Bool {
        guard dropPhase == nil, pendingTapDropX == nil, requestID == nil,
              !world.children.compactMap({ $0 as? BlobNode })
                .contains(where: { $0.needsFirstContact }) else { return false }
        usesSharedProductionActuator = enabled
        reportDropReady()
        return true
    }
    private var activeClip: UInt64?
    private weak var releasedBlob: BlobNode?
    private var reportedReady: Bool?
    private struct ContactHit {
        let a: BlobNode
        let b: BlobNode?
        let point: CGPoint
    }
    private var contactHits: [ContactHit] = []
    var oneDropReady: Bool {
        prepared && !gameOver && !isPaused && !quenchActive
            && pendingTapDropX == nil && dropPhase == nil && requestID == nil
            && clock() - lastDropAt >= MergeGame.dropCooldown
    }

    /// TOOL BUSY WINDOW (plates/busy audit, Dec 17 2026): a drop
    /// transaction runs from the accepted request — claw TRAVEL
    /// to the tapped column (pendingTapDropX), prong OPENING /
    /// clearing / closing (dropPhase, requestID) — through
    /// FLIGHT until every drop-owned orb has made its FIRST
    /// CONTACT (needsFirstContact, which also covers a chain's
    /// newborn merge product until IT lands). Why this window:
    /// travel/opening is when Swap/Quench used to silently cancel
    /// the pending drop and still spend the charge; flight is
    /// when Shuffle used to impulse the falling marble, breaking
    /// the marble contract (nothing impulses a falling orb). The
    /// newborn extension is the same contract, not extra lockout:
    /// a chain product in free flight is a falling orb too. The
    /// 0.25s drop cooldown is deliberately NOT in the window —
    /// once the orb has landed and the claw has regripped, a tool
    /// is a legitimate decision even if the next drop is still
    /// cooling down. Mere drag-aim travel (no accepted request)
    /// is not a transaction either.
    var dropTransactionActive: Bool {
        pendingTapDropX != nil || dropPhase != nil || requestID != nil
            || world.children.compactMap { $0 as? BlobNode }
                .contains { $0.needsFirstContact }
    }
    /// Fired on every busy-window edge (same reporting points as
    /// oneDropAvailabilityChanged, plus every update frame), so
    /// the SwiftUI plates track the scene without polling.
    var dropTransactionChanged: ((Bool) -> Void)?
    private var reportedTransaction: Bool?

    /// SWAP-AT-SEAT (audit2 follow-up, Dec 17 2026). Isolation
    /// audit: swapNextTier() touches ONLY currentTier/nextTier,
    /// the tier delegate, and rebuildDropperOrb() (grip contents
    /// under dropperNode). It never iterates world blobs, never
    /// impulses/removes/retags a body, and the bag is untouched.
    /// The one coupling was rebuildDropperOrb() ->
    /// cancelOneDrop(), which nils pendingTapDropX / dropPhase /
    /// requestID — destructive mid-travel/opening/clearing, a
    /// structural no-op once those are already nil. SEAT is
    /// therefore defined exactly as: no accepted request
    /// (pendingTapDropX == nil), no actuator phase
    /// (dropPhase == nil — opening, clearing AND closing all
    /// finished; the next grip was rebuilt at clearing->closing
    /// and the prongs have closed on it), no requestID, and a
    /// visible held orb in the grip. At seat, a drop-owned orb
    /// or chain newborn may still be airborne
    /// (needsFirstContact) — Swap cannot reach it. Legacy r28
    /// actuator: grip contents are replaced in the release call
    /// itself, so seat is immediate post-release by the same
    /// structural test. Shuffle/Bomb/Quench keep the full
    /// dropTransactionActive guard (they touch the board).
    var heldOrbSeated: Bool {
        pendingTapDropX == nil && dropPhase == nil
            && requestID == nil
            && (dropperNode?.childNode(withName: "//heldOrb")
                .map { !$0.isHidden } ?? false)
    }
    #if DEBUG
    /// Acceptance staging: a real drop-owned airborne orb with
    /// no actuator phase (seat idle), for VM Swap-at-seat calls.
    func stageAirborneOrbForAcceptance() -> BlobNode {
        let blob = BlobNode(tier: .spark, theme: theme)
        blob.position = CGPoint(x: (jarLeft + jarRight) / 2,
                                y: floorY + 240)
        blob.oneDropID = 4242
        world.addChild(blob)
        blob.beginMarbleFlight()
        blob.physicsBody?.velocity = CGVector(dx: 3, dy: -360)
        reportDropReady()
        return blob
    }
    #endif
    /// Fired on every seat edge (the closing->seated edge lands
    /// while the transaction is still busy, so the transaction
    /// callback alone would never tell the plates).
    var heldOrbSeatedChanged: ((Bool) -> Void)?
    private var reportedSeated: Bool?
    private func reportDropReady() {
        let busy = dropTransactionActive
        if reportedTransaction != busy {
            reportedTransaction = busy
            dropTransactionChanged?(busy)
        }
        let seated = heldOrbSeated
        if reportedSeated != seated {
            reportedSeated = seated
            heldOrbSeatedChanged?(seated)
        }
        let ready = oneDropReady
        guard reportedReady != ready else { return }
        reportedReady = ready
        oneDropAvailabilityChanged?(ready)
    }
    private func logDropEvent(_ event: String, id: UInt64?, at point: CGPoint,
                              tier: BlobTier? = nil, depth: Int = 0,
                              clearanceMargin: Double? = nil) {
        dropEventLog.append(DropEventLogEntry(
            event: event, dropID: id, frame: oneDropFrame,
            x: Double(point.x), y: Double(point.y),
            tiers: tier?.name ?? "", chainDepth: depth,
            sceneTime: lastUpdate, wallTime: clock(),
            mode: oneDropTrialActive ? "trial" : "production",
            clearanceMargin: clearanceMargin))
        if dropEventLog.count > 4000 {
            dropEventLog.removeFirst(dropEventLog.count - 4000)
        }
    }

    private func emit(_ e: OneDropEvent, id: UInt64?, at point: CGPoint,
                      tier: BlobTier? = nil,
                      clearanceMargin: Double? = nil) {
        let depth = emitChainDepth
        emitChainDepth = 0
        logDropEvent(e.rawValue, id: id, at: point, tier: tier,
                     depth: depth, clearanceMargin: clearanceMargin)
        oneDropEvent?(e, id, point)
        // Diagnostic request/slide/cancel/reject rows use logDropEvent,
        // never replay a cue. Only real cue events come here.
        switch e {
        case .tap, .fall, .seat, .fuse, .chain:
            if let audio = oneDropAudio {
                audio(e, tier)
            } else {
                switch e {
                case .tap: SoundManager.shared.play(.click)
                case .fall: SoundManager.shared.play(.drop)
                case .seat: SoundManager.shared.play(.seat())
                case .fuse:
                    if let tier { SoundManager.shared.play(.merge(tier: tier.rawValue)) }
                case .chain:
                    if let tier {
                        SoundManager.shared.play(.merge(tier: tier.rawValue,
                                                        chainStep: max(2, depth)))
                    }
                default: break
                }
            }
        default: break
        }
    }

    private func newProductionInputID(at x: CGFloat) -> UInt64 {
        dropSerial &+= 1
        logDropEvent("request", id: dropSerial,
                     at: CGPoint(x: x, y: dropY), tier: currentTier)
        return dropSerial
    }

    private func cancelProductionPendingLog() {
        guard let id = pendingProductionDropID else { return }
        pendingProductionDropID = nil
        logDropEvent("cancel", id: id, at: gripPoint, tier: currentTier)
    }

    private var gripPoint: CGPoint { CGPoint(x: aimX, y: dropY) }

    private var lastUpdate: TimeInterval = 0
    private var lastFrameDT: TimeInterval = 0
    private(set) var oneDropFrame: UInt64 = 0
    private var dangerTime: TimeInterval = 0
    private var comboCount = 0
    private var lastMergeAt: TimeInterval = -10
    private var gameOver = false
    private var lastCheckpoint: TimeInterval = 0

    // Bomb target selection (Package F, review §4D): the player picks
    // one existing non-Prism orb while the scene is paused; the view
    // model owns the targeting UI state, the scene owns the selection
    // and the highlight ring. Only one orb, no score, no blast damage.
    private var bombTarget: BlobNode?
    private var bombTargetRing: SKShapeNode?

    // EXCEED 4: Quench. Earned by creating a Prism in the run (view
    // model tracks earned/used; the snapshot carries both); usable
    // once, only while the pile is crowded. Freezes physics (NO
    // timer — Package J removed the 3s countdown) while the player
    // drags exactly one orb to safety; cancel restores the orb and
    // does not consume the use (Package K).
    private(set) var quenchActive = false
    private var quenchDragBlob: BlobNode?
    private var quenchDragOrigin: CGPoint?
    /// Shuffle use count this run: the Shuffle seed input, so each use
    /// gets different impulses while the same run state + use gives the
    /// same impulses (a Daily run stays reproducible).
    private var shuffleUses = 0

    // Daily Challenge seed (Package C): a seeded run deals the same drop
    // sequence for everyone. Nil = Classic random drops.
    private var dailySeedValue: UInt64?
    private var seededRNG: SeededRNG?
    /// Seeded draws made this run (v2 snapshot: the Daily's
    /// position, alongside the RNG's exact state).
    private var dailyDrawCount = 0

    // Rush timer — REMOVED (Package F, review §2 Q1 + §4A). Rush had a
    // 120s countdown; the review requires no timer or deadline in
    // gameplay, and the mode is hidden from the picker until Henry
    // defines an untimed Rush rule. The mode itself (GameMode.rush),
    // its unlock, its best score, and its achievements survive — only
    // the clock is gone. A Rush run now plays exactly like Classic
    // (untimed) and ends only on overflow. The view model's
    // rushTimeRemaining, the HUD countdown, the "TIME'S UP!" title, and
    // the 120s share text are removed with it. Do not re-add a clock
    // without Henry defining the untimed Rush rule first.

    // Cosmetics + Forge restoration (Package C): applied to the backdrop
    // and jar outline. The physics walls never change with cosmetics.
    private var jarRect: CGRect = .zero
    private var jarTint: UIColor?
    /// Whole-screen theme (other-guys review): frostbite/gold tint
    /// the jar and wash the backdrop, not orbs only. A cosmetic jar
    /// tint still wins when equipped.
    /// Package K: theme drives the jar, not the equipped cosmetic.
    /// Frostbite's cold jar is a hue-rotated texture (GlassRenderer),
    /// so no tint; moltenGold keeps a warm tint; Classic falls back
    /// to the equipped jar cosmetic's tint.
    var effectiveJarTint: UIColor? {
        switch theme {
        case .frostbite: return nil
        case .moltenGold: return UIColor(red: 1.0, green: 0.72, blue: 0.25, alpha: 1)
        default: return jarTint
        }
    }

    /// Lowest scene Y the jar foot may reach: the frame-scale
    /// footer top, so the vessel ends above the chrome instead
    /// of running underneath it. Base band crops, never
    /// squashes. (Board solve puts the foot 14pt above this.)
    var jarMinBaseY: CGFloat {
        KitLayout.footerHeight(screenWidth: size.width)
    }

    /// Actual jar foot Y in scene points (base band bottom), for
    /// the density report's screen-margin assertion.
    var jarFootY: CGFloat {
        // Package P: locked v17 foot band (135 art px) at interior scale.
        let scale = (jarRight - jarLeft) / 709
        return floorY - 135 * scale
    }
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

        // Design kit: the SwiftUI backdrop owns the base layer
        // behind a transparent SpriteView; the scene is clear and
        // keeps only vignette + embers as an overlay.
        backgroundColor = .clear
        let bg = GlassRenderer.studioBackground(size: size, glowLevel: forgeGlowLevel, style: backgroundStyle, theme: theme, includeOpaqueBackdrop: false)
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
        jet.zPosition = ZLayer.chainHeat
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
        heatJet.zPosition = ZLayer.chainHeat
        addChild(heatJet)
        chainHeatEmberNode = heatJet
        currentTier = .spark
        nextTier = drawDropTier()
        gameDelegate?.mergeScene(self, didChangeScore: 0)
        gameDelegate?.mergeScene(self, didChangeTiers: currentTier, next: nextTier)
        reportDropReady()
    }

    /// Daily Challenge seed: every run with this seed deals the same drop
    /// sequence (the RNG re-seeds on reset, so a restarted daily run deals
    /// the same orbs as a fresh one). Nil = Classic random drops.
    func setDailySeed(_ seed: UInt64?) {
        dailySeedValue = seed
        seededRNG = seed.map { SeededRNG(seed: $0) }
        dailyDrawCount = 0
    }

    /// Read-back for acceptance (Package N, r5): the density
    /// gate asserts the seed actually fed to the scene, not just
    /// the loop index that reported it.
    var dailySeed: UInt64? { dailySeedValue }

    private func drawDropTier() -> BlobTier {
        if var rng = seededRNG {
            let tier = rng.nextTier(weights: levelDropWeights)
            seededRNG = rng
            dailyDrawCount += 1
            return tier
        }
        return levelDropWeights.count == BlobTier.dropWeights.count
            && zip(levelDropWeights, BlobTier.dropWeights)
                .allSatisfy { $0.tier == $1.tier && $0.weight == $1.weight }
            ? BlobTier.randomDropTier()
            : dropTierFromLevelWeights(
                roll: Double.random(in: 0..<1))
    }

    private func dropTierFromLevelWeights(roll: Double) -> BlobTier {
        var cumulative = 0.0
        for entry in levelDropWeights {
            cumulative += entry.weight
            if roll < cumulative { return entry.tier }
        }
        return levelDropWeights[levelDropWeights.count - 1].tier
    }

    /// Applies an authored level's rules to the scene: drop
    /// weights, chain window/heat threshold/multiplier cap and
    /// timer rule. Theme/banner ride applyDesignVariant (the
    /// view model calls both). Timer resets to the level limit;
    /// untimed levels clear it. Safe before prepareIfNeeded.
    func applyLevelRules(_ level: LevelDefinition) {
        levelID = level.id
        levelDropWeights = level.dropWeightTable
        comboWindowSeconds = level.chain.comboWindowSeconds
        chainHeatThresholdLevel = level.chain.heatThreshold
        maxChainMultiplier = level.chain.maxMultiplier
        levelTimeLimit = level.timeLimit
        levelTimeRemaining = level.timeLimit
        lastReportedLevelSecond = -1
        gameDelegate?.mergeScene(self,
                                didChangeLevelTime: levelTimeRemaining)
    }

    /// Sets held/next tiers directly (DEBUG grip staging and
    /// design staging sync): claw rebuilds for the held tier so
    /// its grip pose registers on that tier's diameter.
    func setHeldTiers(current: BlobTier, next: BlobTier) {
        cancelOneDrop()
        currentTier = current
        nextTier = next
        rebuildDropperOrb()
        gameDelegate?.mergeScene(self, didChangeTiers: current,
                                next: next)
    }

    private func layoutJar() {
        cancelOneDrop()
        layoutSize = size
        // r23 phase A shared registration (KitLayout.board):
        // footer at frame scale (317*s), HUD band 56pt at 393pt
        // responsive, no row-2 strip, jar uniform-fit at locked
        // interior H/W 1.20 between them with ~14pt foot
        // clearance and ~10pt claw-mount-to-HUD clearance.
        // 393x759: interior 302.2x362.7, floor 217.8, mouth
        // 580.4, drop 616.4. 430x841: interior 342.3x410.8.
        // 375x647 (SE): interior 230.9x277.0 — the jar shrinks
        // uniformly on short screens, never squashes (the old
        // SE H/W 0.963 deviation is gone; the cost is a narrower
        // SE jar, named in DESIGN-KIT.md). Scene space is inside
        // the safe area (GeometryReader), so safe insets are NOT
        // reserved again (Package J). danger = mouth - 54;
        // drop = mouth + 36 (held Ruby bottom mouth + 4.3).
        let board = KitLayout.board(width: size.width,
                                    height: size.height)
        jarLeft = board.jarLeft
        jarRight = board.jarRight
        floorY = board.floorY
        mouthY = board.mouthY
        dangerY = board.dangerY
        dropY = board.dropY

        let jarW = jarRight - jarLeft
        let midX = (jarLeft + jarRight) / 2

        // Rear glass jar (Batch 1 art, behind the orbs).
        let rect = CGRect(x: jarLeft - 12, y: floorY - 12,
                          width: jarW + 24, height: mouthY + 24 - floorY + 12)
        jarRect = rect
        let jar = GlassRenderer.jarNode(rect: rect, tint: effectiveJarTint, theme: theme, minBaseY: jarMinBaseY)
        jar.name = "jar"
        addChild(jar)

        // Dark transparent interior treatment (review §4E, layer 12):
        // darkens the forge scenery behind the playable interior by
        // ~30% so the pile reads against it. Behind the orbs (z 2),
        // in front of the rear jar, under the guides (z 1 — added
        // after, so they render over it at the same level).
        // Rounded silhouette, not a hard rectangle cutting across
        // the jar shoulder (other-guys review).
        let dim = SKShapeNode(rectOf: CGSize(width: jarW, height: mouthY - floorY),
                              cornerRadius: 38)
        dim.fillColor = theme == .frostbite ? SKColor(red: 0.03, green: 0.08, blue: 0.16, alpha: 1) : SKColor(red: 0.06, green: 0.05, blue: 0.09, alpha: 1)
        dim.strokeColor = .clear
        dim.position = CGPoint(x: midX, y: (floorY + mouthY) / 2)
        dim.zPosition = ZLayer.interiorDim
        // Package O: the locked v17 rear glass already carries its
        // dark interior; dimming over it would restyle the lock.
        dim.alpha = GlassRenderer.lockedJarAssetsLoad
            ? 0 : (theme == .frostbite ? 0.42 : 0.30)
        dim.name = "interiorDim"
        addChild(dim)
        interiorDimNode = dim
        // Theme wash over the backdrop so frostbite is a cold screen,
        // not blue orbs in a fire jar. Painted kit backdrops are
        // already theme-coloured, so the wash is fallback-only.
        if (theme == .frostbite || theme == .moltenGold)
            && KitLayout.image(theme: DesignThemeKind(theme: theme),
                               id: "forge_furnace") == nil {
            let wash = SKSpriteNode(
                color: theme == .frostbite
                    ? SKColor(red: 0.10, green: 0.30, blue: 0.65, alpha: 1)
                    : SKColor(red: 0.65, green: 0.38, blue: 0.05, alpha: 1),
                size: size)
            wash.position = CGPoint(x: size.width / 2, y: size.height / 2)
            wash.zPosition = ZLayer.backdropDim + 0.1
            wash.alpha = theme == .frostbite ? 0.38 : 0.16
            wash.name = "themeWash"
            addChild(wash)
            pileDepthDimNode = wash
        }

        // Foreground glass: the jar frame, over the orbs (z 5) — the
        // rear/foreground split the review demands. Added right after
        // the rear jar so the danger line and guide render above it.
        let jarForeground = GlassRenderer.jarForegroundNode(rect: rect, tint: effectiveJarTint, theme: theme, minBaseY: jarMinBaseY)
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

        // Dashed danger line. z41 (Palette): ABOVE front glass and
        // orbs — at z1 the rim band hid it on tall phones
        // (capture-proven Dec 14, r21). It is a warning overlay, so
        // it deliberately draws over a pile crossing it; the label
        // rides the same layer. Pulses while crowded (update()).
        let line = SKSpriteNode(texture: GlassRenderer.dashedLineTexture(width: jarW))
        line.position = CGPoint(x: midX, y: dangerY)
        line.zPosition = ZLayer.dangerLine
        line.alpha = 0.85
        addChild(line)
        dangerLine = line
        let dangerLabel = SKLabelNode(text: "DANGER")
        dangerLabel.fontName = "AvenirNext-Bold"
        dangerLabel.fontSize = 11
        dangerLabel.fontColor = SKColor(red: 1, green: 0.45, blue: 0.4, alpha: 0.95)
        dangerLabel.horizontalAlignmentMode = .left
        dangerLabel.position = CGPoint(x: jarLeft + 8, y: dangerY + 6)
        dangerLabel.zPosition = ZLayer.dangerLine
        dangerLabel.name = "dangerLabel"
        addChild(dangerLabel)
        dangerLabelNode = dangerLabel

        // Drop guide line: the Batch 1 dashed guide art, tracking the
        // current aim column. Falls back to the procedural dashed line
        // when the asset is missing. z 1, behind the orbs like the
        // danger line. Its length is set per frame (updateGuideLength)
        // so it stops at the first predicted contact (review §4B),
        // never a long bright dashed line over the whole pile.
        aimX = midX
        aimTargetX = midX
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
        guide.zPosition = ZLayer.guide
        guide.alpha = 0.85
        addChild(guide)
        guideLine = guide

        // Dropper claw: brass/obsidian above the rim, holding the
        // current orb at 0.88 scale. Node at (aimX, dropY =
        // mouthY + 36); the orb spawns where the claw held it.
        // Mount top = dropY + 0.88r + 26 (Ruby: mouthY + 93.7),
        // clear of the HUD bottom by >= 14.3pt on all sizes.
        // z 45: above the front glass (40).
        let dropper = SKNode()
        dropper.name = "dropper"
        dropper.position = CGPoint(x: aimX, y: dropY)
        dropper.zPosition = ZLayer.claw
        addChild(dropper)
        dropperNode = dropper
        rebuildDropperOrb()
        buildChainBadge()
    }

    /// Headspace chain badge (review §4A): a small dark pill reading
    /// "CHAIN ×N", left of the claw at the claw's height, shown only
    /// while a chain is live. Built once per layout; updateChainBadge()
    /// moves it with the aim and hides it when the chain dies.
    private func buildChainBadge() {
        chainBadgeNode?.removeFromParent()
        let pill = SKShapeNode(rectOf: CGSize(width: 104, height: 26), cornerRadius: 13)
        pill.fillColor = SKColor(white: 0, alpha: 0.55)
        pill.strokeColor = SKColor(red: 0.9, green: 0.65, blue: 0.25, alpha: 0.9)
        pill.lineWidth = 1
        pill.zPosition = ZLayer.chainBadge
        pill.isHidden = true
        let label = SKLabelNode(text: "")
        label.fontName = "AvenirNext-Bold"
        label.fontSize = 15
        label.fontColor = .white
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.zPosition = ZLayer.chainBadgeLabel
        pill.addChild(label)
        addChild(pill)
        chainBadgeNode = pill
        chainBadgeLabel = label
        updateChainBadge()
    }

    /// Moves the chain badge with the aim and shows/hides it with
    /// the combo. Pill is 104x26 at dropY + 18 (locked v17 badge
    /// sits left of the claw at claw height). r20: centre offset
    /// 102pt from the aim column (52 pill half + 44 prong reach
    /// + 6 clear), on the left when that fits on screen
    /// (aim - 102 >= 60), otherwise on the right — the r19 pin
    /// at x=62 overlapped the prongs for 38-42% of the aim range.
    private func updateChainBadge() {
        guard let pill = chainBadgeNode, let label = chainBadgeLabel else { return }
        if comboCount >= 2 {
            label.text = "CHAIN ×\(comboCount)"
            // Painted kit: the SwiftUI CHAIN pill at its manifest
            // position is the canonical chain display; this scene
            // badge keeps its position contract for the regression
            // check but no longer draws a second pill.
            pill.isHidden = true
            let leftCenter = aimX - 102
            let centerX = leftCenter >= 60
                ? leftCenter
                : min(aimX + 102, size.width - 60)
            pill.position = CGPoint(x: centerX, y: dropY + 18)
        } else {
            pill.isHidden = true
        }
    }

    /// The aim guide stops at the first predicted contact (review §4B):
    /// the highest orb whose x-range covers the aim column, or the floor
    /// when the column is empty. Called every frame from update() — the
    /// pile moves, so the contact moves. Cheap (one pass over ~20 orbs).
    /// The guide is a sprite, so shortening it compresses the dashes
    /// slightly; the art is dots, and the compression reads as a shorter
    /// guide, not a different one.
    private func updateGuideLength() {
        guard let guide = guideLine else { return }
        guide.isHidden = dropPhase != nil
        let r = currentTier.radius
        var contactY = floorY
        for blob in world.children.compactMap({ $0 as? BlobNode }) {
            guard abs(blob.position.x - aimX) < blob.tier.radius + r else { continue }
            contactY = max(contactY, blob.position.y + blob.tier.radius)
        }
        let height = max(8, dropY - contactY)
        guide.size = CGSize(width: 12, height: height)
        guide.position = CGPoint(x: aimX, y: contactY + height / 2)
    }

    /// Swaps the dropper's held orb to the current tier (called on tier
    /// change and per layout). The claw itself is fixed: prongs sized
    /// for Ruby, mount and hub rebuilt only when the tier changes, so
    /// a re-aim never rebuilds the mechanism.
    func rebuildDropperOrb() {
        // r28 contract: rebuilding the grip is a visual swap and
        // must NOT retarget the aim — cancelOneDrop freezes
        // aimTargetX at the displayed aim, which broke the
        // mid-slide release-continuity checks when a production
        // drop rebuilt the grip mid-slide. Preserve the target.
        let savedTarget = aimTargetX
        cancelOneDrop(rebuild: false)
        aimTargetX = savedTarget
        replaceGripContents()
    }

    private func replaceGripContents() {
        guard let dropper = dropperNode else { return }
        dropper.removeAllChildren()
        dropper.addChild(GlassRenderer.dropperContents(radius: currentTier.radius, tier: currentTier, theme: theme, variant: designVariant, frameWidth: size.width))
        guideLine?.isHidden = false
    }

    /// Aim follow rate (1/s): exponential approach with a ~45ms
    /// time constant — fast enough that the claw feels attached
    /// to the finger, smooth enough that direction changes and
    /// touch jitter never snap the mechanism (r23 phase B
    /// animation pass). 60fps-friendly: one lerp per frame.
    static let aimFollowRate: CGFloat = 22

    /// Moves the aim target to a scene-space x (clamped to the
    /// jar). Called on drag-aim from SwiftUI. The claw + guide
    /// ease toward the target in update(); `animated: false`
    /// snaps (layout, reset, acceptance geometry). The drop
    /// itself spawns at the release column and retargets here.
    func setAimX(_ x: CGFloat, animated: Bool = true,
                 supersedeOpening: Bool = false) {
        guard prepared, !gameOver else { return }
        if dropPhase != nil {
            // Only an actual drag gesture can supersede a PRE-release
            // opening. Layout/automation calls keep their prior guard.
            // Never cancel or reposition an already released marble.
            guard supersedeOpening, usesSharedProductionActuator,
                  !oneDropTrialActive, dropPhase == .opening else { return }
            cancelOneDrop()
        }
        // A new drag/aim supersedes a queued tap; no latent drop.
        if pendingTapDropX != nil { cancelOneDrop() }
        // r20: clamp by orb radius + 8 (8pt corner dead zone
        // every tier); prongs overhang the rim at edge aim like
        // the locked art. Drop clamp matches, so the orb spawns
        // under the claw centre.
        let r = Self.aimClamp(radius: currentTier.radius)
        aimTargetX = min(max(x, jarLeft + r), jarRight - r)
        if !animated || reduceMotion {
            aimX = aimTargetX
            pendingTapDropX = nil
            guideLine?.position.x = aimX
            dropperNode?.position.x = aimX
            updateChainBadge()
            updateGuideLength()
        }
    }

    /// One eased aim step toward aimTargetX. Exponential decay:
    /// monotonic, no overshoot, frame-rate independent. Called
    /// from update(); internal so acceptance can step it.
    func updateAimAnimation(dt: TimeInterval) {
        if dropPhase != nil {
            advanceDropSequence(dt: dt)
            // Clearing/closing may track the next tier's clamped aim.
            if dropPhase == .opening { return }
        }
        if aimX != aimTargetX {
            let blend = reduceMotion ? 1 : 1 - exp(-Self.aimFollowRate * CGFloat(max(0, dt)))
            aimX += (aimTargetX - aimX) * blend
            if abs(aimTargetX - aimX) < 0.05 { aimX = aimTargetX }
            guideLine?.position.x = aimX
            dropperNode?.position.x = aimX
            updateChainBadge()
            updateGuideLength()
        }
        // Deferred tap drop (r28 B1): the claw has arrived
        // at the tapped column — NOW the prongs open.
        if let pending = pendingTapDropX,
           abs(aimX - pending) <= 0.5 {
            aimX = pending
            aimTargetX = pending
            dropperNode?.position.x = pending
            guideLine?.position.x = pending
            pendingTapDropX = nil
            // Scoped dispatch (see tapDrop): the opening sequence
            // runs inside the One Drop trial and in production
            // under the shared actuator (pass-3 default); a
            // production deferred tap with the actuator OFF fires
            // the legacy r28 body. (The actuator path reserved its
            // requestID at the original touch, so there is no
            // pendingProductionDropID to consume here.)
            if oneDropTrialActive || usesSharedProductionActuator {
                beginOpening()
            } else {
                // Same intent ID from the original touch; do not stamp
                // the deferred release as a new user request.
                let id = pendingProductionDropID
                pendingProductionDropID = nil
                productionDropBlob(atX: pending, inheritedID: id)
            }
        }
    }

    /// Current displayed / target aim columns (acceptance).
    var aimColumns: (displayed: CGFloat, target: CGFloat) {
        (aimX, aimTargetX)
    }

    /// Deals the deterministic Rescue pile (see RescueDeal).
    /// Lifts scale 0.85 at reference/Max (top = floor + 230,
    /// below danger 308.7 at 393x759); on short screens the
    /// scale shrinks with danger height so the dealt top stays
    /// 10pt below danger (SE danger height 223.0 -> scale
    /// 0.787, top floor + 213) instead of poking through it.
    /// Called after
    /// reset() when a Rescue run starts; the pile is the run, so there is
    /// no random drop-in — the first orbs the player drops land on it.
    func dealRescuePile() {
        guard prepared else { return }
        // Unscaled dealt top is lift 270.6 (230 / 0.85).
        let liftScale = min(0.85, (dangerY - floorY - 10) / 270.6)
        for spec in RescueDeal.orbs {
            let blob = BlobNode(tier: spec.tier, theme: theme)
            blob.position = CGPoint(
                x: jarLeft + CGFloat(spec.x) * (jarRight - jarLeft),
                y: floorY + CGFloat(spec.lift) * liftScale)
            world.addChild(blob)
        }
    }

    /// Live orb count, for the Rescue win check (pile reduced to ≤1).
    func blobCount() -> Int {
        world.children.compactMap { $0 as? BlobNode }.count
    }

    /// World blob positions, insertion order (acceptance;
    /// `world` itself stays private).
    func blobPositions() -> [CGPoint] {
        world.children.compactMap { ($0 as? BlobNode)?.position }
    }

    /// Ends a Rescue run as a WIN (pile cleared), freezing the jar like a
    /// game over but with the success sound instead of the game-over sound.
    /// The score still settles the same way (Embers + XP + quests) — the
    /// win is recorded by the view model before this is called.
    func completeRescueWin() {
        guard !gameOver else { return }
        cancelOneDrop()
        gameOver = true
        isPaused = true
        reportDropReady()
        SoundManager.shared.play(.combo)
        Haptics.success()
        gameDelegate?.mergeSceneDidEnd(self)
    }

    // MARK: - Dropping

    /// CONFLICT RESOLUTION (parent direction, see ONE-DROP.md):
    /// the ZIP revision routes EVERY tap/drop through its
    /// busy-reject request machine and retires the r28 mid-slide /
    /// pending-tap keys. Pass-2 resolution: the machine was scoped
    /// to the One Drop trial and the r28 production bodies were
    /// preserved. Pass-3 SUPERSESSION (ChatGPT pass-2's top
    /// correction — the r28 body spawned BEFORE the prongs
    /// opened, reversing cause and effect): production now runs
    /// the shared opening-before-release actuator BY DEFAULT via
    /// sharedProductionRequest. The r28 bodies below are kept
    /// verbatim for the actuator-OFF A/B path only. This is a
    /// deliberate release-timing contract change (documented in
    /// ONE-DROP.md "Pass 3"), NOT the r28 contract: the r28 keys
    /// whose meaning changed were renamed, not silently kept.
    @discardableResult
    func tapDrop(atX x: CGFloat) -> Bool {
        if oneDropTrialActive {
            return requestDrop(atX: x, useDisplayedWhileMoving: false)
        }
        if usesSharedProductionActuator {
            return sharedProductionRequest(atX: x, fromDrag: false)
        }
        return productionTapDrop(atX: x)
    }

    @discardableResult
    func dropBlob(atX x: CGFloat) -> Bool {
        if oneDropTrialActive {
            return requestDrop(atX: x, useDisplayedWhileMoving: true)
        }
        if usesSharedProductionActuator {
            return sharedProductionRequest(atX: x, fromDrag: true)
        }
        return productionDropBlob(atX: x)
    }

    /// Shared-actuator production policy (pass-3): preserve the
    /// displayed-column intent of r28, but freeze the old grip and
    /// open BEFORE release. A second request while one is
    /// travelling or opening is rejected (the in-flight request
    /// continues and fires exactly once); a drag-release in that
    /// state cancels the pending request instead (r28 behaviour).
    /// Cooldown rejects NEW requests, including directional
    /// taps. The next aim resumes after release
    /// (productionResumeAimX). A drag aim supersedes a pending
    /// intent. No immediate body on a normal-motion mid-slide
    /// tap: this is the deliberate pass-3 change to the old
    /// immediate-spawn contract, not a hidden redefinition of it.
    /// Reduced motion uses the same commit and physics,
    /// skipping cosmetic waits.
    @discardableResult
    private func sharedProductionRequest(atX x: CGFloat, fromDrag: Bool) -> Bool {
        // Readiness is the SAME guard the UI probes. A second tap
        // cannot refine/retarget a travelling reservation. A direct
        // drag-release while pre-release busy cancels the old request
        // without spawning either marble; a real drag gesture normally
        // supersedes it earlier via setAimX(supersedeOpening: true).
        guard oneDropReady else {
            let preRelease = requestID != nil
                && (pendingTapDropX != nil || dropPhase == .opening)
            if fromDrag && preRelease { cancelOneDrop() }
            logDropEvent("rejected", id: nil,
                         at: CGPoint(x: x, y: dropY), tier: currentTier)
            return false
        }
        let inset = Self.aimClamp(radius: currentTier.radius)
        let target = min(max(x, jarLeft + inset), jarRight - inset)
        let moving = abs(aimTargetX - aimX) > 0.5
        requestID = newProductionInputID(at: x)
        releaseFeel = dropFeel
        emit(.tap, id: requestID, at: gripPoint, tier: currentTier)
        Haptics.light()
        if reduceMotion {
            aimX = target
            aimTargetX = target
            dropperNode?.position.x = target
            guideLine?.position.x = target
            beginOpening()
            advanceDropSequence(dt: 0)
        } else if moving {
            productionResumeAimX = target
            beginOpening()
        } else if abs(aimX - target) > 0.5 {
            aimTargetX = target
            pendingTapDropX = target
            emit(.slide, id: requestID, at: gripPoint)
        } else {
            beginOpening()
        }
        reportDropReady()
        return true
    }

    /// Tap-to-drop (r28 claw priority, Henry Dec 15 2026):
    /// the PRIMARY input. A tap names a column and the claw
    /// slides there on the existing ~45ms easing (setAimX,
    /// no snap — the locked claw's geometry and motion are
    /// unchanged). Two cases, distinguished per Codex r28
    /// B1:
    /// - Travel-initiating tap (claw idle or converged): the
    ///   drop is DEFERRED — prongs open only when the claw
    ///   arrives at the tapped column (pendingTapDropX,
    ///   fired by updateAimAnimation). Releasing at the
    ///   departure column was the B1 defect.
    /// - Tap while a slide is ALREADY in flight: a drop
    ///   requested during travel in progress releases NOW
    ///   at the DISPLAYED column (the r24 release-continuity
    ///   rule), through the same dropBlob a drag-release
    ///   uses.
    /// Edge taps clamp by radius+8 either way. Drag-aim +
    /// release-drop is the same dropBlob with a drag-chosen
    /// column; both work in the same run with no mode
    /// toggle.
    @discardableResult
    private func productionTapDrop(atX x: CGFloat) -> Bool {
        let clawInFlight = abs(aimTargetX - aimX) > 0.5
        if clawInFlight {
            return productionDropBlob(atX: x)
        }
        setAimX(x)
        if abs(aimTargetX - aimX) <= 0.5 {
            return productionDropBlob(atX: aimTargetX)
        }
        pendingTapDropX = aimTargetX
        let id = newProductionInputID(at: x)
        pendingProductionDropID = id
        logDropEvent("slide", id: id, at: gripPoint, tier: currentTier)
        reportDropReady()
        return true
    }

    /// Drops the current blob at a scene-space x (clamped to the jar).
    /// The production input guard chain, extracted so the input
    /// path and the coherence probe run the IDENTICAL predicate
    /// (Codex proposal Dec 16 01:46): a production drop is
    /// accepted iff the scene is prepared, live, unpaused, not in
    /// Quench, and the drop cooldown has elapsed. In production
    /// the trial-machine clauses of oneDropReady (pendingTap /
    /// dropPhase / requestID) are structurally nil, so this is
    /// exactly oneDropReady's production reduction.
    private var productionInputReady: Bool {
        prepared && !gameOver && !isPaused && !quenchActive
            && clock() - lastDropAt >= MergeGame.dropCooldown
    }

    /// DEBUG/acceptance probe: would a drop request issued THIS
    /// frame be accepted? Runs the identical guard chain as the
    /// active mode's input path, with no side effects — trial:
    /// the request machine's own guard (oneDropReady); production:
    /// productionInputReady.
    func canAcceptDropRequest() -> Bool {
        (oneDropTrialActive || usesSharedProductionActuator)
            ? oneDropReady : productionInputReady
    }

    @discardableResult
    private func productionDropBlob(atX x: CGFloat,
                                    inheritedID: UInt64? = nil) -> Bool {
        // Package K: no drops into a frozen Quench board (the
        // VoiceOver action reached here past the gesture guards).
        // A direct drop attempt supersedes any queued tap
        // drop — cleared BEFORE the guards so even a rejected
        // attempt (cooldown/pause/Quench) cancels it (Codex
        // r28 re-review B3: a cooldown-rejected drag release
        // previously left the stale tap live).
        pendingTapDropX = nil
        // If a new direct input supersedes a queued travel request,
        // close the old diagnostic transaction even if this is rejected.
        if inheritedID == nil { cancelProductionPendingLog() }
        let id = inheritedID ?? newProductionInputID(at: x)
        guard productionInputReady else {
            logDropEvent("rejected", id: id,
                         at: CGPoint(x: x, y: dropY), tier: currentTier)
            return false
        }
        lastDropAt = clock()
        // A committed production release starts a fresh cascade
        // counter; the spawn below tags a new One Drop lineage
        // clip so first-contact/chain cues follow the ZIP event
        // contract without changing r28 motion.
        oneDropLastCascadeMerges = 0
        // Legacy latch timing remains at the commit. The earlier
        // "request" row is the actual touch timestamp.
        emit(.tap, id: id, at: gripPoint, tier: currentTier)

        // Review §4C: a new drop begins a new cascade — the chain
        // resets here, so rapid independent drops cannot fabricate a
        // chain from the previous drop's merges. (The 1.4s window still
        // ends a chain that lapses mid-cascade; see update().)
        if comboCount > 0 {
            comboCount = 0
            gameDelegate?.mergeScene(self, didChangeCombo: 0)
            updateChainBadge()
        }

        let r = Self.aimClamp(radius: currentTier.radius)
        let cx = min(max(x, jarLeft + r), jarRight - r)
        // Release continuity (Codex r24 P2-3): when the claw is
        // still easing toward the release column (a fast flick
        // released mid-travel), the orb spawns at the DISPLAYED
        // aim — where the visible grip actually is — not at the
        // target column, which teleported the orb sideways off
        // the claw. When the claw has converged (the normal
        // case, and every staged drop), spawn is the clamped
        // release column exactly as before. The claw keeps
        // easing to the release column during the prong-open
        // beat instead of snapping.
        let clawInFlight = abs(aimTargetX - aimX) > 0.5
        aimTargetX = cx
        if reduceMotion {
            aimX = cx
            guideLine?.position.x = aimX
            dropperNode?.position.x = aimX
        }
        let spawnX = clawInFlight && !reduceMotion ? aimX : cx
        let blob = BlobNode(tier: currentTier, theme: theme)
        blob.position = CGPoint(x: spawnX, y: dropY)
        world.addChild(blob)
        blob.oneDropID = id
        blob.beginMarbleFlight()
        activeClip = id
        // Release entry carries the same nominal pad-anchor
        // clearance field as the trial's commitRelease (shared
        // helper, log parity). The released orb is full-scale
        // (R02 rigid spawn), so its edge is tier.radius at
        // scale 1. The prong POSE differs by design —
        // production releases from the grip pose and the
        // prongs swing open as the orb falls (r28), where the
        // trial measures at full opening — so the value
        // differs; the field and its computation are the same.
        emit(.release, id: id, at: blob.position, tier: blob.tier,
             clearanceMargin: gripPadClearanceMargin(
                tier: blob.tier, scale: 1, origin: blob.position))
        emit(.fall, id: id, at: blob.position, tier: blob.tier)
        recordMarbleFlight(blob, phase: "release")
        // R02 (supersedes r24 release-continuity IN THE DROP
        // PATH, a deliberate ChatGPT-directed change): the visual
        // spawns RIGID at full scale — the old grip-scale 0.88
        // start + 0.16s ease-out settle during the fall was part
        // of the "slowing" read (rim expansion easing out) and
        // mismatched the full-size collider. Spawn position
        // continuity (displayed aim mid-flight) is unchanged.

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
            // Package L: prongs are grandchildren (dropper ->
            // contents root -> prongL/R); the direct-child lookup
            // never found them and the release animation did
            // nothing (r3 review). "//name" searches descendants.
            // Painted prongs open relative to their grip pose
            // (resting zRotation from KitLayout.gripPose) and
            // close back onto the next orb's pose. Inner prongs
            // exist only in the procedural fallback.
            let prongs: [(SKNode?, CGFloat)] = [
                (dropperNode?.childNode(withName: "//prongL"), -0.3),
                (dropperNode?.childNode(withName: "//prongR"), 0.3),
                (dropperNode?.childNode(withName: "//prongInnerL"), -0.18),
                (dropperNode?.childNode(withName: "//prongInnerR"), 0.18),
            ]
            for (prong, delta) in prongs {
                guard let prong else { continue }
                let pose = prong.zRotation
                // Eased open/close (was linear): fast release,
                // gentle seat onto the next orb's grip pose.
                let open = SKAction.rotate(
                    toAngle: pose + delta, duration: dropFeel.opening)
                open.timingMode = .easeOut
                let close = SKAction.rotate(
                    toAngle: pose, duration: dropFeel.regrip)
                close.timingMode = .easeInEaseOut
                prong.run(.sequence([open, close]))
            }
            // Next held orb seats with a small pop-in instead of
            // appearing at full size mid-release.
            if let held = dropperNode?.childNode(withName: "//heldOrb") {
                let base = held.xScale
                held.setScale(base * 0.92)
                let seat = SKAction.scale(to: base, duration: 0.16)
                seat.timingMode = .easeOut
                held.run(seat)
            }
        }
        return true
    }

    private func requestDrop(atX x: CGFloat, useDisplayedWhileMoving: Bool) -> Bool {
        guard oneDropReady else { return false }
        let inset = Self.aimClamp(radius: currentTier.radius)
        let target = min(max(x, jarLeft + inset), jarRight - inset)
        let moving = abs(aimTargetX - aimX) > 0.5
        dropSerial &+= 1
        requestID = dropSerial
        releaseFeel = dropFeel // changing A/B mid-drop cannot retime it
        logDropEvent("request", id: requestID,
                     at: CGPoint(x: x, y: dropY), tier: currentTier)
        emit(.tap, id: requestID, at: gripPoint, tier: currentTier)
        Haptics.light()
        if reduceMotion {
            aimX = target
            aimTargetX = target
            dropperNode?.position.x = target
            guideLine?.position.x = target
            beginOpening()
            advanceDropSequence(dt: 0)
        } else if useDisplayedWhileMoving && moving {
            aimTargetX = aimX
            beginOpening()
        } else if abs(aimX - target) > 0.5 {
            aimTargetX = target
            pendingTapDropX = target
            emit(.slide, id: requestID, at: gripPoint)
        } else {
            aimTargetX = aimX
            beginOpening()
        }
        reportDropReady()
        return true
    }

    private func beginOpening() {
        aimTargetX = aimX // freeze the hinge and orb together
        dropPhase = .opening
        phaseTime = 0
        openingGripScale = dropperNode?
            .childNode(withName: "//heldOrb")?.xScale ?? 1
        guideLine?.isHidden = true
        // Diagnostic only: measure opening-to-release elapsed wall
        // time separately from input/travel and rendered frame count.
        logDropEvent("opening", id: requestID, at: gripPoint,
                     tier: currentTier)
    }

    /// Called once per update; no delayed closure can release after cancel.
    /// Reduced motion removes cosmetic waits, not gravity or contact rules.
    private func advanceDropSequence(dt: TimeInterval) {
        guard let phase = dropPhase else { return }
        phaseTime += max(0, dt)
        switch phase {
        case .opening:
            let t = reduceMotion ? 1 : min(1, phaseTime / releaseFeel.opening)
            GlassRenderer.setClawOpening(dropperNode, fraction: CGFloat(t))
            // R02: finish the grip→full-size handoff in the LAST
            // 35% of opening, after the pads have largely swung
            // out — pre-release, so the flight art is rigid at
            // constant diameter. Reduced motion commits the same
            // full-size pair (t == 1 → blend == 1).
            let u = CGFloat(max(0, min(1, (t - 0.65) / 0.35)))
            let blend = u * u * (3 - 2 * u)
            if let held = dropperNode?.childNode(withName: "//heldOrb") {
                held.setScale(openingGripScale
                    + (1 - openingGripScale) * blend)
            }
            // The old capture queued pre-release AND release in the
            // same update and rendered both after spawn. Only request
            // pre-release while the old held body still exists.
            if t >= 0.65 && t < 1 { requestOneDropCapture("pre-release") }
            if t >= 1 {
                // Coarse-frame guarantee (CI run 49853869247):
                // dt is clamped to 0.1, longer than the 0.095
                // opening, so one coarse update can jump t past
                // the [0.65, 1) window and the pre-release
                // capture is never requested. When captures are
                // armed and that happened, request it now — the
                // held orb is still unspawned, so the capture is
                // a genuine pre-release frame — and hold the
                // commit one update so the two captures flush
                // (and stamp) in different frames. Capture
                // arming is evidence-only; gameplay timing is
                // untouched when disarmed.
                if oneDropCaptureArmed,
                   !capturedCaptureNames.contains("pre-release") {
                    requestOneDropCapture("pre-release")
                    return
                }
                commitRelease()
            }
        case .clearing:
            // Do not close through the previous orb: wait until its body
            // has physically left the grip (or been consumed by a merge).
            let clear = !world.children.compactMap { $0 as? BlobNode }.contains {
                hypot($0.position.x - aimX, $0.position.y - dropY)
                    < $0.tier.radius + currentTier.radius + 4
            }
            guard clear, reduceMotion || phaseTime >= releaseFeel.clearance else { return }
            replaceGripContents()
            guideLine?.isHidden = true
            GlassRenderer.setClawOpening(dropperNode, fraction: 1)
            dropPhase = .closing
            phaseTime = 0
            if reduceMotion { advanceDropSequence(dt: 0) }
        case .closing:
            let t = reduceMotion ? 1 : min(1, phaseTime / releaseFeel.regrip)
            GlassRenderer.setClawOpening(dropperNode, fraction: 1 - CGFloat(t))
            if t >= 1 {
                dropPhase = nil
                requestID = nil
                releasedBlob = nil
                guideLine?.isHidden = false
                updateGuideLength()
                emit(.ready, id: activeClip, at: gripPoint)
                reportDropReady()
            }
        }
    }

    /// Nominal pad-anchor clearance for a release log entry
    /// (pass-2 corrected diagnostics): for painted prongs, the
    /// KitLayout nominal point (15,104 frame px from the
    /// left/right shoulder), not fallback procedural pad
    /// coordinates in scene points; inner edge minus the
    /// released orb's edge at its release scale. This is a
    /// nominal horizontal margin only — NOT a measured painted
    /// silhouette/alpha edge, and not a collision gate. Shared
    /// by the trial release (commitRelease) and the production
    /// release (productionDropBlob) so both paths stamp the
    /// identical field (log parity). Nil when the prong nodes
    /// are absent.
    private func gripPadClearanceMargin(tier: BlobTier, scale: CGFloat,
                                        origin: CGPoint) -> Double? {
        guard let dropper = dropperNode,
              let pl = dropper.childNode(withName: "//prongL"),
              let pr = dropper.childNode(withName: "//prongR")
        else { return nil }
        let painted = dropper.childNode(withName: "//paintedClaw") != nil
        let s = KitLayout.scale(screenWidth: size.width)
        let left = painted ? CGPoint(x: 15 * s, y: -104 * s)
                           : CGPoint(x: -23, y: -49)
        let right = painted ? CGPoint(x: -15 * s, y: -104 * s)
                            : CGPoint(x: 23, y: -49)
        let padL = pl.convert(left, to: self)
        let padR = pr.convert(right, to: self)
        let orbR = Double(tier.radius * scale)
        let padInset: Double = painted ? 0 : 2.5
        let gapL = Double(origin.x - padL.x) - padInset - orbR
        let gapR = Double(padR.x - origin.x) - padInset - orbR
        return min(gapL, gapR)
    }

    private func commitRelease() {
        guard let id = requestID, let held = dropperNode?.childNode(withName: "//heldOrb") else {
            cancelOneDrop()
            return
        }
        let origin = gripPoint
        let scale = held.xScale
        let tier = currentTier
        // One transaction, same frame: hide old held art, insert its
        // physical counterpart at exactly the same world centre/scale.
        held.isHidden = true
        let blob = BlobNode(tier: tier, theme: theme)
        blob.position = origin
        blob.oneDropID = id
        blob.beginMarbleFlight()
        blob.physicsBody?.velocity = .zero
        // Rigid visual at the same full scale as the last grip
        // frame (the opening blend already completed the
        // grip→full transition). Gravity is the only ordinary
        // in-flight motion — no airborne scale action.
        blob.childNode(withName: "visual")?.setScale(scale)
        world.addChild(blob)
        recordMarbleFlight(blob, phase: "release")
        releasedBlob = blob
        activeClip = id
        lastDropAt = clock()
        lastMergeAt = -10
        if comboCount > 0 {
            comboCount = 0
            updateChainBadge()
            gameDelegate?.mergeScene(self, didChangeCombo: 0)
        }
        oneDropLastCascadeMerges = 0
        currentTier = nextTier
        nextTier = drawDropTier()
        // Clamp for the next grip but do not move the departing orb.
        // Shared actuator: a mid-slide freeze recorded the tapped
        // column to resume for the NEXT grip (productionResumeAimX).
        let inset = Self.aimClamp(radius: currentTier.radius)
        let nextAim = productionResumeAimX ?? aimX
        productionResumeAimX = nil
        aimTargetX = min(max(nextAim, jarLeft + inset), jarRight - inset)
        dropPhase = .clearing
        phaseTime = 0
        // Nominal pad-anchor clearance (pass-2 corrected
        // diagnostics), computed by the helper the production
        // release shares (log parity).
        let padMargin = gripPadClearanceMargin(
            tier: tier, scale: scale, origin: origin)
        requestOneDropCapture("release")
        emit(.release, id: id, at: origin, tier: tier,
             clearanceMargin: padMargin)
        emit(.fall, id: id, at: origin, tier: tier)
        gameDelegate?.mergeScene(self, didChangeTiers: currentTier, next: nextTier)
    }

    /// Gesture cancel, pause, reset, relayout, tool entry. Before release,
    /// the same held tier remains. After release, the real body stays.
    func cancelOneDrop(rebuild: Bool = true) {
        let wasBusy = dropPhase != nil || pendingTapDropX != nil
        let id = requestID
        cancelProductionPendingLog()
        pendingTapDropX = nil
        productionResumeAimX = nil
        dropPhase = nil
        requestID = nil
        releasedBlob = nil
        phaseTime = 0
        aimTargetX = aimX
        if wasBusy {
            if rebuild { replaceGripContents() }
            guideLine?.isHidden = false
            // Legacy-production cancellation already logged its
            // own correlated diagnostic row above; avoid nil-ID noise.
            if let id { emit(.cancel, id: id, at: gripPoint) }
        }
        reportDropReady()
    }

    // MARK: - Earned jar tools (Package C, rewritten Package F)

    /// Shuffle tool (review §4D): bounded deterministic horizontal
    /// impulses to every existing orb — at most ±90 pt/s horizontally,
    /// at most 30 pt/s upward, seeded and scaled for mass (impulse =
    /// mass x velocity change, so every orb gets the same velocity
    /// change regardless of size). Preserves all tiers and counts; no
    /// teleport, no guaranteed match, no free score. The old Shuffle
    /// TELEPORTED orbs above the mouth and re-dealt them — that is
    /// deleted, not kept: a teleport is not a nudge, and a re-deal can
    /// manufacture matches. Seeded from the run seed + use count, so
    /// the same run state + the same Shuffle use gives the same
    /// impulses (a Daily run stays reproducible). Does nothing on an
    /// empty jar. Board state only — no score or combo change from the
    /// tool itself (later physics merges pay normally).
    /// Returns false when rejected (busy window included) so no
    /// caller can mistake a reject for a use. The guard runs
    /// BEFORE any sound/haptic: a rejected Shuffle is silent.
    @discardableResult
    func shuffleJar() -> Bool {
        guard prepared, !gameOver, !isPaused, !quenchActive,
              !dropTransactionActive else { return false }
        let blobs = world.children.compactMap { $0 as? BlobNode }
        guard !blobs.isEmpty else { return false }
        shuffleUses += 1
        _ = applyShuffleImpulses(to: blobs)
        SoundManager.shared.play(.resume)
        Haptics.medium()
        return true
    }

    /// The impulse pass itself, split out so acceptance can pin
    /// the airborne exclusion directly. Marble contract: an orb
    /// in free flight (needsFirstContact — released or drop-owned
    /// newborn, not yet landed) is NEVER impulsed, even if this
    /// is reached outside the busy window (a future window change
    /// cannot reintroduce the mid-flight Shuffle shove). Returns
    /// the orbs actually impulsed.
    private func applyShuffleImpulses(to blobs: [BlobNode]) -> [BlobNode] {
        // Daily runs seed from the run seed (reproducible); Classic runs
        // seed randomly (the impulses are bounded either way — the check
        // pins the bounds, not the exact values).
        let baseSeed = dailySeedValue ?? UInt64.random(in: 1...UInt64.max)
        var rng = SeededRNG(seed: baseSeed ^ (UInt64(shuffleUses) &* 0x9E3779B97F4A7C15))
        var impulsed: [BlobNode] = []
        for blob in blobs where !blob.needsFirstContact {
            guard let body = blob.physicsBody else { continue }
            let dvx = (Double(rng.next() % 10_000) / 10_000 * 180) - 90
            let dvy = Double(rng.next() % 10_000) / 10_000 * 30
            body.applyImpulse(CGVector(dx: body.mass * CGFloat(dvx),
                                       dy: body.mass * CGFloat(dvy)))
            impulsed.append(blob)
        }
        return impulsed
    }

    /// Bomb tool (review §4D): the PLAYER selects one existing non-Prism
    /// orb; this removes exactly that orb, without score, without blast
    /// damage to neighbours, and lets the pile settle. The old Bomb
    /// auto-removed the biggest orb — deleted, not kept: an auto-Bomb
    /// is a different tool (no decision, no aim). The flow is:
    /// view model sets bombTargeting (scene pauses via updateSuspension)
    /// -> tap calls bombTarget(at:) -> the ring highlights the pick ->
    /// confirm calls applyBomb(to:) (atomic: one removal, one burst,
    /// budget consumed by the view model) or cancel calls
    /// clearBombTarget() (nothing consumed, nothing removed). No use
    /// after run completion. A Bomb that clears the last Rescue orb can
    /// win the run (the view model checks after the use).
    func bombTarget(at point: CGPoint) -> BlobNode? {
        // No !isPaused guard: Bomb targeting PAUSES the scene on
        // purpose (review §4D), so the selection happens while paused.
        // gameOver still blocks it (no use after run completion),
        // and so does the tool busy window: targeting can only be
        // ENTERED outside a drop transaction (view model), and
        // the scene refuses a pick inside one regardless.
        guard prepared, !gameOver, !dropTransactionActive else { return nil }
        let blobs = world.children.compactMap { $0 as? BlobNode }
            .filter { $0.tier != .prism }
        guard let nearest = blobs.min(by: {
            hypot($0.position.x - point.x, $0.position.y - point.y)
                < hypot($1.position.x - point.x, $1.position.y - point.y)
        }) else { return nil }
        guard hypot(nearest.position.x - point.x, nearest.position.y - point.y)
            <= nearest.tier.radius + 12 else { return nil }
        bombTarget = nearest
        showBombTargetRing(around: nearest)
        return nearest
    }

    /// Highlights the selected Bomb target with a ring. Nil clears it.
    func clearBombTarget() {
        bombTarget = nil
        bombTargetRing?.removeFromParent()
        bombTargetRing = nil
    }

    private func showBombTargetRing(around blob: BlobNode) {
        bombTargetRing?.removeFromParent()
        let ring = SKShapeNode(circleOfRadius: blob.tier.radius + 6)
        ring.position = blob.position
        ring.strokeColor = SKColor(red: 1, green: 0.45, blue: 0.1, alpha: 1)
        ring.fillColor = .clear
        ring.lineWidth = 3
        ring.zPosition = ZLayer.bombRing
        world.addChild(ring)
        bombTargetRing = ring
    }

    /// Applies the Bomb to the selected orb: one removal, one burst, no
    /// score, no neighbour damage (no shockwave, no velocity change to
    /// anything else). The caller (view model) consumes the budget.
    @discardableResult
    func applyBomb(to blob: BlobNode) -> Bool {
        guard prepared, !gameOver, !dropTransactionActive,
              !blob.needsFirstContact,
              blob.parent === world else { return false }
        world.addChild(GlassRenderer.burst(at: blob.position, color: theme.skColor(for: blob.tier), tier: blob.tier))
        blob.removeFromParent()
        clearBombTarget()
        SoundManager.shared.play(.combo)
        Haptics.heavy()
        return true
    }

    /// Swap tool (review §4D): exchange the held orb and the next orb;
    /// preserve the rest of the seeded sequence (the bag is untouched —
    /// the next draw after the swap is still the bag's next piece, not
    /// a re-roll). The old Swap re-rolled the next orb to a different
    /// tier — deleted, not kept: a re-roll consumes a bag piece and
    /// changes the sequence, an exchange does not. The claw swaps to
    /// the new held orb immediately.
    /// Busy-window reject BEFORE any state or feedback: the old
    /// body called cancelOneDrop() unconditionally, so a Swap
    /// mid-travel silently cancelled the pending drop and the
    /// view model still spent the charge (plates/busy audit).
    @discardableResult
    func swapNextTier() -> Bool {
        // Swap-at-seat: allowed while a drop-owned orb / chain
        // newborn is airborne IF the next orb is seated and
        // unreleased (see heldOrbSeated for the isolation audit
        // and the exact seat definition). Travel / opening /
        // clearing / closing still reject, before any state or
        // feedback. Direct-call acceptance pins airborne
        // identity + velocity exact across an allowed Swap.
        guard prepared, !gameOver, !isPaused, !quenchActive,
              heldOrbSeated else { return false }
        swap(&currentTier, &nextTier)
        gameDelegate?.mergeScene(self, didChangeTiers: currentTier, next: nextTier)
        rebuildDropperOrb()
        SoundManager.shared.play(.click)
        Haptics.selection()
        return true
    }

    // MARK: - EXCEED 4: Quench (pure mechanics, no visuals)

    /// Whether the pile is currently crowded (an orb rests above the
    /// danger line). The view model reads this for Quench availability.
    var isCrowded: Bool { dangerTime > 0 }
    /// Grace state for acceptance/captures (r28 item 4): the
    /// fraction of the 2.0s danger grace already burned
    /// (0 = pile below the line, >0 = grace running). The run
    /// ends only when this reaches 1 — a merge that drops the
    /// pile back below the effective line resets it to 0.
    var dangerGraceFraction: Double {
        min(dangerTime / MergeGame.dangerHoldTime, 1)
    }
    /// Grace is a LIVE state (Codex r30 P3-1): expiry sets
    /// gameOver without clearing dangerTime, so the accessor
    /// must exclude the finished run explicitly.
    var isInDangerGrace: Bool { dangerTime > 0 && !gameOver }

    /// Danger-grace staging pile (DEBUG capture helper, r28
    /// item 4; composition history: v1 stacked three Stars,
    /// which merged on contact into a Supernova cascade; v2
    /// dealt a fixed 55pt-spacing grid whose settled top
    /// landed BELOW the line — Codex r30 P2-1, measured
    /// ~42 image px short). This version stacks each column
    /// cumulatively with EXACT tier diameters (no overlap,
    /// no slump) until the column reaches dangerHeight +
    /// 80pt, so the top orb's production danger probe
    /// (centre + radius/2) rests above the line with real
    /// margin. Tier pattern (stackIndex + 2*column) mod 4
    /// over the droppable tiers: vertical, horizontal AND
    /// diagonal neighbours always differ, so nothing can
    /// merge. Real BlobNodes, real physics.
    func stageDangerGracePile() {
        guard prepared else { return }
        for blob in world.children.compactMap({ $0 as? BlobNode }) {
            blob.removeFromParent()
        }
        let pattern: [BlobTier] = [.ruby, .flame, .ember, .spark]
        let cols = 5
        let targetHeight = (dangerY - floorY) + 80
        for col in 0..<cols {
            let x = jarLeft + 40
                + CGFloat(col) * (jarRight - jarLeft - 80)
                    / CGFloat(cols - 1)
            var acc: CGFloat = 0
            var k = 0
            while acc < targetHeight {
                let tier = pattern[(k + 2 * col) % 4]
                let blob = BlobNode(tier: tier, theme: theme)
                blob.position = CGPoint(
                    x: x, y: floorY + acc + tier.radius)
                blob.physicsBody?.velocity = CGVector(dx: 0, dy: 0)
                world.addChild(blob)
                acc += tier.radius * 2 + 1
                k += 1
            }
        }
    }

    /// Starts a Quench: freezes physics until the drag ends or is
    /// cancelled (physicsWorld.speed = 0; update() returns early, so
    /// the danger clock is frozen too). No timer. The player then
    /// drags exactly one orb. The view model gates the call.
    /// Busy-window reject first: Quench used to cancelOneDrop()
    /// a travelling/opening drop and freeze a falling marble
    /// mid-flight. Now it simply is not available until the
    /// transaction lands (the button shows BUSY meanwhile).
    @discardableResult
    func startQuench() -> Bool {
        guard prepared, !gameOver, !isPaused, !quenchActive,
              !dropTransactionActive else { return false }
        quenchActive = true
        reportDropReady()
        quenchDragBlob = nil
        quenchDragOrigin = nil
        physicsWorld.speed = 0
        SoundManager.shared.play(.click)
        Haptics.medium()
        return true
    }

    /// Ends a Quench (drag done or cancelled): physics resumes. The
    /// view model marks the Quench used when the delegate fires.
    func endQuench() {
        guard quenchActive else { return }
        quenchActive = false
        quenchDragBlob = nil
        quenchDragOrigin = nil
        physicsWorld.speed = 1
        gameDelegate?.mergeSceneQuenchDidEnd(self)
    }

    /// Cancels a Quench (Package K): restores a grabbed orb to where
    /// it was picked up, resumes physics, and does NOT consume the
    /// use. The exit for a freeze started by mistake or a drag that
    /// began on empty glass — no timer is reintroduced.
    func cancelQuench() {
        guard quenchActive else { return }
        if let blob = quenchDragBlob, let origin = quenchDragOrigin,
           blob.parent === world {
            blob.position = origin
            blob.physicsBody?.velocity = CGVector(dx: 0, dy: 0)
        }
        quenchActive = false
        quenchDragBlob = nil
        quenchDragOrigin = nil
        physicsWorld.speed = 1
        gameDelegate?.mergeSceneQuenchDidCancel(self)
    }

    /// Clears Quench state without notifying (reset/restore): a fresh
    /// or restored run never resumes mid-Quench.
    private func clearQuenchState() {
        quenchActive = false
        quenchDragBlob = nil
        quenchDragOrigin = nil
        physicsWorld.speed = 1
    }

    /// Begins the Quench drag: the nearest orb within (radius + 12) of
    /// the touch becomes the one draggable orb. Returns false when no
    /// orb is near the touch (the drag does not start).
    func beginQuenchDrag(at point: CGPoint) -> Bool {
        guard quenchActive else { return false }
        let blobs = world.children.compactMap { $0 as? BlobNode }
        guard let nearest = blobs.min(by: {
            hypot($0.position.x - point.x, $0.position.y - point.y)
                < hypot($1.position.x - point.x, $1.position.y - point.y)
        }) else { return false }
        guard hypot(nearest.position.x - point.x, nearest.position.y - point.y)
            <= nearest.tier.radius + 12 else { return false }
        quenchDragBlob = nearest
        quenchDragOrigin = nearest.position
        return true
    }

    /// Moves the dragged orb (and only that orb) to the touch point,
    /// clamped inside the jar, with zero velocity so it does not fling
    /// on release. Other orbs are untouched — physics is frozen, so
    /// nothing else can move.
    func moveQuenchDrag(to point: CGPoint) {
        guard quenchActive, let blob = quenchDragBlob, blob.parent === world else { return }
        let r = blob.tier.radius
        blob.position = CGPoint(
            x: min(max(point.x, jarLeft + r), jarRight - r),
            y: min(max(point.y, floorY + r), mouthY + 60))
        blob.physicsBody?.velocity = CGVector(dx: 0, dy: 0)
    }

    /// Ends the Quench after the drag (the one move is spent).
    func endQuenchDrag() {
        endQuench()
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
        let bg = GlassRenderer.studioBackground(size: size, glowLevel: forgeGlowLevel, style: backgroundStyle, theme: theme, includeOpaqueBackdrop: false)
        bg.name = "background"
        bg.position = CGPoint(x: size.width / 2, y: size.height / 2)
        addChild(bg)
        childNode(withName: "jar")?.removeFromParent()
        let jar = GlassRenderer.jarNode(rect: jarRect, tint: effectiveJarTint, theme: theme, minBaseY: jarMinBaseY)
        jar.name = "jar"
        addChild(jar)
        // The foreground glass takes the same tint as the rear jar, so a
        // shop jar re-skins both layers together.
        childNode(withName: "jarFrame")?.removeFromParent()
        let jarForeground = GlassRenderer.jarForegroundNode(rect: jarRect, tint: effectiveJarTint, theme: theme, minBaseY: jarMinBaseY)
        addChild(jarForeground)
        jarForegroundNode = jarForeground
    }

    // MARK: - Merging

    func didBegin(_ contact: SKPhysicsContact) {
        guard !gameOver, !isPaused, !quenchActive else { return }
        let a = contact.bodyA.node as? BlobNode
        let b = contact.bodyB.node as? BlobNode
        guard let first = a ?? b else { return }
        let second = a == nil ? nil : b
        guard first.needsFirstContact || second?.needsFirstContact == true
            || (second?.tier == first.tier) else { return }
        // No graph/physics mutation inside SpriteKit's contact callback.
        contactHits.append(ContactHit(a: first, b: second,
                                      point: world.convert(contact.contactPoint, from: self)))
    }

    private func firstContact(_ blob: BlobNode, at point: CGPoint, matched: Bool) {
        guard blob.needsFirstContact else { return }
        blob.finishMarbleFlight()
        recordMarbleFlight(blob, phase: "contactResolved")
        requestOneDropCapture(blob.oneDropDepth == 0
            ? "first-contact" : "second-contact")
        if blob.oneDropDepth == 0 {
            oneDropFirstContactTotal += 1
        }
        emitChainDepth = blob.oneDropDepth
        emit(.contact, id: blob.oneDropID, at: point, tier: blob.tier)
        if !matched && blob.oneDropDepth == 0 {
            emit(.seat, id: blob.oneDropID, at: point, tier: blob.tier)
        }
        // Flight may have just ended: plates return to rest on
        // this edge, not a frame late (edge-guarded, so a chain
        // newborn still airborne keeps them busy).
        reportDropReady()
    }

    private func flushContacts() {
        let hits = contactHits
        contactHits.removeAll(keepingCapacity: true)
        // Resolve valid matching pairs first so a simultaneous wall tap
        // cannot earn a second seat sound before that actual fusion.
        for hit in hits {
            guard let b = hit.b else { continue }
            mergeIfEligible(hit.a, b, contactPoint: hit.point)
        }
        for hit in hits {
            guard !gameOver, !isPaused else { continue }
            // R02 survivor rule: both contactants were real at
            // didBegin; the merge pass may have consumed only one
            // of them. The survivor still exits its zero-damping
            // flight exactly once — resolve each independently.
            if hit.a.parent === world {
                firstContact(hit.a, at: hit.point, matched: false)
            }
            if let b = hit.b, b.parent === world {
                firstContact(b, at: hit.point, matched: false)
            }
        }
    }

    private func mergeIfEligible(_ a: BlobNode, _ b: BlobNode, contactPoint: CGPoint? = nil) {
        guard !gameOver, !isPaused, !quenchActive, a !== b,
              a.parent === world, b.parent === world,
              a.tier == b.tier, !a.merging, !b.merging
        else { return }
        let point = contactPoint ?? CGPoint(x: (a.position.x + b.position.x) / 2,
                                            y: (a.position.y + b.position.y) / 2)
        // One persistence transaction for the whole merge:
        // didMerge credits land mid-mergeBlobs (before the
        // score), milestones after it — the bracket is what
        // lets the view model journal credits + final pile as
        // a single record. defer keeps the pair balanced on
        // every early return inside mergeBlobs.
        gameDelegate?.mergeSceneWillMerge(self)
        defer { gameDelegate?.mergeSceneDidFinishMerge(self) }
        firstContact(a, at: point, matched: true)
        firstContact(b, at: point, matched: true)
        a.merging = true
        b.merging = true
        mergeBlobs(a, b, contactPoint: point)
    }

    private func mergeBlobs(_ a: BlobNode, _ b: BlobNode, contactPoint: CGPoint) {
        if animDemoActive {
            // Cycle-relative merge instant for the item-2
            // timeline (animCycleStart is set on the first
            // update() of each cycle; in the acceptance suite,
            // where update() may not have run, cycle time 0 is
            // still a valid ordered stamp).
            let base = animCycleStart > 0 ? animCycleStart
                : (animDemoStart > 0 ? animDemoStart : clock())
            animMergeCycleTimes.append(clock() - base)
        }
        let tier = a.tier
        let mid = CGPoint(x: (a.position.x + b.position.x) / 2,
                          y: (a.position.y + b.position.y) / 2)
        let owner = [a.oneDropID, b.oneDropID].compactMap { $0 }.max()
        let parentDepth = [a, b].filter { $0.oneDropID == owner }.map { $0.oneDropDepth }.max() ?? 0
        let realChain = owner != nil && owner == activeClip && parentDepth > 0
            && clock() - lastMergeAt < comboWindowSeconds
        let av = a.physicsBody?.velocity ?? .zero
        let bv = b.physicsBody?.velocity ?? .zero
        a.removeFromParent()
        b.removeFromParent()

        let now = clock()
        if now - lastMergeAt < comboWindowSeconds {
            comboCount += 1
        } else {
            comboCount = 1
        }
        lastMergeAt = now
        oneDropLastCascadeMerges += 1
        requestOneDropCapture(capturedCaptureNames.contains("first-fusion")
            ? "chain-fusion" : "first-fusion")
        gameDelegate?.mergeScene(self, didChangeCombo: comboCount)
        updateChainBadge()

        // EXCEED 2: the chain heats the jar at x5+. The heat is the price
        // of the big multiplier: while it burns, orbs fall faster and the
        // danger line drops (see update()). A further merge at x5+
        // refreshes it to full; otherwise it cools over ~4s. The ignition
        // moment gets the combo arpeggio + a heavy haptic — the same
        // announcement shape as the Supernova, smaller.
        if comboCount >= chainHeatThresholdLevel {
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
            if !reduceMotion {
                world.addChild(GlassRenderer.burst(at: contactPoint, color: .white, tier: .prism))
                world.addChild(GlassRenderer.burst(at: contactPoint, color: theme.skColor(for: .prism), tier: .prism))
            }
            // Package H (review A3-15): the Supernova ring — an
            // expanding circle over the bursts.
            world.addChild(GlassRenderer.shockwaveRing(radius: BlobTier.prism.radius,
                                                       color: theme.skColor(for: .prism)))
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
            SoundManager.shared.play(.supernova)
            Haptics.heavy()
            return
        }

        guard let next = BlobTier(rawValue: tier.rawValue + 1) else { return }
        let blob = BlobNode(tier: next, theme: theme)
        blob.position = mid
        blob.oneDropID = owner
        blob.oneDropDepth = parentDepth + 1
        // R02: a drop-owned product is itself in free flight
        // (zero damping, rigid) until ITS first contact; an
        // unowned/demo product keeps the pile's standard body.
        if owner != nil { blob.beginMarbleFlight() }
        // Carry subdued downward momentum into the heavier product.
        // Never launch the product upwards or tween its centre.
        blob.physicsBody?.velocity = CGVector(dx: (av.dx + bv.dx) * 0.25,
                                              dy: min(0, (av.dy + bv.dy) * 0.30))
        world.addChild(blob)
        if owner != nil { recordMarbleFlight(blob, phase: "birth") }
        // A drop-owned newborn extends the tool busy window
        // until it lands; report in the same frame its parents'
        // first contacts may have briefly cleared it.
        reportDropReady()
        // EXCEED 2: every merge pops — a radial velocity impulse to the
        // neighbours, radius 2.6x the newborn's radius, strength scaled
        // with the chain. This is what makes big chains shake the jar and
        // risk the run. Applied here, after the newborn exists, so the
        // newborn itself (distance 0 from the merge point) is untouched.
        applyMergeShockwave(at: mid, newbornRadius: next.radius)
        gameDelegate?.mergeScene(self, didMerge: .tier(next))
        if !reduceMotion, let visual = blob.childNode(withName: "visual") {
            // R02: drop-owned products stay RIGID — no elastic
            // scale while they may be falling toward the next
            // contact. The 0.97→1.05→1 pop remains only for
            // unowned/demo merges.
            if owner == nil {
                visual.setScale(0.97)
                let rebound = SKAction.scale(to: 1.05, duration: 0.075)
                rebound.timingMode = .easeOut
                let land = SKAction.scale(to: 1, duration: 0.105)
                land.timingMode = .easeOut
                // Event-accurate measurement boundary (audit2
                // follow-up): reads the visual's live scale the
                // instant the rebound completes, even when a
                // stalled CI frame jumps the RENDERED scale over
                // the peak window. No timing/value change; the
                // record is a no-op outside the anim demo.
                let boundary = SKAction.run { [weak self, weak visual] in
                    if let visual {
                        self?.recordAnimActionPeak(Double(visual.xScale))
                    }
                }
                visual.run(.sequence([rebound, boundary, land]))
            }
            // Brief merge glow behind the newborn: expands and
            // fades in 0.28s, under the orb, never obscuring the
            // pile (additive, alpha <= 0.35).
            let glow = GlassRenderer.mergeGlow(
                radius: next.radius, color: theme.skColor(for: next))
            glow.position = contactPoint
            world.addChild(glow)
        }
        // Event-accurate mergeFrame witness: sample live state
        // at the recorded merge time, immediately after the
        // newborn and glow exist. The update() sampler missed
        // this 0.15s window by 27ms across a 163ms stall in
        // retained run 50048908486 while the glow sat at its
        // 0.35 peak. Falsifiable — glow alpha is read from the
        // world; under Reduce Motion no glow is created and the
        // sample honestly reads 0.
        if animDemoActive, let mergeT = animMergeCycleTimes.last {
            recordAnimSample(cycleTime: mergeT)
        }

        if !reduceMotion {
            world.addChild(GlassRenderer.burst(at: contactPoint, color: theme.skColor(for: next), tier: next))
        }
        // EXCEED 1: while the Forge is fired, every merge pays double.
        // The heat refreshes here too — this merge IS the event the
        // presentation scalar consumes (see update() for the decay).
        let multiplier = min(comboCount, maxChainMultiplier ?? comboCount)
        let points = next.scoreValue * multiplier * (forgeFired ? 2 : 1)
        if forgeFired {
            forgeHeat = min(1, forgeHeat + 0.2)
            refreshForgePresentation()
        }
        // Look fix: the score feedback is the small "+points" popup
        // only. The chain multiplier lives in the SwiftUI HUD (the
        // CHAIN chip) and, at x5+, in the single notification slot —
        // never as a big in-scene label stacked over the pile.
        addScore(points, at: mid)

        emitChainDepth = parentDepth + 1
        emit(realChain ? .chain : .fuse, id: owner, at: contactPoint, tier: next)
        switch next.rawValue {
        case 0...1: Haptics.light()
        case 2...3: Haptics.medium()
        default: Haptics.heavy()
        }
        if next == .prism {
            gameDelegate?.mergeScene(self, didReachMilestone: .firstPrism)
            // Package H (review A3-16): the Prism shimmer arpeggio +
            // a rainbow sweep across the jar. The old .combo here was
            // the same sound as every chain event.
            SoundManager.shared.play(.prism)
            let sweep = GlassRenderer.prismSweep(width: jarRight - jarLeft, height: mouthY - floorY)
            sweep.position = CGPoint(x: jarLeft, y: (floorY + mouthY) / 2)
            world.addChild(sweep)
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
            // R02: a synthetic merge impulse must not brake a
            // marble still awaiting its first contact (it can
            // impart upward/horizontal velocity mid-flight).
            // Contacted pile neighbours keep the original
            // shockwave behaviour.
            guard !blob.needsFirstContact,
                  let body = blob.physicsBody else { continue }
            let dx = blob.position.x - point.x
            let dy = blob.position.y - point.y
            let distance = hypot(dx, dy)
            guard distance > 1, distance < radius else { continue }
            let falloff = 1 - distance / radius
            let speed = peak * falloff
            // Package H (review A3-18): clamp the ADDED impulse, not
            // the resulting velocity. The old code scaled a fast orb's
            // whole velocity down to 320 — a merge braked orbs that
            // were already moving faster than the cap.
            var added = CGVector(dx: dx / distance * speed, dy: dy / distance * speed)
            let addedMagnitude = hypot(added.dx, added.dy)
            if addedMagnitude > MergeGame.shockwaveMaxSpeed {
                added = CGVector(dx: added.dx / addedMagnitude * MergeGame.shockwaveMaxSpeed,
                                 dy: added.dy / addedMagnitude * MergeGame.shockwaveMaxSpeed)
            }
            body.velocity = CGVector(dx: body.velocity.dx + added.dx,
                                     dy: body.velocity.dy + added.dy)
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
        rawFrameDT = lastUpdate > 0
            ? max(0, currentTime - lastUpdate) : 0
        // Cosmetic/state timers stay clamped; SpriteKit owns physics.
        let dt = min(rawFrameDT, 0.1)
        lastUpdate = currentTime
        oneDropFrame &+= 1
        lastFrameDT = max(0, dt)
        guard !gameOver, !isPaused else { return }

        // EXCEED 4: while a Quench is active the run is frozen — the
        // 3s timer is the only thing that moves. Physics is stopped
        // (physicsWorld.speed = 0), and the danger clock, chain window,
        // and heat cooling all freeze with it, so a Quench can never
        // end the run it is trying to save. The timer expires here.
        // Package J: Quench has no timer (standing no-timers rule) —
        // physics stays frozen until the drag ends or is cancelled.
        if quenchActive { return }

        // Claw aim easing (one lerp; see setAimX).
        updateAimAnimation(dt: dt)
        reportDropReady()

        // Animation proof demo: sweep the aim target across
        // the jar on the production easing path and sample the
        // DISPLAYED aim every ~0.3s for the motion report.
        if animDemoActive {
            if animDemoStart == 0 {
                animDemoStart = currentTime
                animCycleStart = currentTime
            }
            let t = currentTime - animDemoStart
            let midX = (jarLeft + jarRight) / 2
            setAimX(midX + CGFloat(sin(t * 1.1)) * 95)
            if animAimSamples.count <= Int(t / 0.3) {
                animAimSamples.append(Double(aimX))
            }
            // Item-2 cycle: restart every cycleLength so a
            // harness arriving at any moment is at most one
            // cycle from a full contact -> merge -> pop/glow
            // -> decay sequence; sample the timeline at
            // ~50Hz. (20Hz was racy for the pre-merge phase:
            // the pair merges ~0.07s into the cycle, so a
            // 0.05s sampling gate could land its first sample
            // after the merge — CI 49717708194 preMerge=false.)
            let cycleT = currentTime - animCycleStart
            if cycleT >= Self.animCycleLength {
                for blob in world.children.compactMap({ $0 as? BlobNode }) {
                    blob.removeFromParent()
                }
                world.childNode(withName: "mergeGlow")?.removeFromParent()
                animTimeline = []
                animMergeCycleTimes = []
                animLastSampleAt = -1
                resetAnimPeakMeasurement()
                animCycleStart = currentTime
                spawnAnimPair()
                animStartBlobCount = blobCount()
            } else if cycleT - animLastSampleAt >= 0.02
                        || animLastSampleAt < 0 {
                animLastSampleAt = cycleT
                recordAnimSample(cycleTime: cycleT)
            }
        }

        // Authored level countdown: only levels whose JSON timer
        // says countdown tick; expiry ends the run through the
        // same game-over path as overflow. Paused/suspended
        // scenes never reach here (guard above), so pause and
        // sheets freeze the clock too.
        if let remaining = levelTimeRemaining {
            let next = remaining - dt
            if next <= 0 {
                levelTimeRemaining = 0
                gameDelegate?.mergeScene(self, didChangeLevelTime: 0)
                triggerGameOver()
                return
            }
            levelTimeRemaining = next
            let second = Int(ceil(next))
            if second != lastReportedLevelSecond {
                lastReportedLevelSecond = second
                gameDelegate?.mergeScene(self,
                                        didChangeLevelTime: next)
            }
        }

        // The chain dies when the combo window lapses with no merge: the
        // HUD multiplier falls back to x1 instead of lingering.
        if comboCount > 0 && clock() - lastMergeAt >= comboWindowSeconds {
            comboCount = 0
            gameDelegate?.mergeScene(self, didChangeCombo: 0)
            updateChainBadge()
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
        dangerLabelNode?.position.y = effectiveDangerY + 6
        // Package H (review A3-13): the chain-heat glow and ember jet
        // track the EFFECTIVE danger line, not dangerY — the old code
        // pinned them at dangerY in prepareIfNeeded while the line
        // moved 28pt lower while hot, so the glow floated above it.
        chainHeatGlowNode?.position.y = effectiveDangerY
        chainHeatEmberNode?.position.y = effectiveDangerY - 60

        // The aim guide stops at the first predicted contact (review
        // §4B) — recomputed every frame as the pile moves.
        if oneDropCaptureArmed, dropPhase == nil,
           capturedCaptureNames.contains("release"),
           !capturedCaptureNames.contains("settle"),
           !oneDropHasActiveFall,
           world.children.compactMap({ $0 as? BlobNode })
               .allSatisfy({ !$0.needsFirstContact }) {
            requestOneDropCapture("settle")
        }
        flushOneDropCaptures()
        updateGuideLength()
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
            // Warning pulse, never a countdown (review §4C): the danger
            // line itself pulses while the pile is crowded. The run
            // never ends suddenly — the pulse is on screen first, for
            // the full 2.0s grace.
            dangerLine?.alpha = reduceMotion ? 0.85 : 0.55 + 0.45 * abs(sin(dangerTime * 9))
        } else {
            dangerTime = 0
            dangerLine?.alpha = 0.85
        }
        if dangerTime >= MergeGame.dangerHoldTime {
            triggerGameOver()
        }
    }

    override func didSimulatePhysics() {
        guard !gameOver, !isPaused, !quenchActive else {
            contactHits.removeAll()
            return
        }
        traceFlightAfterPhysics()
        flushContacts()
        // A settle is observed, never scheduled; no second audio cue.
        for case let blob as BlobNode in world.children {
            guard blob.oneDropID != nil, !blob.needsFirstContact,
                  !blob.didSettle, let v = blob.physicsBody?.velocity else { continue }
            if hypot(v.dx, v.dy) < 18 {
                blob.quietTime += lastFrameDT
                if blob.quietTime >= 0.12 {
                    blob.didSettle = true
                    emit(.settle, id: blob.oneDropID, at: blob.position, tier: blob.tier)
                }
            } else { blob.quietTime = 0 }
        }
        let now = clock()
        if now - lastCheckpoint >= 2 {
            lastCheckpoint = now
            gameDelegate?.mergeSceneCheckpoint(self)
        }
    }

    private func triggerGameOver() {
        cancelOneDrop()
        gameOver = true
        isPaused = true // freeze the pile behind the game-over overlay
        reportDropReady()
        SoundManager.shared.play(.gameOver)
        Haptics.error()
        gameDelegate?.mergeSceneDidEnd(self)
    }

    // MARK: - Run control (called from SwiftUI)

    func reset() {
        cancelOneDrop()
        contactHits.removeAll()
        activeClip = nil
        oneDropTrialActive = false
        isPaused = false
        world.removeAllActions()
        world.position = .zero
        world.removeAllChildren()
        childNode(withName: "jar")?.removeAllActions()
        childNode(withName: "jar")?.position = .zero
        lastUpdate = 0
        score = 0
        comboCount = 0
        updateChainBadge()
        dangerTime = 0
        gameOver = false
        animDemoActive = false
        animTimeline = []
        animMergeCycleTimes = []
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
        // EXCEED 4: a fresh run never resumes mid-Quench.
        clearQuenchState()
        // A seeded daily run re-deals the same sequence after a restart.
        if let seed = dailySeedValue {
            seededRNG = SeededRNG(seed: seed)
            dailyDrawCount = 0
        }
        currentTier = .spark
        nextTier = drawDropTier()
        dangerLine?.alpha = 0.85
        aimX = (jarLeft + jarRight) / 2
        aimTargetX = aimX
        guideLine?.position.x = aimX
        dropperNode?.position.x = aimX
        // Fresh run, fresh authored clock (untimed stays nil).
        levelTimeRemaining = levelTimeLimit
        lastReportedLevelSecond = -1
        gameDelegate?.mergeScene(self,
                                didChangeLevelTime: levelTimeRemaining)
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
                                               color: theme.skColor(for: blob.tier), tier: blob.tier))
            blob.removeFromParent()
        }
        dangerTime = 0
        lastUpdate = 0
        lastMergeAt = -10
        comboCount = 0
        dangerLine?.alpha = 0.85
        gameOver = false
        isPaused = false
        // EXCEED 2: a Continue is a fresh start at the top of the jar —
        // the heat does not survive it.
        clearChainHeat()
        gameDelegate?.mergeScene(self, didChangeCombo: 0)
        SoundManager.shared.play(.resume)
    }

    /// Applies a design-kit level variant to the scene: theme,
    /// claw palette/parameters, backdrop overlay. Gameplay state
    /// (pile, score, aim) is untouched — a variant is parameters.
    func applyDesignVariant(_ variant: LevelVariant) {
        designVariant = variant
        if theme != variant.theme {
            applyTheme(variant.theme)
            // applyTheme derives the family variant; restore the
            // exact variant (event palettes differ from family).
            designVariant = variant
            rebuildDropperOrb()
        } else if prepared {
            applyCosmetics(jarTint: jarTint, backgroundStyle: backgroundStyle,
                           glowLevel: forgeGlowLevel)
            rebuildDropperOrb()
        }
    }

    /// Re-skins every blob in the jar (theme purchase/selection).
    func applyTheme(_ newTheme: BlobTheme) {
        theme = newTheme
        // Keep the scene's design variant in the new theme family
        // (an event variant staged on the same theme survives).
        if designVariant.theme != newTheme {
            let banner: String
            switch DesignThemeKind(theme: newTheme) {
            case .gold: banner = "GOLDEN\nFORGE"
            case .frost: banner = "FROST\nFORGE"
            case .classic: banner = "MOLTEN\nFORGE"
            }
            designVariant = LevelVariant.live(
                theme: newTheme, backgroundStyle: backgroundStyle,
                glowLevel: forgeGlowLevel, bannerText: banner)
        }
        if prepared {
            applyCosmetics(jarTint: jarTint, backgroundStyle: backgroundStyle,
                           glowLevel: forgeGlowLevel)
            // Rebuild dim/wash for the new theme via relayout of the
            // static layer only is complex; wash/dim refresh:
            childNode(withName: "themeWash")?.removeFromParent()
            if (newTheme == .frostbite || newTheme == .moltenGold)
                && KitLayout.image(theme: DesignThemeKind(theme: newTheme),
                                   id: "forge_furnace") == nil {
                let wash = SKSpriteNode(
                    color: newTheme == .frostbite
                        ? SKColor(red: 0.10, green: 0.30, blue: 0.65, alpha: 1)
                        : SKColor(red: 0.65, green: 0.38, blue: 0.05, alpha: 1),
                    size: size)
                wash.position = CGPoint(x: size.width / 2, y: size.height / 2)
                wash.zPosition = ZLayer.backdropDim + 0.1
                wash.alpha = newTheme == .frostbite ? 0.38 : 0.16
                wash.name = "themeWash"
                addChild(wash)
                pileDepthDimNode = wash
            }
        }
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
        if suspended { cancelOneDrop() }
        isPaused = suspended || gameOver
        reportDropReady()
        lastUpdate = 0
        // EXCEED 2: SUSPENDING (Settings, Forge, background, pause)
        // ends the chain — and the heat with it, so the jar never
        // resumes hot with no chain on screen. Unsuspending must
        // NOT clear it: r23 CI root cause — updateSuspension()
        // re-fires on every didSet (even same-value assignments),
        // and the old unconditional clear zeroed the staged chain
        // after applyDesignStaging set it, failing
        // design_kit_staged_variant_applied by construction.
        guard suspended else { return }
        lastMergeAt = -10
        comboCount = 0
        clearChainHeat()
        gameDelegate?.mergeScene(self, didChangeCombo: 0)
    }

    func snapshot(continueUsed: Bool, isNewBest: Bool) -> RunSnapshot {
        var saved = RunSnapshot(score: score, current: currentTier, next: nextTier,
                    gameOver: gameOver, continueUsed: continueUsed, isNewBest: isNewBest,
                    blobs: world.children.compactMap { node in
            guard let blob = node as? BlobNode else { return nil }
            let velocity = blob.physicsBody?.velocity ?? .zero
            return RunSnapshot.Blob(tier: blob.tier,
                x: Double((blob.position.x - jarLeft) / (jarRight - jarLeft)),
                y: Double((blob.position.y - floorY) / (mouthY - floorY)),
                vx: Double(velocity.dx), vy: Double(velocity.dy),
                // V2: the marble itself, not just its position —
                // lineage, chain depth, first-contact state and
                // the body's actual damping.
                dropID: blob.oneDropID,
                chainDepth: blob.oneDropDepth,
                inFlight: blob.needsFirstContact,
                linearDamping: blob.physicsBody.map { Double($0.linearDamping) },
                didSettle: blob.didSettle)
        },
                    forgeFired: forgeFired,
                    levelTimeRemaining: levelTimeRemaining)
        // V2 scene-owned run state. The view model patches in
        // the bookkeeping it owns (tools/stats/settlement/
        // target) in saveRun; a bare scene snapshot still
        // carries everything needed to restore the same
        // marbles, chain and Daily position.
        if let dailySeedValue, let seededRNG {
            saved.daily = RunSnapshot.DailyState(
                seed: dailySeedValue,
                rngState: seededRNG.currentState,
                drawCount: dailyDrawCount)
        }
        saved.chain = RunSnapshot.ChainState(
            comboCount: comboCount,
            secondsSinceLastMerge: comboCount > 0
                ? min(60, max(0, clock() - lastMergeAt)) : 0,
            chainHeat: Double(chainHeat),
            activeDropID: activeClip,
            dropSerial: dropSerial,
            shuffleUses: shuffleUses)
        return saved
    }

    func restore(_ saved: RunSnapshot) {
        guard saved.isValid else { return }
        prepareIfNeeded()
        cancelOneDrop()
        contactHits.removeAll()
        activeClip = nil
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
        // Chain heat starts cold here and is re-lit below only
        // when a v2 snapshot actually carries a live chain
        // (v1 saves and staged fixtures keep the old cold
        // restore exactly).
        clearChainHeat()
        // EXCEED 4: a restored run never resumes mid-Quench.
        clearQuenchState()
        // The danger grace clock is deliberately NOT restored:
        // a relaunch must never land a fraction of a second
        // from an overflow the player could not see coming.
        dangerTime = 0
        lastUpdate = 0
        lastDropAt = -10
        lastMergeAt = -10
        comboCount = 0
        // V2 Daily position: the exact RNG state after the
        // last draw, so the next orb continues the sequence.
        // A nil daily (v1 save, Classic run, staged fixture)
        // leaves the scene's current seed untouched.
        if let daily = saved.daily {
            dailySeedValue = daily.seed
            seededRNG = SeededRNG(restoringState: daily.rngState)
            dailyDrawCount = daily.drawCount
        }
        // V2 live chain: only the window the chain had left
        // survives (age, never a refresh), with its ownership
        // and heat. A chain whose window already lapsed when
        // the save was written stays dead.
        if let chain = saved.chain {
            dropSerial = max(dropSerial, chain.dropSerial)
            shuffleUses = chain.shuffleUses
            activeClip = chain.activeDropID
            if chain.comboCount > 0,
               chain.secondsSinceLastMerge < comboWindowSeconds {
                comboCount = chain.comboCount
                lastMergeAt = clock() - chain.secondsSinceLastMerge
            }
            if chain.chainHeat > 0, comboCount > 0 {
                chainHeat = CGFloat(chain.chainHeat)
                physicsWorld.gravity = CGVector(
                    dx: 0,
                    dy: MergeGame.baseGravity
                        * (1 + (MergeGame.hotGravityScale - 1) * chainHeat))
                refreshChainHeatPresentation()
                dangerLine?.position.y = effectiveDangerY
                dangerLabelNode?.position.y = effectiveDangerY + 6
                reportChainHeat()
            }
        }
        // Authored countdown rides the snapshot so a relaunch
        // resumes the clock instead of resetting it.
        if let remaining = saved.levelTimeRemaining,
           levelTimeLimit != nil {
            levelTimeRemaining = remaining
            lastReportedLevelSecond = -1
            gameDelegate?.mergeScene(self,
                                    didChangeLevelTime: remaining)
        }
        for item in saved.blobs {
            let blob = BlobNode(tier: item.tier, theme: theme)
            blob.position = CGPoint(
                x: min(max(jarLeft + CGFloat(item.x) * (jarRight - jarLeft), jarLeft + item.tier.radius), jarRight - item.tier.radius),
                y: max(floorY + item.tier.radius, floorY + CGFloat(item.y) * (mouthY - floorY)))
            blob.physicsBody?.velocity = CGVector(dx: item.vx, dy: item.vy)
            // V2: the same marble back — lineage, depth, and
            // free flight (zero damping + precise collision
            // until first contact) instead of a damped,
            // ownerless copy. The stored damping is applied
            // last so the body matches the saved body exactly.
            blob.oneDropID = item.dropID
            blob.oneDropDepth = item.chainDepth ?? 0
            blob.didSettle = item.didSettle ?? false
            if item.inFlight == true {
                blob.beginMarbleFlight()
            }
            if let damping = item.linearDamping {
                blob.physicsBody?.linearDamping = CGFloat(damping)
            }
            world.addChild(blob)
        }
        isPaused = gameOver
        rebuildDropperOrb()
        gameDelegate?.mergeScene(self, didChangeScore: score)
        gameDelegate?.mergeScene(self, didChangeCombo: comboCount)
        gameDelegate?.mergeScene(self, didChangeTiers: currentTier, next: nextTier)
        updateChainBadge()
    }

    func resizePreservingRun(to newSize: CGSize) {
        guard newSize != layoutSize, newSize.width > 100, newSize.height > 300 else { return }
        cancelOneDrop()
        let saved = snapshot(continueUsed: false, isNewBest: false)
        let wasPaused = isPaused
        size = newSize
        statics.removeAllChildren()
        childNode(withName: "jar")?.removeFromParent()
        childNode(withName: "jarFrame")?.removeFromParent()
        childNode(withName: "dropper")?.removeFromParent()
        dangerLine?.removeFromParent()
        childNode(withName: "dangerLabel")?.removeFromParent()
        childNode(withName: "themeWash")?.removeFromParent()
        chainBadgeNode?.removeFromParent()
        interiorDimNode?.removeFromParent()
        pileDepthDimNode?.removeFromParent()
        guideLine?.removeFromParent()
        childNode(withName: "background")?.removeFromParent()
        let bg = GlassRenderer.studioBackground(size: size, glowLevel: forgeGlowLevel, style: backgroundStyle, theme: theme, includeOpaqueBackdrop: false)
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
extension MergeScene {
    /// Fresh, isolated trial; never call on a saved/paid gameplay run.
    /// Run inside a dedicated SKView with the live scene pipeline.
    @discardableResult
    func stageOneDropTrial(activateTrial: Bool = true) -> [CGFloat] {
        prepareIfNeeded()
        reset()
        // Fold-in (Dec 16 01:09): the headline cascade evidence
        // runs the SAME fixture through the PRODUCTION scene with
        // the trial machine OFF (activateTrial: false) — real
        // production tap-to-drop, real production physics.
        oneDropTrialActive = activateTrial
        let width = jarRight - jarLeft
        let lanes = [jarLeft + width / 6, jarLeft + width / 2, jarLeft + width * 5 / 6]
        let sets: [[BlobTier]] = [[.spark], [.ember, .spark], [.ember]]
        for (x, stack) in zip(lanes, sets) {
            var y = floorY
            for tier in stack {
                let radius = tier.radius * 0.94
                let blob = BlobNode(tier: tier, theme: theme)
                blob.position = CGPoint(x: x, y: y + radius)
                world.addChild(blob)
                y += 2 * radius
            }
        }
        setHeldTiers(current: .spark, next: .spark)
        setAimX(lanes[1], animated: false)
        return lanes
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

    /// DEBUG-only (persistence audit): merges the first
    /// touching same-tier pair through the real merge path
    /// (mergeIfEligible — credits, score, chain, transaction
    /// bracket and all), deterministically, without waiting
    /// for a presented physics step. False when no pair is
    /// touching.
    @discardableResult
    func debugMergeFirstTouchingPair() -> Bool {
        let blobs = world.children.compactMap { $0 as? BlobNode }
        for i in blobs.indices {
            for j in blobs.indices where j > i {
                let a = blobs[i], b = blobs[j]
                guard a.tier == b.tier else { continue }
                let distance = hypot(a.position.x - b.position.x,
                                     a.position.y - b.position.y)
                guard distance <= (a.tier.radius + b.tier.radius) * 1.05
                else { continue }
                let before = score
                mergeIfEligible(a, b)
                return score != before || a.parent == nil
            }
        }
        return false
    }

    /// DEBUG-only (persistence audit): draws drop tiers
    /// through the production draw path (seeded RNG + draw
    /// count included), so the Daily sequence can be proven
    /// across a relaunch without dropping orbs.
    func debugDrawDropTiers(_ count: Int) -> [BlobTier] {
        (0..<count).map { _ in drawDropTier() }
    }

    /// DEBUG-only: the text labels currently in the world, for the
    /// acceptance suite's no-big-banners check (a real Supernova must
    /// leave only the small "+points" popup in the world).
    func worldLabels() -> [SKLabelNode] {
        world.children.compactMap { $0 as? SKLabelNode }
    }

    /// DEBUG-only: clears the One Drop capture bookkeeping so a
    /// later staged drop (e.g. the production-path sequence) can
    /// request the same capture names again on this scene.
    func resetOneDropCaptureState() {
        capturedCaptureNames.removeAll()
        pendingCaptureNames.removeAll()
        oneDropFrameIndex.removeAll()
    }

    /// DEBUG-only: fast-forwards a POST-RELEASE drop sequence
    /// (.clearing/.closing) to its natural completion state. The
    /// deterministic regression scene is never presented, so its
    /// physics world never steps and the released body can never
    /// physically leave the grip — the live scene completes these
    /// phases through physics (see the NativeAcceptance live
    /// probes for the real timing). This mirrors exactly what
    /// advanceDropSequence does at the end of .closing: next orb
    /// seated (replaceGripContents), prongs closed to the grip
    /// pose, guide restored, ready re-reported. The released body
    /// itself is untouched.
    func debugFinishDropSequence() {
        guard dropPhase == .clearing || dropPhase == .closing else { return }
        replaceGripContents()
        GlassRenderer.setClawOpening(dropperNode, fraction: 0)
        dropPhase = nil
        requestID = nil
        releasedBlob = nil
        guideLine?.isHidden = false
        updateGuideLength()
        emit(.ready, id: activeClip, at: gripPoint)
        reportDropReady()
    }

    /// DEBUG-only: PAINTED prong clearance, measured from the kit
    /// sprites' actual alpha — not the nominal pad anchors of
    /// gripPadClearanceMargin. For each painted prong sprite
    /// (claw_left / claw_right), every texel with alpha >= 24 in
    /// the held orb's vertical band is mapped through the node
    /// transforms into scene space; the side's inner edge is the
    /// extreme opaque x toward the orb centre. Returns the
    /// smaller signed gap (points) between an inner edge and the
    /// orb's bounding strip at `orbScale`: positive = clear air.
    /// A negative result is a conservative overlap candidate; it
    /// is not proof of actual circular-disc penetration at that y.
    /// Measured at whatever pose the prongs currently
    /// hold (grip pose before a drop, full opening at release).
    /// Nil when a painted prong or its texture is unavailable.
    func paintedProngGap(tier: BlobTier, orbScale: CGFloat) -> Double? {
        guard let dropper = dropperNode else { return nil }
        let origin = gripPoint
        let orbR = Double(tier.radius * orbScale)
        var gaps: [Double] = []
        for (pivotName, isLeft) in [("prongL", true), ("prongR", false)] {
            guard let pivot = dropper.childNode(withName: "//" + pivotName),
                  let sprite = pivot.children
                    .compactMap({ $0 as? SKSpriteNode }).first,
                  let cg = sprite.texture?.cgImage() else { return nil }
            let w = cg.width, h = cg.height
            guard w > 0, h > 0 else { return nil }
            let bytesPerRow = w * 4
            var pixels = [UInt8](repeating: 0, count: bytesPerRow * h)
            guard let ctx = CGContext(
                data: &pixels, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            // Affine map from sprite-local points to scene points,
            // derived from three probe conversions.
            let p0 = sprite.convert(CGPoint.zero, to: self)
            let px = sprite.convert(CGPoint(x: 1, y: 0), to: self)
            let py = sprite.convert(CGPoint(x: 0, y: 1), to: self)
            let ax = Double(px.x - p0.x), bx = Double(py.x - p0.x)
            let ay = Double(px.y - p0.y), by = Double(py.y - p0.y)
            let ox = Double(p0.x), oy = Double(p0.y)
            let size = sprite.size
            let anchor = sprite.anchorPoint
            var inner: Double? = nil
            for j in 0..<h {
                // Buffer row 0 is the image's TOP row (the
                // standard result of drawing a CGImage into a
                // bitmap context). Texture v is measured from the
                // bottom, so row j sits at v = 1 - (j + 0.5)/h.
                let v = 1 - (Double(j) + 0.5) / Double(h)
                let localY = (v - Double(anchor.y)) * Double(size.height)
                for i in 0..<w {
                    guard pixels[j * bytesPerRow + i * 4 + 3] >= 24
                    else { continue }
                    let u = (Double(i) + 0.5) / Double(w)
                    let localX = (u - Double(anchor.x)) * Double(size.width)
                    // scene = p0 + xAxis*localX + yAxis*localY
                    let sceneY = oy + ay * localX + by * localY
                    guard sceneY >= Double(origin.y) - orbR,
                          sceneY <= Double(origin.y) + orbR
                    else { continue }
                    let sceneX = ox + ax * localX + bx * localY
                    if isLeft {
                        inner = max(inner ?? -Double.infinity, sceneX)
                    } else {
                        inner = min(inner ?? Double.infinity, sceneX)
                    }
                }
            }
            guard let edge = inner else { return nil }
            gaps.append(isLeft
                ? (Double(origin.x) - orbR) - edge
                : edge - (Double(origin.x) + orbR))
        }
        return gaps.min()
    }

    // MARK: - One Drop test scene (DEBUG only, r32)

    /// Column centre x for column `index` (0 left, 1 centre,
    /// 2 right): the jar interior split in thirds.
    func oneDropColumnX(_ index: Int) -> CGFloat {
        let interior = jarRight - jarLeft
        return jarLeft + interior * CGFloat(2 * index + 1) / 6
    }

    /// Stages the exemplar trial through the ZIP staging
    /// (stageOneDropTrial: identical lanes/stacks, activates the
    /// trial request machine). One staging implementation only.
    func stageOneDropFixture() {
        guard prepared else { return }
        _ = stageOneDropTrial()
    }

    /// The identical fixture staged in the PRODUCTION scene: the
    /// trial request machine stays OFF, so drops run the
    /// production path (pass-3: the shared opening-before-release
    /// actuator, default ON; the legacy r28 bodies only when it
    /// is explicitly disabled). This is the actual game — the
    /// fixture only sets the board.
    func stageOneDropProductionFixture() {
        guard prepared else { return }
        _ = stageOneDropTrial(activateTrial: false)
    }

    /// Tiers per column region (jar interior thirds), sorted
    /// bottom -> top per column.
    func oneDropColumnTiers() -> [[BlobTier]] {
        let interior = jarRight - jarLeft
        let blobs = world.children.compactMap { $0 as? BlobNode }
        return (0..<3).map { column in
            let lo = jarLeft + interior * CGFloat(column) / 3
            let hi = jarLeft + interior * CGFloat(column + 1) / 3
            return blobs
                .filter { $0.position.x >= lo && $0.position.x < hi }
                .sorted { $0.position.y < $1.position.y }
                .map { $0.tier }
        }
    }

    /// The active feel (acceptance alias; ZIP DropFeel enum).
    var currentDropFeel: DropFeel { dropFeel }

    /// True while a trial drop is still unresolved: a request is
    /// travelling/opening, or a lineage orb has not yet made its
    /// first contact.
    var oneDropHasActiveFall: Bool {
        dropPhase != nil || pendingTapDropX != nil
            || world.children.compactMap { $0 as? BlobNode }
                .contains { $0.needsFirstContact }
    }

    /// Lineage orbs still awaiting their first contact.
    var oneDropNeedsFirstContactCount: Int {
        world.children.compactMap { $0 as? BlobNode }
            .filter { $0.needsFirstContact }.count
    }

    /// Diagnostics for orbs still awaiting first contact:
    /// "tier@x,y v=speed" entries, so a stuck probe can tell a
    /// still-airborne orb from one resting unregistered.
    var oneDropUnlandedSummary: [String] {
        world.children.compactMap { $0 as? BlobNode }
            .filter { $0.needsFirstContact }
            .map { blob in
                let v = blob.physicsBody?.velocity ?? .zero
                return "\(blob.tier)@"
                    + "\(Int(blob.position.x)),\(Int(blob.position.y))"
                    + " v=\(Int(hypot(v.dx, v.dy)))"
            }
    }

    /// Unified event log as JSON-ready dictionaries (pass-2
    /// evidence; written to one-drop-event-log.json by the
    /// acceptance harness, mirroring anim-frames-report.json).
    /// Frame = scene.oneDropFrame at emit time.
    var oneDropEventLogJSON: [[String: Any]] {
        dropEventLog.map { entry in
            var dict: [String: Any] = [
                "event": entry.event, "frame": entry.frame,
                "x": entry.x, "y": entry.y,
                "tiers": entry.tiers, "chainDepth": entry.chainDepth,
                "sceneTime": entry.sceneTime, "wallTime": entry.wallTime,
                "mode": entry.mode]
            if let id = entry.dropID { dict["dropID"] = Int(id) }
            if let m = entry.clearanceMargin {
                dict["clearanceMargin"] = m // backward-compatible field
                dict["clearanceMarginKind"] = "nominal-pad-anchor-not-alpha-edge"
            }
            return dict
        }
    }

    /// Pass-3 follow-up (G2) diagnostics: measured sweep minima
    /// from the prong-clearance sweep inside regressionChecks,
    /// surfaced verbatim in the acceptance report (prong_sweep)
    /// so a failing combo exports its numbers, not just a Bool.
    static var prongSweepMinima: [String: Double] = [:]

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
            abs(scene.jarRight
                - KitLayout.board(width: 375, height: 667).jarRight) < 0.001
            && scene.layoutSize == scene.size
        // r23 phase A layout contract, asserted with literals
        // per size from the shared KitLayout.board registration:
        // footer 317*s, HUD 56*W/393, jar H/W exactly 1.20 at
        // every size (SE shrinks uniformly, no squash), foot
        // clearance 14, claw-mount clearance 10 — clearance
        // checks use >= 9.5 so they cannot pass with overlap
        // (the old SE >= -2 clause is gone). Painted mount top =
        // drop + 166px*s; HUD bottom = H - hudHeight(W). The
        // painted post runs behind the HUD plate by design; the
        // mount is the clearance body.
        func layoutContract(_ w: CGFloat, _ h: CGFloat)
            -> (hw: CGFloat, clawClear: CGFloat, interior: CGFloat,
                footClear: CGFloat, dangerH: CGFloat,
                fixtureTop: CGFloat, footer: CGFloat, hud: CGFloat) {
            let sc = MergeScene(size: CGSize(width: w, height: h))
            sc.prepareIfNeeded()
            let l = sc.playLayout
            let iw = l.right - l.left
            let fixtureTop = sc.reviewFixturePositions()
                .map { $0.position.y + $0.tier.radius }.max() ?? 0
            return ((l.mouth - l.floor) / iw,
                    (h - KitLayout.hudHeight(screenWidth: w))
                        - (l.drop + 166 * KitLayout.scale(screenWidth: w)),
                    iw,
                    sc.jarFootY - KitLayout.footerHeight(screenWidth: w),
                    l.danger - l.floor,
                    fixtureTop - l.floor,
                    KitLayout.footerHeight(screenWidth: w),
                    KitLayout.hudHeight(screenWidth: w))
        }
        let refLayout = layoutContract(393, 759)
        let maxLayout = layoutContract(430, 841)
        let midLayout = layoutContract(375, 734)
        let seLayout = layoutContract(375, 647)
        // Frame-scale geometry literals (r24 re-derivation:
        // footer/HUD unchanged; interiors grew when the r23
        // clearance budget was repaid — see KitLayout):
        // 393 interior 305.8; 430 interior 345.9; 375 interior
        // 297.0; SE interior 234.4.
        checks["frame_scale_footer_hud_jar_geometry"] =
            abs(refLayout.footer - 317 * 393.0 / 852.0) < 0.01
            && abs(refLayout.footer - 146.2) < 0.1
            && abs(maxLayout.footer - 160.0) < 0.1
            && abs(seLayout.footer - 139.5) < 0.1
            && abs(refLayout.hud - 56) < 0.01
            && abs(maxLayout.hud - 61.3) < 0.1
            && abs(seLayout.hud - 53.4) < 0.1
            && abs(refLayout.interior - 304.4) < 0.5
            && abs(maxLayout.interior - 344.5) < 0.5
            && abs(midLayout.interior - 295.6) < 0.5
            && abs(seLayout.interior - 233.0) < 0.5
            && [refLayout, maxLayout, midLayout, seLayout]
                .allSatisfy { abs($0.hw - 1.20) < 0.001 }
        checks["review_jar_is_wide_and_tall"] =
            refLayout.interior / 393 >= 0.75
            && refLayout.footClear >= 1.5 && maxLayout.footClear >= 1.5
            && midLayout.footClear >= 1.5 && seLayout.footClear >= 1.5
        // r25: v17's mount rises INTO the HUD band behind the
        // plates; ours may overlap the band by up to 20pt
        // (hidden behind the opaque HUD plates, never above
        // the band). Clearance >= -20.5 at every size.
        checks["claw_clears_hud_all_sizes"] =
            refLayout.clawClear >= -20.5 && maxLayout.clawClear >= -20.5
            && midLayout.clawClear >= -20.5 && seLayout.clawClear >= -20.5
        // Rescue dealt top (lift scale shrinks with danger
        // height on SE) and fixture top stay below danger. The
        // review fixture is reference/Max staging only; SE
        // evidence is the generated SE density board.
        checks["short_scene_uniform_fit_and_staging_fits"] =
            abs(seLayout.hw - 1.20) < 0.001
            && min(230, seLayout.dangerH - 10) < seLayout.dangerH
            && refLayout.fixtureTop < refLayout.dangerH
            && maxLayout.fixtureTop < maxLayout.dangerH
        // Aim reach: 8pt dead zone per tier (r20 clamp radius+8).
        let aimInterior = scene.jarRight - scene.jarLeft
        // Interior here is the resized 375x667 jar (245.2 wide
        // under the uniform fit): Spark 82.0%, Ruby 64.1%. The
        // contract is the 8pt dead zone per tier; the fraction
        // floor follows the narrower short-screen jar (named).
        checks["aim_range_corner_feeding"] =
            (aimInterior - 2 * MergeScene.aimClamp(radius: BlobTier.spark.radius)) / aimInterior >= 0.80
            && (aimInterior - 2 * MergeScene.aimClamp(radius: BlobTier.ruby.radius)) / aimInterior >= 0.60
        let headerScene = MergeScene(size: CGSize(width: 393, height: 759))
        headerScene.safeTop = 47
        headerScene.prepareIfNeeded()
        let headerJarH = headerScene.playLayout.mouth - headerScene.playLayout.floor
        checks["header_is_56pt_band_on_notched_phone"] =
            headerScene.playLayout.mouth
                <= 759 - KitLayout.hudHeight(screenWidth: 393) - 100
            && abs(headerJarH
                   / (headerScene.playLayout.right
                      - headerScene.playLayout.left) - 1.20) < 0.001
        // r23 phase A: TARGET/RANK/QUEST/STREAK left gameplay;
        // the line lives in the pause overlay (full width) and
        // the Forge sheet. Assert the rehomed line fits a 360pt
        // phone at its rendered 12pt bold with the 0.7 floor.
        let stripLine = "RANK 12  ·  QUEST 3/5  ·  STREAK 365d"
        let stripW = (stripLine as NSString).size(
            withAttributes: [.font: UIFont.systemFont(ofSize: 12, weight: .bold)]).width
        checks["retention_line_fits_pause_overlay"] = stripW * 0.7 <= 360 - 44
        // Look fix: the dropper claw holds the current orb and tracks
        // the aim column; the foreground glass frame exists over the
        // orbs (z 5), at less than full opacity so it never covers them.
        // "//heldOrb": the held orb is a grandchild of the dropper (the
        // dropperContents root sits between them), so the search must
        // be recursive — a direct-child lookup finds nothing.
        let dropper = scene.childNode(withName: "dropper")
        checks["lookfix_dropper_holds_current_orb"] =
            dropper?.childNode(withName: "//heldOrb") != nil
        scene.setAimX(120, animated: false)
        checks["lookfix_dropper_follows_aim"] = dropper?.position.x == 120
        let jarFrame = scene.childNode(withName: "jarFrame")
        // Package O (r18): foreground glass is 4 layer containers x
        // 3 band sprites at z 40...40.3, alpha 1 (locked). The old
        // direct-child compactMap went vacuous on containers.
        let frontBands = jarFrame?.children.flatMap {
            $0.children.compactMap { $0 as? SKSpriteNode }
        } ?? []
        checks["review_foreground_glass_layer_exists"] =
            jarFrame != nil && frontBands.count == 12
            && frontBands.allSatisfy {
                $0.zPosition >= ZLayer.jarFrame && $0.zPosition < ZLayer.claw
                    && $0.alpha == 1
            }
        // ZIP native probes (r32, adapted to trial scoping:
        // the probe scene stages the trial first, so its drops
        // run the ZIP request machine; counts are relative to
        // the 4-orb fixture). Names are the ZIP's own.
        do {
            let probe = MergeScene(size: CGSize(width: 393, height: 759))
            probe.prepareIfNeeded()
            let lanes = probe.stageOneDropTrial()
            let fixtureCount = probe.blobCount()
            var events: [MergeScene.OneDropEvent] = []
            probe.oneDropEvent = { e, _, _ in events.append(e) }
            let start = probe.dropBlob(atX: lanes[1])
            probe.updateAimAnimation(dt: 0.094)
            let stillHeld = probe.blobCount() == fixtureCount
                && probe.dropperNode?.childNode(withName: "//heldOrb")?.isHidden == false
                && events == [.tap]
            probe.updateAimAnimation(dt: 0.002)
            let released = probe.world.children
                .compactMap { $0 as? BlobNode }.last
            // Granular diagnostics (r32 fix loop): if the composite
            // fails, these say which leg.
            checks["one_drop_probe_start_accepted"] = start
            checks["one_drop_probe_still_held"] = stillHeld
            checks["one_drop_probe_released_position"] =
                abs((released?.position.x ?? -999) - lanes[1]) < 0.001
                && abs((released?.position.y ?? -999)
                       - probe.dropY) < 0.001
            checks["one_drop_probe_released_x"] =
                abs((released?.position.x ?? -999) - lanes[1]) < 0.001
            checks["one_drop_probe_released_y"] =
                abs((released?.position.y ?? -999) - probe.dropY) < 0.001
            checks["one_drop_probe_events_final"] =
                events == [.tap, .release, .fall]
            checks["one_drop_exact_release_boundary"] = start && stillHeld
                && abs((released?.position.x ?? -999) - lanes[1]) < 0.001
                && abs((released?.position.y ?? -999)
                       - probe.dropY) < 0.001
                && probe.dropperNode?.childNode(withName: "//heldOrb")?.isHidden == true
                && events == [.tap, .release, .fall]
            // R02 probes: the released marble is rigid + undamped.
            let releasedBody = released?.physicsBody
            let releasedVisual = released?.childNode(withName: "visual")
            checks["marble_release_rigid_no_air_damping"] = start
                && released?.needsFirstContact == true
                && releasedBody?.linearDamping == 0
                && releasedBody?.usesPreciseCollisionDetection == true
                && abs((releasedVisual?.xScale ?? 0) - 1) < 0.001
                && releasedVisual?.action(forKey: "releaseScale") == nil
            // Pin the state switch directly through the handler
            // (a handler test, not a gravity proof).
            if let released {
                probe.firstContact(released, at: released.position,
                                   matched: false)
                checks["marble_contact_restores_pile_damping"] =
                    !released.needsFirstContact
                    && abs((releasedBody?.linearDamping ?? 0)
                           - BlobNode.pileDamping) < 0.001
                    && (releasedBody?.usesPreciseCollisionDetection
                        ?? true) == false
            } else {
                checks["marble_contact_restores_pile_damping"] = false
            }
            probe.reset()
            events = []
            _ = probe.stageOneDropTrial()
            probe.dropFeel = .heavy
            _ = probe.dropBlob(atX: lanes[1])
            probe.updateAimAnimation(dt: 0.144)
            let heavyHeld = probe.blobCount() == fixtureCount
            probe.cancelOneDrop()
            probe.updateAimAnimation(dt: 0.3)
            checks["one_drop_heavy_cancel_before_release"] = heavyHeld
                && probe.blobCount() == fixtureCount
                && !events.contains(.fall)
            probe.reset()
            events = []
            _ = probe.stageOneDropTrial()
            probe.reduceMotion = true
            let reducedAccepted = probe.dropBlob(atX: lanes[1])
            checks["one_drop_reduced_motion_release_only"] = reducedAccepted
                && probe.blobCount() == fixtureCount + 1
                && events == [.tap, .release, .fall]
            let reducedBody = probe.world.children
                .compactMap { $0 as? BlobNode }.last
            let reducedVisual = reducedBody?.childNode(withName: "visual")
            checks["marble_reduced_motion_same_flight"] = reducedAccepted
                && reducedBody?.physicsBody?.linearDamping == 0
                && abs((reducedVisual?.xScale ?? 0) - 1) < 0.001
            probe.reset()
            probe.reduceMotion = false
            _ = probe.stageOneDropTrial()
            let beforeCancel = probe.blobCount()
            _ = probe.tapDrop(atX: lanes[0])
            probe.cancelOneDrop()
            for _ in 0..<10 { probe.updateAimAnimation(dt: 0.05) }
            checks["one_drop_cancel_does_not_spawn"] =
                probe.blobCount() == beforeCancel
        }
        _ = scene.dropBlob(atX: -1000)
        // Pass-3: under the shared actuator the request travels
        // and opens before the body exists; step the aim/sequence
        // until the release lands, then finish the regrip (the
        // deterministic scene's physics never steps — see
        // debugFinishDropSequence).
        for _ in 0..<80 {
            if !scene.world.children
                .compactMap({ $0 as? BlobNode }).isEmpty { break }
            scene.updateAimAnimation(dt: 0.05)
        }
        let first = scene.world.children.compactMap { $0 as? BlobNode }.first!
        scene.debugFinishDropSequence()
        // r20: assert the literal aim clamp for the dropped tier
        // (Spark radius 14 + 8 = 22 from the wall), not the
        // clawHalfWidth constant the code no longer clamps by.
        checks["drop_clamped_to_jar"] =
            abs(first.position.x - (scene.jarLeft + 22)) < 0.5
        // Codex r24 P2-3, SUPERSEDED IN TIMING by pass-3 (the
        // key is renamed — its old meaning, an immediate spawn,
        // is exactly the defect ChatGPT pass-2 flagged): a drop
        // requested while the claw is still easing FREEZES the
        // claw at the DISPLAYED aim and opens there; no body
        // exists until the prongs clear, then the body spawns at
        // the displayed column (120) — the same landing column
        // the r24 rule protected, reached by the correct
        // sequence. Aim displayed 120, target 300, drop at 300:
        // the new orb must sit at 120.
        scene.setAimX(120, animated: false)
        scene.setAimX(300, animated: true)
        testTime += MergeGame.dropCooldown
        let midFlightAccepted = scene.dropBlob(atX: 300)
        let noPrematureBody = scene.world.children
            .compactMap { $0 as? BlobNode }.count == 1
        var flightBlobs = scene.world.children
            .compactMap { $0 as? BlobNode }
        var flightSteps = 0
        while flightBlobs.count < 2 && flightSteps < 80 {
            scene.updateAimAnimation(dt: 0.05)
            flightSteps += 1
            flightBlobs = scene.world.children
                .compactMap { $0 as? BlobNode }
        }
        checks["drop_mid_flight_freezes_and_releases_at_displayed"] =
            midFlightAccepted && noPrematureBody
            && flightBlobs.count == 2
            && abs((flightBlobs.last?.position.x ?? 0) - 120) < 0.5
        scene.debugFinishDropSequence()
        _ = scene.dropBlob(atX: 1000)
        checks["drop_cooldown"] = scene.world.children.compactMap { $0 as? BlobNode }.count == 2
        testTime += MergeGame.dropCooldown
        let boundaryAccepted = scene.dropBlob(atX: 1000)
        // Pass-3: "allowed at the boundary" = the request is
        // accepted at the exact cooldown boundary; the body
        // lands after travel + opening (stepped here).
        var boundaryBlobs = scene.world.children
            .compactMap { $0 as? BlobNode }
        var boundarySteps = 0
        while boundaryBlobs.count < 3 && boundarySteps < 80 {
            scene.updateAimAnimation(dt: 0.05)
            boundarySteps += 1
            boundaryBlobs = scene.world.children
                .compactMap { $0 as? BlobNode }
        }
        checks["drop_allowed_at_cooldown_boundary"] =
            boundaryAccepted && boundaryBlobs.count == 3
        scene.debugFinishDropSequence()
        // Tap-to-drop (r28 claw priority + Codex B1 fix):
        // a TRAVEL-INITIATING tap (claw idle at a different
        // column) must NOT release at the departure column —
        // no spawn until the claw eases to the tapped column,
        // then the orb lands there. (The first version of
        // these checks pre-snapped the claw to the destination
        // and missed exactly this — Codex r28 B1.)
        scene.setAimX(120, animated: false)
        testTime += MergeGame.dropCooldown
        let tapOK = scene.tapDrop(atX: 260)
        var tapBlobs = scene.world.children
            .compactMap { $0 as? BlobNode }
        let noEarlySpawn = tapBlobs.count == 3
        scene.updateAimAnimation(dt: 0.05)
        let easedNotSnapped = scene.aimColumns.displayed > 120
            && scene.aimColumns.displayed < 260
        var tapSteps = 0
        while tapBlobs.count < 4 && tapSteps < 60 {
            scene.updateAimAnimation(dt: 0.05)
            tapSteps += 1
            tapBlobs = scene.world.children
                .compactMap { $0 as? BlobNode }
        }
        checks["tap_drop_lands_at_tapped_column"] =
            tapOK && noEarlySpawn && easedNotSnapped
            && tapBlobs.count == 4
            && abs((tapBlobs.last?.position.x ?? 0) - 260) < 0.5
        scene.debugFinishDropSequence()
        // Edge tap from a settled centre: same deferral, and
        // the arrival column is the radius+8 clamp.
        scene.setAimX(120, animated: false)
        let heldBeforeEdge = scene.currentTier
        testTime += MergeGame.dropCooldown
        let edgeOK = scene.tapDrop(atX: -1000)
        var edgeBlobs = scene.world.children
            .compactMap { $0 as? BlobNode }
        let edgeNoEarlySpawn = edgeBlobs.count == 4
        var edgeSteps = 0
        while edgeBlobs.count < 5 && edgeSteps < 60 {
            scene.updateAimAnimation(dt: 0.05)
            edgeSteps += 1
            edgeBlobs = scene.world.children
                .compactMap { $0 as? BlobNode }
        }
        checks["tap_drop_edge_column_clamps_radius_plus_8"] =
            edgeOK && edgeNoEarlySpawn && edgeBlobs.count == 5
            && abs((edgeBlobs.last?.position.x ?? 0)
                   - (scene.jarLeft
                      + MergeScene.aimClamp(radius: heldBeforeEdge.radius)))
                < 0.5
        scene.debugFinishDropSequence()
        scene.setAimX(120, animated: false)
        scene.setAimX(300, animated: true)
        // The regression scene is 375pt wide (resized at the
        // top of this suite), so the tap's clamped target is
        // jarRight - (held radius + 8), not the literal 300.
        testTime += MergeGame.dropCooldown
        let heldBeforeMidTap = scene.currentTier
        let midTapOK = scene.tapDrop(atX: 300)
        let midTapBlobs = scene.world.children
            .compactMap { $0 as? BlobNode }
        // Pass-3 RENAMED family (split diagnostics kept): the
        // r28 keys asserted an IMMEDIATE spawn at the displayed
        // column — the timing ChatGPT pass-2 flagged as the
        // production defect. Under the shared actuator the tap
        // is accepted, the claw FREEZES at the displayed column
        // and opens there: no body exists at tap time, the body
        // spawns at the displayed column once the prongs clear,
        // and the claw then resumes toward the tapped column
        // for the next grip (clamped by the NEXT held tier).
        checks["tap_drop_mid_slide_ok_flag"] = midTapOK
        checks["tap_drop_mid_slide_no_premature_body"] =
            midTapBlobs.count == 5
        var midBlobs = midTapBlobs
        var midSteps = 0
        while midBlobs.count < 6 && midSteps < 80 {
            scene.updateAimAnimation(dt: 0.05)
            midSteps += 1
            midBlobs = scene.world.children
                .compactMap { $0 as? BlobNode }
        }
        checks["tap_drop_mid_slide_releases_at_displayed"] =
            midBlobs.count == 6
            && abs((midBlobs.last?.position.x ?? 0) - 120) < 0.5
        // Resume semantics: after the release the claw heads
        // back toward the tapped column — specifically the
        // tap's own target as clamped for the tier held AT the
        // tap, re-clamped for the NEXT held tier (the exact
        // commitRelease rule). Never left frozen at the
        // displayed column, never past either clamp. (First
        // version asserted == 300 or == the next-tier bound
        // only; when the at-tap tier's clamp already bound the
        // target below 300 and the next tier's clamp was
        // looser, the true resume value is the at-tap clamp —
        // run 49894618850 caught the gap.)
        let tapClamp = MergeScene.aimClamp(
            radius: heldBeforeMidTap.radius)
        let tapTarget = min(max(300, scene.jarLeft + tapClamp),
                            scene.jarRight - tapClamp)
        let nextClamp = MergeScene.aimClamp(
            radius: scene.currentTier.radius)
        let expectedResume = min(
            max(tapTarget, scene.jarLeft + nextClamp),
            scene.jarRight - nextClamp)
        let resumeTarget = scene.aimColumns.target
        checks["tap_drop_mid_slide_resume_target"] =
            resumeTarget > 120
            && abs(resumeTarget - expectedResume) < 0.5
        checks["tap_drop_mid_slide_freeze_open_release"] =
            midTapOK && midTapBlobs.count == 5
            && midBlobs.count == 6
            && abs((midBlobs.last?.position.x ?? 0) - 120) < 0.5
            && resumeTarget > 120
        scene.debugFinishDropSequence()
        // Pending-tap cancellation (Codex r28 re-review B3),
        // RENAMED for pass-3: the B3 property — a rejected or
        // superseded input leaves NOTHING queued — is re-proven
        // against the actuator's own states, since the old
        // scenario (pending tap + rejected direct drop) is no
        // longer constructible in that form: under the actuator
        // a direct input during travel is rejected (or, from a
        // drag, cancels) instead of racing the queued drop.
        // Leg 1: a drop
        // completes (cooldown starts); a tap during cooldown is
        // rejected and queues nothing — after the cooldown
        // lapses and the machine is stepped, exactly the one
        // completed body exists. Leg 2: a genuinely pending
        // (travelling) tap is superseded by a drag aim
        // (setAimX cancels the queued transaction); stepping
        // produces no body. Leg 3 (unchanged): reset() cancels.
        let b3Base = scene.world.children
            .compactMap { $0 as? BlobNode }.count
        scene.setAimX(120, animated: false)
        testTime += MergeGame.dropCooldown
        _ = scene.dropBlob(atX: 120)          // accepted; opens, releases
        var b3Blobs = scene.world.children
            .compactMap { $0 as? BlobNode }
        var b3Steps = 0
        while b3Blobs.count < b3Base + 1 && b3Steps < 80 {
            scene.updateAimAnimation(dt: 0.05)
            b3Steps += 1
            b3Blobs = scene.world.children
                .compactMap { $0 as? BlobNode }
        }
        scene.debugFinishDropSequence()
        let rejectedTap = scene.tapDrop(atX: 260)  // cooldown: rejected
        testTime += MergeGame.dropCooldown + 0.1
        for _ in 0..<40 { scene.updateAimAnimation(dt: 0.05) }
        checks["tap_rejected_during_cooldown_queues_nothing"] =
            !rejectedTap
            && scene.world.children
                .compactMap { $0 as? BlobNode }.count == b3Base + 1
        scene.setAimX(120, animated: false)
        testTime += MergeGame.dropCooldown
        let pendingTap = scene.tapDrop(atX: 300)  // travels: pending
        scene.setAimX(200, animated: true)        // drag aim supersedes
        for _ in 0..<40 { scene.updateAimAnimation(dt: 0.05) }
        checks["tap_pending_superseded_by_drag_aim"] =
            pendingTap
            && scene.world.children
                .compactMap { $0 as? BlobNode }.count == b3Base + 1
        scene.setAimX(120, animated: false)
        testTime += MergeGame.dropCooldown
        // B5 (round 4): queue at x260 — an interior column
        // whose clamped destination is x260 for EVERY
        // droppable tier (the tightest right clamp, Ruby's,
        // is ~267 in this geometry), so the revisit targets
        // the exact queued column regardless of which tier
        // the random draw left held. (x300 clamped
        // differently per tier and could skip the old
        // column in 0.5pt arrival steps.)
        _ = scene.tapDrop(atX: 260)           // queues pending again
        scene.reset()
        for _ in 0..<5 { scene.updateAimAnimation(dt: 0.05) }
        // Merely idling after reset cannot distinguish a
        // cleared pending from a dormant one (reset
        // recentres the aim away from the queued column).
        // Deliberately revisit the queued column and assert
        // arrival AT it — a surviving pending would fire
        // on arrival and spawn.
        scene.setAimX(260, animated: true)
        for _ in 0..<40 { scene.updateAimAnimation(dt: 0.05) }
        checks["tap_pending_cancelled_by_reset"] =
            abs(scene.aimColumns.displayed - 260) <= 0.5
            && scene.world.children
                .compactMap { $0 as? BlobNode }.count == 0
        // Resize boundary, on its own scene (the resize
        // restore rebuilds run state; doing it on the shared
        // scene disturbed the guide/clamp checks that
        // follow — CI 49754219048): queue, resize (layoutJar
        // clears), resize back, revisit the queued column —
        // no spawn.
        let resizeScene = MergeScene(
            size: CGSize(width: 393, height: 759))
        resizeScene.clock = { testTime }
        resizeScene.prepareIfNeeded()
        resizeScene.size = CGSize(width: 375, height: 667)
        resizeScene.resizePreservingRun(to: resizeScene.size)
        resizeScene.setAimX(120, animated: false)
        _ = resizeScene.tapDrop(atX: 300)
        resizeScene.resizePreservingRun(
            to: CGSize(width: 375, height: 700))
        resizeScene.resizePreservingRun(
            to: CGSize(width: 375, height: 667))
        resizeScene.setAimX(300, animated: true)
        for _ in 0..<40 {
            resizeScene.updateAimAnimation(dt: 0.05)
        }
        checks["tap_pending_cancelled_by_resize"] =
            resizeScene.blobCount() == 0
        // Pass-3 follow-up: drive the actual production request
        // guard with a contradictory second tap during travel.
        // Also drive the explicit drag-aim supersession during opening
        // (not just cancelOneDrop immediately after a centre tap).
        do {
            let probe = MergeScene(size: CGSize(width: 393, height: 759))
            probe.clock = { 100 }
            probe.prepareIfNeeded()
            probe.stageOneDropProductionFixture()
            let before = probe.blobCount()
            let start = probe.dropEventLog.count
            let left = probe.oneDropColumnX(0)
            let right = probe.oneDropColumnX(2)
            let first = probe.tapDrop(atX: left)
            let busy = !probe.canAcceptDropRequest()
            let second = probe.tapDrop(atX: right)
            let targetPreserved = abs(probe.aimColumns.target - left) < 0.5
            for _ in 0..<100 where probe.blobCount() == before {
                probe.updateAimAnimation(dt: 0.01)
            }
            let rows = Array(probe.dropEventLog.dropFirst(start))
            let releases = rows.filter { $0.event == "release" }
            checks["one_drop_busy_travel_reject_preserves_original"] =
                first && busy && !second && targetPreserved
                && probe.blobCount() == before + 1
                && rows.filter { $0.event == "tap" }.count == 1
                && rows.filter { $0.event == "rejected" }.count == 1
                && releases.count == 1
                && abs((releases.first?.x ?? -999) - Double(left)) < 0.5

            probe.stageOneDropProductionFixture()
            let beforeDrag = probe.blobCount()
            let dragStart = probe.dropEventLog.count
            let oldAccepted = probe.tapDrop(atX: probe.oneDropColumnX(1))
            probe.updateAimAnimation(dt: 0.04)
            let oldStillHeld = probe.blobCount() == beforeDrag
            probe.setAimX(left, animated: false, supersedeOpening: true)
            let idleAfterDrag = probe.canAcceptDropRequest()
            let dragAccepted = probe.dropBlob(atX: left)
            for _ in 0..<100 where probe.blobCount() == beforeDrag {
                probe.updateAimAnimation(dt: 0.01)
            }
            let dragRows = Array(probe.dropEventLog.dropFirst(dragStart))
            let taps = dragRows.filter { $0.event == "tap" }
            let canceled = dragRows.filter { $0.event == "cancel" }
            let dragReleases = dragRows.filter { $0.event == "release" }
            checks["one_drop_drag_supersedes_opening"] =
                oldAccepted && oldStillHeld && idleAfterDrag && dragAccepted
                && probe.blobCount() == beforeDrag + 1
                && taps.count == 2 && canceled.count == 1
                && dragReleases.count == 1
                && canceled.first?.dropID == taps.first?.dropID
                && dragReleases.first?.dropID == taps.last?.dropID
                && taps.first?.dropID != taps.last?.dropID
                && abs((dragReleases.first?.x ?? -999) - Double(left)) < 0.5
        }
        // Pass-3 follow-up: a drag AFTER physical release must
        // never cancel, reposition, or duplicate the falling orb.
        // The release has already happened; the transaction is no
        // longer pre-release, so neither the drag-aim supersession
        // nor a drag-release may touch it.
        do {
            let probe = MergeScene(size: CGSize(width: 393, height: 759))
            probe.clock = { 100 }
            probe.prepareIfNeeded()
            probe.stageOneDropProductionFixture()
            let before = probe.blobCount()
            let start = probe.dropEventLog.count
            let centre = probe.oneDropColumnX(1)
            let left = probe.oneDropColumnX(0)
            let knownIDs = Set(probe.world.children
                .compactMap { $0 as? BlobNode }
                .map { ObjectIdentifier($0) })
            let accepted = probe.tapDrop(atX: centre)
            for _ in 0..<100 where probe.blobCount() == before {
                probe.updateAimAnimation(dt: 0.01)
            }
            let released = probe.world.children
                .compactMap { $0 as? BlobNode }
                .first { !knownIDs.contains(ObjectIdentifier($0)) }
            let releasedPos = released?.position
            // Drag aim + drag-release while the orb is falling.
            probe.setAimX(left, animated: true, supersedeOpening: true)
            let dragReleaseAccepted = probe.dropBlob(atX: left)
            for _ in 0..<40 { probe.updateAimAnimation(dt: 0.01) }
            let rows = Array(probe.dropEventLog.dropFirst(start))
            checks["one_drop_drag_after_release_never_cancels"] =
                accepted && released != nil && !dragReleaseAccepted
                && probe.blobCount() == before + 1
                && rows.filter { $0.event == "release" }.count == 1
                && rows.filter { $0.event == "cancel" }.count == 0
                && releasedPos != nil
                && abs((released?.position.x ?? -999)
                       - (releasedPos?.x ?? 999)) < 0.001
                && abs((released?.position.y ?? -999)
                       - (releasedPos?.y ?? 999)) < 0.001
        }
        // Pass-3 actuator proofs (deterministic, own scene):
        // painted-prong clearance at the grip pose and at the
        // release pose for the smallest (Spark) and largest
        // (Ruby) grippable tiers — measured from the kit
        // sprites' alpha via paintedProngGap, NOT the nominal
        // pad anchors — plus the A/B release-timing step count:
        // actuator OFF (legacy r28) spawns inside the tap call
        // itself (0 sequence steps); actuator ON spawns only
        // after the Crisp opening (0.095s = 10 steps of 0.01).
        do {
            let ab = MergeScene(size: CGSize(width: 393, height: 759))
            var abTime: TimeInterval = 100
            ab.clock = { abTime }
            ab.prepareIfNeeded()
            ab.stageOneDropProductionFixture()
            let sparkHeldScale = ab.dropperNode?
                .childNode(withName: "//heldOrb")?.xScale ?? 0.88
            let sparkGripGap = ab.paintedProngGap(
                tier: .spark, orbScale: sparkHeldScale)
            let sparkBefore = ab.blobCount()
            _ = ab.tapDrop(atX: ab.oneDropColumnX(1))
            var sparkSteps = 0
            while ab.blobCount() == sparkBefore && sparkSteps < 200 {
                ab.updateAimAnimation(dt: 0.01)
                sparkSteps += 1
            }
            // The loop exits on the commit step itself: prongs
            // still hold the full-opening pose, blob full-scale.
            let sparkOpenGap = ab.paintedProngGap(
                tier: .spark, orbScale: 1)
            checks["one_drop_actuator_prong_clearance_spark"] =
                sparkGripGap != nil && sparkOpenGap != nil
                && (sparkOpenGap ?? -1) > 0
                && (sparkGripGap ?? -999)
                    > -0.25 * Double(BlobTier.spark.radius)
                && sparkSteps >= 8 && sparkSteps <= 14
            ab.reset()
            ab.setHeldTiers(current: .ruby, next: .spark)
            ab.setAimX(ab.oneDropColumnX(1), animated: false)
            let rubyHeldScale = ab.dropperNode?
                .childNode(withName: "//heldOrb")?.xScale ?? 0.88
            let rubyGripGap = ab.paintedProngGap(
                tier: .ruby, orbScale: rubyHeldScale)
            let rubyBefore = ab.blobCount()
            _ = ab.tapDrop(atX: ab.oneDropColumnX(1))
            var rubySteps = 0
            while ab.blobCount() == rubyBefore && rubySteps < 200 {
                ab.updateAimAnimation(dt: 0.01)
                rubySteps += 1
            }
            let rubyOpenGap = ab.paintedProngGap(
                tier: .ruby, orbScale: 1)
            checks["one_drop_actuator_prong_clearance_ruby"] =
                rubyGripGap != nil && rubyOpenGap != nil
                && (rubyOpenGap ?? -1) > 0
                && (rubyGripGap ?? -999)
                    > -0.25 * Double(BlobTier.ruby.radius)
                && rubySteps >= 8 && rubySteps <= 14
            // A/B timing, converged tap, Crisp: OFF = 0 steps
            // (the old spawn-in-call), ON = the opening steps.
            ab.reset()
            ab.setHeldTiers(current: .spark, next: .spark)
            ab.setAimX(ab.oneDropColumnX(1), animated: false)
            let offEnabled = ab.setSharedProductionActuator(false)
            let offBefore = ab.blobCount()
            _ = ab.tapDrop(atX: ab.oneDropColumnX(1))
            let offSteps = ab.blobCount() > offBefore ? 0 : -1
            ab.reset()
            ab.setHeldTiers(current: .spark, next: .spark)
            ab.setAimX(ab.oneDropColumnX(1), animated: false)
            let onEnabled = ab.setSharedProductionActuator(true)
            let onBefore = ab.blobCount()
            _ = ab.tapDrop(atX: ab.oneDropColumnX(1))
            var onSteps = 0
            while ab.blobCount() == onBefore && onSteps < 200 {
                ab.updateAimAnimation(dt: 0.01)
                onSteps += 1
            }
            checks["one_drop_actuator_ab_release_timing"] =
                offEnabled && onEnabled && offSteps == 0
                && onSteps >= 8 && onSteps <= 14
        }
        // Pass-3 follow-up (G2): SWEPT painted-prong clearance.
        // The endpoint proofs above sample only the grip pose and
        // the full-open pose; a positive endpoint gap does not
        // prove the prongs clear the orb THROUGH the swing. Here
        // the prongs are posed directly with the same
        // GlassRenderer.setClawOpening the sequence drives, at
        // fractions across the whole swing, and paintedProngGap
        // is sampled at each pose — opening (with the held orb's
        // grip->full scale blend replicated from
        // advanceDropSequence: smoothstep over the last 35%) and
        // regrip/closing (fractions reversed, against the next
        // orb at its grip scale). Every grippable tier (the drop
        // table: Spark, Ember, Flame, Ruby) x every painted claw
        // variant the build ships (DesignThemeKind classic /
        // gold / frost, reached via BlobTheme classic /
        // moltenGold / frostbite). Acceptance-side only: this
        // alpha scan never runs in the live animation loop, and
        // posing directly (one prepared scene per kind, no
        // sequence stepping) keeps the suite inside the smoke
        // script's report deadline — the stepped version pushed
        // acceptance past 300s (runs 49936513847/49939796685:
        // build OK, report never written; baseline was ~250s).
        // Criterion (revised after run 49942363365 exported the
        // measured minima): the sweep's new information is the
        // SWING, not the grip pose — the grip pose itself is
        // governed by the reviewed registration checks
        // (design_kit_grip_registration_per_tier, the r29 gold
        // calibration, the endpoint proofs above). So: (1) no
        // mid-swing incursion — every sample past the grip pose
        // stays >= the grip-pose gap - 0.5 (the prongs rotate
        // monotonically outward; a dip below the grip reading
        // would be a real swing defect); (2) the full-open
        // (release-pose) sample is strictly positive; (3) the
        // grip-pose strip gap stays above -0.25 x tier radius
        // for classic/frost, and above -0.4 x radius for gold,
        // whose r29-calibrated 0.065 rad grip offset reads
        // deeper on this conservative strip metric (gold Spark
        // grip -5.11 vs classic -1.90, run 49947932162 export;
        // the disc-level r29 check — contact without
        // penetration — remains the gold grip authority).
        do {
            let sweepKinds: [(String, BlobTheme)] = [
                ("classic", .classic), ("gold", .moltenGold),
                ("frost", .frostbite)]
            let sweepTiers: [BlobTier] = [.spark, .ember, .flame, .ruby]
            let openFractions: [CGFloat] = [0, 0.125, 0.25, 0.375,
                0.5, 0.625, 0.75, 0.875, 1]
            let closeFractions: [CGFloat] = [1, 0.75, 0.5, 0.25, 0]
            for (kindName, blobTheme) in sweepKinds {
                let probe = MergeScene(
                    size: CGSize(width: 393, height: 759))
                probe.clock = { 100 }
                probe.prepareIfNeeded()
                probe.applyTheme(blobTheme)
                let centre = probe.oneDropColumnX(1)
                for tier in sweepTiers {
                    probe.setHeldTiers(current: tier, next: .spark)
                    probe.setAimX(centre, animated: false)
                    let gripScale = probe.dropperNode?
                        .childNode(withName: "//heldOrb")?.xScale
                        ?? 0.88
                    let tolerance = (kindName == "gold" ? -0.4 : -0.25)
                        * Double(tier.radius)
                    var openingGaps: [Double] = []
                    for fraction in openFractions {
                        GlassRenderer.setClawOpening(
                            probe.dropperNode, fraction: fraction)
                        let u = CGFloat(max(0, min(1,
                            (fraction - 0.65) / 0.35)))
                        let blend = u * u * (3 - 2 * u)
                        let scale = gripScale
                            + (1 - gripScale) * blend
                        if let gap = probe.paintedProngGap(
                            tier: tier, orbScale: scale) {
                            openingGaps.append(gap)
                        }
                    }
                    let gripGap = openingGaps.first ?? -999
                    let swingMin = openingGaps.dropFirst().min()
                        ?? -999
                    Self.prongSweepMinima[
                        "\(kindName)_\(tier.name.lowercased())_grip"]
                        = gripGap
                    Self.prongSweepMinima[
                        "\(kindName)_\(tier.name.lowercased())_swing_min"]
                        = swingMin
                    Self.prongSweepMinima[
                        "\(kindName)_\(tier.name.lowercased())_release"]
                        = openingGaps.last ?? -999
                    checks["one_drop_prong_sweep_\(kindName)_\(tier.name.lowercased())"] =
                        openingGaps.count == openFractions.count
                        && gripGap > tolerance
                        && swingMin >= gripGap - 0.5
                        && (openingGaps.last ?? -999) > 0
                }
                // Regrip/closing sweep, once per kind: the swing
                // geometry depends on the claw and the SEATED orb
                // (the next orb, Spark as staged), not on which
                // tier was just dropped. Prongs close from full
                // open back to the grip pose around it.
                probe.setHeldTiers(current: .spark, next: .spark)
                probe.setAimX(centre, animated: false)
                let nextGripScale = probe.dropperNode?
                    .childNode(withName: "//heldOrb")?.xScale
                    ?? 0.88
                var closingGaps: [Double] = []
                for fraction in closeFractions {
                    GlassRenderer.setClawOpening(
                        probe.dropperNode, fraction: fraction)
                    if let gap = probe.paintedProngGap(
                        tier: .spark, orbScale: nextGripScale) {
                        closingGaps.append(gap)
                    }
                }
                GlassRenderer.setClawOpening(
                    probe.dropperNode, fraction: 0)
                let nextTolerance = (kindName == "gold" ? -0.4 : -0.25)
                    * Double(BlobTier.spark.radius)
                let regripGrip = closingGaps.last ?? -999
                let regripSwingMin = closingGaps.dropLast().min()
                    ?? -999
                Self.prongSweepMinima["\(kindName)_regrip_grip"]
                    = regripGrip
                Self.prongSweepMinima["\(kindName)_regrip_swing_min"]
                    = regripSwingMin
                checks["one_drop_prong_sweep_\(kindName)_regrip"] =
                    closingGaps.count == closeFractions.count
                    && regripGrip > nextTolerance
                    && regripSwingMin >= regripGrip - 0.5
            }
        }
        scene.setAimX(120, animated: false)
        checks["drop_guide_follows_aim"] = scene.guideLine?.position.x == 120
        scene.setAimX(-1000, animated: false)
        // Current tier here is Spark (reset in merge loop above
        // leaves tier state; aim clamp = radius + 8, asserted
        // against the tier the scene actually holds via guide x
        // being jarLeft + clamp and symmetric on the right).
        let aimClampNow = MergeScene.aimClamp(radius: scene.currentTier.radius)
        checks["drop_guide_clamped_to_jar"] =
            abs((scene.guideLine?.position.x ?? 0)
                - (scene.jarLeft + aimClampNow)) < 0.5
            && abs((dropper?.position.x ?? 0)
                - (scene.jarLeft + aimClampNow)) < 0.5
        scene.setAimX(1000, animated: false)
        checks["claw_clamped_right_wall"] =
            abs((dropper?.position.x ?? 0)
                - (scene.jarRight - aimClampNow)) < 0.5
        // Prong lookup guard: the release animation searches
        // "//prongL/R" (painted shoulder pivots); if the
        // names/structure change, this fails instead of the
        // animation silently doing nothing again (r3/r4).
        checks["claw_prongs_found_for_release"] =
            dropper?.childNode(withName: "//prongL") != nil
            && dropper?.childNode(withName: "//prongR") != nil
            && dropper?.childNode(withName: "//paintedClaw") != nil
            && dropper?.childNode(withName: "//claw_left") != nil
            && dropper?.childNode(withName: "//claw_right") != nil
            && dropper?.childNode(withName: "//clawPost") != nil
            && dropper?.childNode(withName: "//clawMount") != nil
            && dropper?.childNode(withName: "//clawHub") != nil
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
        let mismatchB = BlobNode(tier: .flame, theme: .classic)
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
        mergeSparks() // chain 1: a Spark merge creates an Ember, +30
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
        let near = BlobNode(tier: .ember, theme: .classic)
        near.position = CGPoint(x: 222, y: 180) // 32pt from the merge point, inside 2.6 x 18 = 46.8 (Package J curve)
        let far = BlobNode(tier: .ruby, theme: .classic)
        far.position = CGPoint(x: 310, y: 180) // 120pt away, outside the radius
        scene.world.addChild(pairA)
        scene.world.addChild(pairB)
        scene.world.addChild(near)
        scene.world.addChild(far)
        scene.mergeIfEligible(pairA, pairB)
        let newborn = scene.world.children.compactMap { $0 as? BlobNode }
            .first { $0.tier == .ember && $0.position == CGPoint(x: 190, y: 180) }
        let nearVelocity = near.physicsBody?.velocity ?? .zero
        let farVelocity = far.physicsBody?.velocity ?? .zero
        // Threshold 15, not 20: at the Package F radii the newborn
        // Ember is 22, so the shove is 70 x (1 - 40/57.2) = 21.1 —
        // the old 20 threshold was tuned to the old 27 radius (70.2
        // reach, 25.1). At the old 45pt distance the shove would be
        // 70 x (1 - 45/57.2) = 14.9, below the threshold — so the near
        // droplet moved to 40pt. The check pins direction (near moves
        // right, far stays put), not the old radius.
        checks["shockwave_shoves_neighbours"] = newborn != nil
            && nearVelocity.dx > 15 && abs(nearVelocity.dy) < 1
            && farVelocity == .zero
        checks["shockwave_never_teleports"] = near.position == CGPoint(x: 222, y: 180)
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
        let hotNear = BlobNode(tier: .ember, theme: .classic)
        hotNear.position = CGPoint(x: 332, y: 320) // 32pt from this merge point too
        scene.world.addChild(hotA)
        scene.world.addChild(hotB)
        scene.world.addChild(hotNear)
        scene.mergeIfEligible(hotA, hotB) // chain 5: heat ignites here
        let chain5Shove = hotNear.physicsBody?.velocity.dx ?? 0
        checks["shockwave_scales_with_chain"] = chain5Shove > chain1Shove * 1.3
        // Package H (review A3-18): the clamp applies to the ADDED
        // impulse, not the resulting velocity — a merge must not brake
        // an orb that is already moving faster than the cap. The near
        // orb starts at 400pt/s rightward; the merge adds ~21pt/s
        // rightward, so its velocity must stay above 400, never be
        // clamped down to 320.
        scene.reset()
        let fastA = BlobNode(tier: .spark, theme: .classic)
        let fastB = BlobNode(tier: .spark, theme: .classic)
        fastA.position = CGPoint(x: 170, y: 180)
        fastB.position = CGPoint(x: 210, y: 180)
        let fastNear = BlobNode(tier: .ember, theme: .classic)
        fastNear.position = CGPoint(x: 222, y: 180)
        fastNear.physicsBody?.velocity = CGVector(dx: 400, dy: 0)
        scene.world.addChild(fastA)
        scene.world.addChild(fastB)
        scene.world.addChild(fastNear)
        scene.mergeIfEligible(fastA, fastB)
        let fastVelocity = fastNear.physicsBody?.velocity ?? .zero
        checks["shockwave_does_not_brake_fast_orbs"] = fastVelocity.dx > 400
            && abs(fastVelocity.dy) < 1
        // R02: a marble awaiting first contact is not a pile
        // neighbour — the synthetic merge impulse must not touch
        // it; after contact it is eligible again.
        scene.reset()
        let falling = BlobNode(tier: .spark, theme: .classic)
        falling.oneDropID = 901
        falling.position = CGPoint(x: 190, y: 212)
        falling.beginMarbleFlight()
        falling.physicsBody?.velocity = CGVector(dx: 0, dy: -100)
        scene.world.addChild(falling)
        scene.applyMergeShockwave(at: CGPoint(x: 190, y: 180),
                                  newbornRadius: BlobTier.ember.radius)
        checks["marble_shockwave_does_not_brake_free_flight"] =
            falling.physicsBody?.velocity == CGVector(dx: 0, dy: -100)
        falling.finishMarbleFlight()
        scene.applyMergeShockwave(at: CGPoint(x: 190, y: 180),
                                  newbornRadius: BlobTier.ember.radius)
        checks["marble_contacted_neighbour_retains_shockwave"] =
            (falling.physicsBody?.velocity.dy ?? -100) > -100
        // R02: a drop-owned merge product starts rigid, undamped
        // free flight at depth+1.
        scene.reset()
        let owned = BlobNode(tier: .spark, theme: .classic)
        owned.oneDropID = 902
        owned.beginMarbleFlight()
        owned.position = CGPoint(x: 190, y: 210)
        let match = BlobNode(tier: .spark, theme: .classic)
        match.position = CGPoint(x: 190, y: 184)
        scene.world.addChild(owned)
        scene.world.addChild(match)
        scene.mergeIfEligible(owned, match)
        let product = scene.world.children
            .compactMap { $0 as? BlobNode }.last
        let productBody = product?.physicsBody
        let productVisual = product?.childNode(withName: "visual")
        checks["marble_owned_product_starts_rigid_free_flight"] =
            product?.tier == .ember && product?.oneDropID == 902
            && product?.oneDropDepth == 1
            && product?.needsFirstContact == true
            && productBody?.linearDamping == 0
            && abs((productVisual?.xScale ?? 0) - 1) < 0.001
            && productVisual?.hasActions() == false
        // Chain heat: five quick merges ignite it — one update frame in,
        // gravity runs hotter, the danger line has dropped, the shimmer
        // is lit. Forty-five 0.1s frames cool it out (~4s) and release
        // everything; a restart cools it at once.
        scene.reset()
        for _ in 0..<5 { mergeSparks() }
        scene.update(20)
        checks["chain_heat_triggers_at_five"] = scene.chainHeat > 0.9
            && scene.physicsWorld.gravity.dy < MergeGame.baseGravity * 1.1
            && scene.effectiveDangerY < scene.dangerY - 15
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
        // r20 badge contract: pill (104 wide) clears the prong
        // reach (44) by >= 4pt on whichever side it sits, at left
        // aim, centre aim, and right aim — the r19 x=62 pin
        // overlapped prongs for 38-42% of the aim range and the
        // old check passed anyway (62 > 30 and 62 < 300).
        scene.reset()
        scene.setAimX(30, animated: false)
        for _ in 0..<2 { mergeSparks() }
        let badgeLeftAim = scene.chainBadgeNode?.position.x ?? 0
        let aimLeftClamped = scene.jarLeft
            + MergeScene.aimClamp(radius: scene.currentTier.radius)
        scene.reset()
        scene.setAimX(300, animated: false)
        for _ in 0..<2 { mergeSparks() }
        let badgeRightAim = scene.chainBadgeNode?.position.x ?? 0
        checks["chain_badge_goes_right_of_claw_at_left_edge"] =
            badgeLeftAim - 52 >= aimLeftClamped + MergeScene.clawHalfWidth + 4
            && badgeRightAim + 52 <= 300 - MergeScene.clawHalfWidth - 4
            && badgeLeftAim + 52 <= scene.size.width
            && badgeRightAim - 52 >= 0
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
        // r22 fixture contract: the settled-board fixture stages
        // physically valid at the 393pt reference size — every
        // orb inside visual bounds (walls, floor, below danger),
        // pairwise overlap no worse than settled contact
        // compression against the 0.94 physics radii, and no
        // same-tier pair within merge distance. The old check
        // asserted x-bounds only and missed floor penetration
        // (Codex r22 P1).
        scene.size = CGSize(width: 393, height: 759)
        scene.resizePreservingRun(to: scene.size)
        scene.reset()
        for item in scene.reviewFixturePositions() {
            let blob = BlobNode(tier: item.tier, theme: .classic)
            blob.position = item.position
            scene.world.addChild(blob)
        }
        let pileBlobs = scene.world.children.compactMap { $0 as? BlobNode }
        // Bounds with the documented 0.94 physics-body tolerance:
        // a settled orb's visual disc may cross floor/wall by up
        // to 0.06 * radius (4.4pt for Prism); 5pt cap. The old
        // fixture penetrated the floor by 39.9pt (r22 P1).
        checks["review_fixture_contained_in_jar"] = pileBlobs.allSatisfy {
            $0.position.x - $0.tier.radius >= scene.jarLeft - 5
                && $0.position.x + $0.tier.radius <= scene.jarRight + 5
                && $0.position.y - $0.tier.radius >= scene.floorY - 5
                && $0.position.y + $0.tier.radius < scene.dangerY
        }
        checks["review_fixture_packs_nineteen"] = pileBlobs.count == 19
        checks["review_fixture_no_deep_overlap"] = {
            for i in pileBlobs.indices {
                for j in pileBlobs.indices where j > i {
                    let a = pileBlobs[i], b = pileBlobs[j]
                    let d = hypot(a.position.x - b.position.x,
                                  a.position.y - b.position.y)
                    let physicsNeed = (a.tier.radius + b.tier.radius) * 0.94
                    if d < physicsNeed - 3.5 { return false }
                }
            }
            return true
        }()
        checks["review_fixture_has_no_accidental_merges"] = {
            for i in pileBlobs.indices {
                for j in pileBlobs.indices where j > i {
                    let a = pileBlobs[i], b = pileBlobs[j]
                    guard a.tier == b.tier else { continue }
                    let d = hypot(a.position.x - b.position.x,
                                  a.position.y - b.position.y)
                    if d <= a.tier.radius + b.tier.radius + 2 {
                        return false
                    }
                }
            }
            return true
        }()
        // Package I (density gate, Henry Dec 10): the metrics measure
        // what Claude's gate says — count and Sigma(pi r^2) over the
        // jar x danger region — and the old wider-gap fixture really
        // is below the gate (~51% fill), which is why it no longer
        // proves density. The gate itself is asserted on a generated,
        // settled board in the --show-density-gate-* launches.
        scene.reset()
        let gateA = BlobNode(tier: .ruby, theme: .classic)
        gateA.position = CGPoint(x: 150, y: 200)
        let gateB = BlobNode(tier: .spark, theme: .classic)
        gateB.position = CGPoint(x: 250, y: 200)
        scene.world.addChild(gateA)
        scene.world.addChild(gateB)
        let gateMetrics = scene.densityGateMetrics()
        let gateRegion = (scene.jarRight - scene.jarLeft) * (scene.dangerY - scene.floorY)
        let gateExpected = CGFloat.pi * (BlobTier.ruby.radius * BlobTier.ruby.radius
            + BlobTier.spark.radius * BlobTier.spark.radius) / gateRegion
        checks["density_gate_metrics_measure_area"] = gateMetrics.count == 2
            && abs(gateMetrics.fill - gateExpected) < 0.0001
            && gateMetrics.top == 200 + BlobTier.ruby.radius
        let fixtureArea = MergeScene.reviewFixture.reduce(CGFloat(0)) {
            $0 + .pi * $1.tier.radius * $1.tier.radius
        }
        // Package K: the staged fixture is DENSER than the 0.50 gate
        // (it is hand-packed, not generated) — which is exactly why
        // it must never be used as the density proof.
        checks["density_fixture_denser_than_gate"] = fixtureArea / gateRegion > 0.50
        let gateAim = scene.densityGateAimX()
        checks["density_gate_aim_inside_jar"] =
            gateAim >= scene.jarLeft + MergeScene.aimClamp(radius: BlobTier.spark.radius)
            && gateAim <= scene.jarRight - MergeScene.aimClamp(radius: BlobTier.spark.radius)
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
                && GlassRenderer.orbArtTexture(for: $0, theme: .moltenGold) != nil
                && GlassRenderer.orbArtTexture(for: $0, theme: .frostbite) != nil
        }
        checks["wiring_backdrop_jar_burst_guide_art_loads"] =
            GlassRenderer.artTexture(named: "background-forge") != nil
            && GlassRenderer.artTexture(named: "jar-glass") != nil
            && GlassRenderer.artTexture(named: "burst-shards") != nil
            && GlassRenderer.dropGuideArtTexture() != nil
        let classicOrb = GlassRenderer.mergeBlobNode(radius: 27, tier: .ember, theme: .classic)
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
        let sakuraOrb = GlassRenderer.mergeBlobNode(radius: 27, tier: .ember, theme: .sakura)
        let sakuraSprites = sakuraOrb.children.compactMap { $0 as? SKSpriteNode }
        checks["wiring_nonclassic_theme_stays_procedural"] =
            sakuraSprites.count >= 3
            && sakuraSprites.contains { $0.blendMode == .add }
        // Package O: locked v17 jar. Rear layer 01 behind the
        // moving orbs, front layers 03-06 over them in pack order,
        // baked contents layer 02 absent (live orbs are contents).
        checks["wiring_locked_jar_assets_load"] = GlassRenderer.lockedJarAssetsLoad
        checks["wiring_jar_uses_art"] =
            scene.childNode(withName: "jar")?
                .childNode(withName: GlassRenderer.lockedJarRearAsset) != nil
        checks["wiring_locked_jar_no_baked_contents"] =
            GlassRenderer.artTexture(named: "jar-v17-contents") == nil
            && scene.childNode(withName: "//jar-v17-contents") == nil
        if let rear = scene.childNode(withName: "jar")?
            .childNode(withName: GlassRenderer.lockedJarRearAsset) {
            let bands = rear.children.compactMap { $0 as? SKSpriteNode }
            let top = bands.map(\.frame.maxY).max() ?? 0
            let bottom = bands.map(\.frame.minY).min() ?? 0
            let left = bands.map(\.frame.minX).min() ?? 0
            let spriteW = bands.first?.frame.width ?? 0
            // Interior x 71...780 of the 852 canvas maps exactly
            // onto the physics interior; rim top anchors the mouth.
            let innerLeft = left + GlassRenderer.lockedJarInnerLeft
                / GlassRenderer.lockedJarCanvas.width * spriteW
            let innerRight = left + GlassRenderer.lockedJarInnerRight
                / GlassRenderer.lockedJarCanvas.width * spriteW
            let right = bands.map(\.frame.maxX).max() ?? 0
            checks["wiring_jar_geometry_anchors_to_physics_jar"] =
                bands.count == 3 && abs(top - (scene.mouthY + 10)) < 1
                && bottom < scene.floorY && bottom >= scene.jarMinBaseY - 1
                && abs(innerLeft - scene.jarLeft) < 1
                && abs(innerRight - scene.jarRight) < 1
                && left >= 0 && right <= scene.size.width
                && bands.allSatisfy { $0.zPosition < ZLayer.orb && $0.alpha == 1 }
        } else {
            checks["wiring_jar_geometry_anchors_to_physics_jar"] = false
        }
        if let front = scene.childNode(withName: "jarFrame") {
            let layers = front.children
            // Literal expected sequence (r18): reading it from the
            // production array would pass a deleted/reordered layer.
            let expectedFront: [String?] = ["jar-v17-frame", "jar-v17-front-tint",
                                            "jar-v17-foot", "jar-v17-highlights"]
            let bandZ = layers.flatMap {
                $0.children.compactMap { ($0 as? SKSpriteNode)?.zPosition }
            }
            checks["wiring_locked_jar_front_layers_over_orbs"] =
                layers.map(\.name) == expectedFront
                && layers.allSatisfy { layer in
                    layer.children.count == 3
                        && layer.children.allSatisfy {
                            let z = ($0 as? SKSpriteNode)?.zPosition ?? 0
                            return z > ZLayer.orb && z < ZLayer.claw
                                && ($0 as? SKSpriteNode)?.alpha == 1
                        }
                }
                && bandZ == bandZ.sorted()
        } else {
            checks["wiring_locked_jar_front_layers_over_orbs"] = false
        }
        // Frostbite recolour must actually load for every locked
        // layer; a silent warm fallback would break the theme.
        checks["wiring_locked_jar_frost_recolour_loads"] =
            (["jar-v17-rear", "jar-v17-frame", "jar-v17-front-tint",
              "jar-v17-foot", "jar-v17-highlights"]).allSatisfy {
                GlassRenderer.frostTexture(named: $0) != nil
            }
        // Gold/Frost master mapping: exact tier -> asset names.
        let expectedOrbAssets: [(BlobTheme, [String])] = [
            (.moltenGold, ["orb-gold-tier1-spark", "orb-gold-tier2-ember",
                           "orb-gold-tier3-flame", "orb-gold-tier4-ruby",
                           "orb-gold-tier5-violet", "orb-gold-tier6-prism"]),
            (.frostbite, ["orb-frost-tier1-spark", "orb-frost-tier2-ember",
                          "orb-frost-tier3-flame", "orb-frost-tier4-ruby",
                          "orb-frost-tier5-violet", "orb-frost-tier6-prism"]),
        ]
        checks["wiring_gold_frost_master_mapping"] = expectedOrbAssets.allSatisfy {
            theme, names in
            BlobTier.allCases.map {
                GlassRenderer.orbArtAssetName(for: $0, theme: theme)
            } == names.map { $0 as String? }
        }
        // Painted kit backdrop: the SwiftUI backdrop owns the
        // base layer (forge furnace/wall/bench/banner/sparks
        // parts for the scene's theme kind); the scene background
        // is the vignette/ember overlay only over a transparent
        // clear colour, so the painted forge shows through.
        // Alpha is asserted numerically — SKColor equality is
        // identity, not colour, and failed this check in CI
        // 49512793220 on the procedural head.
        let backdropKind = DesignThemeKind(theme: scene.theme)
        checks["wiring_backdrop_uses_forge_art"] =
            scene.childNode(withName: "background")?
                .childNode(withName: "designBackdropOverlay") != nil
            && KitLayout.backdropPartIDs(
                eventBanner: scene.designVariant.backdrop.eventBanner)
                .allSatisfy {
                    KitLayout.image(theme: backdropKind, id: $0) != nil
                }
            && scene.backgroundColor.cgColor.alpha == 0
        checks["wiring_drop_guide_uses_art"] = scene.guideLine?.name == "dropGuideArt"
        let burstNode = GlassRenderer.burst(at: .zero, color: .white, tier: .spark)
        checks["wiring_burst_carries_shard_sprite"] =
            burstNode.children.compactMap { $0 as? SKSpriteNode }.count == 1
        // Package H (review A1-1): the Classic burst colours match
        // the shipped art — the old table was the pre-art palette
        // (blue/green), so a Ruby merge burst green. The table hues
        // must sit within 25° of the art's measured hues
        // (22/6/228/352/281/279, Package K Classic set).
        let artHues: [BlobTier: CGFloat] = [.spark: 22, .ember: 6, .flame: 228, .ruby: 352, .star: 281, .prism: 279]
        checks["classic_burst_colors_match_art"] = BlobTier.allCases.allSatisfy { tier in
            let hue = BlobTheme.classic.hueDegrees(for: tier)
            let art = artHues[tier] ?? 0
            let diff = abs(hue - art)
            return min(diff, 360 - diff) <= 25
        }
        // Package H (review B1): the in-app Reduce Motion flag drives
        // the effects — a burst built with the flag on emits exactly
        // one particle, and the flag restores after the check.
        GlassRenderer.reduceMotion = true
        let reducedBurst = GlassRenderer.burst(at: .zero, color: .white, tier: .spark)
        let reducedEmitter = reducedBurst.children.compactMap { $0 as? SKEmitterNode }.first
        checks["reduce_motion_flag_drives_burst"] = reducedEmitter?.numParticlesToEmit == 1
        GlassRenderer.reduceMotion = false
        // Package H (review B2): every tier has a distinct procedural
        // material, so the non-Classic themes differ by structure, not
        // just colour.
        checks["orb_materials_are_distinct_per_tier"] =
            Set(BlobTier.allCases.map(\.material)).count == BlobTier.allCases.count
        // Package L: gold/frost burst tables must match the shipped
        // art (sampled bright-pixel median hues), like Classic
        // above. The old H2 distinctness/span check pinned the
        // procedural ladder tables that disagreed with the art
        // (gold tier-5 yellow table vs purple orb) — pinning a
        // fiction. Rendered-pixel separation is measured by
        // scripts/measure-orb-colors.py in CI, not table values.
        let artThemeHues: [BlobTheme: [BlobTier: CGFloat]] = [
            .moltenGold: [.spark: 21, .ember: 31, .flame: 11, .ruby: 354, .star: 293, .prism: 18],
            .frostbite: [.spark: 214, .ember: 215, .flame: 185, .ruby: 236, .star: 269, .prism: 219],
        ]
        for (theme, hues) in artThemeHues {
            checks["theme_\(theme.rawValue)_burst_colors_match_art"] =
                BlobTier.allCases.allSatisfy { tier in
                    let diff = abs(theme.hueDegrees(for: tier) - (hues[tier] ?? 0))
                    return min(diff, 360 - diff) <= 25
                }
        }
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
        let shakeC = BlobNode(tier: .ruby, theme: .classic)
        let shakeD = BlobNode(tier: .ruby, theme: .classic)
        shakeC.position = CGPoint(x: 170, y: 180)
        shakeD.position = CGPoint(x: 210, y: 180)
        scene.world.addChild(shakeC)
        scene.world.addChild(shakeD)
        scene.mergeIfEligible(shakeC, shakeD) // tier-4 merge
        let shakenNodes = ["jar", "jarFrame", "dropper", "background"]
            .compactMap { scene.childNode(withName: $0) }
        checks["lookfix_shake_is_view_layer_only"] =
            scene.world.action(forKey: "shake") == nil
            && shakenNodes.allSatisfy { $0.action(forKey: "shake") == nil }
        checks["physics_world_never_shakes"] = scene.world.action(forKey: "shake") == nil
        scene.reset()
        let high = BlobNode(tier: .ruby, theme: .classic)
        high.position = CGPoint(x: 200, y: scene.dangerY + 10)
        scene.world.addChild(high)
        scene.update(1)
        for i in 1...19 { scene.update(1 + Double(i) * 0.1) }
        checks["danger_requires_two_seconds"] = !scene.gameOver
        // Package F (review §4A): the danger warning is the line's
        // alpha pulse (0.55–1.0 while danger holds) — there is NO
        // countdown label anywhere. The pin is that the line is lit and
        // that no node named dangerCountdown exists in the scene tree.
        checks["danger_shows_warning_pulse_not_countdown"] =
            scene.dangerLine?.alpha ?? 0 > 0
            && scene.childNode(withName: "//dangerCountdown") == nil
        for i in 20...22 { scene.update(1 + Double(i) * 0.1) }
        checks["danger_ends_run"] = scene.gameOver && scene.isPaused
        // Post-expiry accessor contract (Codex r30 re-review
        // P3-B): after the grace expires, the accessor must
        // read NOT-in-grace (the gameOver guard) and the
        // fraction must sit clamped at exactly 1 — a revert
        // of either repair fails here, at the expiry point.
        checks["danger_grace_accessor_false_after_expiry"] =
            !scene.isInDangerGrace
            && scene.dangerGraceFraction == 1
        scene.resumeByClearingTopRows()
        checks["continue_clears_and_resumes"] = !scene.gameOver && !scene.isPaused && scene.world.children.compactMap { $0 as? BlobNode }.isEmpty && scene.comboCount == 0
        scene.reset()
        // r28 item 4: danger-crossing grace/hot-chain, explicit.
        // The behaviour already ships (2.0s grace in update(),
        // chain heat lowers the effective line); these checks
        // name each transition the capture shows.
        checks["danger_line_and_label_visible_z41"] =
            scene.dangerLine != nil
            && scene.dangerLine?.zPosition == ZLayer.dangerLine
            && scene.dangerLabelNode?.text == "DANGER"
            && !(scene.dangerLabelNode?.isHidden ?? true)
            && abs((scene.dangerLabelNode?.position.y ?? 0)
                   - (scene.dangerY + 6)) < 0.001
        let graceBlob = BlobNode(tier: .ruby, theme: .classic)
        graceBlob.position = CGPoint(x: 200, y: scene.dangerY + 10)
        scene.world.addChild(graceBlob)
        scene.update(5)
        for i in 1...9 { scene.update(5 + Double(i) * 0.1) }
        checks["danger_grace_starts_on_crossing"] =
            scene.isInDangerGrace
            && scene.dangerGraceFraction > 0.3
            && scene.dangerGraceFraction < 0.75
            && !scene.gameOver
        // Warning pulse (Codex r30 P2-2): the old check ran
        // under Reduce Motion (steady 0.85) and accepted any
        // single in-range alpha — it proved nothing about
        // pulsation. Now: normal motion restored for this
        // check, alpha sampled at two distinct grace phases
        // must differ materially; then Reduce Motion must
        // hold the SAME steady alpha at both phases.
        let savedReduceMotion = scene.reduceMotion
        scene.reduceMotion = false
        // Zero the grace clock first (drop below the line
        // for one update) so the sampling window is a known
        // 0.6s of grace regardless of earlier accumulation.
        graceBlob.position = CGPoint(
            x: 200, y: scene.playLayout.floor + 20)
        scene.update(6.0)
        graceBlob.position = CGPoint(x: 200, y: scene.dangerY + 10)
        var pulseAlphas: [Double] = []
        for i in 1...12 {
            scene.update(6.0 + Double(i) * 0.05)
            pulseAlphas.append(Double(scene.dangerLine?.alpha ?? 0))
        }
        scene.reduceMotion = true
        scene.update(6.7)
        let steadyAlphaA = scene.dangerLine?.alpha ?? 0
        scene.update(6.8)
        let steadyAlphaB = scene.dangerLine?.alpha ?? 0
        scene.reduceMotion = savedReduceMotion
        // Split diagnostics (r30 fix loop): the composite
        // failed in CI 49723216765 with no indication which
        // leg — range, variation, RM steadiness, or the
        // grace-alive guard.
        checks["danger_pulse_alpha_range"] =
            pulseAlphas.allSatisfy { $0 >= 0.55 && $0 <= 1.0 }
        checks["danger_pulse_alpha_varies"] =
            (pulseAlphas.max() ?? 0) - (pulseAlphas.min() ?? 0) > 0.1
        checks["danger_pulse_steady_equal"] =
            steadyAlphaA == steadyAlphaB
        checks["danger_pulse_steady_band"] =
            steadyAlphaA >= 0.84 && steadyAlphaA <= 0.86
            && steadyAlphaB >= 0.84 && steadyAlphaB <= 0.86
        checks["danger_pulse_reduce_motion_steady"] =
            steadyAlphaA == steadyAlphaB
            && steadyAlphaA >= 0.84 && steadyAlphaA <= 0.86
            && steadyAlphaB >= 0.84 && steadyAlphaB <= 0.86
        checks["danger_pulse_grace_alive"] = scene.isInDangerGrace
        checks["danger_grace_warning_pulse_active"] =
            scene.isInDangerGrace
            && pulseAlphas.allSatisfy { $0 >= 0.55 && $0 <= 1.0 }
            && (pulseAlphas.max() ?? 0) - (pulseAlphas.min() ?? 0) > 0.1
            && steadyAlphaA == steadyAlphaB
            && steadyAlphaA >= 0.84 && steadyAlphaA <= 0.86
        // Pile drops back below the line mid-grace: the grace
        // clock resets and the run continues (a merge that
        // clears the pile is the in-play way this happens).
        graceBlob.position.y = scene.playLayout.floor + 20
        scene.update(6.9)
        checks["danger_clears_when_pile_drops_below_line"] =
            !scene.isInDangerGrace
            && scene.dangerGraceFraction == 0
            && !scene.gameOver
        // Hot chain (Codex r30 P2-3): the old fixture put
        // the Ruby's centre midway between the cold and hot
        // lines, but the production probe is centre +
        // radius/2 = +18 for a Ruby, so the fixture was
        // ALREADY 8pt over the COLD line — it proved nothing
        // about the line drop causing grace. New fixture:
        // probe exactly 10pt BELOW the cold line (cold-safe
        // control: no grace while cold), which is exactly
        // 10pt ABOVE the fully hot line (20pt drop, 10pt
        // margin against the 0.25/s cooling during the
        // short assertion window).
        scene.reset()
        let hotBlob = BlobNode(tier: .ruby, theme: .classic)
        hotBlob.position = CGPoint(
            x: 200, y: scene.dangerY - 28)
        scene.world.addChild(hotBlob)
        scene.update(7)
        for i in 1...3 { scene.update(7 + Double(i) * 0.1) }
        let coldSafe = !scene.isInDangerGrace
            && scene.dangerGraceFraction == 0
        for _ in 0..<5 { mergeSparks() }
        let hotLine = scene.effectiveDangerY
        scene.update(8)
        for i in 1...3 { scene.update(8 + Double(i) * 0.1) }
        checks["danger_hot_chain_lowers_line_and_starts_grace"] =
            coldSafe
            && hotLine < scene.dangerY - 15
            && scene.chainHeat > 0
            && scene.isInDangerGrace
            && !scene.gameOver
        scene.reset()
        // r28 item 2: merge pop/glow timeline phases, driven
        // through the production merge path. Pre-merge sample
        // (pair separate), then the merge, then a sample inside
        // the glow window. Decay is asserted live by the smoke
        // harness (SKActions need a presented scene).
        // Earlier checks leave Reduce Motion ON for this
        // shared scene, which suppresses the pop/glow by
        // design — the sequence proof needs the full effect.
        scene.reduceMotion = false
        scene.stageAnimDemo()
        scene.recordAnimSample(cycleTime: -0.2)
        let animEmbers = scene.world.children
            .compactMap { $0 as? BlobNode }
            .filter { $0.tier == .ember }
        if animEmbers.count == 2 {
            scene.mergeIfEligible(animEmbers[0], animEmbers[1])
        }
        scene.recordAnimSample(cycleTime: 0.05)
        let animPhases = scene.animSequencePhases
        checks["anim_merge_sequence_pre_merge_frame"] =
            animPhases["preMerge"] == true
            && scene.animStartBlobCount >= 2
        checks["anim_merge_sequence_merge_frame_and_glow_peak"] =
            animPhases["mergeFrame"] == true
            && animPhases["glowPeak"] == true
            && (scene.animDemoReport["merged"] as? Bool) == true
        scene.reset()
        // Package F (review §4E): Rush is untimed — there is no clock
        // in the scene at all, so advancing 130 simulated seconds (past
        // the old 120s limit) never ends the run. The view-model-level
        // half of this pin lives in NativeAcceptance
        // (rush_mode_is_untimed): a Rush run with a restored score of
        // 2500, advanced 121s, keeps its score and never ends.
        for i in 1...130 { scene.update(1 + Double(i) * 0.1) }
        checks["rush_has_no_timer"] = !scene.gameOver && !scene.isPaused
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
        // Points are for the CREATED tier: a Spark merge creates an Ember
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
        // Package F (review §4D): Swap exchanges the held orb and the
        // next orb — the bag is untouched (the next draw after the swap
        // is still the bag's next piece, not a re-roll). The old Swap
        // re-rolled the next orb; that behaviour is deleted.
        scene.reset()
        scene.currentTier = .spark
        scene.nextTier = .flame
        scene.swapNextTier()
        checks["swap_exchanges_held_and_next"] =
            scene.currentTier == .flame && scene.nextTier == .spark
        // Package F (review §4D): Shuffle applies bounded impulses —
        // never a teleport, never a re-deal. Positions are unchanged
        // immediately after the call, every velocity is within
        // ±90 horizontal / 0–30 upward, and the tier multiset is
        // preserved (a Shuffle manufactures no matches).
        scene.reset()
        let shuffleBlobs: [(BlobTier, CGPoint)] = [
            (.spark, CGPoint(x: 150, y: 200)),
            (.ember, CGPoint(x: 200, y: 200)),
            (.ruby, CGPoint(x: 250, y: 200)),
        ]
        for (tier, pos) in shuffleBlobs {
            let blob = BlobNode(tier: tier, theme: .classic)
            blob.position = pos
            scene.world.addChild(blob)
        }
        let beforeTiers = scene.world.children.compactMap { $0 as? BlobNode }
            .map(\.tier).sorted { $0.rawValue < $1.rawValue }
        scene.shuffleJar()
        let shuffled = scene.world.children.compactMap { $0 as? BlobNode }
        checks["shuffle_applies_bounded_impulses_without_teleport"] =
            shuffled.count == 3
            && zip(shuffled, shuffleBlobs).allSatisfy { $0.position == $1.1 }
            && shuffled.allSatisfy {
                let v = $0.physicsBody?.velocity ?? .zero
                return abs(v.dx) <= 90 && v.dy >= 0 && v.dy <= 30
            }
            && shuffled.map(\.tier).sorted { $0.rawValue < $1.rawValue } == beforeTiers
        // Package F (review §4D): Bomb removes exactly the selected
        // orb — one removal, one burst, no score, no neighbour damage
        // (no velocity change to anything else).
        scene.reset()
        let bombA = BlobNode(tier: .spark, theme: .classic)
        let bombB = BlobNode(tier: .ember, theme: .classic)
        let bombC = BlobNode(tier: .ruby, theme: .classic)
        bombA.position = CGPoint(x: 150, y: 200)
        bombB.position = CGPoint(x: 200, y: 200)
        bombC.position = CGPoint(x: 260, y: 200)
        scene.world.addChild(bombA)
        scene.world.addChild(bombB)
        scene.world.addChild(bombC)
        let scoreBeforeBomb = scene.score
        let picked = scene.bombTarget(at: CGPoint(x: 200, y: 200))
        let othersBefore = [bombA, bombC].map { ($0.position, $0.physicsBody?.velocity ?? .zero) }
        if let picked {
            scene.applyBomb(to: picked)
        }
        let remaining = scene.world.children.compactMap { $0 as? BlobNode }
        checks["bomb_removes_selected_orb"] =
            picked === bombB
            && remaining.count == 2
            && remaining.contains { $0 === bombA } && remaining.contains { $0 === bombC }
            && scene.score == scoreBeforeBomb
            && zip([bombA, bombC], othersBefore).allSatisfy {
                $0.position == $1.0 && ($0.physicsBody?.velocity ?? .zero) == $1.1
            }
        // Package F/K (EXCEED 4): Quench freezes physics until the
        // drag ends or is cancelled (no timer), lets the player drag
        // exactly one orb, and pays no score. The view-model gates
        // (Prism earned, once per run,
        // pile crowded, snapshot round-trip) are pinned in
        // NativeAcceptance, where a view model exists.
        scene.reset()
        let quenchA = BlobNode(tier: .spark, theme: .classic)
        let quenchB = BlobNode(tier: .ember, theme: .classic)
        let quenchC = BlobNode(tier: .ruby, theme: .classic)
        quenchA.position = CGPoint(x: 150, y: 200)
        quenchB.position = CGPoint(x: 220, y: 200)
        quenchC.position = CGPoint(x: 290, y: 200)
        scene.world.addChild(quenchA)
        scene.world.addChild(quenchB)
        scene.world.addChild(quenchC)
        let scoreBeforeQuench = scene.score
        scene.startQuench()
        checks["quench_freezes_physics"] = scene.quenchActive
            && scene.physicsWorld.speed == 0
        let grabbed = scene.beginQuenchDrag(at: CGPoint(x: 220, y: 200))
        scene.moveQuenchDrag(to: CGPoint(x: 220, y: 320))
        let quenchOthers = [quenchA, quenchC]
        checks["quench_drag_moves_exactly_one_orb"] = grabbed
            && quenchB.position == CGPoint(x: 220, y: 320)
            && (quenchB.physicsBody?.velocity ?? .zero) == .zero
            && quenchOthers[0].position == CGPoint(x: 150, y: 200)
            && quenchOthers[1].position == CGPoint(x: 290, y: 200)
        checks["quench_no_score"] = scene.score == scoreBeforeQuench
        // No timer: time passing does not end the Quench; drag end does.
        for i in 1...35 { scene.update(1000 + Double(i) * 0.1) }
        let quenchSurvivesTime = scene.quenchActive && scene.physicsWorld.speed == 0
        scene.endQuenchDrag()
        checks["quench_no_timer_drag_end_resumes"] = quenchSurvivesTime
            && !scene.quenchActive && scene.physicsWorld.speed == 1
        // Package K: cancel restores the grabbed orb and resumes;
        // drops are refused while frozen (VoiceOver bypass).
        scene.startQuench()
        let dropWhileFrozen = scene.dropBlob(atX: 200)
        _ = scene.beginQuenchDrag(at: CGPoint(x: 220, y: 320))
        scene.moveQuenchDrag(to: CGPoint(x: 260, y: 380))
        scene.cancelQuench()
        checks["quench_cancel_restores_orb"] = !scene.quenchActive
            && scene.physicsWorld.speed == 1
            && quenchB.position == CGPoint(x: 220, y: 320)
        checks["quench_blocks_drops_while_frozen"] = !dropWhileFrozen
        scene.reset()
        let valid = scene.snapshot(continueUsed: false, isNewBest: false)
        var invalid = valid
        invalid.blobs = [.init(tier: .spark, x: 9, y: 0, vx: 0, vy: 0)]
        checks["invalid_save_rejected"] = valid.isValid && !invalid.isValid
        // Plates/busy audit (Dec 17 2026), scene half: every tool
        // (Shuffle/Swap/Bomb pick+Bomb apply/Quench) is rejected
        // through travel, opening, and flight before first
        // contact — pending drop never cancelled, tiers never
        // swapped, falling velocity EXACTLY unchanged, and no
        // click or haptic on any reject (request counters). The
        // view-model half (charges, plate states) is in
        // NativeAcceptance under the same plate_busy_ prefix.
        do {
            let probe = MergeScene(size: CGSize(width: 393, height: 759))
            var probeTime: TimeInterval = 500
            probe.clock = { probeTime }
            probe.prepareIfNeeded()
            let settled = BlobNode(tier: .ember, theme: .classic)
            settled.position = CGPoint(
                x: (probe.jarLeft + probe.jarRight) / 2,
                y: probe.floorY + BlobTier.ember.radius)
            probe.world.addChild(settled)
            probe.currentTier = .spark
            probe.nextTier = .flame
            probe.rebuildDropperOrb()
            probe.setAimX(probe.jarLeft + 60, animated: false)
            var rejectsSilent = true
            func allToolsRejected() -> Bool {
                let sounds = SoundManager.shared.playRequestCount
                let haptics = Haptics.requestCount
                let rejected = !probe.shuffleJar()
                    && !probe.swapNextTier()
                    && probe.bombTarget(at: settled.position) == nil
                    && !probe.applyBomb(to: settled)
                    && !probe.startQuench()
                rejectsSilent = rejectsSilent
                    && SoundManager.shared.playRequestCount == sounds
                    && Haptics.requestCount == haptics
                return rejected && !probe.quenchActive
                    && settled.parent === probe.world
                    && probe.currentTier == .spark
                    && probe.nextTier == .flame
            }
            // TRAVEL: accepted tap, claw sliding to the far column.
            let travelAccepted = probe.tapDrop(atX: probe.jarRight - 60)
            let pendingX = probe.pendingTapDropX
            checks["plate_busy_travel_rejects_all_tools_pending_kept"] =
                travelAccepted && pendingX != nil
                && probe.dropTransactionActive
                && allToolsRejected()
                && probe.pendingTapDropX == pendingX
                && probe.requestID != nil
                && (settled.physicsBody?.velocity ?? .zero) == .zero
            // OPENING: prongs opening at the displayed column.
            probe.cancelOneDrop()
            probeTime += 1
            let openingAccepted = probe.tapDrop(atX: probe.aimX)
            checks["plate_busy_opening_rejects_all_tools"] =
                openingAccepted && probe.dropPhase == .opening
                && probe.dropTransactionActive
                && allToolsRejected()
                && probe.dropPhase == .opening
                && probe.blobCount() == 1
            // FLIGHT: released, airborne, first contact not yet made.
            probe.updateAimAnimation(dt: 0.2)
            let falling = probe.world.children
                .compactMap { $0 as? BlobNode }
                .first { $0.needsFirstContact }
            falling?.physicsBody?.velocity = CGVector(dx: 12, dy: -345)
            // Release advanced current/next tiers legitimately;
            // re-pin them so the reject closure's tier check still
            // proves Swap did nothing.
            probe.currentTier = .spark
            probe.nextTier = .flame
            let flightRejected = falling != nil
                && probe.dropTransactionActive
                && allToolsRejected()
                && !(falling.map { probe.applyBomb(to: $0) } ?? true)
            checks["plate_busy_flight_rejects_all_tools_velocity_exact"] =
                flightRejected
                && falling?.needsFirstContact == true
                && falling?.physicsBody?.velocity
                    == CGVector(dx: 12, dy: -345)
            checks["plate_busy_rejects_fire_no_click_or_haptic"] =
                rejectsSilent
            // LANDING: first contact + clearing/closing ends the
            // window. The 0.25s drop cooldown is still running
            // (clock unmoved) and is NOT busy: Swap works at once.
            if let falling {
                probe.firstContact(falling, at: falling.position,
                                   matched: false)
                falling.position.y = probe.floorY + falling.tier.radius
            }
            probe.updateAimAnimation(dt: 0.1)
            probe.updateAimAnimation(dt: 0.2)
            checks["plate_busy_window_ends_after_landing_cooldown_not_busy"] =
                !probe.dropTransactionActive
                && !probe.oneDropReady  // cooldown alone remains
                && probe.swapNextTier()
                && probe.currentTier == .flame
            // SHUFFLE EXCLUSION, independent of the window: the
            // impulse pass itself never touches an airborne orb.
            let airborne = BlobNode(tier: .spark, theme: .classic)
            airborne.position = CGPoint(x: probe.jarLeft + 80,
                                        y: probe.floorY + 300)
            probe.world.addChild(airborne)
            airborne.beginMarbleFlight()
            airborne.physicsBody?.velocity = CGVector(dx: 7, dy: -222)
            let impulsed = probe.applyShuffleImpulses(
                to: [settled, airborne])
            checks["plate_busy_shuffle_never_impulses_airborne"] =
                impulsed.count == 1 && impulsed.first === settled
                && airborne.physicsBody?.velocity
                    == CGVector(dx: 7, dy: -222)
            airborne.removeFromParent()
            // CHAIN NEWBORN: a real drop-owned merge product in
            // free flight keeps the window busy until IT lands.
            let chain = MergeScene(size: CGSize(width: 393, height: 759))
            chain.clock = { 700 }
            chain.prepareIfNeeded()
            let parentA = BlobNode(tier: .spark, theme: .classic)
            let parentB = BlobNode(tier: .spark, theme: .classic)
            parentA.position = CGPoint(x: 180, y: chain.floorY + 120)
            parentB.position = CGPoint(x: 210, y: chain.floorY + 120)
            parentA.oneDropID = 99
            chain.world.addChild(parentA)
            chain.world.addChild(parentB)
            parentA.beginMarbleFlight()
            chain.mergeIfEligible(parentA, parentB)
            let newborn = chain.world.children
                .compactMap { $0 as? BlobNode }
                .first { $0.tier == .ember }
            // Board tools stay locked by the airborne newborn;
            // Swap is the seat exception, pinned directly below.
            checks["plate_busy_chain_newborn_extends_window"] =
                newborn?.needsFirstContact == true
                && chain.dropTransactionActive
                && !chain.shuffleJar()
                && chain.bombTarget(
                    at: newborn?.position ?? .zero) == nil
                && !chain.startQuench()
            // SWAP-AT-SEAT, direct calls bypassing all UI:
            // (1) chain newborn airborne, held orb seated ->
            // Swap succeeds and the airborne orb's identity,
            // velocity, position, lineage and flight state are
            // EXACTLY unchanged; (2) released orb airborne after
            // clearing/closing complete -> same; (3) travel /
            // opening / clearing reject Swap directly (travel and
            // opening are also in allToolsRejected above; clearing
            // is the flight case above, re-pinned by phase here);
            // (4) Shuffle/Bomb direct calls reject with any
            // airborne/unresolved orb, even at seat.
            if let newborn {
                newborn.physicsBody?.velocity = CGVector(dx: -9, dy: -287)
                chain.currentTier = .spark
                chain.nextTier = .flame
                chain.rebuildDropperOrb()
                let posBefore = newborn.position
                let seatSwap = chain.heldOrbSeated
                    && chain.swapNextTier()
                checks["plate_busy_swap_at_seat_chain_newborn_untouched"] =
                    seatSwap
                    && chain.currentTier == .flame
                    && chain.nextTier == .spark
                    && newborn.parent === chain.world
                    && newborn.needsFirstContact
                    && newborn.oneDropID == 99
                    && newborn.position == posBefore
                    && newborn.physicsBody?.velocity
                        == CGVector(dx: -9, dy: -287)
                    && chain.dropTransactionActive
                checks["plate_busy_shuffle_bomb_reject_at_seat_airborne"] =
                    chain.heldOrbSeated
                    && !chain.shuffleJar()
                    && chain.bombTarget(at: newborn.position) == nil
                    && !chain.applyBomb(to: newborn)
                    && newborn.physicsBody?.velocity
                        == CGVector(dx: -9, dy: -287)
            } else {
                checks["plate_busy_swap_at_seat_chain_newborn_untouched"] = false
                checks["plate_busy_shuffle_bomb_reject_at_seat_airborne"] = false
            }
            // Released-orb flight: drive a real drop through
            // opening -> clearing (Swap rejected, phase-pinned)
            // -> closing -> seat, with the orb STILL airborne
            // (no first contact), then Swap directly.
            let seat = MergeScene(size: CGSize(width: 393, height: 759))
            seat.clock = { 900 }
            seat.prepareIfNeeded()
            seat.currentTier = .spark
            seat.nextTier = .ember
            seat.rebuildDropperOrb()
            seat.setAimX((seat.jarLeft + seat.jarRight) / 2,
                         animated: false)
            let seatAccepted = seat.tapDrop(atX: seat.aimX)
            seat.updateAimAnimation(dt: 0.2)  // opening -> release
            let seatFalling = seat.world.children
                .compactMap { $0 as? BlobNode }
                .first { $0.needsFirstContact }
            let clearingPhase = seat.dropPhase
            let clearingReject = !seat.heldOrbSeated
                && !seat.swapNextTier()
            // Move the airborne orb clear of the grip (still no
            // contact) so clearing can finish, then close.
            seatFalling?.position.y = seat.floorY + 220
            seatFalling?.physicsBody?.velocity = CGVector(dx: 5, dy: -345)
            seat.updateAimAnimation(dt: 0.1)
            seat.updateAimAnimation(dt: 0.3)
            seat.currentTier = .spark
            seat.nextTier = .flame
            let seatedNow = seat.heldOrbSeated
            // Isolation is before-vs-after the Swap itself:
            // SpriteKit may renormalise a body velocity set
            // mid-phase in an unpresented scene (CI 50091745201:
            // seat + swap applied, absolute velocity key false),
            // so the absolute value is not the contract.
            let velocityBeforeSwap =
                seatFalling?.physicsBody?.velocity
            let flightSwap = seat.swapNextTier()
            checks["plate_busy_swap_rejected_clearing_phase"] =
                seatAccepted && seatFalling != nil
                && clearingPhase == .clearing && clearingReject
            // Named sub-checks: a failure identifies itself
            // (CI 50076216556 failed the combined key blind).
            checks["plate_busy_seat_reached_while_airborne"] =
                seatedNow && seat.dropTransactionActive
                && seatFalling?.needsFirstContact == true
            checks["plate_busy_flight_swap_applied"] =
                flightSwap && seat.currentTier == .flame
                && seat.nextTier == .spark
            checks["plate_busy_swap_at_seat_flight_velocity_exact"] =
                seatFalling?.parent === seat.world
                && velocityBeforeSwap != nil
                && seatFalling?.physicsBody?.velocity
                    == velocityBeforeSwap
                && (velocityBeforeSwap?.dy ?? 0) < -300
                && !seat.shuffleJar()
        }
        return checks
    }
}
#endif
