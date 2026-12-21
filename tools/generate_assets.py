"""Reproduce registered local GLB assets before Godot imports the project.

A generator is the only authority for its asset. Deleting a generator removes
its output and manifest entry, preventing stale gameplay references.
"""
import hashlib
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EXPECTED_REFRIGERATOR_SHA256 = "d1d21fd294534923e636806c4ac2144ce39ae11093edd2bdce91cf254cbf65b7"
CATALOG = {
    "refrigerator": {
        "id": "generated_refrigerator_00",
        "asset": "res://assets/generated_refrigerator.glb",
        "height": 1.85,
        "mass": 65.0,
        "clearance": 1.0,
        "sha256": EXPECTED_REFRIGERATOR_SHA256,
    },
}

def build(root=ROOT, execute=True):
    root = Path(root)
    generator_dir = root / "tools" / "generators"
    assets_dir = root / "assets"
    assets_dir.mkdir(parents=True, exist_ok=True)
    sources = sorted(generator_dir.glob("*.py"))
    unknown = [p.name for p in sources if p.stem not in CATALOG]
    if unknown:
        raise RuntimeError("Unregistered asset generator(s): " + ", ".join(unknown))
    entries = []
    for source in sources:
        spec = CATALOG[source.stem]
        output = assets_dir / Path(spec["asset"]).name
        if execute:
            subprocess.run([sys.executable, str(source)], cwd=root, check=True)
        if not output.exists():
            raise RuntimeError("Generator did not produce " + str(output))
        data = output.read_bytes()
        if data[:4] != b"glTF":
            raise RuntimeError("Generated model is not GLB: " + str(output))
        sha = hashlib.sha256(data).hexdigest()
        if sha != spec["sha256"]:
            raise RuntimeError("Generator output differs from approved reference: " + str(output) + " " + sha)
        entries.append({
            "id": spec["id"], "asset": spec["asset"],
            "generator": source.relative_to(root).as_posix(),
            "version": hashlib.sha256(source.read_bytes()).hexdigest(),
            "sha256": sha, "height": spec["height"],
            "mass": spec["mass"], "clearance": spec["clearance"],
        })
    active = {Path(entry["asset"]).name for entry in entries}
    for orphan in assets_dir.glob("generated_*.glb"):
        if orphan.name not in active:
            orphan.unlink()
            print("REMOVED_STALE_ASSET", orphan.name)
    result = {"schema": 1, "assets": entries}
    (assets_dir / "generated_manifest.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print("GENERATED_MANIFEST_PASS", len(entries))
    return result

if __name__ == "__main__":
    build()
