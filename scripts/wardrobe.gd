extends RefCounted
## Separate slots, stable item IDs, and one shared animated skeleton.
const CATALOG := {
    "top": [{"id":"original","label":"Original uniform"},{"id":"uniform","label":"Shibu uniform"},{"id":"hoodie","label":"Casual hoodie"}],
    "bottom": [{"id":"original","label":"Original skirt"},{"id":"uniform","label":"Shibu skirt"},{"id":"trousers","label":"Casual trousers"}],
    "hat": [{"id":"none","label":"None"},{"id":"witch_hat","label":"Crocheted Halloween hat"}],
}
const FUTURE_SLOTS := ["arm","hand","face","leg","feet"]
var selected: Dictionary = {"top":"original","bottom":"original","hat":"none"}
var headwear: Node3D
var variants: Dictionary = {}
var originals: Dictionary = {"top": [], "bottom": [], "neck": [], "skin": []}
var trouser_body: MeshInstance3D
var hoodie_body: MeshInstance3D
var both_body: MeshInstance3D
var layered_skirts: Dictionary = {}
var open_hoodie: MeshInstance3D
var waist_lining: MeshInstance3D
var waist_facing: MeshInstance3D
var hidden_material: ShaderMaterial
var ready := false

func setup(avatar: Node3D) -> void:
    var shader := Shader.new()
    shader.code = "shader_type spatial; render_mode shadows_disabled; void fragment() { discard; }"
    hidden_material = ShaderMaterial.new()
    hidden_material.shader = shader
    for node in avatar.find_children("*","MeshInstance3D",true,false):
        var mesh_node := node as MeshInstance3D
        if mesh_node.mesh == null:
            continue
        for i in range(mesh_node.mesh.get_surface_count()):
            var mat := mesh_node.mesh.surface_get_material(i)
            if mat == null:
                continue
            var name := mat.resource_name.to_lower()
            if name.contains("wardrobewaistfacing"):
                waist_facing = mesh_node
                mesh_node.hide()
                continue
            if name.contains("wardrobewaistlining"):
                waist_lining = mesh_node
                mesh_node.hide()
                continue
            if name.contains("wardrobeopenhoodie"):
                open_hoodie = mesh_node
                mesh_node.hide()
                continue
            if name.contains("wardrobelayeredskirt"):
                var skirt_id := "original" if name.contains("original") else "uniform"
                layered_skirts[skirt_id] = mesh_node
                mesh_node.hide()
                continue
            if name.contains("wardrobebodyhoodieskin"):
                hoodie_body = mesh_node
                mesh_node.hide()
                continue
            if name.contains("wardrobebodybothskin"):
                both_body = mesh_node
                mesh_node.hide()
                continue
            if name.contains("wardrobebodytrousersskin"):
                trouser_body = mesh_node
                mesh_node.hide()
                continue
            var variant := ""
            for key in ["topuniform","tophoodie","bottomuniform","bottomtrousers"]:
                if name.contains("wardrobe"+key):
                    variant = key
                    break
            if not variant.is_empty():
                variants[variant] = mesh_node
                mesh_node.hide()
                continue
            var slot := ""
            if name.contains("_tops_"):
                slot = "top"
            elif name.contains("_bottoms_"):
                slot = "bottom"
            elif name.contains("_accessoryneck_"):
                slot = "neck"
            elif name.contains("_body_") and name.contains("_skin"):
                slot = "skin"
            if not slot.is_empty():
                originals[slot].append({"node":mesh_node,"index":i})
    ready = variants.size()==4 and is_instance_valid(waist_facing) and is_instance_valid(waist_lining) and is_instance_valid(open_hoodie) and layered_skirts.size()==2 and is_instance_valid(hoodie_body) and is_instance_valid(both_body) and is_instance_valid(trouser_body) and not originals["skin"].is_empty() and not originals["top"].is_empty() and not originals["bottom"].is_empty()
    print("WARDROBE_READY ",ready," variants=",variants.keys()," originals=",originals.keys())
    apply()

func setup_headwear(avatar: Node3D) -> void:
    # Called after character sizing so the otherwise-hidden hat cannot affect
    # the VRoid model bounding box or character height normalization.
    var skeleton_nodes := avatar.find_children("*","Skeleton3D",true,false)
    if skeleton_nodes.is_empty():
        push_error("Cannot attach hat: no avatar skeleton")
        return
    var rig := skeleton_nodes[0] as Skeleton3D
    if rig.find_bone("VRM_head") < 0:
        push_error("Cannot attach hat: VRM_head missing")
        return
    var mount := BoneAttachment3D.new()
    mount.name = "HatAttachment"
    mount.bone_name = "VRM_head"
    rig.add_child(mount)
    var scene := load("res://assets/custom_witch_hat.glb") as PackedScene
    if scene == null:
        push_error("Cannot attach hat: imported GLB unavailable")
        return
    headwear = scene.instantiate() as Node3D
    mount.add_child(headwear)
    # Model front is +Z, while this VRoid character is imported facing -Z.
    headwear.position = Vector3(0.0,0.15,0.0)
    headwear.rotation.y = PI
    headwear.scale = Vector3.ONE * 0.82
    headwear.hide()

