# Molten Merge — Design Kit (SPEC lane)

**Purpose (Henry, Dec 15 01:19 PT):** lock the approved look into an exact,
reusable design so new levels/themes/events can be built from it in <30 min
with no new art — instead of loading a flat generated image that does nothing
for the game. This kit is the contract: anchors, tokens, states, variant
rules, texture slots, and an honest can't-match list.

**Locked target:** `Molten_v17.png`, 852×1846 px, thumbs-up Dec 12 2026 —
LOCKED look, **not complete** (Henry's word only, after glass).
**Machine-readable twin:** `DesignKit/tokens.json` (all 96 layout components
with px + pt bounds, 28 delivered layers, palette, slots, rules).
**Base:** branch `muse/molten-design-kit-20261215`, rebased onto retention
head `f186d0d` (r22) in the r23 phase A lane. This document's §1–§8 are the
measured v17 spec; §9 is the implemented contract. Where they conflict, §9
wins and the older text is marked superseded — do not build from §1–§8
layout numbers without §9.

**Sources & provenance**

| Source | What it gave |
|---|---|
| v17 composite (Pillow sampling) | palette hexes (9×9 median at component locations; brightest-in-bounds for text/bevel cores), visual verification of bounds |
| ChatGPT ZIP `sess-1945119392` (`layout.csv/json`, `manifest.json`) | 96 component bounds (28 delivered, 60 gaps, 8 kept-external orb refs), claw landmarks, tier wells, alpha ranges. **Partial delivery: no complete assembly qualifies** — claw/HUD/tools/tiers/forge painted faces are gaps |
| Shipped orb PNGs (1024px, bright-pixel median) | classic/gold/frost orb hexes |
| Code (read-only) | `MergeScene.layoutJar`, `GlassRenderer.dropperContents` + locked-jar bands, `GameView` HUD/tools/tier strip, `Palette.swift`, `Cosmetics.swift`, `MergeModels.swift` |
| CI captures `ci-49489115904` (1206×2622) | current-build reference only — **not** a design source |

Anything marked **ESTIMATED** or **PROPOSED** is not measured. Everything else
is a number from a source above.

---

## 1. Frame grid

- **Reference frame:** 852×1846 px. **Scale rule: `pt = px × 393/852 = px × 0.461268`.**
  Reference size in points: **393 × 851.5 pt**. Design at 393 pt width; on other
  widths scale anchors/bounds by `deviceWidthPt / 393`.
- **Never stretch vertically** to fill a taller/shorter screen. Anchor HUD +
  claw zone to the top safe area, tools + tier rail to the bottom safe area,
  keep jar interior H/W (below), and let backdrop/bench zones absorb the
  height difference. Stretching the jar into a tall tube is the Package O
  failure this kit exists to prevent.
- **Safe areas:** v17 HUD top y=67 px (30.9 pt); claw post bleeds off the top
  edge (y=0) — allowed for the post only, never for text/controls. Tier rail
  bottom y=1765 px (814.1 pt), 81 px (37.4 pt) above frame bottom.
  On device (code, r23 phase A): HUD band = 56 pt at 393 pt width,
  responsive `56·W/393`, no permanent row-2 strip; footer = frame scale
  `317·W/852` (146.2 pt at 393); jar foot sits 14 pt clear of the footer,
  claw mount ~10 pt clear of the HUD band. One shared registration
  (`KitLayout.board`) drives scene, chrome and acceptance.

**Zones (px, [x,y,w,h], origin top-left, y down, right/bottom exclusive)**

| Zone | Bounds px | Bounds pt @393 |
|---|---|---|
| HUD band | [0,56,852,145] | y 25.8, h 66.9 |
| Chain/claw band | [0,200,852,271] | y 92.3, h 125.0 |
| Jar glass keepout | [14,471,824,986] | x 6.5, y 217.3, 380.1×454.8 |
| Bench | [0,1363,852,483] | y 628.7, h 222.8 |
| Tools band | [0,1471,852,185] | y 678.5, h 85.3 |
| Tier band | [43,1644,766,147] | y 758.3, h 67.8 |

Full 96-component table: `tokens.json → components` (id, section, role,
status delivered/gap/kept-external, bounds px + pt, center). Key components
below; ids are the original Photoshop z-order ids — render ascending,
interleaved at those ids.

### 1.1 Claw

| Part | Bounds px | Notes |
|---|---|---|
| Whole claw (119, rigid) | [328,0,195,361] → 90.0×166.5 pt | one mechanism; no verified separate jaw pivots |
| Heat indicator (120) | [418,205,16,44] | center x=426, sampled `#EB7619` |
| Grip contact shadow (121) ✓delivered | [358,280,135,75] | alpha ≤138 |
| Grip violet light (122) ✓delivered | [330,247,192,185] | alpha ≤103; tint per held tier |
| Held orb (123, kept external) | [368,284,115,111], center (425.5,339.5) | effect center (425.2,338.9), radii (57.02,54.96) |
| **Grip slot** | contacts (369,341) & (483,341) — **±57 px from center, 114 px wide** | NEVER moves (see §5) |
| Mount rivets | (384,235), (467,235) | landmarks only |
| Finger rivets | (342,285), (509,285) | landmarks only |
| Post / collar / mount / hub / prongs | **ESTIMATED ±10 px:** post [405,0,42,185], collar [392,0,68,45], mount [360,185,132,55], hub [382,215,88,70], prong L [328,240,75,121], prong R [449,240,74,121] | layout records give no separate bounds — do not treat as measured |

Code geometry (live claw, pt): span 88 (half-width 44), mount 48×10 r5,
stem 9×14, hub r12, gem r5, prong stroke 7 round cap, prong path from hub
quad→(±36,−20) ctrl (±40,−3), quad→(±27,−52) ctrl (±36,−36), pivots at hub,
hubY = 0.88·radius+8 above held-orb center, held orb at 0.88 scale,
drop center = mouth+36 pt. Aim clamp = orb radius+8 pt per wall (prongs may
overhang rim at edge aim, as in v17).

### 1.2 HUD bar

| Segment | Bounds px | pt @393 | Contents (bounds px) |
|---|---|---|---|
| Score/Best/Rush plate (126) | [14,67,559,114] | 257.9×52.6 | dividers x=245, 412 |
| — SCORE label (130) / value (131) | [84,85,84,21] / [44,120,174,47] | h 9.7 / 21.7 | value example "189,440" = example data only |
| — BEST label (132) / value (133) | [298,88,60,19] / [270,123,122,32] | h 8.8 / 14.8 | |
| — RUSH inset (127) / label (135) / time (137) | [412,69,159,109] / [471,76,89,33] / [480,126,69,28] | inset 73.3×50.3 | flame (134) [437,82,24,30], clock (136) [432,120,34,37] |
| NEXT plate (139) | [581,67,105,113] | 48.4×52.1 | label (140) [604,84,59,26]; orb (142) [611,118,43,41] center (632.5,138.5); light (141) ✓ [584,90,97,97] |
| Pause plate (144) / glyph (145) | [696,89,66,66] / [716,106,27,31] | 30.4×30.4 | |
| Gear plate (147) / glyph (148) | [774,89,65,66] / [789,104,34,35] | 30.0×30.4 | |
| CHAIN pill (151) | [21,219,260,63] | 119.9×29.1 | link (152) [38,228,45,48], label (153) [94,237,98,38], count (154) [205,226,53,45] |

Gaps px: score→NEXT 8, NEXT→pause 10, pause→gear 12.
Shadows/glows delivered: 124 score shadow, 125 underglow, 128 rush firelight,
138 NEXT shadow, 141 NEXT green light, 143 pause shadow, 146 gear shadow,
149 chain shadow, 150 chain glow.
Code (kit-01, §9): painted fused plate row in a 56pt-at-393 responsive
band, NEXT/pause/gear plates at manifest bounds, no row-2 strip. Mode
segment shows Rush best (untimed) or Rescue best time. See §9.

### 1.3 Tools ×3 (octagonal plates)

| Tool | Plate px | Icon px | Label px |
|---|---|---|---|
| Shuffle (157) | [69,1492,229,127] | [147,1506,78,51] (+relief 158) | [133,1565,107,33] (+relief 160) |
| Swap (164) | [313,1492,225,127] | [398,1507,55,51] (+relief 165) | [384,1567,83,31] (+relief 167) |
| Bomb (171) | [556,1492,229,127] | [640,1504,64,58] (+relief 172) | [629,1566,88,26] (+relief 174) |

Plate = 105.6×58.6 pt @393. Gaps 15 / 18 px. Bench bounce reflections
156/163/170 ✓delivered ([0/170/415,1604,439/511/437,30], alpha ≤141).
Contact shadows 155/162/169 are gaps. Code (kit-01): painted octagonal
plates at frame scale + live name/state caption (v17 shows no caption);
physical hit rects are the plate bounds above, spill excluded.

### 1.4 Tier strip

Rail (177) [64,1660,724,105] = 334.0×48.4 pt; rail shadow (176) ✓
[43,1644,766,147] alpha ≤189. Five chevrons (178–182) 14–15×23 px at
x=179/294/409/526/652, y=1702. Enamel reflection (201) [302,1660,478,102] gap.

| Slot | Well ✓ | Glow | Orb (kept ext.) | Center px | Opening radii px |
|---|---|---|---|---|---|
| 1 Ember | 183 [101,1686,59,56] | 184 ✓ [78,1663,105,103] | 185 [103,1688,55,53] | (129.8,1713.6) | 26.8×25.8 |
| 2 Cobalt | 186 [210,1681,65,63] | 187 ✓ [189,1658,108,109] | 188 [212,1682,62,61] | (242.3,1712.0) | 30.1×29.4 |
| 3 Jade | 189 [324,1680,67,64] | 190 ✓ [304,1658,108,108] | 191 [326,1681,63,61] | (357.2,1711.4) | 30.8×29.7 |
| 4 Vortex | 192 [437,1675,74,74] | 193 ✓ [420,1657,108,110] | 194 [439,1677,70,70] | (473.4,1711.6) | 34.6×34.5 |
| 5 Ruby | 195 [552,1670,84,83] | 196 ✓ [540,1657,109,109] | 197 [554,1672,80,79] | (593.8,1711.1) | 39.4×39.0 |
| 6 Prism | 198 [678,1663,92,91] | 199 **gap** [669,1657,110,104] | 200 [680,1665,88,87] | (723.5,1708.1) | 43.4×42.7 |

Well alpha ≤255, glow alpha ≤78. Code (kit-01): painted rail/wells/
chevrons at frame scale, orb previews at well diameters.

### 1.5 Backdrop zones

| Zone | Bounds px | Status |
|---|---|---|
| Distant stone (001) | [0,0,852,1846] | gap |
| Furnace recess shadow (004) | [0,284,226,581] | gap |
| Furnace spill light (005) | [0,0,386,1375] | ✓ alpha ≤59 |
| Furnace stone arch (006) | [0,303,190,541] | gap |
| Furnace firebox (007) | [0,363,120,151] | gap |
| Banner cast (008) / banner+crossbar (009) / hammers (010) | [660,145,192,343] / [684,150,168,310] / [738,252,91,98] | gap |
| Workbench (002) | [0,1363,852,483] | gap |
| Jar bench occlusion (011) | [0,1323,852,221] | ✓ alpha ≤255 |
| Jar caustic (012) | [0,1385,852,152] | gap |
| Airborne embers (003) | [9,42,833,1804] | gap |
| **Centre** | transparent over jar keepout [14,471,824,986] | requirement, not delivered |

Code (kit-01): painted furnace/wall/banner/bench/sparks parts + live
furnace glow (restored forge pieces) + vignette; `background-forge` is
the missing-art fallback only.

### 1.6 Jar

- Interior x 71…780 (**709 px** = 327.0 pt @frame scale), rim band y 471…660,
  straight wall 660…1322, foot 1322…1457. **Rim top y=471, floor y=1322,
  foot bottom y=1457**; rim→floor 851 px, foot 135 px, interior H/W = 1.200.
- Glass keepout [14,471,824,986] (curved silhouette inside it).
- **Danger:** no line painted in v17. Code-owned: `dangerY = mouthY − 54 pt`
  (≈117 px below rim top at frame scale, y≈588 px). Danger geometry NEVER
  changes per theme/level/event.
- Locked layers shipped: `jar-v17-rear` (z −2) + front `jar-v17-frame`,
  `jar-v17-front-tint`, `jar-v17-foot`, `jar-v17-highlights` (z 40+), each
  852×1846 RGBA, byte-identical to v17 pack. Baked contents layer deliberately
  not shipped — live physics orbs are the contents.
- Code layout (r23 phase A, scene y-up inside safe area, `KitLayout.board`):
  footer `317·W/852`, HUD `56·W/393`, interior = min(width cap
  `W−2·max(30,0.0965W)`, height cap keeping H/W **1.20** with 14 pt foot
  clearance + 10 pt claw-mount clearance + 36 pt drop offset);
  `foot=footer+14`; `floor=foot+135·interior/709`; `mouth=floor+1.20·interior`;
  `danger=mouth−54`; `drop=mouth+36`. 393×759: interior 302.2×362.7,
  floor 217.8, mouth 580.4, drop 616.4. 430×841: interior 342.3×410.8.
  375×734: 293.4×352.1. 375×647 (SE): 230.9×277.0 — short screens shrink
  the jar **uniformly** (no 0.963 squash; cost is a narrower SE jar).
- Adaptations in code (named, not silent): wall band stretches vertically
  when physics jar is taller; foot crops at footer top; shop jar tint
  ignored on locked jar; Frostbite recolors locked layers.

**Z-order (code `ZLayer`):** backdrop −10, dim −9.5, glow −9, embers −8,
rear jar −2, chain heat −1, interior dim/guide 1, orbs 2, pile depth 3,
vignette 10, bomb ring 30, jar frame 40, danger line 41, claw/chain badge 45,
chain label 46, popup 50. Delivered PNG layers interleave at their numeric ids.

---

## 2. Tokens

### 2.1 Palette — sampled from v17 (Pillow, painted result incl. lighting)

| Token | Hex | Token | Hex |
|---|---|---|---|
| backdrop top | `#0D0502` | chain plate fill | `#2E0E07` |
| backdrop centre | `#160F0F` | tool plate fill | `#291E1B` |
| score plate fill | `#0A0A0C` | tier rail fill | `#191111` |
| best plate fill | `#0F0E15` | jar interior dark | `#361913` |
| rush plate low→high | `#400303` → `#960B03` | jar wall gold | `#C2682D` |
| next plate fill | `#0D130C` | jar foot gold | `#F8B32E` |
| pause plate fill | `#211B1D` | furnace fire | `#FF8308` |
| furnace stone (median) | `#561F0D` | banner cloth | `#270507` |
| bench below jar (median) | `#5F220D` | claw post dark | `#321C12` |
| claw prong brass mid | `#722418` | claw indicator | `#EB7619` |
| held violet orb / bright | `#62028D` / `#6E25D5` | | |

Text/bevel specular cores (brightest in bounds — glow core only, not live
text color): score label `#FBFFCE`, score value `#FFFFF7`, rush label
`#FFF36E`, chain count `#FFEF87`, tool label `#FFFFF8`, chevron `#FFFFFC`.

### 2.2 Orb palettes — classic / gold / frost

Bright-pixel median of shipped 1024px orb art (Spark/Ember/Flame/Ruby/Violet/Prism):

| Theme | Spark | Ember | Flame | Ruby | Violet | Prism |
|---|---|---|---|---|---|---|
| Classic | `#B54301` | `#EA2E01` | `#0142F1` | `#CB0527` | `#841BB4` | `#D1BDE0` |
| Gold | `#B3430F` | `#CC6802` | `#D62F02` | `#C22D22` | `#7D198F` | `#DEA28B` |
| Frost | `#3864A6` | `#0050C1` | `#02A2B5` | `#666EE9` | `#8B58C1` | `#A9BCDB` |

Code burst/swatch table (`MergeModels.rgbTable`, brighter on purpose) and
v17 strip-center samples (`#DE3604 #027AFC #0F7E0F #550197 #770209 #7DDD9F`)
are in `tokens.json`. **Conflict named:** v17 strip slot 3 is green (jade);
shipped Classic Flame is cobalt blue. Kit keeps shipped orb art (§8).

Tier geometry (NEVER changes): radii pt 14/19/26/36/52/74, diameters
28/38/52/72/104/148, score 10/30/80/200/500/1500, drop weights
Spark/Ember/Flame/Ruby = .22/.28/.26/.24, physics body = 0.94× visual radius.

### 2.3 Code tokens (live UI)

Score amber `#E8A33D`, best/premium bronze `#A9743A`, danger ember red
`#8C2A1E`; HUD plate `#120F14` @0.94, stroke classic `#A8733B` @0.55 /
frost `#5999F2` @0.55; tool ready classic `#523814` / frost `#1A477A`,
idle `#120F14`, stroke classic `#E6A640` / frost `#73BFFF`;
claw brass `#B88C40`, brass dark `#735421`, obsidian `#212121`, gem `#FF731A`;
claw frost steel `#9EBDE0` / dark `#4D6B99`; chain pill black @0.55 +
stroke `#E6A640` @0.9; danger label `#FF7366`; jar tint ember `#FF8C33` @0.5 /
frost `#99D9FF` @0.5; theme wash frost `#1A4DA6` @0.38 / gold `#A6610D` @0.16.

### 2.4 Materials, gradients, shadow/glow

- **Brass:** base `#B88C40`, dark `#735421`, painted mid `#722418`, foot-gold
  highlight `#F8B32E`, specular near-white. **PROPOSED** gradient stops fitted
  to samples: `0 #3A2410 · .35 #735421 · .55 #B88C40 · .75 #F8B32E · 1 #FFF3C4`.
  v17 has no flat gradient to extract — the painted texture slot (§6) is the fix.
- **Glass:** locked rear/front layers as-is; interior dim alpha .30 classic /
  .42 frost, 0 when locked assets load.
- **Bevel:** HUD gold stroke 1 pt code (~2–3 px painted), corner r12 pt code
  (~18 px / 8.3 pt visual in v17); tool plate octagonal in v17 vs rounded-rect
  r12 in code; tier rail capsule.
- **Shadow/glow:** use the 28 delivered PNGs as-is at frame scale — do not
  re-derive blur in code. Alpha maxima: furnace spill 59, bench shadow 255,
  grip contact 138, grip light 103, score shadow 189, score underglow 219,
  rush firelight 109, NEXT shadow 207, NEXT light 97, pause/gear shadow 207,
  chain shadow 148, chain glow 255, tool bounce 141 each, tier rail shadow
  189, tier wells 255, tier glows 78. New variants tint/reuse, never redraw.

### 2.5 Type, spacing, radii, strokes

Live kit text is bundled DM Sans Bold at manifest sizePx·scale (kit
compositor font, §9); painted glyphs still differ. Danger label remains
AvenirNext-Bold 11 pt (scene-owned).
Spacing: HUD band 56pt at 393 responsive; footer 317·W/852 frame scale;
NEXT orb 40px at frame scale.
Radii pt: HUD 12, tools 12, mount 5, chain pill 13 (code) / pill (v17).
Strokes pt: HUD 1, tools 1, chain pill 1, hub 1.5, prongs 7.

---

## 3. Component states

| Component | States | Rendering rule |
|---|---|---|
| HUD plate / NEXT / pause / gear / chain / tool / rail | blank → labeled | blank plate texture (§6) + live text/glyph overlays at §1 bounds; never bake values |
| Tool | ready / locked / used / pressed | ready = full plate + icon + name (v17 shows only this; **no READY caption in v17**); locked = dim/desaturate plate + lock glyph (code: fg white .45, idle fill); used = check glyph, disabled (code); pressed = scale/dim. Locked/used/pressed have **no v17 reference** — derive, don't invent plate art |
| Chain pill | off (hidden) / on | on at combo ≥2, count live; glow 150 + shadow 149 under plate |
| Rush inset | off / on | off = dark inset (no v17 reference); on = red inset `#400303→#960B03` + firelight 128 + flame/clock/time |
| Pause/gear | normal / pressed | pressed = dim/scale, no v17 reference |
| Claw | closed (grip) / open (release) | prongs rotate about hub pivot (code) or swap rigid texture pose (§6); grip light 122 tinted to held tier |
| NEXT orb | any droppable tier | orb art swapped, light 141 tinted to tier (green in v17 = example) |
| Tier slot | filled / glow | well + glow + orb art of equipped theme; glow tint = tier color |

---

## 4. The 28 delivered layers — where each is used

All 852×1846 untrimmed PNG, top-left (0,0), scale 1, opacity 1, straight
alpha, sRGB, source-over, ascending id z-order. Interleave in live stack at
id; never merge into one foreground sprite (shadows would land above jar).

| Id | File | Used as |
|---|---|---|
| 005 | furnace_spill | backdrop furnace light, behind glass |
| 011 | bench_shadow | jar occlusion on bench |
| 121 | grip_contact | claw↔held-orb contact shadow |
| 122 | grip_violet_light | held-orb aura (tint per tier) |
| 124 / 125 | score_shadow / score_underglow | HUD plate shadow + warm underglow |
| 128 | rush_firelight | rush-on inset light |
| 138 / 141 | next_shadow / next_green_light | NEXT plate shadow / preview light (tint per tier) |
| 143 / 146 | pause_shadow / gear_shadow | button shadows |
| 149 / 150 | chain_shadow / chain_glow | chain pill shadow + glow |
| 156 / 163 / 170 | shuffle/swap/bomb_bounce | tool bench reflections |
| 176 | tier_rail_shadow | rail shadow |
| 183/186/189/192/195/198 | tier_01…06_well | six empty wells |
| 184/187/190/193/196 | tier_01…05_glow | five tier glows (06 glow = gap 199) |

Missing (60 gaps): all painted faces — claw mechanism, HUD/NEXT/pause/gear/
chain plates + lettering, tool plates/icons/labels, tier rail/chevrons/
tier-6 glow/enamel, furnace/banner/bench/stone/embers/caustic. §6 slots
cover exactly these.

---

## 5. Variant rules

**Changes per theme / level / event (data + tint only, no new art):**
banner standard/event cloth swap (painted; banner text/tint parameters are
recorded but NOT rendered over the cloth — §9) · backdrop accent tint + furnace glow level
(0–6 forge pieces) · HUD values/labels · rush on/off · chain count/on-off ·
tool ready/locked/used · tier-strip orb contents (equipped theme set) ·
claw accent (brass ↔ frost steel-blue) · orb theme set classic/gold/frost ·
jar tint ember/frost (non-locked path only) · HUD row-2 event pill text ·
grip/NEXT/tier glow tints (follow tier color) · drop mix / target / timer
(level data, within tier geometry).

**NEVER changes:** jar proportions (interior H/W 1.20, rim/wall/foot bands;
absolute interior size follows the §9 board solve) · orb art + tier radii ·
component anchors/bounds in §1 at frame scale (CHAIN pill mirrors right at
left aim, §9) · grip slot (±57 px contacts, 88 pt prong span) · danger
geometry (mouth−54 pt) · z-order · scale rule (no vertical stretch, no
footer fit-scale). Physics walls/floor follow the board solve.

Cosmetics mapping (code): backgrounds classic/emberGlow/prismHall = tint over
same forge; jar ember/frost = tint; skins moltenGold/emberflare/frostbite =
orb theme. Event skins unlock by week set, never buyable. Themes never change
physics/scoring/drop odds.

---

## 6. Texture slots still needed from ChatGPT (drop-in, no code changes)

Deliver each as **PNG RGBA, straight alpha, sRGB**, at the exact px size
(frame scale; @2x/@3x multiples of the pt size also acceptable if anchor
preserved), blank where stated. When a slot lands, code swaps procedural/
SwiftUI rendering for the texture at the same anchor — anchors above are the
contract, so no layout code changes.

| Slot name | Size px | Anchor (frame px) | States | Notes |
|---|---|---|---|---|
| `claw-brass` | 195×361 | bounds [328,0]; game anchor = held-orb center, pivot at hub | closed, open | post+mount+hub+prongs+indicator as ONE rigid texture per pose; frost = recolor, same alpha. Small-orb pose unverified — closed pose must grip Spark…Ruby via existing 0.88 held scale |
| `hud-plate-score-best-rush` | 559×114 | [14,67] | rush-off, rush-on | blank, dividers at x245/412 included; text/values live over it |
| `hud-plate-next` | 105×113 | [581,67] | blank | |
| `hud-plate-pause` | 66×66 | [696,89] | blank, pressed | glyph separate overlay [716,106,27,31] |
| `hud-plate-gear` | 65×66 | [774,89] | blank, pressed | glyph separate [789,104,34,35] |
| `chain-pill-plate` | 260×63 | [21,219] | on (off = hidden) | blank; link/label/count live |
| `tool-plate` | 229×127 | shuffle [69,1492], swap [313,1492] (225 w), bomb [556,1492] | ready, locked, used, pressed | ONE blank octagon reused ×3; icon/label overlays at §1.3 bounds |
| `tier-rail` | 724×105 | [64,1660] | blank | incl. 5 chevrons; + tier-6 glow [669,1657,110,104] + enamel [302,1660,478,102] |
| `backdrop-furnace-left` | 226×581 | [0,284] (arch [0,303,190,541], firebox [0,363,120,151]) | classic, gold-tint, frost-tint | transparent centre — **FILLED Dec 16, 2026** (painted masters round 2, Henry-approved integration; see §9 addendum) |
| `backdrop-banner-right` | 168×310 | [684,150], hammers [738,252,91,98] | classic, event-tint | cloth tint + emblem as separate layers for event variants |
| `backdrop-bench` | 852×483 | [0,1363] | classic | incl. caustic [0,1385,852,152] |
| `backdrop-centre` | 852×1846 | [0,0] | classic, emberGlow, prismHall | full frame, **centre transparent over jar keepout [14,471,824,986]** |

Ask ChatGPT for these as independent layers at these bounds — not a new
composite. A composite cannot be built upon; slots can.

---

## 7. Recipe — new level / theme / event variant in <30 min, no new art

1. **Pick the variant type.** Level = data only. Theme = palette set. Event =
   banner + backdrop accent + row-2 pill + (optional) event skin.
2. **Copy the token set** (`tokens.json`): duplicate palette/theme block,
   rename, change only §5 "changes" fields. Anchors/bounds/grip/danger untouched.
3. **Level (implemented r23 phase B):** add one JSON file to
   `MoltenMerge/Levels/` — no Swift, no project edit (folder
   reference; `LevelCatalog` scans it at launch). Schema:
   `id, name, theme, eventBanner, bannerText, modeLabel,
   target {type: score|tier|chain|none, value, tier},
   dropWeights` (Spark…Ruby only), `tools` per tool
   `{available, startingCount, maxUses}`, `timer
   {mode: untimed|countdown, seconds}` (Rush/FEVER untimed
   unless data says countdown), `chain {comboWindowSeconds,
   heatThreshold, maxMultiplier}`, optional `furnaceIntensity`,
   `accentHex`, `bannerTintHex`. Applying a level (Forge →
   Levels & Events) sets theme/banner/target/drop weights/tool
   rules/timer/chain in the actual run. Invalid files are
   skipped; unknown ids fall back to Classic. Validate with
   `python3 scripts/verify-levels.py`. Bundled: classic, gold,
   frost, emerald-fever (event), violet-fever (proof level —
   JSON only, timed, ruby-heavy, Swap x2, no Shuffle).
4. **Theme:** pick orb set (classic/gold/frost art already shipped) or define
   burst hexes per tier from sampled medians; set claw accent, HUD stroke,
   tool ready fill/stroke, theme wash, jar tint from §2.3 pattern
   (one accent + dark pair + wash @0.16–0.38). Tint grip/NEXT/tier glows to tier colors.
5. **Event:** banner standard/event cloth swap, backdrop accent tint,
   furnace glow level, event skin = theme block gated by week set
   (Cosmetics pattern). No anchor moves. (Banner text/tint params are
   recorded, not rendered; there is no row-2 pill.)
6. **Verify against kit:** overlay at 393 pt — HUD top, claw grip contacts,
   jar rim/floor, tool plates, tier centers must land on §1 bounds;
   danger = mouth−54 pt; check 375 pt width (short-scene deviation named)
   and 430 pt. Screenshot classic/gold/frost + chain on. Mode segment:
   Rush best score (untimed, trophy) / Rescue best time (clock).
7. **Ship gate:** Henry thumbs-up = LOCKED, his word on glass = COMPLETE.
   Anything in §8 that the variant touches gets named in the submission,
   not hidden.

Worked example (Frost Week event, ~15 min): orb set = frost art, claw accent
`#9EBDE0/#4D6B99`, HUD stroke `#5999F2`, tool ready `#1A477A` stroke
`#73BFFF`, wash `#1A4DA6` @0.38, banner tint steel-blue, pill "FROST WEEK",
Rush-best value shown (untimed — no countdown), tools ready/locked/ready.
Zero new pixels.

---

## 8. Honest can't-match list vs v17

**Superseded in part by §9 (kit-01 integration):** items 1–5 and 7 describe
the pre-kit procedural build. The painted kit now supplies claw/HUD/tools/
tier rail/backdrop parts and the CHAIN pill; remaining gaps are grip
registration (phase B), native level authoring (not implemented), and
the §9 named deviations. **Item 6 is CLOSED as of Dec 16, 2026**
(painted masters round 2, Henry-approved integration — see item 6 and
the §9 addendum).
Item 8's 1.22/0.963 jar numbers are superseded by the r23 board solve.
Item 10: live text is now bundled DM Sans Bold, still not painted glyphs.

1. **Painted brass claw** (119 rigid mechanism): live claw is procedural
   shapes — silhouette/material won't match until `claw-brass` slot is filled.
   Separate post/mount/hub/prong bounds don't exist in the records (§1.1
   estimates are ±10 px visual reads).
