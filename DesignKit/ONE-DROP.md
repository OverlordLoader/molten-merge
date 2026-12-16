# Molten Merge — ONE DROP sequence

Status: **improving only** — not locked, not complete. Implemented
2026-12-16 on branch `muse/molten-one-drop-20261216` from the
game-direction brief plus ChatGPT hands-on pass 1
(`chatgpt-packs/molten-merge-chatgpt-pass1.md`), whose specifics
override the original brief where they differ.

The One Drop trial: Left = [Spark], Centre = [Ember bottom,
Spark top], Right = [Ember], held orb = Spark. Left drop merges
once (Spark+Spark→Ember, no chain). Centre drop chains ×2
(Spark+Spark→Ember, then that newborn Ember physically falls
onto the Ember below → Flame). Right drop does not merge.
No instruction text in-scene; the board is the question.

## Event → trigger frame → sound mapping

| Event | Trigger frame | Sound | Level |
|---|---|---|---|
| Tap (latch) | Touch / tap-drop accepted | `.click` via existing UI paths; scene drop cue below | click −12 dB (~0.25 amp) |
| Claw slide | — | none | — |
| Release | Prong-open start (`dropBlob`) | `.drop` plip | −20 dB (~0.10 amp) |
| Fall | Continuous | none (no loop) | — |
| First contact, no merge | Contact frame (`didBegin`, blob or wall) | `.seat` thud ~155 Hz × seatPitch | −10 dB (~0.32 amp) |
| First contact, merge | Contact frame | `.merge` fuse at the contact midpoint, at the merge instant | −6 dB (~0.50 amp) |
| Chain step ≥ 2 | Second merge's contact frame | `.merge` with chainStep: pitch ×(1 + 0.12·min(step−1, 4)) (×1.12 at step 2, cap ×1.48) + octave/fifth partials — brighter via harmonics, not louder | −6 dB base, partials 0.18/0.12 amp |
| Settle | Squash window | silent (no seat tail) | — |
| Merge that never happened | — | **no cue, ever** | — |

Dedup, per drop transaction (transaction id increments per
accepted drop): the falling orb's first contact produces seat
**or** fuse, never both — fuse wins. The seat is additionally
guarded by a per-drop cue set. A merge cue fires only inside
`mergeBlobs`, which is reachable only through the physics
contact path.

Reduced Motion: drops resolve instantly (One Drop release
completes synchronously), no squash; sounds still fire in the
correct order.

## A/B feel parameters (DropFeel)

Fall duration scales as 1/√g from the exemplar references
(Crisp 305 ms, Heavy 410 ms), so Heavy's gravityScale is
(305/410)² ≈ 0.5534 against Crisp as the 1.0 reference.

| Parameter | A · Crisp (default) | B · Heavy (candidate) |
|---|---|---|
| gravityScale (falling orb only) | 1.0 | 0.5534 |
| prongOpen | 95 ms | 145 ms |
| prongClose / settle | 150 ms | 205 ms |
| settle squash | 4% over 45 ms | 5% over 50 ms |
| seatPitch | 1.0 | 0.78 |

Default stays **Crisp for now**; Heavy is a presentation
candidate pending the 20-drop test and human play — no
permanent winner is picked in code. The choice persists in
UserDefaults (`molten.dropFeel`) and is toggled by the DEBUG
A·Crisp / B·Heavy plate buttons in the test scene only.

How the feel is applied: gravityScale is an extra force on the
falling orb alone (`mass × baseGravity × (scale − 1)` per frame
in `update()`, until its first contact) — world gravity and
pile physics are untouched. Prong open/close durations in
`dropBlob` come from the active feel.

## Pass-1 directives applied

