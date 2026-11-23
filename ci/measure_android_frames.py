"""Measure the Android game's actual buffer presentations using SurfaceFlinger.

prepare DIRECTORY instruments a disposable copy of the project before release export.
Install that APK, then run 'short OUTPUT' or 'soak OUTPUT' with this script.
The soak drives seeded normal matches for 15 minutes. ADB_SERVER_SOCKET and
ANDROID_SERIAL select the adb server/device. 'report OUTPUT' recomputes results.
"""
import argparse
from bisect import bisect_left, bisect_right
from collections import defaultdict
import json
import math
from pathlib import Path
import shlex
import re
import statistics
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = "org.dot.tavernduel.fpsaudit"
FILES = f"/sdcard/Android/data/{PACKAGE}/files"
ACTIVITY = PACKAGE + "/com.godot.game.GodotAppLauncher"


def prepare(directory):
    directory = directory.resolve()
    if directory == ROOT or not (directory / 'project.godot').exists():
        raise SystemExit("Choose a separate copy of the Godot project.")
    for name in ("android_frame_pacing", "android_match_soak"):
        target = directory / "scripts" / f"{name}.gd"
        source = (ROOT / "tests" / target.name).read_text()
        target.write_text(source.replace("res://tests/android_match_soak.gd", "res://scripts/android_match_soak.gd"))
    scene = (ROOT / "main.tscn").read_text().replace("[node name=", '[ext_resource type="Script" path="res://scripts/android_frame_pacing.gd" id="measure"]\n\n[node name=', 1)
    scene = scene.replace('script = ExtResource("1")', 'script = ExtResource("1")\nstartup_mode = "practice"', 1)
    scene = re.sub(r'load_steps=(\d+)', lambda match: f'load_steps={int(match[1])+1}', scene, count=1)
    (directory / "main.tscn").write_text(scene + '\n[node name="FramePacing" type="Node" parent="."]\nscript = ExtResource("measure")\n')
    # Use the same opening seat and seed on the first game as on later restarts.
    game = directory / "scripts/game.gd"
    game.write_text(game.read_text().replace("start_match(startup_mode)", "start_match(startup_mode, 0, 5834)", 1))
    preset = directory / "export_presets.cfg"
    config = preset.read_text()
    config = re.sub(r'^package/unique_name=.*$', f'package/unique_name="{PACKAGE}"', config, count=1, flags=re.M)
    config = re.sub(r'^package/name=.*$', 'package/name="Tavern Duel FPS audit"', config, count=1, flags=re.M)
    preset.write_text(config)


def adb(*args, check=True):
    try:
        result = subprocess.run(["adb", *args], text=True, capture_output=True, check=check, timeout=12)
    except subprocess.TimeoutExpired:
        if check:
            raise
        return ""
    return result.stdout if result.returncode == 0 else ""


def game_layer():
    for line in reversed(adb("shell", "dumpsys", "SurfaceFlinger", "--list", check=False).splitlines()):
        if PACKAGE in line and "SurfaceView" in line and "BLAST" in line and "Background" not in line:
            return line.removeprefix("RequestedLayerState{").split(" parentId=")[0].rstrip("}")
    return ""


def read_ring(layer):
    raw = adb("shell", "dumpsys SurfaceFlinger --latency " + shlex.quote(layer), check=False).splitlines()
    result = []
    for line in raw[1:]:
        row = line.split()
        if len(row) == 3 and row[1].isdigit() and 0 < int(row[1]) < 2**63-1:
            result.append(int(row[1]))
    period = int(raw[0]) if raw and raw[0].isdigit() else 0
    return sorted(set(result)), period