2. **Fused HUD plate** with painted bevel/inset/dividers + RUSH segment:
   live HUD is two SwiftUI rows, no RUSH segment, BEST stacked under SCORE,
   NEXT inline, flame+gear circles instead of pause+gear plates.
3. **Octagonal tool plates** 229×127 px: live tools are rounded-rect
   `(W−30)/3×52 pt` with READY/LOCKED/USED captions v17 doesn't show.
4. **Tier rail** painted wells/chevrons/enamel: live strip is capsule +
   32 pt previews + SF chevrons; tier-6 glow (199) + enamel (201) undelivered.
5. **Backdrop painting** (furnace/banner/bench/stone/embers): live backdrop
   is opaque `background-forge` + tint/wash, centre not cut to jar keepout.
6. **Tier ladder colors — CLOSED Dec 16, 2026 (painted masters round 2,
   Henry-approved integration):** the commissioned jade orb is now the
   classic tier-3 art (`orb-tier3-jade`) and the faceted crystal is the
   classic Prism (`orb-tier6-prism-faceted`), so the classic ladder
   renders v17's green slot and faceted prism in strip, NEXT, held and
   in-play art. The shipped cobalt Flame master and pearlescent Prism
   master stay in the catalog byte-identical and untouched (the
   pearlescent file is the alternate/skin source). Accepted residuals
   (Henry approved integration with these named): jade runs slightly
   deeper/more saturated than v17's slot-3 with a slightly more
   pronounced swirl; the prism mosaic is slightly finer/denser and
   more saturated than v17's softer pastel prism; the round-2 furnace
   arch band is thicker and its stones more uniform than v17's
   (furnace slot filled the same round — §6, §9 addendum).
