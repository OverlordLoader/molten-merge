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
**Base:** branch `muse/molten-design-kit-20261215` from `8609936`. Spec only —
no Swift edited, nothing committed by this lane.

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
  On device (code): HUD = 82 pt below safe-top (42 row + 2 gap + 36 row-2 +
  2 top padding); footer actual 94 pt (tools 52 + 2 + 2 + tier strip 34 + 4),
  scene reserves 104 pt below jar foot (foot sits 14 pt clear of tools).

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
Code divergence (named): live HUD is two SwiftUI rows (42+36 pt), SCORE/BEST
stacked in a 72 pt column, status line center, NEXT 82 pt inline with 40 pt
orb, flame + gear 34 pt circle buttons, row-2 single notification slot.
No RUSH segment, no pause plate. See §8.

### 1.3 Tools ×3 (octagonal plates)

| Tool | Plate px | Icon px | Label px |
|---|---|---|---|
| Shuffle (157) | [69,1492,229,127] | [147,1506,78,51] (+relief 158) | [133,1565,107,33] (+relief 160) |
| Swap (164) | [313,1492,225,127] | [398,1507,55,51] (+relief 165) | [384,1567,83,31] (+relief 167) |
| Bomb (171) | [556,1492,229,127] | [640,1504,64,58] (+relief 172) | [629,1566,88,26] (+relief 174) |

Plate = 105.6×58.6 pt @393. Gaps 15 / 18 px. Bench bounce reflections
156/163/170 ✓delivered ([0/170/415,1604,439/511/437,30], alpha ≤141).
Contact shadows 155/162/169 are gaps. Code: `(W−30)/3 × 52 pt` rounded-rect
r12, spacing 5, headline label + 9 pt READY/LOCKED/USED caption (v17 shows
no such caption).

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

Well alpha ≤255, glow alpha ≤78. Code: capsule strip, "TIERS" caption2 black,
32 pt previews, SF `chevron.right` caption2, spacing 4, padding h10/v1.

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

Code: `background-forge` 1170×2532 opaque + dim + vignette + ember emitters;
frost/gold theme wash over it; furnace glow level 0–6 = restored forge pieces.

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
- Code layout @393 pt (scene y-up, inside safe area): side margin 37.9,
  interior 317.2, floor 168.4 from bottom, mouth 555.4, danger 501.4,
  drop center 591.4. Formula: `sideMargin=max(30,0.0965W)`;
  `floor=104+135·(interior/709)+4`; `mouth=min(floor+1.22·interior, H−190)`;
  `danger=mouth−54`; `drop=mouth+36`. Interior H/W code 1.22 (v17 1.200 —
  close, named). Short-scene deviation 375×647: H/W 0.963, asserted in checks.
- Adaptations already in code (named, not silent): wall band stretches
  vertically when physics jar is taller; foot crops at footer shelf; shop jar
  tint ignored on locked jar; Frostbite recolors locked layers.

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

Painted lettering has no font spec in layout records; live text uses code
equivalents. Bounds heights: score label 21 px (9.7 pt) → `.caption2` semibold;
score value 47 px (21.7 pt) → `.title3` rounded bold, minScale 0.5; best value
32 px → `.caption2` bold; NEXT label 26 px → `.caption` bold; chain label
38 px → AvenirNext-Bold 15 pt in pill; tool label 33 px → `.headline` bold +
9 pt black state; danger label AvenirNext-Bold 11 pt.
Spacing pt: HUD outer 12, inner 10, spacing 6; tools spacing 5, height 52;
tier strip spacing 4, preview 32; NEXT orb 40; HUD buttons 34.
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
banner cloth tint/text/emblem · backdrop accent tint + furnace glow level
(0–6 forge pieces) · HUD values/labels · rush on/off · chain count/on-off ·
tool ready/locked/used · tier-strip orb contents (equipped theme set) ·
claw accent (brass ↔ frost steel-blue) · orb theme set classic/gold/frost ·
jar tint ember/frost (non-locked path only) · HUD row-2 event pill text ·
grip/NEXT/tier glow tints (follow tier color) · drop mix / target / timer
(level data, within tier geometry).

**NEVER changes:** jar proportions (interior 709 px, rim/wall/foot bands) ·
orb art + tier radii · every component anchor/bound in §1 · grip slot
(±57 px contacts, 88 pt prong span) · danger geometry (mouth−54 pt) ·
physics walls/floor · z-order · scale rule (no vertical stretch).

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
| `backdrop-furnace-left` | 226×581 | [0,284] (arch [0,303,190,541], firebox [0,363,120,151]) | classic, gold-tint, frost-tint | transparent centre |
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
3. **Level:** set target score/milestone, drop weights (within Spark…Ruby),
   rush timer on/off + duration, tool availability (ready/locked per tool),
   chain threshold. HUD values, rush inset state, tool states render from data.
4. **Theme:** pick orb set (classic/gold/frost art already shipped) or define
   burst hexes per tier from sampled medians; set claw accent, HUD stroke,
   tool ready fill/stroke, theme wash, jar tint from §2.3 pattern
   (one accent + dark pair + wash @0.16–0.38). Tint grip/NEXT/tier glows to tier colors.
5. **Event:** banner cloth tint + emblem swap (slot layer), backdrop accent
   tint, furnace glow level, HUD row-2 pill text, event skin = theme block
   gated by week set (Cosmetics pattern). No anchor moves.
6. **Verify against kit:** overlay at 393 pt — HUD top, claw grip contacts,
   jar rim/floor, tool plates, tier centers must land on §1 bounds;
   danger = mouth−54 pt; check 375 pt width (short-scene deviation named)
   and 430 pt. Screenshot classic/gold/frost + rush on/off + chain on.
7. **Ship gate:** Henry thumbs-up = LOCKED, his word on glass = COMPLETE.
   Anything in §8 that the variant touches gets named in the submission,
   not hidden.

Worked example (Frost Week event, ~15 min): orb set = frost art, claw accent
`#9EBDE0/#4D6B99`, HUD stroke `#5999F2`, tool ready `#1A477A` stroke
`#73BFFF`, wash `#1A4DA6` @0.38, banner tint steel-blue, pill "FROST WEEK",
rush on 1:12, tools ready/locked/ready. Zero new pixels.

---

## 8. Honest can't-match list vs v17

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
6. **Tier ladder colors:** v17 strip slot 3 green (jade) vs shipped Classic
   Flame cobalt — strip can't match both v17 and shipped orbs simultaneously.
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

Named deviations from the kit frame (live anchors win):
- Tools + tier rail group fit-scales uniformly into the locked
  94pt footer (scale 94/317 ≈ 0.297 at any phone width) instead
  of frame scale — at frame scale the 146pt group would cover
  the jar floor and pile, because the live jar sits lower than
  the kit frame's jar. Jar geometry, footer reserve, and
  aim/drop clearance are unchanged.
- HUD plate row sits in the locked 82pt HUD band (row 1 54pt +
  row-2 live slot 24pt); the CHAIN pill renders at its manifest
  position below the band.
- Grip pose clamps to 78–112px: Spark/Ember grip looser than
  the orb, Flame exact, Ruby pads tuck under the orb.
- Live mode/timer segment keeps existing semantics (RUSH best;
  Rescue best clear time) — Rush is untimed; staged captures
  show the kit levels' mode/timer values.
- Painted banner carries the hammer emblem, no lettering;
  run-context banner text is recorded in BackdropParams but
  not rendered over the cloth.
