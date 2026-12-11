"""Recolour Classic Spark brighter yellow-amber (Package N).

Team decision Dec 11 (Henry delegated): Classic Spark->Ember
measured dE2000 11.6 rendered (9.4 prior run) against the 25
quality target — both saturated reds, size was the only
discriminator. Gold/Frost sets are locked; Classic is not.

Transform (selective, like the frost rim remap): saturated warm
pixels get a Gaussian-weighted hue pull toward yellow-amber
(+24 degrees at the body's ~16 degree hue, tapering to ~0 at the
already-yellow rim so it does not go green), value lifted with a
0.70 gamma (brighter body, highlights preserved), saturation
x0.92. Alpha untouched. Asset-level median dE vs Ember asset:
10.7 -> ~29 (measured by this script's --check mode on the
centre-disc sampling); CI re-measures rendered pixels in
measure-orb-colors.py with the 25 floor and no Classic exception.

Usage:
  recolor-classic-spark.py            # rewrite the asset in place
  recolor-classic-spark.py --check    # report asset medians/dE only
Original asset is in git history (pre-Package-N head 7ec42f9).
"""
import colorsys
import math
import statistics
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SPARK = (ROOT / "MoltenMerge/Assets.xcassets/orb-tier1-spark.imageset"
         / "orb-tier1-spark.png")
EMBER = (ROOT / "MoltenMerge/Assets.xcassets/orb-tier2-ember.imageset"
         / "orb-tier2-ember.png")

HUE_PULL = 24.0      # degrees at body hue
HUE_CENTER = 16.0    # body hue the pull is centred on
HUE_SIGMA = 26.0
VALUE_GAMMA = 0.70
SAT_SCALE = 0.92


def transform_pixel(r, g, b):
    h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
    hue = h * 360
    if s > 0.2:
        hue += HUE_PULL * math.exp(-((hue - HUE_CENTER) / HUE_SIGMA) ** 2)
    v = min(1.0, v ** VALUE_GAMMA)
    s = min(1.0, s * SAT_SCALE)
    rr, gg, bb = colorsys.hsv_to_rgb((hue % 360) / 360, s, v)
    return round(rr * 255), round(gg * 255), round(bb * 255)


def centre_median(path):
    image = Image.open(path).convert("RGBA")
    pixels = []
    for y in range(image.height // 4, 3 * image.height // 4, 4):
        for x in range(image.width // 4, 3 * image.width // 4, 4):
            r, g, b, a = image.getpixel((x, y))
            if a < 200 or min(r, g, b) > 242 or max(r, g, b) < 45:
                continue
            pixels.append((r, g, b))
    return tuple(statistics.median(c) for c in zip(*pixels))


def main():
    if "--check" in sys.argv:
        # Reuse the CI measurer's colour math for the asset check.
        sys.path.insert(0, str(Path(__file__).parent))
        src = (Path(__file__).with_name("measure-orb-colors.py")
               .read_text(encoding="utf-8").split("TIERS =")[0])
        namespace = {}
        exec(src, namespace)
        spark = centre_median(SPARK)
        ember = centre_median(EMBER)
        de = namespace["delta_e_2000"](
            namespace["srgb_to_lab"](*spark),
            namespace["srgb_to_lab"](*ember))
        hue = colorsys.rgb_to_hsv(
            spark[0] / 255, spark[1] / 255, spark[2] / 255)[0] * 360
        print(f"Classic Spark asset median RGB "
              f"{tuple(round(c) for c in spark)} hue {hue:.0f} deg; "
              f"Ember {tuple(round(c) for c in ember)}; "
              f"asset dE2000 Spark->Ember {de:.1f} (quality target 25)")
        return 0 if de >= 25 else 1
    image = Image.open(SPARK).convert("RGBA")
    out = Image.new("RGBA", image.size)
    src, dst = image.load(), out.load()
    for y in range(image.height):
        for x in range(image.width):
            r, g, b, a = src[x, y]
            if a == 0:
                dst[x, y] = (r, g, b, a)
            else:
                dst[x, y] = (*transform_pixel(r, g, b), a)
    out.save(SPARK)
    print(f"rewrote {SPARK}")
    return main_check()


def main_check():
    sys.argv.append("--check")
    return main()


if __name__ == "__main__":
    sys.exit(main())
