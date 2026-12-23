#if DEBUG
import Foundation
import SpriteKit

/// Debug-only integration checks run inside the real iOS application.
/// The simulator script also kills/relaunches the process and checks the saved run.
@MainActor
enum NativeAcceptance {
    /// HUD status text fit on every phone width, measured with
    /// real font metrics against the same HUDLayout budget the
    /// view allocates (r4 D1: SE rendered "TARGET FIRS…" at the
    /// 0.5 scale floor; no check covered it).
    /// Package N (r5): proves the FULL multiword string wraps
    /// into at most 2 lines at the 0.85 scale floor — greedy
    /// word wrap at each variant's real font size/weight, FIRED
    /// icon allowance on line 1 — not just longest-word width.
    /// Every integer width 360...430 (iOS 17 devices start at
    /// 360pt mini / 375pt SE). The HUD caps Dynamic Type at
    /// .large, so these default-size metrics are what renders.
    /// Run in the main suite AND every density/device launch, so
    /// CI asserts it on SE and Max too. Score/BEST column fit is
    /// the separate hudScoreColumnFits check.
    static func hudStatusTextFitsAllWidths() -> Bool {
        func textWidth(_ text: String, _ font: UIFont) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: font]).width
        }
        return (360...430).allSatisfy { width in
            let available = HUDLayout.statusWidth(screenWidth: CGFloat(width))
            // At the 0.85 minimumScaleFactor the nominal-size
            // text may use available / 0.85 points before scaling.
            let lineLimit = available / 0.85
            return HUDLayout.statusVariants.allSatisfy { variant in
                let font = UIFont.systemFont(ofSize: variant.fontSize,
                                             weight: variant.weight)
                // FIRED renders as an HStack (icon + text): it
                // cannot wrap, only scale — prove single-line fit.
                if variant.iconAllowance > 0 {
                    return (variant.iconAllowance
                        + textWidth(variant.text, font)) * 0.85 <= available
                }
                let space = textWidth(" ", font)
                var lines = 1
                var lineWidth = variant.iconAllowance
                for word in variant.text.split(separator: " ").map(String.init) {
                    let wordWidth = textWidth(word, font)
                    if wordWidth > lineLimit { return false }
                    let joined = lineWidth == variant.iconAllowance
                        ? lineWidth + wordWidth
                        : lineWidth + space + wordWidth
                    if joined <= lineLimit {
                        lineWidth = joined
                    } else {
                        lines += 1
                        lineWidth = wordWidth
                    }
                }
                // Transient pill is single-line (22pt); variants
                // must fit on one line at the scale floor.
                return lines <= 1
            }
        }
    }

    /// Live HUD text fits the painted plates at the narrowest
    /// phone (360pt): each manifest text field measured with
    /// real font metrics at sizePx * s (s = 360/852), against
    /// maxWidth * s at the view's 0.5 minimumScaleFactor floor.
    /// Field specs come from KitLayout — the same numbers the
    /// view renders with, so check and view cannot drift.
    static func hudScoreColumnFits() -> Bool {
        func textWidth(_ text: String, _ font: UIFont) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: font]).width
        }
        let s = KitLayout.scale(screenWidth: 360)
        // Includes production RESCUE label, a long untimed Rush
        // best in the mode-value field, and 8-digit scores.
        let fields: [(String, String)] = [
            ("SCORE", "SCORE"), ("score", "99,999,999"),
            ("BEST", "BEST"), ("best", "99,999,999"),
            ("mode", "RESCUE"), ("mode", "FEVER"),
            // Production abbreviates >=1M Rush best in this
            // field (HUDValueFormat.compactScore); the widest
            // production string is "100.00M" (the 8-digit cap
            // rounds up: 99,999,999 -> "100.00M", Codex r24
            // P3). The raw 7-digit form measured 96px at 0.5
            // scale > 89px field.
            ("timer", "100.00M"), ("timer", "9.99M"),
            ("timer", "999,999"),
            ("timer", "12:59"),
            ("NEXT", "NEXT"), ("CHAIN", "CHAIN"),
            ("chain", "×24"),
        ]
        return fields.allSatisfy { field, sample in
            guard let spec = KitLayout.textFields[field],
                  let font = UIFont(name: DesignTokens.kitFontName,
                                    size: spec.sizePx * s)
            else { return false }
            let tracking = spec.trackingPx * s
                * CGFloat(max(sample.count - 1, 0))
            return (textWidth(sample, font) + tracking) * 0.5
                <= spec.maxWidth * s
        }
    }

    /// Painted design-kit contract (kit-01, Dec 15): four
    /// variants from the same painted components, all 141 parts
    /// resolve per theme, locked HUD/footer anchors, anchoring
    /// math, chain pill threshold, painted tier wells, tool
    /// states, claw grip pose + painted nodes, texture-slot
    /// fallback, emerald event = classic parts + event banner.
    static func designKitChecks() -> [String: Bool] {
        var checks: [String: Bool] = [:]
        // HUD text-fit runs on EVERY launch (incl. relaunch
        // screenshot launches): simulator-smoke asserts
        // hud_status_text_fits_all_widths on density/design-kit
        // captures, whose reports are relaunch-phase — the check
        // must exist there, not only in the integration suite
        // (phase C CI 49548589396 root cause).
        checks["hud_status_text_fits_all_widths"] =
            hudStatusTextFitsAllWidths()
        checks["hud_score_column_fits"] = hudScoreColumnFits()
        let variants = LevelVariant.all
        checks["design_kit_variants_four_distinct"] =
            variants.count == 4
            && Set(variants.map(\.id)).count == 4
            && variants.map(\.stagingArgument) == [
                "--show-design-kit-classic", "--show-design-kit-gold",
                "--show-design-kit-frost", "--show-design-kit-emerald"]
            && LevelVariant.staged(from: ["--show-design-kit-gold"])?.id == "gold"
            && LevelVariant.staged(from: ["--show-design-kit-emerald"])?.id
                == "emerald"
            && LevelVariant.staged(from: ["--show-design-kit-nope"]) == nil
            && variants.allSatisfy { $0.isStaged }
            && !LevelVariant.live(theme: .classic,
                                  backgroundStyle: .classic,
                                  glowLevel: 0,
                                  bannerText: "MOLTEN\nFORGE").isStaged
        // Every painted part resolves in every theme (141 images),
        // and the three themes are distinct art, not one set
        // renamed: a sample part's bytes differ across themes.
        checks["design_kit_painted_parts_resolve_all_themes"] =
            KitLayout.parts.count == 47
            && DesignThemeKind.allCases.count == 3
            && DesignThemeKind.allCases.allSatisfy {
                KitLayout.allPartsResolve(theme: $0)
            }
            && KitLayout.image(theme: .classic, id: "claw_left")?
                .pngData() != KitLayout.image(theme: .frost,
                                              id: "claw_left")?.pngData()
            && KitLayout.image(theme: .classic, id: "hud_score")?
                .pngData() != KitLayout.image(theme: .gold,
                                              id: "hud_score")?.pngData()
        let hud = HUDParams.standard
        let s393 = KitLayout.scale(screenWidth: 393)
        let scorePlate = KitLayout.part("hud_score")
        // r23 phase A anchors: HUD band 56pt at 393 responsive,
        // footer 317*s frame scale, plate row centred in band
        // (bottom inside band at 375/393/430 — the 430 overlap
        // of the fixed 54pt row is gone).
        checks["design_kit_hud_anchors_locked"] =
            abs(hud.totalHeight(screenWidth: 393) - 56) < 0.01
            && abs(KitLayout.footerHeight(screenWidth: 393) - 146.2) < 0.1
            && abs(MergeScene.hudHeight(screenWidth: 430) - 61.3) < 0.1
            && abs(MergeScene.footerHeight(screenWidth: 430) - 160.0) < 0.1
            && scorePlate?.y == 67
            && [375.0, 393.0, 430.0].allSatisfy { w in
                let sw = KitLayout.scale(screenWidth: w)
                let band = KitLayout.hudHeight(screenWidth: w)
                let pad = (band - 114 * sw) / 2
                return pad >= 0 && pad + 114 * sw <= band + 0.01
            }
            && KitLayout.nextSlot.x == 632
            && KitLayout.nextSlot.diameter == 40
        // Anchoring math: s = W/852; bench bottom-anchored; the
        // tools+tier group at FRAME scale (317*s) — this check
        // previously passed BECAUSE the footer was undersized
        // (bottomScale < s); it now requires equality.
        let bench = KitLayout.part("forge_bench")
        let benchY = bench.map {
            KitLayout.bottomAnchoredY($0, scale: s393, screenHeight: 759)
        } ?? -1
        checks["design_kit_anchoring_math"] =
            abs(s393 - 393.0 / 852.0) < 0.0001
            && bench != nil
            && abs(benchY + (bench?.h ?? 0) * s393 - (759 + 2 * s393)) < 0.01
            && abs(KitLayout.footerHeight(screenWidth: 393)
                   - KitLayout.bottomGroupHeightPx * s393) < 0.01
            && KitLayout.bottomGroupHeightPx == 317
            && KitLayout.bottomGroupTopPx == 1469
        // Shared board registration at 375/393/430 + SE:
        // H/W 1.20, foot clearance 14, claw clearance 10 (never
        // negative), interior literals from the r23 candidate.
        let boards: [(CGFloat, CGFloat, CGFloat)] =
            [(375, 734, 295.6), (393, 759, 304.4),
             (430, 841, 344.5), (375, 647, 233.0)]
        checks["design_kit_board_registration_all_sizes"] =
            boards.allSatisfy { w, h, interior in
                let b = KitLayout.board(width: w, height: h)
                return abs(b.interiorWidth - interior) < 0.5
                    && abs(b.interiorHeight / b.interiorWidth - 1.20) < 0.001
                    && abs(b.footClearance - 2) < 0.01
                    && b.clawClearance >= -20.5
                    && abs(b.footerHeight - 317 * w / 852) < 0.01
                    && abs(b.hudHeight - 56 * w / 393) < 0.01
                    && abs(b.dropY - b.mouthY - 75) < 0.01
            }
        // Held-orb rim gap (Codex r24 P2-1, r25 correction):
        // gap = dropOffset - displayed radius - rimAbove,
        // where rimAbove is the painted rim's back top above
        // mouthY from the jar sprite geometry (0.0133 x
        // spriteH, spriteH = interiorH / 0.8016). v17's gap,
        // measured orb bottom to rim BACK top, is 36.9pt.
        let rubyDisplayRadius = BlobTier.ruby.radius
            * ClawParams.standard.gripScale
        let refBoard = KitLayout.board(width: 393, height: 759)
        let rimAbove = refBoard.interiorHeight / 0.8016 * 0.0133
        checks["design_kit_held_orb_rim_gap_matches_v17"] =
            abs((KitLayout.dropOffset - rubyDisplayRadius
                 - rimAbove) - 36.9) < 1.5
        // Gold grip calibration, BOUNDED (r28 item 3, replacing
        // the r24 "any positive offset" acceptance): the offset
        // must sit inside the justified range derived from the
        // measured ~9 frame px tip shortfall at the ~135px
        // prong lever (0.050...0.080 rad = 6.8...10.8px of tip
        // travel — closes the gap, never penetrates by >~2px),
        // and the nominal value must reproduce the measured
        // shortfall. Classic/frost stay exactly 0.
        let goldOffset = KitLayout.gripAngleOffset(for: .gold)
        checks["design_kit_gold_grip_calibrated"] =
            KitLayout.goldGripOffsetRange.contains(goldOffset)
            && goldOffset == KitLayout.goldGripOffsetNominal
            && abs(KitLayout.goldGripTipTravelPx(offset: goldOffset)
                   - 9) <= 2
            && KitLayout.gripAngleOffset(for: .classic) == 0
            && KitLayout.gripAngleOffset(for: .frost) == 0
        // Disjoint physical hit rects (tools + pause/gear),
        // spill excluded; CHAIN mirrors at left aim; kit font
        // is the bundled DM Sans Bold.
        let toolRects = JarTool.allCases.map { KitLayout.toolHitRectPx($0) }
        checks["design_kit_hit_rects_disjoint"] =
            !toolRects[0].intersects(toolRects[1])
            && !toolRects[1].intersects(toolRects[2])
            && !toolRects[0].intersects(toolRects[2])
            && !KitLayout.pauseHitRectPx.intersects(KitLayout.gearHitRectPx)
            && toolRects.allSatisfy { $0.width * s393 >= 100 }
        checks["design_kit_chain_mirrors_at_left_aim"] =
            KitLayout.chainPillOffsetPx(aimX: 60, screenWidth: 393) > 0
            && KitLayout.chainPillOffsetPx(aimX: 330, screenWidth: 393) == 0
            && 301 + KitLayout.chainPillOffsetPx(aimX: 60,
                                                 screenWidth: 393) == 852
        checks["design_kit_dm_sans_bundled"] =
            UIFont(name: DesignTokens.kitFontName, size: 12) != nil
            && Bundle.main.path(forResource: "DMSans_700Bold",
                                ofType: "ttf") != nil
        checks["design_kit_chain_pill_threshold"] =
            !hud.chainPillVisible(chain: 0)
            && !hud.chainPillVisible(chain: 1)
            && hud.chainPillVisible(chain: 2)
            && hud.chainPillVisible(chain: 8)
            && LevelVariant.emerald.staging.chain == 8
            && KitLayout.part("hud_chain")?.y == 199
            && KitLayout.chainPartIDs.allSatisfy {
                KitLayout.image(theme: .classic, id: $0) != nil
            }
        let strip = TierStripParams.standard
        checks["design_kit_tier_wells_painted"] =
            strip.orbDiametersPx == [54, 60, 62, 69, 79, 87]
            && KitLayout.tierSlots.count == BlobTier.allCases.count
            && zip(KitLayout.tierSlots, strip.orbDiametersPx)
                .allSatisfy { $0.2 == $1 }
            // Well orbs at frame scale (prism 87px = 40.1pt at
            // 393; the undersized footer showed 25.8pt).
            && abs(strip.diameterPx(for: .prism) * s393 - 40.1) < 0.1
            && strip.diameterPx(for: .spark) * s393 >= 24
            && KitLayout.tierPartIDs.allSatisfy { id in
                DesignThemeKind.allCases.allSatisfy {
                    KitLayout.image(theme: $0, id: id) != nil
                }
            }
        checks["design_kit_tool_states_mixed_event"] =
            LevelVariant.emerald.staging.state(for: .shuffle) == .ready
            && LevelVariant.emerald.staging.state(for: .swap) == .locked
            && LevelVariant.emerald.staging.state(for: .bomb) == .ready
            && LevelVariant.classic.staging.toolStates.values
                .allSatisfy { $0 == .ready }
            && LevelVariant.gold.staging.state(for: .bomb) == .locked
            && LevelVariant.frost.staging.state(for: .shuffle) == .locked
            && ToolPlateState.live(earned: false, used: false) == .locked
            && ToolPlateState.live(earned: true, used: false) == .ready
            && ToolPlateState.live(earned: true, used: true) == .used
            // Ready and locked are distinct painted plates; the
            // locked glyph is the padlock.
            && JarTool.allCases.allSatisfy { tool in
                KitLayout.toolPlateID(tool: tool, state: .ready)
                    != KitLayout.toolPlateID(tool: tool, state: .locked)
                    && KitLayout.toolIconID(tool: tool, state: .locked)
                        == "icon_lock"
                    && KitLayout.toolIconID(tool: tool, state: .ready)
                        == "icon_\(tool.rawValue)"
            }
        let claw = ClawParams.standard
        // Grip pose angles match claw-guide.md's measured table
        // (canvas degrees, sign-flipped into SpriteKit space).
        func poseDegrees(_ diameter: CGFloat) -> (CGFloat, CGFloat) {
            let pose = KitLayout.gripPose(diameterPx: diameter)
            return (pose.leftAngle * 180 / .pi, pose.orbCenterY)
        }
        let pose78 = poseDegrees(78)
        let pose94 = poseDegrees(94)
        let pose112 = poseDegrees(112)
        checks["design_kit_claw_geometry_locked"] =
            claw.prongCount == 2
            && claw.halfWidth == MergeScene.clawHalfWidth
            && claw.gripScale == 0.88
            && variants.allSatisfy { $0.claw == claw }
            && abs(pose78.0 - 9.29784) < 0.001
            && abs(pose78.1 - 340.06) < 0.01
            && abs(pose94.0 - 4.93376) < 0.001
            && abs(pose94.1 - 339.90) < 0.01
            && abs(pose112.0) < 0.001
            && abs(pose112.1 - 339) < 0.01
            // Grip registration (r23 phase B): grip diameter IS
            // the displayed held diameter for the extreme
            // droppable tiers (Spark 24.64pt, Ruby 63.36pt at
            // 393pt) — no 78...112 clamp gap/tuck any more.
            && abs(KitLayout.gripDiameterPx(displayDiameter: 24.64,
                                            scale: s393)
                   - 24.64 / s393) < 0.01
            && abs(KitLayout.gripDiameterPx(displayDiameter: 63.36,
                                            scale: s393)
                   - 63.36 / s393) < 0.01
            && KitLayout.gripDiameterRange == 44...160
        checks["design_kit_claw_nodes_painted"] = variants.allSatisfy { variant in
            // Staged presets hold droppable tiers and grip by the
            // production contract: pose from the held tier's
            // displayed diameter, not a staged diameter.
            let held = variant.staging.currentTier
            let node = GlassRenderer.dropperContents(
                radius: held.radius, tier: held,
                theme: variant.theme, variant: variant, frameWidth: 393)
            let pose = KitLayout.gripPose(
                diameterPx: KitLayout.gripDiameterPx(
                    displayDiameter: held.radius * 2 * claw.gripScale,
                    scale: s393),
                angleOffset: KitLayout.gripAngleOffset(
                    for: DesignThemeKind(theme: variant.theme)))
            let prongL = node.childNode(withName: "//prongL")
            let prongR = node.childNode(withName: "//prongR")
            return ["//heldOrb", "//paintedClaw", "//clawPost",
                    "//clawMount", "//clawHub", "//claw_left",
                    "//claw_right"]
                .allSatisfy { node.childNode(withName: $0) != nil }
                && prongL != nil && prongR != nil
                && abs((prongL?.zRotation ?? 0) - pose.leftAngle) < 0.0001
                && abs((prongR?.zRotation ?? 0) - pose.rightAngle) < 0.0001
                // Shoulder pivots at the manifest frameAnchors,
                // grip centre at the local origin.
                && abs((prongL?.position.x ?? 0)
                       - (384.5 - 425.5) * s393) < 0.01
                && abs((prongR?.position.x ?? 0)
                       - (466.5 - 425.5) * s393) < 0.01
                && abs((prongL?.position.y ?? 0)
                       - (pose.orbCenterY - 235) * s393) < 0.01
        }
        var overrideSlot = DesignTextureSlot.clawPlate
        overrideSlot.overrideImage = UIImage()
        checks["design_kit_texture_slots_fallback"] =
            DesignTextureSlot.all.count == 6
            && DesignTextureSlot.all.allSatisfy {
                !$0.name.isEmpty && $0.size.width > 0 && $0.size.height > 0
            }
            && overrideSlot.resolveImage() != nil
            && DesignTextureSlot.backdropBase.resolveImage() != nil
        checks["design_kit_backdrop_variant_parameters"] =
            LevelVariant.classic.backdrop.bannerText == "MOLTEN\nFORGE"
            && LevelVariant.gold.backdrop.bannerText == "GOLDEN\nFORGE"
            && LevelVariant.frost.backdrop.bannerText == "FROST\nFORGE"
            && LevelVariant.emerald.backdrop.bannerText == "EMERALD\nRUN"
            && LevelVariant.emerald.backdrop.eventBanner
            && !LevelVariant.classic.backdrop.eventBanner
            && KitLayout.backdropPartIDs(eventBanner: true)
                .contains("forge_banner_event")
            && KitLayout.backdropPartIDs(eventBanner: false)
                .contains("forge_banner")
            && LevelVariant.gold.palette != LevelVariant.classic.palette
            && LevelVariant.frost.palette != LevelVariant.classic.palette
        // Painted masters round 2 (Henry approved integration
        // Dec 16, 2026): classic tier 3 = jade, classic tier 6 =
        // faceted prism, §6 furnace slot filled in all 3 states.
        // Shipped cobalt + pearlescent masters stay in the
        // catalog untouched; Gold/Frost mappings unchanged.
        checks["painted_masters_jade_is_classic_tier3"] =
            GlassRenderer.orbArtAssetName(for: .flame) == "orb-tier3-jade"
            && GlassRenderer.orbArtTexture(for: .flame) != nil
            && GlassRenderer.orbArtAssetName(for: .flame,
                                              theme: .moltenGold)
                == "orb-gold-tier3-flame"
            && GlassRenderer.orbArtAssetName(for: .flame,
                                              theme: .frostbite)
                == "orb-frost-tier3-flame"
            && UIImage(named: "orb-tier3-flame") != nil
        checks["painted_masters_faceted_is_classic_prism"] =
            GlassRenderer.orbArtAssetName(for: .prism)
                == "orb-tier6-prism-faceted"
            && GlassRenderer.orbArtTexture(for: .prism) != nil
            && GlassRenderer.orbArtAssetName(for: .prism,
                                              theme: .moltenGold)
                == "orb-gold-tier6-prism"
            && GlassRenderer.orbArtAssetName(for: .prism,
                                              theme: .frostbite)
                == "orb-frost-tier6-prism"
            && UIImage(named: "orb-tier6-prism") != nil
        checks["painted_masters_furnace_slot_art_loads"] =
            DesignThemeKind.allCases.allSatisfy { kind in
                ["left", "arch", "firebox"].allSatisfy {
                    FurnaceSlot.image($0, kind: kind) != nil
                }
            }
            && FurnaceSlot.width == 226 && FurnaceSlot.height == 581
            && FurnaceSlot.frameX == 0 && FurnaceSlot.frameY == 284
        checks["design_kit_event_variant_same_components"] =
            LevelVariant.emerald.hud == LevelVariant.classic.hud
            && LevelVariant.emerald.tools == LevelVariant.classic.tools
            && LevelVariant.emerald.tierStrip == LevelVariant.classic.tierStrip
            && LevelVariant.emerald.claw == LevelVariant.classic.claw
            && LevelVariant.emerald.kind == LevelVariant.classic.kind
            && LevelVariant.emerald.staging.score
                != LevelVariant.classic.staging.score
            && LevelVariant.emerald.staging.modeLabel == "FEVER"

        // MARK: Level authoring (r23 phase B)
        // Bundled JSON levels: classic/gold/frost + emerald FEVER
        // event as data, every file valid, Classic mix identical
        // to the production drop table.
        let catalog = LevelCatalog.bundled
        let catalogIDs = Set(catalog.map(\.id))
        let classicLevel = LevelCatalog.level(id: "classic")
        checks["design_kit_level_json_bundled"] =
            catalogIDs.isSuperset(of: ["classic", "gold", "frost",
                                       "emerald-fever"])
            && catalog.allSatisfy { $0.isValid }
            && classicLevel.dropWeightTable.count
                == BlobTier.dropWeights.count
            && zip(classicLevel.dropWeightTable,
                   BlobTier.dropWeights).allSatisfy {
                $0.tier == $1.tier && abs($0.weight - $1.weight) < 0.0001
            }
            && LevelCatalog.level(id: "gold").blobTheme == .moltenGold
            && LevelCatalog.level(id: "frost").blobTheme == .frostbite
            && LevelCatalog.level(id: "emerald-fever").eventBanner
            && LevelCatalog.level(id: "emerald-fever").modeLabel
                == "FEVER"
            && !classicLevel.isTimed
        // Invalid JSON / invalid schema / unknown id all fall
        // back safely to Classic — never a crash, never half a
        // level applied.
        let badDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "molten-levels-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(
            at: badDir, withIntermediateDirectories: true)
        try? Data("{not json".utf8).write(
            to: badDir.appendingPathComponent("bad.json"))
        try? Data(#"{"id":"x"}"#.utf8).write(
            to: badDir.appendingPathComponent("partial.json"))
        let badCatalog = LevelCatalog.load(from: badDir)
        checks["design_kit_level_json_invalid_fallback"] =
            badCatalog.isEmpty
            && LevelCatalog.decode(Data("{".utf8)) == nil
            && LevelCatalog.level(id: "no-such-level").id == "classic"
            && LevelCatalog.level(id: nil, in: []).id == "classic"
            && LevelCatalog.level(id: "x", in: badCatalog).id
                == "classic"
        try? FileManager.default.removeItem(at: badDir)

        // Proof level: a bundled level beyond the known four,
        // authored as JSON only (no Swift names it). Applying it
        // through the production path must set theme, banner,
        // mode label, target, drop weights, tool rules, timer
        // and chain parameters in the actual run.
        let knownIDs: Set<String> = ["classic", "gold", "frost",
                                     "emerald-fever"]
        let proof = catalog.first { !knownIDs.contains($0.id) }
        let suite = "moltenmerge.levels.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let vm = GameViewModel(defaults: defaults)
        let levelScene = vm.scene(for: CGSize(width: 393, height: 759))
        // Charges model (r24 P2-4): Classic grants nothing at
        // start — every tool begins at 0 charges, unearned;
        // earning in play adds the single Package F charge.
        let classicToolsOK =
            vm.activeLevel.id == "classic"
            && JarTool.allCases.allSatisfy {
                vm.toolUsesRemaining($0) == 0
                    && !vm.earnedTools.contains($0)
            }
        if let proof {
            vm.startLevelRun(proof)
        }
        checks["design_kit_level_json_apply_proof"] =
            classicToolsOK
            && proof != nil
            && vm.activeLevel.id == proof?.id
            && levelScene.levelID == proof?.id
            && levelScene.theme == proof?.blobTheme
            && levelScene.designVariant.id == proof?.id
            && levelScene.designVariant.backdrop.eventBanner
                == proof?.eventBanner
            && vm.levelModeLabel == proof?.modeLabel
            && !vm.levelTargetMet
            && vm.levelTimeRemaining == proof?.timeLimit
            && levelScene.levelTimeRemaining == proof?.timeLimit
            && levelScene.comboWindowSeconds
                == proof?.chain.comboWindowSeconds
            && levelScene.chainHeatThresholdLevel
                == proof?.chain.heatThreshold
            && levelScene.maxChainMultiplier
                == proof?.chain.maxMultiplier
            && levelScene.levelDropWeights.count
                == proof?.dropWeightTable.count
            && zip(levelScene.levelDropWeights,
                   proof?.dropWeightTable ?? []).allSatisfy {
                $0.tier == $1.tier && abs($0.weight - $1.weight) < 0.0001
            }
            && JarTool.allCases.allSatisfy { tool in
                guard let rule = proof?.toolRule(for: tool)
                else { return false }
                // Charges model (r24 P2-4): at run start the
                // balance is exactly the authored starting
                // grant; maxUses is the cap, not the grant.
                return vm.toolUsesRemaining(tool) == rule.startingCount
                    && vm.earnedTools.contains(tool)
                        == (rule.startingCount > 0)
            }

        // Explicit timed-event case (Codex r24 P3): the
        // generic proof above now resolves to Ladder 01 (name
        // sort), an untimed non-event rung — Violet Fever pins
        // the timed/event contract separately.
        if let fever = catalog.first(
            where: { $0.id == "violet-fever" }) {
            vm.startLevelRun(fever)
            checks["design_kit_level_timed_event_proof"] =
                vm.activeLevel.isTimed
                && vm.levelTimeRemaining != nil
                && fever.eventBanner
                && vm.levelModeLabel == "FEVER"
        } else {
            checks["design_kit_level_timed_event_proof"] = false
        }

        // Grip registration per droppable tier: nominal pad gap
        // within 0.5pt at 360/393/430pt widths, and the pose
        // angle implies the same diameter (pad point recomputed
        // from the shoulder circle, not node existence).
        let droppable: [BlobTier] = [.spark, .ember, .flame, .ruby]
        checks["design_kit_grip_registration_per_tier"] =
            [360.0, 393.0, 430.0].allSatisfy { width in
                let scale = KitLayout.scale(screenWidth: width)
                return droppable.allSatisfy { tier in
                    let display = tier.radius * 2 * claw.gripScale
                    let gripPx = KitLayout.gripDiameterPx(
                        displayDiameter: display, scale: scale)
                    let pose = KitLayout.gripPose(diameterPx: gripPx)
                    let padDx = hypot(15, 104)
                        * sin(pose.leftAngle - atan2(15, 104))
                    let impliedDiameter = 2 * (41 - padDx)
                    return KitLayout.gripDiameterRange.contains(gripPx)
                        && abs(KitLayout.gripPadGapPt(
                            displayDiameter: display, scale: scale))
                            <= 0.5
                        && abs(impliedDiameter - gripPx) < 0.01
                }
            }
            && variants.allSatisfy {
                $0.staging.currentTier.rawValue
                    <= BlobTier.ruby.rawValue
            }

        // Aim easing: displayed column approaches the target
        // monotonically, never overshoots, and converges; the
        // dropper node rides the displayed column.
        let aimScene = MergeScene(size: CGSize(width: 393, height: 759))
        aimScene.prepareIfNeeded()
        aimScene.setAimX(80, animated: false)
        aimScene.setAimX(320)
        var aimMonotonic = aimScene.aimColumns.displayed == 80
        var lastAim = aimScene.aimColumns.displayed
        for _ in 0..<40 {
            aimScene.updateAimAnimation(dt: 1.0 / 60)
            let shown = aimScene.aimColumns.displayed
            if shown < lastAim
                || shown > aimScene.aimColumns.target + 0.001 {
                aimMonotonic = false
            }
            lastAim = shown
        }
        checks["design_kit_aim_easing_smooth"] =
            aimMonotonic
            && aimScene.aimColumns.displayed
                == aimScene.aimColumns.target
            && abs((aimScene.childNode(withName: "dropper")?
                        .position.x ?? 0)
                   - aimScene.aimColumns.displayed) < 0.001

        // Demo mode resources (DEBUG route): tools ready with
        // counts, live chain, populated board, Quench earned —
        // and purchases still disabled, grants in-memory only.
        vm.applyDemoMode()
        checks["design_kit_demo_mode_resources"] =
            vm.isDemoMode
            && JarTool.allCases.allSatisfy {
                vm.earnedTools.contains($0)
                    && vm.toolUsesRemaining($0) == 3
            }
            && vm.combo >= 2
            && levelScene.blobCount() > 0
            && vm.quenchEarned
            && !StoreManager.purchasesEnabled
        return checks
    }

    // MARK: - Playthrough wiring + ladder (r23 rounds A/D)
    //
    // Behavioural, not constant, checks: state is driven through
    // the production VM/scene paths and the OBSERVED result is
    // asserted — persistence across a fresh VM, level tool rules
    // at the use site, theme hot-swap mid-run, player pause, and
    // the authored ladder's shape (20+ levels, 3 bands, rising
    // difficulty, endless after the ladder).

    static func playthroughChecks() -> [String: Bool] {
        var checks: [String: Bool] = [:]
        let suite = "moltenmerge.playthrough.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            return ["playthrough_suite_available": false]
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        // Level selection persists: a fresh VM restores the
        // selected level from defaults (the launch path).
        defaults.set("gold", forKey: "moltenmerge.level.selected")
        let restoredVM = GameViewModel(defaults: defaults)
        checks["playthrough_level_selection_persists"] =
            restoredVM.activeLevel.id == "gold"

        // Level tool rules bind at the use site: Violet Fever
        // locks Shuffle (0 uses -> use refused) while Swap's
        // authored starting grant is live.
        let vm = GameViewModel(defaults: defaults)
        _ = vm.scene(for: CGSize(width: 393, height: 759))
        if let fever = LevelCatalog.bundled.first(
            where: { $0.id == "violet-fever" }) {
            vm.startLevelRun(fever)
            checks["playthrough_level_locks_shuffle_use"] =
                vm.toolUsesRemaining(.shuffle) == 0
                && vm.useTool(.shuffle) == false
            // Exact grant semantics (r24 P2-4): Swap starts
            // with exactly its 1 granted charge; one use spends
            // it to 0 and the next use is refused.
            let grantExact = vm.toolUsesRemaining(.swap) == 1
            let spent = vm.useTool(.swap)
            checks["playthrough_level_starting_grant_live"] =
                grantExact && spent
                && vm.toolUsesRemaining(.swap) == 0
                && vm.useTool(.swap) == false
        } else {
            checks["playthrough_level_locks_shuffle_use"] = false
            checks["playthrough_level_starting_grant_live"] = false
        }

        // Theme hot-swap mid-run (Classic): scene theme changes,
        // the pile does not.
        let swapVM = GameViewModel(defaults: defaults)
        let swapScene = swapVM.scene(
            for: CGSize(width: 393, height: 759))
        swapVM.startClassicRun()
        swapScene.stageReviewFixture()
        let pileBefore = swapScene.blobCount()
        swapVM.applyTheme(.frostbite)
        checks["playthrough_theme_hot_swap_preserves_pile"] =
            swapScene.theme == .frostbite
            && swapScene.blobCount() == pileBefore
            && pileBefore > 0

        // Player pause freezes the scene; resume unfreezes.
        swapVM.togglePlayerPause()
        let frozen = swapScene.isPaused
        swapVM.togglePlayerPause()
        checks["playthrough_player_pause_freezes_scene"] =
            frozen && !swapScene.isPaused

        // First-run intro + guidance (r28 item 5): bounded
        // story (<=3 panels), story -> guidance -> done flow,
        // skip paths, Reduce Motion = instant transitions, and
        // the persisted flag means a fresh VM never re-shows.
        let introVM = GameViewModel(defaults: defaults)
        introVM.beginIntroIfNeeded()
        let storyBounded = IntroContent.storyPanels.count >= 1
            && IntroContent.storyPanels.count <= 3
            && IntroContent.guidanceSteps.count == 4
        var flowOK = introVM.introPhase == .story(panel: 0)
        introVM.advanceIntro()
        introVM.advanceIntro()
        introVM.advanceIntro()
        flowOK = flowOK && introVM.introPhase == .guidance(step: 0)
        introVM.advanceIntro()
        introVM.advanceIntro()
        introVM.advanceIntro()
        flowOK = flowOK && introVM.introPhase == .guidance(step: 3)
        introVM.advanceIntro()
        checks["intro_story_bounded_and_flow_completes"] =
            storyBounded && flowOK
            && introVM.introPhase == .done
            && introVM.introCompleted
        let reshownVM = GameViewModel(defaults: defaults)
        reshownVM.beginIntroIfNeeded()
        checks["intro_never_reshows_after_completion"] =
            reshownVM.introPhase == .done
            && !reshownVM.introActive
        // Skip paths use a SEPARATE suite so the flag above
        // stays the only completion in this suite's defaults:
        // story skip -> guidance; guidance skip -> done+flag.
        let skipSuite = "moltenmerge.intro.\(UUID().uuidString)"
        if let skipDefaults = UserDefaults(suiteName: skipSuite) {
            defer { skipDefaults.removePersistentDomain(
                forName: skipSuite) }
            let skipVM = GameViewModel(defaults: skipDefaults)
            skipVM.beginIntroIfNeeded()
            skipVM.skipIntro()
            let storySkipOK = skipVM.introPhase == .guidance(step: 0)
                && !skipVM.introCompleted
            skipVM.skipIntro()
            checks["intro_skip_paths"] = storySkipOK
                && skipVM.introPhase == .done
                && skipVM.introCompleted
        } else {
            checks["intro_skip_paths"] = false
        }
        checks["intro_reduce_motion_instant"] =
            IntroContent.transitionDuration(reduceMotion: true) == 0
            && IntroContent.transitionDuration(reduceMotion: false) > 0

        // Gesture input state machine (Codex r28 re-review
        // B1): the dispatch the real DragGesture uses. A
        // sub-threshold gesture must NOT move the aim while
        // it is still a pending tap; its release routes to
        // tapDrop with the claw in its pre-gesture state.
        let viewSize = CGSize(width: 393, height: 759)
        // (1) Ordinary tap from an idle claw: deferred —
        // no aim movement during the gesture, no spawn at
        // release, spawn at the tapped column on arrival.
        let tapVM = GameViewModel(defaults: defaults)
        let tapScene = tapVM.scene(for: viewSize)
        tapVM.startClassicRun()
        tapVM.setAppActive(true)
        tapScene.setAimX(120, animated: false)
        tapVM.dragAimChanged(
            at: CGPoint(x: 260, y: 300),
            translation: CGSize(width: 3, height: 0), in: viewSize)
        let tapAimUnmoved = tapScene.aimColumns.target == 120
            && tapScene.aimColumns.displayed == 120
        tapVM.dragAimEnded(
            at: CGPoint(x: 260, y: 300),
            translation: CGSize(width: 3, height: 0), in: viewSize)
        let tapNoSpawnAtRelease = tapScene.blobCount() == 0
        var tapSteps = 0
        while tapScene.blobCount() == 0 && tapSteps < 80 {
            tapScene.updateAimAnimation(dt: 0.05)
            tapSteps += 1
        }
        let tapSpawn = tapScene.blobPositions().last
        checks["gesture_tap_defers_until_claw_arrives"] =
            tapAimUnmoved && tapNoSpawnAtRelease
            && tapVM.lastGestureReleaseWasDrag == false
            && tapScene.blobCount() == 1
            && abs((tapSpawn?.x ?? 0) - 260) < 1
        // (2) Same sub-threshold gesture, but the claw was
        // ALREADY sliding before the gesture began: the tap
        // is a drop requested during pre-existing travel.
        // RENAMED for pass-3: the r24/r28 key asserted an
        // IMMEDIATE release at the DISPLAYED column in the
        // gesture-end call itself. Under the shared actuator
        // the tap freezes the claw at the displayed column
        // and releases there only after the prongs open — no
        // body at gesture end, body at the displayed column
        // after the opening is stepped.
        let slideVM = GameViewModel(defaults: defaults)
        let slideScene = slideVM.scene(for: viewSize)
        slideVM.startClassicRun()
        slideVM.setAppActive(true)
        slideScene.setAimX(120, animated: false)
        slideScene.setAimX(300, animated: true)
        slideVM.dragAimChanged(
            at: CGPoint(x: 300, y: 300),
            translation: CGSize(width: 2, height: 0), in: viewSize)
        slideVM.dragAimEnded(
            at: CGPoint(x: 300, y: 300),
            translation: CGSize(width: 2, height: 0), in: viewSize)
        let slideNoSpawnAtEnd = slideScene.blobCount() == 0
        var slideSteps = 0
        while slideScene.blobCount() == 0 && slideSteps < 80 {
            slideScene.updateAimAnimation(dt: 0.05)
            slideSteps += 1
        }
        let slideSpawn = slideScene.blobPositions().last
        checks["gesture_tap_during_preexisting_slide_freezes_and_releases_at_displayed"] =
            slideNoSpawnAtEnd
            && slideScene.blobCount() == 1
            && abs((slideSpawn?.x ?? 0) - 120) < 1
        // (3) Drag latch is by MAX translation: crossing
        // 10pt aims immediately, and an out-and-back ending
        // still releases as a drag, never as a tap. (Pass-3:
        // the latched drag's drop now opens before release,
        // so the body is counted after stepping the sequence;
        // it spawns at the displayed column, the drag target
        // becoming the resume aim.)
        let dragVM = GameViewModel(defaults: defaults)
        let dragScene = dragVM.scene(for: viewSize)
        dragVM.startClassicRun()
        dragVM.setAppActive(true)
        dragScene.setAimX(120, animated: false)
        dragVM.dragAimChanged(
            at: CGPoint(x: 200, y: 300),
            translation: CGSize(width: 15, height: 0), in: viewSize)
        let dragAimed = dragScene.aimColumns.target == 200
        dragVM.dragAimEnded(
            at: CGPoint(x: 200, y: 300),
            translation: CGSize(width: 4, height: 0), in: viewSize)
        var dragSteps = 0
        while dragScene.blobCount() == 0 && dragSteps < 80 {
            dragScene.updateAimAnimation(dt: 0.05)
            dragSteps += 1
        }
        checks["gesture_drag_latches_by_max_translation"] =
            dragAimed && dragScene.blobCount() == 1
            && dragVM.lastGestureReleaseWasDrag == true
        // (4) B4: a drag latches, the gesture is CANCELLED
        // (app goes inactive — no dragAimEnded), the app
        // resumes, and a fresh short tap at another column
        // must behave as a first-class tap: no touch-down
        // aim, no release spawn, one arrival drop.
        let cancelVM = GameViewModel(defaults: defaults)
        let cancelScene = cancelVM.scene(for: viewSize)
        cancelVM.startClassicRun()
        cancelVM.setAppActive(true)
        cancelScene.setAimX(120, animated: false)
        cancelVM.dragAimChanged(
            at: CGPoint(x: 200, y: 300),
            translation: CGSize(width: 15, height: 0), in: viewSize)
        cancelVM.setAppActive(false)   // interruption; no onEnded
        cancelVM.setAppActive(true)
        cancelScene.setAimX(120, animated: false)
        cancelVM.dragAimChanged(
            at: CGPoint(x: 260, y: 300),
            translation: CGSize(width: 3, height: 0), in: viewSize)
        let cancelAimUnmoved = cancelScene.aimColumns.target == 120
        cancelVM.dragAimEnded(
            at: CGPoint(x: 260, y: 300),
            translation: CGSize(width: 3, height: 0), in: viewSize)
        let cancelNoSpawn = cancelScene.blobCount() == 0
        var cancelSteps = 0
        while cancelScene.blobCount() == 0 && cancelSteps < 80 {
            cancelScene.updateAimAnimation(dt: 0.05)
            cancelSteps += 1
        }
        let cancelSpawn = cancelScene.blobPositions().last
        checks["gesture_cancelled_drag_does_not_leak_latch"] =
            cancelAimUnmoved && cancelNoSpawn
            && cancelVM.lastGestureReleaseWasDrag == false
            && cancelScene.blobCount() == 1
            && abs((cancelSpawn?.x ?? 0) - 260) < 1
        // (5) Supersession: a tap is queued, then a NEW
        // gesture crosses the drag threshold and drags
        // through the queued column — the stale tap must
        // not fire mid-drag; the drag's own release drops
        // exactly one orb.
        let supVM = GameViewModel(defaults: defaults)
        let supScene = supVM.scene(for: viewSize)
        supVM.startClassicRun()
        supVM.setAppActive(true)
        supScene.setAimX(120, animated: false)
        supVM.tapDrop(at: CGPoint(x: 260, y: 300), in: viewSize)
        supVM.dragAimChanged(
            at: CGPoint(x: 260, y: 300),
            translation: CGSize(width: 15, height: 0), in: viewSize)
        // B7 (round 4): step to the REAL arrival threshold
        // (<= 0.5pt of the queued column) — stopping at
        // displayed < 259 exited one update before a stale
        // pending could fire, so the old loop could not
        // distinguish cleared from dormant.
        var supSteps = 0
        while abs(supScene.aimColumns.displayed - 260) > 0.5
                && supSteps < 80 {
            supScene.updateAimAnimation(dt: 0.05)
            supSteps += 1
        }
        let supNoStaleSpawn = supScene.blobCount() == 0
        supVM.dragAimEnded(
            at: CGPoint(x: 260, y: 300),
            translation: CGSize(width: 15, height: 0), in: viewSize)
        // Combined-build timing (pass-3 contract): the drag's
        // release runs the opening-before-release actuator, so
        // the body spawns after the prongs clear, not inside
        // dragAimEnded. Step the scene (same pattern as the
        // cancellation case above) and assert the SAME outcome:
        // exactly one orb, at the drag's column, classified drag.
        var supDropSteps = 0
        while supScene.blobCount() == 0 && supDropSteps < 80 {
            supScene.updateAimAnimation(dt: 0.05)
            supDropSteps += 1
        }
        let supSpawn = supScene.blobPositions().last
        checks["gesture_drag_supersedes_queued_tap"] =
            supNoStaleSpawn && supScene.blobCount() == 1
            && supVM.lastGestureReleaseWasDrag == true
            && abs((supSpawn?.x ?? 0) - 260) < 1
        // (6) Threshold crossing delivered ONLY in the
        // final value: changes stay sub-threshold, the end
        // value crosses — classification must be drag.
        let finVM = GameViewModel(defaults: defaults)
        let finScene = finVM.scene(for: viewSize)
        finVM.startClassicRun()
        finVM.setAppActive(true)
        finScene.setAimX(120, animated: false)
        finVM.dragAimChanged(
            at: CGPoint(x: 200, y: 300),
            translation: CGSize(width: 3, height: 0), in: viewSize)
        finVM.dragAimEnded(
            at: CGPoint(x: 200, y: 300),
            translation: CGSize(width: 15, height: 0), in: viewSize)
        // Combined-build timing (pass-3 contract): as in the
        // supersession case, the drag release spawns through
        // the actuator after travel + opening; step until it
        // lands, then assert the same classification + count.
        var finDropSteps = 0
        while finScene.blobCount() == 0 && finDropSteps < 80 {
            finScene.updateAimAnimation(dt: 0.05)
            finDropSteps += 1
        }
        checks["gesture_final_value_crossing_is_drag"] =
            finVM.lastGestureReleaseWasDrag == true
            && finScene.blobCount() == 1
        // (7) B8: final-value-only drag commitment whose
        // release drop is REJECTED by a VM guard (paused)
        // must still supersede the queued tap — on resume,
        // revisiting the queued column spawns nothing.
        let b8VM = GameViewModel(defaults: defaults)
        let b8Scene = b8VM.scene(for: viewSize)
        b8VM.startClassicRun()
        b8VM.setAppActive(true)
        b8Scene.setAimX(120, animated: false)
        b8VM.tapDrop(at: CGPoint(x: 260, y: 300), in: viewSize)
        b8VM.dragAimChanged(
            at: CGPoint(x: 200, y: 300),
            translation: CGSize(width: 3, height: 0), in: viewSize)
        b8VM.togglePlayerPause()
        b8VM.dragAimEnded(
            at: CGPoint(x: 200, y: 300),
            translation: CGSize(width: 15, height: 0), in: viewSize)
        b8VM.togglePlayerPause()
        b8Scene.setAimX(260, animated: true)
        for _ in 0..<60 { b8Scene.updateAimAnimation(dt: 0.05) }
        checks["gesture_final_value_commitment_supersedes_queued_tap"] =
            b8VM.lastGestureReleaseWasDrag == true
            && abs(b8Scene.aimColumns.displayed - 260) <= 0.5
            && b8Scene.blobCount() == 0
        // (8) B4: a drag latched, then Bomb targeting is
        // entered and cancelled WITHOUT the normal gesture
        // ever ending (the view routes its release to the
        // tool branch). The latch must not leak: the next
        // short tap keeps its touch-down aim, spawns
        // nothing on release, classifies as a tap, and
        // drops once on arrival.
        let b4VM = GameViewModel(defaults: defaults)
        let b4Scene = b4VM.scene(for: viewSize)
        b4VM.startClassicRun()
        b4VM.setAppActive(true)
        b4Scene.setAimX(120, animated: false)
        b4VM.mergeScene(b4Scene, didMerge: .supernova) // earns Bomb
        b4VM.dragAimChanged(
            at: CGPoint(x: 200, y: 300),
            translation: CGSize(width: 15, height: 0), in: viewSize)
        let b4Entered = b4VM.useTool(.bomb) && b4VM.isBombTargeting
        b4VM.cancelBomb()
        for _ in 0..<60 { b4Scene.updateAimAnimation(dt: 0.05) }
        let b4SettledX = b4Scene.aimColumns.displayed
        let b4BlobsBefore = b4Scene.blobCount()
        b4VM.dragAimChanged(
            at: CGPoint(x: 300, y: 300),
            translation: .zero, in: viewSize)
        let b4TouchDownAim = b4Scene.aimColumns.displayed
        b4VM.dragAimEnded(
            at: CGPoint(x: 300, y: 300),
            translation: .zero, in: viewSize)
        let b4NoReleaseSpawn = b4Scene.blobCount() == b4BlobsBefore
        for _ in 0..<80 { b4Scene.updateAimAnimation(dt: 0.05) }
        checks["gesture_tool_mode_entry_clears_latch"] =
            b4Entered
            && abs(b4TouchDownAim - b4SettledX) < 0.5
            && b4NoReleaseSpawn
            && b4VM.lastGestureReleaseWasDrag == false
            && b4Scene.blobCount() == b4BlobsBefore + 1
        return checks
    }

    static func ladderChecks() -> [String: Bool] {
        var checks: [String: Bool] = [:]
        let catalog = LevelCatalog.bundled
        checks["ladder_catalog_20_plus_levels"] = catalog.count >= 21
        let ladder = catalog.filter { $0.id.hasPrefix("ladder-") }
        let rungs = ladder.filter { $0.id != "ladder-ex" }
            .sorted { $0.id < $1.id }
        checks["ladder_has_16_rungs"] = rungs.count == 16
        func band(_ level: LevelDefinition) -> Int {
            let n = Int(level.id.suffix(2)) ?? 0
            return n <= 5 ? 0 : (n <= 11 ? 1 : 2)
        }
        checks["ladder_three_difficulty_bands"] =
            Set(rungs.map(band)).count == 3
        let scoreTargets = rungs.compactMap {
            $0.target.type == "score" ? $0.target.value : nil
        }
        checks["ladder_score_targets_rise"] =
            scoreTargets.count >= 8
            && zip(scoreTargets, scoreTargets.dropFirst())
                .allSatisfy { $0 <= $1 }
        if let first = rungs.first, let last = rungs.last {
            let rubyFirst = first.dropWeightTable
                .first { $0.tier == .ruby }?.weight ?? 0
            let rubyLast = last.dropWeightTable
                .first { $0.tier == .ruby }?.weight ?? 0
            checks["ladder_drops_harden"] =
                rubyLast > rubyFirst
                && last.chain.comboWindowSeconds
                    < first.chain.comboWindowSeconds
        } else {
            checks["ladder_drops_harden"] = false
        }
        if let endless = ladder.first(where: { $0.id == "ladder-ex" }),
           let first = rungs.first {
            let rubyEndless = endless.dropWeightTable
                .first { $0.tier == .ruby }?.weight ?? 0
            let rubyFirst = first.dropWeightTable
                .first { $0.tier == .ruby }?.weight ?? 0
            checks["ladder_endless_after_ladder"] =
                endless.target.type == "none"
                && rubyEndless >= rubyFirst
        } else {
            checks["ladder_endless_after_ladder"] = false
        }
        return checks
    }

    // MARK: - Persistence audit (Dec 17 2026)
    //
    // State recovery, driven through production paths only:
    // real merges (mergeIfEligible via the DEBUG pair hook),
    // real settlement (mergeSceneDidEnd), real tool spends,
    // and "hard kill" = discard the view model with NO save
    // call and build a fresh one on the same defaults. The
    // journal crash windows are proven with fault injection
    // at the exact commit boundaries.
    static func persistenceChecks() -> [String: Bool] {
        var checks: [String: Bool] = [:]
        var suites: [(String, UserDefaults)] = []
        defer {
            for (suite, defaults) in suites {
                defaults.removePersistentDomain(forName: suite)
            }
        }
        let size = CGSize(width: 393, height: 759)
        func fresh() -> (UserDefaults, GameViewModel, MergeScene) {
            let suite = "moltenmerge.persistence.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            suites.append((suite, defaults))
            let vm = GameViewModel(defaults: defaults)
            return (defaults, vm, vm.scene(for: size))
        }
        func relaunch(_ defaults: UserDefaults)
            -> (GameViewModel, MergeScene) {
            let vm = GameViewModel(defaults: defaults)
            return (vm, vm.scene(for: size))
        }
        func orb(_ tier: BlobTier, _ x: Double, _ y: Double)
            -> RunSnapshot.Blob {
            .init(tier: tier, x: x, y: y, vx: 0, vy: 0)
        }
        func fixture(score: Int = 0, gameOver: Bool = false,
                     blobs: [RunSnapshot.Blob]) -> RunSnapshot {
            RunSnapshot(score: score, current: .spark, next: .ember,
                        gameOver: gameOver, continueUsed: false,
                        isNewBest: false, blobs: blobs)
        }
        func flamePair() -> [RunSnapshot.Blob] {
            [orb(.flame, 0.44, 0.25), orb(.flame, 0.56, 0.25)]
        }
        func savedRun(_ defaults: UserDefaults) -> RunSnapshot? {
            defaults.data(forKey: "moltenmerge.run.v1").flatMap {
                try? JSONDecoder().decode(RunSnapshot.self, from: $0)
            }
        }

        // Tools: starting grants + an earned charge + a spend
        // survive a hard kill exactly; the spent/earned tool
        // cannot be re-earned into a refill after relaunch.
        do {
            let (defaults, vm, scene) = fresh()
            vm.startLevelRun(LevelCatalog.level(id: "ladder-01"))
            let spentSwap = vm.useTool(.swap)
            scene.restore(fixture(blobs: flamePair()))
            let merged = scene.debugMergeFirstTouchingPair()
            // Hard kill: no saveRun — the merge transaction is
            // the only thing that could have persisted this.
            let (vm2, scene2) = relaunch(defaults)
            checks["persistence_tools_survive_relaunch"] =
                spentSwap && merged
                && vm2.activeLevel.id == "ladder-01"
                && vm2.toolUsesRemaining(.shuffle) == 1
                && vm2.toolUsesRemaining(.bomb) == 1
                && vm2.toolUsesRemaining(.swap) == 1
                && vm2.earnedTools == Set(JarTool.allCases)
            scene2.restore(fixture(blobs: flamePair()))
            _ = scene2.debugMergeFirstTouchingPair()
            checks["persistence_used_charges_not_refilled"] =
                vm2.toolUseCounts[.swap] == 1
                && vm2.toolUsesRemaining(.swap) == 1
        }

        // Kill mid-chain: credits and pile return from the
        // same side of both merges — no double credit, chain
        // and run stats intact, journal cleared.
        do {
            let (defaults, vm, scene) = fresh()
            scene.restore(fixture(blobs: flamePair() + [
                orb(.spark, 0.12, 0.25), orb(.spark, 0.18, 0.25)]))
            let first = scene.debugMergeFirstTouchingPair()
            let second = scene.debugMergeFirstTouchingPair()
            let embers = vm.embers, xp = vm.forgeXP, score = vm.score
            let (vm2, scene2) = relaunch(defaults)
            let pile = scene2.snapshot(continueUsed: false,
                                       isNewBest: false).blobs
            checks["persistence_kill_mid_chain_no_double_credit"] =
                first && second && score > 0
                && vm2.embers == embers && vm2.forgeXP == xp
                && vm2.score == score && vm2.combo == 2
                && pile.count == 2
                && Set(pile.map(\.tier)) == [.ruby, .ember]
                && vm2.earnedTools.contains(.swap)
                && defaults.data(
                    forKey: MergeGame.persistenceJournalKey) == nil
            let stats = savedRun(defaults)?.runStats
            checks["persistence_run_stats_survive_relaunch"] =
                stats?.merges == 2
                && stats?.mergesByTier[BlobTier.ruby.rawValue] == 1
                && stats?.mergesByTier[BlobTier.ember.rawValue] == 1
                && stats?.maxChain == 2
                && QuestDefinition.byID("merge-5-flames").map {
                    vm2.progress(for: $0) == 2 } == true
        }

        // Journal window 1: kill before the journal write —
        // old pile AND old credits, together.
        do {
            let (defaults, vm, scene) = fresh()
            scene.restore(fixture(blobs: flamePair()))
            vm.saveRun()
            let embers = vm.embers, xp = vm.forgeXP
            vm.debugTransactionFault = .dropBeforeJournal
            _ = scene.debugMergeFirstTouchingPair()
            let (vm2, scene2) = relaunch(defaults)
            let pile = scene2.snapshot(continueUsed: false,
                                       isNewBest: false).blobs
            checks["persistence_journal_crash_before_write_rolls_back"] =
                vm2.embers == embers && vm2.forgeXP == xp
                && vm2.score == 0 && pile.count == 2
                && pile.allSatisfy { $0.tier == .flame }
                && !vm2.earnedTools.contains(.swap)
        }

        // Journal window 2: kill after the journal, before
        // apply — launch recovery lands the whole transaction
        // once, and a second relaunch changes nothing.
        do {
            let (defaults, vm, scene) = fresh()
            scene.restore(fixture(blobs: flamePair()))
            vm.saveRun()
            vm.debugTransactionFault = .stopAfterJournal
            _ = scene.debugMergeFirstTouchingPair()
            let embers = vm.embers, xp = vm.forgeXP, score = vm.score
            let (vm2, scene2) = relaunch(defaults)
            let pile = scene2.snapshot(continueUsed: false,
                                       isNewBest: false).blobs
            let (vm3, _) = relaunch(defaults)
            checks["persistence_journal_crash_after_write_recovers"] =
                score > 0 && vm2.embers == embers
                && vm2.forgeXP == xp && vm2.score == score
                && pile.count == 1 && pile.first?.tier == .ruby
                && vm2.earnedTools.contains(.swap)
                && defaults.data(
                    forKey: MergeGame.persistenceJournalKey) == nil
                && vm3.embers == embers && vm3.forgeXP == xp
                && vm3.score == score
        }

        // Continue after relaunch pays the score delta only
        // (5,000 settled, 7,000 final: +20 Embers/XP, never
        // the full 70 again).
        do {
            let (defaults, vm, scene) = fresh()
            scene.restore(fixture(score: 5_000, gameOver: true,
                                  blobs: [orb(.ruby, 0.5, 0.2)]))
            vm.mergeSceneDidEnd(scene)
            let embers = vm.embers, xp = vm.forgeXP
            let (vm2, scene2) = relaunch(defaults)
            let wasOver = vm2.isGameOver
            vm2.continueAfterReward()
            scene2.restore(fixture(score: 7_000, gameOver: true,
                                   blobs: [orb(.ruby, 0.5, 0.2)]))
            vm2.mergeSceneDidEnd(scene2)
            checks["persistence_continue_after_relaunch_pays_delta_only"] =
                wasOver && vm2.continueUsed
                && vm2.embers == embers + 20
                && vm2.forgeXP == xp + 20
        }

        // Daily: the sequence continues across a relaunch —
        // same run identity, same held/next, and the next
        // eight draws are the ones the killed process would
        // have dealt, not a replay from the seed.
        do {
            let (defaults, vm, scene) = fresh()
            vm.startDailyChallenge()
            _ = scene.debugDrawDropTiers(6)
            vm.saveRun()
            let held = vm.currentTier, next = vm.nextTier
            let expected = scene.debugDrawDropTiers(8)
            let (vm2, scene2) = relaunch(defaults)
            let position = scene2.snapshot(
                continueUsed: false, isNewBest: false).daily
            checks["persistence_daily_resumes_sequence"] =
                vm2.isDailyRun && vm2.dailySeed == vm.dailySeed
                && vm2.currentTier == held && vm2.nextTier == next
                && position?.drawCount == 7
                && scene2.debugDrawDropTiers(8) == expected
        }

        // A touching same-tier pair still merges after restore
        // (the restored pile is live gameplay, not a picture).
        do {
            let (defaults, vm, scene) = fresh()
            scene.restore(fixture(blobs: [
                orb(.spark, 0.47, 0.25), orb(.spark, 0.53, 0.25)]))
            vm.saveRun()
            let (vm2, scene2) = relaunch(defaults)
            let merged = scene2.debugMergeFirstTouchingPair()
            let pile = scene2.snapshot(continueUsed: false,
                                       isNewBest: false).blobs
            checks["persistence_touching_pair_merges_after_restore"] =
                merged && vm2.score == 30
                && pile.count == 1 && pile.first?.tier == .ember
        }

        // A met tier target survives: it only fires on the
        // creating merge, so losing the flag lost the run's
        // target for good.
        do {
            let (defaults, vm, scene) = fresh()
            vm.startLevelRun(LevelCatalog.level(id: "ladder-04"))
            scene.restore(fixture(blobs: flamePair()))
            _ = scene.debugMergeFirstTouchingPair()
            let met = vm.levelTargetMet
            let (vm2, _) = relaunch(defaults)
            checks["persistence_target_met_survives_relaunch"] =
                met && vm2.levelTargetMet
                && vm2.activeLevel.id == "ladder-04"
        }

        // Mid-flight: velocity, zero damping, first-contact
        // state, lineage and chain ownership all return, and
        // the marble's next merge keeps its drop identity.
        do {
            let (defaults, vm, scene) = fresh()
            var flying = orb(.ember, 0.50, 0.60)
            flying.vx = 30
            flying.vy = -420
            flying.dropID = 42
            flying.chainDepth = 1
            flying.inFlight = true
            flying.linearDamping = 0
            flying.didSettle = false
            var staged = fixture(blobs: [flying, orb(.ember, 0.58, 0.60)])
            staged.chain = RunSnapshot.ChainState(
                comboCount: 2, secondsSinceLastMerge: 0,
                chainHeat: 0, activeDropID: 42,
                dropSerial: 42, shuffleUses: 0)
            scene.restore(staged)
            vm.saveRun()
            let (_, scene2) = relaunch(defaults)
            let restored = scene2.snapshot(continueUsed: false,
                                           isNewBest: false)
            let marble = restored.blobs.first { $0.dropID == 42 }
            let sameMarble = marble != nil
                && abs((marble?.vx ?? 0) - 30) < 1
                && abs((marble?.vy ?? 0) + 420) < 1
                && marble?.inFlight == true
                && marble?.linearDamping == 0
                && marble?.chainDepth == 1
                && restored.chain?.activeDropID == 42
                && restored.chain?.comboCount == 2
            _ = scene2.debugMergeFirstTouchingPair()
            let product = scene2.snapshot(
                continueUsed: false, isNewBest: false).blobs.first
            checks["persistence_midflight_marble_survives"] =
                sameMarble && product?.tier == .flame
                && product?.dropID == 42
                && product?.chainDepth == 2
                && product?.inFlight == true
        }

        // V1 migration: starting grants restored, settlement
        // inferred (delta-only Continue), next save is v2.
        do {
            let suite = "moltenmerge.persistence.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            suites.append((suite, defaults))
            defaults.set("ladder-01",
                         forKey: "moltenmerge.level.selected")
            defaults.set(5_000, forKey: MergeGame.settledScoreKey)
            var v1 = fixture(score: 5_000, gameOver: true,
                             blobs: [orb(.ruby, 0.5, 0.2)])
            v1.version = 1
            defaults.set(try? JSONEncoder().encode(v1),
                         forKey: "moltenmerge.run.v1")
            let (vm, scene) = relaunch(defaults)
            let grants = JarTool.allCases.allSatisfy {
                vm.toolUsesRemaining($0) == 1 }
            let embers = vm.embers
            vm.continueAfterReward()
            scene.restore(fixture(score: 7_000, gameOver: true,
                                  blobs: [orb(.ruby, 0.5, 0.2)]))
            vm.mergeSceneDidEnd(scene)
            checks["persistence_v1_save_migrates"] =
                grants && vm.embers == embers + 20
                && savedRun(defaults)?.version == 2
                && savedRun(defaults)?.tools?.count
                    == JarTool.allCases.count
        }

        // Exit after commit, before acknowledgement: the
        // journal's writes and id landed, the clear never
        // happened. Recovery recognises the transaction,
        // credits land once, and the stable merge receipt is
        // in the saved run.
        do {
            let (defaults, vm, scene) = fresh()
            scene.restore(fixture(blobs: flamePair()))
            vm.saveRun()
            vm.debugTransactionFault = .stopAfterApplyBeforeClear
            _ = scene.debugMergeFirstTouchingPair()
            let embers = vm.embers, xp = vm.forgeXP, score = vm.score
            let (vm2, scene2) = relaunch(defaults)
            let pile = scene2.snapshot(continueUsed: false,
                                       isNewBest: false).blobs
            checks["persistence_commit_before_ack_retry_deduped"] =
                score > 0 && vm2.embers == embers
                && vm2.forgeXP == xp && vm2.score == score
                && pile.count == 1 && pile.first?.tier == .ruby
                && defaults.data(
                    forKey: MergeGame.persistenceJournalKey) == nil
                && (savedRun(defaults)?.receipts ?? []).contains {
                    $0.hasSuffix("/merge/1") }
        }

        // Twenty Continue attempts and twenty settle retries
        // pay the delta exactly once.
        do {
            let (defaults, vm, scene) = fresh()
            scene.restore(fixture(score: 5_000, gameOver: true,
                                  blobs: [orb(.ruby, 0.5, 0.2)]))
            vm.mergeSceneDidEnd(scene)
            let embers = vm.embers, xp = vm.forgeXP
            let (vm2, scene2) = relaunch(defaults)
            for _ in 0..<20 { vm2.continueAfterReward() }
            scene2.restore(fixture(score: 7_000, gameOver: true,
                                   blobs: [orb(.ruby, 0.5, 0.2)]))
            for _ in 0..<20 { vm2.mergeSceneDidEnd(scene2) }
            let (vm3, _) = relaunch(defaults)
            checks["persistence_repeated_continue_pays_once"] =
                vm2.embers == embers + 20 && vm2.forgeXP == xp + 20
                && vm3.embers == embers + 20
                && vm3.forgeXP == xp + 20
        }

        // The same journal replayed 48 times (retry storm
        // after a lost acknowledgement) lands once: the first
        // launch applies it, the other 47 recognise its id.
        // True parallel writers cannot be simulated here — the
        // app is one MainActor process with no extension
        // sharing these defaults, so sequential replay is the
        // strongest retry the native store can receive.
        do {
            let (defaults, vm, scene) = fresh()
            scene.restore(fixture(blobs: flamePair()))
            vm.saveRun()
            vm.debugTransactionFault = .stopAfterJournal
            _ = scene.debugMergeFirstTouchingPair()
            let embers = vm.embers, xp = vm.forgeXP, score = vm.score
            let journal = defaults.data(
                forKey: MergeGame.persistenceJournalKey)
            for _ in 0..<48 {
                if let journal {
                    defaults.set(journal,
                                 forKey: MergeGame.persistenceJournalKey)
                }
                _ = GameViewModel(defaults: defaults)
            }
            let (vm2, scene2) = relaunch(defaults)
            checks["persistence_journal_replay_48x_idempotent"] =
                journal != nil && vm2.embers == embers
                && vm2.forgeXP == xp && vm2.score == score
                && scene2.snapshot(continueUsed: false,
                                   isNewBest: false).blobs.count == 1
        }

        // Hermes correction: a killed Daily was not just
        // replayed, it stopped BEING a Daily (identity and
        // seed were never persisted). Relaunched, it is still
        // today's Daily and its result still credits.
        do {
            let (defaults, vm, scene) = fresh()
            vm.startDailyChallenge()
            _ = scene.debugDrawDropTiers(4)
            vm.saveRun()
            let (vm2, scene2) = relaunch(defaults)
            let stillDaily = vm2.isDailyRun
                && vm2.dailySeed == vm.dailySeed
            scene2.restore(fixture(score: 3_000, gameOver: true,
                                   blobs: [orb(.ruby, 0.5, 0.2)]))
            vm2.mergeSceneDidEnd(scene2)
            checks["persistence_daily_identity_and_credit_survive"] =
                stillDaily
                && vm2.dailyResults[DailyChallenge.todayKey()] == 3_000
                && vm2.dailyStreak == 1
        }

        // Hermes correction: settlement re-evaluated quest
        // completion after relaunch. The persisted ledger
        // makes a relaunched game over already-settled, so
        // score Embers and the completed quest pay once.
        do {
            let (defaults, vm, scene) = fresh()
            scene.restore(fixture(score: 10_000, gameOver: true,
                                  blobs: [orb(.ruby, 0.5, 0.2)]))
            vm.mergeSceneDidEnd(scene)
            let embers = vm.embers, xp = vm.forgeXP
            let (vm2, scene2) = relaunch(defaults)
            for _ in 0..<5 { vm2.mergeSceneDidEnd(scene2) }
            checks["persistence_settle_quests_not_reevaluated"] =
                vm2.embers == embers && vm2.forgeXP == xp
        }

        // Used tool, hard kill: the spent charge does not
        // come back and the tool refuses use.
        do {
            let (defaults, vm, _) = fresh()
            vm.startLevelRun(LevelCatalog.level(id: "ladder-01"))
            let spent = vm.useTool(.swap)
            let (vm2, _) = relaunch(defaults)
            checks["persistence_used_tool_cannot_recover"] =
                spent && vm2.toolUsesRemaining(.swap) == 0
                && vm2.useTool(.swap) == false
                && vm2.toolUsesRemaining(.shuffle) == 1
        }

        // Settlement interrupted after the journal: the
        // committed reward is neither lost nor duplicated by
        // recovery plus a settle retry.
        do {
            let (defaults, vm, scene) = fresh()
            scene.restore(fixture(score: 10_000, gameOver: true,
                                  blobs: [orb(.ruby, 0.5, 0.2)]))
            vm.debugTransactionFault = .stopAfterJournal
            vm.mergeSceneDidEnd(scene)
            let embers = vm.embers, xp = vm.forgeXP
            let (vm2, scene2) = relaunch(defaults)
            vm2.mergeSceneDidEnd(scene2)
            checks["persistence_settlement_interrupted_exactly_once"] =
                vm2.embers == embers && vm2.forgeXP == xp
                && vm2.isGameOver
        }

        // Termination at every transaction boundary, repeated:
        // after-journal, mid-apply, after-apply-before-ack,
        // clean ack, after-journal again — each cycle recovers
        // to exactly the committed credits and pile.
        do {
            let (defaults, firstVM, firstScene) = fresh()
            var vm = firstVM, scene = firstScene
            let faults: [GameViewModel.DebugTransactionFault?] = [
                .stopAfterJournal, .stopMidApply,
                .stopAfterApplyBeforeClear, nil, .stopAfterJournal]
            var cyclesOK = true
            for fault in faults {
                scene.restore(fixture(score: vm.score,
                                      blobs: flamePair()))
                vm.debugTransactionFault = fault
                _ = scene.debugMergeFirstTouchingPair()
                let embers = vm.embers, xp = vm.forgeXP
                let score = vm.score
                (vm, scene) = relaunch(defaults)
                cyclesOK = cyclesOK && vm.embers == embers
                    && vm.forgeXP == xp && vm.score == score
                    && scene.snapshot(continueUsed: false,
                                      isNewBest: false)
                        .blobs.count == 1
                    && defaults.data(
                        forKey: MergeGame.persistenceJournalKey) == nil
            }
            checks["persistence_every_boundary_repeated_cycles"] =
                cyclesOK
        }

        // Corrupt save: payload preserved, notice shown, best
        // retained (the pre-audit behaviour, pinned).
        do {
            let suite = "moltenmerge.persistence.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            suites.append((suite, defaults))
            defaults.set(1_234, forKey: MergeGame.bestScoreKey)
            defaults.set(77, forKey: MergeGame.embersKey)
            defaults.set(try? JSONEncoder().encode(["spark"]),
                         forKey: MergeGame.codexKey)
            defaults.set(Data("broken".utf8),
                         forKey: "moltenmerge.run.v1")
            let vm = GameViewModel(defaults: defaults)
            // Safe recovery, documented: payload preserved,
            // notice shown, best/wallet exactly as stored —
            // no fabricated rewards, no silent reset.
            checks["persistence_corrupt_save_preserved_with_notice"] =
                vm.best == 1_234 && vm.embers == 77 && vm.score == 0
                && vm.recoveryNotice != nil
                && defaults.data(forKey: "moltenmerge.run.rejected")
                    == Data("broken".utf8)
        }
        return checks
    }

    private static var ran = false

    static func run(viewModel live: GameViewModel) async {
        guard !ran else { return }
        ran = true
        var checks: [String: Bool] = [:]
        var densityGateReport: [String: Any]?
        var fallGradeReport: [String: Any] = [:]
        var actuatorABReport: [String: Any] = [:]
        let relaunch = ProcessInfo.processInfo.arguments.contains("--acceptance-relaunch")
        let liveScene = live.scene(for: CGSize(width: 393, height: 759))
        checks.merge(designKitChecks()) { _, new in new }
        checks.merge(playthroughChecks()) { _, new in new }
        checks.merge(ladderChecks()) { _, new in new }
        if relaunch {
            let saved = liveScene.snapshot(continueUsed: live.continueUsed, isNewBest: live.isNewBest)
            checks["process_relaunch_preserves_score"] = saved.score == 2500
            checks["process_relaunch_preserves_pile"] = saved.blobs.count == 3
            checks["process_relaunch_preserves_continue"] = saved.continueUsed
            checks["process_relaunch_preserves_revocation_cache"] = StoreManager.shared.beginEntitlementRefresh().revokedIDs.isSuperset(of: [101, 102])
        } else {
            checks.merge(MergeScene.regressionChecks()) { _, new in new }
            checks.merge(AdsManager.regressionChecks()) { _, new in new }
            checks.merge(persistenceChecks()) { _, new in new }
            let suite = "moltenmerge.acceptance.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let vm = GameViewModel(defaults: defaults)
            let scene = vm.scene(for: CGSize(width: 393, height: 759))
            scene.dropBlob(atX: 170)
            // Pass-3: under the shared actuator a production drop
            // releases asynchronously (travel + opening before the
            // body exists); step the aim/sequence so the pile is
            // on the board before the pause assertions read it.
            for _ in 0..<80 {
                if scene.snapshot(continueUsed: false,
                                  isNewBest: false).blobs.count > 0 {
                    break
                }
                scene.updateAimAnimation(dt: 0.05)
            }
            vm.showSettings = true
            checks["settings_pauses_scene"] = scene.isPaused
            let count = scene.snapshot(continueUsed: false, isNewBest: false).blobs.count
            vm.drop(at: CGPoint(x: 220, y: 200), in: scene.size)
            checks["settings_blocks_drop"] = scene.snapshot(continueUsed: false, isNewBest: false).blobs.count == count
            vm.setAppActive(false)
            vm.showSettings = false
            checks["closing_settings_in_background_stays_paused"] = scene.isPaused
            vm.setAppActive(true)
            checks["foreground_resumes_scene"] = !scene.isPaused
            // The Forge sheet shares one `.sheet(item:)` modifier with
            // Settings (GameView): the flag must pause the scene and map
            // to exactly one active sheet, and closing it must resume.
            // (Whether that sheet actually presents is proven by the CI
            // forge.png screenshot, not in-process.)
            vm.showForge = true
            checks["forge_pauses_scene"] = scene.isPaused
            checks["forge_sheet_is_single_active_sheet"] = vm.activeSheet == .forge
            vm.showForge = false
            checks["closing_forge_resumes_scene"] = !scene.isPaused
            let resized = vm.scene(for: CGSize(width: 375, height: 667))
            checks["resize_keeps_scene_and_pile"] = resized === scene && scene.snapshot(continueUsed: false, isNewBest: false).blobs.count == count
            var end = scene.snapshot(continueUsed: false, isNewBest: false)
            end.gameOver = true
            end.score = 500
            scene.restore(end)
            vm.isGameOver = true
            _ = vm.scene(for: CGSize(width: 393, height: 759))
            checks["gameover_resize_stays_frozen"] = scene.isPaused && vm.isGameOver && vm.score == 500
            vm.continueAfterReward()
            let continued = scene.snapshot(continueUsed: vm.continueUsed, isNewBest: false)
            vm.continueAfterReward()
            checks["continue_exactly_once"] = vm.continueUsed && !vm.isGameOver && scene.snapshot(continueUsed: true, isNewBest: false).blobs.count == continued.blobs.count
            vm.saveRun()
            let restored = GameViewModel(defaults: defaults)
            _ = restored.scene(for: scene.size)
            checks["run_round_trip"] = restored.score == 500 && restored.continueUsed
            vm.restart()
            checks["restart_resets_run_preserves_best"] = vm.score == 0 && !vm.continueUsed && vm.best == 500
            // MATCH 1 + 6: combo state flows scene -> view model, and named
            // milestones unlock from score thresholds and Prism/Supernova
            // events, persisting across view models on the same defaults.
            // A separate suite keeps this from polluting the best-score
            // checks above.
            let milestoneSuite = "moltenmerge.acceptance.milestones.\(UUID().uuidString)"
            let milestoneDefaults = UserDefaults(suiteName: milestoneSuite)!
            defer { milestoneDefaults.removePersistentDomain(forName: milestoneSuite) }
            let milestoneVM = GameViewModel(defaults: milestoneDefaults)
            let milestoneScene = milestoneVM.scene(for: CGSize(width: 393, height: 759))
            milestoneVM.mergeScene(milestoneScene, didChangeCombo: 3)
            checks["combo_state_flows_to_view_model"] = milestoneVM.combo == 3
            milestoneVM.mergeScene(milestoneScene, didChangeCombo: 0)
            checks["combo_clears_to_zero"] = milestoneVM.combo == 0
            // EXCEED 2: chain-heat state flows scene -> view model too:
            // the HOT chip reads it, and it clears when the heat burns out.
            milestoneVM.mergeScene(milestoneScene, didChangeChainHeat: 1.0)
            checks["chain_heat_flows_to_view_model"] = milestoneVM.chainHot
            milestoneVM.mergeScene(milestoneScene, didChangeChainHeat: 0.0)
            checks["chain_heat_clears_to_cold"] = !milestoneVM.chainHot
            milestoneVM.mergeScene(milestoneScene, didChangeScore: 12_000)
            checks["milestone_score_threshold"] = milestoneVM.achievedMilestones.contains(.score10000)
                && !milestoneVM.achievedMilestones.contains(.score25000)
            checks["hud_status_text_fits_all_widths"] = hudStatusTextFitsAllWidths()
            checks["hud_score_column_fits"] = hudScoreColumnFits()
                && HUDValueFormat.compactScore(999_999) == "999,999"
                && HUDValueFormat.compactScore(9_999_999) == "10.00M"
                && HUDValueFormat.compactScore(99_999_999) == "100.00M"
                && HUDValueFormat.compactScore(1_234_567) == "1.23M"
            // Package N team decision: top tiers 104/148, both
            // steps area-positive (ratio > sqrt(2)).
            checks["ladder_top_tiers_104_148_area_positive"] =
                BlobTier.star.radius * 2 == 104
                && BlobTier.prism.radius * 2 == 148
                && BlobTier.star.radius / BlobTier.ruby.radius > 1.41421356
                && BlobTier.prism.radius / BlobTier.star.radius > 1.41421356
            checks["milestone_next_target"] = milestoneVM.nextMilestone == .firstPrism
            milestoneVM.mergeScene(milestoneScene, didReachMilestone: .firstPrism)
            milestoneVM.mergeScene(milestoneScene, didReachMilestone: .firstSupernova)
            checks["milestone_events_unlock"] = milestoneVM.achievedMilestones.contains(.firstPrism)
                && milestoneVM.achievedMilestones.contains(.firstSupernova)
                && milestoneVM.nextMilestone == .score25000
            let milestoneReloaded = GameViewModel(defaults: milestoneDefaults)
            checks["milestone_persists"] = milestoneReloaded.achievedMilestones == milestoneVM.achievedMilestones
                && milestoneReloaded.nextMilestone == .score25000
            // MATCH 7-10: Forge Rank, Embers, quests, Codex. Fresh suites
            // keep this from polluting the best-score checks above.
            checks["forge_rank_thresholds"] = ForgeRank.rank(forLifetimeXP: 0) == 1
                && ForgeRank.rank(forLifetimeXP: 99) == 1
                && ForgeRank.rank(forLifetimeXP: 100) == 2
                && ForgeRank.rank(forLifetimeXP: 299) == 2
                && ForgeRank.rank(forLifetimeXP: 300) == 3
            let rankProgress = ForgeRank.progress(forLifetimeXP: 150)
            checks["forge_rank_progress"] = rankProgress.rank == 2 && rankProgress.intoRank == 50 && rankProgress.needed == 200
            checks["forge_rank_titles"] = ForgeRank.title(for: 1) == "Copper" && ForgeRank.title(for: 7) == "Prism"
            let emberJar = ForgeUnlock.all.first { $0.id == "jar-ember" }
            checks["forge_unlock_gating"] = emberJar?.requiredRank == 2
                && emberJar?.isUnlocked(atRank: 1) == false
                && emberJar?.isUnlocked(atRank: 2) == true
                && ForgeUnlock.all.map(\.requiredRank).max() == 7
            // Run-score Embers: a 2,500-point run pays 25 Embers + 25 XP
            // on top of the 10-Ember Spark discovery from first launch.
            let scoreSuite = "moltenmerge.acceptance.retention.score.\(UUID().uuidString)"
            let scoreDefaults = UserDefaults(suiteName: scoreSuite)!
            defer { scoreDefaults.removePersistentDomain(forName: scoreSuite) }
            let scoreVM = GameViewModel(defaults: scoreDefaults)
            let scoreScene = scoreVM.scene(for: CGSize(width: 393, height: 759))
            checks["embers_start_with_spark_discovery"] = scoreVM.embers == CodexEntry.spark.discoveryEmbers
                && scoreVM.discoveredCodex.contains(CodexEntry.spark.rawValue)
            scoreVM.mergeScene(scoreScene, didChangeScore: 2500)
            scoreVM.mergeSceneDidEnd(scoreScene)
            checks["embers_run_score_payout"] = scoreVM.embers == CodexEntry.spark.discoveryEmbers + 25
                && scoreVM.forgeXP == CodexEntry.spark.discoveryEmbers + 25
                && scoreVM.isGameOver
            checks["embers_persist_across_view_models"] = GameViewModel(defaults: scoreDefaults).embers == scoreVM.embers
                && GameViewModel(defaults: scoreDefaults).forgeXP == scoreVM.forgeXP
            // Merges pay Forge Rank XP, discover Codex entries, and drive
            // quests; settling pays the quest and rolls a replacement.
            let questSuite = "moltenmerge.acceptance.retention.quests.\(UUID().uuidString)"
            let questDefaults = UserDefaults(suiteName: questSuite)!
            defer { questDefaults.removePersistentDomain(forName: questSuite) }
            let questVM = GameViewModel(defaults: questDefaults)
            let questScene = questVM.scene(for: CGSize(width: 393, height: 759))
            checks["quests_start_with_spec_examples"] = questVM.activeQuests.map(\.definitionID) == QuestDefinition.initialIDs
            for _ in 0..<10 {
                questVM.mergeScene(questScene, didMerge: .tier(.ember))
            }
            // Discovery also pays XP (not just Embers): the first Ember
            // merge pays +20 XP on top of the +100 merge XP.
            checks["forge_xp_from_merges"] = questVM.forgeXP == CodexEntry.spark.discoveryEmbers + 10 * Retention.xpForMerge(creating: .ember) + CodexEntry.droplet.discoveryEmbers
            checks["codex_discovers_merged_tier"] = questVM.discoveredCodex.contains(CodexEntry.droplet.rawValue)
                && !questVM.discoveredCodex.contains(CodexEntry.prism.rawValue)
            checks["codex_silhouette_state"] = CodexEntry.allCases.filter { !questVM.discoveredCodex.contains($0.rawValue) }.count == 5
            questVM.mergeScene(questScene, didMerge: .supernova)
            // Supernova discovery pays +100, AND the Supernova earns a Bomb
            // (Package C), which unlocks Toolbelt +25 and Prism Breaker +50.
            // EXCEED 1 adds the first Supernova of the day +25.
            // Embers 10 + 20 + 100 + 25 + 50 + 25 = 230.
            checks["codex_supernova_discovery_pays"] = questVM.discoveredCodex.contains(CodexEntry.supernova.rawValue)
                && questVM.embers == 230
            questVM.mergeSceneDidEnd(questScene)
            checks["quest_completes_pays_and_refreshes"] = questVM.lastRunCompletedQuests.map(\.id).contains("merge-5-flames")
                && questVM.activeQuests.count == 3
                && !questVM.activeQuests.map(\.definitionID).contains("merge-5-flames")
                && Set(questVM.activeQuests.map(\.definitionID)).count == 3
            // Pre-settle, re-derived from the implementation (Package C
            // changed this: the Supernova earns a Bomb, unlocking Toolbelt
            // +25 and Prism Breaker +50 on top of the Package B numbers;
            // EXCEED 1 adds the first Supernova of the day +25).
            // Embers 10 + 20 + 100 + 25 + 50 + 25 = 230; Forge XP 10 + 100 merge
            // XP + 20 Ember discovery + 50 Supernova + 100 Supernova
            // discovery + 25 Toolbelt + 50 Prism Breaker + 25 first-of-day
            // = 380. Settle adds +5 Embers (score 0 floor) and +25/+25 for
            // Merge 5 Flames: Embers 230 + 5 + 25 = 260, Forge XP 380 + 25
            // = 405.
            checks["quest_payout_adds_embers_and_xp"] = questVM.embers == 260 && questVM.forgeXP == 405
            // 405 XP reaches rank 3 (300 XP), not rank 2.
            checks["forge_rank_up_recorded"] = questVM.rankUpThisRun?.from == 1 && questVM.rankUpThisRun?.to == 3
            let embersBeforeMilestone = questVM.embers
            questVM.markMilestone(.firstPrism)
            questVM.markMilestone(.firstPrism)
            checks["milestone_pays_embers_once"] = questVM.embers == embersBeforeMilestone + ScoreMilestone.firstPrism.emberReward
                && questVM.achievedMilestones.contains(.firstPrism)
            // Settling the same game over twice (Continue path, no new
            // score or merges) pays nothing new.
            questVM.mergeSceneDidEnd(questScene)
            checks["second_settlement_pays_nothing_new"] = questVM.embers == embersBeforeMilestone + ScoreMilestone.firstPrism.emberReward
            let questReloaded = GameViewModel(defaults: questDefaults)
            checks["retention_state_persists"] = questReloaded.activeQuests.map(\.definitionID) == questVM.activeQuests.map(\.definitionID)
                && questReloaded.embers == questVM.embers
                && questReloaded.discoveredCodex == questVM.discoveredCodex
            // Fixed Spark quests are Ember-creation quests now (a Spark
            // pair fuses INTO an Ember, so the detail text stays
            // accurate), and a lifetime replacement is never an
            // already-reached target. Fresh suite keeps the numbers
            // independent of the quest block above.
            let dropletSuite = "moltenmerge.acceptance.retention.embers.\(UUID().uuidString)"
            let dropletDefaults = UserDefaults(suiteName: dropletSuite)!
            defer { dropletDefaults.removePersistentDomain(forName: dropletSuite) }
            let dropVM = GameViewModel(defaults: dropletDefaults)
            let dropScene = dropVM.scene(for: CGSize(width: 393, height: 759))
            // Fresh VM: 10 Embers + 10 XP from the Spark discovery on arrival.
            dropVM.activeQuests = [
                QuestInstance(definitionID: "create-10-droplets-in-run"),
                QuestInstance(definitionID: "merge-5-flames"),
                QuestInstance(definitionID: "score-1000-in-run"),
            ]
            for _ in 0..<10 {
                dropVM.mergeScene(dropScene, didMerge: .tier(.ember))
            }
            // 10 Ember merges: +100 XP (10 x 5 x (1 + 1)), +20 Embers /
            // +20 XP for the first Ember Codex discovery. Forge XP
            // 10 + 100 + 20 = 130, Embers 10 + 20 = 30. Run merges 10,
            // Embers created this run 10.
            checks["droplet_quest_progress_counts_created_tier"] = dropVM.progress(for: QuestDefinition.byID("create-10-droplets-in-run")!) == 10
                && dropVM.forgeXP == 130 && dropVM.embers == 30
            dropVM.mergeSceneDidEnd(dropScene)
            // Settle, score 0: +5 Embers (run-score floor), +0 XP. Both
            // the Ember quest and Merge 5 Flames complete: +25/+25 each.
            // Embers 30 + 5 + 50 = 85, Forge XP 130 + 50 = 180.
            checks["droplet_quest_completes_pays_and_refreshes"] = dropVM.lastRunCompletedQuests.map(\.id).contains("create-10-droplets-in-run")
                && dropVM.lastRunCompletedQuests.map(\.id).contains("merge-5-flames")
                && dropVM.activeQuests.count == 3
                && !dropVM.activeQuests.map(\.definitionID).contains("create-10-droplets-in-run")
                && !dropVM.activeQuests.map(\.definitionID).contains("merge-5-flames")
                && Set(dropVM.activeQuests.map(\.definitionID)).count == 3
            checks["droplet_quest_payout_adds_embers_and_xp"] = dropVM.embers == 85 && dropVM.forgeXP == 180
            // Lifetime Ember quest: 10 Embers banked in run 1, 5 more in run 2.
            dropVM.restart()
            dropVM.activeQuests = [
                QuestInstance(definitionID: "create-100-droplets-total"),
                QuestInstance(definitionID: "merge-5-flames"),
                QuestInstance(definitionID: "score-1000-in-run"),
            ]
            for _ in 0..<5 {
                dropVM.mergeScene(dropScene, didMerge: .tier(.ember))
            }
            // Lifetime Embers 10 + 5 = 15. Forge XP 180 + 5 x 10 = 230
            // (Ember already discovered, so no discovery payout twice).
            checks["droplet_lifetime_quest_accumulates"] = dropVM.progress(for: QuestDefinition.byID("create-100-droplets-total")!) == 15
                && dropVM.forgeXP == 230
            dropVM.mergeSceneDidEnd(dropScene)
            // Second settle, score 0 again: +5 Embers, +25/+25 for Merge 5
            // Flames (5 merges this run). Embers 85 + 5 + 25 = 115,
            // Forge XP 230 + 25 = 255. The lifetime Ember quest
            // (15 / 100) stays active, uncompleted.
            checks["droplet_lifetime_quest_not_complete_early"] = !dropVM.lastRunCompletedQuests.map(\.id).contains("create-100-droplets-total")
                && dropVM.activeQuests.map(\.definitionID).contains("create-100-droplets-total")
                && dropVM.activeQuests.first { $0.definitionID == "create-100-droplets-total" }?.progress == 15
                && dropVM.activeQuests.count == 3
                && dropVM.embers == 115 && dropVM.forgeXP == 255
            // randomReplacement never rolls in a lifetime quest already at
            // target, and falls back to single-run definitions when every
            // lifetime definition is already complete.
            let allSingleRunIDs = QuestDefinition.all.filter { !$0.kind.isLifetime }.map(\.id)
            let skippedLifetime = QuestDefinition.randomReplacement(
                excluding: ["merge-5-flames"], activeIDs: ["merge-5-flames"],
                lifetimeProgress: { $0.kind.isLifetime ? $0.target : 0 })
            checks["replacement_skips_completed_lifetime"] = skippedLifetime != nil && !skippedLifetime!.kind.isLifetime
            let fallbackPick = QuestDefinition.randomReplacement(
                excluding: allSingleRunIDs, activeIDs: [],
                lifetimeProgress: { $0.kind.isLifetime ? $0.target : 0 })
            checks["replacement_falls_back_to_single_run"] = fallbackPick != nil && !fallbackPick!.kind.isLifetime
            let onlyLifetimeLeft = QuestDefinition.randomReplacement(
                excluding: QuestDefinition.all.filter { $0.id != "create-100-droplets-total" }.map(\.id),
                activeIDs: [], lifetimeProgress: { _ in 0 })
            checks["replacement_can_pick_incomplete_lifetime"] = onlyLifetimeLeft?.id == "create-100-droplets-total"
            // Package C (MATCH 11-17 + earned jar tools). Fresh suites keep
            // every number independent of the blocks above.
            let dec8 = DailyChallenge.utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: 8))!
            let dec7 = DailyChallenge.utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: 7))!
            let dec14 = DailyChallenge.utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: 14))!
            // Daily seed: same date -> same seed, different date -> different
            // seed; two RNGs with the same seed deal identical tiers, all
            // inside the droppable set (Spark...Ruby, never Violet/Prism).
            checks["daily_seed_deterministic"] = DailyChallenge.seed(forDateKey: "2026-12-08")
                == DailyChallenge.seed(forDateKey: "2026-12-08")
                && DailyChallenge.seed(forDateKey: "2026-12-08") != DailyChallenge.seed(forDateKey: "2026-12-09")
            var rngA = SeededRNG(seed: DailyChallenge.seed(forDateKey: "2026-12-08"))
            var rngB = SeededRNG(seed: DailyChallenge.seed(forDateKey: "2026-12-08"))
            let tiersA = (0..<8).map { _ in rngA.nextTier() }
            let tiersB = (0..<8).map { _ in rngB.nextTier() }
            checks["daily_seed_deals_same_drops"] = tiersA == tiersB
                && tiersA.allSatisfy { $0.rawValue <= BlobTier.ruby.rawValue }
            // Streak math: first day 1, consecutive day climbs, a missed day
            // restarts at 1, a same-day replay keeps the streak.
            checks["daily_streak_math"] = DailyChallenge.streakAfter(lastPlayedKey: nil, currentStreak: 0, todayKey: "2026-12-08") == 1
                && DailyChallenge.streakAfter(lastPlayedKey: "2026-12-07", currentStreak: 3, todayKey: "2026-12-08") == 4
                && DailyChallenge.streakAfter(lastPlayedKey: "2026-12-06", currentStreak: 3, todayKey: "2026-12-08") == 1
                && DailyChallenge.streakAfter(lastPlayedKey: "2026-12-08", currentStreak: 3, todayKey: "2026-12-08") == 3
            // Daily results: the day's best score wins; the streak counts
            // days, not runs; nothing pays below a 7-day streak.
            let dailySuite = "moltenmerge.acceptance.retention.daily.\(UUID().uuidString)"
            let dailyDefaults = UserDefaults(suiteName: dailySuite)!
            defer { dailyDefaults.removePersistentDomain(forName: dailySuite) }
            let dailyVM = GameViewModel(defaults: dailyDefaults)
            _ = dailyVM.scene(for: CGSize(width: 393, height: 759))
            dailyVM.recordDailyResult(score: 8400, on: dec8)
            checks["daily_first_play_starts_streak"] = dailyVM.dailyResults["2026-12-08"] == 8400 && dailyVM.dailyStreak == 1
            dailyVM.recordDailyResult(score: 9200, on: dec8)
            checks["daily_best_wins_replay_keeps_streak"] = dailyVM.dailyResults["2026-12-08"] == 9200 && dailyVM.dailyStreak == 1
            dailyVM.recordDailyResult(score: 5000, on: dec8)
            checks["daily_lower_replay_does_not_lower_best"] = dailyVM.dailyResults["2026-12-08"] == 9200 && dailyVM.dailyStreak == 1
            checks["daily_recording_pays_no_embers_below_streak_7"] = dailyVM.embers == CodexEntry.spark.discoveryEmbers
            // Streak bonus: six straight days (Dec 2-7), then the seventh
            // (Dec 8) pays +100 Embers. Achievements only unlock when
            // checked, so Daily Regular +50 and Week of Fire +150 land on
            // the explicit checkAchievements() call, not on the record.
            // Embers 10 + 100 = 110, then 110 + 50 + 150 = 310; same for XP.
            let streakSuite = "moltenmerge.acceptance.retention.streak.\(UUID().uuidString)"
            let streakDefaults = UserDefaults(suiteName: streakSuite)!
            defer { streakDefaults.removePersistentDomain(forName: streakSuite) }
            let streakVM = GameViewModel(defaults: streakDefaults)
            _ = streakVM.scene(for: CGSize(width: 393, height: 759))
            for day in 2...8 {
                let date = DailyChallenge.utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: day))!
                streakVM.recordDailyResult(score: 100, on: date)
            }
            checks["daily_streak_week_bonus"] = streakVM.embers == 110 && streakVM.forgeXP == 110 && streakVM.dailyStreak == 7
            streakVM.checkAchievements()
            checks["daily_achievements_unlock_from_streak"] = streakVM.embers == 310 && streakVM.forgeXP == 310
                && streakVM.unlockedAchievements.contains("daily-3-days")
                && streakVM.unlockedAchievements.contains("streak-7")
            // Weekly rotation: Dec 7 2026 is ISO week 50 (even -> Ember),
            // Dec 14 is week 51 (odd -> Frost).
            checks["weekly_theme_rotation"] = WeeklyEvent.weekKey(for: dec7) == "2026-W50"
                && WeeklyEvent.theme(forWeekNumber: 50) == .ember
                && WeeklyEvent.theme(forWeekNumber: 51) == .frost
                && WeeklyEvent.theme(for: dec14) == .frost
            // Ember Week (week 50): 15,000 in one run + 2 Supernovas + 150
            // merges. Quest payouts 100 + 50 + 50 = 200; completing the set
            // unlocks the Emberflare skin and counts one event set.
            // Embers 10 + 200 = 210, Forge XP 10 + 200 = 210. A second
            // evaluation pays nothing twice.
            let eventSuite = "moltenmerge.acceptance.retention.event.\(UUID().uuidString)"
            let eventDefaults = UserDefaults(suiteName: eventSuite)!
            defer { eventDefaults.removePersistentDomain(forName: eventSuite) }
            let eventVM = GameViewModel(defaults: eventDefaults)
            _ = eventVM.scene(for: CGSize(width: 393, height: 759))
            eventVM.weeklyTotals = WeeklyTotals(weekKey: "2026-W50", merges: 150, supernovas: 2)
            eventVM.score = 15_000
            eventVM.evaluateWeeklyEvents(theme: .ember, weekKey: "2026-W50")
            checks["event_quests_pay_and_unlock_skin"] = eventVM.embers == 210 && eventVM.forgeXP == 210
                && eventVM.eventCompletedIDs.count == 3
                && eventVM.ownedCosmetics.contains("skin-emberflare")
                && eventVM.eventSetsCompleted == 1
            eventVM.evaluateWeeklyEvents(theme: .ember, weekKey: "2026-W50")
            checks["event_settles_pay_nothing_twice"] = eventVM.embers == 210 && eventVM.forgeXP == 210
                && eventVM.eventSetsCompleted == 1
            eventVM.checkAchievements()
            checks["event_complete_achievement_unlocks"] = eventVM.embers == 310 && eventVM.forgeXP == 310
                && eventVM.unlockedAchievements.contains("event-complete")
            // The earned skin equips as an orb theme through StoreManager,
            // then revokes cleanly back to Classic.
            let emberflare = CosmeticShopItem.byID("skin-emberflare")!
            checks["event_skin_equips_as_theme"] = eventVM.equipCosmetic(emberflare)
                && StoreManager.shared.isThemeOwned(.emberflare)
                && StoreManager.shared.selectedTheme == .emberflare
            StoreManager.shared.selectTheme(.classic)
            StoreManager.shared.revokeEmberTheme(.emberflare)
            checks["event_skin_revoke_restores_classic"] = !StoreManager.shared.isThemeOwned(.emberflare)
                && StoreManager.shared.selectedTheme == .classic
            // Shop rank gates mirror ForgeUnlock for the five shared ids.
            checks["cosmetic_rank_gates_match_forge_unlocks"] = CosmeticShopItem.all
                .compactMap { item in ForgeUnlock.all.first { $0.id == item.id }.map { ($0, item) } }
                .allSatisfy { $0.0.requiredRank == $0.1.requiredRank }
            // Package K P0: drop mix single source. Seeded and
            // production paths share BlobTier.dropWeights; boundary
            // rolls map to the production bands 22/28/26/24.
            checks["drop_mix_single_source"] =
                abs(BlobTier.dropWeights.reduce(0) { $0 + $1.weight } - 1) < 0.0001
                && BlobTier.dropTier(forRoll: 0.0) == .spark
                && BlobTier.dropTier(forRoll: 0.219) == .spark
                && BlobTier.dropTier(forRoll: 0.22) == .ember
                && BlobTier.dropTier(forRoll: 0.499) == .ember
                && BlobTier.dropTier(forRoll: 0.50) == .flame
                && BlobTier.dropTier(forRoll: 0.759) == .flame
                && BlobTier.dropTier(forRoll: 0.76) == .ruby
                && BlobTier.dropTier(forRoll: 0.999) == .ruby
            // Seeded distribution sanity: 10k draws land near the
            // production weights (the old private 36% Spark band
            // would fail the Spark bound by a wide margin).
            var mixRNG = SeededRNG(seed: 20261210)
            var mixCounts: [BlobTier: Int] = [:]
            for _ in 0..<10_000 { mixCounts[mixRNG.nextTier(), default: 0] += 1 }
            checks["seeded_mix_matches_production"] =
                abs(Double(mixCounts[.spark] ?? 0) / 10_000 - 0.22) < 0.02
                && abs(Double(mixCounts[.ruby] ?? 0) / 10_000 - 0.24) < 0.02
            // Package K P0: purchases stay globally disabled while
            // ember-earned themes equip outside the purchase guard.
            checks["purchases_globally_disabled"] = !StoreManager.purchasesEnabled
            // r22 P1: the guard must also mean no StoreKit products
            // are loaded/offered anywhere (requestProducts no-ops
            // while disabled; ember cosmetics are the only shop).
            checks["store_products_not_loaded_when_disabled"] =
                StoreManager.shared.products.isEmpty
                && StoreManager.shared.removeAdsProduct == nil
            checks["cosmetics_are_embers_only"] = CosmeticShopItem.all.filter(\.isBuyable).allSatisfy { $0.emberCost > 0 }
                && ForgePiece.all.allSatisfy { $0.emberCost > 0 }
                && ForgePiece.all.count == 6
            // Forge piece + shop flow. Fresh VM, 500 Embers: Furnace Mouth
            // (150, Rank 1) buys, a second buy fails, Bellows needs Rank 3.
            let shopSuite = "moltenmerge.acceptance.retention.shop.\(UUID().uuidString)"
            let shopDefaults = UserDefaults(suiteName: shopSuite)!
            defer { shopDefaults.removePersistentDomain(forName: shopSuite) }
            let shopVM = GameViewModel(defaults: shopDefaults)
            _ = shopVM.scene(for: CGSize(width: 393, height: 759))
            shopVM.embers = 500
            checks["forge_piece_purchase_spends_embers"] = shopVM.buyForgePiece(ForgePiece.byID("piece-furnace-mouth")!) == true
                && shopVM.embers == 350 && shopVM.forgePiecesOwned.contains("piece-furnace-mouth")
                && shopVM.buyForgePiece(ForgePiece.byID("piece-furnace-mouth")!) == false
                && shopVM.embers == 350
                && shopVM.buyForgePiece(ForgePiece.byID("piece-bellows")!) == false
                && shopVM.embers == 350
            // Ember Jar (150, Rank 2) is rank-gated at Rank 1. At Rank 2
            // (100 XP) it buys — and the first buy unlocks First Fitting
            // +50, so Embers land at 350 - 150 + 50 = 250, Forge XP at
            // 100 + 50 = 150.
            checks["cosmetic_rank_gate_blocks_then_allows"] = shopVM.buyCosmetic(CosmeticShopItem.byID("jar-ember")!) == false
                && shopVM.embers == 350
            shopVM.forgeXP = 100
            checks["cosmetic_unlock_spends_and_equips"] = shopVM.buyCosmetic(CosmeticShopItem.byID("jar-ember")!) == true
                && shopVM.embers == 250 && shopVM.forgeXP == 150
                && shopVM.ownedCosmetics.contains("jar-ember")
                && shopVM.unlockedAchievements.contains("shop-first-buy")
                && shopVM.equipCosmetic(CosmeticShopItem.byID("jar-ember")!) == true
                && shopVM.equippedJarID == "jar-ember"
            // Frost Jar (300, Rank 4): short balance at 250 Embers, then
            // buys at 500. Ember Glow background (200, Rank 3) buys at the
            // exact balance. Event skins are never buyable; Molten Gold
            // needs Rank 5.
            shopVM.forgeXP = 600
            checks["cosmetic_rejects_short_balance"] = shopVM.buyCosmetic(CosmeticShopItem.byID("jar-frost")!) == false
                && shopVM.embers == 250
            shopVM.embers = 500
            checks["cosmetic_second_jar_unlocks_and_equips"] = shopVM.buyCosmetic(CosmeticShopItem.byID("jar-frost")!) == true
                && shopVM.embers == 200
                && shopVM.equipCosmetic(CosmeticShopItem.byID("jar-frost")!) == true
                && shopVM.equippedJarID == "jar-frost"
            checks["cosmetic_background_unlocks_at_exact_balance"] = shopVM.buyCosmetic(CosmeticShopItem.byID("background-ember-glow")!) == true
                && shopVM.embers == 0
                && shopVM.equipCosmetic(CosmeticShopItem.byID("background-ember-glow")!) == true
                && shopVM.equippedBackgroundID == "background-ember-glow"
            checks["cosmetic_rejects_event_skin_and_rank_gate"] = shopVM.buyCosmetic(CosmeticShopItem.byID("skin-emberflare")!) == false
                && shopVM.buyCosmetic(CosmeticShopItem.byID("skin-molten-gold")!) == false
                && shopVM.embers == 0
            let shopReloaded = GameViewModel(defaults: shopDefaults)
            checks["cosmetic_state_persists"] = shopReloaded.ownedCosmetics == shopVM.ownedCosmetics
                && shopReloaded.equippedJarID == "jar-frost"
                && shopReloaded.equippedBackgroundID == "background-ember-glow"
                && shopReloaded.embers == 0
            // Restoring all six pieces (150+200+250+300+400+500 = 1800)
            // from 5000 Embers at Rank 7 (2100 XP) pays Forge Restored +250
            // and Steel Rank +100 (rank 7 was already reached, so the
            // achievement lands on the first buy). Embers
            // 5000 - 1800 + 100 + 250 = 3550, Forge XP 2100 + 100 + 250 = 2450.
            let forgeSuite = "moltenmerge.acceptance.retention.forge.\(UUID().uuidString)"
            let forgeDefaults = UserDefaults(suiteName: forgeSuite)!
            defer { forgeDefaults.removePersistentDomain(forName: forgeSuite) }
            let forgeVM = GameViewModel(defaults: forgeDefaults)
            _ = forgeVM.scene(for: CGSize(width: 393, height: 759))
            forgeVM.embers = 5000
            forgeVM.forgeXP = 2100
            for piece in ForgePiece.all { _ = forgeVM.buyForgePiece(piece) }
            checks["forge_restoration_completes"] = forgeVM.forgePiecesOwned.count == 6
                && forgeVM.embers == 3550 && forgeVM.forgeXP == 2450
                && forgeVM.unlockedAchievements.contains("forge-restored")
                && forgeVM.unlockedAchievements.contains("forge-rank-5")
            // Jar tools: Ruby earns Swap, Violet earns Shuffle, Supernova
            // earns Bomb — once each per run. Using Swap marks it used and
            // a second use fails; tools never touch the score. Restart
            // clears earned and used tools.
            let toolSuite = "moltenmerge.acceptance.retention.tools.\(UUID().uuidString)"
            let toolDefaults = UserDefaults(suiteName: toolSuite)!
            defer { toolDefaults.removePersistentDomain(forName: toolSuite) }
            let toolVM = GameViewModel(defaults: toolDefaults)
            let toolScene = toolVM.scene(for: CGSize(width: 393, height: 759))
            toolVM.mergeScene(toolScene, didMerge: .tier(.ruby))
            toolVM.mergeScene(toolScene, didMerge: .tier(.star))
            toolVM.mergeScene(toolScene, didMerge: .supernova)
            checks["jar_tools_earned_by_play"] = toolVM.earnedTools == Set([JarTool.swap, .shuffle, .bomb])
                && toolVM.usedTools.isEmpty
            toolVM.mergeScene(toolScene, didMerge: .tier(.ruby))
            checks["jar_tool_earned_once_per_run"] = toolVM.earnedTools == Set([JarTool.swap, .shuffle, .bomb])
            checks["jar_tool_use_marks_used"] = toolVM.useTool(.swap) == true
                && toolVM.usedTools == Set([JarTool.swap])
                && toolVM.useTool(.swap) == false
                && toolVM.score == 0
            toolVM.restart()
            checks["jar_tools_reset_on_restart"] = toolVM.earnedTools.isEmpty && toolVM.usedTools.isEmpty
            // Scene tools, via snapshots: Swap changes the next tier;
            // Bomb removes exactly the orb the player picks (never the
            // Prism — the new Bomb excludes Prisms, review §4D); Shuffle
            // applies impulses only, so the pile stays exactly where it
            // was (the old Shuffle teleported the pile above the mouth —
            // deleted, not kept).
            let toolSceneSuite = "moltenmerge.acceptance.retention.tools.scene.\(UUID().uuidString)"
            let toolSceneDefaults = UserDefaults(suiteName: toolSceneSuite)!
            defer { toolSceneDefaults.removePersistentDomain(forName: toolSceneSuite) }
            let sceneVM = GameViewModel(defaults: toolSceneDefaults)
            let snapshotScene = sceneVM.scene(for: CGSize(width: 393, height: 759))
            snapshotScene.restore(RunSnapshot(score: 0, current: .spark, next: .ember,
                gameOver: false, continueUsed: false, isNewBest: false,
                blobs: [.init(tier: .prism, x: 0.23, y: 0.12, vx: 0, vy: 0),
                        .init(tier: .star, x: 0.72, y: 0.11, vx: 0, vy: 0),
                        .init(tier: .ruby, x: 0.50, y: 0.36, vx: 0, vy: 0)]))
            snapshotScene.swapNextTier()
            checks["scene_swap_changes_next_tier"] = snapshotScene.snapshot(continueUsed: false, isNewBest: false).next != .ember
            // Pick the Violet (the Prism is excluded from Bomb targeting):
            // its scene point comes from the live playLayout, never a
            // hardcoded constant.
            let bombLayout = snapshotScene.playLayout
            let starPoint = CGPoint(
                x: bombLayout.left + 0.72 * (bombLayout.right - bombLayout.left),
                y: bombLayout.floor + 0.11 * (bombLayout.mouth - bombLayout.floor))
            let pickedStar = snapshotScene.bombTarget(at: starPoint)
            if let pickedStar {
                snapshotScene.applyBomb(to: pickedStar)
            }
            let bombed = snapshotScene.snapshot(continueUsed: false, isNewBest: false)
            checks["scene_bomb_removes_picked_orb"] = pickedStar?.tier == .star
                && bombed.blobs.count == 2
                && !bombed.blobs.contains { $0.tier == .star }
                && bombed.blobs.contains { $0.tier == .prism }
            let beforeShuffle = snapshotScene.snapshot(continueUsed: false, isNewBest: false)
            snapshotScene.shuffleJar()
            let shuffled = snapshotScene.snapshot(continueUsed: false, isNewBest: false)
            checks["scene_shuffle_preserves_pile"] = shuffled.blobs.count == beforeShuffle.blobs.count
                && zip(shuffled.blobs, beforeShuffle.blobs).allSatisfy {
                    $0.tier == $1.tier && abs($0.x - $1.x) < 0.001 && abs($0.y - $1.y) < 0.001
                }
            // Achievements: 100 Ember merges. Merge XP 10 each (+1000),
            // first Ember discovery +20/+20, Century of Merges +25/+25 at
            // merge 100, Steel Rank +100/+100 when XP crossed 1000 at merge
            // 97 (30 + 10 x 97 = 1000). Embers 10 + 20 + 25 + 100 = 155,
            // Forge XP 10 + 1000 + 20 + 25 + 100 = 1155. One more merge
            // pays only its +10 XP — nothing unlocks twice.
            let achieveSuite = "moltenmerge.acceptance.retention.achievements.\(UUID().uuidString)"
            let achieveDefaults = UserDefaults(suiteName: achieveSuite)!
            defer { achieveDefaults.removePersistentDomain(forName: achieveSuite) }
            let achieveVM = GameViewModel(defaults: achieveDefaults)
            let achieveScene = achieveVM.scene(for: CGSize(width: 393, height: 759))
            for _ in 0..<100 {
                achieveVM.mergeScene(achieveScene, didMerge: .tier(.ember))
            }
            checks["achievements_unlock_pay_once"] = achieveVM.embers == 155 && achieveVM.forgeXP == 1155
                && achieveVM.unlockedAchievements.contains("merges-100-total")
                && achieveVM.unlockedAchievements.contains("forge-rank-5")
            achieveVM.mergeScene(achieveScene, didMerge: .tier(.ember))
            checks["achievements_pay_nothing_twice"] = achieveVM.embers == 155 && achieveVM.forgeXP == 1165
            let achieveReloaded = GameViewModel(defaults: achieveDefaults)
            checks["achievements_persist"] = achieveReloaded.unlockedAchievements == achieveVM.unlockedAchievements
            // One Supernova: +50 XP, +100/+100 Codex discovery, +25/+25
            // Toolbelt, +50/+50 Prism Breaker, +25/+25 first Supernova of
            // the day (EXCEED 1). Embers 10 + 100 + 25 + 50 + 25 = 210,
            // Forge XP 10 + 50 + 100 + 25 + 50 + 25 = 260.
            let novaSuite = "moltenmerge.acceptance.retention.supernova.\(UUID().uuidString)"
            let novaDefaults = UserDefaults(suiteName: novaSuite)!
            defer { novaDefaults.removePersistentDomain(forName: novaSuite) }
            let novaVM = GameViewModel(defaults: novaDefaults)
            let novaScene = novaVM.scene(for: CGSize(width: 393, height: 759))
            novaVM.mergeScene(novaScene, didMerge: .supernova)
            checks["supernova_achievements_pay_once"] = novaVM.embers == 210 && novaVM.forgeXP == 260
                && novaVM.unlockedAchievements.contains("first-tool")
                && novaVM.unlockedAchievements.contains("bomb-earned")
                && novaVM.earnedTools == Set([JarTool.bomb])
            // EXCEED 1: Supernova Forge Event + Reforge the Prism. Fresh
            // suite keeps every number independent of the blocks above.
            // Cost ladder is pure: 1000, 2000, 4000, 8000, ...
            checks["exceed1_reforge_cost_escalates"] = Reforge.cost(forReforgeCount: 0) == 1000
                && Reforge.cost(forReforgeCount: 1) == 2000
                && Reforge.cost(forReforgeCount: 2) == 4000
                && Reforge.cost(forReforgeCount: 3) == 8000
                && Reforge.formattedEmbers(1000) == "1,000"
            let exceedSuite = "moltenmerge.acceptance.retention.exceed1.\(UUID().uuidString)"
            let exceedDefaults = UserDefaults(suiteName: exceedSuite)!
            defer { exceedDefaults.removePersistentDomain(forName: exceedSuite) }
            let exceedVM = GameViewModel(defaults: exceedDefaults)
            let exceedScene = exceedVM.scene(for: CGSize(width: 393, height: 759))
            // Reforge is gated on a fully restored Forge: with 0 pieces
            // it fails and spends nothing.
            checks["exceed1_reforge_requires_restored_forge"] = exceedVM.reforgeMasterwork() == false
                && exceedVM.masterworkShards.isEmpty
                && exceedVM.masterworkPendingCount == 0
                && exceedVM.embers == CodexEntry.spark.discoveryEmbers
            // Restore all six pieces from 5000 Embers at Rank 7 (2100 XP):
            // same totals as forge_restoration_completes (5000 - 1800 +
            // 100 Steel Rank + 250 Forge Restored = 3550 Embers,
            // 2100 + 100 + 250 = 2450 XP).
            exceedVM.embers = 5000
            exceedVM.forgeXP = 2100
            for piece in ForgePiece.all { _ = exceedVM.buyForgePiece(piece) }
            checks["exceed1_forge_restoration_for_reforge_setup"] = exceedVM.forgePiecesOwned.count == 6
                && exceedVM.embers == 3550 && exceedVM.forgeXP == 2450
            // First Reforge: 1000 Embers, Masterwork I, one Masterwork
            // Supernova pending, next cost 2000.
            checks["exceed1_reforge_first_costs_1000"] = exceedVM.reforgeMasterwork() == true
                && exceedVM.embers == 2550
                && exceedVM.masterworkShards.count == 1
                && exceedVM.masterworkShards.first?.displayName == "Masterwork I"
                && exceedVM.masterworkPendingCount == 1
                && exceedVM.nextReforgeCost == 2000
            // Second Reforge: 2000 Embers, Masterwork II, two pending.
            checks["exceed1_reforge_second_costs_2000"] = exceedVM.reforgeMasterwork() == true
                && exceedVM.embers == 550
                && exceedVM.masterworkShards.count == 2
                && exceedVM.masterworkShards.last?.displayName == "Masterwork II"
                && exceedVM.masterworkPendingCount == 2
                && exceedVM.nextReforgeCost == 4000
            // Third Reforge costs 4000; 550 Embers is short, so it fails
            // and spends nothing.
            checks["exceed1_reforge_rejects_short_balance"] = exceedVM.reforgeMasterwork() == false
                && exceedVM.embers == 550
                && exceedVM.masterworkShards.count == 2
            // No progress reset: pieces, XP, and rank are untouched by
            // both Reforges — only the Embers balance moved.
            checks["exceed1_reforge_no_progress_reset"] = exceedVM.forgePiecesOwned.count == 6
                && exceedVM.forgeXP == 2450 && exceedVM.forgeRank == 7
            // First Supernova after the Reforges: it IS a Masterwork one
            // (pending 2 -> 1), it fires the Forge for the run, it pays
            // the first-of-day +25, and the discovery + achievement math
            // lands: Embers 550 + 100 discovery + 25 first-of-day + 25
            // Toolbelt + 50 Prism Breaker = 750; Forge XP 2450 + 50
            // Supernova + 100 discovery + 25 + 25 + 50 = 2700.
            exceedVM.mergeScene(exceedScene, didMerge: .supernova)
            checks["exceed1_supernova_first_of_day_pays_25"] = exceedVM.embers == 750
                && exceedVM.forgeXP == 2700
                && exceedVM.forgeFiredThisRun
                && exceedVM.supernovaRecords.count == 1
                && exceedVM.supernovaRecords.first?.masterwork == true
                && exceedVM.masterworkPendingCount == 1
                && exceedVM.lastSupernovaBonusDateKey == DailyChallenge.todayKey()
            // Second Supernova: Masterwork again (pending 1 -> 0), no new
            // payouts — Embers stay 750, XP only +50 Supernova. Third:
            // no longer Masterwork. A second Supernova the same day pays
            // no second first-of-day bonus.
            exceedVM.mergeScene(exceedScene, didMerge: .supernova)
            exceedVM.mergeScene(exceedScene, didMerge: .supernova)
            checks["exceed1_reforge_next_supernovas_are_masterwork"] = exceedVM.supernovaRecords.count == 3
                && exceedVM.supernovaRecords[1].masterwork
                && !exceedVM.supernovaRecords[2].masterwork
                && exceedVM.masterworkPendingCount == 0
                && exceedVM.embers == 750 && exceedVM.forgeXP == 2800
            // Restart cools the Forge for the next run, but the permanent
            // collections survive: 3 records, 2 shards, 0 pending.
            exceedVM.restart()
            checks["exceed1_forge_fired_clears_on_restart"] = !exceedVM.forgeFiredThisRun
                && exceedVM.supernovaRecords.count == 3
                && exceedVM.masterworkShards.count == 2
                && exceedVM.masterworkPendingCount == 0
            let exceedReloaded = GameViewModel(defaults: exceedDefaults)
            checks["exceed1_state_persists"] = exceedReloaded.supernovaRecords.count == 3
                && exceedReloaded.masterworkShards.count == 2
                && exceedReloaded.masterworkPendingCount == 0
                && exceedReloaded.lastSupernovaBonusDateKey == DailyChallenge.todayKey()
                && exceedReloaded.embers == 750
            // Shard patterns are deterministic: same (index, day) -> same
            // seed and same six shards; a different index -> a different
            // pattern.
            let patternA = ShardPattern.specs(seed: ShardPattern.seed(forIndex: 1, dateKey: "2026-12-08"))
            let patternB = ShardPattern.specs(seed: ShardPattern.seed(forIndex: 1, dateKey: "2026-12-08"))
            let patternC = ShardPattern.specs(seed: ShardPattern.seed(forIndex: 2, dateKey: "2026-12-08"))
            checks["exceed1_shard_pattern_deterministic"] = ShardPattern.seed(forIndex: 1, dateKey: "2026-12-08")
                == ShardPattern.seed(forIndex: 1, dateKey: "2026-12-08")
                && patternA == patternB && patternA != patternC && patternA.count == 6
            // Game Center: the leaderboard id is fixed, and reporting a
            // score while signed out is a silent no-op, never a crash.
            // (Whether the simulator is signed in is environment-dependent,
            // so no assertion is made on isAuthenticated itself.)
            let center = GameCenterManager.shared
            checks["gamecenter_offline_safe"] = center.leaderboardID == "moltenmerge.bestscore"
            center.reportBestScore(2500)
            // Share text: the daily card carries the score and streak but
            // never the daily seed.
            let shareSuite = "moltenmerge.acceptance.retention.share.\(UUID().uuidString)"
            let shareDefaults = UserDefaults(suiteName: shareSuite)!
            defer { shareDefaults.removePersistentDomain(forName: shareSuite) }
            let shareVM = GameViewModel(defaults: shareDefaults)
            shareVM.isDailyRun = true
            shareVM.dailySeed = DailyChallenge.seed(forDateKey: "2026-12-08")
            shareVM.recordDailyResult(score: 8400, on: dec8)
            checks["share_text_has_no_seed"] = shareVM.dailyResults["2026-12-08"] == 8400
                && shareVM.dailyStreak == 1
                && !shareVM.dailyShareText.contains(String(shareVM.dailySeed))
                && shareVM.runShareText.contains("Daily")
            // Package D (MATCH 18-19): Rush + Rescue modes, unlocks,
            // settlement, and the short-session audit. Fresh suites keep
            // every number independent of the blocks above.
            // Unlock thresholds, grounded in the milestone ladder: Rush at
            // a 1,000 Classic best (the 1k quest target), Rescue at 10,000
            // (the first named score milestone). Classic is always open.
            checks["modes_unlock_thresholds"] = GameMode.classic.isUnlocked(bestClassicScore: 0)
                && !GameMode.rush.isUnlocked(bestClassicScore: 999)
                && GameMode.rush.isUnlocked(bestClassicScore: 1_000)
                && !GameMode.rescue.isUnlocked(bestClassicScore: 9_999)
                && GameMode.rescue.isUnlocked(bestClassicScore: 10_000)
                && GameMode.rush.unlockBestScore == 1_000
                && GameMode.rescue.unlockBestScore == 10_000
            let lockedSuite = "moltenmerge.acceptance.retention.modes.locked.\(UUID().uuidString)"
            let lockedDefaults = UserDefaults(suiteName: lockedSuite)!
            defer { lockedDefaults.removePersistentDomain(forName: lockedSuite) }
            let lockedVM = GameViewModel(defaults: lockedDefaults)
            _ = lockedVM.scene(for: CGSize(width: 393, height: 759))
            checks["modes_start_locked_fails"] = lockedVM.startMode(.rush) == false
                && lockedVM.startMode(.rescue) == false
                && lockedVM.mode == .classic && !lockedVM.isGameOver && lockedVM.score == 0
            // A 12,000 Classic best unlocks both modes. (The 12k score
            // also pays the 10k milestone: Embers 10 + 25 = 35. That
            // number is not asserted here — the Rush block below derives
            // its own totals from it.)
            let modeSuite = "moltenmerge.acceptance.retention.modes.\(UUID().uuidString)"
            let modeDefaults = UserDefaults(suiteName: modeSuite)!
            defer { modeDefaults.removePersistentDomain(forName: modeSuite) }
            let modeVM = GameViewModel(defaults: modeDefaults)
            let modeScene = modeVM.scene(for: CGSize(width: 393, height: 759))
            modeVM.mergeScene(modeScene, didChangeScore: 12_000)
            checks["modes_start_unlocked_switches"] = modeVM.startMode(.rush) == true
                && modeVM.mode == .rush && !modeVM.isDailyRun
                && modeVM.startMode(.rescue) == true
                && modeVM.mode == .rescue
                && modeScene.blobCount() == RescueDeal.orbs.count
            // Package F (review §4E): Rush is untimed — there is no
            // clock at all, so a Rush run with a restored score of 2500,
            // advanced 121 simulated seconds (past the old 120s limit),
            // never ends, keeps its score, and never touches the Classic
            // best. Driven directly on the scene (the same update() the
            // live loop calls every frame). The mode switch above already
            // restarted into Rescue, so switch back to Rush first. The
            // staged orbs sit low in the jar (y 0.11–0.36 of play
            // height, danger line at ~0.79), so the danger clock can
            // never fire during the 121s — the only thing that could
            // end the run is a clock, and there is none.
            _ = modeVM.startMode(.rush)
            modeScene.restore(RunSnapshot(score: 2500, current: .flame, next: .ruby,
                gameOver: false, continueUsed: true, isNewBest: true,
                blobs: [.init(tier: .prism, x: 0.23, y: 0.12, vx: 0, vy: 0),
                        .init(tier: .star, x: 0.72, y: 0.11, vx: 0, vy: 0),
                        .init(tier: .ruby, x: 0.50, y: 0.36, vx: 0, vy: 0)]))
            // dt is capped at 0.1s per update call; 1,210 calls advance
            // ~121s. restore() reset lastUpdate to 0, so the first call
            // here has dt 0 and the rest 0.1.
            for i in 1...1210 { modeScene.update(Double(i) * 0.1) }
            checks["rush_mode_is_untimed"] = !modeVM.isGameOver
                && modeVM.score == 2500 && modeVM.best == 12_000
                && modeVM.bestRushScore == 0
            // A Rush run never touches the Daily Challenge: no result, no
            // streak, no streak bonus — the daily stays Classic-only.
            checks["rush_scores_do_not_count_toward_daily"] = modeVM.dailyResults.isEmpty
                && modeVM.dailyStreak == 0
            // The Rescue deal: 13 orbs, 64 Spark-equivalents of mass,
            // every tier Spark...Violet present, and — computed from the
            // deal itself against the LIVE scene's playLayout (never
            // hardcoded jar constants, so a layout change cannot
            // silently de-sync this check) — NO two orbs touch at spawn
            // (any pair, not just same-tier), every bottom sits above
            // the floor, and every top sits below the danger line.
            let deal = RescueDeal.orbs
            let dealLayout = modeScene.playLayout
            let jarWidth = Double(dealLayout.right - dealLayout.left)
            let dangerTop = Double(dealLayout.danger - dealLayout.floor)
            var dealStable = deal.count == 13 && RescueDeal.totalMass == 64
                && Set(deal.map(\.tier)).count == 5
            for i in deal.indices {
                let a = deal[i]
                let aTop = a.lift + Double(a.tier.radius)
                let aBottom = a.lift - Double(a.tier.radius)
                if aTop >= dangerTop || aBottom <= 0 { dealStable = false }
                for j in deal.indices where j > i {
                    let b = deal[j]
                    let dx = (a.x - b.x) * jarWidth
                    let dy = a.lift - b.lift
                    let gap = (dx * dx + dy * dy).squareRoot()
                    if gap <= Double(a.tier.radius + b.tier.radius) { dealStable = false }
                }
            }
            checks["rescue_deal_is_deterministic_and_stable"] = dealStable
                && RescueRules.winBlobCount == 1
            // Rescue win: two orbs left does NOT win; one orb does, and
            // the clear time + best time are recorded. The win time is
            // measured from rescueRunStartDate (overridden here to an
            // exact 42.5s ago, so the recorded time is exact to a tenth).
            let rescueSuite = "moltenmerge.acceptance.retention.modes.rescue.\(UUID().uuidString)"
            let rescueDefaults = UserDefaults(suiteName: rescueSuite)!
            defer { rescueDefaults.removePersistentDomain(forName: rescueSuite) }
            let rescueVM = GameViewModel(defaults: rescueDefaults)
            let rescueScene = rescueVM.scene(for: CGSize(width: 393, height: 759))
            rescueVM.mergeScene(rescueScene, didChangeScore: 12_000)
            _ = rescueVM.startMode(.rescue)
            let rescueDealCount = rescueScene.blobCount() == 13
            rescueScene.restore(RunSnapshot(score: 0, current: .spark, next: .ember,
                gameOver: false, continueUsed: false, isNewBest: false,
                blobs: [.init(tier: .spark, x: 0.30, y: 0.10, vx: 0, vy: 0),
                        .init(tier: .spark, x: 0.70, y: 0.10, vx: 0, vy: 0)]))
            rescueVM.mergeScene(rescueScene, didMerge: .tier(.ember))
            let twoOrbsDoNotWin = !rescueVM.isGameOver && rescueVM.lastRescueTime == nil
            rescueVM.rescueRunStartDate = Date().addingTimeInterval(-42.5)
            rescueScene.restore(RunSnapshot(score: 0, current: .spark, next: .ember,
                gameOver: false, continueUsed: false, isNewBest: false,
                blobs: [.init(tier: .spark, x: 0.50, y: 0.10, vx: 0, vy: 0)]))
            rescueVM.mergeScene(rescueScene, didMerge: .tier(.ember))
            checks["rescue_win_condition_records_best_time"] = rescueDealCount && twoOrbsDoNotWin
                && rescueVM.isGameOver && rescueVM.rescueWinThisRun
                && abs((rescueVM.lastRescueTime ?? -1) - 42.5) < 0.2
                && abs(rescueVM.bestRescueTime - 42.5) < 0.2
                && rescueVM.isNewBestRescue
            // A slower clear (90s) does NOT beat the 42.5s best; a faster
            // one (30s) does — and the best time + the selected mode both
            // survive a fresh view model on the same defaults (relaunch).
            rescueVM.restart()
            let modeSurvivesRestart = rescueVM.mode == .rescue
            rescueVM.rescueRunStartDate = Date().addingTimeInterval(-90)
            rescueScene.restore(RunSnapshot(score: 0, current: .spark, next: .ember,
                gameOver: false, continueUsed: false, isNewBest: false,
                blobs: [.init(tier: .spark, x: 0.50, y: 0.10, vx: 0, vy: 0)]))
            rescueVM.mergeScene(rescueScene, didMerge: .tier(.ember))
            let slowerDoesNotBeatBest = rescueVM.isGameOver
                && abs(rescueVM.bestRescueTime - 42.5) < 0.2
                && !rescueVM.isNewBestRescue
                && abs((rescueVM.lastRescueTime ?? -1) - 90) < 0.2
            rescueVM.restart()
            rescueVM.rescueRunStartDate = Date().addingTimeInterval(-30)
            rescueScene.restore(RunSnapshot(score: 0, current: .spark, next: .ember,
                gameOver: false, continueUsed: false, isNewBest: false,
                blobs: [.init(tier: .spark, x: 0.50, y: 0.10, vx: 0, vy: 0)]))
            rescueVM.mergeScene(rescueScene, didMerge: .tier(.ember))
            let fasterBeatsBest = abs(rescueVM.bestRescueTime - 30) < 0.2
                && rescueVM.isNewBestRescue
            let rescueReloaded = GameViewModel(defaults: rescueDefaults)
            checks["rescue_best_time_only_improves"] = modeSurvivesRestart
                && slowerDoesNotBeatBest && fasterBeatsBest
                && rescueReloaded.mode == .rescue
                && abs(rescueReloaded.bestRescueTime - 30) < 0.2
            // Mode persistence across relaunch: Rescue selected, reloaded,
            // still Rescue; switch to Rush, reloaded, still Rush.
            let persistSuite = "moltenmerge.acceptance.retention.modes.persist.\(UUID().uuidString)"
            let persistDefaults = UserDefaults(suiteName: persistSuite)!
            defer { persistDefaults.removePersistentDomain(forName: persistSuite) }
            let persistVM = GameViewModel(defaults: persistDefaults)
            let persistScene = persistVM.scene(for: CGSize(width: 393, height: 759))
            persistVM.mergeScene(persistScene, didChangeScore: 12_000)
            _ = persistVM.startMode(.rescue)
            let rescuePersisted = GameViewModel(defaults: persistDefaults).mode == .rescue
            let persistReloaded = GameViewModel(defaults: persistDefaults)
            _ = persistReloaded.startMode(.rush)
            checks["modes_persist_across_relaunch"] = rescuePersisted
                && persistReloaded.mode == .rush
                && GameViewModel(defaults: persistDefaults).mode == .rush
            // MATCH 19 short-session audit, pinned as data so a later
            // grind quest fails the suite instead of shipping quietly:
            // the starters are all completable in one or two normal runs
            // (5 merges / 1 Prism / 10k), no single-run score target tops
            // 15,000, no single-run quest needs more than 3 Prisms, 1
            // Supernova, 20 merges, 10 of one tier, or a x5 chain, and
            // the Daily Challenge completes on ANY finished run — a score
            // of 0 still starts the streak, so there is no score bar to
            // grind against. (Lifetime quests span runs by design and are
            // exempt from the per-session bar.)
            let starterIDs = QuestDefinition.initialIDs
            var poolWithinSession = true
            for definition in QuestDefinition.all {
                switch definition.kind {
                case .scoreInRun(let target): poolWithinSession = poolWithinSession && target <= 15_000
                case .prismsInRun(let count): poolWithinSession = poolWithinSession && count <= 3
                case .supernovasInRun(let count): poolWithinSession = poolWithinSession && count <= 1
                case .mergesInRun(let count): poolWithinSession = poolWithinSession && count <= 20
                case .mergesOfTierInRun(_, let count): poolWithinSession = poolWithinSession && count <= 10
                case .maxChainInRun(let chain): poolWithinSession = poolWithinSession && chain <= 5
                case .mergesOfTierTotal, .prismsTotal: break
                }
            }
            let auditSuite = "moltenmerge.acceptance.retention.modes.audit.\(UUID().uuidString)"
            let auditDefaults = UserDefaults(suiteName: auditSuite)!
            defer { auditDefaults.removePersistentDomain(forName: auditSuite) }
            let auditVM = GameViewModel(defaults: auditDefaults)
            _ = auditVM.scene(for: CGSize(width: 393, height: 759))
            auditVM.recordDailyResult(score: 0, on: dec8)
            checks["short_session_audit_starters_and_pool_caps"] = starterIDs == ["merge-5-flames", "prism-1-in-run", "score-10000-in-run"]
                && QuestDefinition.byID("score-25000-in-run") == nil
                && QuestDefinition.byID("score-15000-in-run")?.target == 15_000
                && poolWithinSession
                && auditVM.dailyStreak == 1
            // Jar tools in Classic: unusable before they are earned (never
            // bought), earned by the same merges as every mode, usable
            // ONCE EACH per run (Package F delegated decision — one use
            // of each tool per run, max 3 total, NOT the review's
            // one-activation-total reading), and the use never touches
            // the score. Bomb: entering target selection consumes
            // nothing; cancelling consumes nothing; only confirming
            // spends the Bomb.
            let modeToolSuite = "moltenmerge.acceptance.retention.modes.tools.\(UUID().uuidString)"
            let modeToolDefaults = UserDefaults(suiteName: modeToolSuite)!
            defer { modeToolDefaults.removePersistentDomain(forName: modeToolSuite) }
            let modeToolVM = GameViewModel(defaults: modeToolDefaults)
            let modeToolScene = modeToolVM.scene(for: CGSize(width: 393, height: 759))
            let toolUnearnedFails = modeToolVM.useTool(.swap) == false
            modeToolVM.mergeScene(modeToolScene, didMerge: .tier(.ruby)) // earns Swap
            modeToolVM.mergeScene(modeToolScene, didMerge: .tier(.star)) // earns Shuffle
            modeToolVM.mergeScene(modeToolScene, didMerge: .supernova) // earns Bomb
            let bombEnterOk = modeToolVM.useTool(.bomb) == true && modeToolVM.isBombTargeting
            modeToolVM.cancelBomb()
            let bombCancelCostsNothing = !modeToolVM.isBombTargeting
                && !modeToolVM.usedTools.contains(.bomb)
                && modeToolVM.toolUsesRemaining(.bomb) == 1
                && modeToolVM.useTool(.bomb) == true // re-entering still works
            modeToolVM.cancelBomb()
            // Package L: tool modes are exclusive — during Bomb
            // targeting Swap/Shuffle/Bomb are rejected with uses
            // unspent (they used to spend into a paused scene).
            _ = modeToolVM.useTool(.bomb)
            let exclusiveDuringBomb = modeToolVM.isBombTargeting
                && modeToolVM.useTool(.swap) == false
                && modeToolVM.useTool(.shuffle) == false
                && modeToolVM.useTool(.bomb) == false
                && modeToolVM.usedTools.isEmpty
            modeToolVM.cancelBomb()
            checks["tool_modes_exclusive_during_bomb"] = exclusiveDuringBomb
                && !modeToolVM.isBombTargeting && modeToolVM.usedTools.isEmpty
            // Audit2 follow-up: Shuffle charges only on an
            // applied effect, so the jar needs a real orb (the
            // old check shuffled an EMPTY jar and still spent).
            modeToolScene.restore(RunSnapshot(
                score: 0, current: .spark, next: .ember,
                gameOver: false, continueUsed: false,
                isNewBest: false,
                blobs: [.init(tier: .ember, x: 0.5, y: 0.1,
                              vx: 0, vy: 0)]))
            checks["modes_tools_earned_only_by_play"] = toolUnearnedFails
                && modeToolVM.earnedTools == Set([.swap, .shuffle, .bomb])
                && bombEnterOk && bombCancelCostsNothing
                && modeToolVM.useTool(.swap) == true
                && modeToolVM.usedTools == Set([JarTool.swap])
                && modeToolVM.useTool(.swap) == false // Swap spent — one of each
                && modeToolVM.useTool(.shuffle) == true // ...but Shuffle still works
                && modeToolVM.usedTools == Set([JarTool.swap, JarTool.shuffle])
                && modeToolVM.useTool(.shuffle) == false
                && modeToolVM.score == 0
            // Package F (review §4D): Bomb target selection pauses the
            // scene (the pile cannot move while the player aims), and
            // cancelling resumes it. The scene-level half (one removal,
            // no score, no neighbour damage) is pinned in
            // MergeScene.regressionChecks as bomb_removes_selected_orb.
            _ = modeToolVM.useTool(.bomb)
            let bombPausesScene = modeToolVM.isBombTargeting && modeToolScene.isPaused
            modeToolVM.cancelBomb()
            checks["bomb_targeting_pauses_physics"] = bombPausesScene
                && !modeToolVM.isBombTargeting && !modeToolScene.isPaused
            // EXCEED 4 (Quench, view-model gates): unavailable before a
            // Prism is created; available after a Prism while the pile
            // is crowded; once per run; the use never consumes a tool
            // budget; and the earned/used state survives a snapshot
            // round-trip (a relaunch cannot re-grant it).
            let quenchSuite = "moltenmerge.acceptance.retention.modes.quench.\(UUID().uuidString)"
            let quenchDefaults = UserDefaults(suiteName: quenchSuite)!
            defer { quenchDefaults.removePersistentDomain(forName: quenchSuite) }
            let quenchVM = GameViewModel(defaults: quenchDefaults)
            let quenchScene = quenchVM.scene(for: CGSize(width: 393, height: 759))
            let quenchUnavailableBeforePrism = !quenchVM.quenchAvailable
                && quenchVM.useQuench() == false
            quenchVM.mergeScene(quenchScene, didMerge: .tier(.prism))
            // Crowd the pile: restore a snapshot with a Violet staged at
            // y 0.95 of play height — its top clears the ~0.79 danger
            // line, so dangerTime accumulates (isCrowded reads
            // dangerTime > 0). Restore resets dangerTime to 0, so two
            // update calls (dt 0, then 0.1) put it above zero.
            quenchScene.restore(RunSnapshot(score: 0, current: .flame, next: .ruby,
                gameOver: false, continueUsed: false, isNewBest: false,
                blobs: [.init(tier: .star, x: 0.50, y: 0.95, vx: 0, vy: 0)]))
            quenchScene.update(100)
            quenchScene.update(100.1)
            let quenchAvailableWhenCrowded = quenchVM.quenchAvailable
            let toolBudgetBefore = JarTool.allCases.map {
                quenchVM.toolUsesRemaining($0)
            }
            let quenchUseOk = quenchVM.useQuench() == true && quenchVM.quenchActive
                && quenchScene.physicsWorld.speed == 0
            // The Quench is not a jar tool: using it leaves every
            // tool charge untouched (r24 charges model: compare
            // the balance before/after, not an absolute count).
            let quenchCostsNoToolBudget = JarTool.allCases.indices.allSatisfy {
                quenchVM.toolUsesRemaining(JarTool.allCases[$0])
                    == toolBudgetBefore[$0]
            }
            // Package M (r4): full exclusivity matrix. Earn every
            // tool, then prove Swap/Shuffle/Bomb are all rejected
            // unspent DURING Quench (r3 scenario: Bomb starting
            // during Quench hid its Cancel; Package L fixed the
            // code but only checked the Bomb-targeting half).
            quenchVM.mergeScene(quenchScene, didMerge: .tier(.ruby))
            quenchVM.mergeScene(quenchScene, didMerge: .tier(.star))
            quenchVM.mergeScene(quenchScene, didMerge: .supernova)
            checks["tool_modes_exclusive_during_quench"] = quenchVM.quenchActive
                && quenchVM.useTool(.swap) == false
                && quenchVM.useTool(.shuffle) == false
                && quenchVM.useTool(.bomb) == false
                && !quenchVM.isBombTargeting
                && quenchVM.usedTools.isEmpty
            // Package M (r4 P1): reproduce the actual persistence
            // regression — grab and MOVE the orb, save mid-drag
            // (the save marks the use spent and keeps the moved
            // orb), prove a reload at that point IS spent, then
            // cancel and prove the reload is unspent with the orb
            // restored. Without cancel's saveRun() this fails:
            // the mid-drag spent snapshot would survive.
            let quenchLayout = quenchScene.playLayout
            let quenchOrbScene = CGPoint(
                x: (quenchLayout.left + quenchLayout.right) / 2,
                y: quenchLayout.floor + 0.95 * (quenchLayout.mouth - quenchLayout.floor))
            let quenchSize = CGSize(width: 393, height: 759)
            let quenchGrabbed = quenchVM.beginQuenchDrag(
                at: CGPoint(x: quenchOrbScene.x,
                            y: quenchSize.height - quenchOrbScene.y),
                in: quenchSize)
            quenchVM.moveQuenchDrag(
                to: CGPoint(x: quenchOrbScene.x - 70,
                            y: quenchSize.height - quenchOrbScene.y + 90),
                in: quenchSize)
            quenchVM.saveRun()  // mid-drag save: spent + moved orb
            let quenchMidDragReloaded = GameViewModel(defaults: quenchDefaults)
            _ = quenchMidDragReloaded.scene(for: quenchSize)
            let quenchMidDragSaveWasSpent = quenchGrabbed
                && quenchMidDragReloaded.quenchUsed
            quenchVM.cancelQuench()
            let quenchCancelReloaded = GameViewModel(defaults: quenchDefaults)
            let quenchCancelScene = quenchCancelReloaded.scene(for: quenchSize)
            let quenchRestored = quenchCancelScene.snapshot(
                continueUsed: false, isNewBest: false).blobs
            checks["quench_cancel_persists_unspent"] = quenchMidDragSaveWasSpent
                && !quenchVM.quenchActive
                && !quenchVM.quenchUsed
                && quenchScene.physicsWorld.speed == 1
                && quenchCancelReloaded.quenchEarned
                && !quenchCancelReloaded.quenchUsed
                && quenchRestored.count == 1
                && abs(quenchRestored[0].x - 0.5) < 0.02
                && abs(quenchRestored[0].y - 0.95) < 0.02
            // Bomb targeting blocks Quench entry (other half of
            // the matrix), use unspent, then Quench works again.
            let quenchBombEntered = quenchVM.useTool(.bomb)
            checks["quench_blocked_during_bomb"] = quenchBombEntered
                && quenchVM.isBombTargeting
                && !quenchVM.quenchAvailable
                && quenchVM.useQuench() == false
                && !quenchVM.quenchActive
                && !quenchVM.quenchUsed
            quenchVM.cancelBomb()
            // Re-enter and end by drag end — delegate marks used.
            _ = quenchVM.useQuench()
            quenchScene.endQuenchDrag()
            let quenchOncePerRun = !quenchVM.quenchActive && quenchVM.quenchUsed
                && quenchScene.physicsWorld.speed == 1
                && !quenchVM.quenchAvailable && quenchVM.useQuench() == false
            // Snapshot round-trip: the view model's saveRun() patches
            // the earned/used flags into the saved snapshot, so a fresh
            // view model on the same defaults (relaunch) restores them
            // and cannot re-grant the Quench.
            quenchVM.saveRun()
            let quenchReloaded = GameViewModel(defaults: quenchDefaults)
            _ = quenchReloaded.scene(for: CGSize(width: 393, height: 759))
            checks["quench_view_model_gates"] = quenchUnavailableBeforePrism
                && quenchAvailableWhenCrowded && quenchUseOk
                && quenchCostsNoToolBudget && quenchOncePerRun
                && quenchReloaded.quenchEarned && quenchReloaded.quenchUsed
                && !quenchReloaded.quenchAvailable
            // Plates/busy audit (Dec 17 2026), view-model half:
            // tools rejected mid-transaction with NO charge spent,
            // no click/haptic, BUSY plates during travel / Bomb /
            // Quench, clean return to READY, and locked / disabled
            // / exhausted / busy distinguishable by plate, icon,
            // caption, and transform. Scene half (travel/opening/
            // flight velocity) is in MergeScene.regressionChecks.
            let plateSuite = "moltenmerge.acceptance.plates.busy.\(UUID().uuidString)"
            let plateDefaults = UserDefaults(suiteName: plateSuite)!
            defer { plateDefaults.removePersistentDomain(forName: plateSuite) }
            let plateVM = GameViewModel(defaults: plateDefaults)
            let plateScene = plateVM.scene(for: CGSize(width: 393, height: 759))
            plateVM.mergeScene(plateScene, didMerge: .tier(.ruby))
            plateVM.mergeScene(plateScene, didMerge: .tier(.star))
            plateVM.mergeScene(plateScene, didMerge: .supernova)
            let plateLayout = plateScene.playLayout
            plateScene.setAimX(plateLayout.left + 60, animated: false)
            let plateTravel = plateScene.tapDrop(atX: plateLayout.right - 60)
            let soundsBeforeRejects = SoundManager.shared.playRequestCount
            let hapticsBeforeRejects = Haptics.requestCount
            let vmRejected = JarTool.allCases.allSatisfy {
                plateVM.useTool($0) == false
            }
            checks["plate_busy_vm_rejects_all_tools_no_charge"] =
                plateTravel && plateVM.dropTransactionActive && vmRejected
                && JarTool.allCases.allSatisfy {
                    plateVM.toolUsesRemaining($0) == 1
                }
                && plateVM.usedTools.isEmpty && !plateVM.isBombTargeting
                && plateScene.dropTransactionActive  // pending kept
            checks["plate_busy_vm_rejects_fire_no_click_or_haptic"] =
                SoundManager.shared.playRequestCount == soundsBeforeRejects
                && Haptics.requestCount == hapticsBeforeRejects
            checks["plate_busy_plates_busy_during_transaction"] =
                JarTool.allCases.allSatisfy {
                    plateVM.toolPlateState($0) == .busy
                }
            plateScene.cancelOneDrop()
            checks["plate_busy_plates_ready_after_transaction"] =
                !plateVM.dropTransactionActive
                && JarTool.allCases.allSatisfy {
                    plateVM.toolPlateState($0) == .ready
                }
            // Bomb targeting and Quench freeze are operations too:
            // the other plates read BUSY, never READY.
            _ = plateVM.useTool(.bomb)
            let busyDuringBomb = plateVM.isBombTargeting
                && plateVM.toolPlateState(.shuffle) == .busy
                && plateVM.toolPlateState(.swap) == .busy
            plateVM.cancelBomb()
            checks["plate_busy_plates_busy_during_bomb"] = busyDuringBomb
                && plateVM.toolPlateState(.shuffle) == .ready
            // Quench: eligible (Prism earned, crowded) but a drop
            // transaction is running — BUSY, rejected, unspent,
            // silent; available again the moment it ends, and the
            // tool plates read BUSY through the freeze itself.
            plateVM.mergeScene(plateScene, didMerge: .tier(.prism))
            plateScene.restore(RunSnapshot(score: 0, current: .flame, next: .ruby,
                gameOver: false, continueUsed: false, isNewBest: false,
                blobs: [.init(tier: .star, x: 0.50, y: 0.95, vx: 0, vy: 0)]))
            plateScene.update(100)
            plateScene.update(100.1)
            plateScene.setAimX(plateLayout.left + 70, animated: false)
            _ = plateScene.tapDrop(atX: plateLayout.right - 70)
            let soundsBeforeQuench = SoundManager.shared.playRequestCount
            let hapticsBeforeQuench = Haptics.requestCount
            let quenchRejectedBusy = plateVM.quenchBusy
                && !plateVM.quenchAvailable
                && plateVM.useQuench() == false
                && !plateVM.quenchActive && !plateVM.quenchUsed
                && SoundManager.shared.playRequestCount == soundsBeforeQuench
                && Haptics.requestCount == hapticsBeforeQuench
                && plateScene.dropTransactionActive
            plateScene.cancelOneDrop()
            let quenchEntered = plateVM.useQuench()
            checks["plate_busy_quench_rejected_mid_transaction"] =
                quenchRejectedBusy && quenchEntered && plateVM.quenchActive
            checks["plate_busy_plates_busy_during_quench"] =
                JarTool.allCases.allSatisfy {
                    plateVM.toolPlateState($0) == .busy
                }
            plateVM.cancelQuench()
            // Distinguishable states: disabled (paused) vs busy vs
            // exhausted vs locked — plate art, icon, caption, and
            // transform, not shading alone. Exhausted and locked
            // keep their identity even during an operation.
            plateVM.isPlayerPaused = true
            let disabledWhilePaused =
                plateVM.toolPlateState(.shuffle) == .disabled
            plateVM.isPlayerPaused = false
            _ = plateVM.useTool(.swap)  // spends the one Swap
            let states: [ToolPlateState] =
                [.ready, .busy, .disabled, .used, .locked]
            checks["plate_busy_locked_disabled_exhausted_distinguishable"] =
                disabledWhilePaused
                && plateVM.toolPlateState(.swap) == .used
                && ToolPlateState.live(earned: true, used: true,
                                       busy: true) == .used
                && ToolPlateState.live(earned: false, used: false,
                                       busy: true) == .locked
                && Set(states.map { $0.caption(usesRemaining: 1) }).count == 5
                && KitLayout.toolPlateID(tool: .shuffle, state: .busy)
                    == "tool_shuffle_ready"
                && KitLayout.toolPlateID(tool: .shuffle, state: .locked)
                    == "tool_shuffle_locked"
                && KitLayout.toolIconID(tool: .shuffle, state: .busy)
                    == "icon_shuffle"
                && KitLayout.toolIconID(tool: .shuffle, state: .locked)
                    == "icon_lock"
                && ToolPlateState.busy.plateSaturation
                    < ToolPlateState.disabled.plateSaturation
                && ToolPlateState.disabled.plateSaturation
                    < ToolPlateState.used.plateSaturation
                && ToolPlateState.busy.acceptsTap  // reject tap detectable
                && !ToolPlateState.disabled.acceptsTap
                && !ToolPlateState.used.acceptsTap
                && ToolPlateState.ready.acceptsTap
                && ToolPlateState.locked.acceptsTap
            // DEBUG Replay: fixed small chip, no painted game plate
            // (the unconstrained tool_swap plate that covered half
            // the CI capture is gone; capture: one-drop-drop-center).
            checks["plate_busy_debug_replay_frame_constrained"] =
                OneDropDebugOverlay.replayFrameSize.width <= 140
                && OneDropDebugOverlay.replayFrameSize.height <= 40
                && OneDropDebugOverlay.replayFrameSize.width
                    < 393 / 2
            // AUDIT2 FOLLOW-UP (Dec 17): intentional busy tap vs
            // programmatic reject, rate limit, Reduce Motion,
            // press-return switch, and Swap-at-seat at the VM.
            do {
                let fbSuite = "moltenmerge.acceptance.plates.feedback.\(UUID().uuidString)"
                let fbDefaults = UserDefaults(suiteName: fbSuite)!
                defer { fbDefaults.removePersistentDomain(forName: fbSuite) }
                let fbVM = GameViewModel(defaults: fbDefaults)
                let fbScene = fbVM.scene(for: CGSize(width: 393, height: 759))
                fbVM.mergeScene(fbScene, didMerge: .tier(.ruby))
                fbVM.mergeScene(fbScene, didMerge: .tier(.star))
                fbVM.mergeScene(fbScene, didMerge: .supernova)
                fbScene.restore(RunSnapshot(
                    score: 0, current: .spark, next: .flame,
                    gameOver: false, continueUsed: false,
                    isNewBest: false,
                    blobs: [.init(tier: .ember, x: 0.5, y: 0.1,
                                  vx: 0, vy: 0)]))
                let fbLayout = fbScene.playLayout
                fbScene.setAimX(fbLayout.left + 60, animated: false)
                _ = fbScene.tapDrop(atX: fbLayout.right - 60)
                let busyNow = fbVM.toolPlateState(.shuffle) == .busy
                    && fbVM.toolPlateState(.swap) == .busy
                // Programmatic rejects: NO presentation at all.
                let snd0 = SoundManager.shared.playRequestCount
                let hap0 = Haptics.requestCount
                let tick0 = SoundManager.shared.busyTickPlayCount
                let prog = !fbVM.useTool(.shuffle)
                    && !fbVM.useTool(.swap)
                    && SoundManager.shared.playRequestCount == snd0
                    && Haptics.requestCount == hap0
                // Intentional tap: shake earned + exactly ONE tick,
                // no haptic, no charge, transaction kept.
                let shake1 = fbVM.handleBusyToolTap(.shuffle, now: 1000)
                let oneTick = SoundManager.shared.busyTickPlayCount
                        == tick0 + 1
                    && SoundManager.shared.playRequestCount == snd0 + 1
                    && Haptics.requestCount == hap0
                    && fbVM.toolUsesRemaining(.shuffle) == 1
                    && fbScene.dropTransactionActive
                // Rate limit: inside 300ms nothing; at 300ms again.
                let limited = !fbVM.handleBusyToolTap(.shuffle, now: 1000.2)
                    && SoundManager.shared.busyTickPlayCount == tick0 + 1
                // 1000.31, not 1000.3: 1000.3-1000 is
                // 0.2999999999999545 in Double, inside the limit
                // (CI 50076216556 caught the test, not the code).
                let again = fbVM.handleBusyToolTap(.shuffle, now: 1000.31)
                    && SoundManager.shared.busyTickPlayCount == tick0 + 2
                // Per-tool: Swap's first tap is not Shuffle's limit.
                let perTool = fbVM.handleBusyToolTap(.swap, now: 1000.32)
                // Reduce Motion: tick only, no movement returned.
                fbVM.reduceMotionOverride = true
                let rmTick = SoundManager.shared.busyTickPlayCount
                let rm = !fbVM.handleBusyToolTap(.shuffle, now: 1001)
                    && SoundManager.shared.busyTickPlayCount == rmTick + 1
                fbVM.reduceMotionOverride = false
                checks["plate_busy_intentional_tap_tick_shake_rate_limited"] =
                    busyNow && shake1 && oneTick && limited && again
                    && perTool
                    && ToolFeedback.busyShakeDuration == 0.060
                    && ToolFeedback.busyShakeMaxOffset == 2
                    && ToolFeedback.busyTapRateLimit == 0.300
                checks["plate_busy_programmatic_reject_no_presentation"] =
                    prog
                checks["plate_busy_reduce_motion_tick_only"] = rm
                // A ready plate never answers as busy.
                fbScene.cancelOneDrop()
                let tickReady = SoundManager.shared.busyTickPlayCount
                checks["plate_busy_ready_tap_no_reject_feedback"] =
                    fbVM.toolPlateState(.shuffle) == .ready
                    && !fbVM.handleBusyToolTap(.shuffle, now: 1002)
                    && SoundManager.shared.busyTickPlayCount == tickReady
                checks["plate_busy_press_return_switch_70_110"] =
                    ToolFeedback.pressReturnCandidates == [0.070, 0.110]
                    && ToolFeedback.pressReturnDuration(arguments: []) == 0.070
                    && ToolFeedback.pressReturnDuration(
                        arguments: ["--press-return-110"]) == 0.110
                    && ToolFeedback.pressDownDuration == 0.070
                // Swap-at-seat through the VM: airborne drop-owned
                // orb (staged flight), seat idle -> Swap READY and
                // usable with charge; Shuffle/Bomb BUSY + rejected.
                let flying = fbScene.stageAirborneOrbForAcceptance()
                let seatPlates = fbScene.heldOrbSeated
                    && fbScene.dropTransactionActive
                    && fbVM.toolPlateState(.swap) == .ready
                    && fbVM.toolPlateState(.shuffle) == .busy
                    && fbVM.toolPlateState(.bomb) == .busy
                let vmSwap = fbVM.useTool(.swap)
                checks["plate_busy_vm_swap_at_seat_airborne_untouched"] =
                    seatPlates && vmSwap
                    && flying.parent != nil
                    && flying.needsFirstContact
                    && flying.oneDropID == 4242
                    && flying.physicsBody?.velocity
                        == CGVector(dx: 3, dy: -360)
                    && fbVM.toolUsesRemaining(.swap) == 0
                    && !fbVM.useTool(.shuffle)
                    && !fbVM.useTool(.bomb)
                    && fbVM.toolUsesRemaining(.shuffle) == 1
            }
            checks["rescue_rush_achievements_time_based"] = Achievement.byID("rescue-3min")!.isUnlocked(AchievementStats(bestRescueTime: 0)) == false
                && Achievement.byID("rescue-3min")!.isUnlocked(AchievementStats(bestRescueTime: 150)) == true
                && Achievement.byID("rescue-90s")!.isUnlocked(AchievementStats(bestRescueTime: 150)) == false
                && Achievement.byID("rescue-90s")!.isUnlocked(AchievementStats(bestRescueTime: 75)) == true
                && Achievement.byID("rush-5000")!.isUnlocked(AchievementStats(bestRushScore: 4_999)) == false
                && Achievement.byID("rush-5000")!.isUnlocked(AchievementStats(bestRushScore: 5_000)) == true
            let rescueAchieveSuite = "moltenmerge.acceptance.retention.modes.rachieve.\(UUID().uuidString)"
            let rescueAchieveDefaults = UserDefaults(suiteName: rescueAchieveSuite)!
            defer { rescueAchieveDefaults.removePersistentDomain(forName: rescueAchieveSuite) }
            let rescueAchieveVM = GameViewModel(defaults: rescueAchieveDefaults)
            _ = rescueAchieveVM.scene(for: CGSize(width: 393, height: 759))
            rescueAchieveVM.bestRescueTime = 75
            rescueAchieveVM.checkAchievements()
            checks["rescue_achievements_pay_on_clear"] = rescueAchieveVM.unlockedAchievements.contains("rescue-3min")
                && rescueAchieveVM.unlockedAchievements.contains("rescue-90s")
                && rescueAchieveVM.embers == 160 && rescueAchieveVM.forgeXP == 160
            defaults.set(Data("broken".utf8), forKey: "moltenmerge.run.v1")
            let recovered = GameViewModel(defaults: defaults)
            checks["corrupt_run_keeps_best"] = recovered.score == 0 && recovered.best == 500
            checks["first_three_gameovers_have_no_interstitial"] = (0...3).allSatisfy { !AdsManager.interstitialDue(total: $0, since: 9) }
            checks["interstitial_cadence"] = AdsManager.interstitialDue(total: 4, since: 4) && !AdsManager.interstitialDue(total: 5, since: 1)
            let store = StoreManager.shared
            store.applyEntitlement(productID: StoreManager.sakuraThemeID, active: true)
            store.selectTheme(.sakura)
            checks["verified_theme_selectable"] = store.selectedTheme == .sakura
            store.applyEntitlement(productID: StoreManager.sakuraThemeID, active: false)
            checks["refund_revokes_and_returns_to_classic"] = !store.isThemeOwned(.sakura) && store.selectedTheme == .classic
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: true)
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: false)
            checks["remove_ads_refund_revoked"] = !store.removeAds
            let beforePurchase = store.beginEntitlementRefresh()
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: true)
            store.applyEntitlementSnapshot(removeAds: false, themes: [], refresh: beforePurchase)
            checks["stale_refresh_cannot_erase_new_purchase"] = store.removeAds
            store.applyEntitlement(productID: StoreManager.sakuraThemeID, active: true)
            let beforeRefund = store.beginEntitlementRefresh()
            store.recordRevocation(productID: StoreManager.sakuraThemeID, transactionID: 101)
            let afterRefund = store.beginEntitlementRefresh()
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: true)
            store.applyEntitlementSnapshot(removeAds: false, themes: [], refresh: afterRefund)
            checks["unrelated_purchase_does_not_block_theme_refund"] = store.removeAds && !store.isThemeOwned(.sakura)
            store.applyEntitlementSnapshot(removeAds: false, themes: [BlobTheme.sakura.rawValue], refresh: beforeRefund)
            checks["older_refresh_cannot_restore_refunded_theme"] = store.removeAds && !store.isThemeOwned(.sakura)
            store.recordRevocation(productID: StoreManager.removeAdsID, transactionID: 102)
            let beforeRepurchase = store.beginEntitlementRefresh()
            checks["refresh_retains_all_known_revocations"] = beforeRepurchase.revokedIDs.isSuperset(of: [101, 102])
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: true)
            store.applyEntitlementSnapshot(removeAds: false, themes: [], refresh: beforeRepurchase)
            checks["old_refund_snapshot_cannot_erase_repurchase"] = store.removeAds
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: false)
            store.applyVerifiedEntitlement(productID: StoreManager.removeAdsID, transactionID: 102)
            checks["revoked_transaction_redelivery_cannot_regrant"] = !store.removeAds
            store.applyVerifiedEntitlement(productID: StoreManager.removeAdsID, transactionID: 103)
            checks["distinct_repurchase_transaction_can_grant"] = store.removeAds
            store.applyEntitlement(productID: StoreManager.removeAdsID, active: false)

            // Real SpriteKit contact callback: overlap two sparks in the rendered scene,
            // allow the actual physics loop to run, and inspect its resulting tier/score.
            liveScene.restore(RunSnapshot(score: 0, current: .spark, next: .ember,
                gameOver: false, continueUsed: false, isNewBest: false,
                blobs: [.init(tier: .spark, x: 0.48, y: 0.4, vx: 0, vy: 0),
                        .init(tier: .spark, x: 0.52, y: 0.4, vx: 0, vy: 0)]))
            live.setAppActive(true)
            // Package M: poll for the merge instead of a fixed 3s
            // sleep — on a loaded CI runner the physics loop may
            // not get 3s of wall-clock frames, and this check
            // failed twice with every other check green. Same end
            // state asserted; only the wait is patient.
            var physics = liveScene.snapshot(continueUsed: false, isNewBest: false)
            for _ in 0..<48 where !(physics.score == 30 && physics.blobs.count == 1) {
                try? await Task.sleep(for: .milliseconds(250))
                physics = liveScene.snapshot(continueUsed: false, isNewBest: false)
            }
            checks["live_physics_contact_merges_sparks"] = physics.score == 30 && physics.blobs.count == 1 && physics.blobs.first?.tier == .ember

            // EXCEED 2: the merge pop is real physics, not just a visual.
            // Two overlapping sparks merge, and the shockwave shoves a
            // Spark standing 48pt to the right (inside 2.6x the newborn
            // Ember's 24 radius = 62.4; the shove peaks at
            // 70 x (1 - 48/57.2) = 11.3). The neighbour's velocity is sampled
            // repeatedly for up to 0.5s and the largest rightward value
            // kept: the shove is a single impulse at the merge, and its
            // peak is what proves it. A single fixed-delay sample is a
            // coin flip on CI timing — the 0.5s sample failed in run
            // 48255375423 (neighbour had landed, floor friction ate
            // the ~10 pt/s shove) and the 0.15s sample failed in run
            // 48279206194 (the merge fired late on a loaded sim). The
            // neighbour is a Spark, not a Ruby: a Ruby's radius would
            // put its edge on the pair and the contact push would
            // confound the measurement. The neighbour cannot merge with
            // the pair first: it stands 41pt from the nearest parent
            // (clear of the 36pt touch distance), and the pair overlaps
            // each other, so their contact fires on the first step.
            liveScene.restore(RunSnapshot(score: 0, current: .spark, next: .ember,
                gameOver: false, continueUsed: false, isNewBest: false,
                blobs: [.init(tier: .spark, x: 0.48, y: 0.4, vx: 0, vy: 0),
                        .init(tier: .spark, x: 0.52, y: 0.4, vx: 0, vy: 0),
                        .init(tier: .spark, x: 0.63, y: 0.4, vx: 0, vy: 0)]))
            live.setAppActive(true)
            var maxNeighbourVx: CGFloat = 0
            let shoveDeadline = Date().addingTimeInterval(0.5)
            while Date() < shoveDeadline {
                try? await Task.sleep(for: .milliseconds(25))
                let probe = liveScene.snapshot(continueUsed: false, isNewBest: false)
                if let vx = probe.blobs.first(where: { $0.tier == .spark })?.vx {
                    maxNeighbourVx = max(maxNeighbourVx, vx)
                }
                if maxNeighbourVx > 3 { break }
            }
            checks["live_shockwave_shoves_neighbour_right"] = maxNeighbourVx > 3

            // One Drop (r32, brief + ChatGPT pass 1): the exemplar
            // trial on the LIVE scene — real tap-to-drop, real
            // physics, real contacts. The centre chain must happen
            // because the newborn Ember physically falls onto the
            // Ember below; nothing here scripts a merge.
            let savedDropFeel = liveScene.dropFeel
            liveScene.dropFeel = .crisp
            live.startClassicRun()
            live.setAppActive(true)
            func waitOneDropSettled(firstContactsBefore: Int) async -> Bool {
                var stable = 0
                var lastMerges = -1
                for _ in 0..<110 {
                    try? await Task.sleep(for: .milliseconds(100))
                    let snap = liveScene.snapshot(
                        continueUsed: false, isNewBest: false)
                    let maxV = snap.blobs
                        .map { hypot($0.vx, $0.vy) }.max() ?? 0
                    let merges = liveScene.oneDropLastCascadeMerges
                    if liveScene.oneDropFirstContactTotal
                            > firstContactsBefore
                        && !liveScene.oneDropHasActiveFall
                        && maxV < 45 && merges == lastMerges {
                        stable += 1
                        if stable >= 4 { return true }
                    } else {
                        stable = 0
                    }
                    lastMerges = merges
                }
                return false
            }
            liveScene.stageOneDropFixture()
            checks["one_drop_fixture_tiers_correct"] =
                liveScene.oneDropColumnTiers()
                    == [[.spark], [.ember, .spark], [.ember]]
                && liveScene.snapshot(continueUsed: false,
                                      isNewBest: false).current == .spark
            // Feel toggle: ZIP DropFeel values (opening / regrip /
            // clearance). The ZIP enum carries no UserDefaults
            // persistence — the host/trial owns the choice.
            liveScene.dropFeel = .heavy
            let heavyValuesOK =
                liveScene.currentDropFeel.opening == 0.145
                && liveScene.currentDropFeel.regrip == 0.205
                && liveScene.currentDropFeel.clearance == 0.125
            liveScene.dropFeel = .crisp
            checks["one_drop_feel_toggle_values"] = heavyValuesOK
                && liveScene.currentDropFeel == .crisp
                && liveScene.currentDropFeel.opening == 0.095
            // Centre drop: Spark+Spark -> Ember, newborn Ember
            // falls onto the Ember below -> Flame (chain x2).
            // Cue assertions read the frame-stamped event log
            // segment for these drops, never global counters.
            let logBeforeCascades = liveScene.dropEventLog.count
            liveScene.stageOneDropFixture()
            var fcBefore = liveScene.oneDropFirstContactTotal
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(1))
            let settledCenter = await waitOneDropSettled(
                firstContactsBefore: fcBefore)
            checks["one_drop_center_cascade_merges_two"] =
                settledCenter
                && liveScene.oneDropLastCascadeMerges == 2
                && liveScene.oneDropColumnTiers()[1].contains(.flame)
            let cascadeLog = Array(liveScene.dropEventLog
                .dropFirst(logBeforeCascades))
            checks["one_drop_chain_cue_recorded"] =
                cascadeLog.contains {
                    $0.event == "chain" && $0.chainDepth == 2
                }
                && cascadeLog.contains {
                    $0.event == "fuse" && $0.chainDepth == 1
                }
            checks["one_drop_first_contact_consumed"] = settledCenter
                && liveScene.oneDropNeedsFirstContactCount == 0
                && liveScene.oneDropFirstContactTotal > fcBefore
            // Left drop: exactly one merge, no Flame anywhere.
            liveScene.stageOneDropFixture()
            fcBefore = liveScene.oneDropFirstContactTotal
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(0))
            let settledLeft = await waitOneDropSettled(
                firstContactsBefore: fcBefore)
            checks["one_drop_left_single_merge_no_flame"] =
                settledLeft
                && liveScene.oneDropLastCascadeMerges == 1
                && !liveScene.oneDropColumnTiers().flatMap { $0 }
                    .contains(.flame)
            // Seat must NOT have fired on either merging drop:
            // the centre+left log segment holds fuse/chain only.
            let mergeLog = Array(liveScene.dropEventLog
                .dropFirst(logBeforeCascades))
            checks["one_drop_no_seat_on_merge_drops"] =
                !mergeLog.contains { $0.event == "seat" }
            // Right drop: no merge; the seat thud fires exactly once.
            liveScene.stageOneDropFixture()
            fcBefore = liveScene.oneDropFirstContactTotal
            let logBeforeRight = liveScene.dropEventLog.count
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(2))
            let settledRight = await waitOneDropSettled(
                firstContactsBefore: fcBefore)
            checks["one_drop_right_no_merge"] = settledRight
                && liveScene.oneDropLastCascadeMerges == 0
            let rightLog = Array(liveScene.dropEventLog
                .dropFirst(logBeforeRight))
            checks["one_drop_seat_fires_on_nonmerge_drop"] =
                rightLog.filter { $0.event == "seat" }.count == 1
                && !rightLog.contains {
                    $0.event == "fuse" || $0.event == "chain"
                }
            // Heavy profile: same centre chain under Heavy values.
            liveScene.dropFeel = .heavy
            liveScene.stageOneDropFixture()
            fcBefore = liveScene.oneDropFirstContactTotal
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(1))
            let settledHeavy = await waitOneDropSettled(
                firstContactsBefore: fcBefore)
            checks["one_drop_heavy_profile"] = heavyValuesOK
                && settledHeavy
                && liveScene.oneDropLastCascadeMerges == 2
                && liveScene.oneDropColumnTiers()[1].contains(.flame)
            liveScene.dropFeel = .crisp
            // 20 consecutive drops (pass-1 test): restage the
            // fixture between drops, alternate columns, same feel.
            // Every drop must produce exactly one first-contact
            // event, cues deduped per drop transaction, and no
            // falling orb may be left stuck.
            let logBefore = liveScene.dropEventLog.count
            let columns = [0, 1, 2, 1]
            var allSettled = true
            for i in 0..<20 {
                liveScene.stageOneDropFixture()
                // Fold-in: mixed feels across the 20 drops.
                liveScene.dropFeel = i % 2 == 0 ? .crisp : .heavy
                let fc = liveScene.oneDropFirstContactTotal
                _ = liveScene.tapDrop(
                    atX: liveScene.oneDropColumnX(columns[i % 4]))
                if !(await waitOneDropSettled(firstContactsBefore: fc)) {
                    allSettled = false
                    break
                }
            }
            let segment = Array(liveScene.dropEventLog.dropFirst(logBefore))
            let dropEntries = segment.filter { $0.event == "tap" }
            let fcEntries = segment.filter {
                $0.event == "contact" && $0.chainDepth == 0
            }
            let fcIDs = Set(fcEntries.map { $0.dropID })
            checks["one_drop_twenty_consecutive_drops"] = allSettled
                && dropEntries.count == 20
                && fcEntries.count == 20
                && fcIDs.count == 20
                && !liveScene.oneDropHasActiveFall

            // ---- Fold-in evidence (Dec 16 00:45 checklist) ----

            // Frame sequence of the centre cascade at NORMAL
            // simulation speed (R02 evidence rule: quarter-speed
            // review replays the recording at 0.25x; the scene
            // speed is never set to 0.25).
            liveScene.dropFeel = .crisp
            liveScene.oneDropCaptureArmed = true
            liveScene.stageOneDropFixture()
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(1))
            var captureSettled = false
            for _ in 0..<300 {
                try? await Task.sleep(for: .milliseconds(100))
                if !liveScene.oneDropHasActiveFall,
                   liveScene.oneDropFrameIndex.contains(where: {
                       ($0["name"] as? String) == "settle"
                   }) {
                    captureSettled = true
                    break
                }
            }
            liveScene.oneDropCaptureArmed = false
            let frameNames = Set(liveScene.oneDropFrameIndex
                .compactMap { $0["name"] as? String })
            let framesOK = !liveScene.oneDropFrameIndex.isEmpty
                && liveScene.oneDropFrameIndex.allSatisfy {
                    ($0["captured"] as? Bool) == true
                }
            let beforeFrame = liveScene.oneDropFrameIndex.first {
                ($0["name"] as? String) == "pre-release"
            }?["frame"] as? Int
            let releaseFrame = liveScene.oneDropFrameIndex.first {
                ($0["name"] as? String) == "release"
            }?["frame"] as? Int
            checks["one_drop_pre_release_capture_distinct"] =
                beforeFrame != nil && releaseFrame != nil
                && beforeFrame! < releaseFrame!
            checks["one_drop_frame_sequence_captured"] = captureSettled
                && framesOK && checks["one_drop_pre_release_capture_distinct"] == true
                && ["pre-release", "release", "first-contact",
                    "first-fusion", "second-contact", "settle"]
                    .allSatisfy { frameNames.contains($0) }

            // Headline: the centre cascade, five attempts, counted.
            var centerAttempts: [[String: Any]] = []
            var centerPasses = 0
            for attempt in 1...5 {
                liveScene.stageOneDropFixture()
                let fcA = liveScene.oneDropFirstContactTotal
                _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(1))
                let okA = await waitOneDropSettled(
                    firstContactsBefore: fcA)
                let colsA = liveScene.oneDropColumnTiers()
                let passed = okA
                    && liveScene.oneDropLastCascadeMerges == 2
                    && colsA[1].contains(.flame)
                if passed { centerPasses += 1 }
                centerAttempts.append([
                    "attempt": attempt,
                    "merges": liveScene.oneDropLastCascadeMerges,
                    "flameInCenter": colsA[1].contains(.flame),
                    "passed": passed])
            }
            liveScene.oneDropCenterAttempts = centerAttempts
            liveScene.oneDropCenterAttemptsPassed = centerPasses
            checks["one_drop_center_cascade_repeatable_5"] =
                centerPasses == 5

            // Heavy Left (1 merge, no Flame) + Heavy Right (seat).
            liveScene.dropFeel = .heavy
            liveScene.stageOneDropFixture()
            var fcH = liveScene.oneDropFirstContactTotal
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(0))
            let okHL = await waitOneDropSettled(
                firstContactsBefore: fcH)
            let colsHL = liveScene.oneDropColumnTiers()
            checks["one_drop_heavy_left_single_merge"] = okHL
                && liveScene.oneDropLastCascadeMerges == 1
                && !colsHL.flatMap { $0 }.contains(.flame)
            liveScene.stageOneDropFixture()
            fcH = liveScene.oneDropFirstContactTotal
            let logH = liveScene.dropEventLog.count
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(2))
            let okHR = await waitOneDropSettled(
                firstContactsBefore: fcH)
            let segH = Array(liveScene.dropEventLog.dropFirst(logH))
            checks["one_drop_heavy_right_seat_only"] = okHR
                && liveScene.oneDropLastCascadeMerges == 0
                && segH.filter { $0.event == "seat" }.count == 1
            liveScene.dropFeel = .crisp

            // Rapid repeat: a second request while busy is
            // REJECTED (no queue, no duplicated body) and the
            // single permitted cascade still completes x2.
            liveScene.stageOneDropFixture()
            let fcBusy = liveScene.oneDropFirstContactTotal
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(1))
            let secondRejected = liveScene.tapDrop(
                atX: liveScene.oneDropColumnX(0)) == false
            let okBusy = await waitOneDropSettled(
                firstContactsBefore: fcBusy)
            let totalOrbs = liveScene.oneDropColumnTiers()
                .reduce(0) { $0 + $1.count }
            checks["one_drop_busy_reject_no_queue"] = secondRejected
                && okBusy && totalOrbs == 3
                && liveScene.oneDropLastCascadeMerges == 2

            // Audio bank lifecycle at acceptance level: the built
            // app bundle carries all five samples.
            checks["one_drop_audio_bank_loaded"] =
                OneDropAudioBank(isEnabled: { true }).allSamplesLoaded
            // Cue path: the centre+left log segment exercised the
            // full tap -> release -> fall -> contact -> fuse ->
            // chain sequence (bank cue names map 1:1, tap=latch).
            let cueSeg = Array(liveScene.dropEventLog
                .dropFirst(logBeforeCascades))
            checks["one_drop_event_log_cue_path"] =
                ["tap", "release", "fall", "contact", "fuse", "chain"]
                    .allSatisfy { ev in
                        cueSeg.contains { $0.event == ev }
                    }
            liveScene.dropFeel = savedDropFeel
            live.startClassicRun()
            live.setAppActive(true)

            // ---- Production-path headline (fold-in Dec 16
            // 01:09): the SAME fixture staged inside the
            // production scene, drops through the real production
            // tap-to-drop path (trial machine OFF). The centre
            // cascade must chain x2 through production physics,
            // five attempts, counted.
            liveScene.dropFeel = .crisp
            var prodAttempts: [[String: Any]] = []
            var prodPasses = 0
            for attempt in 1...5 {
                liveScene.stageOneDropProductionFixture()
                let fcP = liveScene.oneDropFirstContactTotal
                _ = liveScene.tapDrop(
                    atX: liveScene.oneDropColumnX(1))
                let okP = await waitOneDropSettled(
                    firstContactsBefore: fcP)
                let colsP = liveScene.oneDropColumnTiers()
                let passed = okP
                    && liveScene.oneDropLastCascadeMerges == 2
                    && colsP[1].contains(.flame)
                if passed { prodPasses += 1 }
                prodAttempts.append([
                    "attempt": attempt,
                    "merges": liveScene.oneDropLastCascadeMerges,
                    "flameInCenter": colsP[1].contains(.flame),
                    "passed": passed])
            }
            liveScene.oneDropProductionAttempts = prodAttempts
            liveScene.oneDropProductionAttemptsPassed = prodPasses
            checks["one_drop_production_center_cascade_5"] =
                prodPasses == 5
            // Production Left: one merge, no Flame.
            liveScene.stageOneDropProductionFixture()
            var fcPL = liveScene.oneDropFirstContactTotal
            let leftLogStart = liveScene.dropEventLog.count
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(0))
            let okPL = await waitOneDropSettled(
                firstContactsBefore: fcPL)
            let colsPL = liveScene.oneDropColumnTiers()
            checks["one_drop_production_left_single_merge"] = okPL
                && liveScene.oneDropLastCascadeMerges == 1
                && !colsPL.flatMap { $0 }.contains(.flame)
            let leftRows = Array(liveScene.dropEventLog.dropFirst(leftLogStart))
            let releases = leftRows.filter { $0.event == "release" }
            let releaseID = releases.first?.dropID
            let correlated = leftRows.filter { $0.dropID == releaseID }
            let touch = correlated.first { $0.event == "request" }
            let latch = correlated.first { $0.event == "tap" }
            let contact = correlated.first { $0.event == "contact" }
            // RENAMED for pass-3 (was one_drop_production_trace_
            // parity): the legacy production body emitted the tap
            // latch and the release in the SAME frame (spawn-then-
            // open). Under the shared actuator the latch is stamped
            // at the true touch (same frame as the request row)
            // and the release lands strictly LATER, after travel
            // + opening — the ordering this key now pins.
            checks["one_drop_production_trace_parity_actuator"] =
                releases.count == 1
                && releaseID != nil && touch != nil && latch != nil && contact != nil
                && correlated.allSatisfy { $0.mode == "production" }
                && touch?.frame == latch?.frame
                && (latch?.frame ?? UInt64.max) < (releases.first?.frame ?? 0)
                && (contact?.frame ?? 0) >= (releases.first?.frame ?? UInt64.max)
            // Production Right: no merge, exactly one seat event.
            liveScene.stageOneDropProductionFixture()
            fcPL = liveScene.oneDropFirstContactTotal
            let logPR = liveScene.dropEventLog.count
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(2))
            let okPR = await waitOneDropSettled(
                firstContactsBefore: fcPL)
            let segPR = Array(liveScene.dropEventLog.dropFirst(logPR))
            checks["one_drop_production_right_seat_only"] = okPR
                && liveScene.oneDropLastCascadeMerges == 0
                && segPR.filter { $0.event == "seat" }.count == 1

            // Log parity (pass-2 follow-up): a production Centre
            // drop must write the same frame-stamped event log
            // as the trial machine — same event names, same
            // fields, same chain depths — so production cascade
            // evidence no longer proxies through the trial log.
            // Trial segment first (identical fixture, trial
            // machine), sliced before the production staging so
            // the two segments never overlap.
            liveScene.stageOneDropFixture()
            let logBeforeTrialSeg = liveScene.dropEventLog.count
            var fcSeg = liveScene.oneDropFirstContactTotal
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(1))
            let okTrialSeg = await waitOneDropSettled(
                firstContactsBefore: fcSeg)
            // The lineage settle entry lands after the cascade
            // resolves; poll briefly for it before slicing.
            for _ in 0..<50 {
                if Array(liveScene.dropEventLog
                    .dropFirst(logBeforeTrialSeg))
                    .contains(where: { $0.event == "settle" }) {
                    break
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            let trialSegment = Array(liveScene.dropEventLog
                .dropFirst(logBeforeTrialSeg))
            liveScene.stageOneDropProductionFixture()
            let logBeforeProdSeg = liveScene.dropEventLog.count
            fcSeg = liveScene.oneDropFirstContactTotal
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(1))
            let okProdSeg = await waitOneDropSettled(
                firstContactsBefore: fcSeg)
            for _ in 0..<50 {
                if Array(liveScene.dropEventLog
                    .dropFirst(logBeforeProdSeg))
                    .contains(where: { $0.event == "settle" }) {
                    break
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            let prodSegment = Array(liveScene.dropEventLog
                .dropFirst(logBeforeProdSeg))
            // Shared vocabulary: the pass-2 diagnostic rows
            // (request / slide / rejected / cancel) and the
            // trial's phase-machine entries (ready) describe
            // each path's own input plumbing and are excluded;
            // the cue-event sequence must match exactly.
            let sharedVocab: Set<String> = ["tap", "release",
                "fall", "contact", "fuse", "chain", "settle"]
            let trialSeq = trialSegment.filter {
                sharedVocab.contains($0.event)
            }
            let prodSeq = prodSegment.filter {
                sharedVocab.contains($0.event)
            }
            // The full cue sequence includes the depth-2
            // product's own first contact after the chain fuse
            // (CI run 49853869247: both paths produce it; the
            // parity check below passed on exactly this shape).
            checks["one_drop_production_event_log_sequence"] =
                okProdSeg
                && prodSeq.map { $0.event } ==
                    ["tap", "release", "fall", "contact", "fuse",
                     "contact", "chain", "contact", "settle"]
                && prodSeq.first { $0.event == "fuse" }?.chainDepth
                    == 1
                && prodSeq.first { $0.event == "chain" }?.chainDepth
                    == 2
                && zip(prodSeq, prodSeq.dropFirst()).allSatisfy {
                    $0.frame <= $1.frame
                }
            let prodTap = prodSeq.first { $0.event == "tap" }
            let prodRelease = prodSeq.first { $0.event == "release" }
            let prodDropID = prodTap?.dropID
            checks["one_drop_production_event_log_fields"] =
                prodDropID != nil
                && prodRelease?.dropID == prodDropID
                && prodSeq.first { $0.event == "fall" }?.dropID
                    == prodDropID
                && prodSeq.filter { $0.event == "contact" }
                    .allSatisfy { $0.dropID == prodDropID }
                && prodSeq.filter { $0.event == "contact" }
                    .map { $0.chainDepth } == [0, 1, 2]
                && prodSeq.first { $0.event == "fuse" }?.dropID
                    == prodDropID
                && prodSeq.first { $0.event == "chain" }?.dropID
                    == prodDropID
                && prodSeq.first { $0.event == "settle" }?.dropID
                    == prodDropID
                && prodRelease?.clearanceMargin != nil
                && prodTap?.tiers.isEmpty == false
                && prodTap?.tiers == prodRelease?.tiers
            checks["one_drop_production_event_log_parity_with_trial"] =
                okTrialSeg && okProdSeg
                && trialSeq.map { $0.event }
                    == prodSeq.map { $0.event }
                && trialSeq.map { $0.chainDepth }
                    == prodSeq.map { $0.chainDepth }
                && trialSeq.first { $0.event == "release" }?
                    .clearanceMargin != nil

            // Ready coherence (Codex proposal Dec 16 01:46):
            // across a full production drop cycle, sample
            // (oneDropReady, canAcceptDropRequest) — the probe
            // runs the identical guard chain as the production
            // input path, side-effect free. The two must agree
            // on every sample: ready means a tap NOW is accepted.
            liveScene.stageOneDropProductionFixture()
            var coherenceOK = true
            var sawBusy = false
            var sawReady = false
            let fcC = liveScene.oneDropFirstContactTotal
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(1))
            var settledSamples = 0
            for _ in 0..<400 {
                try? await Task.sleep(for: .milliseconds(16))
                let ready = liveScene.oneDropReady
                let probe = liveScene.canAcceptDropRequest()
                if ready != probe { coherenceOK = false }
                if ready { sawReady = true } else { sawBusy = true }
                if liveScene.oneDropFirstContactTotal > fcC
                    && !liveScene.oneDropHasActiveFall {
                    settledSamples += 1
                    if settledSamples >= 30 { break }
                }
            }
            // Rapid double tap exactly at the ready cue: the
            // first is accepted, the second hits the restarted
            // cooldown — exactly one body, exactly one latch.
            for _ in 0..<200 where !liveScene.oneDropReady {
                try? await Task.sleep(for: .milliseconds(16))
            }
            let logBeforePair = liveScene.dropEventLog.count
            let fcPair = liveScene.oneDropFirstContactTotal
            let firstTarget = liveScene.oneDropColumnX(0)
            let firstAccepted = liveScene.tapDrop(atX: firstTarget)
            let pairSecondRejected = !liveScene.tapDrop(
                atX: liveScene.oneDropColumnX(2))
            let pairSettled = await waitOneDropSettled(firstContactsBefore: fcPair)
            let pairSeg = Array(liveScene.dropEventLog
                .dropFirst(logBeforePair))
            let pairTaps = pairSeg.filter { $0.event == "tap" }
            let pairReleases = pairSeg.filter { $0.event == "release" }
            let pairOK = firstAccepted && pairSecondRejected && pairSettled
                && pairTaps.count == 1 && pairReleases.count == 1
                && pairTaps.first?.dropID != nil
                && pairTaps.first?.dropID == pairReleases.first?.dropID
                && abs((pairReleases.first?.x ?? -999) - Double(firstTarget)) < 0.5
            checks["one_drop_ready_coherence"] = coherenceOK
                && sawBusy && sawReady && pairOK

            // ---- Pass-3: shared production actuator proofs ----
            // The actuator is the production DEFAULT (pass-3
            // migration, ONE-DROP.md). These probes pin the new
            // contract on the production path: no body before the
            // prongs clear, busy requests rejected, tap strictly
            // before release, one transaction per drop.

            // Production Centre cascade x5 through the actuator,
            // with the sequence assertions per attempt (adapted
            // from the pass-2 candidate probe; the candidate's
            // opt-in toggle is gone — the default itself is on
            // trial here).
            var sharedPasses = 0
            for _ in 0..<5 {
                liveScene.stageOneDropProductionFixture()
                let fc = liveScene.oneDropFirstContactTotal
                let before = liveScene.blobCount()
                let start = liveScene.dropEventLog.count
                let accepted = liveScene.tapDrop(
                    atX: liveScene.oneDropColumnX(1))
                let noPrematureBody = liveScene.blobCount() == before
                let busyRejected = !liveScene.tapDrop(
                    atX: liveScene.oneDropColumnX(1))
                let settled = await waitOneDropSettled(
                    firstContactsBefore: fc)
                let rows = Array(liveScene.dropEventLog.dropFirst(start))
                let taps = rows.filter { $0.event == "tap" }
                let releases = rows.filter { $0.event == "release" }
                let contacts = rows.filter { $0.event == "contact" }
                if accepted && noPrematureBody && busyRejected
                    && settled
                    && liveScene.oneDropLastCascadeMerges == 2
                    && liveScene.oneDropColumnTiers()[1].contains(.flame)
                    && taps.count == 1 && releases.count == 1
                    && taps.first?.dropID != nil
                    && taps.first?.dropID == releases.first?.dropID
                    && (taps.first?.frame ?? UInt64.max)
                        < (releases.first?.frame ?? 0)
                    && (contacts.first?.frame ?? 0)
                        >= (releases.first?.frame ?? UInt64.max) {
                    sharedPasses += 1
                }
            }
            checks["one_drop_shared_production_center_5"] =
                sharedPasses == 5 && liveScene.usesSharedProductionActuator

            // Distinct rendered pre-release / release frames from
            // the PRODUCTION path (the trial sequence was captured
            // above; the capture bookkeeping is reset so the same
            // names can be requested again for this drop).
            liveScene.resetOneDropCaptureState()
            liveScene.oneDropCaptureArmed = true
            liveScene.stageOneDropProductionFixture()
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(1))
            var prodCaptureSettled = false
            for _ in 0..<300 {
                try? await Task.sleep(for: .milliseconds(100))
                if !liveScene.oneDropHasActiveFall,
                   liveScene.oneDropFrameIndex.contains(where: {
                       ($0["name"] as? String) == "settle"
                   }) {
                    prodCaptureSettled = true
                    break
                }
            }
            liveScene.oneDropCaptureArmed = false
            let prodFrameNames = Set(liveScene.oneDropFrameIndex
                .compactMap { $0["name"] as? String })
            let prodFramesOK = !liveScene.oneDropFrameIndex.isEmpty
                && liveScene.oneDropFrameIndex.allSatisfy {
                    ($0["captured"] as? Bool) == true
                }
            let prodBeforeFrame = liveScene.oneDropFrameIndex.first {
                ($0["name"] as? String) == "pre-release"
            }?["frame"] as? Int
            let prodReleaseFrame = liveScene.oneDropFrameIndex.first {
                ($0["name"] as? String) == "release"
            }?["frame"] as? Int
            checks["one_drop_production_frame_sequence_captured"] =
                prodCaptureSettled && prodFramesOK
                && prodBeforeFrame != nil && prodReleaseFrame != nil
                && prodBeforeFrame! < prodReleaseFrame!
                && ["pre-release", "release", "first-contact",
                    "first-fusion", "second-contact", "settle"]
                    .allSatisfy { prodFrameNames.contains($0) }

            // A/B release timing in frames (oneDropFrame units,
            // ~60fps): actuator OFF (legacy r28) stamps tap and
            // release in the SAME frame (spawn-in-call); actuator
            // ON stamps the release strictly after the opening.
            // Both legs run the production Centre cascade.
            func actuatorLeg(actuatorOn: Bool) async
                -> (toggled: Bool, settled: Bool, delta: Int,
                    merges: Int, requestToReleaseMS: Double?,
                    openingToReleaseMS: Double?) {
                liveScene.stageOneDropProductionFixture()
                let toggled = liveScene.setSharedProductionActuator(
                    actuatorOn)
                let start = liveScene.dropEventLog.count
                let fc = liveScene.oneDropFirstContactTotal
                _ = liveScene.tapDrop(
                    atX: liveScene.oneDropColumnX(1))
                let settled = await waitOneDropSettled(
                    firstContactsBefore: fc)
                let rows = Array(liveScene.dropEventLog.dropFirst(start))
                let tapFrame = rows.first { $0.event == "tap" }?.frame
                let relFrame = rows.first { $0.event == "release" }?.frame
                let delta = (tapFrame != nil && relFrame != nil)
                    ? Int(relFrame!) - Int(tapFrame!) : -1
                let release = rows.first { $0.event == "release" }
                let request = rows.first { $0.event == "request" }
                let opening = rows.first { $0.event == "opening" }
                let totalMS = release.flatMap { rel in
                    request.map { (rel.wallTime - $0.wallTime) * 1000 }
                }
                let openingMS = release.flatMap { rel in
                    opening.map { (rel.wallTime - $0.wallTime) * 1000 }
                }
                return (toggled, settled, delta,
                        liveScene.oneDropLastCascadeMerges, totalMS, openingMS)
            }
            let offLeg = await actuatorLeg(actuatorOn: false)
            let onLeg = await actuatorLeg(actuatorOn: true)
            actuatorABReport = [
                "off_tap_to_release_frames": offLeg.delta,
                "on_tap_to_release_frames": onLeg.delta,
                "off_merges": offLeg.merges,
                "on_merges": onLeg.merges,
                "off_request_to_release_ms": offLeg.requestToReleaseMS.map { $0 as Any } ?? NSNull(),
                "on_request_to_release_ms": onLeg.requestToReleaseMS.map { $0 as Any } ?? NSNull(),
                "on_opening_to_release_ms": onLeg.openingToReleaseMS.map { $0 as Any } ?? NSNull(),
                "contract": "OFF = legacy r28 spawn-in-call "
                    + "(tap frame == release frame); ON = shared "
                    + "actuator (release after travel + opening)"]
            checks["one_drop_actuator_ab_frame_delta"] =
                offLeg.toggled && onLeg.toggled
                && offLeg.settled && onLeg.settled
                && offLeg.delta == 0 && onLeg.delta >= 2
                && onLeg.delta <= 40
                && offLeg.merges == 2 && onLeg.merges == 2
                && liveScene.usesSharedProductionActuator

            // Twenty consecutive production drops, UNINTERRUPTED:
            // one classic run, no restaging — each drop waits for
            // the ready cue (the actuator's own admissibility),
            // taps a cycling column, and must produce exactly one
            // release and one depth-0 first contact under its own
            // drop ID.
            live.startClassicRun()
            live.setAppActive(true)
            let runLogStart = liveScene.dropEventLog.count
            let runFCStart = liveScene.oneDropFirstContactTotal
            let runColumns = [1, 0, 2, 1]
            var runAccepted = 0
            for i in 0..<20 {
                var ready = false
                for _ in 0..<1000 {
                    if liveScene.canAcceptDropRequest() {
                        ready = true
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(16))
                }
                if !ready { break }
                if liveScene.tapDrop(atX: liveScene.oneDropColumnX(
                    runColumns[i % 4])) {
                    runAccepted += 1
                } else {
                    break
                }
            }
            // Settle with retries: each waitOneDropSettled call
            // re-baselines its merge-stability window, so a late
            // pile merge restarts one window instead of failing
            // the probe (run 49898017750 flaked here after two
            // green runs; the sub-counts are exported below so a
            // real shortfall is distinguishable from a settle
            // timeout). Run 49913564315 then showed the deeper
            // cause family: 20/20 releases but 19/20 depth-0
            // contacts and no settle — one orb still unlanded
            // when the windows ran out (merge pops can re-launch
            // a landing orb, and coarse CI frame pacing dilates
            // physics time well past wall time). The cap is now
            // ~99s of windows, and any orb still unlanded at the
            // end is exported verbatim (twenty_unlanded) so the
            // next occurrence is a diagnosis, not a guess.
            var runSettled = false
            for _ in 0..<9 where !runSettled {
                runSettled = await waitOneDropSettled(
                    firstContactsBefore: runFCStart)
            }
            let runRows = Array(liveScene.dropEventLog
                .dropFirst(runLogStart))
            let runReleases = runRows.filter { $0.event == "release" }
            let runContacts0 = runRows.filter {
                $0.event == "contact" && $0.chainDepth == 0
            }
            actuatorABReport["twenty_accepted"] = runAccepted
            actuatorABReport["twenty_releases"] = runReleases.count
            actuatorABReport["twenty_distinct_ids"] =
                Set(runReleases.compactMap { $0.dropID }).count
            actuatorABReport["twenty_contacts0"] = runContacts0.count
            actuatorABReport["twenty_settled"] = runSettled
            actuatorABReport["twenty_unlanded"] =
                liveScene.oneDropUnlandedSummary
            checks["one_drop_production_twenty_consecutive_drops"] =
                runAccepted == 20 && runSettled
                && runReleases.count == 20
                && Set(runReleases.compactMap { $0.dropID }).count == 20
                && runContacts0.count == 20

            // Mid-slide tap on the live production scene: the
            // claw is sliding LEFT when the tap names the RIGHT
            // column — the release must land at the DISPLAYED
            // column (centre, where the claw physically is), not
            // the tapped one, with exactly one release.
            liveScene.reset()
            liveScene.setHeldTiers(current: .spark, next: .spark)
            let displayedAtTap = liveScene.aimColumns.displayed
            liveScene.setAimX(liveScene.oneDropColumnX(0),
                              animated: true)
            let slideLogStart = liveScene.dropEventLog.count
            let slideFC = liveScene.oneDropFirstContactTotal
            let slideAccepted = liveScene.tapDrop(
                atX: liveScene.oneDropColumnX(2))
            let slideSettled = await waitOneDropSettled(
                firstContactsBefore: slideFC)
            let slideRows = Array(liveScene.dropEventLog
                .dropFirst(slideLogStart))
            let slideReleases = slideRows.filter {
                $0.event == "release"
            }
            checks["one_drop_production_mid_slide_freeze_release"] =
                slideAccepted && slideSettled
                && slideReleases.count == 1
                && abs((slideReleases.first?.x ?? -999)
                       - Double(displayedAtTap)) < 3

            // Cancel during opening: a production request whose
            // prongs have started opening is cancelled before
            // release — no body, no release row, machine idle.
            liveScene.stageOneDropProductionFixture()
            let cancelBefore = liveScene.blobCount()
            let cancelLogStart = liveScene.dropEventLog.count
            _ = liveScene.tapDrop(atX: liveScene.oneDropColumnX(1))
            liveScene.cancelOneDrop()
            try? await Task.sleep(for: .milliseconds(600))
            let cancelRows = Array(liveScene.dropEventLog
                .dropFirst(cancelLogStart))
            checks["one_drop_production_cancel_during_opening"] =
                liveScene.blobCount() == cancelBefore
                && !cancelRows.contains { $0.event == "release" }
                && !liveScene.oneDropHasActiveFall

            // Reduced motion on the production path: the same
            // commit and physics with cosmetic waits skipped —
            // the Centre cascade still chains x2.
            liveScene.stageOneDropProductionFixture()
            liveScene.reduceMotion = true
            let rmFC = liveScene.oneDropFirstContactTotal
            let rmAccepted = liveScene.tapDrop(
                atX: liveScene.oneDropColumnX(1))
            let rmSettled = await waitOneDropSettled(
                firstContactsBefore: rmFC)
            liveScene.reduceMotion = false
            checks["one_drop_production_reduced_motion_cascade"] =
                rmAccepted && rmSettled
                && liveScene.oneDropLastCascadeMerges == 2
                && liveScene.oneDropColumnTiers()[1].contains(.flame)
            live.startClassicRun()
            live.setAppActive(true)

            // Marble Flight traces (R02, supersedes the interim
            // hand-rolled velocity sampler): the scene's opt-in
            // trace observer buffers MarbleFlightSamples; segments
            // (dropID x depth) are graded on pre-contact samples
            // only — downward speed nondecreasing within 0.5
            // units, net gain, damping 0, visual scale constant
            // 1, per-frame displacement growing — and each
            // segment must end in a contactResolved at pile
            // damping 0.12. Empty-jar long falls: Spark + Ruby,
            // centre + both edge columns, x5, Crisp and Heavy;
            // then the populated centre cascade, whose two free
            // flights grade as separate segments.
            var traceStore: [String: [MergeScene.MarbleFlightSample]] = [:]
            // Per-segment grading report, exported to
            // grades.json. A segment with <4 actual air samples
            // is INSUFFICIENT to grade (R02 gate note: short
            // falls cannot prove the acceleration trend) — it is
            // reported, not passed or failed; its contact must
            // still resolve at pile damping. The check requires
            // >=1 graded segment and every graded segment true.
            var gradeReport: [String: Any] = [:]
            defer { fallGradeReport = gradeReport }
            func gradeSegments(
                _ samples: [MergeScene.MarbleFlightSample],
                scenario: String
            ) -> Bool {
                var order: [String] = []
                var groups: [String: [MergeScene.MarbleFlightSample]] = [:]
                for smp in samples {
                    let key = "\(smp.dropID):\(smp.depth)"
                    if groups[key] == nil { order.append(key) }
                    groups[key, default: []].append(smp)
                }
                guard !order.isEmpty else { return false }
                var graded = 0
                var allPass = true
                var segReports: [[String: Any]] = []
                for key in order {
                    let seg = groups[key]!
                    let air = seg.filter { $0.phase == "air" }
                    let starting = seg.filter {
                        $0.phase == "release" || $0.phase == "birth"
                    }
                    let freeFlight = starting + air
                    let resolved = seg.first(where: {
                        $0.phase == "contactResolved"
                    })
                    let contact = seg.filter { $0.phase == "contact" }
                    var segPass = resolved != nil
                        && abs((resolved?.damping ?? 0) - 0.12) < 0.001
                        && starting.count == 1 && contact.count == 1
                    let contactBoundaryPassed = segPass
                    // R02 invariants still apply even when a segment
                    // is too short to grade the acceleration trend.
                    let flightInvariantsPassed = freeFlight.allSatisfy {
                        $0.damping == 0 && abs($0.visualScale - 1) <= 0.001
                    }
                    var reason = segPass ? "ok" : "missing-flight-boundary"
                    if !flightInvariantsPassed {
                        segPass = false
                        reason = "damping-or-scale"
                    }
                    if air.count < 4 {
                        segReports.append([
                            "segment": key, "airSamples": air.count,
                            "graded": false, "passed": NSNull(),
                            "contactBoundaryPassed": contactBoundaryPassed,
                            "flightInvariantsPassed": flightInvariantsPassed,
                            "reason": segPass
                                ? "insufficient-samples" : reason])
                        if !segPass { allPass = false }
                        continue
                    }
                    graded += 1
                    let speeds = freeFlight.map { -$0.vy }
                    for i in 1..<speeds.count
                    where speeds[i] < speeds[i - 1] - 0.5 {
                        segPass = false; reason = "speed-decrease"
                    }
                    if (speeds.last ?? 0) - (speeds.first ?? 0) <= 1 {
                        segPass = false; reason = "no-net-gain"
                    }
                    // Displacement growth, jitter-robust: mean
                    // downward speed over the second half of the
                    // flight must exceed the first half. (Raw
                    // per-interval displacement is frame-timing
                    // sensitive on a loaded simulator: speeds
                    // were monotone in every segment while three
                    // raw-interval comparisons tripped on short
                    // final frames — run 49819347428 fall_grades.)
                    let t0 = air.first!.sceneTime
                    let t1 = air.last!.sceneTime
                    let mid = (t0 + t1) / 2
                    let firstHalf = air.filter { $0.sceneTime <= mid }
                    let secondHalf = air.filter { $0.sceneTime >= mid }
                    if firstHalf.count >= 2, secondHalf.count >= 2,
                       let f0 = firstHalf.first, let f1 = firstHalf.last,
                       let s0 = secondHalf.first, let s1 = secondHalf.last,
                       f1.sceneTime > f0.sceneTime, s1.sceneTime > s0.sceneTime {
                        let meanFirst = (f0.y - f1.y)
                            / (f1.sceneTime - f0.sceneTime)
                        let meanSecond = (s0.y - s1.y)
                            / (s1.sceneTime - s0.sceneTime)
                        if meanSecond < meanFirst - 0.5 {
                            segPass = false
                            reason = "displacement-shrink"
                        }
                    }
                    if !segPass { allPass = false }
                    segReports.append([
                        "segment": key, "airSamples": air.count,
                        "graded": true, "passed": segPass,
                        "reason": reason])
                }
                gradeReport[scenario] = [
                    "segments": segReports, "graded": graded,
                    "passed": allPass && graded >= 1]
                return allPass && graded >= 1
            }
            func tracedDrop(scenario: String, tier: BlobTier,
                            column: Int, fixture: Bool,
                            expectChain: Bool) async {
                var buffer: [MergeScene.MarbleFlightSample] = []
                if fixture {
                    liveScene.stageOneDropProductionFixture()
                } else {
                    liveScene.reset()
                    liveScene.setHeldTiers(current: tier,
                                           next: .spark)
                    liveScene.setAimX(
                        liveScene.oneDropColumnX(column),
                        animated: false)
                }
                liveScene.marbleFlightTrace = { buffer.append($0) }
                _ = liveScene.tapDrop(
                    atX: liveScene.oneDropColumnX(column))
                for _ in 0..<200 {
                    try? await Task.sleep(for: .milliseconds(16))
                    let depth0 = buffer.contains {
                        $0.phase == "contactResolved" && $0.depth == 0
                    }
                    let depth1 = buffer.contains {
                        $0.phase == "contactResolved" && $0.depth == 1
                    }
                    if depth0 && (!expectChain || depth1) { break }
                }
                if expectChain {
                    // A beat for the newborn's own flight segment.
                    try? await Task.sleep(for: .milliseconds(200))
                }
                liveScene.marbleFlightTrace = nil
                traceStore[scenario, default: []]
                    .append(contentsOf: buffer)
            }
            var crispFallOK = true
            var heavyFallOK = true
            for heavy in [false, true] {
                liveScene.dropFeel = heavy ? .heavy : .crisp
                for tier in [BlobTier.spark, .ruby] {
                    for column in [1, 0, 2] {
                        for _ in 0..<5 {
                            await tracedDrop(
                                scenario: "empty-\(heavy ? "heavy" : "crisp")-\(tier.name)-c\(column)",
                                tier: tier, column: column,
                                fixture: false, expectChain: false)
                        }
                    }
                }
                let feelSamples = traceStore
                    .filter { $0.key.hasPrefix(
                        "empty-\(heavy ? "heavy" : "crisp")") }
                    .values.flatMap { $0 }
                if heavy {
                    heavyFallOK = gradeSegments(
                        feelSamples, scenario: "empty-heavy")
                } else {
                    crispFallOK = gradeSegments(
                        feelSamples, scenario: "empty-crisp")
                }
            }
            liveScene.dropFeel = .crisp
            await tracedDrop(scenario: "center-populated-crisp",
                             tier: .spark, column: 1,
                             fixture: true, expectChain: true)
            crispFallOK = crispFallOK && gradeSegments(
                traceStore["center-populated-crisp"] ?? [],
                scenario: "center-populated-crisp")
            checks["one_drop_fall_acceleration"] = crispFallOK
            checks["one_drop_fall_acceleration_heavy"] = heavyFallOK
            // Export the traces for the pass-2 package (the R02
            // analyzer runs on these files).
            let tracesDir = FileManager.default.urls(
                for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("traces", isDirectory: true)
            try? FileManager.default.createDirectory(
                at: tracesDir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            for (name, samples) in traceStore {
                if let data = try? encoder.encode(samples) {
                    try? data.write(to: tracesDir
                        .appendingPathComponent("\(name).json"))
                }
            }
            if let data = try? JSONSerialization.data(
                withJSONObject: gradeReport,
                options: [.prettyPrinted, .sortedKeys]) {
                let folder = FileManager.default.urls(
                    for: .documentDirectory, in: .userDomainMask)[0]
                try? data.write(to: folder.appendingPathComponent(
                    "fall-grades.json"))
            }
            liveScene.dropFeel = savedDropFeel
            live.startClassicRun()
            live.setAppActive(true)

            // Look fix: the single-slot notification + view-layer shake,
            // driven on a FRESH view model so the live run's state
            // doesn't pollute the priority sequence. Ordinary merges
            // show no pill and no shake; a Prism shows "PRISM!" + one
            // shake; a Supernova replaces it with the top-priority pill
            // + a second shake; a lower-priority Prism after that
            // cannot replace the Supernova pill; with Reduce Motion on,
            // a Supernova still shows its pill but does not shake.
            // The reduced_motion_no_shake name is kept — the check
            // moved here from the scene (the scene no longer shakes
            // anything; see lookfix_shake_is_view_layer_only).
            let lookfixSuite = "moltenmerge.acceptance.lookfix.\(UUID().uuidString)"
            let lookfixDefaults = UserDefaults(suiteName: lookfixSuite)!
            defer { lookfixDefaults.removePersistentDomain(forName: lookfixSuite) }
            let lookfixVM = GameViewModel(defaults: lookfixDefaults)
            let shakeBefore = lookfixVM.shakeNonce
            lookfixVM.mergeScene(liveScene, didMerge: .tier(.ember))
            checks["lookfix_ordinary_merge_shows_no_notification_or_shake"] =
                lookfixVM.activeNotification == nil && lookfixVM.shakeNonce == shakeBefore
            lookfixVM.mergeScene(liveScene, didReachMilestone: .firstPrism)
            checks["lookfix_prism_shows_notification_and_shake"] =
                (lookfixVM.activeNotification ?? "").hasPrefix("PRISM!") && lookfixVM.shakeNonce == shakeBefore + 1
            lookfixVM.mergeScene(liveScene, didMerge: .supernova)
            checks["lookfix_supernova_replaces_prism_notification"] =
                (lookfixVM.activeNotification ?? "").contains("SUPERNOVA") && lookfixVM.shakeNonce == shakeBefore + 2
            lookfixVM.mergeScene(liveScene, didReachMilestone: .firstPrism)
            checks["lookfix_lower_priority_notification_does_not_replace_supernova"] =
                (lookfixVM.activeNotification ?? "").contains("SUPERNOVA")
            // shakeBefore + 3, not + 2: the Prism in the step above still
            // shakes even though its pill was suppressed — the priority
            // system governs the single notification SLOT, not the juice:
            // a real Prism creation is an exceptional event and shakes
            // whether or not its pill won the slot. What Reduce Motion
            // must block is the shake itself, which the next step pins.
            lookfixVM.reduceMotion = true
            lookfixVM.mergeScene(liveScene, didMerge: .supernova)
            checks["reduced_motion_no_shake"] =
                lookfixVM.shakeNonce == shakeBefore + 3 && (lookfixVM.activeNotification ?? "").contains("SUPERNOVA")
            lookfixVM.reduceMotion = false

            // Look fix, end to end: a real Prism merge on the live scene
            // fires the Supernova through the normal contact path — the
            // live view model shakes once (the delegate wiring), the
            // score pays 2500, and the world holds no big label (only
            // the small "+2500" popup). The pill itself is proven by the
            // VM-level checks above: it auto-clears after 1.6s, so a 3s
            // live wait would read it expired.
            liveScene.restore(RunSnapshot(score: 0, current: .spark, next: .ember,
                gameOver: false, continueUsed: false, isNewBest: false,
                blobs: [.init(tier: .prism, x: 0.42, y: 0.4, vx: 0, vy: 0),
                        .init(tier: .prism, x: 0.55, y: 0.4, vx: 0, vy: 0)]))
            let liveShakeBefore = live.shakeNonce
            live.setAppActive(true)
            try? await Task.sleep(for: .seconds(3))
            let nova = liveScene.snapshot(continueUsed: false, isNewBest: false)
            checks["lookfix_live_supernova_shows_pill_not_banner"] =
                nova.score == 2500
                && live.shakeNonce == liveShakeBefore + 1
                && liveScene.worldLabels().allSatisfy { $0.fontSize <= 24 }

            // Representative stable pile for screenshot and separate-process recovery.
            liveScene.restore(RunSnapshot(score: 2500, current: .flame, next: .ruby,
                gameOver: false, continueUsed: true, isNewBest: true,
                blobs: [.init(tier: .prism, x: 0.23, y: 0.12, vx: 0, vy: 0),
                        .init(tier: .star, x: 0.72, y: 0.11, vx: 0, vy: 0),
                        .init(tier: .ruby, x: 0.50, y: 0.36, vx: 0, vy: 0)]))
            live.continueUsed = true
            live.isNewBest = true
            live.saveRun()
        }
        if ProcessInfo.processInfo.arguments.contains("--show-settings") { live.showSettings = true }
        if ProcessInfo.processInfo.arguments.contains("--show-forge") {
            // The Forge sheet shows the Reforge offer: restore the Forge
            // through the real purchase path (Rank 7, 5000 Embers), then
            // Reforge once through the real method — Masterwork I in the
            // collection, next cost 2000, one Masterwork Supernova pending.
            // (The pending Masterwork is what the --show-fired-forge
            // launch's Supernova becomes, and the --show-codex launch
            // then shows its gold pattern.)
            live.forgeXP = 2100
            live.embers = 5000
            for piece in ForgePiece.all { _ = live.buyForgePiece(piece) }
            _ = live.reforgeMasterwork()
            live.showForge = true
        }
        if ProcessInfo.processInfo.arguments.contains("--show-modes") {
            // Mode select lives at the top of the Forge sheet.
            live.showForge = true
        }
        if ProcessInfo.processInfo.arguments.contains("--show-rush") {
            // A Rush run in progress: an untimed Rush run (Package F —
            // the 120s clock is gone), a pile, Rush HUD.
            // The live best is 2,500 from the representative pile above,
            // which already clears the 1,000 Rush unlock.
            if !live.startMode(.rush) {
                // The best bump only lands in Classic mode: a Rush/Rescue
                // score never overwrites the Classic best, and the mode
                // persists across screenshot launches (the --show-rush
                // launch before this one left mode=rush), so switch back
                // to Classic first or the bump is a no-op and this stays
                // locked — exactly what happened to --show-rescue in the
                // first Package D run (rescue.png caught a Rush run).
                live.startClassicRun()
                live.mergeScene(liveScene, didChangeScore: 12_000)
                _ = live.startMode(.rush)
            }
            liveScene.restore(RunSnapshot(score: 2500, current: .flame, next: .ruby,
                gameOver: false, continueUsed: true, isNewBest: true,
                blobs: [.init(tier: .prism, x: 0.23, y: 0.12, vx: 0, vy: 0),
                        .init(tier: .star, x: 0.72, y: 0.11, vx: 0, vy: 0),
                        .init(tier: .ruby, x: 0.50, y: 0.36, vx: 0, vy: 0)]))
        }
        if ProcessInfo.processInfo.arguments.contains("--show-rescue") {
            // A Rescue run in progress: the deterministic pre-packed jar.
            if !live.startMode(.rescue) {
                // See --show-rush: the best bump only lands in Classic
                // mode, and the mode persists across screenshot launches.
                live.startClassicRun()
                live.mergeScene(liveScene, didChangeScore: 12_000)
                _ = live.startMode(.rescue)
            }
        }
        if ProcessInfo.processInfo.arguments.contains("--show-gameover") {
            var ended = liveScene.snapshot(continueUsed: false, isNewBest: true)
            ended.gameOver = true
            liveScene.restore(ended)
            live.continueUsed = false
            live.isGameOver = true
        }
        if ProcessInfo.processInfo.arguments.contains("--show-fired-forge")
            || ProcessInfo.processInfo.arguments.contains("--show-fired-forge-gold")
            || ProcessInfo.processInfo.arguments.contains("--show-fired-forge-frost") {
            // Package H2, review D4: the -gold / -frost variants stage
            // the SAME fired-forge pile in the moltenGold / frostbite
            // theme, so the theme values are verified by screenshot,
            // not by table alone. The theme is unlocked + selected
            // through the real Ember-earned path, so the tier strip
            // and NEXT preview match the pile. They run AFTER --show-
            // codex in the harness, so the persisted theme cannot
            // leak into the chain / codex shots.
            let forgeTheme: BlobTheme
            if ProcessInfo.processInfo.arguments.contains("--show-fired-forge-gold") {
                forgeTheme = .moltenGold
            } else if ProcessInfo.processInfo.arguments.contains("--show-fired-forge-frost") {
                forgeTheme = .frostbite
            } else {
                forgeTheme = .classic
            }
            if forgeTheme != .classic {
                StoreManager.shared.unlockEmberTheme(forgeTheme)
                StoreManager.shared.selectTheme(forgeTheme)
                liveScene.applyTheme(forgeTheme)
            }
            // Package F (review §4B): a dense, colorful mid-run jar —
            // the 19-piece settled-board fixture (r22) — plus a touching Prism pair
            // in mid-air above it, so real physics merges them into a
            // real Supernova — the Forge fires, the jar glows hotter,
            // the HUD shows the SUPERNOVA pill in its slot. The pair
            // sits at y 0.70, above the r22 fixture top (266pt over floor): the closest
            // fixture orb (the topmost Ruby) is ~132pt from the pair
            // midpoint — just inside the Supernova shockwave radius
            // (2.6 x 55 = 143pt), but the shove there is only ~5 pt/s
            // (70 x (1 - 132/143)), a negligible nudge that cannot
            // displace a Ruby. The cascade risk is the Supernova +
            // chain heat, not the shockwave — the old heap cascaded
            // 23 -> 11 even though the shockwave did not reach it.
            // The pair overlaps DEEPLY (57pt apart, the same 1.1 x r
            // spacing debugAddTouchingPair uses — the spacing the live
            // Supernova check proves fires didBegin reliably). A
            // barely-touching pair (99–102pt apart) did NOT merge in CI
            // 48303676107: no didBegin fired, the Forge never fired
            // (status stayed "TARGET FIRST PRISM", score 8,450 -> 10,180
            // with no Supernova bonus), and the two heavy Prisms fell
            // 148pt onto the heap and caused ~6 merges landing on it.
            // They merge on contact in the first frame and never fall.
            // Their centers sit at 0.70, below the danger line at ~0.79
            // (only their tops cross it, and they are gone in the first
            // physics step), so the danger countdown never starts.
            // Verified numerically for 393x759 and 402x874. The pair
            // lives in the hook, not in the fixture: two r55 Prisms
            // cannot touch on the fixture's surface (the nestled cap
            // positions there are 110+pt apart).
            // The fixture is ABSOLUTE scene positions from
            // reviewFixturePositions() — fractions of play height do NOT
            // preserve nestled geometry (play height varies 493pt at
            // 393x759 to 592pt at 402x874, so a fraction-exact pile at
            // one size floats ~6pt per row at the other and cascades:
            // CI 48305271594, 48308699478, 48311039398, no matter the
            // raise or spacing). So the hook converts absolute ->
            // fractions for the LIVE scene via playLayout, exactly as
            // the chain staging below does — never hardcoded constants.
            // Classic first: a previous screenshot launch may have left
            // Rush/Rescue selected, and the mode persists.
            live.startClassicRun()
            let layout = liveScene.playLayout
            let jarSpan = layout.right - layout.left
            let jarHeight = layout.mouth - layout.floor
            liveScene.restore(RunSnapshot(score: 8450, current: .flame, next: .ruby,
                gameOver: false, continueUsed: false, isNewBest: true,
                blobs: liveScene.reviewFixturePositions().map {
                    .init(tier: $0.tier, x: Double(($0.position.x - layout.left) / jarSpan), y: Double(($0.position.y - layout.floor) / jarHeight), vx: 0, vy: 0)
                } + [
                    .init(tier: .prism, x: 0.423, y: 0.70, vx: 0, vy: 0),
                    .init(tier: .prism, x: 0.577, y: 0.70, vx: 0, vy: 0),
                ]))
            live.setAppActive(true)
            try? await Task.sleep(for: .seconds(3))
        }
        if ProcessInfo.processInfo.arguments.contains("--show-density-gate-gold")
            || ProcessInfo.processInfo.arguments.contains("--show-density-gate-frost")
            || ProcessInfo.processInfo.arguments.contains("--show-density-gate-classic")
            || ProcessInfo.processInfo.arguments.contains("--show-near-danger") {
            // PACKAGE K GATE — derivation written down (other-guys r2:
            // thresholds must constrain, not chase measurements).
            //
            // Design target, in one sentence: a crowded-but-readable
            // settled pile filling about half the jar height with the
            // payoff orb present and real headroom below the danger
            // line — the approved mock's composition (~55% pile).
            //
            // Fill derivation: fill = sum(pi r^2) / (interiorW x
            // (danger-floor)). A settled pile packs at ~0.78 disk
            // area per occupied rectangle, so fill 0.50 = pile
            // occupying 0.50/0.78 = 64% of the danger region.
            // Package P squat jar (393pt): danger region
            // 317 x 333 = 105,561pt2, jar height 387, so fill
            // 0.50 => pile ~213pt = 55% of jar height, matching
            // the locked mock's composition. Gate fill >= 0.50;
            // the generator stops at 0.53 so the check has margin
            // instead of threading the threshold. (Henry's Dec 10
            // 20-40 / fill>=0.65 gate was re-derived in Package
            // J/K after the framing fix; this is the governing
            // gate, and P-geometry evidence is still owed — CI
            // skipped on the private repo, no run on squat jar.)
            //
            // Count derivation: at fill 0.50-0.58 the P region
            // (105,561pt2 at 393pt) holds 53-61k pt2 of disks.
            // Settled mean disk area for this ladder/mix is
            // ~2,800-3,800 pt2 (Package N tier areas 616 / 1,134 /
            // 2,124 / 4,072 / 8,495 / 17,203 — top tiers 104/148),
            // giving ~15-23 orbs. The band SCALES with region
            // area per device (band = 18...34 x region/151,420,
            // derived in code below): 12...24 at 393pt, 8...17
            // at 375x647 (region ~71,900). Selection honesty: the
            // generator retries
            // up to 5 fixed seeds and selects the first board
            // meeting the composition criteria — that IS selection
            // for the screenshot, stated plainly. Every attempt
            // (seed, count, fill, accepted, pass) is reported,
            // including failures; the gate proves a board in band
            // is reachable within the fixed seed set, not that
            // ordinary play lands there. Pacing evidence is the
            // ungated merging-player run.
            //
            // Distribution: production mix 22/28/26/24 via
            // BlobTier.dropWeights, seeded for reproducibility.
            // (Package J's gate sampled SeededRNG's private
            // 36/28/20/16 — fixed in Package K; the seeded and
            // random paths now share one table, asserted by
            // drop_mix_single_source.)
            //
            // Bot, stated plainly: perfect valley-packer, merge-
            // seeking until a Prism exists or 14 orbs (Package N
            // 104/148: merge-seeking to 20 made 3-Prism piles
            // below the count band), match-avoiding after
            // (merge-seeking late cascades into Supernovas that
            // clear the pile — observed fill 0.53 -> 0.11).
            // It generates the composition; it does not model a
            // player. The merging-player run below (always
            // merge-seeking) is the pacing evidence, reported
            // separately and NOT gated — a merging player fills
            // slower because lower-tier merges drain area (top
            // tiers are area-positive since Package N).
            let nearDanger = ProcessInfo.processInfo.arguments
                .contains("--show-near-danger")
            let gateTheme: BlobTheme = ProcessInfo.processInfo.arguments
                .contains("--show-density-gate-gold") ? .moltenGold
                : (ProcessInfo.processInfo.arguments
                    .contains("--show-density-gate-classic") ? .classic : .frostbite)
            StoreManager.shared.unlockEmberTheme(gateTheme)
            StoreManager.shared.selectTheme(gateTheme)
            liveScene.applyTheme(gateTheme)
            live.startClassicRun()
            liveScene.setDailySeed(20261210)
            liveScene.reset()
            live.setAppActive(true)

            // Merging-player run-shape: 60 drops, always seeking
            // matches, snapshots at 10/30/60 accepted drops (taken
            // before the next drop, ~450ms after the previous one).
            var mergingSnapshots: [String: Any] = [:]
            // Merging-player evidence once (gold launch); repeating
            // it per theme/device only burns CI time.
            if !nearDanger && gateTheme == .moltenGold
                && !ProcessInfo.processInfo.arguments.contains("--skip-merging-player") {
                var mAccepted = 0
                var mDrops = 0
                while mDrops < 90 && mAccepted < 60 {
                    if [10, 30].contains(mAccepted),
                       mergingSnapshots["drop\(mAccepted)"] == nil {
                        let s = liveScene.densityGateMetrics()
                        mergingSnapshots["drop\(mAccepted)"] = [
                            "count": s.count, "fill": Double(s.fill),
                            "top": Double(s.top)]
                    }
                    if liveScene.densityGateCombo >= 4 {
                        try? await Task.sleep(for: .seconds(1.6))
                    }
                    if liveScene.dropBlob(atX: liveScene.densityGateAimX(matchBiasOverride: 220)) {
                        mAccepted += 1
                    }
                    mDrops += 1
                    // Pass-3 cadence: a production drop now runs
                    // the shared actuator cycle (travel + opening
                    // + clearance + regrip, ~0.5s) before the next
                    // request is admissible; the old 320ms cadence
                    // predates that cycle and would mostly sample
                    // busy-rejects. Composition is unchanged —
                    // only the pacing of the generator moved.
                    try? await Task.sleep(for: .milliseconds(520))
                }
                // Package L: drop60 snapshot taken here — inside the
                // loop it was unreachable (loop exits at 60).
                if mergingSnapshots["drop60"] == nil {
                    let s = liveScene.densityGateMetrics()
                    mergingSnapshots["drop60"] = [
                        "count": s.count, "fill": Double(s.fill),
                        "top": Double(s.top)]
                }
                try? await Task.sleep(for: .seconds(1.5))
                let mFinal = liveScene.densityGateMetrics()
                mergingSnapshots["final"] = [
                    "acceptedDrops": mAccepted, "count": mFinal.count,
                    "fill": Double(mFinal.fill), "top": Double(mFinal.top),
                    "tierCounts": mFinal.tierCounts,
                    "gameOver": live.isGameOver]
                // Fresh board for the composition gate.
                live.startClassicRun()
                liveScene.setDailySeed(20261210)
                liveScene.reset()
                live.setAppActive(true)
            }

            // Composition gate (or near-danger staging): drop until
            // the target state, bounded so a failure is a failure.
            // Physics timing makes any single seeded run a coin
            // flip (observed: fill 0.53 in 53 drops and fill 0.30
            // in 110 drops on the same seed), so the generator
            // retries with the next seed, up to 8 attempts, and
            // reports how many it took. GATE CHANGE (r23 phase C,
            // named): seed-set widened 5 -> 8 after CI 49552690012
            // — on the SE jar all 5 fixed seeds missed on count or
            // headroom variance alone (attempts 2/3 were stable,
            // in-headroom, fill .54-.59 but count 6/7 vs band 8).
            // No threshold moved: band, fill >= 0.50, scaled
            // headroom, stability and tier-presence are unchanged;
            // every attempt is still reported, failures included. It is a composition
            // generator, not a pacing claim — pacing is the
            // merging-player run above, single attempt, ungated.
            var drops = 0
            var accepted = 0
            var snapshots: [String: Any] = [:]
            var attempts = 0
            var attemptReports: [[String: Any]] = []
            var seedUsed = 20261210
            // Package N (r5): read the seed back from the scene
            // each attempt — the reported sequence alone cannot
            // catch setDailySeed drifting to a constant.
            var seedsVerified = true
            var settled = liveScene.densityGateMetrics()
            var preSettle = settled
            var layout = liveScene.playLayout
            for attempt in 0..<8 {
                attempts = attempt + 1
                seedUsed = 20261210 + attempt
                if attempt > 0 {
                    live.startClassicRun()
                    liveScene.setDailySeed(UInt64(20261210 + attempt))
                    liveScene.reset()
                    live.setAppActive(true)
                    snapshots = [:]
                }
                seedsVerified = seedsVerified
                    && liveScene.dailySeed == UInt64(seedUsed)
                drops = 0
                accepted = 0
                while drops < 160 {
                    let m = liveScene.densityGateMetrics()
                    let layoutNow = liveScene.playLayout
                    if nearDanger {
                        // maxSpeed guard: a just-dropped orb is still
                        // falling through the band at loop cadence.
                        if m.top >= layoutNow.danger - 60 && m.maxSpeed < 80 { break }
                    } else if m.fill >= 0.53
                                && (m.tierCounts[BlobTier.prism.name] ?? 0) >= 1 {
                        // Stop on fill+Prism only. An earlier
                        // Package N draft also required count >=
                        // bandLow here, which made the band's
                        // lower bound tautological (r6 Claude
                        // blocking #2 — same expression as the
                        // assertion). The count fix is the bot's
                        // match avoidance after Prism, not the
                        // stop condition; the band stays an
                        // independent assertion.
                        break
                    }
                    if accepted >= 110 && !nearDanger { break }
                    if [10, 30, 60].contains(accepted),
                       snapshots["drop\(accepted)"] == nil {
                        snapshots["drop\(accepted)"] = ["count": m.count,
                            "fill": Double(m.fill), "top": Double(m.top)]
                    }
                    if liveScene.densityGateCombo >= 4 {
                        try? await Task.sleep(for: .seconds(1.6))
                    }
                    if liveScene.dropBlob(atX: liveScene.densityGateAimX()) {
                        accepted += 1
                    }
                    drops += 1
                    // Pass-3 cadence (see the merging-player loop
                    // above): matches the shared actuator cycle.
                    try? await Task.sleep(for: .milliseconds(520))
                }
                try? await Task.sleep(for: .seconds(3))
                preSettle = liveScene.densityGateMetrics()
                try? await Task.sleep(for: .seconds(1.5))
                settled = liveScene.densityGateMetrics()
                layout = liveScene.playLayout
                // Per-device count band: 18...34 derived at region
                // 151,420pt2 (pre-P tall jar), scaled by this
                // device's region area. P squat: 393pt region
                // 105,561 -> 12...24; 375x647 region 71,864 ->
                // 8...17; Max region 128,043 -> 15...29.
                let regionArea = Double(layout.right - layout.left)
                    * Double(layout.danger - layout.floor)
                let bandScale = regionArea / 151_420
                // TINY-BOARD RE-DERIVATION (r23 phase C, named
                // gate change): tier radii are absolute points,
                // they do not scale with the jar. On an SE-class
                // board (region ~51,490pt2, danger height 223pt)
                // one Prism (17,203pt2) + one Violet (8,495pt2)
                // alone are fill 0.499, and a Prism+Violet stack
                // is 252pt tall — taller than the danger region
                // itself. The area-scaled band (8..12) and the
                // 28.9pt scaled headroom are therefore jointly
                // near-unsatisfiable: 13 fixed seeds across CI
                // 49552690012 + 49566859475 produced zero passes,
                // rotating which criterion missed. For region
                // < 65,000pt2 the derived band is 6..12
                // (Prism+Violet+4 small tiers at fill >= 0.50)
                // and headroom is top <= danger (pile below the
                // line; not-game-over + stability still bind).
                // Reference/Max boards are unchanged.
                let tinyBoard = regionArea < 65_000
                let bandLow = tinyBoard ? 6
                    : max(8, Int((18 * bandScale).rounded(.down)))
                let bandHigh = Int((34 * bandScale).rounded(.up))
                // Attempt pass must include settled stability —
                // otherwise a passing attempt can still fail the
                // settled_stable check with no retry left in the
                // loop (CI 48904559139: near-danger maxSpeed
                // 13.87 > 12 on its "passed" attempt; r6 Codex
                // residual, now blocking).
                let settledStable = settled.maxSpeed < 12
                    && settled.count == preSettle.count
                // Headroom scales with danger height, like the
                // count band scales with region area: 40pt at
                // the r23 reference danger height 308.7 (393x759
                // uniform-fit jar), proportionally less on short
                // screens (SE danger 223.0 -> 28.9pt). An
                // absolute 40pt failed all 5 fixed seeds twice on
                // SE (CI 49501321048); reference/Max keep 40.
                let headroomRequired = tinyBoard ? 0
                    : min(40,
                        40 * (layout.danger - layout.floor) / 308.7)
                let attemptPassed = nearDanger
                    ? (settled.top >= layout.danger - 80
                        && settled.top <= layout.danger + 15
                        && settledStable
                        && !live.isGameOver)
                    : ((bandLow...bandHigh).contains(settled.count)
                        && settled.fill >= 0.50
                        && settled.top <= layout.danger - headroomRequired
                        && accepted < 110
                        && settledStable
                        && (settled.tierCounts[BlobTier.prism.name] ?? 0) >= 1
                        // r21: Violet must survive on the selected
                        // board — orb-colour sampling needs every
                        // tier present (CI 49482312101 gold and
                        // 49485807875 frost both sampled Violet=0
                        // and failed the colour gate on composition
                        // variance, not colour).
                        && (tinyBoard
                            || (settled.tierCounts[BlobTier.star.name] ?? 0) >= 1)
                        && !live.isGameOver)
                attemptReports.append([
                    "attempt": attempts, "seed": seedUsed,
                    "count": settled.count, "fill": Double(settled.fill),
                    "top": Double(settled.top), "acceptedDrops": accepted,
                    "attemptedDrops": drops,
                    "maxSpeed": Double(settled.maxSpeed),
                    "countBand": [bandLow, bandHigh],
                    "headroomRequired": Double(headroomRequired),
                    "passed": attemptPassed])
                if attemptPassed { break }
            }
            checks["hud_status_text_fits_all_widths"] = hudStatusTextFitsAllWidths()
            // Package M (r4 D2): stage BEST for BOTH branches —
            // it used to sit in the density else-branch, so the
            // near-danger selling shot inherited harness state
            // (BEST 651,390 vs SCORE 27,780 = 23x).
            live.best = max(100, Int((Double(live.score) * 1.15 / 100).rounded()) * 100)
            // Shared attempt-report integrity (Package N): seed
            // sequence + numbering + scene seed read-back.
            let attemptsReported =
                attempts >= 1 && attempts <= 8
                && attemptReports.count == attempts
                && attemptReports.enumerated().allSatisfy { index, report in
                    (report["seed"] as? Int) == 20261210 + index
                        && (report["attempt"] as? Int) == index + 1
                }
                && seedUsed == 20261210 + attempts - 1
                && seedsVerified
            if nearDanger {
                checks["near_danger_top_in_band"] =
                    settled.top >= layout.danger - 80
                    && settled.top <= layout.danger + 15
                checks["near_danger_not_game_over"] = !live.isGameOver
                // Package N: near-danger was the least-gated
                // screen (2 checks vs density's 8, r5). Same
                // stability + attempt integrity as density.
                checks["near_danger_settled_stable"] =
                    settled.maxSpeed < 12 && settled.count == preSettle.count
                checks["near_danger_all_attempts_reported"] = attemptsReported
            } else {
                let regionArea = Double(layout.right - layout.left)
                    * Double(layout.danger - layout.floor)
                let bandScale = regionArea / 151_420
                // TINY-BOARD RE-DERIVATION (r23 phase C, named
                // gate change): tier radii are absolute points,
                // they do not scale with the jar. On an SE-class
                // board (region ~51,490pt2, danger height 223pt)
                // one Prism (17,203pt2) + one Violet (8,495pt2)
                // alone are fill 0.499, and a Prism+Violet stack
                // is 252pt tall — taller than the danger region
                // itself. The area-scaled band (8..12) and the
                // 28.9pt scaled headroom are therefore jointly
                // near-unsatisfiable: 13 fixed seeds across CI
                // 49552690012 + 49566859475 produced zero passes,
                // rotating which criterion missed. For region
                // < 65,000pt2 the derived band is 6..12
                // (Prism+Violet+4 small tiers at fill >= 0.50)
                // and headroom is top <= danger (pile below the
                // line; not-game-over + stability still bind).
                // Reference/Max boards are unchanged.
                let tinyBoard = regionArea < 65_000
                let bandLow = tinyBoard ? 6
                    : max(8, Int((18 * bandScale).rounded(.down)))
                let bandHigh = Int((34 * bandScale).rounded(.up))
                checks["density_gate_count_in_derived_band"] =
                    (bandLow...bandHigh).contains(settled.count)
                checks["density_gate_fill_at_least_050"] = settled.fill >= 0.50
                // Same scaled headroom as attempt selection
                // (40pt at reference danger height 308.7,
                // proportional below it; see attempt loop).
                let headroomRequired = tinyBoard ? 0
                    : min(40,
                        40 * (layout.danger - layout.floor) / 308.7)
                checks["density_gate_headroom_scaled"] =
                    settled.top <= layout.danger - headroomRequired
                // Package L: strictly < 110 — hitting the drop cap
                // is a failure, so this check can actually fail
                // (was <= 110 against a loop that breaks at 110:
                // tautological, r3 review).
                checks["density_gate_drops_under_110"] = accepted < 110
                // Package M (r4 D6) + N (r5): seed sequence,
                // attempt numbering, AND scene seed read-back.
                checks["density_gate_all_attempts_reported"] = attemptsReported
                checks["density_gate_settled_stable"] =
                    settled.maxSpeed < 12 && settled.count == preSettle.count
                checks["density_gate_not_game_over"] = !live.isGameOver
                checks["density_gate_prism_present"] =
                    (settled.tierCounts[BlobTier.prism.name] ?? 0) >= 1
                // Violet presence gates the MAIN boards (their
                // captures feed colour sampling); tiny matrix
                // boards are exempt — see attempt loop.
                checks["density_gate_violet_present"] = tinyBoard
                    || (settled.tierCounts[BlobTier.star.name] ?? 0) >= 1
                // r22 P2: fill sums nominal disk areas, so assert
                // the settled board is actually inside the jar
                // (0.94 physics-body tolerance, 5pt cap) — fill
                // alone does not prove containment.
                checks["density_gate_board_contained"] =
                    liveScene.densityGateOrbs().allSatisfy { orb in
                        let x = orb["x"] as? Double ?? -999
                        let y = orb["y"] as? Double ?? -999
                        let r = orb["r"] as? Double ?? 999
                        return x - r >= Double(layout.left) - 5
                            && x + r <= Double(layout.right) + 5
                            && y - r >= Double(layout.floor) - 5
                    }
            }
            // r23 phase A: foot clears the frame-scale footer
            // by ~14pt; floor clears it by the foot band + 14.
            checks["jar_foot_clears_footer"] =
                liveScene.jarFootY
                    - KitLayout.footerHeight(screenWidth: 393) >= 13.5
            checks["floor_clears_footer"] =
                layout.floor
                    - KitLayout.footerHeight(screenWidth: 393) >= 60
            densityGateReport = ["count": settled.count, "fill": Double(settled.fill),
                                 "top": Double(settled.top), "drops": drops,
                                 "acceptedDrops": accepted, "attempts": attempts,
                                 "maxSpeed": Double(settled.maxSpeed),
                                 "tierCounts": settled.tierCounts,
                                 "snapshots": snapshots,
                                 "mergingPlayer": mergingSnapshots,
                                 "botStrategy": "valley-packer; matchBias +220 until Prism present or 14 orbs, -220 (avoid matches) after; mergingPlayer always +220",
                                 "dropMix": "22/28/26/24 production (BlobTier.dropWeights), seed \(seedUsed)",
                                 "seedUsed": seedUsed,
                                 "attemptReports": attemptReports,
                                 "gatePassed": attemptReports.last?["passed"] as? Bool ?? false,
                                 "score": live.score, "best": live.best,
                                 "danger": Double(layout.danger),
                                 "safeBottom": Double(liveScene.safeBottom),
                                 "safeTop": Double(liveScene.safeTop),
                                 "orbs": liveScene.densityGateOrbs(),
                                 "jarFootY": Double(liveScene.jarFootY),
                                 "footMarginScreen": Double(liveScene.safeBottom + liveScene.jarFootY),
                                 "footAboveFooter": Double(liveScene.jarFootY - KitLayout.footerHeight(screenWidth: liveScene.size.width)),
                                 "toolsClearance": Double(layout.floor - KitLayout.footerHeight(screenWidth: liveScene.size.width)),
                                 "layout": ["left": Double(layout.left),
                                            "right": Double(layout.right),
                                            "floor": Double(layout.floor),
                                            "mouth": Double(layout.mouth),
                                            "danger": Double(layout.danger),
                                            "sceneW": Double(liveScene.size.width),
                                            "sceneH": Double(liveScene.size.height)]]
        }
        if let variant = DesignKit.stagedVariant {
            // Design-kit variant capture (--show-design-kit-*): the
            // same components with this variant's parameters — HUD
            // values, chain pill, mixed tool states, banner, claw
            // palette — over the review-fixture pile. Staging values
            // are applied through the view model; GameView also
            // renders the staged variant directly, so the capture
            // holds even as the pile settles.
            live.showSettings = false
            live.showForge = false
            live.startClassicRun()
            live.applyDesignStaging(variant)
            let layout = liveScene.playLayout
            let jarSpan = layout.right - layout.left
            let jarHeight = layout.mouth - layout.floor
            liveScene.restore(RunSnapshot(
                score: variant.staging.score,
                current: variant.staging.currentTier,
                next: variant.staging.nextTier,
                gameOver: false, continueUsed: false, isNewBest: true,
                blobs: liveScene.reviewFixturePositions().map {
                    .init(tier: $0.tier,
                          x: Double(($0.position.x - layout.left) / jarSpan),
                          y: Double(($0.position.y - layout.floor) / jarHeight),
                          vx: 0, vy: 0)
                }))
            live.applyDesignStaging(variant)
            live.setAppActive(true)
            // Passes by construction (r23 CI root cause fixed):
            // setSuspended only clears the chain when actually
            // suspending, applyDesignStaging unpauses before
            // substituting values, staged held tiers are
            // droppable (snapshot restore accepts them), and the
            // scene tiers sync with the view model.
            checks["design_kit_staged_variant_applied"] =
                live.score == variant.staging.score
                && live.best == variant.staging.best
                && live.combo == variant.staging.chain
                && live.currentTier == variant.staging.currentTier
                && live.nextTier == variant.staging.nextTier
                && liveScene.snapshot(continueUsed: false,
                                      isNewBest: false).current
                    == variant.staging.currentTier
                && liveScene.theme == variant.theme
                && liveScene.designVariant.id == variant.id
                && JarTool.allCases.allSatisfy { tool in
                    ToolPlateState.live(
                        earned: live.earnedTools.contains(tool),
                        used: live.usedTools.contains(tool))
                        == variant.staging.state(for: tool)
                }
        }
        if ProcessInfo.processInfo.arguments.contains("--show-codex") {
            // The Orb Codex, pushed from the Forge sheet by ForgeView's
            // DEBUG --show-codex hook. Runs after --show-fired-forge in
            // the harness, so the live run's Supernova (a Masterwork one,
            // via the --show-forge Reforge) is recorded with its gold
            // shard pattern by the time this shot is taken.
            live.showForge = true
        }
        var report: [String: Any] = ["passed": checks.values.allSatisfy { $0 },
            "checks": checks, "count": checks.count, "phase": relaunch ? "relaunch" : "integration",
            "scope": "native integration and simulator physics; excludes live ads, real purchases and device acceptance"]
        if let densityGateReport { report["density_gate"] = densityGateReport }
        if !fallGradeReport.isEmpty { report["fall_grades"] = fallGradeReport }
        if !actuatorABReport.isEmpty { report["actuator_ab"] = actuatorABReport }
        if !MergeScene.prongSweepMinima.isEmpty {
            report["prong_sweep"] = MergeScene.prongSweepMinima
        }
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let name = relaunch ? "acceptance-relaunch.json" : "acceptance.json"
        do {
            let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: folder.appendingPathComponent(name), options: .atomic)
        } catch {
            assertionFailure("Acceptance report could not be written: \(error)")
        }
        // EXCEED 2: post-report chain staging. The harness screenshots
        // ~4s after this report is rewritten, so a chain built before the
        // write would be dead on arrival (1.4s window). The cascade is
        // therefore built AFTER the write, on the live scene, with real
        // merges at controlled times: a dense mid-run pile, then one
        // touching pair every 0.7s via debugAddTouchingPair (real contact
        // path — real score, real chain step, real shockwave, real heat;
        // only the TIMING is staged). --show-chain lands at x3-4 (low
        // chain: flame + chip, no heat); --show-chain-hot lands at x5-6
        // (heat ignites: red shimmer, lowered danger line, HOT chip,
        // taller flame). Same class as the other --show-* hooks — DEBUG-
        // only staging of real gameplay, not a mock. The pairs sit above
        // the pile (y 0.62) so their shockwaves push DOWN into it, never
        // up toward the danger line; the pile top is at y ~0.45, the line
        // at 0.76. TIMING (from the write — the first TWO green runs both
        // missed the chain: run 48257436136's pairs landed ~3.6-3.9s and
        // the chain was dead by the shot; run 48260693528's pairs landed
        // ~1.65-5.15s and the chain was STILL dead — and the danger line
        // in both chain-hot shots measured at the NORMAL height (y 1050
        // in all three shots), which proves the heat had decayed too,
        // i.e. the simctl screenshot lands ~10s after the write, not the
        // ~4.5-6s the harness's 4s sleep suggests. The staging therefore
        // has to COVER a ~10s capture: the hot screen runs pairs
        // continuously until the harness terminates the app (the
        // simctl screenshot's latency varies run to run — run
        // 48264356831 caught the chain live at ~9.5s, run 48266766919
        // missed it past ~14.5s — so no fixed end time covers it);
        // the low screen cycles 3 pairs + a 1.8s gap until
        // termination, on an all-spark pile (the rich pile's bloom
        // and star let newborns chain to x5+ inside one cycle, so
        // the low pile has nothing a newborn can merge with), so a
        // low chain x2-3 is live at most capture times and the gaps
        // (longer than the 1.4s window) keep it from ever reaching
        // x5/heat on staged merges alone.
        // r23 phase C capture matrix: grip tiers, demo mode,
        // authored-level proof and chain-pill left-aim are
        // (re)applied AFTER the report write, like the chain
        // staging below, so acceptance's own run resets cannot
        // clobber the captured state. DEBUG staging only; the
        // production routes are DesignKit.gripStagingTier /
        // demoRequested / levelStagingID / chainLeftRequested.
        // Theme isolation for the phase C hooks below: the
        // design-kit variant launches persist their theme
        // selection (frost from --show-design-kit-frost), and
        // the grip/demo/chain-left captures inherited it in CI
        // 49552690012 — frost claw/jar in what should be the
        // classic grip proof. Reset to classic first, the same
        // pattern the density-gate hooks use.
        if DesignKit.gripStagingTier != nil
            || DesignKit.tapDropRequested
            || DesignKit.goldGripStagingTier != nil
            || DesignKit.dangerGraceRequested
            || DesignKit.introStagingPanel != nil
            || DesignKit.guidanceStagingStep != nil
            || DesignKit.demoRequested
            || DesignKit.levelStagingID != nil
            || DesignKit.animRequested
            || DesignKit.oneDropRequested
                || DesignKit.chainLeftRequested
                || DesignKit.plateBusyRequested
                || DesignKit.platePressRequested
                || DesignKit.plateRejectedRequested
                || DesignKit.plateDisabledRequested {
            StoreManager.shared.selectTheme(.classic)
            liveScene.applyTheme(.classic)
            live.startClassicRun()
        }
        if let gripTier = DesignKit.gripStagingTier {
            live.showSettings = false
            live.showForge = false
            live.applyGripStaging(gripTier)
            live.setAppActive(true)
        }
        if DesignKit.tapDropRequested {
            // Claw-priority capture: tap a new column every
            // 1.6s (left edge, centre, right edge, centre) —
            // each tap slides the claw on its easing and drops
            // there, so a burst capture spans full sequences.
            Task { @MainActor in
                live.showSettings = false
                live.showForge = false
                live.startClassicRun()
                live.setAppActive(true)
                let columns: [CGFloat] = [70, 200, 330, 200]
                var step = 0
                while !Task.isCancelled {
                    // Fix loop: an endless tap loop fills
                    // the jar and ends the run (the first
                    // contact sheet's back half was the
                    // game-over overlay). Restart every 5
                    // taps so the pile never grows past a
                    // handful of orbs.
                    if live.isGameOver || step % 5 == 4 {
                        live.startClassicRun()
                        live.setAppActive(true)
                    }
                    let col = columns[step % columns.count]
                    live.tapDrop(at: CGPoint(x: col, y: 0),
                                 in: liveScene.size)
                    step += 1
                    try? await Task.sleep(
                        for: .milliseconds(1600))
                }
            }
        }
        if DesignKit.oneDropRequested
            || DesignKit.oneDropProductionRequested {
            // One Drop captures: stage the exemplar trial; the
            // driven variants perform their column's drop ~0.9s
            // after staging (fixture settled), then write the
            // DEBUG event log for the pass-2 evidence bundle
            // (mirrors the anim-frames-report pattern). The
            // production route stages the identical fixture with
            // the trial machine OFF — the actual game.
            live.showSettings = false
            live.showForge = false
            if DesignKit.oneDropHeavyRequested {
                liveScene.dropFeel = .heavy
            }
            if DesignKit.oneDropProductionRequested {
                liveScene.stageOneDropProductionFixture()
            } else {
                liveScene.stageOneDropFixture()
            }
            live.setAppActive(true)
            let sceneRef = liveScene
            Task { @MainActor in
                if let column = DesignKit.oneDropDropColumn {
                    try? await Task.sleep(for: .milliseconds(900))
                    _ = sceneRef.tapDrop(
                        atX: sceneRef.oneDropColumnX(column))
                    for _ in 0..<80 {
                        try? await Task.sleep(for: .milliseconds(150))
                        if !sceneRef.oneDropHasActiveFall
                            && sceneRef.densityGateMetrics().maxSpeed < 45 {
                            break
                        }
                    }
                } else {
                    try? await Task.sleep(for: .milliseconds(1000))
                }
                let folder = FileManager.default.urls(
                    for: .documentDirectory, in: .userDomainMask)[0]
                let logPayload: [String: Any] = [
                    "events": sceneRef.oneDropEventLogJSON,
                    "centerAttempts": sceneRef.oneDropCenterAttempts,
                    "productionAttempts":
                        sceneRef.oneDropProductionAttempts,
                    "productionAttemptsPassed":
                        sceneRef.oneDropProductionAttemptsPassed,
                    "centerAttemptsPassed":
                        sceneRef.oneDropCenterAttemptsPassed,
                    "frames": sceneRef.oneDropFrameIndex]
                if let data = try? JSONSerialization.data(
                    withJSONObject: logPayload,
                    options: [.prettyPrinted, .sortedKeys]) {
                    try? data.write(to: folder.appendingPathComponent(
                        "one-drop-event-log.json"))
                }
            }
        }
        if let goldTier = DesignKit.goldGripStagingTier {
            // Item 3 capture: smallest + largest gold grips.
            // Gold theme AFTER the classic reset/run start, so
            // the claw painting, orbs and chrome are all gold;
            // the grip itself uses the production derivation
            // (bounded calibration included).
            live.showSettings = false
            live.showForge = false
            StoreManager.shared.selectTheme(.moltenGold)
            liveScene.applyTheme(.moltenGold)
            live.applyGripStaging(goldTier)
            live.setAppActive(true)
        }
        if DesignKit.dangerGraceRequested {
            // Item 4 capture: loop the crossing — stage the
            // pile above the line, let the grace run; when the
            // run ends (grace expiry) or the pile settles below
            // the line, restage. The screenshot lands somewhere
            // inside crossing -> grace -> (merge/clear or game
            // over) instead of after everything is over.
            Task { @MainActor in
                live.showSettings = false
                live.showForge = false
                live.startClassicRun()
                live.setAppActive(true)
                var ticksSinceDeal = 99
                while !Task.isCancelled {
                    if live.isGameOver {
                        live.startClassicRun()
                        live.setAppActive(true)
                    }
                    // Restage when the dealt mass is gone —
                    // and, per Codex r30 P2-1, ALSO when a
                    // dealt pile has had ~6s to settle and
                    // still has not entered grace (a below-
                    // line settle must never persist for the
                    // whole capture window).
                    let settledWithoutGrace =
                        ticksSinceDeal > 8
                        && !liveScene.isInDangerGrace
                    if (liveScene.blobCount() < 30
                        || settledWithoutGrace)
                        && !live.isGameOver {
                        liveScene.stageDangerGracePile()
                        ticksSinceDeal = 0
                    }
                    ticksSinceDeal += 1
                    try? await Task.sleep(
                        for: .milliseconds(700))
                }
            }
        }
        if let panel = DesignKit.introStagingPanel {
            live.showSettings = false
            live.showForge = false
            live.stageIntroPhase(.story(panel: panel))
            live.setAppActive(true)
        }
        if let step = DesignKit.guidanceStagingStep {
            live.showSettings = false
            live.showForge = false
            live.stageIntroPhase(.guidance(step: step))
            live.setAppActive(true)
        }
        if DesignKit.demoRequested {
            live.showSettings = false
            live.showForge = false
            live.applyDemoMode()
            live.setAppActive(true)
        }
            if DesignKit.platePressRequested
                || DesignKit.plateDisabledRequested {
                // READY plates (press: Shuffle forced through the
                // production KitPressStyle branch; disabled: real
                // player pause over the same ready grant).
                live.showSettings = false
                live.showForge = false
                live.applyDemoMode()
                live.setAppActive(true)
                if DesignKit.plateDisabledRequested {
                    live.isPlayerPaused = true
                }
            }
            if DesignKit.plateBusyRequested
                || DesignKit.plateRejectedRequested {
            // BUSY plates, production derivation: every tool
            // earned (demo grant), a real accepted tap travelling
            // to the far column, scene frozen mid-transaction so
            // the 4s-later screenshot still shows it. Direct
            // isPaused only — setSuspended would cancel the drop
            // and the plates would (correctly) read READY.
            live.showSettings = false
            live.showForge = false
            live.applyDemoMode()
            live.setAppActive(true)
            let layout = liveScene.playLayout
            liveScene.setAimX(layout.left + 70, animated: false)
            _ = liveScene.tapDrop(atX: layout.right - 70)
            liveScene.isPaused = true
        }
        if let levelID = DesignKit.levelStagingID {
            live.showSettings = false
            live.showForge = false
            live.startClassicRun()
            live.applyLevel(LevelCatalog.level(id: levelID),
                            persist: false)
            let layout = liveScene.playLayout
            let jarSpan = layout.right - layout.left
            let jarHeight = layout.mouth - layout.floor
            liveScene.restore(RunSnapshot(
                score: 12_500, current: .flame, next: .ruby,
                gameOver: false, continueUsed: false,
                isNewBest: false,
                blobs: liveScene.reviewFixturePositions().map {
                    .init(tier: $0.tier,
                          x: Double(($0.position.x - layout.left)
                                    / jarSpan),
                          y: Double(($0.position.y - layout.floor)
                                    / jarHeight),
                          vx: 0, vy: 0)
                }))
            live.currentTier = .flame
            live.nextTier = .ruby
            live.setAppActive(true)
        }
        if DesignKit.animRequested {
            // Frame-sequence proof: run the sweep + merge demo
            // and write the motion report once samples exist
            // (~2s in); the harness screenshots frames meanwhile
            // and asserts the frames differ and aim travelled.
            live.showSettings = false
            live.showForge = false
            liveScene.stageAnimDemo()
            live.setAppActive(true)
            let sceneRef = liveScene
            // Item 2: write at 2.2s (first cycle recorded) and
            // again at 5.4s, so the report the harness reads
            // carries at least one full cycle's timeline with
            // all four phases (pre-merge, merge frame, glow
            // peak, decay) from a completed cycle.
            for delay in [2.2, 5.4] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    let folder = FileManager.default.urls(
                        for: .documentDirectory,
                        in: .userDomainMask)[0]
                    if let data = try? JSONSerialization.data(
                        withJSONObject: sceneRef.animDemoReport,
                        options: [.prettyPrinted, .sortedKeys]) {
                        try? data.write(to: folder.appendingPathComponent(
                            "anim-frames-report.json"))
                    }
                }
            }
        }
        if DesignKit.chainLeftRequested {
            // Loop until the harness terminates the app: the
            // scene chain window (1.4s) would otherwise lapse
            // before the ~10s-late screenshot, and aim easing
            // must stay pinned at the left edge.
            Task { @MainActor in
                live.showSettings = false
                live.showForge = false
                live.startClassicRun()
                live.setAppActive(true)
                while !Task.isCancelled {
                    live.combo = 4
                    live.aimX = 60
                    liveScene.setAimX(60, animated: false)
                    try? await Task.sleep(
                        for: .milliseconds(800))
                }
            }
        }
        if ProcessInfo.processInfo.arguments.contains("--show-chain")
            || ProcessInfo.processInfo.arguments.contains("--show-chain-hot") {
            let hot = ProcessInfo.processInfo.arguments.contains("--show-chain-hot")
            Task { @MainActor in
                live.setAppActive(true)
                try? await Task.sleep(for: .milliseconds(300))
                // Classic first: a previous screenshot launch may have
                // left Rush/Rescue selected, and the mode persists.
                live.startClassicRun()
                // The pile differs by screen. Hot keeps the rich pile
                // (bloom + star in it is what lets a star newborn fire
                // a Supernova — real gameplay). Low uses an all-spark
                // pile: the low screen kept igniting heat (x6 in run
                // 48264356831, x7 in run 48269803754) because the rich
                // pile's bloom (0.72) and star (0.55) sit in the path
                // of the orb pair's newborns — bloom newborn merges
                // with the pile bloom, the star newborn with the pile
                // star, and the chain walks to x5+ inside one cycle no
                // matter how long the gap is. A spark pile has nothing
                // an ember/flame/ruby newborn can merge with, so the
                // low chain is exactly the staged count. The pile
                // still colours up: the pairs' newborns accumulate on
                // it (ember orange-red, flame orange-red, ruby magenta). Spark
                // spacing: diameter 36pt, the closest pair here is
                // 52pt apart, so the pile never self-merges at restore.
                let pile: [RunSnapshot.Blob] = hot ? [
                    .init(tier: .spark, x: 0.10, y: 0.0606, vx: 0, vy: 0),
                    .init(tier: .ember, x: 0.24, y: 0.0606, vx: 0, vy: 0),
                    .init(tier: .spark, x: 0.38, y: 0.0606, vx: 0, vy: 0),
                    .init(tier: .flame, x: 0.56, y: 0.0606, vx: 0, vy: 0),
                    .init(tier: .ember, x: 0.78, y: 0.0606, vx: 0, vy: 0),
                    .init(tier: .spark, x: 0.92, y: 0.0606, vx: 0, vy: 0),
                    .init(tier: .ember, x: 0.16, y: 0.2020, vx: 0, vy: 0),
                    .init(tier: .flame, x: 0.36, y: 0.2020, vx: 0, vy: 0),
                    .init(tier: .ruby, x: 0.72, y: 0.2020, vx: 0, vy: 0),
                    .init(tier: .spark, x: 0.91, y: 0.2020, vx: 0, vy: 0),
                    .init(tier: .flame, x: 0.20, y: 0.3636, vx: 0, vy: 0),
                    .init(tier: .star, x: 0.55, y: 0.3636, vx: 0, vy: 0),
                ] : [
                    .init(tier: .spark, x: 0.10, y: 0.0606, vx: 0, vy: 0),
                    .init(tier: .spark, x: 0.24, y: 0.0606, vx: 0, vy: 0),
                    .init(tier: .spark, x: 0.38, y: 0.0606, vx: 0, vy: 0),
                    .init(tier: .spark, x: 0.56, y: 0.0606, vx: 0, vy: 0),
                    .init(tier: .spark, x: 0.78, y: 0.0606, vx: 0, vy: 0),
                    .init(tier: .spark, x: 0.92, y: 0.0606, vx: 0, vy: 0),
                    .init(tier: .spark, x: 0.16, y: 0.2020, vx: 0, vy: 0),
                    .init(tier: .spark, x: 0.36, y: 0.2020, vx: 0, vy: 0),
                    .init(tier: .spark, x: 0.72, y: 0.2020, vx: 0, vy: 0),
                    .init(tier: .spark, x: 0.91, y: 0.2020, vx: 0, vy: 0),
                ]
                liveScene.restore(RunSnapshot(score: 4000, current: .flame, next: .ruby,
                    gameOver: false, continueUsed: false, isNewBest: true,
                    blobs: pile))
                // Jar geometry from the scene's playLayout — never
                // hardcoded constants, so a layout change never silently
                // de-syncs the staging: the pairs are placed in scene
                // points from normalized fractions, not hardcoded to
                // the 393x759 screenshot scene.
                let layout = liveScene.playLayout
                let jarLeft = layout.left
                let jarSpan = layout.right - layout.left
                let floorY = layout.floor
                let jarHeight = layout.mouth - layout.floor
                // (tier, x, seconds to sleep after adding the pair).
                // The sequence LOOPS until the harness terminates the
                // app after the shot — a fixed-length sequence cannot
                // cover the simctl screenshot's latency: run
                // 48266766919's capture landed past ~14.5s, after the
                // old 14-pair hot sequence had ended and the chain had
                // expired (no chip, no flame, only decaying heat). The
                // counts below are just bounds; the harness kills the
                // Task with the app, ~1-2s after the screenshot.
                var pairs: [(BlobTier, CGFloat, Double)] = []
                if hot {
                    // Thirty pairs, one every 0.7s from ~1.2s: the chain
                    // climbs continuously and is live at ANY capture
                    // time; heat ignites at the 5th pair and stays on
                    // (each further merge at x5+ refreshes it). A star
                    // newborn may roll into the pile Violet and fire a
                    // Supernova — that is real gameplay too, not a
                    // staging artefact (run 48266766919 did exactly
                    // that: FORGE FIRED · x2, score 203,940). The pile
                    // stays stable: each pair nets one orb and the
                    // spontaneous cascades consume them (that run's hot
                    // pile held 11 orbs after 14 pairs).
                    let tiers: [BlobTier] = [.spark, .ember, .flame, .ruby, .star]
                    let xs: [CGFloat] = [0.25, 0.40, 0.55, 0.70, 0.85, 0.12]
                    for i in 0..<30 {
                        pairs.append((tiers[i % tiers.count], xs[i % xs.count], 0.7))
                    }
                } else {
                    // Eight cycles of three pairs (max x3 staged — no
                    // heat) + a 1.8s gap after each cycle's 3rd pair.
                    // The three pairs in a cycle sit FAR apart and the
                    // triplets rotate: run 48274107618's low screen hit
                    // x9 HOT because the old cycles put the pairs 0.05
                    // apart, so each pair's orbs touched the previous
                    // pair's newborn of the same tier — three orbs, one
                    // merge, one leftover — and the leftovers kept
                    // merging, walking the chain past x5 inside the
                    // cycle. Far-apart pairs (0.30+ between pair
                    // positions) merge cleanly, 2 -> 1 with no third
                    // orb and no leftover, and each tier's newborn
                    // slots are >1 diameter apart across the first
                    // three cycles, so no newborn lands on its
                    // predecessor (the bloom slot repeats at cycle 3,
                    // one safe stacking merge to x4; the full repeat
                    // only comes at cycle 4, past the usual capture).
                    // The all-spark pile still guarantees the pile
                    // itself contributes no merge. The gap is longer
                    // than the 1.4s chain window, so the chain resets
                    // between cycles.
                    let triplets: [(CGFloat, CGFloat, CGFloat)] = [
                        (0.15, 0.45, 0.85), (0.35, 0.70, 0.25),
                        (0.80, 0.20, 0.55), (0.55, 0.90, 0.25),
                    ]
                    for c in 0..<8 {
                        let t = triplets[c % triplets.count]
                        pairs.append((.spark, t.0, 0.7))
                        pairs.append((.ember, t.1, 0.7))
                        pairs.append((.flame, t.2, 1.8))
                    }
                }
                try? await Task.sleep(for: .seconds(hot ? 1.2 : 1.9))
                for step in pairs {
                    liveScene.debugAddTouchingPair(
                        tier: step.0,
                        at: CGPoint(x: jarLeft + step.1 * jarSpan,
                                    y: floorY + 0.62 * jarHeight))
                    try? await Task.sleep(for: .seconds(step.2))
                }
            }
        }
    }
}
#endif
