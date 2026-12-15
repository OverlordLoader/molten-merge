# Molten Merge · design tokens

Use this sheet with **plate-recipes.md** for measured bevel profiles and **claw-guide.md** for the shoulder pivots. The JSON equivalents are in **source/themes.json** and **source/layout.json**. All colours are encoded sRGB. All lengths below use native pixels at 852 × 1846.

## Palette

Read each ramp in order, starting with index 0. The six metal colours run from the deepest edge to the broad reflection and finally the white filament. The three face colours run from the upper plane to the lower plane. RUSH runs from hot to dark. Glass describes compatible accents for future UI. The metalMix and forgeMix fractions control the colour remap of the claw and scenery. A value of 0 retains the painting. A value of 1 uses the new ramp for all tones. The spark colour sets the outer ember glow.

| Token | Classic warm | Molten gold | Frostbite cold |
|---|---|---|---|
| metal 0 | #310F0A | #391703 | #071837 |
| metal 1 | #8E3A12 | #9C5006 | #235790 |
| metal 2 | #D87D24 | #F5A00D | #509FCD |
| metal 3 | #FFC963 | #FFDD40 | #8FE5FF |
| metal 4 | #FFF6CA | #FFF59E | #DBFAFF |
| metal 5 | #FFFFFF | #FFFFED | #FFFFFF |
| face 0 | #483D3C | #57441D | #324765 |
| face 1 | #302725 | #382911 | #203047 |
| face 2 | #211714 | #221503 | #111A30 |
| enamel 0 | #161316 | #241F0E | #101F37 |
| enamel 1 | #0C0A0E | #140F07 | #0D1529 |
| enamel 2 | #07070B | #0F0903 | #070A13 |
| rush 0 | #FF5306 | #FFAD00 | #08D6FF |
| rush 1 | #9B0D04 | #A04603 | #1453A2 |
| rush 2 | #390304 | #461601 | #0B224B |
| accent | #FF8B22 | #FFB60A | #36D8FF |
| glint | #FFF6D5 | #FFF8AD | #E9FCFF |
| title | #FFE080 | #FFDB3C | #9DEEFF |
| ink | #FFF5DD | #FFF8DF | #F0FCFF |
| soft | #DFD5F2 | #FFE497 | #C4CEFF |
| cloth | #8C1121 | #CA7104 | #174FC0 |
| electric | #FFBD06 | #FFDB26 | #8DEAFF |
| low | #090506 | #090502 | #040811 |
| forge 0 | #030205 | #070402 | #020614 |
| forge 1 | #201519 | #241607 | #0C1628 |
| forge 2 | #452117 | #503007 | #123054 |
| forge 3 | #A44718 | #AC5D04 | #175F99 |
| forge 4 | #F98014 | #FFAA05 | #24AEF3 |
| forge 5 | #FFC03B | #FFDF27 | #70E3FF |
| forge 6 | #FFFFB9 | #FFFFC8 | #F4FFFF |
| plateGlow | #FF720A | #FFD02C | #3EC7FF |
| glass 0 | #FFFDF1 | #FFFFE3 | #F2FFFF |
| glass 1 | #FFD284 | #FFE86B | #AAEFFF |
| glass 2 | #CB5A15 | #F79917 | #219DE5 |
| glass 3 | #381312 | #361901 | #08193A |
| glass 4 | #81C7FF | #FFECAC | #A190FF |
| metalMix | 0 | 0.77 | 0.95 |
| forgeMix | 0 | 0.8 | 0.97 |
| spark | #FF4203 | #FFB60A | #36D8FF |

The Emerald Run event replaces the fabric tint with **#00A084**. The hammer emblem, pole, layout and bevel profiles retain the selected base theme. Locked text uses #B6B3B7. Text shadow uses #150705. Locked hardware uses the neutral ramp in **plate-recipes.md**.

## Typography and live values

Use DM Sans Bold, weight 700, from the included OFL file. The compositor registers the internal alias Molten. The second coordinate is the centre of the measured ink box. The maximum width includes the outline. Measure the sum of glyph advances plus tracking and outline. Scale down uniformly only if this width exceeds the limit. Format scores with English grouping and time as minutes with two second digits.

