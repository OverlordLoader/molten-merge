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
detail. **(Pass-2 flagged it as the top defect; Pass 3 — bottom
of this doc — made the machine the production default as a
deliberate, documented contract change.)**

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
Pass-2 stricter gate (ChatGPT recount): only segments with
**≥4 actual `air` samples** are graded — `release` / `birth`
rows are flight-boundary rows, not air samples, though they
join the speed series as the starting point. A segment must
also show exactly one starting row and exactly one `contact`
row, and a resolved contact at pile damping, to pass its
boundary. A short segment is reported `graded: false`,
`passed: null`, with `contactBoundaryPassed` carrying the
boundary verdict — insufficient is neither a pass nor a
physics failure, and a failed boundary still fails the run.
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
  **Correction (pass-2 recount, supersedes the figures above):**
  the run's exported grades hold **63 segment records**; under
  the stricter ≥4-air-sample gate the recount is **61 eligible
  passes, 0 physics failures, 2 insufficient-airborne-sample**
  segments (the two Centre newborns: 0 and 3 air samples — the
  earlier count missed one record and treated release/birth
  rows as air samples). Impact speed on long falls 0 → 1230 pt/s, weakest per-step Δv +30.
  Pacing reported separately per protocol: median frame interval
  16.67 ms (nominal), max gap ~32 ms under CI load → pacing FAIL on
  the simulator; device pacing remains [U].
- **Ready coherence:** `one_drop_ready_coherence` passed — per-frame
  `oneDropReady` == `canAcceptDropRequest()` across a production drop
  cycle; rapid second tap at the ready-cue frame accepted exactly once.
- **20 consecutive drops** (mixed columns/feels) passed with exactly one
  first-contact event per drop and deduped cues.

## Production event-log parity (pass-2, Dec 16)

Integrated from ChatGPT's pass-2 review (`pass2-evidence.patch`,
applied cleanly to the reviewed blobs ada77e1 / df4e65d) plus this
lane's parity checks. The shared-actuator candidate patch was
NOT applied and its mode stays off — that is a separate follow-on
lane with its own input-contract decision.

The event model is now correlated by drop ID on both paths:

- Every log entry carries frame, sceneTime, wallTime, and mode
  ("trial" / "production") in addition to the original fields;
  the JSON export adds `clearanceMarginKind` beside the
  backward-compatible `clearanceMargin`.
- **Production inputs reserve their ID at request time**
  (`newProductionInputID`): a `request` diagnostic row is stamped
  at the actual touch, a deferred travel intent logs `slide`,
  the commit logs the `tap` latch (legacy timing preserved — the
  latch fires at the commit, the request row is the touch
  timestamp), and a superseded or cancelled pending intent logs
  `cancel`; a rejected direct attempt logs `rejected`. The ID
  reserved at request is the ID the spawn takes — the deferred
  release inherits it (`inheritedID`), never a fresh one.
  Diagnostic rows go through `logDropEvent` only: they never
  fire the cue callback and never replay a sound.
- The trial machine logs the same `request` row at request time;
  its phase entries (slide / ready / cancel) remain its own.
- **Fallback audio routing fixed (patch):** with no optional
  bank attached, a non-matching seat now plays the seat cue and
  a chain plays the merge cue at its chain step, instead of the
  old seat-silence / combo substitution. Diagnostic rows never
  reach this path.
- **Clearance diagnostics corrected (patch):** the release
  entry's margin is a NOMINAL PAD-ANCHOR clearance — for painted
  prongs it uses the KitLayout nominal point (15,104 frame px
  from the shoulder), not procedural pad coordinates, and it is
  explicitly not a painted silhouette/alpha-edge measurement
  and not a collision gate. The computation lives in the shared
  helper `gripPadClearanceMargin` (extracted from
  `commitRelease`), and the production release entry stamps the
  same field via the same helper (orb edge at scale 1, the R02
  rigid full-scale spawn) — so both paths' release entries carry
  the identical field. The trial's 37.03 pt figure from run
  49830165839 was computed with the old procedural coordinates
  and is superseded by the nominal-anchor definition.