- **Squash**: 3–5% for 35–50 ms on the rendered visual only,
  anchored at first contact, overshoot ≤ 2% (scaleY peak 1.015),
  fired exactly once via a `settlePending` flag on the falling
  orb and on every merge newborn, consumed in the contact
  handlers. No squash under Reduce Motion. (Supersedes the
  original brief's 8% / 90 ms.)
- **Fusion visual**: the merge-path pop is now spawn scale
  0.94 → max 1.02 → 1.0 over 120 ms (depth 1, band 100–130 ms)
  / 160 ms (chain, band 140–180 ms), replacing the production
  0.55 → 1.10 pop **in the merge path only**, per pass 1. Burst
  and glow at the contact midpoint are unchanged. The anim
  timeline's pop-excursion threshold was lowered to > 1.01 to
  match (documented here so the change is not silent).
- **Restitution**: BlobNode restitution is 0.1 — already inside
  the pass-1 band 0.08–0.16, so it was left unchanged.
- **Forge plate**: tool plates are Kit 01 painted assets.
  KitPressStyle already dipped (scale 0.97) + flashed; pass 1
  added pressed translateY +2 pt over 70 ms, and the disabled
  (used) plate now renders at saturation 0.55 / brightness 0.8
  with the painted texture retained. No gradient substitutes.
- **Chain is physical only**: merges remain contact-driven.
  No scripted cascade assists, no teleports, no timeout merges.
  The centre fixture stacks the Spark directly on the Ember
  with a 1 pt gap so the chain is earned by the newborn's fall.

## Release geometry — and a documented divergence

In the **One Drop test scene**, release is clearance-gated,
not timer-gated: prongs rotate around their hinges to the
provisional 46° (0.80 rad), and the falling orb spawns only
when `MergeScene.hasReleaseClearance(orbRadius:prongOpenDelta:)`
is true — tip offset = grip offset (radius × 0.88) +
clawHalfWidth × sin(openDelta) must exceed the orb radius.
The orb detaches at zero velocity, gravity from rest, and the
claw keeps opening independently after release, then closes
onto the next orb. A prongOpen + 0.1 s age bound exists only
as a safety net if prong nodes are missing; the gate itself
is geometry.

**Divergence (documented, per pass 1)**: normal play keeps the
production immediate spawn in `dropBlob` (orb spawns as the
prongs begin opening ±0.3 rad on the feel's open/close
durations). The clearance gate ships in the test scene until
it is proven there.

## QC checks (NativeAcceptance, `one_drop_*`)

Fixture tiers exact (L=[Spark], C=[Ember, Spark] bottom→top,
R=[Ember], held Spark) · centre cascade merges == 2 with a
Flame in the centre column · chain-2 sound step recorded
(lastMergeChainStep == 2, pitch ×1.12) · left merges == 1 and
no Flame · right merges == 0 · seat fires exactly once on the
right (non-merge) drop and never on the centre/left merge
drops · squash flag consumed on first contact
(settlePending count 0 after settle, ≥ 1 squash fired) · feel
toggle changes prongOpen/gravityScale/settle and persists ·
Heavy profile values + Heavy centre drop still chains ×2 ·
**20 consecutive drops** (fixture restaged between drops,
columns alternating, same feel): 20 drop entries and exactly
20 first-contact entries with distinct transaction ids in the
event log, no stuck falling orb.

Captures (simulator-smoke): `one-drop` (staged start, claw
holding Spark, three columns readable), `one-drop-drop-center`
(Flame present after the driven centre drop),
`one-drop-drop-left`, `one-drop-drop-heavy-center`. The DEBUG
event log (drop id, collision id, scene-clock timestamp,
tiers, cue, chain depth) is written to
`one-drop-event-log.json` in the app container and harvested
into the smoke artifact, mirroring `anim-frames-report.json`.

## Known weak points (honest)

- The settle squash animates the same `visual` node the fusion
  pop scales; if a newborn's first contact lands inside its
  120 ms fusion window the two scale actions can overlap. The
  flag is still consumed exactly once, but the combined scale
  curve in that rare overlap is not frame-verified.
- Quarter-speed / frame-step inspection of release and contact
  frames (pass-1 Rec 3) has **not** been done; the anim
  timeline samples the merge sequence at ~50 Hz, which is
  evidence about the merge, not a frame-stepped release audit.
- Audio is synthesized tones; latency and mix quality on a
  physical device are unverified. Gains follow the pass-1
  table, but no device recording exists yet.
- The 46° prong opening and the clearance adapter are
  provisional pass-1 contracts, proven only in the test scene;
  production prongs still open ±0.3 rad.
- The 20-drop test runs in the acceptance scene on the
  simulator; it is not a human playtest, and Crisp-vs-Heavy
  preference remains undecided by design.
- Heavy's slower fall (gravityScale 0.5534) makes the centre
  cascade slower to resolve; acceptance polls up to ~11 s per
  drop, and a loaded CI runner could still make the settle
  detector the flaky part — it keys on first-contact + speed +
  merge-count stability, not on a fixed sleep.