7. **CHAIN pill** 260×63 px fixed left in v17 vs live 104×26 pt pill that
   follows the aim column (flips left/right).
8. **Jar adaptations in code:** wall band vertical stretch at taller physics
   sizes, foot crop at footer shelf, 375×647 H/W 0.963 deviation, interior
   H/W 1.22 vs v17 1.200.
9. **No-reference states:** locked/used/pressed tools, pressed buttons,
   rush-off plate, small-orb claw pose — any rendering is extrapolation.
10. **Painted lettering/values** ("189,440", "1:12", "×8") are example data;
    live system-font text won't match painted glyphs.
11. **28 delivered layers are effects only** (shadow/glow/well/bounce/spill):
    they reproduce exactly at frame scale, but alone they are not a single
    complete component. The kit + §6 slots are how the rest becomes buildable
    instead of another flat image.

---

## 9. Painted kit-01 integration (Dec 15, 2026)

The §6 texture slots are filled by ChatGPT's painted kit-01
(141 transparent PNGs, 47 ids × classic/gold/frost, 852×1846
frame). Provenance: `DesignKit/kit-01/` (manifest, parts.csv,
tokens, README coordinate contract, claw guide);
`scripts/import-design-kit.py` re-imports a kit revision,
hash-verifies every part against the manifest, copies parts
byte-identical into `Assets.xcassets/kit-<theme>-<id>`, and
regenerates the Swift part/text tables in `Game/DesignKit.swift`.

