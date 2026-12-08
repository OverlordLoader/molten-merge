# Molten Merge

A Suika-style physics merge puzzler in the Molten universe. Tap to drop glowing
glass blobs into the jar — two identical blobs that touch merge into the next
tier, all the way up to the radiant **Prism**. Game over when the pile rests
above the dashed danger line for ~2 seconds.

- Native SwiftUI + SpriteKit, iOS 17+, portrait only, iPhone
- Bundle ID: `app.moltenmerge.game`
- Offline-capable, no sign-in, no analytics/tracking SDKs beyond AdMob
- All purchases via StoreKit 2 (no external billing or web links)

## How to play

1. Tap anywhere to drop the glowing blob at that position (it falls into the jar).
2. Two identical blobs that touch **merge** into the next tier with a burst:
   Spark → Droplet → Orb → Bloom → Star → **Prism**.
3. Merging two Prisms triggers a **SUPERNOVA** (+2500) — there is no tier 7.
4. Chain merges quickly for **combo multipliers** ("MERGE x3").
5. The run ends when the pile stays above the dashed red line for ~2 seconds.
6. On game over you can **Continue** once per run (watch an available rewarded
   ad; Remove Ads owners skip the ad) or **Play Again**. Continue clears the
   top 3 rows. Play Again is available offline.

## Project layout

```
MoltenMerge/                  # App target sources
  MoltenMergeApp.swift         # @main: wires StoreManager + AdsManager
  ContentView.swift            # Root view
  Info.plist                   # Display name, portrait, AdMob app ID
  PrivacyInfo.xcprivacy        # Device ID for third-party advertising (tracking=false)
  Assets.xcassets/             # AppIcon set + AccentColor + LaunchBackground
  Game/
    MergeModels.swift          # BlobTier (6 tiers), BlobTheme (3 skins), tuning
    MergeScene.swift           # SpriteKit physics: jar, drops, merges, danger line
    GlassRenderer.swift        # Procedural art: studio bg, glowing blobs, bursts
    Palette.swift              # Candy UI accent palette
    SoundManager.swift         # Synthesized SFX (no audio assets, offline-safe)
    Haptics.swift              # Haptic accents (user-toggleable)
    StoreManager.swift         # StoreKit 2: Remove Ads + 2 themes
    AdsManager.swift           # AdMob: rewarded Continue + interstitial
  Views/
    GameView.swift             # GameViewModel + HUD + SpriteKit host + blob previews
    GameOverView.swift         # Game-over overlay
    SettingsView.swift         # Premium shop, restore, preferences
MoltenMerge.xcodeproj/         # Generated — do not hand-edit
tools/gen_pbxproj.py           # Regenerates the .xcodeproj (deterministic)
scripts/
  generate_icons.py            # Regenerates the AppIcon set (PIL)
  apple-release.py             # Signs + validates a release on the macOS runner
  apple-release-check.py       # Pre-release safety checks (runs on ubuntu)
```

Regenerate the Xcode project after adding/removing source files:

```
python3 tools/gen_pbxproj.py
```

## Monetization setup

Monetization is built in from day one. The full game is free; revenue comes
from **Remove Ads** and two cosmetic **theme packs** (never pay-to-win).

### 1. App Store Connect — in-app purchases

Create these exact products under the `app.moltenmerge.game` app record:

| Product ID | Type | Price | Name |
|---|---|---|---|
| `app.moltenmerge.game.removeads` | Non-consumable | $4.99 | Remove Ads |
| `app.moltenmerge.game.theme.sakura` | Non-consumable | $1.99 | Sakura Theme |
| `app.moltenmerge.game.theme.nebula` | Non-consumable | $1.99 | Nebula Theme |

Product IDs must match **character-for-character** — the app looks them up by
these strings (`StoreManager`). Banking/tax agreements must be complete in
App Store Connect before IAPs can be sold.

### 2. AdMob

1. Create an AdMob account at apps.admob.com, add an **iOS app** for Molten Merge.
2. Create two ad units: one **Rewarded**, one **Interstitial**.
3. In `MoltenMerge/Game/AdsManager.swift`, replace the two
   `// TODO(Henry): replace with real AdMob IDs` constants with your unit IDs.
4. In `MoltenMerge/Info.plist`, replace the `GADApplicationIdentifier` test ID
   with your real AdMob **app ID**.

Debug builds use Google's official test IDs automatically (`#if DEBUG`).

### Ad behavior (by design)

- **Rewarded** — "Continue" on the game-over screen, once per run. Watching it
  clears the top 3 rows of blobs and resumes the run.
- **Interstitial** — after a game over only (shown when dismissing the game-over
  overlay), at most every 3rd game-over, never during the first 3 game-overs.
- **Remove Ads** owners never see any ad, immediately after purchase.
- Ads fail gracefully offline: gameplay is never blocked; loads retry silently.

### Privacy labels

`PrivacyInfo.xcprivacy` currently declares **Device ID** collected for
**Third-Party Advertising**, not linked to the user, tracking = false, and
app-scoped UserDefaults access (CA92.1). Reconcile this with the actual signed
archive, bundled SDK manifests and observed network behavior before completing
App Store Connect privacy answers. A source declaration is not a privacy audit.

