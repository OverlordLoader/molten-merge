"""Build the game, execute native regressions, and verify process relaunch.

No signing material, Apple upload, purchases, or deployment is used. The .app
artifact runs on a compatible Mac simulator, not on an iPhone or Windows.
"""
import json
import os
import platform
import plistlib
import subprocess
import time
from pathlib import Path

OUTPUT = Path("simulator-output")


def run(*args, timeout=120):
    # Every call is bounded: an unbounded simctl call (boot, launch,
    # screenshot) once hung the job until the 25-minute workflow timeout
    # with no output and no failure — the run just died silently after
    # all 126 checks had already passed. A timeout turns that into a
    # fast, named failure instead.
    #
    # Retried once on timeout: the last three runs stalled on three
    # DIFFERENT simctl calls (install, then io screenshot, then an
    # unbounded call post-relaunch) while the app itself stayed green
    # (126/126 checks, 4/4 relaunch, twice). That is a flaky simulator
    # service on the runner, not the app — a fresh call usually goes
    # through once the service recovers. Only timeouts retry; a real
    # non-zero exit still fails immediately.
    for attempt in range(2):
        try:
            return subprocess.check_output(args, text=True, stderr=subprocess.STDOUT, timeout=timeout)
        except subprocess.TimeoutExpired:
            if attempt == 1:
                raise
            time.sleep(5)


