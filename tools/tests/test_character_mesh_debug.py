"""Static regression checks for preview-only avatar mesh diagnostics."""
from pathlib import Path
import unittest

ROOT=Path(__file__).resolve().parents[2]
CREATOR=(ROOT/"scripts/character_creator.gd").read_text()
MAIN=(ROOT/"scripts/main.gd").read_text()
DEBUG=(ROOT/"scripts/character_mesh_debug.gd").read_text()

class DebugMeshTests(unittest.TestCase):
    def test_independent_toggles_and_cleanup(self):
        self.assertIn("Body reference through clothes",CREATOR)
        self.assertIn("Highlight clothing meshes",CREATOR)
        self.assertIn("creator.cleanup_debug_overlay()",MAIN)
        self.assertIn("creator.refresh_debug_overlay()",MAIN)
        self.assertIn("func set_body_enabled(enabled: bool)",DEBUG)
        self.assertIn("func set_clothing_enabled(enabled: bool)",DEBUG)

    def test_original_skin_and_skinned_alignment(self):
        self.assertIn('name.contains("_body_") and name.contains("_skin")',DEBUG)
        self.assertIn("copy.skin = source.skin",DEBUG)
        self.assertIn("copy.skeleton = source.skeleton",DEBUG)
        self.assertIn("copy.transform = source.transform",DEBUG)
        self.assertIn("depth_test_disabled",DEBUG)

    def test_materials_are_restored_and_not_saved(self):
        self.assertIn("clothing_originals[id] = previous",DEBUG)
        self.assertIn('node.set_surface_override_material(int(entry["surface"]),clothing_originals[id])',DEBUG)
        self.assertNotIn("debug_overlay",CREATOR.split("func export_json()")[1])
        self.assertIn("if previous == wardrobe.hidden_material:",DEBUG)

if __name__=="__main__":
    unittest.main()