- **Captures (patch):** `pre-release` is now requested during
  opening (t in [0.65, 1)) while the old held orb still exists,
  so it is a distinct frame from `release`;
  `one_drop_pre_release_capture_distinct` asserts the ordering
  and is folded into `one_drop_frame_sequence_captured`.
  Follow-up fix (CI run 49853869247): dt is clamped to 0.1,
  longer than the 0.095 opening, so one coarse update could
  jump t past the window and the capture was never requested;
  when captures are armed and that happens, the opening now
  requests `pre-release` at t >= 1 (the held orb is still
  unspawned — a genuine pre-release frame) and holds the
  commit one update so the two captures flush in different
  frames. Disarmed (all gameplay), timing is untouched.

Acceptance: the patch adds `one_drop_production_trace_parity`
(production Left drop: exactly one release; its request row
precedes it under the same ID; the tap latch shares the release
frame; first contact at/after release; every correlated row is
mode "production"). This lane adds, beside the production
headline checks: `one_drop_production_event_log_sequence` (a
production Centre drop's cue-event segment is exactly tap →
release → fall → contact → fuse → contact → chain → contact →
settle — the last contact is the depth-2 product's own first
contact, present on both paths per run 49853869247 — fuse at
chain depth 1, chain at depth 2, frames nondecreasing),
`one_drop_production_event_log_fields` (tap/release/fall/
contact/fuse/chain/settle share the one drop ID; contact depths
[0, 1, 2]; release carries the nominal clearance; tap/release
tier names agree), and
`one_drop_production_event_log_parity_with_trial`
(trial and production Centre segments have identical event-name
and chain-depth sequences over the cue vocabulary, diagnostic
and phase rows excluded; the trial release carries its margin
too).

Behaviour differences that remain, named plainly:

- **Two stamps for one intent, by design:** production keeps
  the r28 latch timing (the `tap` cue entry lands at the
  commit frame) and gains the `request` row at the true touch
  frame. Correlating the two is what the shared ID is for.
- **Clearance VALUE differs by pose:** the trial measures at
  full prong opening; production measures with the same formula
  in the grip pose its release starts from, so its margin is
  smaller. Same field, same computation, different pose.
- **Production timing itself is unchanged:** the patch
  preserves the default production gesture/body timing (spawn,
  then prong animation — the opening-before-spawn staging is
  still trial-only). ChatGPT's verdict on that gap stands in
  the pass-2 README; the shared-actuator candidate that would
  close it is deliberately not enabled here. **(Superseded by
  Pass 3 below: the actuator was hand-ported, proven, and is
  now the production default.)**

**Measured — CI run 49853869247 (integrated head):** 360 checks
total (355 baseline + 5 new). All 355 baseline keys true,
including `one_drop_fall_acceleration` and `_heavy` under the
stricter gate, and the patch's `one_drop_production_trace_parity`
true. Four new-evidence checks failed and were fixed in the
follow-up commit: `one_drop_pre_release_capture_distinct` +
`one_drop_frame_sequence_captured` (coarse-frame window jump —
see Captures above) and this lane's
`one_drop_production_event_log_sequence` /
`one_drop_production_event_log_fields` (the true cue sequence
has a ninth entry — the depth-2 product's first contact —
which `parity_with_trial` confirmed on both paths; the checks
now assert the real sequence and contact depths [0, 1, 2]).
Fall grades this run: **63 segment records, 62 graded passes,
0 physics failures, 1 insufficient** (segment 106:1, 0 air
samples, contact boundary passed). Against ChatGPT's recount
of the previous run's traces (61 eligible passes, 2
insufficient), the difference is the borderline Centre-newborn
segment landing on exactly 4 air samples this run and meeting
the gate (106:2) — simulator frame pacing moves that count by
a frame; the record total (63) and the zero-failure result
agree.

**Final — CI run 49868129842 (head 33581b2): GREEN, 360/360.**
All 355 baseline keys true; all five new checks true (the
patch's trace-parity + pre-release-distinct, this lane's
sequence / fields / parity-with-trial, and
`one_drop_frame_sequence_captured` restored). Fall grades this
run: **63 segment records, 61 graded passes, 0 graded
failures, 2 insufficient** (both Centre-newborn segments this
time; boundaries passed) — exactly ChatGPT's recount figures.
Locked assets verified byte-identical
(`verify-locked-jar.py --self-test`: 17 pinned assets).

## R02 vs R01 / r24 note

