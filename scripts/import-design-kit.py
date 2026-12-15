#!/usr/bin/env python3
"""Import the ChatGPT painted design kit (kit-01) into the app.

Source kit: 852x1846 frame, parts/<theme>/<id>.png (47 ids x
classic/gold/frost = 141 transparent PNGs), manifest.json is the
coordinate contract (top-left origin, draw at x,y incl. 2px gutter,
sort by z, rotate about frameAnchor).

This script is the reproducible import step:
  1. Verifies every part PNG's sha256 against manifest.json.
  2. Copies each PNG byte-identical into
     MoltenMerge/Assets.xcassets/kit-<theme>-<id>.imageset/
     (single universal image; no pbxproj change needed because the
     catalog itself is the resource).
  3. Copies provenance docs (manifest.json, parts.csv,
     Design-Tokens.md, README.md, claw-guide.md) into
     DesignKit/kit-01/ — proofs/review/source masters are NOT
     copied (size; the kit ZIP stays the archive of record).
  4. Regenerates the part/text tables in
     MoltenMerge/Game/DesignKit.swift between the
     BEGIN/END GENERATED KIT TABLE markers, from the manifest, so
     Swift geometry cannot drift from the kit by hand-editing.

Usage: python3 scripts/import-design-kit.py [kit-dir]
Default kit-dir: ~/workspace/gaming-apps/molten-design-kit-01
"""
import hashlib
import json
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "MoltenMerge" / "Assets.xcassets"
DOCS_OUT = ROOT / "DesignKit" / "kit-01"
SWIFT = ROOT / "MoltenMerge" / "Game" / "DesignKit.swift"
BEGIN = "// BEGIN GENERATED KIT TABLE"
END = "// END GENERATED KIT TABLE"


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def num(value) -> str:
    if isinstance(value, int):
        return str(value)
    return repr(float(value))


def main() -> int:
    kit = Path(sys.argv[1]).expanduser() if len(sys.argv) > 1 else \
        Path.home() / "workspace/gaming-apps/molten-design-kit-01"
    manifest = json.loads((kit / "manifest.json").read_text())
    assert manifest["frame"] == [852, 1846], manifest["frame"]

    themes = sorted(manifest["parts"].keys())
    assert themes == ["classic", "frost", "gold"], themes
    reference = manifest["parts"]["classic"]
    assert len(reference) == 47, len(reference)

    # Geometry must be identical across themes (only pixels differ);
    # the Swift table stores one geometry row per id.
    for theme in themes:
        parts = manifest["parts"][theme]
        assert [p["id"] for p in parts] == [p["id"] for p in reference]
        for part, ref in zip(parts, reference):
            for key in ("x", "y", "w", "h", "anchor", "frameAnchor",
                        "z", "state", "bounds"):
                assert part[key] == ref[key], (theme, part["id"], key)

    count = 0
    for theme in themes:
        for part in manifest["parts"][theme]:
            src = kit / part["file"]
            digest = sha256(src)
            assert digest == part["sha256"], (src, digest)
            name = f"kit-{theme}-{part['id']}"
            imageset = CATALOG / f"{name}.imageset"
            imageset.mkdir(parents=True, exist_ok=True)
            dest = imageset / f"{name}.png"
            shutil.copyfile(src, dest)
            assert sha256(dest) == digest, dest
            contents = {
                "images": [{"filename": f"{name}.png",
                            "idiom": "universal"}],
                "info": {"author": "xcode", "version": 1},
            }
            (imageset / "Contents.json").write_text(
                json.dumps(contents, indent=2) + "\n")
            count += 1
    assert count == 141, count

    DOCS_OUT.mkdir(parents=True, exist_ok=True)
    for doc in ("manifest.json", "parts.csv", "Design-Tokens.md",
                "README.md", "claw-guide.md"):
        shutil.copyfile(kit / doc, DOCS_OUT / doc)

    # --- Generated Swift tables -------------------------------------
    lines = [BEGIN + " (scripts/import-design-kit.py; do not hand-edit)"]
    lines.append("extension KitLayout {")
    lines.append("    static let parts: [KitPartSpec] = [")
    for p in reference:
        lines.append(
            "        KitPartSpec(id: \"%s\", x: %s, y: %s, w: %s, h: %s, "
            "anchorX: %s, anchorY: %s, frameAnchorX: %s, "
            "frameAnchorY: %s, z: %s, state: \"%s\"),"
            % (p["id"], num(p["x"]), num(p["y"]), num(p["w"]),
               num(p["h"]), num(p["anchor"][0]), num(p["anchor"][1]),
               num(p["frameAnchor"][0]), num(p["frameAnchor"][1]),
               num(p["z"]), p["state"]))
    lines.append("    ]")
    lines.append("    static let textFields: [String: KitTextSpec] = [")
    for key, spec in manifest["layout"]["text"].items():
        cx, cy, size, max_w, token, _stroke, tracking = spec
        lines.append(
            "        \"%s\": KitTextSpec(centerX: %s, inkCenterY: %s, "
            "sizePx: %s, maxWidth: %s, colorToken: \"%s\", "
            "trackingPx: %s),"
            % (key, num(cx), num(cy), num(size), num(max_w), token,
               num(tracking)))
    lines.append("    ]")
    tiers = manifest["layout"]["tiers"]
    lines.append("    /// Tier well slots: (centerX, centerY, orbDiameterPx).")
    lines.append("    static let tierSlots: [(CGFloat, CGFloat, CGFloat)] = ["
                 + ", ".join("(%s, %s, %s)" % tuple(num(v) for v in t)
                             for t in tiers) + "]")
    grip = manifest["layout"]["grip"]
    nxt = manifest["layout"]["next"]
    lines.append("    static let gripSlot = (x: CGFloat(%s), y: CGFloat(%s), "
                 "diameter: CGFloat(%s))" % tuple(num(v) for v in grip))
    lines.append("    static let nextSlot = (x: CGFloat(%s), y: CGFloat(%s), "
                 "diameter: CGFloat(%s))" % tuple(num(v) for v in nxt))
    lines.append("}")
    lines.append(END)
    generated = "\n".join(lines)

    swift = SWIFT.read_text()
    start = swift.index(BEGIN)
    stop = swift.index(END) + len(END)
    SWIFT.write_text(swift[:start] + generated + swift[stop:])
    print(f"imported {count} parts, docs -> {DOCS_OUT}, "
          f"table -> {SWIFT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