Rendering: backdrop furnace/wall/banner/sparks, HUD plates,
CHAIN pill top-anchored at s = screenWidth/852; bench
bottom-anchored y' = y·s + (screenHeight − 1846·s); claw at
frame scale about the grip centre, prongs rotating about their
manifest frameAnchors for the held tier's grip diameter
(78–112px pose range, claw-guide.md); live text over blank
plates at manifest text positions; tool ready/locked painted
plates + padlock glyph, used = locked plate dimmed with check,
pressed = flash/dip overlay. Themes hot-swap classic/gold/
frost; emerald event = classic parts + `forge_banner_event` +
parameters (FEVER, chain ×8 in the staged capture, Swap
locked). Staging: `--show-design-kit-{classic,gold,frost,
emerald}`.

Implemented contract (r23 phase A, supersedes the Dec 15
"live anchors win" deviations — Codex r23 NO-GO fixes):
- **Footer at frame scale:** tools + tier rail group height
  `317·W/852` (146.2pt at 393, 160.0 at 430, 139.5 at 375),
  full width. The 94pt fit-scale (~64% size) is removed.
- **HUD band 56pt at 393, responsive** (`56·W/393`); plate row
  centred in band (430pt overlap of the fixed 54pt row gone).
  No permanent TARGET/RANK/QUEST/STREAK row-2 strip in
  gameplay — rehomed to the pause overlay (with the >=44pt
  Forge entry) and the Forge sheet. Bomb/Quench/notification/
  FIRED-status are transient overlays below the band.