## Release process

1. Review the versioned `.github/workflows/apple-release.yml`. Signing is a
   manual dispatch on `main`; pull-request runs execute source checks only.
2. Create the `app-store-release-moltenmerge` environment in the repo settings
   with secrets: `APPLE_DISTRIBUTION_P12_BASE64`,
   `APPLE_DISTRIBUTION_P12_PASSWORD`, `APPLE_PROFILE_BASE64`
   (App Store provisioning profile for `app.moltenmerge.game`),
   `APP_STORE_CONNECT_KEY_BASE64`.
3. Run `python3 scripts/apple-release-check.py --production`. Replace the
   sample AdMob app ID and two release ad-unit placeholders first. The workflow
   runs this production check before accessing signing material.
4. Trigger **workflow_dispatch** on `main` with a unique build number; set
   `upload: true` to push the validated .ipa to App Store Connect
   (validation always runs; submission for review is a manual step in
   App Store Connect).

## Review-safety notes

- Portrait only (`UISupportedInterfaceOrientations`), iOS 17+ floor.
- `ITSAppUsesNonExemptEncryption = false` (no custom crypto).
- No `http://` URLs, no external `open()` calls, no web links anywhere.
- No analytics/tracking SDK imports — the release check bans Firebase,
  AppTrackingTransparency, AdSupport, Facebook, Amplitude, Mixpanel
  (GoogleMobileAds is allow-listed as the ad network).
- Native compile and simulator checks run in `.github/workflows/ios-simulator.yml`.
  Read the actual reports for the reviewed revision; source checks alone do
  not establish native behavior or release readiness.



## Historical launch-review status (September 30, 2026)

The source and manual release workflow are now versioned in this repository. Earlier instructions to create the repository or manually upload a workflow from Muse's separate workspace are superseded. Signing stays manual, upload defaults to off, and no App Store submission has occurred.

Privacy declarations must be reconciled with the signed archive and actual SDK/server behavior. The absence of an ATT prompt does not prove the absence of tracking or collection. Do not copy a Device-ID-only declaration into App Store Connect as a complete audit. App-scoped UserDefaults access is declared using CA92.1. Native build, device, purchase and legal acceptance remain open.

## Official app icon

The approved artwork is stored in artwork/app-icon.png (1024 x 1024, opaque RGB PNG). The AppIcon catalog includes all eight iPhone size/scale entries and the App Store marketing icon. iOS applies the rounded corners.

Install Pillow and run python scripts/generate_icons.py to regenerate the icon sizes from the approved master. The generator preserves the artwork. A new app build is needed for the change to appear on devices or the App Store.

## Completion verification (December 8, 2026)

The current review branch adds local run recovery and pauses play while Settings or another app is active. A run is checkpointed after physics every two seconds and on background/settings/game-over transitions. Best scores and preferences remain separate; an invalid save is retained under a recovery key and the player receives a notice. A sudden process kill may lose the last two seconds. Relaunch resets combo and danger timing, not the pile or earned score.

Remove Ads owners retain the same one Continue per run without watching an ad. Other players can Continue once after earning an available rewarded ad. Play Again remains available when offline or ads fail.

Native verification: `python3 scripts/simulator-smoke.py` on macOS/Xcode compiles the real app, runs debug-only Swift/SpriteKit regression checks, terminates/relaunches the process, validates reports and survival, and captures the running game. It creates its own disposable simulator. Reports are in `simulator-output/`; this does not prove physical-device behavior, live ads or real purchases.

Source checks: `python scripts/apple-release-check.py`. Production configuration check: `python scripts/apple-release-check.py --production`. The production check currently fails on the sample AdMob app ID and placeholder release units. The signing workflow enforces it before touching signing material. Passing source checks never establishes production readiness.

The approved icon master, generator and catalog are unchanged. Current real App Store Connect products, AdMob setup, provisioning, signed-archive privacy behavior, sandbox purchase/restore/refund flows, and physical-device visual/audio/haptic acceptance still require direct verification. Earlier README references to manually uploading a workflow and an uncompiled first version are historical; both workflows are already versioned and older unsigned builds passed.

The original VISION remains an endless, offline-first glass-orb puzzle. The approved revision-2 icon is preserved. A gameplay concept was not recorded as approved: HEAT, Guild, Discovery Tome, crafting, levels and boosts from generated mockups are not accepted requirements. The current native checks do not certify broader artistic polish, animated effects, largest-font layouts or physical-device play.

Latest native evidence: [run 48044384723](https://github.com/OverlordLoader/molten-merge/actions/runs/48044384723), head `c20d13e`, app source `ee1760d`, built successfully and preserved all 51 integration + 4 relaunch checks as true. Its native step hit the 25-minute limit before screenshots/final evidence. Settings status wrapping and square orb-preview fixes therefore remain visually unverified. The simulator archive contains both arm64 and x86_64 slices; the latest execution used the standard Intel pool. The earlier [run 48032674407](https://github.com/OverlordLoader/molten-merge/actions/runs/48032674407) at `b51b15b` is the complete baseline with three reviewed screenshots. Neither result establishes full product or release completion.
