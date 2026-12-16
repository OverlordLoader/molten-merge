# Molten Merge — ONE DROP (r32, ChatGPT native revision 01 integrated)

Status: **improving — Conditional GO, integration only.** Not locked,
not complete, not approved. The sequence is verified by CI
acceptance, not by feel. Nothing here has been played on glass.

## What this is

The One Drop sequence makes a single tap-to-drop read as one
continuous, physically honest action: tap → latch → prongs open
around their hinges → the held orb is released ONLY when prong-tip
clearance exceeds its radius → it detaches at zero velocity and
falls under native gravity → first contact plays exactly one cue
(seat if no merge, fuse if a merge) → a merge bursts and glows at
the CONTACT POINT → a newborn orb whose lineage continues into a
second merge plays the brighter chain cue. No scripted merges, no
teleports, no timeout merges: chains happen only because the
newborn physically falls and contacts.

## Provenance: ChatGPT native revision 01 (ZIP)

ChatGPT delivered full patched sources (MergeScene.swift,
GlassRenderer.swift, OneDropPresentation.swift, five WAV samples,
a unified patch, README with an event contract + native gate). The
ZIP was built against the r28 lane's *working copy*, not this
branch's committed base. Verified on disk:

- ZIP MergeScene base `c94c4546…` == r28 tip `2446d25`'s committed
  MergeScene (the molten-design-kit worktree carries the same
  bytes). It did NOT match this branch's spec-port MergeScene.
- ZIP GlassRenderer base `fa296f9b…` == this branch's base exactly.

Integration outcome:

| ZIP piece | How integrated |
| --- | --- |
| GlassRenderer.swift | **Verbatim file replacement** (base matched exactly). Adds `GlassRenderer.setClawOpening`, held-orb zPosition 23.5 → 21.5. One removal, see below. |
| OneDropPresentation.swift | **Verbatim new file** (audio bank, forge-plate style, trial model/controls types). |
| Sounds/od-{latch,fall,seat,fuse,chain}.wav | **Verbatim**, registered in Copy Bundle Resources (bundle root — the bank loads with no subdirectory). |
| MergeScene.swift delta | **Hand-ported** (27/32 patch hunks applied cleanly over the spec-port file; 5 hand-resolved: BlobNode contactTest line was already identical; drop region, didBegin, mergeBlobs pop, and the merge-sound line were rewritten semantically to ZIP behaviour). |
| OneDropTrialModel / OneDropTrialControls | **Not adopted as a second trial UI.** The branch's DEBUG `--show-one-drop` staging + overlay is the one trial implementation; it drives the ZIP scene machinery (request machine, feel enum, event log). The types ship in the verbatim file, unused by the overlay. |
| README "native gate" probe names | Adopted: `one_drop_exact_release_boundary`, `one_drop_heavy_cancel_before_release`, `one_drop_reduced_motion_release_only`, `one_drop_cancel_does_not_spawn` — implemented inside `MergeScene.regressionChecks`, adapted to trial scoping (the probe stages the trial first). |

### Rejected / not taken, with reasons

- **GlassRenderer texture-slot clawPlate branch**: the ZIP file
  drops the `clawPlate` texture-slot renderer branch. Verified
  safe: no `design-claw-plate` asset exists in Assets.xcassets, so
  the branch was unreachable in production. The `DesignTextureSlot`
  struct and its NativeAcceptance checks remain.
- **ZIP's retirement of r28 test keys** (`tap_drop_mid_slide_*`,
  `tap_pending_cancelled_by_rejected_drop`): NOT taken — see the
  conflict section below.
- **Spec-port pieces superseded by the ZIP** (removed in the named
  reconciliation commit `daa8765`): the struct `DropFeel` with
  gravityScale per-frame force, the timer/clearance adapter
  (`hasReleaseClearance`/`beginOneDropRelease`), the
  `settlePending` squash system, UserDefaults feel persistence.
  SoundManager's pass-1 work (chain-step pitch lift, `.seat` cue,
  tone amplitude, test hooks) is retained as the no-bank fallback
  path; the scene prefers the WAV bank when wired.

## ⚠ CONFLICT: r28 production tap contract vs ZIP request machine

The ZIP changes the production tap contract: its request state
machine REJECTS taps while a drop is busy and permits a single
release, and it retires r28's reviewed regression keys
(`tap_drop_mid_slide_*`, `tap_pending_cancelled_by_rejected_drop`).
r28's contract — reviewed and locked by the design-kit lane — is
that a mid-slide tap RETARGETS the pending drop and a rejected
second drop CANCELS the pending one.

**Resolution (parent rule 3):** the ZIP busy-reject +
single-release machine is scoped to the One Drop trial via
`oneDropTrialActive` (set by `stageOneDropTrial()`, cleared by
`reset()`). `tapDrop(atX:)` / `dropBlob(atX:)` dispatch: trial →
ZIP `requestDrop`/`dropBlob` machine; production → the r28 bodies,
preserved verbatim as `productionTapDrop` / `productionDropBlob`,
with all r28 regression keys intact. Production drops still tag
lineage, emit frame events, use precise first-contact collision,
and take prong durations from the active `DropFeel`, so the
contact/lineage/cue machinery is shared — only the request policy
differs. **This divergence must be flagged to ChatGPT in pass 2:**
if the busy-reject policy is meant to become the production
contract, that is a deliberate r28-contract change, not a port
detail.

