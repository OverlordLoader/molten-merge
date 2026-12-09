## 2026-09-30 - Keep game controls inside the iPhone safe area

Actual iPhone16Pro startup screenshot showed the HUD beneath the status bar and Dynamic Island. Respect the safe area for the game content and extend only its black background. Gameplay rules unchanged; corrective screenshot required.

## 2026-09-30 - Native simulator build repairs

Added unsigned public macOS compile/startup verification and explicit bundle identity. Actual compiler results exposed a game callback colliding with SKScene.delegate, repaired by renaming it gameDelegate. The following build exposed an escaping Task capturing mutating App self in init; use existing singleton managers directly without accessing StateObject before installation. No physics, purchase or gameplay rule changes. Native result is recorded separately.

# Changelog

All notable changes to Molten Merge. The format follows Keep a Changelog;
entries are added per change. The VISION.md changelog mirrors these.

## [Unreleased]

### Added
- Batch 1 art wiring (authorized Dec 8 22:52 by Henry's delegation): the
  forge backdrop, glass jar, six tier orbs, burst shards, and drop guide
  are now the shipped art (10 PNGs in `Assets.xcassets`), replacing the
  procedural renderer for the Classic theme. App icon untouched.
  - Orb art is scaled per tier so the painted disc equals the physics
    diameter (the PNG discs grow 134 -> 240px); no additive glow layers
    under the art and no second specular dot, so the Job Zero readability
    tuning survives — the art carries its own light. Non-Classic themes
    (Sakura, Nebula, Molten Gold, Emberflare, Frostbite) stay procedural.
  - Glass jar anchors rim-to-mouth and inner-bottom-to-floor of the
    current jar geometry and sits behind the orbs, so the bright wall
    columns never cover a wall-adjacent orb. Shop jar tints apply as a
    color blend on the art jar.
  - Forge backdrop is cover-scaled with the furnace mouth behind the jar
    floor and a dim overlay (restored Forge pieces brighten it); shop
    backgrounds tint the same image instead of swapping it.
  - Merge bursts carry the prismatic shard starburst over the particle
    spray (normal blend, never additive). Drop guide is the dashed art.
  - Every art call site falls back to the procedural renderer when its
    asset is missing.
  - 10 new native acceptance checks pin the wiring (art loads, Classic
    orb is a single non-additive sprite, disc matches physics radius per
    tier, non-Classic stays procedural, jar geometry anchors, backdrop /
    guide / burst use the art).
- Known flaw, unchanged from the Batch 1 disclosure: tiers 1-3 are all
  warm orange-red swirls (mean hues 18/16/11 degrees), distinct mainly
  by ascending size, not hue. Flagged in the wiring evidence, not
  silently shipped.
- Look fix (ChatGPT design review §1, Dec 9): the Rush gameplay layout
  rebuilt per the review — jar 90-95% of screen width, 64-72% of height;
  compact top band (~96pt) with score/best, one status line, NEXT preview
  and smaller Forge/Settings buttons; the live hook strip (active quest +
  progress, Forge Rank + XP, streak, next unlock) in a fixed 36pt slot on
  the gameplay screen; brass/obsidian dropper claw above the jar holding
  the current orb and tracking the aim; foreground glass layer so orbs
  render between the rear jar and the frame (alpha 0.38); Shuffle/Swap/
  Bomb as wide buttons below the jar; tier strip (six tiers, Batch 1 art,
  true radii) at the bottom; permanent "Tap to drop" text removed.
  - Sizing correction (Henry, Dec 9: "balls might be too big"): tier radii
    20/27/35/44/54/65 -> 18/24/30/36/44/52, re-proportioned against the new
    jar so 15-20 orbs genuinely fit with planning room (a 23-orb pile
    stages below the danger line; a full jar holds ~28-30). Rendered
    diameters still equal physics diameters (one `radius` drives both).
    The Rescue deal was re-validated for the new jar + radii (same tiers,
    same lifts; clearances only widen). The tier strip and NEXT preview
    now render each tier at its true radius.
  - Banners fixed as a layout bug, not a clamp: big in-scene labels
    ("FORGE FIRED", "PRISM!", chain banners) are gone; merges show only
    the small "+points" popup in the scene, and every bigger event goes
    through one priority-ordered notification pill (Supernova > Prism >
    Forge activation > Chain HOT) in the HUD's fixed slot, combining
    simultaneous info ("SUPERNOVA · ×24 CHAIN"). No overlapping banners.
  - Screen shake is view-layer only (the SpriteView, ~0.4s, ±7pt) on
    Supernova/Prism, Reduce-Motion-gated; the scene no longer shakes
    anything and the physics world never moves. The old scene.shake()
    and the in-scene banner checks were replaced, not deleted: the
    shake checks now pin the gated view-layer shake
    (`reduced_motion_no_shake` at VM level, `lookfix_shake_is_view_layer_only`
    at scene level), and the banner checks now pin "no big labels in the
    world" + the single-slot notification.
  - 13 new native acceptance checks pin the look fix (jar proportions,
    dropper holds/follows aim, foreground glass layer, compact-only score
    popups, no big banners after a real Supernova, 23-orb test pile,
    view-layer-only shake, notification priority + Reduce Motion gating,
    live Supernova pill-not-banner); the shockwave neighbour moved
    60 -> 48pt and its threshold 20 -> 15 for the smaller Droplet radius
    (2.6 x 24 = 62.4 reach), and the chain staging now reads the scene's
    playLayout instead of hardcoded constants.
  - Follow-up fixes from the first look-fix CI runs (Dec 9, found by
    reading the real screenshots, not by the checks — the checks were
    green while the layout was wrong):
    - HUD stretch: the status line's vertical Spacers made the whole
      HUD flexible, so the ZStack's full-height proposal stretched it
      to fill the screen — the status line ("FORGE FIRED · ×2",
      "1:49", "TARGET FIRST PRISM") rendered mid-screen and the hook
      strip landed at the bottom, below the tier strip, partly cut
      off. The Spacers are gone (the line is a fixed child of the row,
      optically centered on the score value) and the HUD is pinned to
      its ideal height with `.fixedSize(vertical: true)`.
    - Test pile is now a settled heap, not a grid: the grid staged
      rows with vertical gaps, so on restore it collapsed, same-tier
      orbs met, and the Supernova shockwave cascaded it 23 -> 11
      visible — below the sizing correction's ~15 acceptance test.
      Every heap orb already rests on the floor or is nestled on two
      orbs below (raised 1pt, settling 1pt instead of 64pt), and no
      two same-tier orbs touch (new check
      `lookfix_test_pile_has_no_accidental_merges`). The first heap
      used an 8pt raise; the simultaneous 8pt drop jostled the dense
      pack into ~8 cascade merges (23 -> 13 visible, CI 48301450962),
      so the raise is 0pt — staged at the exact nestled points, nothing
      falls at all (the 1pt raise still lost ~6 orbs on settle alone,
      CI 48303676107 with no Supernova, and the loss shrank as the
      raise shrank, so the fall itself was the disturbance). The
      lattice runs at 60pt spacing (same-tier gaps 12pt droplets /
      24pt sparks): the 54pt lattice's 6pt droplet gaps still closed
      on settle, and the Supernova's chain heat cascaded it 23 -> 12
      in CI 48305271594 even with the pair merging cleanly in frame 1
      and the shockwave reaching no heap orb; the 60pt/1pt lattice also
      went 23 -> 12 (CI 48308699478), so the raise, not the spacing,
      was the remaining lever. The pile is now ABSOLUTE offsets from
      (jarLeft, floorY), not fractions: fractions of play height do NOT
      preserve nestled geometry (play height varies 493pt at 393x759
      to 592pt at 402x874, a 20% spread), so a fraction-exact pile at
      one size floats ~6pt per row at the other — the top orbs ~30pt
      high — falls on restore, and cascades 23 -> 11/12 (CI
      48305271594, 48308699478, 48311039398) no matter the raise
      (8/1/0pt) or spacing (54/60pt). The raise and spacing were never
      the lever; the fraction scaling was. Absolute offsets are
      scale-invariant (verified 393x759 + 402x874); the check places
      them directly and the hook converts absolute -> fractions for
      the live scene via playLayout. The pile holds no
      Prisms — two r52 Prisms cannot touch on the heap's surface (the
      nestled cap positions there are 110+pt apart) — so the
      --show-fired-forge hook adds the touching pair in mid-air above
      the heap (deeply overlapping, 57pt apart — the same 1.1 x r
      spacing debugAddTouchingPair uses; a barely-touching 99–102pt
      pair did not reliably fire didBegin, and in CI 48303676107 the
      unmerged Prisms fell onto the heap and caused ~6 merges while
      the Forge never fired). The pair was first staged at y 0.60,
      where the Supernova shockwave (135pt) cascaded the heap 23 ->
      15 in the CI 48298832195 screenshots; it now sits at y 0.70,
      71–102pt above the heap top, outside the shockwave's reach
      entirely. A tight heap
      staged as fractions is verified at 393x759, 390x844, and
      402x874; it does not survive the SE 375x667 size (anisotropic
      scaling vs fixed radii) and never has to — the pile is a test
      artifact staged only at those sizes.
    - Two acceptance checks fixed after CI run 48288487251 (199/201):
      `lookfix_dropper_holds_current_orb` searched for a direct child
      where the held orb is a grandchild (`//heldOrb`), and
      `reduced_motion_no_shake` expected +2 shakes where a Prism whose
      pill was suppressed by a Supernova pill still shakes (+3) —
      priority governs the notification slot, not the juice.

