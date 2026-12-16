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

## Fall feel: Marble Flight (R02, supersedes the interim fix)

Henry, Dec 16 02:40: "when they fall, they slow down, they
don't actually fall smoothly like it would be a marble."
ChatGPT Revision 02 ("Marble Flight") was integrated adapted on
top of the interim damping fix; where they differ, R02 wins.

What R02 changed vs R01 and vs the interim fix:

- **Damping schedule** — same endpoints, now structural:
  `BlobNode.beginMarbleFlight()` (damping 0, precise collision,
  gravity on) at release and for drop-owned merge products;
  `finishMarbleFlight()` (pile damping 0.12 restored) inside
  first contact, guarded once. Plus the survivor rule: queued
  contacts resolve each surviving body independently, so a body
  whose partner was consumed by a merge never keeps 0 damping
  after its own contact.
- **Airborne scale REMOVED (supersedes r24 release continuity
  in the drop path — a deliberate ChatGPT-directed change, to
  be flagged in the pass-2 return).** R01 scaled the visual
  0.88→1.0 during the fall (75 ms trial / 160 ms production);
  the easing rim expansion read as slowing and mismatched the
  full-size collider. Now the grip→full transition completes in
  the LAST 35% of claw opening, pre-release (trial), and the
  production spawn is rigid at full scale. Flight art is rigid
  at constant diameter in both paths. The pre-release expansion
  still owes the pad-clearance visual check, especially Ruby.
- **Merge products rigid for drop-owned merges**: no
  0.97→1.05→1 elastic scale on products of the active drop's
  lineage (they begin their own marble flight); unowned/demo
  merges keep the old pop. Birth momentum stays damped
  inelastic; burst/glow stay at the contact point.
- **Shockwave exclusion**: the merge shockwave no longer
  impulses bodies still awaiting first contact (a synthetic
  upward/horizontal impulse was a genuine mid-flight brake).
  Contacted pile neighbours unchanged. Shuffle is explicitly
  exempt and trace-marked (`phase: "shuffle"`).
- **Telemetry**: `MarbleFlightSample` trace observer
  (`scene.marbleFlightTrace`, nil = zero collection on the
  normal path; buffered, no print/IO in the callback), sampled
  after physics and before contact mutation; the contact frame
  is marked and excluded from grading. This supersedes the
  interim hand-rolled velocity sampler, which was removed.
- **Evidence method**: falls are recorded at simulation speed
  1×; quarter-speed review replays the RECORDING at 0.25×. The
  scene speed is never set to 0.25 for evidence (the earlier
  frame-sequence capture now runs at 1×).

Gravity was NOT raised; restitution 0.1, friction 0.45 and the
settle threshold are unchanged.

**Fall-speed audit (re-checked under R02):** no position
tweens on the falling orb (the only release-time action was the
airborne scale, now removed); no velocity clamps on the falling
orb (per-frame loops read velocity only; writes exist only in
the fixture deal, the Quench drag, and post-contact merge
code); gravity is `MergeGame.baseGravity` (−12), scaled only
while chain heat burns (post-merge state).

**Acceptance:** `one_drop_fall_acceleration` (+ `_heavy`)
grades the exported traces per segment (drop × lineage depth):
pre-contact downward speed nondecreasing within 0.5 units, net
gain, damping 0, visual scale constant 1, per-frame
displacement growing, contactResolved at damping 0.12.
Scenarios: empty-jar Spark + Ruby × centre/edge columns ×5 per
feel, plus the populated centre cascade (two flights graded
separately). R02's analyzer (`analyze-flight.py`) runs on the
exported traces in the pass-2 package; its pacing verdict is
reported separately from the physics verdict. R02 regression
probes: `marble_release_rigid_no_air_damping`,
`marble_contact_restores_pile_damping`,
`marble_reduced_motion_same_flight`,
`marble_shockwave_does_not_brake_free_flight`,
`marble_contacted_neighbour_retains_shockwave`,
`marble_owned_product_starts_rigid_free_flight`.