- **Jar uniform fit H/W 1.20** via the shared `KitLayout.board`
  solve: 393×759 interior 302.2×362.7, foot clearance 14pt,
  claw-mount clearance 10pt, drop offset 36pt. SE (375×647)
  interior 230.9×277.0 — uniform shrink, no squash.
- **Clock semantics:** Rush/FEVER untimed — mode segment shows
  Rush best score under a trophy glyph; painted clock only for
  Rescue best clear time. Staged variants show Rush best, never
  a fake countdown.
- **Hit rects disjoint, spill excluded:** tools use physical
  plate rects (229×127 / 225×127 / 229×127 px, 15/18px gaps);
  pause/gear bounds clipped at their centre midpoint.
- **Pause glyph single:** play replaces pause, never both.
  Pressed dip/flash applies to the whole visible plate (button
  label is the plate + glyph + text), flash clipped to the
  plate silhouette.
- **CHAIN pill mirrors right at left aim** (manifest position
  otherwise), so it never covers the claw mount.
- **Live text is bundled DM Sans Bold** (`DMSans_700Bold.ttf`,
  OFL, UIAppFonts), the kit compositor font.
- **Grip registration (r23 phase B):** pose range extended
  44–160px; grip diameter equals the held orb's displayed
  diameter (radius x2 x0.88) for every droppable tier at
  360/393/430pt widths — nominal pad gap 0.0pt per side
  (acceptance `design_kit_grip_registration_per_tier`
  recomputes the pad point from the pose angle). Staged
  presets hold droppable tiers and use the same contract;
  there is no staged grip diameter. `--show-grip-{spark,
  ember,flame,ruby}` (DEBUG) stages each tier for captures.
  Visual pad contact on glass is still phase C evidence, not
  claimed here.
