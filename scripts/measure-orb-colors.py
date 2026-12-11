"""Rendered-pixel tier colour proof (Package K, other-guys r2 P2;
Package L: run in CI with a failing floor).

Samples actual orb pixels from a density-gate capture using the orb
positions in its report JSON, then computes adjacent-tier CIEDE2000
and greyscale L* separation from per-tier median colours. This is
measured on the composited screenshot — not palette-table values.

Usage: measure-orb-colors.py <capture.png> <report.json> [out.json]
"""
import json
import math
import statistics
import sys

from PIL import Image


def srgb_to_lab(r, g, b):
    def lin(c):
        c /= 255.0
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    r, g, b = lin(r), lin(g), lin(b)
    x = (r * 0.4124 + g * 0.3576 + b * 0.1805) / 0.95047
    y = (r * 0.2126 + g * 0.7152 + b * 0.0722) / 1.00000
    z = (r * 0.0193 + g * 0.1192 + b * 0.9505) / 1.08883

    def f(t):
        return t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116

    fx, fy, fz = f(x), f(y), f(z)
    return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))


def delta_e_2000(lab1, lab2):
    l1, a1, b1 = lab1
    l2, a2, b2 = lab2
    c1, c2 = math.hypot(a1, b1), math.hypot(a2, b2)
    cbar = (c1 + c2) / 2
    g = 0.5 * (1 - math.sqrt(cbar ** 7 / (cbar ** 7 + 25 ** 7)))
    a1p, a2p = a1 * (1 + g), a2 * (1 + g)
    c1p, c2p = math.hypot(a1p, b1), math.hypot(a2p, b2)
    h1p = math.degrees(math.atan2(b1, a1p)) % 360
    h2p = math.degrees(math.atan2(b2, a2p)) % 360
    dlp = l2 - l1
    dcp = c2p - c1p
    if c1p * c2p == 0:
        dhp = 0.0
    elif abs(h2p - h1p) <= 180:
        dhp = h2p - h1p
    elif h2p - h1p > 180:
        dhp = h2p - h1p - 360
    else:
        dhp = h2p - h1p + 360
    dhp = 2 * math.sqrt(c1p * c2p) * math.sin(math.radians(dhp) / 2)
    lbarp = (l1 + l2) / 2
    cbarp = (c1p + c2p) / 2
    if c1p * c2p == 0:
        hbarp = h1p + h2p
    elif abs(h1p - h2p) <= 180:
        hbarp = (h1p + h2p) / 2
    elif h1p + h2p < 360:
        hbarp = (h1p + h2p + 360) / 2
    else:
        hbarp = (h1p + h2p - 360) / 2
    t = (1 - 0.17 * math.cos(math.radians(hbarp - 30))
         + 0.24 * math.cos(math.radians(2 * hbarp))
         + 0.32 * math.cos(math.radians(3 * hbarp + 6))
         - 0.20 * math.cos(math.radians(4 * hbarp - 63)))
    dtheta = 30 * math.exp(-(((hbarp - 275) / 25) ** 2))
    rc = 2 * math.sqrt(cbarp ** 7 / (cbarp ** 7 + 25 ** 7))
    sl = 1 + 0.015 * (lbarp - 50) ** 2 / math.sqrt(20 + (lbarp - 50) ** 2)
    sc = 1 + 0.045 * cbarp
    sh = 1 + 0.015 * cbarp * t
    rt = -math.sin(math.radians(2 * dtheta)) * rc
    return math.sqrt((dlp / sl) ** 2 + (dcp / sc) ** 2 + (dhp / sh) ** 2
                     + rt * (dcp / sc) * (dhp / sh))


TIERS = ["Spark", "Ember", "Flame", "Ruby", "Violet", "Prism"]


def main():
    capture_path, report_path = sys.argv[1], sys.argv[2]
    image = Image.open(capture_path).convert("RGB")
    report = json.load(open(report_path))
    gate = report.get("density_gate") or report
    layout = gate["layout"]
    scale = image.width / layout["sceneW"]
    safe_top = gate.get("safeTop", 0)
    samples = {tier: [] for tier in TIERS}
    for orb in gate.get("orbs", []):
        cx = orb["x"] * scale
        cy = (safe_top + (layout["sceneH"] - orb["y"])) * scale
        radius = orb["r"] * scale * 0.38
        pixels = []
        step = max(1, int(radius / 6))
        for dy in range(-int(radius), int(radius) + 1, step):
            for dx in range(-int(radius), int(radius) + 1, step):
                if dx * dx + dy * dy > radius * radius:
                    continue
                px, py = int(cx + dx), int(cy + dy)
                if not (0 <= px < image.width and 0 <= py < image.height):
                    continue
                r, g, b = image.getpixel((px, py))
                # Exclude specular whites (near-white: ALL channels
                # bright — Package L; the old max-channel rule also
                # rejected saturated reds/blues) and dark glass.
                if min(r, g, b) > 242 or max(r, g, b) < 45:
                    continue
                pixels.append((r, g, b))
        if len(pixels) >= 8:
            median = tuple(statistics.median(c) for c in zip(*pixels))
            samples[orb["tier"]].append(median)
    medians = {}
    for tier in TIERS:
        if samples[tier]:
            medians[tier] = tuple(
                statistics.median(c) for c in zip(*samples[tier]))
    print(f"{capture_path}: orbs sampled "
          + ", ".join(f"{t}={len(samples[t])}" for t in TIERS))
    labs = {}
    for tier, rgb in medians.items():
        labs[tier] = srgb_to_lab(*rgb)
        print(f"  {tier:7s} median RGB {tuple(round(c) for c in rgb)} "
              f"L*={labs[tier][0]:.1f}")
    print("  adjacent-tier separation (rendered pixels):")
    # Package L failing floor: every tier must be sampled and every
    # adjacent pair must clear dE2000 >= 5.0 (a loose regression
    # tripwire, not quality — 25 remains the printed quality
    # target, not the gate; weakest pairs need re-art, Henry's
    # held decision). Missing tiers/pairs FAIL instead of being
    # skipped. Package M: numerics are written to out.json so
    # evidence.json carries them, not just the PASS line (r4).
    failures = []
    pairs = {}
    for tier in TIERS:
        if tier not in labs:
            failures.append(f"{tier}: no sampled orbs")
    for a, b in zip(TIERS, TIERS[1:]):
        if a in labs and b in labs:
            de = delta_e_2000(labs[a], labs[b])
            dl = abs(labs[a][0] - labs[b][0])
            print(f"    {a}->{b}: dE2000={de:.1f}  greyscale |dL*|={dl:.1f}"
                  f"  {'quality>=25' if de >= 25 else 'below quality 25'}")
            pairs[f"{a}->{b}"] = {"dE2000": round(de, 2), "abs_dL": round(dl, 2)}
            if de < 5.0:
                failures.append(f"{a}->{b} dE2000={de:.1f} < floor 5.0")
    if len(sys.argv) > 3:
        with open(sys.argv[3], "w") as f:
            json.dump({"medians_rgb": {t: [round(c, 1) for c in rgb]
                                       for t, rgb in medians.items()},
                       "pairs": pairs, "failures": failures}, f, indent=2)
    if failures:
        print("  FAIL: " + "; ".join(failures))
        return 1
    print("  PASS: all tiers sampled, all adjacent pairs >= floor 5.0")
    return 0


if __name__ == "__main__":
    sys.exit(main())