## Event contract (frame-stamped)

Every drop transaction appends `DropEventLogEntry` rows stamped
with `scene.oneDropFrame` (incremented once per `update`):

| event | when | fields |
| --- | --- | --- |
| `tap` | request accepted (trial) or tap dispatched (production) | dropID, x |
| `release` | orb detached at clearance, zero velocity | dropID, x |
| `fall` | first frame of free fall | dropID |
| `contact` | falling/newborn orb's first contact (queued from didBegin, flushed in didSimulatePhysics) | dropID, chainDepth (lineage depth), point |
| `seat` | first contact produced NO merge | dropID, tier |
| `fuse` | a merge happened | tiers (result tier), chainDepth |
| `chain` | merge whose lineage parent depth ≥ 1 within the chain window | tiers, chainDepth ≥ 2 |
| `cancel` | request cancelled before release (trial) | dropID |

Cue routing: with the WAV bank wired (`scene.oneDropAudio` set by
the host only when `bank.allSamplesLoaded`), latch/fall/seat/
fuse/chain play the bank samples; seat and fuse are mutually
exclusive per first contact (fuse wins); Prism, Supernova and heat
cues always stay on SoundManager. Without the bank, the same emits
fall back to SoundManager tones (`.drop`, `.seat`, `.merge` with
chain-step pitch lift 1 + 0.12·min(step−1, 4)).

## DropFeel (ZIP enum, native gravity — no gravityScale)

| feel | prong opening | regrip (close) | clearance hold |
| --- | --- | --- | --- |
| A · Crisp | 95 ms | 150 ms | 95 ms |
| B · Heavy | 145 ms | 205 ms | 125 ms |

Fall duration is physics/geometry only (native SpriteKit gravity,
detach at rest). Default Crisp; Heavy remains the presentation
candidate pending human 20-drop review. The trial overlay's A/B
buttons and Replay use the Kit 01 forge-plate style
(`OneDropForgePlateStyle`, pressed = +3 pt over 70 ms in the ZIP
style; the SwiftUI tool plates' `KitPressStyle` adds the pass-1
+2 pt / 70 ms dip and used-plate saturation 0.55 / brightness 0.8);
Replay's disabled state binds to `scene.oneDropReady` via
`oneDropAvailabilityChanged`.

## Plate-state inventory (Conflict 4 — verified in the asset catalog)

Verified against `MoltenMerge/Assets.xcassets` and
`KitLayout.toolPlateID` on this branch. Per theme
(classic / gold / frost), per tool (shuffle / swap / bomb), the
catalog contains EXACTLY two painted plates:

| state | painted asset | how it renders in-game today |
| --- | --- | --- |
| ready (rest) | `kit-<theme>-tool_<tool>_ready` (285×181 px; swap 281×181) | painted asset, unmodified |
| locked | `kit-<theme>-tool_<tool>_locked` (same size) | painted asset, unmodified |
| used | — none — | reuses the painted `_locked` asset (`toolPlateID` maps used → `_locked`) |
| pressed | — none — | painted `_ready` asset + RUNTIME TRANSFORM: `KitPressStyle` translates +2 pt over 70 ms (tool row); the ZIP `OneDropForgePlateStyle` translates +3 pt over 80 ms and darkens via a black overlay at 18% |
| disabled | — none — | no painted disabled plate exists. In the live tool row, "unavailable" is expressed by the painted `_locked` asset, not a transform. Where a SwiftUI `.disabled` is applied to a ready plate (the trial Replay), the ZIP style desaturates it with a `.saturation(0.25)` + darkening RUNTIME TRANSFORM over the `_ready`/`_swap` plate |
| drop button | — none — | no dedicated drop-button plate exists in Kit 01; the trial's Replay borrows the `tool_swap` plate |

Plainly: pressed and disabled are transforms layered on painted
plates, NOT painted states. The One-Drop.html exemplar's button
is CSS and satisfies nothing here (Conflict 4).

### Painted-slot specs for the missing states (gap — art owed)

New imagesets, same canvas and registration as the existing
plates (285×181 px @1x, swap 281×181, transparent background,
identical anchor/centre so states swap without a positional
jump), named `kit-<theme>-tool_<tool>_pressed` and
`kit-<theme>-tool_<tool>_disabled`, for all 3 tools × 3 themes
(18 imagesets):

- **pressed**: the ready plate's brass frame and icon, rendered
  as physically depressed — top face shifted 2 pt toward the
  viewer's lower edge with the near rim shadow deepened and the
  far rim highlight compressed (matching the +2 pt runtime dip it
  replaces), icon unchanged, no new materials: same brass, same
  obsidian pad, same theme tint (classic brass / gold / frost).