func valid(slot: String, id: String) -> bool:
    if not CATALOG.has(slot):
        return false
    if slot == "hat":
        return id == "none" or (id == "witch_hat" and is_instance_valid(headwear))
    if id == "none":
        return true
    for item in CATALOG[slot]:
        if item["id"] == id:
            return id == "original" or variants.has(slot+id)
    return false

func restore(data: Variant) -> void:
    for slot in CATALOG:
        var default_id := "none" if slot == "hat" else "original"
        var id := str(data.get(slot,default_id)) if data is Dictionary else default_id
        selected[slot] = id if valid(slot,id) else default_id
    apply()

func choose(slot: String,id: String) -> bool:
    if not ready or not valid(slot,id):
        return false
    selected[slot] = id
    apply()
    return true

func show_original(slot: String, visible: bool) -> void:
    for entry in originals[slot]:
        var node: MeshInstance3D = entry["node"]
        if str(node.name).to_lower().begins_with("originalskirt") or str(node.name).to_lower().begins_with("originalskin"):
            node.visible = visible
        else:
            node.set_surface_override_material(int(entry["index"]),null if visible else hidden_material)

func original_visible(entry: Dictionary) -> bool:
    var node: MeshInstance3D = entry["node"]
    if str(node.name).to_lower().begins_with("originalskirt") or str(node.name).to_lower().begins_with("originalskin"):
        return node.visible
    return node.get_surface_override_material(int(entry["index"])) == null

func apply() -> void:
    if is_instance_valid(headwear):
        headwear.visible = selected.get("hat","none") == "witch_hat"
    var pants: bool = selected["bottom"] == "trousers"
    var has_skirt: bool = selected["bottom"] in ["original","uniform"]
    var hood: bool = selected["top"] == "hoodie"
    for key in variants:
        var node: MeshInstance3D = variants[key]
        node.visible = (key == "top"+str(selected["top"]) or key == "bottom"+str(selected["bottom"])) and (key != "bottomuniform" or not hood) and (key != "tophoodie" or not has_skirt)
    if is_instance_valid(open_hoodie):
        open_hoodie.visible = hood and has_skirt
    if is_instance_valid(waist_lining):
        waist_lining.visible = hood and has_skirt
    if is_instance_valid(waist_facing):
        waist_facing.visible = hood and has_skirt
    show_original("top",selected["top"]=="original")
    show_original("bottom",selected["bottom"]=="original" and not hood)
    show_original("neck",selected["top"]!="hoodie")
    show_original("skin",not pants and not hood)
    if is_instance_valid(trouser_body):
        trouser_body.visible = pants and not hood
    if is_instance_valid(hoodie_body):
        hoodie_body.visible = hood and not pants
    if is_instance_valid(both_body):
        both_body.visible = hood and pants
    for key in layered_skirts:
        var skirt: MeshInstance3D = layered_skirts[key]
        skirt.visible = hood and not pants and selected["bottom"] == key

func consistent() -> bool:
    if is_instance_valid(headwear) and headwear.visible != (selected.get("hat","none") == "witch_hat"):
        return false
    var pants: bool = selected["bottom"] == "trousers"
    var has_skirt: bool = selected["bottom"] in ["original","uniform"]
    var hood: bool = selected["top"] == "hoodie"
    if not ready or waist_facing.visible != (hood and has_skirt) or waist_lining.visible != (hood and has_skirt) or open_hoodie.visible != (hood and has_skirt) or trouser_body.visible != (pants and not hood) or hoodie_body.visible != (hood and not pants) or both_body.visible != (hood and pants):
        return false
    for key in layered_skirts:
        var skirt: MeshInstance3D = layered_skirts[key]
        var expected: bool = hood and not pants and selected["bottom"] == key
        if skirt.visible != expected:
            return false
    for entry in originals["skin"]:
        if original_visible(entry) != (not pants and not hood):
            return false
    for key in variants:
        var node: MeshInstance3D = variants[key]
        var expected: bool = (key == "top"+str(selected["top"]) or key == "bottom"+str(selected["bottom"])) and (key != "bottomuniform" or not hood) and (key != "tophoodie" or not has_skirt)
        if node.visible != expected:
            return false
    for slot in ["top","bottom"]:
        for entry in originals[slot]:
            if original_visible(entry) != (selected[slot]=="original" and (slot != "bottom" or not hood)):
                return false
    return true
