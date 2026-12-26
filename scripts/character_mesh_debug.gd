extends RefCounted
## Preview-only visualization of actual skinned body and individual clothing surfaces.
## Never alters source geometry, material edits, or saved customization data.
const BODY_COLOR := Color(0.0, 0.96, 1.0, 1.0)
const GARMENT_COLORS := [
    Color(1.0, 0.15, 0.23), Color(1.0, 0.78, 0.05),
    Color(0.73, 0.26, 1.0), Color(0.14, 1.0, 0.31),
    Color(1.0, 0.34, 0.85), Color(0.25, 0.49, 1.0),
    Color(1.0, 0.52, 0.15), Color(0.60, 1.0, 0.05),
    Color(0.98, 0.20, 0.58), Color(0.22, 0.88, 0.53),
]
var parts: RefCounted
var wardrobe: RefCounted
var body_enabled := false
var clothing_enabled := false
var body_copies: Array[MeshInstance3D] = []
var clothing_originals: Dictionary = {}

func setup(character_parts: RefCounted, clothing: RefCounted) -> void:
    parts = character_parts
    wardrobe = clothing

func set_body_enabled(enabled: bool) -> void:
    body_enabled = enabled
    refresh()

func set_clothing_enabled(enabled: bool) -> void:
    clothing_enabled = enabled
    refresh()

static func is_body_source(entry: Dictionary) -> bool:
    var name := str(entry["material"].resource_name).to_lower()
    return name.contains("_body_") and name.contains("_skin") and not name.begins_with("wardrobe")

static func is_clothing(entry: Dictionary) -> bool:
    return str(entry["region"]) in ["Tops","Bottoms","Connections / waist"]

func _body_material() -> Material:
    var shader := Shader.new()
    # Depth test is intentionally disabled so the body remains visible through any garment.
    # Two-sided wireframe prevents the reference skin from obscuring the actual fabric.
    shader.code = "shader_type spatial; render_mode unshaded, wireframe, cull_disabled, depth_test_disabled, shadows_disabled; void fragment() { ALBEDO=vec3(0.0,0.96,1.0); }"
    var result := ShaderMaterial.new()
    result.shader = shader
    return result

func _make_body_copy(source: MeshInstance3D, material: Material) -> MeshInstance3D:
    var copy := MeshInstance3D.new()
    copy.name = "CharacterBodyReferenceDebug"
    copy.mesh = source.mesh
    copy.transform = source.transform
    copy.skin = source.skin
    copy.skeleton = source.skeleton
    copy.material_override = material
    copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    # Attach as a sibling so the relative skeleton path and rest transform match.
    source.get_parent().add_child(copy)
    return copy

func _refresh_body() -> void:
    for copy in body_copies:
        if is_instance_valid(copy):
            copy.queue_free()
    body_copies.clear()
    if not body_enabled:
        return
    var material := _body_material()
    var seen: Dictionary = {}
    for id in parts.entries:
        var entry: Dictionary = parts.entries[id]
        if not is_body_source(entry):
            continue
        var node: MeshInstance3D = entry["node"]
        if seen.has(node):
            continue
        seen[node] = true
        body_copies.append(_make_body_copy(node,material))

func _color_material(color: Color) -> Material:
    var mat := StandardMaterial3D.new()
    mat.albedo_color = color
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    mat.no_depth_test = false
    return mat

func _clear_clothing() -> void:
    for id in clothing_originals:
        if not parts.entries.has(id):
            continue
        var entry: Dictionary = parts.entries[id]
        var node: MeshInstance3D = entry["node"]
        if is_instance_valid(node):
            node.set_surface_override_material(int(entry["surface"]),clothing_originals[id])
    clothing_originals.clear()

func _refresh_clothing() -> void:
    _clear_clothing()
    if not clothing_enabled:
        return
    var ids: Array = parts.entries.keys()
    ids.sort()
    var color_index := 0
    for id in ids:
        var entry: Dictionary = parts.entries[id]
        if not is_clothing(entry):
            continue
        var node: MeshInstance3D = entry["node"]
        if not node.visible:
            continue
        var surface: int = entry["surface"]
        var previous: Material = node.get_surface_override_material(surface)
        if previous == wardrobe.hidden_material:
            continue
        if parts.settings.has(id) and bool(parts.settings[id].get("hidden",false)):
            continue
        clothing_originals[id] = previous
        node.set_surface_override_material(surface,_color_material(GARMENT_COLORS[color_index % GARMENT_COLORS.size()]))
        color_index += 1

func refresh() -> void:
    # Restoring clothing overrides before reconstructing them preserves customized materials.
    _refresh_body()
    _refresh_clothing()

func clear() -> void:
    body_enabled = false
    clothing_enabled = false
    _clear_clothing()
    _refresh_body()