### Added
- Retention layer, Package C (MATCH 11-17 + earned jar tools):
  - Restore the Forge: six pieces (Furnace Mouth, Anvil, Bellows, Hanging
    Lantern, Crucible, Shard Chandelier) bought with Embers by Forge Rank;
    each piece brightens the furnace glow behind the jar during play.
  - Cosmetic unlock shop (Embers only): Ember/Frost jars, Ember Glow/Prism
    Hall backgrounds, Molten Gold orb skin; rank-gated, equipable, never
    real money, never gameplay. Event skins (Emberflare, Frostbite) are
    earned by completing their weekly event set, never bought.
  - Daily Challenge: one seeded run per day (same drops for everyone, UTC
    date seed), best-score-of-the-day, streak with a +100 Ember bonus every
    7th day, shareable daily card (never the seed).
  - Game Center friends-only leaderboard (no server board, no sign-in to
    play; sign-in only via an explicit tap) + shareable run results.
  - Weekly themed events (Ember Week / Frost Week by ISO week): three
    event quests each, playable inside the normal endless loop, completing
    the set unlocks the week's limited orb skin.
  - Achievements: 16 named feats paying Embers + XP once each.
  - Earned jar tools: Shuffle (first Star in a run), Swap (first Bloom),
    Bomb (Supernova only, rarest). At most one of each per run, never
    bought, board-state only — they never touch the score multiplier.
  - Harness fix: the CI screenshot loop now waits for the acceptance
    report to be rewritten after a --show-* launch (plus 2s for sheet
    presentation) instead of a fixed 4s sleep, so forge.png and
    gameover.png show the Forge sheet and the game-over TARGETS list.
