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


def run(*args, timeout=120, attempts=3, pause=45):
    # Every call is bounded: an unbounded simctl call (boot, launch,
    # screenshot) once hung the job until the 25-minute workflow timeout
    # with no output and no failure — the run just died silently after
    # all 126 checks had already passed. A timeout turns that into a
    # fast, named failure instead.
    #
    # Retried on timeout: the simulator service on the runner wedges for
    # minutes at a time — five straight runs stalled on a simctl call
    # (install, then io screenshot, then terminate twice) while the app
    # itself stayed green (126/126 checks every time). A 5s pause was not
    # enough to outlast a wedge that held for 240s+; attempts are now
    # spread 45s apart so a later one lands after the service recovers.
    # Only timeouts retry; a real non-zero exit still fails immediately.
    for attempt in range(attempts):
        try:
            return subprocess.check_output(args, text=True, stderr=subprocess.STDOUT, timeout=timeout)
        except subprocess.TimeoutExpired:
            if attempt == attempts - 1:
                raise
            print(f"[smoke] simctl call timed out, retrying in {pause}s: {' '.join(args)}", flush=True)
            time.sleep(pause)


def parse_launch_pid(output):
    # `simctl launch` prints "<bundle>: <pid>". The pid is the host pid of
    # the simulated app process, which lets us kill it directly if a
    # graceful terminate wedges.
    try:
        return int(output.rsplit(":", 1)[-1].strip())
    except (ValueError, IndexError):
        return None


def terminate_app(device_id, bundle, pid):
    # Graceful terminate goes through SpringBoard on the device; when the
    # simulator service is wedged it hangs even though the service still
    # answers other calls (shutdown/delete went through right after two
    # hung terminates). Fall back to killing the host process directly:
    # the acceptance report and all persisted state are already on disk
    # by the time we terminate, so a SIGKILL still exercises a true
    # process relaunch — it just skips the graceful exit.
    try:
        run("xcrun", "simctl", "terminate", device_id, bundle, timeout=60, attempts=1)
        return
    except subprocess.TimeoutExpired:
        print("[smoke] graceful terminate wedged; killing app process directly", flush=True)
    if pid is None:
        raise RuntimeError("simctl terminate timed out and no launch pid is known to kill")
    subprocess.run(["kill", "-9", str(pid)], check=False, capture_output=True, timeout=10)
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        if subprocess.run(["kill", "-0", str(pid)], check=False, capture_output=True).returncode != 0:
            return
        time.sleep(0.5)
    raise RuntimeError(f"app process {pid} would not die after SIGKILL")



