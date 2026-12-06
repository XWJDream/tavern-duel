"""Release configuration must support the real development project unchanged."""
import unittest
import json
import subprocess
import tempfile
from pathlib import Path

from prepare_windows_export import LAUNCH_SCENE, prepare, release_project


class WindowsReleaseConfigurationTest(unittest.TestCase):
    def test_current_project_stages_without_duplicate_plugins_or_source_changes(self):
        path = Path(__file__).resolve().parent.parent / "project.godot"
        development = path.read_text(encoding="utf-8")
        release = release_project(development)
        self.assertIn('renderer/rendering_method="gl_compatibility"', release)
        self.assertIn('renderer/rendering_method.mobile="gl_compatibility"', release)
        self.assertEqual(release.count("[editor_plugins]"), 1)
        self.assertEqual(release.count("res://addons/raw_runtime_export/plugin.cfg"), 1)
        self.assertIn(f'run/main_scene="{LAUNCH_SCENE}"', release)
        self.assertIn('[native_rope]', release)
        self.assertEqual(release_project(release), release)
        self.assertEqual(path.read_text(encoding="utf-8"), development)

    def test_a_fixture_scene_cannot_silently_become_the_production_release(self):
        with self.assertRaisesRegex(ValueError, "production launch scene"):
            release_project('config_version=5\n[application]\nrun/main_scene="res://tests/fixture.tscn"\n')
        with self.assertRaisesRegex(ValueError, "production launch scene"):
            release_project('[application]\nrun/main_scene="res://tests/fixture.tscn"\n'
                            f'[wrong_section]\nrun/main_scene="{LAUNCH_SCENE}"\n')

    def test_staging_obeys_git_inventory_for_plugins_and_deleted_runtime_code(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "source"
            source.mkdir()
            fixture = {
                "project.godot": f'config_version=5\n[application]\nrun/main_scene="{LAUNCH_SCENE}"\n',
                "scenes/ui/launch.tscn": '[gd_scene format=3]\n[node name="Launch" type="Node"]\n',
                "main.tscn": '[gd_scene format=3]\n[node name="Main" type="Node"]\n',
                "assets/runtime.json": "{}",
                "scripts/retired.gd": "extends Node\n",
                "addons/raw_runtime_export/plugin.cfg": "[plugin]\n",
                "addons/raw_runtime_export/plugin.gd": "@tool\nextends EditorPlugin\n",
                "ci/windows_export_presets.cfg": "[preset.0]\n",
                "ci/WINDOWS-README.txt": "Fixture",
            }
            for name, text in fixture.items():
                target = source / name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(text, encoding="utf-8")
            subprocess.run(["git", "init", "-q", str(source)], check=True)
            subprocess.run(["git", "-C", str(source), "add", "."], check=True)
            subprocess.run(["git", "-C", str(source), "-c", "user.name=Export Test",
                            "-c", "user.email=export-test@example.invalid", "commit", "-qm", "fixture"], check=True)
            (source / "scripts/retired.gd").unlink()
            (source / "addons/raw_runtime_export/local-note.txt").write_text("local only")
            for include_untracked in (False, True):
                output = root / str(include_untracked)
                prepare(source, output, include_untracked)
                stage = output / "project"
                self.assertFalse((stage / "scripts/retired.gd").exists())
                self.assertTrue((stage / "addons/raw_runtime_export/plugin.gd").exists())
                self.assertEqual((stage / "addons/raw_runtime_export/local-note.txt").exists(), include_untracked)
                manifest = json.loads((output / "manifest.json").read_text())
                self.assertEqual(manifest["source_untracked_included"], include_untracked)
                self.assertEqual(manifest["expected_raw_count"], 1)


if __name__ == "__main__":
    unittest.main()