- 39 new native acceptance checks (daily seed/streak, weekly rotation and
  event payout, shop/forge purchases and rank gates, jar tools at VM and
  scene level, achievements, Game Center offline safety, share text).
  Two Package B expectations were re-derived, not copied: a Supernova now
  also earns a Bomb, unlocking Toolbelt +25 and Prism Breaker +50, so the
  quest-block Supernova Embers move 130 -> 205 and the settle totals
  160/305 -> 235/380.

### Added
- Initial game: Suika-style physics merge puzzler (SwiftUI + SpriteKit, iOS 17+, portrait).
  - 6 merge tiers (Spark → Droplet → Orb → Bloom → Star → Prism), Prism+Prism supernova bonus.
  - Tap-to-drop with cooldown, next-piece preview, score + persisted best score.
  - Danger-line game over (~2s hold), combo multipliers with popup text.
  - Juice: merge particle bursts, screen shake-lite on big merges, haptics,
    synthesized SFX (drop/merge pitch-rises-with-tier/combo/game-over/resume).
  - Procedural molten-glass art: studio backdrop with furnace glow, glowing
    blobs with rim light + halo + specular, frosted-glass jar.
- Monetization built in from day one:
  - Google Mobile Ads via SPM (pinned 11.x): rewarded "Continue" (clears top 3
    rows, once per run), interstitial after game over (every 3rd, first 3 exempt).
  - StoreKit 2 StoreManager: Remove Ads $4.99 + Sakura/Nebula themes $1.99 each
    (non-consumables), transaction verification + finish, updates listener,
    AppStore.sync() restore, refund revocation.
  - Settings screen: live-price Remove Ads row, theme shop with skin previews,
    Restore Purchases, sound/haptics toggles, error alerts. No dead buttons.
  - PrivacyInfo.xcprivacy: Device ID for third-party advertising (tracking=false).
  - Generated AppIcon set (9 PNGs) via scripts/generate_icons.py.
