"""Rendered-pixel tier colour proof (Package K, other-guys r2 P2;
Package L: run in CI with a failing floor).

Samples actual orb pixels from a density-gate capture using the orb
positions in its report JSON, then computes adjacent-tier CIEDE2000
and greyscale L* separation from per-tier median colours. This is
measured on the composited screenshot — not palette-table values.

Usage: measure-orb-colors.py <capture.png> <report.json> [out.json] [theme]

Package N floors (r5: the old flat 5.0 floor was a loose tripwire
far below the 25 quality target): the DEFAULT floor is now the
quality target itself, 25. Exceptions are documented per pair
below, each floor = Package M measured baseline minus run-to-run
sampling variance (~2.2 max observed) — a regression tripwire,
explicitly NOT a quality claim:
- Gold/Frost pairs: LOCKED orb sets (Henry thumbs-up Dec 11 —
  wired as-is, not restyled); 25 unreachable without violating
  the lock.
- Classic Spark->Ember: HOLD (Dec 11 update). Original-match
  audit + Codex/Claude confirm Classic orbs are compromised vs
  the original; an in-house Spark recolour was prepared in
  Package N and then HELD — not shipped — pending a ChatGPT
  classic-orb art commission. The original Spark asset ships
  unchanged until commissioned art lands and clears 25.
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

QUALITY_FLOOR = 25.0
# (theme, pair) -> (floor, Package M baseline). Locked/held-art
# debt, named honestly; every other pair must clear QUALITY_FLOOR.
FLOOR_EXCEPTIONS = {
    # Classic Spark->Ember measured 11.6 (9.4 prior run) — HOLD:
    # in-house recolour held Dec 11, commissioned art pending.
    # Floor 8.0 = prior-run low minus variance; remove this
    # exception when commissioned Classic art lands.
    ("classic", "Spark->Ember"): (8.0, 11.6),
    # Gold Ember->Flame measured 24.5 (Package M final run).
    ("gold", "Ember->Flame"): (20.0, 24.5),
    # Gold Flame->Ruby measured 10.1 — worst locked pair; size,
    # not colour, is the discriminator until Henry unlocks Gold.
    ("gold", "Flame->Ruby"): (8.0, 10.1),
    # Frost Spark->Ember measured 25.5 — clears quality in the
    # final run but within sampling variance of it.
    ("frost", "Spark->Ember"): (22.0, 25.5),
    # Frost Ruby->Violet measured 15.8.
    ("frost", "Ruby->Violet"): (13.0, 15.8),
}


def pair_floor(theme, pair):
    exception = FLOOR_EXCEPTIONS.get((theme, pair))
    return exception[0] if exception else QUALITY_FLOOR


def main():
    capture_path, report_path = sys.argv[1], sys.argv[2]
    image = Image.open(capture_path).convert("RGB")
    report = json.load(open(report_path))
    gate = report.get("density_gate") or report
    layout = gate["layout"]
    scale = image.width / layout["sceneW"]
    safe_top = gate.get("safeTop", 0)
    samples = {tier: [] for tier in TIERS}
    fallback = {tier: [] for tier in TIERS}
    orbs = gate.get("orbs", [])
    for orb in orbs:
        # Occlusion filter (Package O): a centre disc overlapped by
        # a neighbour samples the neighbour's colour and swings the
        # tier median run-to-run (Gold Spark->Ember 27.5 vs 22.4 on
        # identical rendering). Prefer unoccluded orbs; fall back to
        # all samples only if a tier would otherwise be empty.
        occluded = any(
            other is not orb
            and (other["x"] - orb["x"]) ** 2 + (other["y"] - orb["y"]) ** 2
            < (0.75 * (other["r"] + orb["r"])) ** 2
            for other in orbs)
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
            fallback[orb["tier"]].append(median)
            if not occluded:
                samples[orb["tier"]].append(median)
    for tier in TIERS:
        if not samples[tier]:
            samples[tier] = fallback[tier]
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
    theme = sys.argv[4] if len(sys.argv) > 4 else "classic"
    print(f"  adjacent-tier separation (rendered pixels, theme={theme}):")
    # Package N floors: quality 25 default, documented
    # exceptions (see FLOOR_EXCEPTIONS). Missing tiers/pairs FAIL
    # instead of being skipped. Numerics written to out.json so
    # evidence.json carries them, not just the PASS line.
    failures = []
    pairs = {}
    for tier in TIERS:
        if tier not in labs:
            failures.append(f"{tier}: no sampled orbs")
    for a, b in zip(TIERS, TIERS[1:]):
        if a in labs and b in labs:
            de = delta_e_2000(labs[a], labs[b])
            dl = abs(labs[a][0] - labs[b][0])
            pair = f"{a}->{b}"
            floor = pair_floor(theme, pair)
            exception = FLOOR_EXCEPTIONS.get((theme, pair))
            note = (f"documented exception floor {floor:.0f} "
                    f"(baseline {exception[1]})" if exception
                    else f"floor {floor:.0f}")
            print(f"    {pair}: dE2000={de:.1f}  greyscale |dL*|={dl:.1f}"
                  f"  {'quality>=25' if de >= 25 else 'below quality 25'}"
                  f"  [{note}]")
            pairs[pair] = {"dE2000": round(de, 2), "abs_dL": round(dl, 2),
                           "floor": floor}
            if de < floor:
                failures.append(f"{pair} dE2000={de:.1f} < floor {floor:.1f}")
    if len(sys.argv) > 3:
        with open(sys.argv[3], "w", encoding="utf-8") as f:
            json.dump({"theme": theme,
                       "medians_rgb": {t: [round(c, 1) for c in rgb]
                                       for t, rgb in medians.items()},
                       "pairs": pairs, "failures": failures}, f, indent=2)
    if failures:
        print("  FAIL: " + "; ".join(failures))
        return 1
    print("  PASS: all tiers sampled, all adjacent pairs >= per-pair floors")
    return 0


if __name__ == "__main__":
    sys.exit(main())
