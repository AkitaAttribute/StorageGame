extends SceneTree
const Generated = preload("res://scripts/generated_asset_registry.gd")

func _initialize() -> void:
    call_deferred("_run")

func fail(message: String) -> void:
    push_error("Generated assets smoke: " + message)
    quit(1)

func _run() -> void:
    var manifest := Generated.read_manifest()
    var assets: Array[Dictionary] = Generated.valid_assets(manifest)
    if assets.size() != 1 or str(assets[0]["id"]) != "generated_refrigerator_00":
        fail("Missing generated refrigerator or generator manifest")
        return
    if Generated.should_prepare(true) or not Generated.should_prepare(false):
        fail("Update gate must skip generation when a newer build exists")
        return
    var changed := Generated.reconcile_cache(assets)
    var prior := {"props": {"fridge_00": {"position": [0, 1, 2]}, "generated_refrigerator_00": {"position": [0, 1, 2]}, "generated_deleted_00": {"position": [0, 1, 2]}}, "generated_versions": {"generated_refrigerator_00": "old-version"}}
    var filtered := Generated.filter_save(prior, assets, changed, ["fridge_00"])
    var props: Dictionary = filtered["props"]
    if not props.has("fridge_00") or props.has("generated_refrigerator_00") or props.has("generated_deleted_00"):
        fail("Versioned or deleted save object was not removed")
        return
    if not Generated.save_registry(assets) or not Generated.reconcile_cache(assets).is_empty():
        fail("Asset version cache is not stable")
        return
    var scene := load(str(assets[0]["asset"])) as PackedScene
    if scene == null:
        fail("Cannot import generated model as Godot PackedScene")
        return
    var instance := scene.instantiate() as Node3D
    if instance == null or instance.find_children("*", "MeshInstance3D", true, false).size() < 100:
        fail("Imported model missing high-detail geometry")
        return
    instance.free()
    var none: Array[Dictionary] = []
    var removed := Generated.reconcile_cache(none)
    if not removed.has("generated_refrigerator_00"):
        fail("Deleting generator did not invalidate old cache version")
        return
    var without := Generated.filter_save(prior, none, removed, ["fridge_00"])
    if (without["props"] as Dictionary).has("generated_refrigerator_00"):
        fail("Deleted generator leaves orphaned game object")
        return
    if not Generated.save_registry(assets):
        fail("Could not restore prepared registry")
        return
    print("GENERATED_ASSET_SMOKE_PASS")
    quit()
