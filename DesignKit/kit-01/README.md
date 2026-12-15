# Molten Merge • Design kit 01

**852 × 1846 native pixels · 3 themes · 4 level previews · 141 transparent parts**

The kit is ready for Henry’s visual review. Its proposed baseline is Classic warm. The existing jar, held orb, NEXT orb and six tier orbs remain game inputs. The large clear area in the full-frame proofs is the jar opening.

## Review the kit

1. View [the comparison](review/Molten-Merge-Comparison.png) at 100%. The left column is the locked art. The right column is Classic, built from separate parts. Zoomed details show the grip, banner, furnace and tool edge.
2. Open [the four layouts](review/Molten-Merge-Variants.png). This board brings the top and bottom regions together without scaling them. The [full frames](proofs/) preserve the empty centre.
3. Open [the material sheet](review/Materials.png) for blank controls, both tool finishes, cloth colours and isolated glyphs. [The grip check](review/Grip-Check.png) uses fine cyan circles to show the contact points.
4. Open [Molten-Merge-Studio.html](Molten-Merge-Studio.html) in a desktop browser after download. It runs locally with the artwork and typeface embedded. Select **Emerald Run**, then choose **Classic warm**. The bar, plate geometry, chamber and pivots stay registered while the event changes cloth, values, mode, grip and lock state.

| Layout | Theme | Grip | Live values | Tool change |
|---|---|---:|---|---|
| [Classic warm](proofs/classic.png) | Classic | 112 px | 189,440 • RUSH 1:12 • ×8 | All ready |
| [Molten gold](proofs/gold.png) | Gold | 94 px | 42,850 • RUSH 1:51 • ×5 | Bomb locked |
| [Frostbite](proofs/frost.png) | Frost | 78 px | 76,230 • RUSH 0:56 • ×3 | Shuffle locked |
| [Emerald Run, level 24](proofs/emerald.png) | Classic + event cloth | 94 px | 318,750 • FEVER 0:42 • ×12 | Swap locked |
| [Blank hardware](proofs/classic_blank.png) | Classic | 112 px | Text and glyphs off | All ready |

### Visual differences to judge

| Part | What changed from the locked illustration |
|---|---|
| Claw | The shoulder pivots support a 78–112 px grip. The elbow fasteners are larger, the light in the hub is taller and the tips curve more sharply. The visible top support uses the rigid post seen in the target. |
| HUD | The same three fields share a continuous rim. DM Sans Bold has slightly heavier strokes. The machined highlights are more even. |
| Tools | The corner bevels and steel grain are smoother. The gunmetal plate with a separate padlock is a new locked state. The reference shows only ready controls. |
| Tier rail | Six thin inset rings mark the empty slots. Their diameters increase from 54 to 87 px. The reference shows filled slots, so the empty appearance is a design choice. |
| Forge | The new fire has more distinct tongues, the hammers stand out from the cloth and the reflected pool of light on the bench is narrower. |

Gold, Frostbite and the Emerald event are proposed colour treatments. Only Henry’s approval establishes a new visual baseline. Once approved, preserve the ZIP and its checksum list as the baseline for future levels.

## Make a level without drawing

1. Choose a preset in the Studio. Choose a theme and a standard or event banner. Set score, best, mode, seconds and chain. Tap any tool to change its state. Set the visible grip diameter and inspect **Grip**, **HUD**, **Tools** or **Tiers**.
2. To check actual game textures, use **Fit existing game art**. Choose a destination and load a transparent PNG. A full-frame jar keeps its registration. A tight jar image fills the rectangle at (14, 471) with dimensions 824 × 986. Use tightly trimmed orbs with no outer glow padding. The compositor preserves their aspect ratios.
3. **Show fit guides** affects only the preview. **Blank plates** hides labels, glyphs, the NEXT orb and tier art. It retains the selected hardware, the environment and any supplied jar or held piece.
4. **Save level JSON** records the values, palette key, cloth choice, grip and states. **Load JSON** restores those fields. Imported textures stay on the device and must be supplied separately when reopening a level. **Export PNG** saves the transparent 852 × 1846 assembly with any attached textures and without the guides.
5. To try an additional level, load [sample-level.json](sample-level.json). Winter Night combines Frostbite, the event banner, an 87 px grip, a seven-digit score and a locked Swap. It uses the same 47-part set.

## Files for implementation

| File or directory | Use |
|---|---|
| [manifest.json](manifest.json) | Source of truth for the frame, themes, slots, poses, per-part coordinates and SHA-256 hashes. Each proof records draw IDs, transforms and measured text fields. |
| [parts.csv](parts.csv) | One row per native PNG including origin, size, local and frame pivots, depth and state. |
| [parts/](parts/) | 47 matching sprite IDs per theme. Six scenery layers, five mechanism layers, nine HUD pieces, six tool plates, seven rail pieces and fourteen glyphs. |
| [Design-Tokens.md](Design-Tokens.md) | Exact colour ramps, material mixes, light, glass and type metrics. |
| [plate-recipes.md](plate-recipes.md) | Surface dimensions, insets, radii, chamfers, bevels, falloffs and locked metal recipe. |
| [claw-guide.md](claw-guide.md) | Grip geometry, movement, pivot arithmetic, fit range and release position. |
| [source/](source/) | Rebuild scripts, new high-resolution art, typefaces, palette and level JSON, runtime renderer and Studio template. |
| [verification.json](verification.json) and [clean-build.json](clean-build.json) | Recomposition, alpha, text and state checks, plus the independent rebuild and temporary theme test. |
| [SHA256SUMS.txt](SHA256SUMS.txt) | File hashes for the delivered revision, excluding the checksum list itself. |

