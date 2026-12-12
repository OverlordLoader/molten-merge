#!/usr/bin/env python3
"""Package O: hash-pin the locked Molten v17 jar + Gold/Frost masters.

Henry thumbs-upped Molten v17 (Dec 12, 2026) = LOCKED, wire as-is,
no restyle. The shipped jar layers must stay byte-identical to the
v17 pack's game layers 01/03/04/05/06; layer 02 (baked contents)
must NOT ship (live physics orbs are the contents). Gold/Frost orb
masters are likewise locked and sourced from masters, never
extracted from the v16/v17 flattened export — their catalog files
are pinned here so a swap, recolour, or extraction fails CI.

Locked full-frame composite (v17 == v16, byte-identical):
  492688114bc21d51ca64cd5eb25cec62190f74ea0b6cc55e67064d4be2cfbf36
The composite itself is not shipped; the six game layers recompose
the jar/blank exactly (verified in evidence, Package O notes).

Usage: verify-locked-jar.py [--self-test]
--self-test proves falsifiability: a mutated pin must be rejected.
"""
import hashlib
import json
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "MoltenMerge" / "Assets.xcassets"

# asset name -> (sha256, (width, height))
PINNED = {
    # Locked v17 game layers (852x1846 full-canvas, straight alpha)
    "jar-v17-rear": ("a0dfc23ec7d795bfa7334f3738c17aea192aa701e4957eb6ef23691f88382a3f", (852, 1846)),
    "jar-v17-frame": ("f97364ba786d859fee19f32b590d5b3cae80b683a100aacaffac944163e28b08", (852, 1846)),
    "jar-v17-front-tint": ("d3b097c75be60c7edc3e78149e748198cd46e446dc842d520d45c699f9285b47", (852, 1846)),
    "jar-v17-foot": ("de766562defd83d8a5d18e75b1bb5a02c92a49906f1cd10e0f11ee8820c5fa3d", (852, 1846)),
    "jar-v17-highlights": ("c9a47893c567e44f507f3607b0089c5c7d3c40a7afa2e0e15223cf4c3023a238", (852, 1846)),
    # Locked Gold masters, tier1..tier6
    "orb-gold-tier1-spark": ("e83df00fef6fcf68680e5df3f602fc1f5521edfb70f1c9bf03b94fb05f2b32e5", (1024, 1024)),
    "orb-gold-tier2-ember": ("0bf7784d495b1c60a3ab7394ddc5354e030298e433493cb013e264f43be590e1", (1024, 1024)),
    "orb-gold-tier3-flame": ("8bd76df073f074271fcf0433cf2e6792aa1724584549d8ddfcfd817320049541", (1024, 1024)),
    "orb-gold-tier4-ruby": ("961b38879350c0963e10dba7cdb3308bfb7e13ef820c0f1b12d99b93ddbdc529", (1024, 1024)),
    "orb-gold-tier5-violet": ("a173870048342c70a1bdf39ad8f5cf4f15dfd48a268b337beceba7597c9e927b", (1024, 1024)),
    "orb-gold-tier6-prism": ("6d43f54760711cb30cc560d99f2a013e9fe995a0fa22dc419bfe8c7187b2799e", (1024, 1024)),
    # Locked Frost masters, tier1..tier6
    "orb-frost-tier1-spark": ("93c9c2499bb61ec354ce8fff8d13a31a85fa571c10e698dc82310958b5027620", (1024, 1024)),
    "orb-frost-tier2-ember": ("897d9e87f2be2cc91e681d25186c675068017be0ace64f136d77f03ab755d51e", (1024, 1024)),
    "orb-frost-tier3-flame": ("015d74012caa4c765327cc50b4d7bbb10bc2eb4aa0e3246eb1f85ccfbdbeda8c", (1024, 1024)),
    "orb-frost-tier4-ruby": ("0e57e31f0d3c34d4fa0cb3f036e3127972f1cf7256433110ab1efbfbe2d831b4", (1024, 1024)),
    "orb-frost-tier5-violet": ("db5ef01e4e2192aa65054be281bc88625e86a65e1bedb64cb8161f2cea10d003", (1024, 1024)),
    "orb-frost-tier6-prism": ("1e97b6c963890d4f51e5c9bb2db66d3dacd1faf0f39c2103a462d3ba846a88a0", (1024, 1024)),
}

