"""Run CPU regressions without opening a Godot window or enabling audio."""
import argparse
import re
import subprocess
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("godot", help="Engine executable, not an 'open -a' command")
    parser.add_argument("tests", nargs="+", help="Script names relative to tests/")
    args = parser.parse_args()
    project = Path(__file__).resolve().parent.parent
    logs = project / "build"
    logs.mkdir(exist_ok=True)
    for test in args.tests:
        script = (project / "tests" / test).resolve()
        if not script.is_relative_to(project / "tests") or script.suffix != ".gd" or not script.is_file():
            parser.error(f"Not a test script: {test}")
        log = logs / (test.replace("/", "_") + ".log")
        command = [
            args.godot, "--headless", "--path", str(project),
            "--log-file", str(log.with_suffix(".engine.log")),
            "--script", "res://tests/" + test,
        ]
        try:
            result = subprocess.run(command, capture_output=True, text=True,
                                    encoding="utf-8", errors="replace", timeout=120)
            output = result.stdout + result.stderr
            passed = "_PASS" in output or re.search(r"(?m)^[A-Z0-9_]+ PASS(?:\s|$)", output)
            failed = result.returncode or "SCRIPT ERROR" in output or "ERROR:" in output or not passed
        except subprocess.TimeoutExpired as error:
            output = (error.stdout or b"").decode("utf-8", errors="replace")
            output += (error.stderr or b"").decode("utf-8", errors="replace")
            output += "\nRegression exceeded 120 seconds and was terminated.\n"
            failed = True
        log.write_text(output, encoding="utf-8")
        if failed:
            print(output, flush=True)
            raise SystemExit(f"Regression failed: {test} (log: {log})")
        print(f"PASS {test}", flush=True)


if __name__ == "__main__":
    main()