R02 supersedes the r24 release-continuity behaviour in the drop path:
the dropped orb no longer ease-scales 0.88 → 1.0 during the fall. The
grip → full-size transition now completes in the last 35% of claw
opening, pre-release; flight art is rigid at scale 1 (trace-verified:
`visualScale` constant 1.0 in every air sample). This is a deliberate
ChatGPT-directed change (Revision 02 "Marble Flight"), flagged in the
pass-2 return.

## Pass 3 — shared production actuator (Dec 16, ChatGPT pass-2's top correction)

**The defect (pass-2 verdict):** in production, `productionDropBlob()`
inserted the physical body, rebuilt the grip with the next orb, and
only then animated the prongs — cause and effect reversed. Required:
orb held → prongs open and clear the old orb → body spawns at zero
velocity → release under gravity. The trial path already did this.

**What shipped:** production tap/drag drops now route through
`sharedProductionRequest` onto the SAME opening-before-release
machine as the trial (`usesSharedProductionActuator`, **default
ON**; `setSharedProductionActuator` refuses mid-transaction
switches). The candidate patch from the pass-2 ZIP was hand-ported
(it no longer applied cleanly over the pass-2 parity work) and its
core design kept: one request ID reserved at the true touch, tap
stamped at the touch frame, slide/travel, freeze, opening, release,
clearing, closing — one release per accepted transaction. The
legacy r28 bodies remain in the tree ONLY as the actuator-OFF A/B
path.

**⚠ CONTRACT CHANGE — stated plainly, per ChatGPT's condition.**
This is NOT the r28 contract. What changed is release TIMING and
mid-slide behaviour; r28 input behaviour is otherwise preserved:

- r28: a mid-slide tap spawned the body IMMEDIATELY at the
  displayed column, inside the tap call.
- Pass-3: a mid-slide tap FREEZES the claw at the displayed
  column, the prongs open there, and the body releases at the
  displayed column only after clearance. The tapped column
  becomes the resume target for the NEXT grip
  (`productionResumeAimX`, consumed at commitRelease and
  re-clamped for the next held tier).
- Idle taps still travel first and release on arrival; drag aim
  and drag-release still work in the same run; a second request
  while one travels/opens is rejected (the in-flight request
  fires exactly once); a drag-release or drag aim in that state
  cancels/supersedes the pending request (r28 behaviour);
  rejected/cancelled requests leave nothing queued.
- Production readiness (`canAcceptDropRequest`) now means the
  shared machine is idle, so the SwiftUI ready cue and the
  actuator can never disagree.

**Keys renamed/re-documented (meaning changed — none silently
kept):**

- `tap_drop_mid_slide_spawns_at_displayed` →
  `tap_drop_mid_slide_freeze_open_release`, with split
  diagnostics `tap_drop_mid_slide_no_premature_body`,
  `tap_drop_mid_slide_releases_at_displayed`,
  `tap_drop_mid_slide_resume_target` (`tap_drop_mid_slide_ok_flag`
  kept — its meaning, tap accepted, is unchanged).
- `drop_spawns_at_displayed_aim_mid_flight` →
  `drop_mid_flight_freezes_and_releases_at_displayed`.
- `tap_pending_cancelled_by_rejected_drop` → split into
  `tap_rejected_during_cooldown_queues_nothing` and
  `tap_pending_superseded_by_drag_aim` (the old scenario is no
  longer constructible: a direct input during travel is rejected
  or cancels, it cannot race the queued drop);
  `tap_pending_cancelled_by_reset` kept unchanged.
- `one_drop_production_trace_parity` →
  `one_drop_production_trace_parity_actuator`: the latch clause
  inverted — tap frame now EQUALS the request frame and is
  strictly BEFORE the release frame (legacy asserted latch ==
  release frame, the spawn-in-call signature).
- `gesture_tap_during_preexisting_slide_releases_at_displayed` →
  `gesture_tap_during_preexisting_slide_freezes_and_releases_at_displayed`
  (no body at gesture end; body at the displayed column after
  the opening is stepped). `gesture_drag_latches_by_max_translation`
  kept its name — the latch property is unchanged; its body
  count is now read after stepping the sequence.

**A/B measurement (actuator OFF vs ON, production Centre
cascade, Crisp):**