FORBIDDEN = ["jar-v17-contents"]  # baked pile must never ship
# Layer 02 bytes under ANY name must never ship (r18).
FORBIDDEN_SHA256 = {
    "2906fa0c1b1e8beaaef8a419346ee22c503052ac397624fe9af32bb6b08d77b2",
}


def png_size(path):
    data = path.read_bytes()[:24]
    if data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        raise ValueError(f"{path}: not a PNG")
    return struct.unpack(">II", data[16:24])


def verify(pinned):
    errors = []
    for name, (sha, size) in pinned.items():
        imageset = CATALOG / f"{name}.imageset"
        png = imageset / f"{name}.png"
        contents = imageset / "Contents.json"
        if not png.exists():
            errors.append(f"{name}: missing {png}")
            continue
        actual = hashlib.sha256(png.read_bytes()).hexdigest()
        if actual != sha:
            errors.append(f"{name}: sha256 {actual} != pinned {sha}")
        if png_size(png) != size:
            errors.append(f"{name}: size {png_size(png)} != {size}")
        try:
            meta = json.loads(contents.read_text())
            files = [i.get("filename") for i in meta.get("images", [])]
            if files != [f"{name}.png"]:
                errors.append(f"{name}: Contents.json maps to {files}")
        except Exception as exc:  # noqa: BLE001 - report, don't crash
            errors.append(f"{name}: Contents.json unreadable: {exc}")
    for name in FORBIDDEN:
        if (CATALOG / f"{name}.imageset").exists():
            errors.append(f"{name}: baked contents layer must not ship")
    for png in CATALOG.glob("*.imageset/*.png"):
        if hashlib.sha256(png.read_bytes()).hexdigest() in FORBIDDEN_SHA256:
            errors.append(f"{png}: baked contents bytes must not ship")
    # Front glass must never sheet over the moving pile (r18):
    # interior alpha of front layers stays near-transparent.
    # Measured Dec 12: mean 0.4-1.4/255, <=1.8% px above 10.
    try:
        from PIL import Image
        for name in ("jar-v17-frame", "jar-v17-front-tint",
                     "jar-v17-foot", "jar-v17-highlights"):
            png = CATALOG / f"{name}.imageset" / f"{name}.png"
            if not png.exists():
                continue
            interior = Image.open(png).split()[3].crop((71, 660, 780, 1322))
            hist = interior.histogram()
            total = sum(hist)
            mean = sum(i * n for i, n in enumerate(hist)) / total
            frac = sum(hist[11:]) / total
            if mean > 5 or frac > 0.05:
                errors.append(
                    f"{name}: interior alpha mean {mean:.2f} frac>10 "
                    f"{frac:.3f} exceeds sheet-over-pile bound")
    except ImportError:
        errors.append("Pillow unavailable: interior-alpha gate "
                      "cannot run (CI installs Pillow)")
    return errors


def main():
    if "--self-test" in sys.argv:
        mutated = dict(PINNED)
        name = "jar-v17-rear"
        sha, size = mutated[name]
        mutated[name] = ("0" + sha[1:], size)
        errors = verify(mutated)
        # Exactness (r18): the ONLY error may be the mutated pin;
        # any other error means the gate is broken, not falsifiable.
        if len(errors) != 1 or not errors[0].startswith(f"{name}: sha256"):
            print(f"SELF-TEST FAIL: expected exactly the mutated-pin "
                  f"error, got {errors}")
            return 1
        print("self-test ok: mutated pin rejected, no other errors")
    errors = verify(PINNED)
    if errors:
        print("LOCKED JAR VERIFY FAIL")
        for error in errors:
            print(" -", error)
        return 1
    print(f"locked jar verify ok: {len(PINNED)} pinned assets, "
          f"{len(FORBIDDEN)} forbidden absent")
    return 0


if __name__ == "__main__":
    sys.exit(main())