- Painted banner carries the hammer emblem, no lettering;
  run-context banner text is recorded in BackdropParams but
  not rendered over the cloth. Palette/banner-tint parameters
  do not recolor painted PNGs.
- **Native level/event authoring (r23 phase B):** implemented
  as JSON data (see §7 step 3). Emerald FEVER is a playable
  production level (`emerald-fever.json`: event banner, chain
  target x8, Shuffle+Bomb starting counts), not staging-only.
  The four `LevelVariant` presets remain DEBUG capture
  fixtures. Classic level follows the equipped theme cosmetic;
  other levels pin their authored theme (Gold/Frost rows stay
  locked in Forge until that theme is earned — no purchase
  path). Timed levels count down in the HUD mode segment and
  end the run at zero; untimed is the default contract.
- **Animation pass (phase B):** claw aim eases toward the drag
  target (exponential follow, ~45ms time constant, no snap;
  drop spawns at the release column), prong open/close eased,
  dropped orb starts at held 0.88 scale and settles to 1.0,
  merge pop eased with a brief under-orb glow, CHAIN pill
  springs in / count and mirror glide, NEXT orb cross-scales,
  tool plate state fades. Reduce Motion disables aim easing
  and pill motion.
- **Demo mode (DEBUG `--show-demo`):** populated board, all
  tools ready x3, live chain x4, Quench earned. In-memory
  only, level selection not persisted, purchases remain
  disabled; release builds ignore the argument.