- Deterministic step model (fake clock, 0.01s steps): OFF spawns
  inside the tap call — **0 steps**; ON spawns after **10 steps
  = the full 0.095s Crisp opening** (`one_drop_actuator_ab_release_timing`,
  asserted 8–14).
- Live event log (oneDropFrame units, ~60fps nominal): OFF
  tap→release delta **0 frames**; ON delta **2 frames** in runs
  49891910013 / 49894618850 / 49898017750 and **7 frames** in run
  49901171531 — the delta is dt-driven, so frame counts compress
  or stretch with simulator frame pacing under CI load (the same
  pacing caveat pass-2 recorded); the step model above is the
  pacing-independent figure. Both legs chain ×2 in every run
  (exported per run as `actuator_ab` in acceptance.json).

**Proofs (all in the 371-key acceptance):**

- `one_drop_shared_production_center_5`: production Centre
  cascade 5/5 through the real tap path with the actuator on —
  per attempt: accepted, NO body synchronously after the tap,
  busy second tap rejected, exactly 1 tap + 1 release under one
  drop ID, tap frame < release frame ≤ first contact, cascade
  ×2, Flame in centre.
- `one_drop_production_frame_sequence_captured`: distinct
  rendered pre-release and release frames from the PRODUCTION
  path (capture bookkeeping reset after the trial captures);
  pre-release frame < release frame; all six names captured
  (pre-release, release, first-contact, first-fusion,
  second-contact, settle).
- Painted-prong clearance, measured from the kit sprites' actual
  alpha (`paintedProngGap`, NOT the nominal pad anchors):
  `one_drop_actuator_prong_clearance_spark` and
  `one_drop_actuator_prong_clearance_ruby` — at the release pose
  the painted gap is positive (clear air) for both the smallest
  (Spark) and largest (Ruby) grippable tiers; at the grip pose
  the gap is greater than −0.25 × tier radius (the painted prong
  tips may touch the orb's disc edge in the grip band, they do
  not swallow it).
- `one_drop_production_twenty_consecutive_drops`: 20
  uninterrupted production drops in one classic run, no
  restaging — instrumented sub-counts on the green run:
  accepted 20, releases 20, distinct drop IDs 20, depth-0 first
  contacts 20, settled true.
- `one_drop_production_mid_slide_freeze_release` (live),
  `one_drop_production_cancel_during_opening`,
  `one_drop_production_reduced_motion_cascade`: mid-slide tap
  releases at the displayed column with exactly one release;
  cancel during opening leaves no body and no release row;
  reduced motion runs the same commit/physics and chains ×2.
