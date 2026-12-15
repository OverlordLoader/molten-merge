#!/usr/bin/env python3
"""Validate bundled level JSON against the native schema contract.

Mirror of LevelDefinition.isValid (MoltenMerge/Game/LevelDefinition.swift)
so a new level file can be checked without Xcode:

    python3 scripts/verify-levels.py [--self-test]

Exit 0 = every MoltenMerge/Levels/*.json is valid, ids unique, and
the required levels (classic/gold/frost/emerald-fever + at least one
proof level beyond them) are present. --self-test also proves a
mutated level (Prism drop weight) is rejected.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEVELS = ROOT / "MoltenMerge" / "Levels"
THEMES = {"classic", "sakura", "nebula", "moltenGold", "emberflare",
          "frostbite"}
DROPPABLE = {"spark", "ember", "flame", "ruby"}
TIERS = DROPPABLE | {"star", "violet", "prism"}
TOOLS = {"shuffle", "swap", "bomb"}
REQUIRED = {"classic", "gold", "frost", "emerald-fever"}


def is_num(v):
    # Swift Codable parity (Codex r24 P2-6): JSON true/false is
    # NOT a number and NOT an int for the native decoder, and
    # non-finite numbers are rejected. Python bool is an int
    # subclass, so exclude it explicitly everywhere below.
    import math
    return isinstance(v, (int, float)) and not isinstance(v, bool) \
        and math.isfinite(v)


def is_int(v):
    return isinstance(v, int) and not isinstance(v, bool)


def validate(level):
    """Return a list of schema errors (empty = valid)."""
    errors = []
    if not isinstance(level, dict):
        return ["not an object"]
    lid = level.get("id", "")
    if not lid or any(not (c.islower() or c.isdigit() or c == "-")
                      for c in lid):
        errors.append(f"bad id {lid!r}")
    if not level.get("name"):
        errors.append("missing name")
    if level.get("theme") not in THEMES:
        errors.append(f"bad theme {level.get('theme')!r}")
    if not isinstance(level.get("eventBanner"), bool):
        errors.append("eventBanner must be bool")
    if not level.get("bannerText"):
        errors.append("missing bannerText")
    label = level.get("modeLabel", "")
    if not label or len(label) > 8:
        errors.append(f"bad modeLabel {label!r}")
    target = level.get("target", {})
    ttype = target.get("type")
    if ttype in ("score", "chain"):
        if not isinstance(target.get("value"), int) \
                or target["value"] <= 0:
            errors.append(f"target {ttype} needs positive value")
    elif ttype == "tier":
        if target.get("tier") not in TIERS:
            errors.append("target tier unknown")
    elif ttype != "none":
        errors.append(f"bad target type {ttype!r}")
    weights = level.get("dropWeights", {})
    positive = 0.0
    for key, weight in weights.items():
        if key not in DROPPABLE:
            errors.append(f"drop weight for non-droppable {key!r}")
        if not is_num(weight) or weight < 0:
            errors.append(f"bad drop weight {key}={weight!r}")
        else:
            positive += weight
    if positive <= 0:
        errors.append("drop weights sum to zero")
    tools = level.get("tools", {})
    if set(tools) != TOOLS:
        errors.append(f"tools must rule exactly {sorted(TOOLS)}")
    for name, rule in tools.items():
        start, cap = rule.get("startingCount"), rule.get("maxUses")
        if not is_int(start) or not is_int(cap) \
                or start < 0 or cap < 0 or start > cap or cap > 9:
            errors.append(f"bad tool counts {name}: {rule}")
        elif not isinstance(rule.get("available"), bool):
            errors.append(f"available must be bool {name}: {rule}")
        elif rule.get("available"):
            if cap < 1:
                errors.append(f"available tool {name} needs maxUses>=1")
        elif start != 0 or cap != 0:
            errors.append(f"unavailable tool {name} must be 0/0")
    timer = level.get("timer", {})
    if timer.get("mode") == "countdown":
        seconds = timer.get("seconds")
        if not is_num(seconds) \
                or not 30 <= seconds <= 3600:
            errors.append(f"bad countdown seconds {seconds!r}")
    elif timer.get("mode") != "untimed":
        errors.append(f"bad timer mode {timer.get('mode')!r}")
    chain = level.get("chain", {})
    window = chain.get("comboWindowSeconds")
    if not is_num(window) or not 0.5 <= window <= 5:
        errors.append(f"bad comboWindowSeconds {window!r}")
    heat = chain.get("heatThreshold")
    if not is_int(heat) or not 2 <= heat <= 20:
        errors.append(f"bad heatThreshold {heat!r}")
    cap = chain.get("maxMultiplier")
    if cap is not None and (not is_int(cap) or cap < 1):
        errors.append(f"bad maxMultiplier {cap!r}")
    for key in ("accentHex", "bannerTintHex"):
        value = level.get(key)
        if value is not None:
            text = value[1:] if isinstance(value, str) \
                and value.startswith("#") else value
            if not isinstance(text, str) or len(text) != 6 \
                    or any(c not in "0123456789abcdefABCDEF"
                           for c in text):
                errors.append(f"bad {key} {value!r}")
    intensity = level.get("furnaceIntensity")
    if intensity is not None and not 0 <= intensity <= 1:
        errors.append(f"bad furnaceIntensity {intensity!r}")
    return errors


def main():
    files = sorted(LEVELS.glob("*.json"))
    if not files:
        print(f"no level JSON in {LEVELS}")
        return 1
    ids = {}
    failed = False
    for path in files:
        try:
            level = json.loads(path.read_text())
        except json.JSONDecodeError as exc:
            print(f"{path.name}: invalid JSON: {exc}")
            failed = True
            continue
        errors = validate(level)
        if level.get("id") in ids:
            errors.append(f"duplicate id {level.get('id')!r} "
                          f"(also {ids[level['id']]})")
        ids[level.get("id")] = path.name
        if errors:
            failed = True
            for error in errors:
                print(f"{path.name}: {error}")
        else:
            print(f"{path.name}: ok ({level['id']}, "
                  f"theme={level['theme']}, "
                  f"target={level['target'].get('type')}, "
                  f"timer={level['timer'].get('mode')})")
    missing = REQUIRED - set(ids)
    if missing:
        print(f"missing required levels: {sorted(missing)}")
        failed = True
    if not set(ids) - REQUIRED:
        print("no proof level beyond classic/gold/frost/emerald-fever")
        failed = True
    if "--self-test" in sys.argv:
        mutated = json.loads((LEVELS / "classic.json").read_text())
        mutated["dropWeights"]["prism"] = 0.5
        if not validate(mutated):
            print("self-test FAILED: prism drop weight accepted")
            return 1
        # Codex r24 P2-6: a string "false" for available is
        # truthy in Python but a decode failure in Swift — the
        # validator must reject it, or it would bless a level
        # the native catalog silently skips.
        mutated2 = json.loads((LEVELS / "classic.json").read_text())
        mutated2["tools"]["shuffle"]["available"] = "false"
        if not validate(mutated2):
            print("self-test FAILED: string available accepted")
            return 1
        print("self-test ok: mutated levels rejected")
    print("levels verify " + ("FAILED" if failed else "ok")
          + f": {len(files)} files")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