- Orb art/tier-order vs v17 (green slot, faceted prism):
  unresolved at kit-01 integration; **closed Dec 16, 2026** by
  painted masters round 2 (see the addendum at the end of §9).

### r24 addendum (Codex r24 fixes, Dec 15)

- **Board budget re-derived from v17 itself:** held-orb→rim gap 36.9pt (80 frame px), jar foot→footer gap ~0.9pt, claw mount overlaps the HUD band. KitLayout now: dropOffset 51, footClearance 4, clawClearance 0; interior 305.8pt @393×759. Acceptance: `design_kit_held_orb_rim_gap_matches_v17`.
- **Gold grip calibration:** the gold claw painting's prong tips stop ~9 frame px short of the guide's nominal pad point; `KitLayout.gripAngleOffset(for:)` closes gold prongs by 0.065 rad. Classic/frost follow the guide exactly (frost Spark pads measured 1px from the orb edge).
- **Release continuity:** a drop released mid-ease spawns at the DISPLAYED aim, not the target column (MergeScene.dropBlob; regression `drop_spawns_at_displayed_aim_mid_flight`).
- **Tool charges:** `startingCount` grants that many charges; earning in play adds one; `maxUses` caps the balance. `toolUsesRemaining` reads the balance (`toolCharges`). Swap in Violet Fever now reads READY ×1 at start (was ×2 under the old cap-minus-spent reading).
- **Validator parity:** verify-levels.py rejects non-bool `available` and bool/non-finite numbers exactly as the Swift decoder does (self-test covers the string-"false" case).
- **Anim proof freshness:** the smoke harness requires the motion report's mtime to postdate the anim launch.
- **r25 rim-gap correction:** the r24 "rim inset" was the front lip; the painted rim's back top sits +6.1pt above mouthY (jarSpriteGeometry). dropOffset is now 75, funded by clawClearance −20 (mount rises into the HUD band behind the opaque plates, as v17's does) and footClearance 2. Gap formula in acceptance uses the sprite-geometry rim offset, not a capture estimate.

### r28 addendum (items 2–5, Dec 15)