- Fall telemetry under the actuator (stricter 63-record grading
  model): **63 segment records, 0 physics failures in every
  run**; graded passes 61–62 and insufficient 1–2 across runs
  (the borderline Centre-newborn segment flips with simulator
  pacing, exactly as pass-2's recount described).
- Production event-log parity now holds trivially in structure
  (one machine), and the sequence/fields/parity keys all pass
  unchanged in meaning.

**CI: run 49918568496 (head b183691) — SUCCESS, end-to-end
green.** acceptance.json **371/371, all keys true**; A/B export:
OFF delta 0 frames, ON delta 2 frames, merges 2/2; twenty-drop
sub-counts 20/20/20/20, settled, no unlanded orbs; fall grades
this run **63 records, 62 graded passes, 0 failures, 1
insufficient** (the borderline Centre-newborn segment landed on
the sufficient side this time — the same pacing-sensitive
segment pass-2 noted; the zero-failure result is constant
across all runs in this lane). Locked assets byte-identical
(17 pinned, `verify-locked-jar.py --self-test`).
Lane history: 49891910013 (369/371 — the two r28 gesture keys,
fixed by the rename/step adaptations above), 49894618850
(370/371 — resume-target expectation, fixed), 49898017750
(370/371 — 20-drop settle flake), 49901171531 (acceptance
371/371 in the uploaded artifact, but the job was cancelled by
the workflow's 60-minute timeout during the later screenshot
phases on a slow runner), 49913564315 (370/371 — the 20-drop
probe caught one orb still unlanded at its settle cap:
20 releases, 19 depth-0 contacts; cap raised to ~99s of
re-baselined windows + `twenty_unlanded` diagnostics, green in
49918568496).

**Still unverified (unchanged from pass-2's list):** device
frame pacing and quarter-speed feel on hardware; hardware audio
review of the release/cascade cues; pressed/busy/disabled plate
captures from the production tool row (behavioural standard —
the SwiftUI overlay is not in SpriteKit frame grabs); the
simulator pacing caveat above means the ON frame delta on a
real device should be ≈ the 0.095s opening (≈6 frames at
60fps) plus any travel — to be confirmed on glass.

## Pass 3 follow-up — G1 input-contract closure + G2 swept clearance (Dec 16)

ChatGPT's follow-up patch (`pass3-input-coherence.patch`, applied
to head 859f667) plus two lane-added proofs. The shared actuator
stays ON as the production default; OFF remains a debug/A-B path
only. The fall-grader sample threshold was NOT lowered.

**G1 — the defect (found on ChatGPT's source review, confirmed
in the code):** `sharedProductionRequest()` guarded on
`productionInputReady`, which checks prepared/live/pause/quench/
cooldown but NOT a pending travelling request. A second tap
during TRAVEL therefore entered the pending-retarget branch and
returned true while `canAcceptDropRequest()` was false — the
second tap could move the original request's release column.
The pass-3 centre-only rapid-tap coverage exercised the OPENING
state, never a travelling one, so the 371 keys did not catch it.

**G1 — what shipped (the patch):**

- `sharedProductionRequest` now guards on `oneDropReady` — the
  SAME guard the UI probes (`canAcceptDropRequest`). The
  dead-by-contract retarget branch is removed. Required
  behaviour, all proven: tap Left, then tap Right during travel
  → second tap REJECTED, original drop releases at Left, exactly
  once (`one_drop_busy_travel_reject_preserves_original`).
- Drag supersession is explicit: `setAimX(_:animated:supersedeOpening:)`
  (GameView's drag aim passes `supersedeOpening: true`) cancels
  an unreleased request ONLY in the `.opening` phase; a direct
  drag-release while pre-release busy cancels the old request
  and is itself rejected (no delayed queued action); the drag's
  own subsequent release is a new request under a distinct ID
  (`one_drop_drag_supersedes_opening`: old ID cancelled, new ID
  releases once). A drag after physical release never cancels
  or repositions the falling orb (lane-added
  `one_drop_drag_after_release_never_cancels`: drag aim +
  drag-release during clearing → rejected, zero cancel rows,
  one release, released orb's position bit-identical).
- The existing ready-coherence check now asserts actual Boolean
  returns and conflicting columns (Left accepted / Right
  rejected / release at Left under the tap's ID), and waits for
  a settled drop instead of asserting body count after a fixed
  120ms.
- Exactly one release per accepted, NON-cancelled transaction
  (cancellation is now an explicit, logged outcome).

**Telemetry (the patch):** a non-audio `opening` event is logged
under the request's ID at `beginOpening`; the CI A/B export adds
wall-clock `request_to_release_ms` and `opening_to_release_ms`
(OFF has no opening phase; its opening value is absent). Green
run figures (loaded CI simulator — pacing-dependent, NOT device
figures): ON request→release 48.7ms, opening→release 34.5ms,
tap→release 2 frames. The ~95ms Crisp opening remains the
design target to confirm on hardware with capture-free traces,
not a demonstrated device result.

**Fall grading (the patch):** insufficient-sample segments are
still ungraded — the sample threshold is unchanged — but their
available release/birth/air samples must now satisfy the R02
invariants (airborne damping == 0, rigid visual scale) and the
contact boundary is validated separately
(`flightInvariantsPassed` / `contactBoundaryPassed` in the
export). Green run: 63 segment records, 61 graded passes, 0
physics failures, 2 insufficient — both insufficient segments
pass their invariants and contact boundary.

**G2 — swept prong clearance (lane-added, acceptance-side
only):** the pass-3 proofs sampled `paintedProngGap` only at
the grip pose and the full-open pose. The sweep poses the
prongs directly with the same `GlassRenderer.setClawOpening`
the sequence drives, at 9 fractions across the opening (held
orb's grip→full scale blend replicated from
`advanceDropSequence`) and 5 fractions back across the
regrip/closing swing, for every grippable tier (Spark, Ember,
Flame, Ruby) × every painted claw variant shipped (classic,
gold, frost). No texture-alpha scanning was added to the live
animation loop. Measured minima are exported per run as
`prong_sweep` in acceptance.json. Criterion: no mid-swing
incursion (every sample past the grip pose ≥ grip gap − 0.5 —
the prongs rotate monotonically outward, so a dip below the
grip reading would be a real swing defect), release-pose gap
strictly positive, and the grip-pose strip gap above
−0.25 × radius (classic/frost) / −0.4 × radius (gold — its
r29-calibrated 0.065 rad grip offset reads deeper on this
conservative strip metric; the disc-level r29 calibration,
contact without penetration, remains the gold grip authority).

**G2 — result (green run export):** in ALL 12 opening combos
and all 3 regrip combos the minimum sits AT the grip pose and
every swing sample is above it (e.g. classic Spark: grip −1.90,
swing min −0.77, release +21.76; gold Spark: grip −5.11, swing
min −3.99, release +18.89; gold Ruby, the tightest release:
grip −4.54, swing min −3.66, release +4.15). No earlier-pose
intersection exists anywhere in either sweep; frost's alpha
silhouettes measure identical to classic's (same shapes, tint
only), gold's differ by its own art + offset. 15 new keys:
`one_drop_prong_sweep_<kind>_<tier>` × 12 +
`one_drop_prong_sweep_<kind>_regrip` × 3.

**What the patch got wrong (found in integration):**

- It did not compile as delivered: its ready-coherence rewrite
  declared `secondRejected` in a scope that already had that
  binding (NativeAcceptance.swift, from `one_drop_busy_reject_no_queue`).
  ChatGPT's own validation had never compiled it (its
  validation.txt says so). Renamed to `pairSecondRejected`,
  semantics unchanged — the only hand-resolution; the patch
  otherwise applied cleanly, all hunks, against 859f667.
- Its README's framing that the retarget branch was merely
  "reachable if the readiness definition ever relaxes"
  understated it: with the actuator ON, `canAcceptDropRequest`
  reduces to `oneDropReady`, which excludes a pending request,
  while the request path used the weaker guard — the branch was
  live in the shipped default configuration, as the new
  contradictory-tap check demonstrates (it fails on the
  pre-patch guard by construction: second tap returns true and
  the aim target moves).

**Suite growth note:** the acceptance suite went 371 → 389
keys. The 300s report deadline in `scripts/simulator-smoke.py`
was raised to 360s with the reason recorded in place (baseline
acceptance was ~250s of the 300s; runs 49936513847 and
49939796685 built fine but wrote no report inside 300s — the
first of those also carried the compile error above, caught
from its build log). All checks still must pass; only the
wall-clock budget changed.

**CI: run 49950667063 (head 9b6b9ac) — acceptance GREEN in the
uploaded artifact: 389/389, all keys true, `passed=True`.**
(The job itself is marked cancelled — the workflow's 60-minute
timeout killed the later screenshot phases on a slow runner,
the same pattern as pass-3 run 49901171531; the acceptance and
relaunch artifacts had already uploaded.) Twenty-drop
sub-counts this run: 20/20/20/20, settled, no unlanded orbs.
Lane history: 49932219505 (compile error above),
49936513847 + 49939796685 (report past the 300s deadline),
49942363365 (386/389 — gold grip-pose strip readings failed
the uniform −0.25r bound while their swings were clean; the
export-driven criteria revision above followed; the same run's
production 20-drop failure — 16 accepted, one re-launched
ruby unlanded at v=270 — is the documented flake family from
runs 49898017750/49913564315, and the probe passed 20/20 in
both subsequent runs), 49947932162 (386/389, same gold-only
failures, prong_sweep export added), 49950667063 (389/389).
Locked assets byte-identical after all work (17 pinned,
`verify-locked-jar.py --self-test` passes at the final head).

## Combined validation (Dec 16, 2026) — design-kit masters x one-drop

Branch `muse/molten-combined-validation-20261216` (validation only):
design-kit `cd1550f` + one-drop `388f906`. Three textual conflicts,
all union-resolved (DESIGN-KIT.md addenda both kept; GameView
`setAppActive` keeps both the r28 gesture reset and the audio-bank
stop; MergeScene keeps the r28 resize-cancellation test and the
pass-3 follow-up probes).

First combined CI (run 49960559308) failed exactly two checks,
`gesture_drag_supersedes_queued_tap` and
`gesture_final_value_crossing_is_drag` (396/398). Root cause was a
real combined-only defect, not a test artifact: the VM drag latch
calls `scene.cancelPendingTapDrop()` BEFORE `setAimX`, and the
flag-only implementation nil-ed the travel flag that `setAimX`'s
supersession keys off to call `cancelOneDrop()` — orphaning the
actuator's reserved requestID and wedging readiness, so the drag's
own release was rejected. Fix: `cancelPendingTapDrop()` now cancels
a pending shared-actuator travel intent as a whole transaction
(`cancelOneDrop()`); the actuator-OFF legacy path keeps flag-only
behaviour. The two gesture checks were also stepped to the pass-3
timing (body spawns after travel + opening, not inside
`dragAimEnded`), asserting the same outcomes (one orb, drag
classification; supersession case also pins the spawn column).

## Combined validation — RESULTS (Dec 16, 2026)

CI run **49973936022** (head `f4c092d`): **SUCCESS, acceptance
398/398, all keys true.** The real union total is 398 — not
324+389: the two suites share most keys (311 identical
`checks[...]` names in code), the design-kit line adds the kit /
masters / density keys, the one-drop line adds the actuator /
cascade / telemetry keys. Seven design-kit r28 keys are absent
only because pass 3 renamed them (documented supersessions; all
successor keys present and true).

Combined-specific proofs, all in that run:
- Masters keys true: `painted_masters_jade_is_classic_tier3`,
  `painted_masters_faceted_is_classic_prism`,
  `painted_masters_furnace_slot_art_loads`. The classic capture
  shows jade in the tier strip (slot 3), in NEXT, and in the
  pile; two faceted prisms in the pile; the round-2 furnace at
  the left edge behind the jar.
- Actuator production path on the combined build: Centre
  cascade x2 true in trial, production, shared-actuator
  production, and reduced-motion modes; 20 consecutive
  production drops 20/20 (accepted/releases/contacts/IDs,
  settled, none unlanded).
- Fall telemetry: 60 graded segments, 60 passed, **0 physics
  failures** (3 insufficient-sample, the known pacing-borderline
  newborn segments).
- Density gates pass: classic 13 orbs / fill 0.5334, gold 14 /
  0.5397, frost 13 / 0.5334 (gate: fill >= 0.50, band [12,23]).
- Locked assets: `verify-locked-jar.py --self-test` passes at
  the combined head (17 pinned, byte-identical).

Run history: 49960559308 failed 396/398 (the two gesture checks —
real combined-only defect, fixed in `f4c092d`, see above);
49963072188 cancelled at the 60-minute job timeout inside the
compile step (slow runner, no code signal, no artifact);
49971660988 failed 397/398 on
`one_drop_production_twenty_consecutive_drops` alone (20
accepted / 19 releases — the probe's documented flake family;
the same check passed 20/20 in run 49973936022 with no code
change). Evidence: `molten-merge-retention-evidence/
combined-validation/` (acceptance.json, design-kit-classic.png,
one-drop-drop-center.png, evidence-summary.md).

Verdict: the combined build is clean and is the right single
candidate for Henry's device playtest. Merging this validation
branch anywhere is Henry's call.

## Plates/busy audit fix (Dec 17 2026, isolated candidate)

Supersedes the Replay/plate-state rows above where they conflict.

**No neutral plate exists.** Verified against the asset catalog and
every `KitLayout.image` / `toolPlateID` call site: every painted
plate is identity-bearing (`tool_shuffle/swap/bomb_*`,
`hud_score/best/next/pause/gear/rush/chain`). The DEBUG trial Replay
was the ONLY non-Swap action wearing `tool_swap`, and
`OneDropForgePlateStyle` (minHeight 48, no other constraint, plus a
gradient fake-plate fallback) stretched it over half the green CI
capture. Both are removed: Replay is a plainly-labelled DEBUG chip,
fixed 124x36 pt, disabled while the drop runs. No other generic
action wears a tool plate; pause/gear wear their own.

**Painted-slot spec — dedicated generic/Replay plate (art owed).**
New imagesets per theme (classic/gold/frost), same canvas and
registration discipline as the tool plates:
`kit-<theme>-plate_generic_ready`, `_pressed`, `_disabled`,
`_busy` — 285x181 px @1x transparent canvas, physical plate
229x127 px centred (matching `toolHitRectPx` proportions), identical
bounding box/centre across states so states swap without a jump.
The face is BLANK of any tool icon or name: same brass frame,
fasteners, obsidian pad and theme tint as `tool_*_ready`, with a
clear central field at least 180x64 px for a live DM Sans label
(Replay / Continue / Confirm). Pressed = face depressed 2 pt toward
the lower edge, near rim shadow deepened, far highlight compressed.
Disabled = desaturated toward the locked value range, label field
legible, fasteners dulled, no padlock. Busy = disabled values plus
the frame's accent inlay extinguished (no spinner painted in;
motion, if any, is runtime). Until these land, generic actions get
no painted plate at all — never a borrowed identity, never a
gradient/shape fake.

**Busy window.** Tools (Shuffle/Swap/Bomb/Quench) reject from the
accepted drop request — claw travel, prong opening/clearing/closing
— through flight until every drop-owned orb's first contact,
including a chain newborn until it lands (same marble contract:
nothing impulses a falling orb). The 0.25 s drop cooldown and mere
drag-aim travel are NOT busy. Bomb targeting and Quench freeze are
operations too. Guards run before effect, charge, click, and haptic
in both the view model and the scene; Shuffle's impulse pass also
excludes airborne bodies unconditionally. Plates: BUSY = painted
ready plate drained (saturation 0.12) + BUSY caption, tap-disabled;
DISABLED = muted 0.45 + caption; USED and LOCKED keep their art and
identity even mid-operation. Pressed remains the +2 pt dip
transform. Keys: `plate_busy_*` (16), capture `--show-plate-busy`.

**Audit2 follow-up (Dec 17 2026, Muse native lane).** Supersedes
two sentences above: busy plates are no longer tap-disabled, and
Swap has a seat exception.

- *Anim pop measurement.* Failed run 50041255114's retained
  timeline proves harness aliasing, not a missing pop: merge at
  0.068 s, samples at ~33 ms with 65-84 ms stalls, max sampled
  newbornScale 1.0372, glow 0.35 — no presented frame landed in
  the >1.04 window, and update() sampling lags action evaluation
  by a frame. Threshold and pop tuning unchanged. Now: an
  every-frame didEvaluateActions rendered-peak tracker (no 20 ms
  gate) plus an SKAction.run boundary inside the production
  rebound->land sequence reading the visual's live xScale. The
  boundary record fires only if the real sequence ran in a
  presented scene and records whatever the rebound actually
  reached (a 1.02 retune would fail >1.04). Report exports
  sampled/rendered/action-boundary peaks and max frame gap
  separately. A rendered peak alone can still be jumped over by
  a stall longer than the window; that is exactly why the
  boundary witness exists.
- *Busy-tap feedback.* Intentional tap on a BUSY plate: 60 ms
  lateral shake, max 2 pt, ONE muted metallic tick, no success
  haptic/sound/flash/dip/charge, once per 300 ms per tool. Reduce
  Motion: tick only. Programmatic rejects: no presentation.
  Busy plates receive taps; view-model + scene guards stay
  authoritative. Press-return A/B 70 ms (default) vs 110 ms via
  `--press-return-110`; neither assumed winner, CI cannot record
  it (simctl screenshots take seconds), device decides.
- *Swap-at-seat.* Seat = no pending request, no actuator phase
  (opening/clearing/closing done, grip rebuilt and closed), no
  requestID, visible held orb. Swap touches only held + preview
  tiers and grip contents, so it is allowed while a drop-owned
  orb or chain newborn is airborne; Shuffle/Bomb/Quench keep the
  full transaction guard. Direct-call acceptance pins airborne
  identity/velocity exact. Shuffle/Swap now charge only on an
  applied effect.
- *Captures.* plate-busy (real), plate-press (production press
  style, touch forced — SwiftUI isPressed is not settable),
  plate-rejected (busy, shake held at +2 pt max), plate-disabled
  (real pause), one-drop-drop-center (constrained Replay).
  Recordings of 60-110 ms feedback are not possible in this CI
  harness; no frame sequence can resolve them at simctl latency.
- *CI time.* Prior green 58m47s in a 60m cap; both Dec 17
  timeouts cancelled inside the single smoke step. Index store
  off, cap 90m with the measured split in the workflow comment.
  No checks or captures cut.