- **disabled**: the ready plate desaturated toward the locked
  plate's value range but KEEPING the ready icon legible (the
  locked plate's crossed/blank treatment must not be reused —
  disabled means "earned but unavailable right now", distinct
  from locked "not earned" and used "spent"), fastener heads
  dulled, no glow.
- Registration rule: pixel-identical bounding box and icon
  centre to `_ready`; only shading/relief changes. When these
  land, `toolPlateID` gains `_pressed`/`_disabled` mappings and
  the runtime transforms retire.

Until then the missing painted states are a NAMED GAP: pressed
and disabled ship as transforms, never as gradient/CSS
lookalikes.

## Trial fixture

Left = [Spark], Centre = [Ember bottom, Spark top], Right =
[Ember], held = Spark. Columns sit at the jar interior sixths
(centres 1/6, 3/6, 5/6) so each drop lands in its own column.
Centre drop chains ×2 physically: Spark+Spark → Ember, the newborn
falls onto the Ember below → Flame. Fixture orbs carry no lineage
and no first-contact flags, so the log attributes every contact to
the dropped orb's transaction.

## Acceptance (`one_drop_*`, NativeAcceptance + scene probes)

Fixture tiers; centre cascade merges == 2 with a Flame in the
centre column; left merges == 1, no Flame; right merges == 0; feel
toggle values (95/150/95 vs 145/205/125); chain cue recorded in the
event log (fuse at depth 1, chain at depth 2); first-contact flags
fully consumed after settle; NO seat event on merge drops; exactly
one seat event and no fuse/chain on the right drop; heavy profile
values + heavy centre drop still chains ×2; 20 consecutive drops —
20 `tap` entries, 20 first-contact entries with 20 distinct
dropIDs, no stuck fall; ZIP probes: exact release boundary (no
release one frame before clearance time, release at/after),
heavy cancel before release (no spawn), reduced-motion release
only, cancel does not spawn. The full log is written to
`one-drop-event-log.json` in the smoke artifacts.

## Fall feel: the marble fix (Henry Dec 16 02:40)

Henry, playing the web playtest: "when they fall, they slow
down, they don't actually fall smoothly like it would be a
marble." The same defect was in native: `BlobNode` set
`physicsBody.linearDamping = 0.12`, and SpriteKit damping decays
velocity every step, so acceleration flattened as the fall went
on instead of growing monotonically.

**Before → after:** with damping 0.12 the falling orb's
acceleration decayed ~11% per second (e^(−0.12t)) and over the
~1 s full-height fall it reached only ≈94% of the undamped
impact speed — visibly, it stopped accelerating. Now the falling
orb flies with `linearDamping = 0` from release until its first
contact, where 0.12 is restored so pile settle behaviour
(friction 0.45, restitution 0.1, sleep) is unchanged. Applied at
both spawn sites (`commitRelease`, `productionDropBlob`); the
restore rides the existing first-contact hook. Newborn orbs from
merges are born at contact and keep 0.12 from birth; fixture
orbs unchanged. Gravity, restitution and friction values were
NOT changed.

**Fall-speed audit (everything else that could eat the fall):**

- Position tweens on the falling orb: NONE. The only SKAction at
  release scales the visual child (grip-scale settle); the body
  is physics-driven from the spawn frame.
- Velocity clamps: NONE on the falling orb. The per-frame blob
  loops in `update()`/`didSimulatePhysics` only READ velocity
  (danger proximity, settle detection). Velocity writes exist
  only in the density-fixture deal (zeroing staged orbs), the
  Quench drag (a held orb, not a falling one), and merge-time
  code (shockwave impulses and the newborn's damped parent
  momentum — all post-contact by construction).
- Gravity: `physicsWorld.gravity` is `MergeGame.baseGravity`
  (−12, ≈1200 pt/s²), scaled upward only while chain heat burns
  (a post-merge state; a fresh drop falls at base gravity).
- Angular damping: present on bodies but irrelevant to the
  vertical fall read; untouched.

**Evidence:** `one_drop_fall_acceleration` (+ `_heavy`) in
NativeAcceptance — the scene samples the falling orb's
(frame, vy, y) every frame from release to first contact in an
empty production lane; the check asserts |vy| monotonically
non-decreasing (≤1% per-step epsilon) and impact speed ≥ 90% of
√(2·g·distance). The full series for both feels is written to
`fall-velocity.json` in the pass-2 package.

## Honest unverified list

- The ZIP code was never compiled or run natively by ChatGPT; this
  branch's CI is the first native build of the integrated result.
- Quarter-speed / frame-step feel review: not done (needs a human
  or a frame-stepping harness; acceptance asserts frame stamps,
  not feel).
- Audio latency and the WAV bank's perceived levels: unverified —
  simulator acceptance asserts event/cue bookkeeping, not sound.
- Reduced Motion in the trial follows the ZIP probe (release
  still gated); the exemplar's instant-resolve variant is not
  implemented.
- No device/glass check. "Getting there" only.
