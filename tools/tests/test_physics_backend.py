"""Static guards for the experimental default and preserved legacy cloth path."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
MAIN = (ROOT / "scripts/main.gd").read_text()
SOLVER = (ROOT / "scripts/secondary_collision.gd").read_text()
CLOTH = (ROOT / "scripts/humanoit_cloth.gd").read_text()
CREATOR = (ROOT / "scripts/character_creator.gd").read_text()

class PhysicsBackendTests(unittest.TestCase):
    def test_default_and_legacy_are_separate(self):
        self.assertIn('var physics_backend := BACKEND_HUMANOIT', SOLVER)
        self.assertIn('const BACKEND_LEGACY := "legacy"', SOLVER)
        self.assertIn('constraint_cloth.solve_skirt(delta,gait,holding,held_side)', SOLVER)
        self.assertIn('solve_hand_skirt(delta, gait, holding, held_side)', SOLVER)
        self.assertIn('solver.set_physics_backend', CREATOR)

    def test_save_restore_and_switch(self):
        self.assertIn('state.get("physics_backend","humanoit")', MAIN)
        self.assertIn('state["physics_backend"] = secondary_collision.physics_backend', MAIN)
        self.assertIn('CLOTH_BACKEND_SELECTION_PASS', MAIN)
        self.assertIn('data["physics_backend"]=solver.physics_backend', CREATOR)

    def test_constraints_act_on_existing_skeleton(self):
        self.assertIn('skel.set_bone_pose_position(bone', CLOTH)
        self.assertIn('func solve_hem(', CLOTH)
        self.assertIn('for iteration in range(4):', CLOTH)
        self.assertIn("owner_ref = weakref(owner)", CLOTH)
        self.assertNotIn("collision = owner", CLOTH)
        self.assertNotIn('requestBake', CLOTH)

if __name__ == "__main__":
    unittest.main()