### Coordinate contract

Use a top-left origin, positive x right and positive y down. Sort by increasing `z` and keep array order on ties. Draw with normal source-over in sRGB. Each file is straight RGBA8. A transparent 2 px border surrounds its visible pixels. Origins near the edge may be negative. Clip against the frame once. Keep the parent scale uniform and align it within the device’s safe area.

Draw the unrotated image at `x,y`. For rotation, translate to `frameAnchor`, rotate by clockwise degrees converted to radians, and draw at `−anchor[0],−anchor[1]`. Each `frameAnchor` equals the PNG origin plus its local pivot. `bounds` gives the occupied rectangle without the clear border. The physical control dimensions in the plate guide exclude light spill and are more suitable for hit testing.

| Order | Assembly |
|---|---|
| 1–7 | Furnace, right wall, bench, one banner, sparks. The transparent cutout passes through the scenery. |
| Game | Place the existing jar and game contents at their registered scene position. Keep the game’s own front/back glass and orb ordering. |
| 20–24 | Post, mount, left prong, right prong and lit hub. Apply the pose for the current grip to both shoulders. |
| Held piece | Put the held orb at the returned centre, covering the inner pads. On release, convert its centre to game coordinates. |
| 40–46 | Select one state per tool. Add the rail, NEXT, pause, gear and CHAIN, then bar faces, common rim, wells and dividers. |
| 68 and above | Add glyphs. A locked tool substitutes the padlock, shifted from Shuffle by the difference in frame centres. Add the NEXT and tier textures. Draw the 12 text fields last. |

### Runtime example

The shared renderer in [source/compose.js](source/compose.js) supports Canvas 2D. Pass decoded PNGs indexed by ID for the active theme. Register the bundled bold font as `Molten` at weight 700 before drawing. A native port can consume the same manifest and reproduce the same order.

```js
const { paint, validate } = require('./source/compose.js')
const manifest = require('./manifest.json')

function drawLevel(context, level, imagesById, gameTextures = {}) {
  validate(manifest, level)
  context.clearRect(0, 0, 852, 1846)
  return paint(context, manifest, level, imagesById, {
    assets: gameTextures,
    blank: false
  })
}
```

The optional texture keys are `jar`, `held`, `next` and `tier1` through `tier6`. The returned `grip` array contains x, y and diameter. The renderer reads only the supplied level, assets and manifest. Use live game values when calling it again. No text is embedded in the plate textures.

## Rebuild or extend the kit

The prebuilt PNGs and standalone Studio work without Node. The rebuild uses Node 24.24.0 on Linux and the direct dependency versions pinned in [package.json](package.json). In a development copy, run the following from the unpacked kit root.

```sh
npm install
npm test
node source/render-level.cjs sample-level.json winter-proof.png
```

The last command renders an additional frame from the existing sprite files. It takes a fresh output path and leaves the original proofs unchanged. Use the following steps to register a permanent preset or palette.

1. For a new level, copy a record in [source/levels.json](source/levels.json) and append it with a unique lowercase ID and display name. Keep the four baseline presets. Choose a theme key, `standard` or `event`, an integer score and best from 0 through 99,999,999, a short uppercase mode of 1–6 characters, seconds from 0 through 5,999, chain from 1 through 99 and a grip of 78–112 px. Set each tool to `ready` or `locked`. Keep the same field names as the sample.
2. For another theme, duplicate a complete entry in [source/themes.json](source/themes.json). Set its key and `id` to the same unique lowercase identifier. Change the display name and six-digit sRGB hex values. Retain the array lengths and darkest-to-lightest metal order. Set `metalMix` and `forgeMix` between 0 and 1. Higher fractions move the painting further toward the selected ramps. Use `cloth` for the standard banner. `eventCloth` in [source/layout.json](source/layout.json) sets the shared alternate fabric.
3. Add a level using the new theme so it has its own proof. Keep the existing coordinate, shape and typography tokens for visual compatibility.
4. Run the two commands below. The rebuild regenerates sprites, tables, native proofs, the Studio, token sheet, variant board and material sheet. The test independently composites each proof from disk, checks the fit and exercises the Studio scripts. The comparison sheet is a fixed review record for this release. Recreate a grip inspection image with `node source/claw.cjs new-grip-check.png`.

```sh
npm run rebuild
npm test
```

5. Compare the unchanged baseline PNG hashes against the original revision. Review each new frame with real game textures attached. Package the new configuration and its verified outputs together. Keep the approved parent revision available.

## Artwork and test scope

The three raster inputs under `source/masters/` were created for this commission from text prompts. They supply the new claw, forge and fabric paintings. Retain them to reproduce the artwork without another generation. The post, joints, material shaders, plate profiles, glyphs and layout are defined in the supplied code. The DM Sans font files are supplied under the [SIL Open Font License](source/fonts/OFL.txt).

The only pixels from Image 1 appear in the reference column of the requested comparison sheet. No build, editor or runtime module reads that sheet. The existing jar and orbs are excluded from all production layers, native proofs and sources.

The checks cover PNGs, geometry, draw order, static contact, text bounds and deterministic rendering in the tested Node environment. The Studio test uses a Canvas implementation and simulated browser controls. Browser font smoothing may vary. Device safe areas, game physics and final registration against the live app require an in-game review.

