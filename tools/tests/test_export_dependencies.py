"""Prevent runtime scripts from preloading development-only files that exports omit."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class TestExportDependencies(unittest.TestCase):
    def test_runtime_scripts_never_preload_excluded_tools(self):
        preset = (ROOT / "export_presets.cfg").read_text(encoding="utf-8")
        self.assertIn("tools/*", preset)
        scripts = list((ROOT / "scripts").rglob("*.gd"))
        self.assertTrue(scripts)
        for path in scripts:
            source = path.read_text(encoding="utf-8")
            forbidden = re.findall(r"preload\s*\(\s*[\x27\x5c\x22]res://tools/", source)
            self.assertFalse(forbidden, f"{path.relative_to(ROOT)} preloads excluded tools/ files")

    def test_wardrobe_verifier_is_loaded_only_in_visual_smoke(self):
        source = (ROOT / "scripts" / "main.gd").read_text(encoding="utf-8")
        self.assertIn('load("res://tools/wardrobe_layer_check.gd")', source)
        self.assertNotIn('preload("res://tools/wardrobe_layer_check.gd")', source)


if __name__ == "__main__":
    unittest.main()