| Field | Centre x, y | Size | Max width | Ink | Stroke | Tracking |
|---|---|---:|---:|---|---:|---:|
| SCORE | 126, 95 | 26 | 111 | title | 0.18 | 0.85 |
| score | 130, 143 | 46 | 199 | ink | 0.5 | 0.1 |
| BEST | 328, 97 | 24 | 93 | soft | 0.18 | 1.45 |
| best | 330, 139 | 32 | 145 | soft | 0.18 | 0.2 |
| mode | 508, 97 | 27 | 85 | title | 0.18 | 1 |
| timer | 515, 140 | 35 | 89 | ink | 0.18 | 2.5 |
| NEXT | 633, 94 | 23 | 80 | ink | 0.18 | 1.65 |
| CHAIN | 143, 250 | 32 | 103 | ink | 0.18 | 0.65 |
| chain | 231, 250 | 45 | 62 | electric | 0.5 | 0 |
| shuffle | 186, 1579 | 32 | 174 | ink | 0.18 | 0.14 |
| swap | 426, 1582 | 32 | 159 | ink | 0.18 | 0.35 |
| bomb | 672, 1579 | 32 | 170 | ink | 0.18 | 0.35 |

Capitalized field keys are static headings. Lowercase score, best and chain hold dynamic values. The tool names are editable strings. Paint a 1.35 px downward shadow with 3.2 px blur, widening the outline by 1.05 px for that pass. Add a glow in plateGlow on score at 2.2 px blur and on mode and multiplier at 6 px blur. Draw the face last. A separate padlock replaces the tool glyph. Keep the tool name readable when locked.

## Light and material construction

- **Brass.** Use metal 0–5 at normalized ramp positions 0, 0.2, 0.4, 0.6, 0.8, 1. Drive that ramp using the side, top and bottom positions in **plate-recipes.md**. Thin HUD ridges span 3.94 px, heavy octagonal tool ridges 9.88 px. Each has an alternating highlight, groove, and second reflected edge. The contact shadow is #030103. The metal grain uses deterministic coordinates.
- **Glass accents.** For new glints only, stroke a 3.25 px lip and use a 2 px outer blur. Across the stroke, place glass indices 0, 1, 2, 3, 4, 0 at 0%, 12%, 37%, 68%, 90%, 100% with opacity 97%, 82%, 54%, 32%, 55%, 88%. The final cool reflected band is intentionally narrow. This recipe does not change the game's vessel.
- **Claw.** Start from the new high-resolution painting, integrate 25 subpixel samples, and add the shaft with the brass and steel gradients in **source/claw.cjs**. The visible grip ranges from 78 to 112 px. The hub has its own incandescent insert. The environment module remaps metal for alternate themes with index positions 0, 0.23, 0.43, 0.68, 0.91, 1 and mixes in 77% of the gold or 95% of the cold grade.
- **Enamel glyphs.** Draw at 6×, shade the upper-left edge, darken the lower lip, then resolve to native. The primary face uses ink. The cap uses metal 5. Mix the foot toward metal 3 by 14%. The lightning bolt and links use electric and glint. **source/symbols.cjs** contains all glyph paths.
- **Forge.** Reuse the three original paintings in the package. For the environment tone curve calculate intensity as (0.54 × max channel + 0.30 × green + 0.16 × blue) / 255. Interpolate forge 0–6 at 0, 0.085, 0.18, 0.36, 0.55, 0.76, 1. Classic keeps its native warm tones. Gold mixes the colour grade at 80% and Frostbite at 97%. The environment renderer grades the furnace and bench independently. Cloth colouring preserves a neutral underlayer for shadow folds.
- **Orb light.** Only when a game texture is supplied, place an accent-coloured radial falloff behind it. Radius is 74% of the solid diameter. Alpha decreases from 40% to 28%, 12%, and zero at radial fractions 0, 0.52, 0.76 and 1.

## Geometry

The bar spans x 14–573 and y 67–181. The bar-to-NEXT gap is 8 px. Pause begins 10 px beyond NEXT. Gear begins 12 px past pause. CHAIN begins at (21, 219). Tool top is y 1492. Both inter-button gaps, all radii, material insets and slot diameters are specified in **plate-recipes.md**.

The jar opening spans (14, 471) to (838, 1457). Its curved rim and shoulder cutout are defined in **source/environment.cjs**. The bench starts at y 1387 behind the foot. The held slot and 40 px NEXT preview are independent of the six tier sockets. Set the origin at the upper left. Use a uniform scale and centre the design frame. Apply safe-area offsets to the parent to avoid stretching the chrome.
