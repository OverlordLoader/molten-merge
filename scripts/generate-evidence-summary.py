"""Generate the numbers section of a package notes file from a CI
artifact directory (Package M, r4 D4; Package N, r5).

Package L's notes hand-transcribed gate/DeltaE numbers from an
earlier run and omitted Max's failing attempt 1 — the summary
contradicted the evidence it cited. This script reads the artifact
JSON directly and emits markdown; notes embed its output verbatim
between markers, so every number is reproducible from the artifact.
CI runs it during smoke and preserves evidence-summary.md with the
artifact; scripts/check-evidence-summary.py verifies a notes block
against an artifact and fails on drift.

Package N: gate screens are DISCOVERED by globbing *-report.json
for reports carrying density_gate.attemptReports (r5: the old
hardcoded SCREENS list silently dropped a 7th gate screen);
acceptance failures and orb-colour failures are enumerated, not
just counted; all reads/writes are explicit UTF-8.

Usage: generate-evidence-summary.py <artifact-dir>
"""
import json
import sys
from pathlib import Path

# Display labels/order for the known gate screens; any additional
# gate report discovered in the artifact is appended in slug order
# with a derived label instead of being silently omitted.
LABELS = {
    "density-gate-gold": "Gold",
    "density-gate-frost": "Frost",
    "density-gate-classic": "Classic",
    "se-density": "SE",
    "max-density": "Max",
    "near-danger": "Near-danger",
}


def load_json(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def gate_screens(root):
    found = {}
    for path in sorted(root.glob("*-report.json")):
        slug = path.name[: -len("-report.json")]
        try:
            report = load_json(path)
        except (ValueError, OSError) as exc:
            # A known gate screen with damaged evidence must fail
            # loudly, not vanish from the summary (r6 Codex P2).
            if slug in LABELS:
                raise SystemExit(f"gate report {path.name} unreadable: {exc}")
            continue
        gate = report.get("density_gate") or {}
        if gate.get("attemptReports"):
            found[slug] = (LABELS.get(slug, slug), report)
        elif slug in LABELS:
            raise SystemExit(
                f"gate report {path.name} has no attemptReports")
    missing = [slug for slug in LABELS if slug not in found]
    if missing:
        raise SystemExit(f"gate reports missing from artifact: {missing}")
    ordered = [(slug, *found.pop(slug)) for slug in LABELS if slug in found]
    ordered += [(slug, label, report)
                for slug, (label, report) in sorted(found.items())]
    if not ordered:
        raise SystemExit(f"no gate reports with attemptReports under {root}")
    return ordered


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    root = Path(sys.argv[1])
    # Accept either the artifact dir or its parent (gh download nests
    # one level: moltenmerge-simulator-<sha>/).
    if not (root / "evidence.json").exists():
        nested = [d for d in root.iterdir()
                  if d.is_dir() and (d / "evidence.json").exists()]
        if len(nested) != 1:
            raise SystemExit(f"no unique evidence.json under {root}")
        root = nested[0]
    evidence = load_json(root / "evidence.json")
    acceptance = load_json(root / "acceptance.json")
    lines = []
    lines.append(f"- Provenance: head `{evidence.get('revision')}`, "
                 f"merge `{evidence.get('merge_revision')}`, "
                 f"run `{evidence.get('run_id')}`, "
                 f"status `{evidence.get('status')}`")
    lines.append(f"- Acceptance: {acceptance.get('count')} checks, "
                 f"passed={acceptance.get('passed')}")
    failed_checks = sorted(
        name for name, ok in (acceptance.get("checks") or {}).items()
        if ok is not True)
    if failed_checks:
        lines.append(f"- Acceptance failures: {', '.join(failed_checks)}")
    lines.append("")
    lines.append("| Screen | Attempt | Seed | Count | Fill | Accepted | Band | Passed |")
    lines.append("|---|---|---|---|---|---|---|---|")
    for _slug, label, report in gate_screens(root):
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
        layout = gate.get("layout") or {}
        if layout:
            lines.append(
                f"- {label} layout: scene {layout.get('sceneW')}x"
                f"{layout.get('sceneH')}, interior "
                f"{layout.get('right', 0) - layout.get('left', 0):.1f}, "
                f"danger height "
                f"{layout.get('danger', 0) - layout.get('floor', 0):.1f} "
                f"(band is derived from this region; r22)")
    lines.append("")
    lines.append("Adjacent-tier ΔE2000 (rendered pixels). Two separate "
                 "outcomes (r22): regression floors in "
                 "measure-orb-colors.py gate CI; the quality target "
                 "is 25 for every pair and exceptions below it are "
                 "named debt, not quality acceptance:")
    lines.append("")
    lines.append("| Pair | Gold | Frost | Classic |")
    lines.append("|---|---|---|---|")
    themes = {}
    for theme in ("gold", "frost", "classic"):
        data = evidence.get(f"orb_colors_{theme}")
        if isinstance(data, dict):
            themes[theme] = data.get("pairs", {})
            failures = data.get("failures") or []
            if failures:
                lines.append(f"- Orb colour failures ({theme}): "
                             f"{'; '.join(failures)}")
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
    below = []
    for theme in ("gold", "frost", "classic"):
        for pair, entry in (themes.get(theme) or {}).items():
            if entry.get("dE2000", 99) < 25:
                below.append(f"{theme} {pair} {entry['dE2000']:.1f}")
    lines.append("")
    lines.append("- ΔE quality target (>=25 all pairs): "
                 + ("PASS" if not below else
                    "FAIL — below target: " + "; ".join(sorted(below))))
    lines.append("- Capture labels: startup.png is the restored-run "
                 "relaunch state, not a clean first launch (r22). "
                 "Density boards are selected composition evidence "
                 "(attempts above), not typical play.")
    rim = evidence.get("frost_rim")
    if rim:
        lines.append("")
        lines.append(f"- Frost rim: median hue {rim['median_hue']}°, "
                     f"samples {rim['samples']}, shares {rim['shares_pct']}")
    print("\n".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