def collect(directory, soak):
    directory.mkdir(parents=True, exist_ok=False)
    adb("shell", "am", "force-stop", PACKAGE)
    adb("shell", "mkdir", "-p", FILES)
    adb("shell", "rm", "-f", FILES + "/performance.txt")
    adb("shell", "touch" if soak else "rm", FILES + "/soak.flag", check=soak)
    adb("shell", "am", "start", "-n", ACTIVITY)
    start = time.monotonic()
    layer, probe = "", ""
    stamps, samples, thermal = set(), [], []
    journal = (directory / "samples.jsonl").open("w", buffering=1)
    poll_probe = poll_thermal = 0
    complete = False
    seen_process = False
    try:
        while time.monotonic()-start < (1140 if soak else 200):
            elapsed = time.monotonic()-start
            if not layer:
                layer = game_layer()
            if layer:
                ring, period = read_ring(layer)
                if ring:
                    fresh = [stamp for stamp in ring if stamp not in stamps]
                    stamps.update(ring)
                    samples.append((elapsed, ring[0], ring[-1]))
                    journal.write(json.dumps({"sample": samples[-1], "period_ns": period, "new": fresh})+"\n")
                else:
                    layer = ""
            if elapsed >= poll_thermal:
                status = adb("shell", "dumpsys thermalservice | grep -m1 'Thermal Status'", check=False).strip()
                battery = adb("shell", "dumpsys battery | grep temperature", check=False).strip()
                if status:
                    thermal.append([elapsed, status, battery])
                    journal.write(json.dumps({"thermal": thermal[-1]})+"\n")
                poll_thermal = elapsed+15
            if elapsed >= poll_probe:
                latest = adb("shell", "cat", FILES + "/performance.txt", check=False)
                if latest:
                    probe = latest
                    (directory/"probes.txt").write_text(probe)
                # Run pidof and its negative result in one shell so loss of
                # the USB transport can't be mistaken for a process exit.
                process = adb("shell", f"pidof {PACKAGE} || echo stopped", check=False).strip()
                if seen_process and process == "stopped":
                    (directory/"exit-info.txt").write_text(adb("shell","dumpsys","activity","exit-info",PACKAGE,check=False))
                    break
                seen_process |= bool(process and process != "stopped")
                if "PHONEAUDIT DONE" in probe:
                    complete = True
                    break
                poll_probe = elapsed+2
            time.sleep(0.32)
    finally:
        journal.close()
        (directory/"probes.txt").write_text(probe)
        (directory/"surface.json").write_text(json.dumps(dict(times=sorted(stamps), samples=samples, thermal=thermal)))
        adb("shell", "am", "force-stop", PACKAGE, check=False)
        adb("shell", "rm", "-f", FILES+"/soak.flag", check=False)
    report(directory)
    if not complete:
        raise SystemExit("Incomplete measurement. Captured windows were saved.")


def display_modes(directory, timestamps, start, end):
    """Measure windows with one observed display period, omitting mode transitions."""
    spans = []
    journal = directory / "samples.jsonl"
    if not journal.exists():
        return spans
    with journal.open() as stream:
        for line in stream:
            try:
                row = json.loads(line)
            except json.JSONDecodeError:
                continue  # An interrupted final write may be incomplete.
            period = row.get("period_ns", 0)
            if period <= 0:
                continue
            latest = row["sample"][2]
            if spans and spans[-1][0] == period:
                spans[-1][2] = max(spans[-1][2], latest)
            else:
                spans.append([period, latest, latest])
    result = []
    for period, first, last in spans:
        first, last = max(first, start), min(last, end)
        if first >= last:
            continue
        frames = timestamps[bisect_left(timestamps, first):bisect_right(timestamps, last)]
        intervals = sorted((b - a) / 1e6 for a, b in zip(frames, frames[1:]))
        if intervals:
            result.append(dict(display_hz=round(1e9 / period, 2),
                               from_seconds=round((first-start) / 1e9, 3),
                               to_seconds=round((last-start) / 1e9, 3),
                               frames_presented=len(frames),
                               fps=round(1000 / statistics.mean(intervals), 2),
                               p99_ms=round(intervals[math.ceil(.99*len(intervals))-1], 3)))
    return result


def interval_metrics(intervals, target_hz):
    return dict(fps=round(1000 / statistics.mean(intervals), 2),
                p99_ms=round(intervals[math.ceil(.99 * len(intervals)) - 1], 3),
                max_ms=round(intervals[-1], 3),
                over_budget=sum(x > 1000 / target_hz for x in intervals),
                missed_percent=round(100 * sum(x > 1500 / target_hz for x in intervals) / len(intervals), 2),
                over_18_ms=sum(x > 18 for x in intervals),
                over_33_ms=sum(x > 33 for x in intervals),
                over_100_ms=sum(x > 100 for x in intervals))


