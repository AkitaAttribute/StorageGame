"""Generated model regression tests. Run after tools/generate_assets.py."""
import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
import generate_assets

class TestGeneratedAssets(unittest.TestCase):
    def test_exact_approved_model(self):
        model = ROOT / "assets" / "generated_refrigerator.glb"
        self.assertTrue(model.exists())
        data = model.read_bytes()
        self.assertEqual(hashlib.sha256(data).hexdigest(), generate_assets.EXPECTED_REFRIGERATOR_SHA256)
        self.assertEqual(data[:4], b"glTF")
        import trimesh
        mesh = trimesh.load(model)
        self.assertEqual(len(mesh.geometry), 111)
        self.assertAlmostEqual(mesh.bounds[1][1] - mesh.bounds[0][1], 1.85, places=2)

    def test_manifest_tracks_generator_hash_and_asset(self):
        manifest = json.loads((ROOT / "assets" / "generated_manifest.json").read_text())
        self.assertEqual(manifest["schema"], 1)
        self.assertEqual(len(manifest["assets"]), 1)
        entry = manifest["assets"][0]
        source = ROOT / entry["generator"]
        self.assertTrue(source.is_file())
        self.assertEqual(entry["version"], hashlib.sha256(source.read_bytes()).hexdigest())
        self.assertEqual(entry["sha256"], generate_assets.EXPECTED_REFRIGERATOR_SHA256)
        self.assertEqual(entry["clearance"], 1.0)

    def test_missing_generator_removes_stale_artifact_and_manifest_entry(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "tools" / "generators").mkdir(parents=True)
            output = root / "assets" / "generated_refrigerator.glb"
            output.parent.mkdir()
            output.write_bytes(b"old-model-from-deleted-generator")
            manifest = generate_assets.build(root, execute=False)
            self.assertEqual(manifest["assets"], [])
            self.assertFalse(output.exists())
            self.assertEqual(json.loads((root / "assets" / "generated_manifest.json").read_text())["assets"], [])

if __name__ == "__main__":
    unittest.main()
