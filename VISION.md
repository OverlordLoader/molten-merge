# VISION.md — Molten Merge

## Vision

**Molten Merge** is the arcade corner of the Molten universe: a cozy, juicy
Suika-style physics merge puzzler. Tap to drop glowing glass blobs into the
furnace jar; identical blobs fuse into the next tier, climbing from humble
**Spark** to the radiant **Prism**. One more merge past Prism and the jar goes
supernova.

It should feel like playing with molten glass — warm, tactile, satisfying —
in 30-second bursts or 20-minute "one more run" sessions. The free game is the
whole game; money comes from players who love it enough to remove ads or dress
their blobs up, never from withholding gameplay.

## Philosophy

- **Free tier must be genuinely usable — help players first, then convert.**
  Every tier, every merge, combos, Continue-via-ad, and the full endless run
  are free forever. Monetization is Remove Ads ($4.99) and two cosmetic theme
  packs ($1.99 each). Nothing gameplay-affecting is ever sold.
- **No dark patterns.** No timers, no energy, no pay-to-win, no loot boxes.
  The rewarded ad is an explicit, opt-in Continue (once per run). The
  interstitial only appears after a game over, at most every 3rd one, never in
  the first 3.
- **Offline-first.** The game runs fully offline; ads fail gracefully and never
  block gameplay. No sign-in, no accounts.
- **Local gameplay data.** Best scores, settings and run snapshots stay on the
  device. Advertising uses Google Mobile Ads. The current privacy manifest is
  a declaration, not proof of SDK/server behavior; signed-archive and network
  review are required before App Store privacy answers are finalized.

## Pricing

| Product | Type | Price | Product ID |
|---|---|---|---|
| Remove Ads | Non-consumable | $4.99 | `app.moltenmerge.game.removeads` |
| Sakura Theme (cherry-blossom skins) | Non-consumable | $1.99 | `app.moltenmerge.game.theme.sakura` |
| Nebula Theme (cosmic skins) | Non-consumable | $1.99 | `app.moltenmerge.game.theme.nebula` |

All purchases are StoreKit 2 only — no external billing, no web links.

## Initial state (2026-09-29, historical)

- **Milestone 1 (gameplay) + monetization: built, not yet compiled.** 13 Swift
  sources, full game loop (drop → merge → combo → danger-line game over →
  Continue/Play Again), procedural molten-glass art, synthesized SFX, haptics,
  best-score persistence.
- Monetization wired end-to-end in code: AdMob (SPM, pinned 11.x — the API
  surface AdsManager was verified against via the 11.10.0 headers), StoreKit 2
  with the three product IDs above, Settings shop, privacy manifest, generated
  AppIcon set.
- Release pipeline ready: deterministic pbxproj generator, signing script,
  safety checks (all passing locally), out-of-repo workflow YAML awaiting
  Henry's upload.
- **Not yet done:** first compile (needs the macOS pipeline or Xcode — no Swift
  toolchain on this VM); App Store Connect IAP products; AdMob account + ad
  units + real IDs; provisioning profile for `app.moltenmerge.game`;
  `app-store-release-moltenmerge` environment secrets; banking/tax forms;
  TestFlight playtest; app preview video + submission (Henry).

## Conventions (for Henry and every AI tool working in this repo)

- **Review branches only — never merge to the default branch (`main`) without
  Henry.** Propose changes as branches/PRs; Henry merges.
- **No secrets in code.** AdMob IDs live behind `TODO(Henry)` markers; signing
  material only ever exists as GitHub environment secrets.
- **One purchase flow per platform.** iOS = StoreKit 2, always. No external
  billing links, no alternative payment paths.
- **Keep the GMA 11.x pin.** GMA 12.x renamed Swift API labels and 13.x removed
  the `GAD` prefix; `AdsManager.swift` is written against 11.x. The release
  check enforces the pin — bumping major requires rewriting AdsManager.
- **Regenerate, don't hand-edit**, `MoltenMerge.xcodeproj/project.pbxproj`
  (via `tools/gen_pbxproj.py`) and the AppIcon set (via
  `scripts/generate_icons.py`).
- **Update this file's changelog with every change**, and mirror entries in
  CHANGELOG.md.

## Changelog

- 2026-09-29: Repo created. Initial game + day-one monetization built
  (gameplay, art, SFX/haptics, AdMob, StoreKit 2 shop, privacy manifest,
  icons, release pipeline). Awaiting first compile on the macOS pipeline and
  Henry's App Store Connect / AdMob setup.


## September 30, 2026 - Independent source verification

Declared the app-scoped UserDefaults required-reason API (CA92.1), based on the app's actual preferences and local save calls. This does not certify App Store privacy answers or third-party SDK behavior. Final signed archive privacy reports and actual-device/network behavior remain release gates.

Versioned the previously missing release workflow with pinned actions, app-specific identity/environment, manual main-branch signing and upload disabled by default. Removed the incorrect requirement that workflows must stay outside GitHub. Signing environments/secrets, account budget and actual Mac builds remain unverified; nothing dispatched.

## October 2, 2026 - Review PR #1 merged

- 2026-10-02: PR #1 "fix: prepare native sources and privacy for launch review" merged to main - Launch review prep: native sources, privacy declarations, and official approved icons. Merge commit a82249cd6a3405070d981a27f6f42679c126b34e.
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
- 2026-12-08: Muse's final combined source review through 2b4687b closes the entitlement race and ad/refund test gaps with no hard blockers. Swift 6 delegate-isolation warnings remain migration debt under SWIFT_VERSION=5.0; tracked with external acceptance gates in `.ai/DISCOVERED_ISSUES.md`.
- 2026-12-08: Native run 48032674407 passed 51 integration + 4 relaunch checks. Screenshot review exposed wrapped Settings status and square preview edges; give theme text full row width with adaptive status layout and clip orb previews circularly. Visual recheck pending.

- 2026-12-08: Final app source ee1760d compiled in standard Intel run 48044384723; preserved reports pass 51 integration + 4 process-relaunch assertions. The native step hit its 25-minute limit before screenshots/final evidence, so visual acceptance remains blocked. The universal simulator executable contains arm64+x86_64; execution on both architectures is not claimed. Prior ARM run 48040616626 acquired no runner. No additional blind reruns; retain prior complete baseline 48032674407 and explicit device/provider/artistic gates.
