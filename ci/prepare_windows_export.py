"""Prepare an isolated Windows release with an explicit Compatibility renderer."""
import argparse
import hashlib
import json
import re
import shutil
import subprocess
from pathlib import Path

RUNTIME_ROOTS = {"assets", "original_board", "source_rope", "scripts", "shaders", "scenes", "resources"}
RAW_EXTENSIONS = {
    ".png", ".webp", ".json", ".bin", ".sha256", ".source_sha256",
    ".value_sha256", ".rgba8-mips", ".dxt-mips", ".wav", ".ogg",
}
PROJECT_FILES = {"main.tscn", "project.godot", "default_bus_layout.tres"}
EXPORT_PLUGIN = "res://addons/raw_runtime_export/plugin.cfg"
LAUNCH_SCENE = "res://scenes/ui/launch.tscn"


def section_range(text: str, section: str):
    headers = list(re.finditer(rf"(?m)^\[{re.escape(section)}\][ \t]*$", text))
    if not headers:
        return None
    if len(headers) != 1:
        raise ValueError(f"Duplicate project section: {section}")
    header = headers[0]
    following = re.search(r"(?m)^\[", text[header.end():])
    end = header.end() + following.start() if following else len(text)
    return header.end(), end


def project_value(text: str, section: str, key: str, value: str) -> str:
    """Set one Godot ConfigFile value without rewriting unrelated settings."""
    bounds = section_range(text, section)
    if bounds is None:
        return text.rstrip() + f"\n\n[{section}]\n{key}={value}\n"
    start, end = bounds
    body = text[start:end]
    pattern = rf"(?m)^{re.escape(key)}[ \t]*=.*$"
    if re.search(pattern, body):
        body = re.sub(pattern, lambda _: f"{key}={value}", body)
    else:
        body = f"\n{key}={value}\n" + body
    return text[:start] + body + text[end:]


def release_project(text: str) -> str:
    bounds = section_range(text, "application")
    application = text[bounds[0]:bounds[1]] if bounds else ""
    if not re.search(rf'(?m)^run/main_scene="{re.escape(LAUNCH_SCENE)}"[ \t]*$', application):
        raise ValueError("Windows release requires the production launch scene")
    # The development project uses Mobile. Windows release policy is explicit,
    # and only this disposable staging copy changes rendering methods.
    text = project_value(text, "rendering", "renderer/rendering_method", '"gl_compatibility"')
    text = project_value(text, "rendering", "renderer/rendering_method.mobile", '"gl_compatibility"')
    return project_value(text, "editor_plugins", "enabled", f'PackedStringArray("{EXPORT_PLUGIN}")')


def prepare(source: Path, output: Path, include_untracked: bool = False) -> dict:
    source, output = source.resolve(), output.resolve()
    if output.exists():
        raise ValueError(f"Output must be new, refusing to replace: {output}")
    if source == output or (source in output.parents and "build" not in output.relative_to(source).parts):
        raise ValueError("Use a new build directory or a separate destination")
    # Validate before copying hundreds of megabytes or creating partial output.
    project_text = release_project((source / "project.godot").read_text(encoding="utf-8"))
    stage = output / "project"
    stage.mkdir(parents=True)
    listing = ["git", "-C", str(source), "ls-files", "-z"]
    if include_untracked:
        listing += ["--cached", "--others", "--exclude-standard"]
    files = subprocess.check_output(listing).decode().split("\0")
    for relative in filter(None, files):
        path = Path(relative)
        export_plugin = path.parts[:2] == ("addons", "raw_runtime_export")
        if (path.parts[0] not in RUNTIME_ROOTS and relative not in PROJECT_FILES and not export_plugin
                and not (path.parts[0] == "references" and path.suffix in RAW_EXTENSIONS)):
            continue
        if path.name.startswith(".env") or path.suffix in {".jks", ".keystore", ".pem", ".key"}:
            raise ValueError(f"Forbidden private file: {relative}")
        # A dirty local checkout may intentionally delete a tracked script.
        # Build the current working tree, not its stale index entry.
        if not (source / path).is_file():
            continue
        target = stage / path
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source / path, target)
    (stage / "project.godot").write_text(project_text, encoding="utf-8")
    shutil.copyfile(source / "ci/windows_export_presets.cfg", stage / "export_presets.cfg")
    entries = {}
    for root in ("assets", "original_board", "source_rope", "references"):
        for path in sorted((stage / root).rglob("*")):
            if path.is_file() and path.suffix in RAW_EXTENSIONS:
                entries[path.relative_to(stage).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
    if not entries:
        raise ValueError("No runtime assets")
    commit = subprocess.check_output(["git", "-C", str(source), "rev-parse", "HEAD"], text=True).strip()
    dirty = bool(subprocess.check_output(["git", "-C", str(source), "status", "--porcelain"], text=True).strip())
    manifest = {
        "source_commit": commit, "source_dirty": dirty, "source_untracked_included": include_untracked,
        "godot_version": "4.7.1.stable",
        "main_scene": LAUNCH_SCENE, "renderer": "gl_compatibility",
        "baseline_runtime_raw_count": sum(not key.startswith("references/") for key in entries),
        "expected_raw_count": len(entries), "raw_assets": entries,
    }
    (output / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    (output / "verify-empty").mkdir()
    (output / "verify-empty/project.godot").write_text("config_version=5\n", encoding="utf-8")
    (output / "package").mkdir()
    shutil.copyfile(source / "ci/WINDOWS-README.txt", output / "package/README.txt")
    return {"staging": str(stage), "raw_count": len(entries), "source_commit": commit}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--include-untracked", action="store_true",
                        help="Include non-ignored runtime source files for a local working-tree build")
    args = parser.parse_args()
    print(json.dumps(prepare(args.source, args.output, args.include_untracked)))


if __name__ == "__main__":
    main()