- Release pipeline: deterministic pbxproj generator (tools/gen_pbxproj.py),
  apple-release.py signer, apple-release-check.py safety checks, and the
  out-of-repo workflow (~/workspace/your_files/moltenmerge-apple-release.yml)
  using the dedicated `app-store-release-moltenmerge` environment.

### Fixed
- AdsManager written against the verified GMA 11.x API surface
  (`present(fromRootViewController:...)`); the 11.x pin is enforced by the
  release check. (GMA 12.x renamed Swift labels and 13.x removed the GAD
  prefix — do not bump major without rewriting AdsManager.)


## September 30, 2026 - Independent source verification

Declared the app-scoped UserDefaults required-reason API (CA92.1), based on the app's actual preferences and local save calls. This does not certify App Store privacy answers or third-party SDK behavior. Final signed archive privacy reports and actual-device/network behavior remain release gates.

Versioned the previously missing release workflow with pinned actions, app-specific identity/environment, manual main-branch signing and upload disabled by default. Removed the incorrect requirement that workflows must stay outside GitHub. Signing environments/secrets, account budget and actual Mac builds remain unverified; nothing dispatched.

## December 7, 2026 - Gameplay recovery and correctness review

- Preserve a live run across geometry changes, pause Settings/background activity, and save a versioned local run for relaunch. Preserve best score when rejecting invalid run data.
- Guard Continue and ad presentations, fix first-three-game-overs exemption, reset combo state on Continue, and keep visual shake separate from physics.
- Revoke refunded StoreKit entitlements immediately, restore Classic selection, and disable unavailable store actions.
- Add accessible aim/drop controls, Settings label, reduced-motion handling, and native in-app regression checks with separate-process recovery.
- Preserve the approved icon master/catalog and the separate Catalyst branch. Native verification is pending; device, live billing/ads, signed privacy review, and store configuration remain external acceptance gates.

- Remove Ads retains the same once-per-run Continue, without an ad. This preserves the free core mechanic for owners; it does not add extra continues.
- Enforce production AdMob configuration before signing; source checks explicitly exclude device/billing/privacy acceptance.
- Harden overlapping interstitial callbacks and reconcile refunds by transaction identity so an old refund does not revoke a later repurchase.
- Native execution exposed a wall-clock-dependent cooldown test; use a controlled clock for boundary assertions while retaining the production monotonic clock and real-physics test.
- 2026-12-08: Prevent stale entitlement snapshots from overwriting newer per-product transaction updates; retain known revoked transaction IDs and add five native race regressions. Clarify current release/privacy documentation.
- 2026-12-08: Cache revoked transaction IDs across relaunch; add separate-process cache recovery and real ad early-exit callback checks without requesting ads.
- 2026-12-08: Apply cached refund exclusions to verified transaction redelivery as well as snapshots; test that a distinct repurchase remains valid.
- 2026-12-08: Record Muse's independent source-review closure and remaining Swift 6 migration/device/provider acceptance limits in `.ai/DISCOVERED_ISSUES.md`.
- 2026-12-08: Native run 48032674407 passed 51 integration + 4 relaunch checks. Screenshot review exposed wrapped Settings status and square preview edges; give theme text full row width with adaptive status layout and clip orb previews circularly. Visual recheck pending.

- 2026-12-08: Final app source ee1760d compiled in standard Intel run 48044384723; preserved reports pass 51 integration + 4 process-relaunch assertions. The native step hit its 25-minute limit before screenshots/final evidence, so visual acceptance remains blocked. The universal simulator executable contains arm64+x86_64; execution on both architectures is not claimed. Prior ARM run 48040616626 acquired no runner. No additional blind reruns; retain prior complete baseline 48032674407 and explicit device/provider/artistic gates.
