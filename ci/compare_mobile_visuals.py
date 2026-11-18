"""Compare protected, fixed-frame GPU capture directories; never launches Godot."""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


def normalized_events(events):
    result = []
    for event in events:
        row = dict(event)
        # Match creation precedes asynchronous GPU preparation. Its negative
        # engine-frame offset measures loading length; simulated time is zero.
        # Keep the raw offsets in each manifest and normalize only this event.
        if row.get("event") == "match_opening" and row.get("frame", 0) < 0:
            row["frame"] = "before_capture_start"
        result.append(row)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("compat", type=Path)
    parser.add_argument("mobile", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    baseline = json.loads((args.compat / "manifest.json").read_text())
    candidate = json.loads((args.mobile / "manifest.json").read_text())
    if baseline["renderer"] != "gl_compatibility" or candidate["renderer"] != "mobile":
        parser.error("Expected actual Compatibility and Mobile GPU manifests")
    if baseline["expected_phone"] != candidate["expected_phone"]:
        parser.error("Capture layouts differ")
    args.output.mkdir(parents=True, exist_ok=True)
    old = {(r["case"], r["action_frame"]): r for r in baseline["captures"]}
    rows = []
    failures = []
    new = {(r["case"], r["action_frame"]): r for r in candidate["captures"]}
    if len(old) != len(baseline["captures"]) or len(new) != len(candidate["captures"]):
        parser.error("Duplicate capture case/frame keys")
    if old.keys() != new.keys():
        parser.error("Capture case/frame sets differ")
    for manifest in (baseline, candidate):
        if manifest.get("errors") or not manifest.get("passed") or not all(r["ok"] for r in manifest["cases"]):
            parser.error("Capture suite did not pass")
    regions = {"whole_frame": (0, 0, 1440, 810),
               "combat": (490, 190, 910, 570),
               "hand": (360, 690, 1040, 810),
               "turn_button": (1090, 310, 1260, 420)}
    for shot in candidate["captures"]:
        key = (shot["case"], shot["action_frame"])
        if key not in old:
            failures.append(f"Missing baseline {key}")
            continue
        prior = old[key]
        same_state = prior["state"] == shot["state"]
        same_events = normalized_events(prior["event_trace"]) == normalized_events(shot["event_trace"])
        same_ui = prior.get("ui_state") == shot.get("ui_state")
        if not same_state or not same_events or not same_ui:
            failures.append(f"Simulation mismatch {key}")
        a = Image.open(args.compat / prior["file"]).convert("RGB")
        b = Image.open(args.mobile / shot["file"]).convert("RGB")
        if a.size != b.size or min(a.size) <= 0:
            parser.error(f"Unexpected image dimensions for {key}")
        delta = np.abs(np.asarray(a, dtype=np.float32) - np.asarray(b, dtype=np.float32))
        metrics = {}
        for name, (x0, y0, x1, y1) in regions.items():
            x0, x1 = round(x0*a.width/1440), round(x1*a.width/1440)
            y0, y1 = round(y0*a.height/810), round(y1*a.height/810)
            crop = delta[y0:y1, x0:x1]
            metrics[name] = {"mae_8bit": round(float(crop.mean()), 4),
                             "p95_channel_error": float(np.percentile(crop, 95)),
                             "pixels_over_8": round(float((crop.max(axis=2) > 8).mean()), 6)}
        layers = {}
        if prior.get("ui_layers", {}).keys() != shot.get("ui_layers", {}).keys():
            parser.error(f"UI layer sets differ for {key}")
        for label, filename in shot.get("ui_layers", {}).items():
            la = Image.open(args.compat / prior["ui_layers"][label]).convert("RGBA")
            lb = Image.open(args.mobile / filename).convert("RGBA")
            if la.size != lb.size:
                parser.error(f"UI layer sizes differ for {key}: {label}")
            aa, bb = np.asarray(la, dtype=np.float32), np.asarray(lb, dtype=np.float32)
            dd = np.abs(aa - bb)
            visible = np.maximum(aa[:, :, 3], bb[:, :, 3]) > 1
            layers[label] = {"size": la.size, "rgb_mae_8bit": round(float(dd[:, :, :3].mean()), 4),
                             "visible_rgb_mae_8bit": round(float(dd[:, :, :3][visible].mean()), 4) if visible.any() else 0,
                             "alpha_mae_8bit": round(float(dd[:, :, 3].mean()), 4),
                             "p95_visible_channel_error": float(np.percentile(dd[:, :, :3][visible], 95)) if visible.any() else 0}
            sheet = Image.new("RGB", (1440, 560), "#17191d")
            panels = (("Compatibility", la.convert("RGB")), ("Mobile", lb.convert("RGB")),
                      ("RGB difference x4", Image.fromarray(np.clip(dd[:, :, :3] * 4, 0, 255).astype(np.uint8))),
                      ("Alpha difference x4", Image.fromarray(np.clip(dd[:, :, 3] * 4, 0, 255).astype(np.uint8)).convert("RGB")))
            for index, (caption, panel) in enumerate(panels):
                panel.thumbnail((360, 540))
                sheet.paste(panel, (index * 360 + (360-panel.width)//2, 20))
                ImageDraw.Draw(sheet).text((index * 360 + 8, 3), caption, fill="white")
            sheet.save(args.output / f"{key[0]}-{key[1]:03d}-{label}.jpg", quality=96)
        rows.append({"case": key[0], "frame": key[1], "same_state": same_state,
                     "same_events": same_events, "same_ui_state": same_ui, "regions": metrics, "ui_layers": layers})
        # Honest whole-image comparison; the difference panel is amplified 4x.
        if shot.get("ui_layers") or key[0] == "opening" or key[1] in (0, 30, 45, 90, 120, 300, 720):
            sheet = Image.new("RGB", (2160, 425), "#17191d")
            for index, (label, panel) in enumerate((
                    ("Compatibility", a), ("Mobile", b),
                    ("Absolute difference x4", Image.fromarray(np.clip(delta * 4, 0, 255).astype(np.uint8))))):
                sheet.paste(panel.resize((720, 405)), (index * 720, 20))
                ImageDraw.Draw(sheet).text((index * 720 + 8, 3), label, fill="white")
            sheet.save(args.output / f"{key[0]}-{key[1]:03d}.jpg", quality=94)
    report = {"scope": "Same-state host GPU pixel samples, not device performance or complete pixel equivalence. Animated board scenery can differ with asynchronous startup.",
              "event_normalization": "Only match_opening before the capture start ignores its negative loading-frame offset; raw offsets remain in source manifests.",
              "phone": candidate["expected_phone"], "captures_compared": len(rows),
              "state_failures": failures, "captures": rows}
    (args.output / "comparison.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps({"captures": len(rows), "simulation_mismatches": len(failures)}))
    raise SystemExit(bool(failures))


if __name__ == "__main__":
    main()