# Package N (r5 P2): the authoritative required-check contract.
# Package M's prefix scan alone let a required check disappear
# silently ({"density_gate_anything": true} passed). Now: every
# required member must be PRESENT and true, AND every other
# prefix-matching check present must also be true (new checks
# gate automatically), AND an empty match fails.
REQUIRED_CHECKS = {
    "density_gate_": {
        "density_gate_count_in_derived_band",
        "density_gate_fill_at_least_050",
        "density_gate_headroom_scaled",
        "density_gate_drops_under_110",
        "density_gate_all_attempts_reported",
        "density_gate_settled_stable",
        "density_gate_not_game_over",
        "density_gate_prism_present",
        "density_gate_violet_present",
        "density_gate_board_contained",
    },
    "near_danger_": {
        "near_danger_top_in_band",
        "near_danger_not_game_over",
        "near_danger_settled_stable",
        "near_danger_all_attempts_reported",
    },
    # r28: danger grace/hot-chain (item 4), anim merge
    # sequence phases (item 2), intro/guidance (item 5).
    "danger_": {
        "danger_requires_two_seconds",
        "danger_shows_warning_pulse_not_countdown",
        "danger_ends_run",
        "danger_line_and_label_visible_z41",
        "danger_grace_starts_on_crossing",
        "danger_grace_warning_pulse_active",
        "danger_clears_when_pile_drops_below_line",
        "danger_hot_chain_lowers_line_and_starts_grace",
    },
    "anim_": {
        "anim_merge_sequence_pre_merge_frame",
        "anim_merge_sequence_merge_frame_and_glow_peak",
    },
    "tap_": {
        "tap_drop_lands_at_tapped_column",
        "tap_drop_edge_column_clamps_radius_plus_8",
        # Pass-3 rename: the r28 key asserted a body spawned in
        # the tap call at the displayed column. Under the shared
        # actuator the mid-slide tap FREEZES at the displayed
        # column, opens, and releases there — same input promise,
        # new release timing (ONE-DROP.md pass-3 section).
        "tap_drop_mid_slide_no_premature_body",
        "tap_drop_mid_slide_releases_at_displayed",
        "tap_drop_mid_slide_resume_target",
        "tap_drop_mid_slide_freeze_open_release",
        "tap_rejected_during_cooldown_queues_nothing",
        "tap_pending_superseded_by_drag_aim",
    },
    # r32: One Drop sequence (brief + ChatGPT pass 1).
    "marble_": {
        "marble_release_rigid_no_air_damping",
        "marble_contact_restores_pile_damping",
        "marble_reduced_motion_same_flight",
        "marble_shockwave_does_not_brake_free_flight",
        "marble_contacted_neighbour_retains_shockwave",
        "marble_owned_product_starts_rigid_free_flight",
    },
    "one_drop_": {
        "one_drop_fixture_tiers_correct",
        "one_drop_center_cascade_merges_two",
        "one_drop_chain_cue_recorded",
        "one_drop_first_contact_consumed",
        "one_drop_left_single_merge_no_flame",
        "one_drop_no_seat_on_merge_drops",
        "one_drop_right_no_merge",
        "one_drop_seat_fires_on_nonmerge_drop",
        "one_drop_feel_toggle_values",
        "one_drop_heavy_profile",
        "one_drop_twenty_consecutive_drops",
        # ZIP native probes (in MergeScene.regressionChecks).
        "one_drop_exact_release_boundary",
        "one_drop_heavy_cancel_before_release",
        "one_drop_reduced_motion_release_only",
        "one_drop_cancel_does_not_spawn",
        # Fold-in evidence checks (Dec 16 00:45 checklist).
        "one_drop_frame_sequence_captured",
        "one_drop_center_cascade_repeatable_5",
        "one_drop_heavy_left_single_merge",
        "one_drop_heavy_right_seat_only",
        "one_drop_busy_reject_no_queue",
        "one_drop_audio_bank_loaded",
        "one_drop_event_log_cue_path",
        "one_drop_production_center_cascade_5",
        "one_drop_production_left_single_merge",
        "one_drop_production_right_seat_only",
        "one_drop_ready_coherence",
        "one_drop_fall_acceleration",
        "one_drop_fall_acceleration_heavy",
        # Pass-3 shared-actuator contract (ONE-DROP.md pass-3):
        "one_drop_shared_production_center_5",
        "one_drop_production_frame_sequence_captured",
        "one_drop_actuator_ab_frame_delta",
        "one_drop_production_twenty_consecutive_drops",
        "one_drop_production_mid_slide_freeze_release",
        "one_drop_production_cancel_during_opening",
        "one_drop_production_reduced_motion_cascade",
        "one_drop_production_trace_parity_actuator",
        "one_drop_actuator_prong_clearance_spark",
        "one_drop_actuator_prong_clearance_ruby",
        "one_drop_actuator_ab_release_timing",
    },
    # Plates/busy audit (Dec 17 2026): tool busy window, silent
    # rejects, distinguishable plate states, constrained DEBUG
    # Replay. Initial acceptance only (scene + view-model halves).
    "plate_busy_": {
        "plate_busy_travel_rejects_all_tools_pending_kept",
        "plate_busy_opening_rejects_all_tools",
        "plate_busy_flight_rejects_all_tools_velocity_exact",
        "plate_busy_rejects_fire_no_click_or_haptic",
        "plate_busy_window_ends_after_landing_cooldown_not_busy",
        "plate_busy_shuffle_never_impulses_airborne",
        "plate_busy_chain_newborn_extends_window",
        "plate_busy_vm_rejects_all_tools_no_charge",
        "plate_busy_vm_rejects_fire_no_click_or_haptic",
        "plate_busy_plates_busy_during_transaction",
        "plate_busy_plates_ready_after_transaction",
        "plate_busy_plates_busy_during_bomb",
        "plate_busy_quench_rejected_mid_transaction",
        "plate_busy_plates_busy_during_quench",
        "plate_busy_locked_disabled_exhausted_distinguishable",
        "plate_busy_debug_replay_frame_constrained",
        # Audit2 follow-up (Dec 17): intentional busy tap,
        # silent programmatic rejects, press-return switch,
        # Swap-at-seat direct + VM calls.
        "plate_busy_intentional_tap_tick_shake_rate_limited",
        "plate_busy_programmatic_reject_no_presentation",
        "plate_busy_reduce_motion_tick_only",
        "plate_busy_ready_tap_no_reject_feedback",
        "plate_busy_press_return_switch_70_110",
        "plate_busy_vm_swap_at_seat_airborne_untouched",
        "plate_busy_swap_at_seat_chain_newborn_untouched",
        "plate_busy_shuffle_bomb_reject_at_seat_airborne",
        "plate_busy_swap_rejected_clearing_phase",
        "plate_busy_swap_at_seat_flight_velocity_exact",
    },
    "intro_": {
        "intro_story_bounded_and_flow_completes",
        "intro_never_reshows_after_completion",
        "intro_skip_paths",
        "intro_reduce_motion_instant",
    },
    "design_kit_": {
        "design_kit_variants_four_distinct",
        "design_kit_painted_parts_resolve_all_themes",
        "design_kit_hud_anchors_locked",
        "design_kit_anchoring_math",
        "design_kit_chain_pill_threshold",
        "design_kit_tier_wells_painted",
        "design_kit_tool_states_mixed_event",
        "design_kit_claw_geometry_locked",
        "design_kit_claw_nodes_painted",
        "design_kit_texture_slots_fallback",
        "design_kit_backdrop_variant_parameters",
        "design_kit_event_variant_same_components",
        "design_kit_board_registration_all_sizes",
        "design_kit_hit_rects_disjoint",
        "design_kit_chain_mirrors_at_left_aim",
        "design_kit_dm_sans_bundled",
        "design_kit_staged_variant_applied",
        # r23 phase B: level JSON authoring, grip registration,
        # aim easing, demo mode resources.
        "design_kit_level_json_bundled",
        "design_kit_level_json_invalid_fallback",
        "design_kit_level_json_apply_proof",
        "design_kit_grip_registration_per_tier",
        "design_kit_aim_easing_smooth",
        "design_kit_demo_mode_resources",
    },
}


