"""Synthetic glTF regression for the skinned vampire outfit generator."""
import importlib.util
import math
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("vampire_dress", ROOT / "vampire_dress.py")
generator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generator)


class VampireGeometryTests(unittest.TestCase):
    def test_skin_and_geometry_are_valid(self):
        joint = {k: i for i,k in enumerate((
            "hips", "spine", "chest", "leftUpperArm", "rightUpperArm",
            "leftLowerArm", "rightLowerArm", "leftHand", "rightHand"))}
        rest = [[0.] * 12 + [0., 1., 0., 1.] for _ in joint]
        rest[2][13] = 1.25
        for side, index in ((-1,3),(1,4)):
            rest[index][12] = side * .17
            rest[index][13] = 1.29
            rest[index+2][12] = side * .28
            rest[index+2][13] = 1.1
        accessors = []
        meshes = []
        doc = {"materials":[]}
        def accessor(values, kind, component_type, target):
            accessors.append(values)
            return len(accessors) - 1
        def read(index):
            return accessors[index]
        def add_mesh(name, primitives):
            meshes.append((name, primitives))
        pos = accessor([(-.14,.92,0.),(.14,.92,0.),
                        (-.25,.53,0.),(.25,.53,0.)],"VEC3",5126,None)
        indices = accessor([(0,),(1,),(2,),(1,),(3,),(2,)],"SCALAR",5125,None)
        primitive = {"attributes":{"POSITION":pos},"indices":indices}
        generator.add_vampire_dress(doc,read,accessor,add_mesh,
                                   joint,{k:k for k in joint},rest,
                                   (0.,1.,0.),.92,primitive)
        self.assertEqual([x[0] for x in meshes],
                         ["WardrobeVampireTop","WardrobeVampireBottom"])
        self.assertEqual(len(doc["materials"]),len(generator.COLORS))
        self.assertGreater(sum(len(v) for _,v in meshes),25)
        for _,pieces in meshes:
            for part in pieces:
                a = part["attributes"]
                positions = read(a["POSITION"])
                bone_ids = read(a["JOINTS_0"])
                weights = read(a["WEIGHTS_0"])
                ids = read(part["indices"])
                self.assertTrue(ids)
                self.assertEqual(len(positions),len(weights))
                self.assertTrue(all(all(math.isfinite(n) for n in vertex)
                                    for vertex in positions))
                self.assertTrue(all(abs(sum(w)-1.) < 1e-6 for w in weights))
                self.assertTrue(all(0 <= n < len(joint) for values in bone_ids for n in values))
                self.assertTrue(all(0 <= row[0] < len(positions) for row in ids))


    def test_ornamented_skirt_inset_is_front_only(self):
        # The old failure made burgundy ruffle tubes span the entire body.
        joint={name:i for i,name in enumerate((
            "hips","spine","chest","leftUpperArm","rightUpperArm",
            "leftLowerArm","rightLowerArm","leftHand","rightHand"))}
        rest=[[0.] * 12+[0.,1.,0.,1.] for _ in joint]
        rest[2][13]=1.25
        for side,i in ((-1,3),(1,4)):
            rest[i][12]=side*.17
            rest[i][13]=1.29
            rest[i+2][12]=side*.28
            rest[i+2][13]=1.1
        arrays=[];meshes=[];doc={"materials":[]}
        def acc(values,*unused):
            arrays.append(values)
            return len(arrays)-1
        def append_mesh(name,prims):
            meshes.append((name,prims))
        pos=acc([(-.14,.92,0.),(.14,.92,0.),(-.25,.53,0.),(.25,.53,0.)])
        indices=acc([(0,),(1,),(2,),(1,),(3,),(2,)])
        generator.add_vampire_dress(doc,lambda i:arrays[i],acc,append_mesh,
                                    joint,{k:k for k in joint},rest,
                                    (0.,1.,0.),.92,
                                    {"attributes":{"POSITION":pos},"indices":indices})
        bottom=dict(meshes)["WardrobeVampireBottom"]
        by_name={}
        for part in bottom:
            name=doc["materials"][part["material"]]["name"]
            by_name.setdefault(name,[]).extend(arrays[part["attributes"]["POSITION"]])
        wine=by_name["WardrobeVampireVelvetWine"]
        assert wine
        self.assertTrue(all(p[2] < -.04 for p in wine))
        self.assertIn("WardrobeVampireGoldFiligree",by_name)
        self.assertIn("WardrobeVampireBodiceBlack",by_name)
        self.assertGreater(len(by_name["WardrobeVampireGoldFiligree"]),1000)



if __name__=="__main__":
    unittest.main()