Caveat (R02's own): the exact onboard cause of Henry's
observation is unconfirmed until the trace and Henry's eyes
agree; nothing here claims the feel is fixed — improving only.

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

## Measured results — CI run 49830165839 (2026-12-16, branch head)

Full native acceptance GREEN: **355/355 checks passed**, including every
`one_drop_*` and `marble_*` check and the retained r28 keys
(`tap_drop_mid_slide_*`, `tap_pending_cancelled_by_rejected_drop`).

- **Cascade (trial fixture):** Centre ×2 chain repeatable 5/5 attempts
  (`one_drop_center_cascade_repeatable_5`); Left 1 merge, Right seat-only,
  Crisp and Heavy. Frame-stamped trial log for the driven Centre drop:
  tap f55 → release f59 → contact f88 → fuse (Ember, chain 1) f88 →
  newborn contact f89 → chain fuse (Flame, chain 2) f89 → settle f97.
- **Cascade (production scene, real tap path):** Centre ×2 chain 5/5
  (`one_drop_production_center_cascade_5`), Left/Right proven. NOTE
  (as of this run): production cascade evidence is the acceptance
  assertions on scene state + the `one-drop-prod*` captures; the
  production log segment was not yet asserted against the trial
  log. That gap is closed by the log-parity follow-up below.
- **Pad clearance (measured):** `clearanceMargin` on the release log
  entries = **37.03 pt** for the held Spark (prong-tip inner edge to orb
  edge at the release frame, computed from prong pivot transforms).
  Release frame capture shows both pads visibly clear of the orb, prongs
  rotated about the hinge bearings, no penetration frame.
- **Marble flight (R02):** 62 trace segments analysed with
  `analyze-flight.py`: physics PASS 61, FAIL 0 (1 segment ungraded —
  the Centre newborn, born in contact with the Ember below: 0
  pre-contact samples, contact still resolved at pile damping 0.12).
  Impact speed on long falls 0 → 1230 pt/s, weakest per-step Δv +30.
  Pacing reported separately per protocol: median frame interval
  16.67 ms (nominal), max gap ~32 ms under CI load → pacing FAIL on
  the simulator; device pacing remains [U].
- **Ready coherence:** `one_drop_ready_coherence` passed — per-frame
  `oneDropReady` == `canAcceptDropRequest()` across a production drop
  cycle; rapid second tap at the ready-cue frame accepted exactly once.
- **20 consecutive drops** (mixed columns/feels) passed with exactly one
  first-contact event per drop and deduped cues.

## Production event-log parity (pass-2 follow-up, Dec 16)

Production drops now write the same frame-stamped event log as the
trial request machine. Contact / seat / fuse / chain / settle were
already shared code (firstContact, mergeBlobs, didSimulatePhysics)
and fired identically for production lineage orbs; the two
field-level breaks were in `productionDropBlob` itself, and both
are fixed without touching production gesture/tap behaviour, the
r28 keys, or the trial machine:

- The production `tap` (drop-request) entry carried `id: nil`;
  it now carries the serial the spawn takes (`dropSerial &+ 1` at
  emit time — the serial increments exactly once in the function,
  at the spawn), so tap / release / fall / contact / fuse / chain /
  settle for one production drop all read under one drop ID.
- The production `release` entry carried no `clearanceMargin`;
  it now stamps the measured pad clearance via
  `gripPadClearanceMargin`, the helper extracted from
  `commitRelease` so both paths run the identical computation
  (pad centres from prong pivot transforms, inner edge minus the
  released orb's edge). Production's orb edge is taken at scale 1
  (R02 rigid full-scale spawn), matching the trial's effective
  release scale.

Acceptance (NativeAcceptance, beside the production headline
checks): `one_drop_production_event_log_sequence` (a production
Centre drop's shared-vocabulary segment is exactly tap → release
→ fall → contact → fuse → contact → chain → settle, fuse at chain
depth 1, chain at depth 2, frames nondecreasing),
`one_drop_production_event_log_fields` (tap/release/fall/contact/
fuse/chain/settle share the one drop ID; contact depths [0, 1];
release carries a clearance margin; tap/release tier names agree),
and `one_drop_production_event_log_parity_with_trial` (the trial
and production Centre segments have identical event-name and
chain-depth sequences over the shared vocabulary, and the trial
release carries its margin too).

Behaviour differences that remain, named plainly:

- **Request-entry frame stamp:** the trial stamps `tap` at
  request time and the release later, on claw arrival; production
  stamps its single `tap` entry at the commit frame inside
  `productionDropBlob` (a deferred production tap fires there on
  arrival). The entry set and fields match; the stamp timing of
  that one entry differs because production has no request phase.
- **Phase-machine entries are trial-only:** `slide`, `ready`,
  and `cancel` describe the trial's opening/clearing/closing
  phases and its busy-reject requests. Production has no such
  phases (r28: prongs open as the orb drops), so it emits none of
  them; parity is asserted over the shared vocabulary only.
- **Clearance VALUE differs by pose:** the trial measures at
  full prong opening (37.03 pt for the held Spark in run
  49830165839); production measures at the same formula in the
  grip pose its release starts from, so its margin is smaller.
  Same field, same computation, different pose — by design.

## R02 vs R01 / r24 note

R02 supersedes the r24 release-continuity behaviour in the drop path:
the dropped orb no longer ease-scales 0.88 → 1.0 during the fall. The
grip → full-size transition now completes in the last 35% of claw
opening, pre-release; flight art is rigid at scale 1 (trace-verified:
`visualScale` constant 1.0 in every air sample). This is a deliberate
ChatGPT-directed change (Revision 02 "Marble Flight"), flagged in the
pass-2 return.