def assert_check_prefix(result, prefix, label):
    """Assert the required contract for prefix, plus all extras.

    Missing required member, false required member, false extra
    prefix check, or empty match all fail.
    """
    checks = result.get("checks", {})
    gate = {k: v for k, v in checks.items() if k.startswith(prefix)}
    # Unregistered prefix must fail, not fall back to the weak
    # any-true contract (r6 Claude residual #8).
    if prefix not in REQUIRED_CHECKS:
        raise RuntimeError(f"{label}: unregistered check prefix {prefix!r}")
    required = REQUIRED_CHECKS[prefix]
    missing = sorted(required - gate.keys())
    false_required = sorted(k for k in required if gate.get(k) is not True)
    false_extra = sorted(k for k, v in gate.items() if v is not True)
    if not gate or missing or false_required or false_extra:
        raise RuntimeError(
            f"{label} failed ({prefix}*): missing={missing} "
            f"false_required={false_required} false={false_extra} "
            f"gate={gate}")
    return gate

FLAKE_REPRO = True  # fable/molten-dropflake-repro-20261223: acceptance-only diagnostic run


def main():
    OUTPUT.mkdir(exist_ok=True)
    proof = {"status": "started", "scope": "native integration, physics and process relaunch",
             "signing": False, "purchases_tested": False, "full_playtest": False,
             # Package M (r4 D9): stamp the PR HEAD sha, not
             # GITHUB_SHA (the ephemeral pull/N/merge commit), so
             # provenance is self-certifying. Merge sha + run id
             # recorded alongside.
             "revision": os.environ.get("MOLTEN_HEAD_SHA")
                         or os.environ.get("GITHUB_SHA", "local"),
             "merge_revision": os.environ.get("GITHUB_SHA"),
             "run_id": os.environ.get("GITHUB_RUN_ID"),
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
                # CI never reads the index store; building it is
                # pure wall time (audit2 follow-up timing pass).
                "COMPILER_INDEX_STORE_ENABLE=NO",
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
        run("xcrun", "simctl", "boot", device_id, timeout=300, attempts=1)
        run("xcrun", "simctl", "bootstatus", device_id, "-b", timeout=300, attempts=1)
        run("xcrun", "simctl", "install", device_id, str(app))
        proof["launch"] = run("xcrun", "simctl", "launch", device_id, bundle, "--acceptance", "--flake-repro").strip()
        pid = parse_launch_pid(proof["launch"])
        print(f"[smoke] launched, pid={pid}", flush=True)
        container = Path(run("xcrun", "simctl", "get_app_container", device_id, bundle, "data").strip())
        for filename, phase_args in [("acceptance.json", []),
                                     ("acceptance-relaunch.json", ["--acceptance", "--acceptance-relaunch"])]:
            if phase_args:
                terminate_app(device_id, bundle, pid)
                pid = parse_launch_pid(run("xcrun", "simctl", "launch", device_id, bundle, *phase_args).strip())
                print(f"[smoke] relaunched, pid={pid}", flush=True)
            report = container / "Documents" / filename
            # 360s: the suite keeps growing (126 checks when 120s was
            # chosen; the One Drop + R02 trace matrix alone adds ~70
            # timed drops), and a loaded runner runs it slower.
            # Pass-3 follow-up (389 checks) pushed the ~250s baseline
            # past 300s on runs 49936513847/49939796685/49942363365
            # (build OK, report never written inside 300s).
            # Flake-repro branch: the ten extra bursts run inside the
            # INITIAL acceptance, before the report is written.
            deadline = time.monotonic() + (1500 if FLAKE_REPRO and filename == "acceptance.json" else 360)
            while not report.exists() and time.monotonic() < deadline:
                time.sleep(1)
            if not report.exists():
                raise RuntimeError(f"Native report missing: {filename}")
            result = json.loads(report.read_text())
            (OUTPUT / filename).write_text(json.dumps(result, indent=2))
            print(f"[smoke] {filename}: {result.get('count')} checks, passed={result.get('passed')}", flush=True)
            if not result.get("passed") or not result.get("count"):
                raise RuntimeError(f"Native regression failed: {result}")
            if filename == "acceptance.json":
                # One Drop checks live in the initial acceptance
                # only (the relaunch reports carry a subset).
                assert_check_prefix(result, "one_drop_", "One Drop")
                assert_check_prefix(result, "plate_busy_", "Plates/busy")
        time.sleep(3)
        processes = run("xcrun", "simctl", "spawn", device_id, "launchctl", "list")
        if bundle not in processes:
            raise RuntimeError("Application did not survive acceptance/relaunch")
        if FLAKE_REPRO:
            # Diagnostic branch: acceptance.json (with the flake_repro_*
            # keys under actuator_ab) is the whole payload. Captures are
            # intentionally skipped to keep the run short; later evidence
            # steps failing on missing captures is expected and labelled.
            proof.update(status="flake_repro_acceptance_only", bundle_id=bundle,
                         simulator=device["name"], process_alive_after_relaunch=True,
                         note="fable/molten-dropflake-repro-20261223: captures skipped by design")
            print("[smoke] flake-repro: acceptance captured, skipping screenshot loop", flush=True)
            return
        run("xcrun", "simctl", "io", device_id, "screenshot", str(OUTPUT / "startup.png"))
        # Screenshot loop: the acceptance suite applies the --show-* flags
        # near the END of its run (after a 3s physics settle + checks), and
        # only then rewrites acceptance-relaunch.json. A fixed sleep after
        # launch races that: forge.png came out an empty dark frame and
        # gameover.png caught the live game without the overlay. So wait
        # until the report file is actually rewritten for this launch, then
        # give the sheet/overlay 4s to present before screenshotting.
        # EXCEED 1 adds two screens the old loop could not capture: the
        # fired-Forge mid-run jar (a real Supernova merges two Prisms in
        # the scene) and the Orb Codex (pushed from the Forge sheet by the
        # DEBUG --show-codex hook). They run last, so the fired-forge
        # launch's Supernova is already recorded when the Codex is shot.
        # EXCEED 2 adds two more, between them: the Cascade Composer at a
        # low chain (x3: flame + CHAIN chip, no heat) and at x5+ (heat
        # ignites: red shimmer, lowered danger line, HOT chip, taller
        # flame). Both are staged AFTER the report is written (see
        # NativeAcceptance) because the harness screenshots ~4s after the
        # rewrite, long after the 1.4s chain window would lapse.
        for screen in ("settings", "forge", "modes", "rush", "rescue", "gameover", "fired-forge", "chain", "chain-hot", "codex", "fired-forge-gold", "fired-forge-frost", "density-gate-gold", "density-gate-frost", "density-gate-classic", "near-danger", "design-kit-classic", "design-kit-gold", "design-kit-frost", "design-kit-emerald", "grip-spark", "grip-ember", "grip-flame", "grip-ruby", "grip-gold-spark", "grip-gold-ruby", "demo", "level-violet-fever", "chain-left", "anim", "danger-grace", "intro", "intro-3", "guidance-0", "guidance-3", "tap-drop", "one-drop", "one-drop-drop-center", "one-drop-drop-left", "one-drop-drop-heavy-center", "one-drop-prod", "one-drop-prod-center", "plate-busy", "plate-press", "plate-rejected", "plate-disabled"):
            terminate_app(device_id, bundle, pid)
            relaunch_report = container / "Documents" / "acceptance-relaunch.json"
            before_ns = relaunch_report.stat().st_mtime_ns if relaunch_report.exists() else 0
            # Codex r24 P2-5: the anim motion report must be
            # written by THIS launch — record its mtime before
            # launching so a stale report cannot pass the gate.
            anim_report_path = container / "Documents" / "anim-frames-report.json"
            anim_before_ns = anim_report_path.stat().st_mtime_ns if anim_report_path.exists() else 0
            pid = parse_launch_pid(run("xcrun", "simctl", "launch", device_id, bundle,
                "--acceptance", "--acceptance-relaunch", f"--show-{screen}").strip())
            print(f"[smoke] launched --show-{screen}, pid={pid}", flush=True)
            deadline = time.monotonic() + 240
            while time.monotonic() < deadline:
                if relaunch_report.exists() and relaunch_report.stat().st_mtime_ns > before_ns:
                    break
                time.sleep(0.5)
            else:
                raise RuntimeError(f"Acceptance report not rewritten for --show-{screen}")
            # The screenshot launches carry real assertions too (the
            # density-gate launches assert count/fill on the settled
            # board) — a green run must mean those passed, not just
            # that a report file was rewritten.
            screen_result = json.loads(relaunch_report.read_text())
            (OUTPUT / f"{screen}-report.json").write_text(json.dumps(screen_result, indent=2))
            print(f"[smoke] --show-{screen}: {screen_result.get('count')} checks, "
                  f"passed={screen_result.get('passed')}, density={screen_result.get('density_gate')}", flush=True)
            # Only the density-gate launches assert here: the other
            # screenshot launches inherit relaunch state from the
            # previous screen (continue flag, mode), so their
            # process_relaunch_* checks are order-dependent by design
            # and were never asserted in this loop.
            if screen.startswith("density-gate"):
                assert_check_prefix(screen_result, "density_gate_",
                                    f"Density gate --show-{screen}")
                # HUD text fit is asserted on every launch's suite
                # (all widths measured in-app); require it present
                # and true here too, not just in acceptance.json.
                if screen_result.get("checks", {}).get(
                        "hud_status_text_fits_all_widths") is not True:
                    raise RuntimeError(
                        f"HUD status text fit failed for --show-{screen}")
                # Package K geometry: jar foot screen margin and
                # floor clearance above the tools row, from the
                # report's own layout numbers.
                report = screen_result.get("density_gate") or {}
                # r25 layout: jar foot clears the frame-scale
                # footer by 2pt (v17 measures ~0.9pt; see
                # KitLayout) — threshold 1.5.
                if report.get("footAboveFooter", -1) < 1.5:
                    raise RuntimeError(f"Jar foot under footer for --show-{screen}: {report}")
                if report.get("toolsClearance", 0) < 14:
                    raise RuntimeError(f"Tools row covers floor for --show-{screen}: {report}")
                # Package N (r5): BEST ratio asserted on every
                # gate screen, not just near-danger.
                score, best = report.get("score", 0), report.get("best", 0)
                if not (score > 0 and score <= best <= score * 1.3):
                    raise RuntimeError(
                        f"BEST not sane for --show-{screen}: score={score} best={best}")
            if screen.startswith("design-kit"):
                # Design-kit variant captures carry the component
                # contract: anchors, chain pill, tier sizes, tool
                # states, claw nodes, staged values applied.
                assert_check_prefix(screen_result, "design_kit_",
                                    f"Design kit --show-{screen}")
                if screen_result.get("checks", {}).get(
                        "hud_status_text_fits_all_widths") is not True:
                    raise RuntimeError(
                        f"HUD status text fit failed for --show-{screen}")
            if screen == "near-danger":
                assert_check_prefix(screen_result, "near_danger_",
                                    "Near-danger staging")
                if screen_result.get("checks", {}).get(
                        "hud_status_text_fits_all_widths") is not True:
                    raise RuntimeError(
                        "HUD status text fit failed for --show-near-danger")
                # Package M (r4 D2): BEST must read as a record
                # this run chases (~1.15x score), not inherited
                # harness state (was 23x).
                nd_report = screen_result.get("density_gate") or {}
                nd_score, nd_best = nd_report.get("score", 0), nd_report.get("best", 0)
                if not (nd_score > 0 and nd_score <= nd_best <= nd_score * 1.3):
                    raise RuntimeError(
                        f"Near-danger BEST not sane: score={nd_score} best={nd_best}")
            # NOTE (r28 fix loop): tap_* / danger_* / anim_*
            # checks live in MergeScene.regressionChecks, which
            # runs in the INITIAL acceptance only — the relaunch
            # reports carry the 46-check design-kit/intro subset.
            # Those families are therefore gated by the initial
            # acceptance pass (this harness raises on any false
            # check there), not by a prefix assert here. The
            # intro_* family IS in the relaunch subset and is
            # asserted below.
            if screen in ("intro", "intro-3", "guidance-0", "guidance-3"):
                assert_check_prefix(screen_result, "intro_",
                                    "Intro/guidance")
            # Item 3: the bounded gold calibration gates every
            # launch's design-kit suite; require the specific
            # check on the gold grip captures.
            if screen.startswith("grip-gold") and screen_result.get(
                    "checks", {}).get(
                        "design_kit_gold_grip_calibrated") is not True:
                raise RuntimeError(
                    f"Gold grip calibration failed for --show-{screen}")
            time.sleep(4)
            run("xcrun", "simctl", "io", device_id, "screenshot", str(OUTPUT / f"{screen}.png"))
            if screen == "danger-grace":
                # Sequence frames ~0.6s apart: crossing/grace
                # pulse/game-over progression, saved alongside
                # the main capture for the contact sheet.
                for idx in range(3):
                    time.sleep(0.6)
                    run("xcrun", "simctl", "io", device_id,
                        "screenshot",
                        str(OUTPUT / f"danger-grace-{idx}.png"))
            if screen == "tap-drop":
                # Burst spanning several 1.6s tap cycles
                # (20 x 0.12s), contact sheet selected by
                # measured frame-to-frame change: the largest
                # change is the drop moment; frames around it
                # show tap -> slide -> prongs open/drop ->
                # settle. Labels name the selection basis.
                burst = []
                for idx in range(20):
                    frame = OUTPUT / f"tap-burst-{idx:02d}.png"
                    run("xcrun", "simctl", "io", device_id,
                        "screenshot", str(frame))
                    burst.append(frame)
                    if idx < 19:
                        time.sleep(0.12)
                try:
                    from PIL import Image, ImageDraw
                    def frame_delta(a, b):
                        ia = Image.open(a).convert("L").resize((60, 130))
                        ib = Image.open(b).convert("L").resize((60, 130))
                        pa, pb = list(ia.getdata()), list(ib.getdata())
                        return sum(abs(x - y) for x, y in zip(pa, pb)) / len(pa)
                    deltas = [frame_delta(burst[i], burst[i + 1])
                              for i in range(len(burst) - 1)]
                    drop_idx = max(range(len(deltas)),
                                   key=lambda i: deltas[i]) + 1
                    picks = [
                        (max(drop_idx - 3, 0), "BURST -3 (before release)"),
                        (max(drop_idx - 1, 0), "BURST -1 (claw sliding)"),
                        (drop_idx, "RELEASE (largest frame change)"),
                        (min(drop_idx + 3, len(burst) - 1), "BURST +3 (after release)"),
                    ]
                    thumb_w = 300
                    thumbs = []
                    for idx, label in picks:
                        img = Image.open(burst[idx]).convert("RGB")
                        thumbs.append((img.resize(
                            (thumb_w, int(img.height * thumb_w / img.width))), label))
                    sheet_h = max(t.height for t, _ in thumbs) + 28
                    sheet = Image.new("RGB", (thumb_w * len(thumbs), sheet_h), (12, 8, 5))
                    draw = ImageDraw.Draw(sheet)
                    for col, (th, label) in enumerate(thumbs):
                        sheet.paste(th, (col * thumb_w, 28))
                        draw.text((col * thumb_w + 6, 8), label, fill=(255, 200, 90))
                    sheet.save(OUTPUT / "tap-drop-contact-sheet.png")
                    print(f"[smoke] tap-drop contact sheet: drop frame "
                          f"{drop_idx}, deltas "
                          f"{[round(d, 1) for d in deltas]}", flush=True)
                except (OSError, ValueError) as error:
                    raise RuntimeError(
                        f"Tap-drop contact sheet failed: {error}")
            if screen == "anim":
                # Round B frame sequence: 3 more frames 0.35s
                # apart + the app's motion report. Frames must
                # differ (motion happened) and the sampled aim
                # must have travelled — a frozen claw or a
                # still merge fails here, not by eyeball.
                import hashlib
                hashes = []
                for idx in range(4):
                    frame = OUTPUT / f"anim-{idx}.png"
                    if idx:
                        time.sleep(0.35)
                        run("xcrun", "simctl", "io", device_id,
                            "screenshot", str(frame))
                    else:
                        frame.write_bytes(
                            (OUTPUT / "anim.png").read_bytes())
                    hashes.append(hashlib.md5(
                        frame.read_bytes()).hexdigest())
                if len(set(hashes)) < 3:
                    raise RuntimeError(
                        f"Anim frames barely differ: {hashes}")
                areport_path = anim_report_path
                deadline = time.monotonic() + 30
                while time.monotonic() < deadline:
                    if areport_path.exists() and areport_path.stat().st_mtime_ns > anim_before_ns:
                        break
                    time.sleep(1)
                else:
                    raise RuntimeError("Anim motion report not rewritten by this launch")
                areport = json.loads(areport_path.read_text())
                (OUTPUT / "anim-frames-report.json").write_text(
                    json.dumps(areport, indent=2))
                if not (areport.get("aimTravelled", 0) > 40
                        and len(areport.get("aimSamples", [])) >= 4
                        and areport.get("merged") is True):
                    raise RuntimeError(
                        f"Anim aim did not travel: {areport}")
                # r28 item 2: the in-scene timeline must prove
                # the full sequence — pre-merge pair, merge
                # frame, glow peak, decay — not just that a
                # merge happened sometime before a late shot.
                phases = areport.get("phases", {})
                if not (phases.get("preMerge") is True
                        and phases.get("mergeFrame") is True
                        and phases.get("glowPeak") is True
                        and phases.get("popExcursion") is True
                        and phases.get("decay") is True
                        and len(areport.get("mergeCycleTimes", [])) >= 1
                        and len(areport.get("timeline", [])) >= 20):
                    raise RuntimeError(
                        f"Anim merge sequence phases incomplete: {phases} "
                        f"sampled={areport.get('maxNewbornScaleSampled')} "
                        f"rendered={areport.get('maxNewbornScaleRendered')} "
                        f"actionBoundary={areport.get('maxNewbornScaleActionBoundary')} "
                        f"maxFrameGap={areport.get('maxFrameGapSeconds')}")
                # Burst capture spanning more than one 3.0s
                # cycle (24 x 0.15s), then a contact sheet:
                # frames are selected by MEASURED centre-region
                # brightness (the additive merge glow peaks at
                # the merge), labelled with their selection
                # basis. The rigorous phase proof is the
                # timeline above; the sheet is the visual.
                burst = []
                for idx in range(24):
                    frame = OUTPUT / f"anim-burst-{idx:02d}.png"
                    run("xcrun", "simctl", "io", device_id,
                        "screenshot", str(frame))
                    burst.append(frame)
                    if idx < 23:
                        time.sleep(0.15)
                try:
                    from PIL import Image, ImageDraw
                    def centre_brightness(path):
                        img = Image.open(path).convert("RGB")
                        w, h = img.size
                        crop = img.crop((int(w * 0.3), int(h * 0.35),
                                         int(w * 0.7), int(h * 0.65)))
                        px = list(crop.resize((40, 40)).getdata())
                        return sum(r + g + b for r, g, b in px) / len(px)
                    levels = [centre_brightness(f) for f in burst]
                    peak = max(range(len(burst)), key=lambda i: levels[i])
                    picks = [
                        (0, "BURST FRAME 0"),
                        (max(peak - 1, 0), "PRE-PEAK FRAME"),
                        (peak, "BRIGHTEST CENTRE (merge glow)"),
                        (min(peak + 4, len(burst) - 1), "PEAK + 4 FRAMES"),
                    ]
                    seen = []
                    for idx, _label in picks:
                        if idx not in seen:
                            seen.append(idx)
                    thumb_w = 300
                    thumbs = []
                    for idx, label in picks:
                        img = Image.open(burst[idx]).convert("RGB")
                        th = img.resize(
                            (thumb_w, int(img.height * thumb_w / img.width)))
                        thumbs.append((th, label))
                    sheet_h = max(t.height for t, _ in thumbs) + 28
                    sheet = Image.new(
                        "RGB", (thumb_w * len(thumbs), sheet_h),
                        (12, 8, 5))
                    draw = ImageDraw.Draw(sheet)
                    for col, (th, label) in enumerate(thumbs):
                        sheet.paste(th, (col * thumb_w, 28))
                        draw.text((col * thumb_w + 6, 8), label,
                                  fill=(255, 200, 90))
                    sheet.save(OUTPUT / "anim-merge-contact-sheet.png")
                    print(f"[smoke] anim contact sheet: peak frame "
                          f"{peak}, levels "
                          f"{[round(x, 1) for x in levels]}", flush=True)
                except (OSError, ValueError) as error:
                    raise RuntimeError(
                        f"Anim contact sheet failed: {error}")
            # The forge/gameover captures in the first green run were
            # defective (forge: flat grey, no sheet; gameover: home
            # screen, app gone) while the reports passed — so prove the
            # app is still alive at screenshot time, and say so in the
            # log. A dead app here means the overlay/sheet killed it.
            if screen.startswith("one-drop"):
                # Pass-2 evidence: harvest the DEBUG event log the
                # app wrote for this launch (per-screen copy; the
                # crisp centre drop's log is the canonical one).
                frames_src = container / "Documents" / "one-drop-frames"
                if frames_src.is_dir():
                    for png in sorted(frames_src.glob("*.png")):
                        (OUTPUT / f"one-drop-frame-{png.name}").write_bytes(
                            png.read_bytes())
                grades_src = container / "Documents" / "fall-grades.json"
                if grades_src.exists():
                    (OUTPUT / "fall-grades.json").write_bytes(
                        grades_src.read_bytes())
                traces_src = container / "Documents" / "traces"
                if traces_src.is_dir():
                    dest = OUTPUT / "traces"
                    dest.mkdir(exist_ok=True)
                    for tj in sorted(traces_src.glob("*.json")):
                        (dest / tj.name).write_bytes(tj.read_bytes())
                log_src = container / "Documents" / "one-drop-event-log.json"
                deadline = time.monotonic() + 30
                while not log_src.exists() and time.monotonic() < deadline:
                    time.sleep(1)
                if not log_src.exists():
                    raise RuntimeError(
                        f"One-drop event log missing for --show-{screen}")
                (OUTPUT / f"{screen}-event-log.json").write_bytes(
                    log_src.read_bytes())
                if screen == "one-drop-drop-center":
                    (OUTPUT / "one-drop-event-log.json").write_bytes(
                        log_src.read_bytes())
                print(f"[smoke] one-drop event log harvested for {screen}",
                      flush=True)
            alive = bundle in run("xcrun", "simctl", "spawn", device_id, "launchctl", "list")
            print(f"[smoke] after --show-{screen}: app alive={alive}", flush=True)
            if not alive:
                raise RuntimeError(f"Application died before --show-{screen} screenshot")
        # Package L: rendered-pixel colour separation in CI with a
        # failing floor (measure-orb-colors.py exits nonzero on a
        # missing tier or adjacent pair below its per-pair floor:
        # quality 25 default, documented exceptions).
        for theme in ("gold", "frost", "classic"):
            colors_json = OUTPUT / f"orb-colors-{theme}.json"
            out = subprocess.run(
                ["python3", "scripts/measure-orb-colors.py",
                 str(OUTPUT / f"density-gate-{theme}.png"),
                 str(OUTPUT / f"density-gate-{theme}-report.json"),
                 str(colors_json), theme],
                capture_output=True, text=True, timeout=300)
            print(out.stdout, flush=True)
            if out.returncode != 0:
                raise RuntimeError(
                    f"Orb colour separation failed for {theme}: {out.stdout} {out.stderr}")
            # Package M: full numerics in evidence, not PASS line.
            proof[f"orb_colors_{theme}"] = json.loads(colors_json.read_text())
        # Package M (r4 D7): frost rim hue measured on the rendered
        # capture, failing if it reads teal/green again.
        rim_json = OUTPUT / "frost-rim.json"
        out = subprocess.run(
            ["python3", "scripts/measure-frost-rim.py",
             str(OUTPUT / "density-gate-frost.png"),
             str(OUTPUT / "density-gate-frost-report.json"),
             str(rim_json)],
            capture_output=True, text=True, timeout=300)
        print(out.stdout, flush=True)
        if out.returncode != 0:
            raise RuntimeError(
                f"Frost rim hue failed: {out.stdout} {out.stderr}")
        proof["frost_rim"] = json.loads(rim_json.read_text())
        # Package K device matrix: SE-class and Pro Max captures of
        # the density board with printed layout. Device types are
        # discovered, not assumed; a missing type is recorded in the
        # proof instead of silently skipped.
        terminate_app(device_id, bundle, pid)
        proof["device_matrix"] = {}
        try:
            types = json.loads(run("xcrun", "simctl", "list", "devicetypes", "--json"))["devicetypes"]
        except Exception as error:
            types = []
            proof["device_matrix"]["devicetypes_error"] = str(error)
        matrix_targets = []
        se = next((t for t in types if "iPhone SE" in t["name"]), None)
        if se:
            matrix_targets.append(("se", se))
        maxes = [t for t in types if "Pro Max" in t["name"]]
        if maxes:
            matrix_targets.append(("max", maxes[-1]))
        # Package L: a missing matrix device is a failure, not a
        # silent omission (r3 review).
        if len(matrix_targets) != 2:
            raise RuntimeError(
                f"Device matrix incomplete: {[t[0] for t in matrix_targets]} "
                f"(devicetypes_error={proof['device_matrix'].get('devicetypes_error')})")
        for label, dtype in matrix_targets:
            mid = None
            try:
                mid = run("xcrun", "simctl", "create", f"MoltenMerge-{label}",
                          dtype["identifier"], runtime).strip()
                run("xcrun", "simctl", "boot", mid, timeout=300, attempts=1)
                run("xcrun", "simctl", "bootstatus", mid, "-b", timeout=300, attempts=1)
                run("xcrun", "simctl", "install", mid, str(app))
                mpid = parse_launch_pid(run("xcrun", "simctl", "launch", mid, bundle,
                    "--acceptance", "--acceptance-relaunch",
                    "--show-density-gate-gold", "--skip-merging-player").strip())
                mcontainer = Path(run("xcrun", "simctl", "get_app_container",
                                      mid, bundle, "data").strip())
                mreport_path = mcontainer / "Documents" / "acceptance-relaunch.json"
                deadline = time.monotonic() + 240
                mresult = None
                while time.monotonic() < deadline:
                    if mreport_path.exists():
                        try:
                            candidate = json.loads(mreport_path.read_text())
                        except Exception:
                            candidate = None
                        if candidate and candidate.get("density_gate"):
                            mresult = candidate
                            break
                    time.sleep(1)
                if mresult is None:
                    raise RuntimeError(f"No density report on {label} ({dtype['name']})")
                (OUTPUT / f"{label}-density-report.json").write_text(
                    json.dumps(mresult, indent=2))
                report = mresult["density_gate"]
                print(f"[smoke] {label} {dtype['name']}: layout={report.get('layout')} "
                      f"footMargin={report.get('footMarginScreen')} "
                      f"toolsClearance={report.get('toolsClearance')} "
                      f"count={report.get('count')} fill={report.get('fill')}", flush=True)
                if report.get("footAboveFooter", -1) < 0:
                    raise RuntimeError(f"Jar foot under footer on {label}: {report}")
                if report.get("toolsClearance", 0) < 14:
                    raise RuntimeError(f"Tools row covers floor on {label}: {report}")
                # Package L: the matrix enforces the density gate
                # (per-device derived band) — SE once passed CI at
                # 14 orbs against an 18-34 band nobody asserted.
                assert_check_prefix(mresult, "density_gate_",
                                    f"Density gate {label}")
                if mresult.get("checks", {}).get(
                        "hud_status_text_fits_all_widths") is not True:
                    raise RuntimeError(f"HUD status text fit failed on {label}")
                # Package N r6 (Codex P2): BEST ratio on SE/Max
                # too — "every density screen" includes matrix.
                m_score, m_best = report.get("score", 0), report.get("best", 0)
                if not (m_score > 0 and m_score <= m_best <= m_score * 1.3):
                    raise RuntimeError(
                        f"BEST not sane on {label}: score={m_score} best={m_best}")
                # r22 P2: screenshot promptly after the report so
                # the frame matches the reported settled board
                # (was 4s of unreported settling/animation).
                time.sleep(1)
                run("xcrun", "simctl", "io", mid, "screenshot",
                    str(OUTPUT / f"{label}-density.png"))
                proof["device_matrix"][label] = {
                    "device": dtype["name"], "layout": report.get("layout"),
                    "footMarginScreen": report.get("footMarginScreen"),
                    "toolsClearance": report.get("toolsClearance"),
                    "count": report.get("count"), "fill": report.get("fill")}
                terminate_app(mid, bundle, mpid)
            finally:
                if mid:
                    subprocess.run(["xcrun", "simctl", "shutdown", mid],
                                   check=False, capture_output=True)
                    subprocess.run(["xcrun", "simctl", "delete", mid],
                                   check=False, capture_output=True)
        proof.update(status="native_regressions_passed", bundle_id=bundle,
                     simulator=device["name"], process_alive_after_relaunch=True)
        # Package N (r5 P2): the evidence summary is generated
        # IN CI from this run's artifact and preserved with it —
        # generator drift or a broken generator fails the job
        # here, not in a reviewer's hands. Notes embed this
        # output verbatim; scripts/check-evidence-summary.py
        # verifies a notes block against an artifact (CI runs
        # its self-test in the workflow).
        (OUTPUT / "evidence.json").write_text(
            json.dumps(proof, indent=2), encoding="utf-8")
        summary = subprocess.run(
            ["python3", "scripts/generate-evidence-summary.py", str(OUTPUT)],
            capture_output=True, text=True, timeout=120)
        if summary.returncode != 0:
            raise RuntimeError(
                f"Evidence summary generation failed: {summary.stdout} {summary.stderr}")
        (OUTPUT / "evidence-summary.md").write_text(
            summary.stdout, encoding="utf-8")
        print("[smoke] evidence-summary.md generated in CI", flush=True)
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
        # Crash evidence: if the app died mid-run (the first green run's
        # gameover.png caught the home screen), the .ips report on the
        # runner host is the only ground truth. Best effort; a missing
        # report does not prove the app survived.
        try:
            reports = Path.home() / "Library" / "Logs" / "DiagnosticReports"
            for ips in sorted(reports.glob("MoltenMerge*.ips")):
                (OUTPUT / ips.name).write_bytes(ips.read_bytes())
                print(f"[smoke] saved crash report {ips.name}", flush=True)
        except Exception as error:
            print(f"[smoke] crash-report copy skipped: {error}", flush=True)
        if device_id:
            subprocess.run(["xcrun", "simctl", "shutdown", device_id], check=False, capture_output=True)
            subprocess.run(["xcrun", "simctl", "delete", device_id], check=False, capture_output=True)


if __name__ == "__main__":
    main()
