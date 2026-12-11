"""Generate the numbers section of a package notes file from a CI
artifact directory (Package M, r4 D4).

Package L's notes hand-transcribed gate/DeltaE numbers from an
earlier run and omitted Max's failing attempt 1 — the summary
contradicted the evidence it cited. This script reads the artifact
JSON directly and emits markdown; notes embed its output verbatim
between markers, so every number is reproducible from the artifact.

Usage: generate-evidence-summary.py <artifact-dir>
"""
import json
import sys
from pathlib import Path

SCREENS = [
    ("density-gate-gold", "Gold"),
    ("density-gate-frost", "Frost"),
    ("density-gate-classic", "Classic"),
    ("se-density", "SE"),
    ("max-density", "Max"),
    ("near-danger", "Near-danger"),
]


def main():
    root = Path(sys.argv[1])
    # Accept either the artifact dir or its parent (gh download nests
    # one level: moltenmerge-simulator-<sha>/).
    if not (root / "evidence.json").exists():
        nested = [d for d in root.iterdir()
                  if d.is_dir() and (d / "evidence.json").exists()]
        if len(nested) != 1:
            raise SystemExit(f"no unique evidence.json under {root}")
        root = nested[0]
    evidence = json.loads((root / "evidence.json").read_text())
    acceptance = json.loads((root / "acceptance.json").read_text())
    lines = []
    lines.append(f"- Provenance: head `{evidence.get('revision')}`, "
                 f"merge `{evidence.get('merge_revision')}`, "
                 f"run `{evidence.get('run_id')}`, "
                 f"status `{evidence.get('status')}`")
    lines.append(f"- Acceptance: {acceptance.get('count')} checks, "
                 f"passed={acceptance.get('passed')}")
    lines.append("")
    lines.append("| Screen | Attempt | Seed | Count | Fill | Accepted | Band | Passed |")
    lines.append("|---|---|---|---|---|---|---|---|")
    for slug, label in SCREENS:
        report = json.loads((root / f"{slug}-report.json").read_text())
        gate = report.get("density_gate") or {}
        for attempt in gate.get("attemptReports", []):
            band = attempt.get("countBand", [])
            lines.append(
                f"| {label} | {attempt['attempt']} | {attempt['seed']} "
                f"| {attempt['count']} | {attempt['fill']:.4f} "
                f"| {attempt['acceptedDrops']} "
                f"| [{band[0]},{band[1]}] | {attempt['passed']} |")
        lines.append(f"| {label} score/best | | | {gate.get('score')} "
                     f"| best {gate.get('best')} | | | |")
    lines.append("")
    lines.append("Adjacent-tier ΔE2000 (rendered pixels; floor 5.0, "
                 "quality target 25):")
    lines.append("")
    lines.append("| Pair | Gold | Frost | Classic |")
    lines.append("|---|---|---|---|")
    themes = {}
    for theme in ("gold", "frost", "classic"):
        data = evidence.get(f"orb_colors_{theme}")
        if isinstance(data, dict):
            themes[theme] = data.get("pairs", {})
    pairs = []
    for theme in themes.values():
        for pair in theme:
            if pair not in pairs:
                pairs.append(pair)
    for pair in pairs:
        cells = []
        for theme in ("gold", "frost", "classic"):
            entry = themes.get(theme, {}).get(pair)
            cells.append(f"{entry['dE2000']:.1f}" if entry else "—")
        lines.append(f"| {pair} | {' | '.join(cells)} |")
    rim = evidence.get("frost_rim")
    if rim:
        lines.append("")
        lines.append(f"- Frost rim: median hue {rim['median_hue']}°, "
                     f"samples {rim['samples']}, shares {rim['shares_pct']}")
    print("\n".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