def phase_report(frames, samples, windows, lines, target_hz):
    """Group actual presentation intervals by the state observed on the device clock."""
    events = []
    result_marks = []
    if any("phase_changes" in window for window in windows):
        source = "observed_phase_changes"
        previous = None
        changes = (event for window in windows for event in window.get("phase_changes", []))
        for event in sorted(changes, key=lambda item: int(item["at_ns"])):
            stamp = int(event["at_ns"])
            label = event["phase"]
            if event["endgame"] != "idle":
                label += "/" + event["endgame"]
            if event["fireball"]:
                label += "/fireball"
            events.append((stamp, label))
            if (event["endgame"] == "result" and previous and previous["match"] == event["match"]
                    and previous["endgame"] != "result"):
                result_marks.append((event["match"], stamp))
            previous = event
    else:
        # Older captures record the victory/defeat instant but only one phase
        # snapshot per 30-second window. Keep the rest explicitly unlabelled.
        source = "terminal_markers_only"
        terminals = [int(json.loads(line.split(" ", 2)[2])["at_ns"]) for line in lines
                     if line.startswith("PHONEAUDIT TERMINAL ")]
        for stamp in terminals:
            events.extend([(stamp, "within_14s_of_terminal"), (stamp + 14_000_000_000, "unlabelled")])
    events.sort(key=lambda event: event[0])
    event_times = [event[0] for event in events]
    ranges = []
    for first, last in sorted((sample[1], sample[2]) for sample in samples):
        if ranges and first <= ranges[-1][1]:
            ranges[-1][1] = max(ranges[-1][1], last)
        else:
            ranges.append([first, last])
    range_starts = [first for first, _ in ranges]

    def observed_interval(index):
        if index < 1 or index >= len(frames):
            return None
        start, end = frames[index - 1], frames[index]
        coverage = bisect_right(range_starts, start) - 1
        if coverage < 0 or end > ranges[coverage][1]:
            return None
        return (end - start) / 1e6

    groups = defaultdict(list)
    uncovered = 0
    for frame_index in range(1, len(frames)):
        interval = observed_interval(frame_index)
        if interval is None:
            uncovered += 1
            continue
        index = bisect_right(event_times, frames[frame_index - 1])
        if index < len(events) and events[index][0] < frames[frame_index]:
            label = "phase_transition"
        else:
            label = events[index - 1][1] if index else "unlabelled"
        groups[label].append(interval)
    # The game-state marker and SurfaceFlinger share a clock. The timestamps
    # locate nearby presentations but do not identify their pixel contents.
    result_entries = []
    for match, stamp in result_marks:
        index = bisect_left(frames, stamp)
        entry = dict(match=match, observed_ns=stamp, interval_ending_at_first_present_ms=None,
                     interval_after_first_present_ms=None)
        if frames and frames[0] <= stamp <= frames[-1]:
            ending = observed_interval(index)
            entry["interval_ending_at_first_present_ms"] = ending
            if ending is not None or frames[index] == stamp:
                entry["interval_after_first_present_ms"] = observed_interval(index + 1)
        result_entries.append(entry)
    return dict(source=source, uncovered_intervals=uncovered,
                result_state_entries=result_entries,
                groups={name: dict(intervals=len(values), seconds=round(sum(values) / 1000, 3),
                                   **interval_metrics(sorted(values), target_hz))
                        for name, values in sorted(groups.items())})


def report(directory):
    surface = directory / "surface.json"
    if surface.exists():
        data = json.loads(surface.read_text())
    else:
        stamps, samples, thermal = set(), [], []
        for line in (directory/"samples.jsonl").read_text().splitlines():
            try:
                row = json.loads(line)
            except json.JSONDecodeError:
                continue
            if "sample" in row:
                samples.append(row["sample"])
                stamps.update(row["new"])
            elif "thermal" in row:
                thermal.append(row["thermal"])
        data = dict(times=sorted(stamps), samples=samples, thermal=thermal)
    lines = (directory/"probes.txt").read_text().splitlines()
    refresh = next((line.removeprefix("PHONEAUDIT REFRESH ") for line in lines
                    if line.startswith("PHONEAUDIT REFRESH ")), "{}")
    requested = json.loads(refresh)
    target_hz = float(requested.get("target_fps", requested.get("requested_hz", 120)))
    windows = []
    for line in lines:
        if not line.startswith("PHONEAUDIT WINDOW "):
            continue
        w = json.loads(line.split(" ", 2)[2])
        first, last = int(w["start_ns"]), int(w["end_ns"])
        frames = [v for v in data["times"] if first <= v <= last]
        rings = [s for s in data["samples"] if s[1] <= last and s[2] >= first]
        intervals = sorted((b-a)/1e6 for a,b in zip(frames,frames[1:]))
        covered = (bool(intervals) and bool(rings) and rings[0][1] <= first and rings[-1][2] >= last
                   and all(b[1] <= a[2] for a,b in zip(rings,rings[1:])))
        w.update(seconds=round((last-first)/1e9,3), intervals=len(intervals), complete_ring_coverage=covered)
        if intervals:
            w.update(interval_metrics(intervals, target_hz))
        windows.append(w)
    result = dict(completed="PHONEAUDIT DONE" in lines, target_hz=target_hz,
                  windows=windows, thermal=data["thermal"])
    if windows and all("segment" in w for w in windows):
        first, last = int(windows[0]["start_ns"]), int(windows[-1]["end_ns"])
        result["observed_display_periods"] = display_modes(directory, data["times"], first, last)
        frames = [v for v in data["times"] if first <= v <= last]
        intervals = sorted((b-a)/1e6 for a,b in zip(frames, frames[1:]))
        if intervals:
            result["total"] = dict(seconds=round((last-first)/1e9, 3), intervals=len(intervals),
                                   **interval_metrics(intervals, target_hz),
                                   covered_windows=sum(w["complete_ring_coverage"] for w in windows))
            result["phase_intervals"] = phase_report(frames, data["samples"], windows, lines, target_hz)
    (directory/"report.json").write_text(json.dumps(result, indent=2)+"\n")
    for w in windows:
        print(w.get("phase", w.get("segment")), w.get("fps"), w.get("p99_ms"), w["complete_ring_coverage"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation",choices=["prepare","short","soak","report"])
    parser.add_argument("directory",type=Path)
    args = parser.parse_args()
    if args.operation == "prepare":
        prepare(args.directory)
    elif args.operation == "report":
        report(args.directory)
    else:
        collect(args.directory, args.operation == "soak")