def main():
    OUTPUT.mkdir(exist_ok=True)
    proof = {"status": "started", "scope": "native integration, physics and process relaunch",
             "signing": False, "purchases_tested": False, "full_playtest": False,
             "revision": os.environ.get("GITHUB_SHA", "local"),
             "runner_architecture": platform.machine()}
    device_id = None
    try:
        proof["xcode"] = run("xcodebuild", "-version").strip()
        with (OUTPUT / "build.log").open("w") as log:
            subprocess.run([
                "xcodebuild", "-project", "MoltenMerge.xcodeproj", "-scheme", "MoltenMerge",
                "-configuration", "Debug", "-sdk", "iphonesimulator",
                "-destination", "generic/platform=iOS Simulator", "-derivedDataPath",
                ".ai/tmp/simulator-build", "-jobs", "2", "CODE_SIGNING_ALLOWED=NO",
                "ONLY_ACTIVE_ARCH=NO", "build",
            ], stdout=log, stderr=subprocess.STDOUT, check=True, timeout=1000)
        app = Path(".ai/tmp/simulator-build/Build/Products/Debug-iphonesimulator/MoltenMerge.app")
        with (app / "Info.plist").open("rb") as file:
            info = plistlib.load(file)
            bundle = info["CFBundleIdentifier"]
        if bundle != "app.moltenmerge.game":
            raise RuntimeError("Unexpected application identity")
        proof["architectures"] = run("lipo", "-archs", str(app / info["CFBundleExecutable"])).strip().split()
        if not {"arm64", "x86_64"}.issubset(proof["architectures"]):
            raise RuntimeError("Simulator artifact must support both Apple Silicon and Intel Macs")
        run("ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(app), str(OUTPUT / "MoltenMerge-Simulator.zip"))
        devices = json.loads(run("xcrun", "simctl", "list", "devices", "available", "--json"))
        candidates = [(runtime, d) for runtime, entries in devices["devices"].items() if "iOS" in runtime
                      for d in entries if d.get("isAvailable") and d["name"].startswith("iPhone")]
        if not candidates:
            raise RuntimeError("No installed iPhone simulator runtime")
        runtime, device = candidates[0]
        device_id = run("xcrun", "simctl", "create", "MoltenMerge-Acceptance",
                        device["deviceTypeIdentifier"], runtime).strip()
        run("xcrun", "simctl", "boot", device_id, timeout=300)
        run("xcrun", "simctl", "bootstatus", device_id, "-b", timeout=300)
        run("xcrun", "simctl", "install", device_id, str(app))
        proof["launch"] = run("xcrun", "simctl", "launch", device_id, bundle, "--acceptance").strip()
        container = Path(run("xcrun", "simctl", "get_app_container", device_id, bundle, "data").strip())
        for filename, phase_args in [("acceptance.json", []),
                                     ("acceptance-relaunch.json", ["--acceptance", "--acceptance-relaunch"])]:
            if phase_args:
                run("xcrun", "simctl", "terminate", device_id, bundle)
                run("xcrun", "simctl", "launch", device_id, bundle, *phase_args)
            report = container / "Documents" / filename
            # 120s, not 45s: the suite has doubled to 126 checks since the
            # 45s deadline was chosen, and a loaded runner runs it slower.
            deadline = time.monotonic() + 120
            while not report.exists() and time.monotonic() < deadline:
                time.sleep(1)
            if not report.exists():
                raise RuntimeError(f"Native report missing: {filename}")
            result = json.loads(report.read_text())
            (OUTPUT / filename).write_text(json.dumps(result, indent=2))
            if not result.get("passed") or not result.get("count"):
                raise RuntimeError(f"Native regression failed: {result}")
        time.sleep(3)
        processes = run("xcrun", "simctl", "spawn", device_id, "launchctl", "list")
        if bundle not in processes:
            raise RuntimeError("Application did not survive acceptance/relaunch")
        run("xcrun", "simctl", "io", device_id, "screenshot", str(OUTPUT / "startup.png"))
        # Screenshot loop: the acceptance suite applies the --show-* flags
        # near the END of its run (after a 3s physics settle + checks), and
        # only then rewrites acceptance-relaunch.json. A fixed sleep after
        # launch races that: forge.png came out an empty dark frame and
        # gameover.png caught the live game without the overlay. So wait
        # until the report file is actually rewritten for this launch, then
        # give the sheet/overlay 2s to present before screenshotting.
        for screen in ("settings", "forge", "gameover"):
            run("xcrun", "simctl", "terminate", device_id, bundle)
            relaunch_report = container / "Documents" / "acceptance-relaunch.json"
            before_ns = relaunch_report.stat().st_mtime_ns if relaunch_report.exists() else 0
            run("xcrun", "simctl", "launch", device_id, bundle,
                "--acceptance", "--acceptance-relaunch", f"--show-{screen}")
            deadline = time.monotonic() + 120
            while time.monotonic() < deadline:
                if relaunch_report.exists() and relaunch_report.stat().st_mtime_ns > before_ns:
                    break
                time.sleep(0.5)
            else:
                raise RuntimeError(f"Acceptance report not rewritten for --show-{screen}")
            time.sleep(2)
            run("xcrun", "simctl", "io", device_id, "screenshot", str(OUTPUT / f"{screen}.png"))
        proof.update(status="native_regressions_passed", bundle_id=bundle,
                     simulator=device["name"], process_alive_after_relaunch=True)
        (OUTPUT / "INSTALL.txt").write_text(
            "Requires a Mac with Xcode and a compatible iOS Simulator. Unzip MoltenMerge-Simulator.zip.\n"
            "Boot an iPhone simulator, then run: xcrun simctl install booted /absolute/path/MoltenMerge.app\n"
            "Launch: xcrun simctl launch booted app.moltenmerge.game\n"
            "This is NOT an iPhone IPA, TestFlight build, or full gameplay acceptance.\n", encoding="utf-8")
    except Exception as error:
        proof.update(status="failed", error=str(error))
        raise
    finally:
        (OUTPUT / "evidence.json").write_text(json.dumps(proof, indent=2), encoding="utf-8")
        if device_id:
            subprocess.run(["xcrun", "simctl", "shutdown", device_id], check=False, capture_output=True)
            subprocess.run(["xcrun", "simctl", "delete", device_id], check=False, capture_output=True)


if __name__ == "__main__":
    main()
