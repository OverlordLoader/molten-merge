"""Rendered-pixel frost jar hue proof (Package M, r4 D7).

Samples the jar rim/neck band (between the danger line and just
above the mouth, inside the jar walls) from the frost density-gate
capture and asserts the glass reads blue, not teal/green. r4
measured the 170-degree rotation at median rim hue 188 with 64%
of bright saturated pixels in the teal band (180-195). Package M's
selective recolour (192-degree rotation + pull toward 215 +
distance desaturation) must land the median in blue and shrink
the teal/green shares. This runs in CI and fails the job.

Usage: measure-frost-rim.py <capture.png> <report.json> [out.json]
"""
import colorsys
import json
import statistics
import sys

from PIL import Image


def main():
    capture_path, report_path = sys.argv[1], sys.argv[2]
    out_path = sys.argv[3] if len(sys.argv) > 3 else None
    image = Image.open(capture_path).convert("RGB")
    report = json.load(open(report_path))
    gate = report.get("density_gate") or report
    layout = gate["layout"]
    scale = image.width / layout["sceneW"]
    safe_top = gate.get("safeTop", 0)

    def image_y(scene_y):
        return (safe_top + (layout["sceneH"] - scene_y)) * scale

    x0, x1 = int(layout["left"] * scale), int(layout["right"] * scale)
    y0, y1 = int(image_y(layout["mouth"] + 30)), int(image_y(layout["danger"]))
    hues = []
    for y in range(y0, y1, 2):
        for x in range(x0, x1, 2):
            r, g, b = (c / 255 for c in image.getpixel((x, y)))
            h, s, v = colorsys.rgb_to_hsv(r, g, b)
            if s > 0.35 and v > 0.35:
                hues.append(h * 360)
    if len(hues) < 500:
        print(f"FAIL: only {len(hues)} bright saturated rim pixels sampled")
        return 1
    median = statistics.median(hues)
    shares = {}
    for label, lo, hi in (("green_90_170", 90, 170), ("teal_170_195", 170, 195),
                          ("blue_195_230", 195, 230), ("violet_230_300", 230, 300)):
        shares[label] = round(100 * sum(lo <= h < hi for h in hues) / len(hues), 1)
    result = {"samples": len(hues), "median_hue": round(median, 1), "shares_pct": shares}
    print(f"{capture_path}: frost rim {result}")
    if out_path:
        with open(out_path, "w") as f:
            json.dump(result, f, indent=2)
    failures = []
    if not 198 <= median <= 232:
        failures.append(f"median rim hue {median:.1f} outside blue 198-232")
    if shares["teal_170_195"] >= 40:
        failures.append(f"teal share {shares['teal_170_195']}% >= 40%")
    if shares["green_90_170"] >= 15:
        failures.append(f"green share {shares['green_90_170']}% >= 15%")
    if failures:
        print("  FAIL: " + "; ".join(failures))
        return 1
    print("  PASS: frost rim reads blue")
    return 0


if __name__ == "__main__":
    sys.exit(main())
