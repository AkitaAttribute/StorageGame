extends RefCounted
## Manifest is built exclusively from extant Python generators in CI.
## The installed PCK contains the imported GLBs. user:// only stores cache
## metadata; model generation never depends on Python being installed on Android.
const MANIFEST_PATH := "res://assets/generated_manifest.json"
const CACHE_DIR := "user://generated_assets"
const REGISTRY_PATH := CACHE_DIR + "/registry.json"

static func read_manifest() -> Dictionary:
    var file := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
    if file == null:
        return {}
    var parsed: Variant = JSON.parse_string(file.get_as_text())
    file.close()
    if not parsed is Dictionary or int(parsed.get("schema", 0)) != 1:
        return {}
    return parsed

static func valid_assets(manifest: Dictionary) -> Array[Dictionary]:
    var result: Array[Dictionary] = []
    var items: Variant = manifest.get("assets", [])
    if not items is Array:
        return result
    var known := {}
    for value in items:
        if not value is Dictionary:
            continue
        var definition: Dictionary = value
        var id := str(definition.get("id", ""))
        var path := str(definition.get("asset", ""))
        var generator := str(definition.get("generator", ""))
        var version := str(definition.get("version", ""))
        if not id.begins_with("generated_") or not path.begins_with("res://assets/generated_") or not path.ends_with(".glb"):
            continue
        if not generator.begins_with("tools/generators/") or not generator.ends_with(".py") or version.length() != 64 or known.has(id):
            continue
        if not ResourceLoader.exists(path):
            push_warning("Skipping missing generated model: " + path)
            continue
        var copy := definition.duplicate(true)
        copy["clearance"] = maxf(1.0, float(definition.get("clearance", 1.0)))
        known[id] = true
        result.append(copy)
    return result

static func versions(assets: Array[Dictionary]) -> Dictionary:
    var result := {}
    for entry in assets:
        result[str(entry["id"])] = str(entry["version"])
    return result

static func _previous_versions() -> Dictionary:
    var file := FileAccess.open(REGISTRY_PATH, FileAccess.READ)
    if file == null:
        return {}
    var parsed: Variant = JSON.parse_string(file.get_as_text())
    file.close()
    if not parsed is Dictionary or int(parsed.get("schema", 0)) != 1:
        return {}
    var past: Variant = parsed.get("versions", {})
    return past if past is Dictionary else {}

static func reconcile_cache(assets: Array[Dictionary]) -> Array[String]:
    var previous := _previous_versions()
    var current := versions(assets)
    var changed: Array[String] = []
    for id in previous.keys():
        if not current.has(id) or str(current[id]) != str(previous[id]):
            changed.append(str(id))
    for id in current.keys():
        if str(previous.get(id, "")) != str(current[id]) and not changed.has(str(id)):
            changed.append(str(id))
    var directory := DirAccess.open(CACHE_DIR)
    if directory != null:
        for filename in directory.get_files():
            if filename == "registry.json":
                continue
            var id := filename.get_slice(".", 0)
            if not current.has(id) or changed.has(id):
                DirAccess.remove_absolute(ProjectSettings.globalize_path(CACHE_DIR.path_join(filename)))
    return changed

static func save_registry(assets: Array[Dictionary]) -> bool:
    if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR)) != OK:
        return false
    var file := FileAccess.open(REGISTRY_PATH, FileAccess.WRITE)
    if file == null:
        return false
    file.store_string(JSON.stringify({"schema": 1, "versions": versions(assets)}))
    file.flush()
    file.close()
    return true

static func filter_save(saved: Dictionary, assets: Array[Dictionary], changed: Array[String], base_ids: Array[String]) -> Dictionary:
    var state := saved.duplicate(true)
    var original: Variant = state.get("props", {})
    var records: Dictionary = original.duplicate(true) if original is Dictionary else {}
    var accepted := {}
    for id in base_ids:
        accepted[id] = true
    var expected := versions(assets)
    for id in expected.keys():
        accepted[id] = true
    var persisted: Variant = state.get("generated_versions", {})
    var old_versions: Dictionary = persisted if persisted is Dictionary else {}
    for key in records.keys():
        var id := str(key)
        if not accepted.has(id) or (id.begins_with("generated_") and (changed.has(id) or str(old_versions.get(id, "")) != str(expected.get(id, "")))):
            records.erase(key)
    state["props"] = records
    state["generated_versions"] = expected
    return state

static func should_prepare(update_available: bool) -> bool:
    return not update_available
