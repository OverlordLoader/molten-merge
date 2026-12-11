"""Verify a package notes file's generated block against a CI
artifact (Package N, r5 P2: notes equality was not enforced).

Usage:
  check-evidence-summary.py <artifact-dir> <notes.md>
  check-evidence-summary.py --self-test <artifact-dir>

Normal mode: regenerates the summary from the artifact and
compares it byte-for-byte (modulo surrounding blank lines) with
the text between <!-- BEGIN GENERATED --> and
<!-- END GENERATED --> in the notes. Any drift — hand-edited
number, stale run, omitted attempt — exits nonzero with a diff.

Self-test mode (run in CI): builds a notes file from the
artifact's own generated summary, asserts the checker passes it,
then mutates one digit and asserts the checker rejects it. This
proves the checker is falsifiable on every CI run, so a future
notes file checked with it means something.
"""
import difflib
import subprocess
import sys
import tempfile
from pathlib import Path

BEGIN = "<!-- BEGIN GENERATED -->"
END = "<!-- END GENERATED -->"


def generated_block(artifact_dir):
    script = Path(__file__).with_name("generate-evidence-summary.py")
    out = subprocess.run(
        [sys.executable, str(script), str(artifact_dir)],
        capture_output=True, text=True, encoding="utf-8", timeout=120)
    if out.returncode != 0:
        raise SystemExit(f"generator failed: {out.stdout} {out.stderr}")
    return out.stdout.strip("\n")


def notes_block(notes_path):
    text = Path(notes_path).read_text(encoding="utf-8")
    if BEGIN not in text or END not in text:
        raise SystemExit(f"{notes_path}: generated-block markers missing")
    return text.split(BEGIN, 1)[1].split(END, 1)[0].strip("\n")


def check(artifact_dir, notes_path):
    expected = generated_block(artifact_dir)
    actual = notes_block(notes_path)
    if expected == actual:
        print(f"OK: {notes_path} generated block matches {artifact_dir}")
        return 0
    diff = "\n".join(difflib.unified_diff(
        expected.splitlines(), actual.splitlines(),
        fromfile="generated-from-artifact", tofile=str(notes_path),
        lineterm=""))
    print(f"FAIL: notes block drifted from artifact:\n{diff}")
    return 1


def self_test(artifact_dir):
    block = generated_block(artifact_dir)
    with tempfile.TemporaryDirectory() as tmp:
        notes = Path(tmp) / "notes.md"
        notes.write_text(f"# notes\n\n{BEGIN}\n{block}\n{END}\n",
                         encoding="utf-8")
        if check(artifact_dir, notes) != 0:
            print("FAIL: self-test clean notes rejected")
            return 1
        mutated = block.replace("passed=True", "passed=False", 1)
        if mutated == block:
            mutated = block + "\n- hand-edited line"
        notes.write_text(f"# notes\n\n{BEGIN}\n{mutated}\n{END}\n",
                         encoding="utf-8")
        if check(artifact_dir, notes) == 0:
            print("FAIL: self-test mutated notes accepted")
            return 1
    print("OK: checker self-test passed (clean accepted, mutated rejected)")
    return 0


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    if len(sys.argv) == 3 and sys.argv[1] == "--self-test":
        sys.exit(self_test(sys.argv[2]))
    if len(sys.argv) == 3:
        sys.exit(check(sys.argv[1], sys.argv[2]))
    raise SystemExit(__doc__)