- **Merge pop/glow sequence (item 2):** the `--show-anim` demo now runs on a fixed 3.0s cycle and records a ~20Hz timestamped timeline (pair distance, newborn pop scale, live mergeGlow alpha, cycle-relative merge times). Phases pre-merge / merge frame / glow peak / decay are asserted in `MergeScene.regressionChecks` (pre+glow) and live by the smoke harness (all four, from `anim-frames-report.json`); the contact sheet (`anim-merge-contact-sheet.png`) selects frames by measured centre brightness.
- **Gold grip calibration bounded (item 3):** `KitLayout.goldGripOffsetRange` = 0.050...0.080 rad, justified from the measured ~9 frame px tip shortfall at the ~135px gold prong lever (nominal 0.065 rad ≈ 8.8px travel); acceptance `design_kit_gold_grip_calibrated` asserts range + nominal + travel, replacing "any positive offset". Captures: `--show-grip-gold-spark` / `--show-grip-gold-ruby`.
- **Danger grace/hot-chain (item 4):** behaviour already shipped (2.0s grace, warning pulse not countdown, chain heat lowers the effective line ~20pt at x5+); r28 adds explicit named acceptance transitions (`danger_line_and_label_visible_z41`, `danger_grace_starts_on_crossing`, `danger_grace_warning_pulse_active`, `danger_clears_when_pile_drops_below_line`, `danger_hot_chain_lowers_line_and_starts_grace`), public grace accessors (`dangerGraceFraction`, `isInDangerGrace`, `stageDangerGracePile`), and the looping `--show-danger-grace` capture. No new design was invented.
- **Intro + guidance (item 5):** `IntroPhase`/`IntroContent`/`IntroOverlay` in GameView.swift — 3 story panels (forge/claw/chain), skippable, then 4 contextual guidance steps shown during first play (guidance does not suspend the scene; story does), DM Sans + kit palette, Reduce Motion = instant transitions, completion persisted at `moltenmerge.intro.completed` and never re-shown. Staging: `--show-intro[-2|-3]`, `--show-guidance-<n>`.
- **Tap-to-drop (claw priority, Henry Dec 15 16:12 PT):** claw kept exactly as-is (locked art/geometry/tokens unchanged; Henry delegated the FUNCTION choice). Primary input is now tap-to-drop: `MergeScene.tapDrop(atX:)` = setAimX (existing ~45ms easing, no snap) + the shared dropBlob path — mid-slide taps spawn at the DISPLAYED column (r24 rule extended to the tap path), edge taps clamp radius+8. Drag-aim + release-drop unchanged; both work in the same run, no toggle. GameView routes sub-10pt gestures to `GameViewModel.tapDrop`, real drags to aim/drop — one recognizer, no double-drop. Acceptance: `tap_drop_lands_at_tapped_column`, `tap_drop_edge_column_clamps_radius_plus_8`, `tap_drop_mid_slide_spawns_at_displayed`. Capture: `--show-tap-drop` cycles columns; `tap-drop-contact-sheet.png` selects frames by measured frame delta.

### Painted-masters round 2 addendum (Dec 16, 2026)

Henry approved integrating all three round-2 painted masters
(Dec 16, 2026). Delivery provenance: `DesignKit/painted-masters-round2/`
(17 PNGs + manifest.json + NOTES.md, original filenames; independent
verification: REVIEW-painted-masters-round2-2026-12-16 — disc 92.0%
of canvas, fully opaque bodies, jade strip centre exactly #0F7E0F,
furnace `left` == firebox-under-arch composite in all 3 states).

- **Jade tier 3:** `orb-tier3-jade` imageset (round-2 master);
  `GlassRenderer.orbArtAssetName` maps classic `.flame` to it.
  In-play/held/strip/NEXT all render from the master at the locked
  disc fraction (942/1024), the same contract as every shipped orb;
  the round-2 size exports (113 / held-99 / strip-63×61 /
  NEXT-43×41) are in the provenance folder. The shipped cobalt
  master `orb-tier3-flame` stays in the catalog byte-identical,
  unreferenced by classic; Gold/Frost tier 3 unchanged.
- **Faceted prism:** `orb-tier6-prism-faceted` imageset; classic
  `.prism` maps to it. The shipped pearlescent `orb-tier6-prism`
  stays in the catalog byte-identical as the alternate/skin
  source; Gold/Frost prisms unchanged.
- **Furnace slot:** §6 `backdrop-furnace-left` filled — 9 imagesets
  (`backdrop-furnace-{left,arch,firebox}-{classic,gold-tint,
  frost-tint}`). `DesignBackdropView` renders the separable
  firebox and arch layers (`FurnaceSlot` in DesignKit.swift) at
  the contract anchor [0,284], layered over the kit
  `forge_furnace` part: the slot painting supersedes the kit
  part's own furnace mouth (97% of its flame pixels fall under
  the slot painting; the residue is a thin flame sliver at the
  firebox's bottom edge, same palette) and the kit wall stays
  the backdrop behind the silhouette. No kit part was edited
  and no layout geometry changed.
- **Acceptance:** `painted_masters_jade_is_classic_tier3`,
  `painted_masters_faceted_is_classic_prism`,
  `painted_masters_furnace_slot_art_loads`; locked-asset
  verification (17 pinned) still passes — no pinned file changed.
- **Residuals Henry accepted by approving integration:** jade
  slightly deeper/more saturated than v17 slot-3, swirl slightly
  more pronounced; prism mosaic slightly finer/denser and more
  saturated than v17's softer pastel prism; furnace arch band
  thicker and stones more uniform than v17's irregular arch,
  flame more contained than v17's broad glow.
- **Pass-3 supersession (Dec 16, ChatGPT pass-2's top correction):** the r24/r28 immediate-spawn timing above is superseded — production drops now run the shared opening-before-release actuator by default: a mid-slide tap FREEZES at the displayed column and releases there after the prongs clear (spawn column unchanged; timing changed deliberately, not silently). Renamed keys: `drop_spawns_at_displayed_aim_mid_flight` → `drop_mid_flight_freezes_and_releases_at_displayed`; `tap_drop_mid_slide_spawns_at_displayed` → `tap_drop_mid_slide_freeze_open_release` (+ split diagnostics). Full contract, A/B timings and proofs: ONE-DROP.md "Pass 3".
