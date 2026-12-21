# Model assets (CC0)
With Python 3 and Node.js 22 installed, run `python tools/fetch_assets.py` before opening the project. The workflow does this automatically. The facility models are converted using glTF Transform's dequantize command because the original files require an extension not supported by Godot.
- Facility and animated unit: https://3dassets.dev/packs/self-storage-facility-and-loading-bay — CC0 1.0, AI-assisted per creator disclosure. Starter scene is static.
- Rogue: https://github.com/KayKit-Game-Assets/KayKit-Character-Pack-Adventures-1.0 — Kay Lousberg, CC0 1.0, rigged and animated. Pinned to commit 672074b73ba276876a19e8816ecdc5241817ab47.

- Sendagaya Shino: https://vroid.pixiv.help/hc/en-us/articles/360013482714-Sendagaya-Shino — Pixiv VRoid Studio official CC0 model. Original VRM 0.x from https://github.com/madjin/vrm-samples pinned to e16eb187100149a315ad92c3c9968f1d5baa6c7d. The linked VRoid Hub edition is VRM 1.0; the build uses the older freely downloadable original of the same character. Import uses standard glTF materials, without the VRM MToon shader or spring-bone physics. Existing KayKit animations are retargeted at runtime.

- Locomotion donor: Quaternius Universal Animation Library (CC0), humanoid mannequin and in-place walk/idle clips from https://github.com/call-me-sensei-app/toonlab at 2e354c52e5539e33fb3d8f339645b47e1ac937ca. Replaces the stylized KayKit locomotion donor. https://quaternius.com/packs/universalanimationlibrary.html

- Household refrigerator and desk: Quaternius Ultimate Home Interior Pack (CC0), from https://github.com/trebeljahr/quaternius-showcase pinned to 0128ca510d653bb04d6d1e4885bd8890b5050b4f. Original pack: https://quaternius.com/packs/ultimatehomeinterior.html. Screwdriver is original procedural geometry in scripts/household_props.gd.

- Build 23 household upgrades: Metal Office Desk (Ulan Cabanilla, CC0) https://polyhaven.com/a/metal_office_desk and Flathead Screwdriver (Dylan Detwiller, CC0) https://polyhaven.com/a/flathead_screwdriver. Official Poly Haven 1K glTF and texture dependencies, bundled to GLB. Boom Box by Microsoft, 2017 (CC0 1.0 Universal), distributed in the Khronos glTF Sample Assets repository: https://github.com/KhronosGroup/glTF-Sample-Assets/tree/e124e8d8d7330a5372bc2b4d00d39a4a9d7997ea/Models/BoomBox ; https://creativecommons.org/publicdomain/zero/1.0/ . Imported, scaled and given game collision/physics. The original Quaternius fridge is retained; the lamp and procedural screwdriver are superseded.

- The original Quaternius refrigerator is retained as a size reference. Its material-merged mesh is replaced at runtime by original articulated geometry in scripts/interactive_fridge.gd.

- `directional_walk.glb`: Quaternius Universal Animation Library 2, CC0 1.0, source https://quaternius.itch.io/universal-animation-library-2 . Pinned public asset copy: https://github.com/tilakpatell/tilakverse-assets/tree/85064399bbdacc0e8cc50807179490314bc4ff1c/quaternius/universal-animation-library-2 . Only eight authored in-place walking clips retained; unused animation data pruned. The original forward walk asset is retained.

- Wardrobe donors: CC0 Pixiv VRoid beta Sendagaya Shibu and HairSample_Male, from the same pinned madjin/vrm-samples commit. Shibu uniform material textures reuse Shino’s matching garment mesh; hoodie and trousers use actual donor geometry, fitted and reweighted to Shino’s existing humanoid bind matrices by `tools/wardrobe_assets.py`. https://vroid.pixiv.help/hc/en-us/articles/4402614652569-Do-VRoid-Studio-s-sample-models-come-with-conditions-of-use . No donor face, hair, or body is used. Original clothes remain the default. Fit is a first-pass approximation.

## Generated refrigerator (current local model)

`tools/generators/refrigerator.py` reproduces the user's approved detailed
Y-up refrigerator model *byte-for-byte* (111 meshes, embedded PBR steel grain,
colored gaskets/cabinet, chrome, condenser, ice dispenser and control panel).
Its authoritative SHA-256 is `d1d21fd294534923e636806c4ac2144ce39ae11093edd2bdce91cf254cbf65b7`.
Install `tools/requirements-assets.txt` then run `python3 tools/generate_assets.py`
before Godot import. CI does this for both Windows/Android builds.

The generator catalog is discovered by existing Python source files, not by
stale GLBs. The generated manifest records the generator source SHA-256 and
asset identity. A deleted generator removes its model and manifest entry at
build time; on device, stale cache files and removed/changed objects are
pruned from saves before loading the world. The game waits for the update
check, shows loading progress for model preparation, and never prepares models
if a newer update is available. Generated objects require at least one metre
of horizontal clearance from props and world collision.
