extends RefCounted
## Bone-based secondary collision approximations: preserve the authored
## skin and constrain actual hair/skirt chains, not a world physics cloth.
var skeleton: Skeleton3D
var rig: RefCounted
var visual: Node3D
var groups: Dictionary = {"HAIR": [], "SKIRT": []}
var last_pose: Dictionary = {}
var skirt_half_width := 0.0
# Low-resolution surface samples of the actual skinned fabric. The
# waist stays attached; the lower skirt can yield inward to the hand.
const HAND_MARGIN := 0.012
const MAX_COMPRESSION := 0.065
var skirt_samples: Array[Dictionary] = []
var skirt_sample_bones: Dictionary = {}
var skirt_rest_positions: Dictionary = {}
var skirt_compression: Dictionary = {"left": 0.0, "right": 0.0}
var arm_residual: Dictionary = {"left": 0.0, "right": 0.0}
var last_contact_overlap := 0.0
var last_contact_compression := 0.0
# Sleeve geometry is measured once at load, not skinned/searched every tick.
var sleeve_profiles: Dictionary = {}
var skirt_enabled := true
var hoodie_enabled := false
var hoodie_sleeve_profiles: Dictionary = {}
var hoodie_samples: Array[Dictionary] = []
var hoodie_sample_bones: Dictionary = {}
var layered_contact_samples: Array[Dictionary] = []
var layered_contact_bones: Dictionary = {}
var fitted_sleeve_samples: Dictionary = {"left":[],"right":[]}
var fitted_sleeve_bones: Dictionary = {}
var fitted_skirt_samples: Array[Dictionary] = []
var fitted_skirt_bones: Dictionary = {}
var fitted_skirt_triangles: Array[Vector3i] = []
var hoodie_contact_faces := PackedVector3Array()
var fitted_skirt_edges: Array[Vector2i] = []
# Uniform angular/height bins are conservative broad phase only.
# Each candidate still receives the exact triangle intersection test.
const HOOD_CONTACT_ANGLES := 64
const HOOD_CONTACT_HEIGHT := .010
var hoodie_face_bins: Dictionary = {}
var hoodie_edge_bins: Dictionary = {}
var hoodie_edge_min_radius := PackedFloat32Array()
var hoodie_edge_starts := PackedVector2Array()
var hoodie_edge_vectors := PackedVector2Array()
var hoodie_edge_units := PackedVector2Array()
var hoodie_edge_heights := PackedFloat32Array()
var hoodie_edge_cross := PackedFloat32Array()
var hoodie_bin_left := PackedVector2Array()
var hoodie_bin_right := PackedVector2Array()
var hoodie_hem_low := 0.0
var hoodie_hem_high := 0.0
var hoodie_hem_last_usec := 0
var hoodie_face_min_radius: Dictionary = {}
var hoodie_hem_cached_goals := PackedFloat32Array()
var hoodie_hem_clock := 1.0
var hoodie_hem_peak_offset := 0.0
var hoodie_hem_previous_state := ""
const HOOD_HEM_PERIOD := 1.0/20.0
var hoodie_arm_offset: Dictionary = {"left": 0.0, "right": 0.0}
# Cache contact targets, not the actual animated arm pose. Expensive skin
# sampling is limited to 15 Hz; the authored animation still runs every tick.
const FITTED_CONTACT_PERIOD := 1.0 / 15.0
var fitted_contact_clock := FITTED_CONTACT_PERIOD
var fitted_shoulder_goal: Dictionary = {"left":0.0,"right":0.0}
var fitted_elbow_goal: Dictionary = {"left":0.0,"right":0.0}
var fitted_elbow_offset: Dictionary = {"left":0.0,"right":0.0}
var fitted_previous_held := ""
var fitted_previous_state := ""
var hoodie_back_radius := 0.0
var trouser_arm_offset: Dictionary = {"left": 0.0, "right": 0.0}
# Only the layered skirt uses these translation-only cloth drivers.
const CLOTH_SECTORS := 24
var cloth_rows: Array = [[], [], []]
var cloth_max_segment_strain := 1.0
var cloth_max_lift := 0.0
var cloth_skin_samples: Array[Dictionary] = []
var cloth_skin_bones: Dictionary = {}
var hoodie_hem_drivers: Array[Dictionary] = []
var hoodie_hem_offsets := PackedFloat32Array()
var manual_hem_enabled := false
var manual_hem_offsets := PackedFloat32Array()
const HOOD_HEM_LIMIT := .075
const HOOD_HEM_MARGIN := .006
const HumanoitCloth = preload("res://scripts/humanoit_cloth.gd")
const BACKEND_HUMANOIT := "humanoit"
const BACKEND_LEGACY := "legacy"
var physics_backend := BACKEND_HUMANOIT
var constraint_cloth: RefCounted

func set_physics_backend(selected: String) -> void:
    var next := selected if selected in [BACKEND_HUMANOIT,BACKEND_LEGACY] else BACKEND_HUMANOIT
    if physics_backend == next:
        return
    physics_backend = next
    if constraint_cloth != null:
        constraint_cloth.reset()
    hoodie_hem_offsets.fill(0.0)
    hoodie_hem_cached_goals.fill(0.0)
    hoodie_hem_clock = HOOD_HEM_PERIOD
    fitted_contact_clock = FITTED_CONTACT_PERIOD
    last_contact_compression = 0.0
    last_contact_overlap = 0.0

func set_outfit(top: String, bottom: String) -> void:
    var was_fitted := hoodie_enabled and skirt_enabled
    hoodie_enabled = top == "hoodie"
    skirt_enabled = bottom in ["original","uniform"]
    if was_fitted != (hoodie_enabled and skirt_enabled):
        fitted_contact_clock = FITTED_CONTACT_PERIOD
        hoodie_hem_clock = HOOD_HEM_PERIOD
        hoodie_hem_cached_goals.fill(0.0)
        hoodie_hem_offsets.fill(0.0)
        hoodie_hem_previous_state = ""
        fitted_previous_state = ""
        fitted_shoulder_goal = {"left":0.0,"right":0.0}
        fitted_elbow_goal = {"left":0.0,"right":0.0}
        fitted_elbow_offset = {"left":0.0,"right":0.0}
        hoodie_arm_offset = {"left":0.0,"right":0.0}
        arm_residual = {"left":0.0,"right":0.0}
    if not skirt_enabled:
        skirt_compression = {"left": 0.0, "right": 0.0}
        arm_residual = {"left": 0.0, "right": 0.0}
    if not hoodie_enabled:
        hoodie_arm_offset = {"left": 0.0, "right": 0.0}
    if skirt_enabled:
        trouser_arm_offset = {"left": 0.0, "right": 0.0}


func setup(retargeter: RefCounted, root: Node3D, avatar: Node3D) -> void:
    rig = retargeter
    skeleton = rig.target
    visual = root
    for i in range(skeleton.get_bone_count()):
        var name := str(skeleton.get_bone_name(i))
        for group in groups:
            if name.begins_with("SEC_" + str(group) + "_"):
                groups[group].append(i)
                last_pose[i] = skeleton.get_bone_rest(i).basis.get_rotation_quaternion()
    var hips: int = rig.target_keys["hips"]
    var pelvis := common_rest(hips)
    for i in groups["SKIRT"]:
        skirt_half_width = maxf(skirt_half_width, absf(common_rest(i).x - pelvis.x) + 0.025)
    skirt_half_width = clampf(skirt_half_width, 0.17, 0.26)
    for bone in groups["SKIRT"]:
        skirt_rest_positions[bone] = skeleton.get_bone_rest(bone).origin
    cache_skirt_surface(avatar)
    measure_sleeves(avatar)
    measure_sleeves(avatar, true)
    cache_hoodie(avatar)
    cache_hoodie_hem()
    cache_hoodie_contact_faces(avatar)
    cache_layered_contact(avatar)
    cache_fitted_sleeves(avatar)
    cache_fitted_skirt(avatar)
    constraint_cloth = HumanoitCloth.new()
    constraint_cloth.setup(self)
    print("SECONDARY_COLLISION hair=", groups["HAIR"].size(), " skirt=", groups["SKIRT"].size(), " skirt_width=", skirt_half_width, " surface_samples=", skirt_samples.size())

# Cache a spatially decimated set of actual skin-weighted fabric
# vertices, including their influences on pelvis and skirt bones.
# Rest-to-pose transforms then follow the live deforming skirt.
func cache_skirt_surface(avatar: Node3D) -> void:
    var occupied: Dictionary = {}
    var pelvis := common_rest(int(rig.target_keys["hips"]))
    for node in avatar.find_children("*", "MeshInstance3D", true, false):
        var mesh_node := node as MeshInstance3D
        if str(mesh_node.name).to_lower().begins_with("wardrobe"):
            continue
        var skin := mesh_node.skin
        if mesh_node.mesh == null or skin == null:
            continue
        var binds: Dictionary = {}
        for i in range(skin.get_bind_count()):
            var name := str(skin.get_bind_name(i))
            var bone := skeleton.find_bone(name) if not name.is_empty() else skin.get_bind_bone(i)
            if bone >= 0 and bone < skeleton.get_bone_count():
                binds[i] = bone
        for surface in range(mesh_node.mesh.get_surface_count()):
            var arrays := mesh_node.mesh.surface_get_arrays(surface)
            if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
                continue
            var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
            var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
            if vertices.is_empty() or bones.is_empty() or weights.size() != bones.size():
                continue
            var stride := int(bones.size() / vertices.size())
            for i in range(vertices.size()):
                var ids: Array[int] = []
                var amounts: Array[float] = []
                var influence := 0.0
                var total := 0.0
                for j in range(stride):
                    var bind := bones[i * stride + j]
                    var weight := weights[i * stride + j]
                    if weight <= 0.0001 or not binds.has(bind):
                        continue
                    var bone: int = binds[bind]
                    ids.append(bone)
                    amounts.append(weight)
                    total += weight
                    if groups["SKIRT"].has(bone):
                        influence += weight
                if influence < 0.25 or total < 0.001:
                    continue
                var local := skeleton.to_local(mesh_node.to_global(vertices[i]))
                var p: Vector3 = rig.target_basis * local * float(rig.target_scale) - pelvis
                if absf(p.x) > 0.45 or absf(p.z) > 0.40 or p.y > 0.20 or p.y < -0.65:
                    continue
                var cell := Vector3i(roundi(p.x / 0.018), roundi(p.y / 0.018), roundi(p.z / 0.018))
                if occupied.has(cell):
                    continue
                occupied[cell] = true
                for bone in ids:
                    skirt_sample_bones[bone] = skeleton.get_bone_global_rest(bone).affine_inverse()
                skirt_samples.append({"point": local, "ids": ids, "weights": amounts, "total": total})

# Fit the proximal upper-arm/sleeve envelope from the avatar's actual
# weighted vertices. Ignore hair and distal bare arm geometry. The fitted
# volume follows the upper arm rather than inflating the entire torso.
func measure_sleeves(avatar: Node3D, hoodie: bool = false) -> void:
    for side in ["left", "right"]:
        var upper: int = rig.target_keys[side + "UpperArm"]
        var lower: int = rig.target_keys[side + "LowerArm"]
        var shoulder: int = rig.target_keys.get(side + "Shoulder", -1)
        var rest := skeleton.get_bone_global_rest(upper)
        var axis := skeleton.get_bone_global_rest(lower).origin - rest.origin
        var length := axis.length()
        if length < 0.0001:
            continue
        var radial: Array[float] = []
        for node in avatar.find_children("*", "MeshInstance3D", true, false):
            var mesh_node := node as MeshInstance3D
            var node_name := str(mesh_node.name).to_lower()
            if hoodie and node_name != "wardrobetophoodie":
                continue
            if not hoodie and node_name.begins_with("wardrobe"):
                continue
            var skin := mesh_node.skin
            if mesh_node.mesh == null or skin == null:
                continue
            var arm_binds: Dictionary = {}
            for bind in range(skin.get_bind_count()):
                var name := str(skin.get_bind_name(bind))
                var bone := skeleton.find_bone(name) if not name.is_empty() else skin.get_bind_bone(bind)
                if bone == upper or (shoulder >= 0 and bone == shoulder):
                    arm_binds[bind] = true
            if arm_binds.is_empty():
                continue
            for surface in range(mesh_node.mesh.get_surface_count()):
                var arrays := mesh_node.mesh.surface_get_arrays(surface)
                if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
                    continue
                var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
                var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
                var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
                if vertices.is_empty() or bones.is_empty() or weights.size() != bones.size():
                    continue
                var stride := int(bones.size() / vertices.size())
                for i in range(vertices.size()):
                    var influence := 0.0
                    for j in range(stride):
                        if arm_binds.has(bones[i * stride + j]):
                            influence += weights[i * stride + j]
                    if influence < 0.45:
                        continue
                    var offset := skeleton.to_local(mesh_node.to_global(vertices[i])) - rest.origin
                    var t := offset.dot(axis) / axis.length_squared()
                    if t < -0.08 or t > 0.48:
                        continue
                    var radius := (offset - axis * t).length() * float(rig.target_scale)
                    if radius > 0.015 and radius < 0.15:
                        radial.append(radius)
        radial.sort()
        # A percentile rejects isolated blended torso/armhole vertices.
        # Never enlarge the full arm; only the short proximal sleeve.
        var radius := 0.065
        if not radial.is_empty():
            radius = clampf(radial[floori(float(radial.size() - 1) * 0.92)] + 0.006, 0.045, 0.105)
        if hoodie:
            hoodie_sleeve_profiles[side] = {"radius": radius, "samples": radial.size()}
        else:
            sleeve_profiles[side] = {"radius": radius, "samples": radial.size()}
        print("HAIR_SLEEVE ", side, " hoodie=", hoodie, " samples=", radial.size(), " radius=", radius)

func sleeve_colliders() -> Array:
    var result: Array = []
    var profiles := hoodie_sleeve_profiles if hoodie_enabled else sleeve_profiles
    for side in ["left", "right"]:
        if not profiles.has(side):
            continue
        var shoulder := at(side + "UpperArm")
        var elbow := at(side + "LowerArm")
        var radius: float = profiles[side]["radius"]
        if hoodie_enabled:
            radius = minf(radius,float(sleeve_profiles[side]["radius"])+0.012)
        result.append([shoulder.lerp(elbow, 0.06), shoulder.lerp(elbow, 0.30), radius])
    return result

# Only a contacting link gets displaced. Preserve the original torso
# solver and do not add new rotations at hair roots or terminal bones.
# A narrow extra sample catches hair crossing a sleeve between joints.
func sleeve_link_goal(start: Vector3, end: Vector3, volumes: Array) -> Vector3:
    var correction := Vector3.ZERO
    for volume in volumes:
        for fraction in [0.65, 1.0]:
            var point := start.lerp(end, float(fraction))
            var center: Vector3 = (volume[0] + volume[1]) * 0.5
            var preferred := point - center
            if preferred.length_squared() < 0.000001:
                preferred = Vector3.UP
            var pushed := outside_capsule(point, volume[0], volume[1], float(volume[2]), preferred)
            var change := (pushed - point) / float(fraction)
            if change.length_squared() > correction.length_squared():
                correction = change
    return end + correction.limit_length(0.035)

# Cache a sparse, torso-weighted surface of the actual hoodie. Sleeve
# vertices must not repel the very arm to which they are attached.
func cache_hoodie(avatar: Node3D) -> void:
    var torso: Array[int] = []
    for key in ["hips","spine","chest","upperChest","neck"]:
        if rig.target_keys.has(key):
            torso.append(int(rig.target_keys[key]))
    var occupied: Dictionary = {}
    var chest := common_rest(int(rig.target_keys["chest"]))
    var neck := common_rest(int(rig.target_keys["neck"]))
    var hip := common_rest(int(rig.target_keys["hips"]))
    var back_depth := 0.0
    for node in avatar.find_children("*","MeshInstance3D",true,false):
        var mesh_node := node as MeshInstance3D
        if str(mesh_node.name).to_lower() != "wardrobetophoodie" or mesh_node.mesh == null or mesh_node.skin == null:
            continue
        var skin := mesh_node.skin
        var binds: Dictionary = {}
        for i in range(skin.get_bind_count()):
            var name := str(skin.get_bind_name(i))
            var bone := skeleton.find_bone(name) if not name.is_empty() else skin.get_bind_bone(i)
            if bone >= 0:
                binds[i] = bone
        for surface in range(mesh_node.mesh.get_surface_count()):
            var arrays := mesh_node.mesh.surface_get_arrays(surface)
            var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
            var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
            if vertices.is_empty() or bones.is_empty() or weights.size() != bones.size():
                continue
            var stride := int(bones.size()/vertices.size())
            for i in range(vertices.size()):
                var ids: Array[int] = []
                var amounts: Array[float] = []
                var influence := 0.0
                var total := 0.0
                for j in range(stride):
                    var bind := bones[i*stride+j]
                    var weight := weights[i*stride+j]
                    if weight <= 0.0001 or not binds.has(bind):
                        continue
                    var bone: int = binds[bind]
                    ids.append(bone)
                    amounts.append(weight)
                    total += weight
                    if torso.has(bone):
                        influence += weight
                if total < 0.001 or influence/total < 0.60:
                    continue
                var local := skeleton.to_local(mesh_node.to_global(vertices[i]))
                var point: Vector3 = rig.target_basis * local * float(rig.target_scale)
                if absf(point.x-hip.x) > 0.24:
                    continue
                if point.y > chest.y and point.y < neck.y+0.09:
                    back_depth = maxf(back_depth, chest.z-point.z)
                # Keep only the lower and side fabric for hand contact.
                if point.y < hip.y-0.25 or point.y > neck.y or absf(point.x-hip.x) < 0.055:
                    continue
                var cell := Vector3i(roundi(point.x/0.035),roundi(point.y/0.035),roundi(point.z/0.035))
                if occupied.has(cell):
                    continue
                occupied[cell] = true
                for bone in ids:
                    hoodie_sample_bones[bone] = skeleton.get_bone_global_rest(bone).affine_inverse()
                hoodie_samples.append({"point":local,"ids":ids,"weights":amounts,"total":total})
    if back_depth > 0.03:
        hoodie_back_radius = clampf(back_depth-0.035+0.010,0.065,0.125)
    print("HOODIE_CONTACT samples=",hoodie_samples.size()," hood_radius=",hoodie_back_radius)

# Use the actual open hoodie and layered skirt for this outfit. Include
# cloth-ring influences and exclude sleeve influences; sample indexed
# vertices only, including the new hem after animation.
func cache_layered_contact(avatar: Node3D) -> void:
    var allowed: Array[int] = []
    for key in ["hips","spine","chest","upperChest","neck"]:
        if rig.target_keys.has(key):
            allowed.append(int(rig.target_keys[key]))
    for row in cloth_rows:
        for entry in row:
            allowed.append(int(entry["bone"]))
    for entry in hoodie_hem_drivers:
        allowed.append(int(entry["bone"]))
    var occupied: Dictionary = {}
    var hip := common_rest(int(rig.target_keys["hips"]))
    var neck := common_rest(int(rig.target_keys["neck"]))
    for node in avatar.find_children("*","MeshInstance3D",true,false):
        var mesh_node := node as MeshInstance3D
        var label := str(mesh_node.name).to_lower()
        if label not in ["wardrobeopenhoodie","wardrobelayeredskirtoriginal"] or mesh_node.mesh == null or mesh_node.skin == null:
            continue
        var skin := mesh_node.skin
        var binds: Dictionary = {}
        for i in range(skin.get_bind_count()):
            var bind_name := str(skin.get_bind_name(i))
            var bone := skeleton.find_bone(bind_name) if not bind_name.is_empty() else skin.get_bind_bone(i)
            if bone >= 0:
                binds[i] = bone
        for surface in range(mesh_node.mesh.get_surface_count()):
            var arrays := mesh_node.mesh.surface_get_arrays(surface)
            var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
            var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
            var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
            if vertices.is_empty() or bones.is_empty() or indices.is_empty():
                continue
            var stride := int(bones.size()/vertices.size())
            for i in indices:
                var local := skeleton.to_local(mesh_node.to_global(vertices[i]))
                var point: Vector3 = rig.target_basis*local*float(rig.target_scale)
                if point.y < hip.y-.35 or point.y > neck.y or absf(point.x-hip.x) < .045 or absf(point.x-hip.x) > .28:
                    continue
                var cell := Vector3i(roundi(point.x/.015),roundi(point.y/.015),roundi(point.z/.015))
                if occupied.has(cell):
                    continue
                var ids: Array[int] = []
                var amounts: Array[float] = []
                var total := 0.0
                var influence := 0.0
                for j in range(stride):
                    var bind := bones[i*stride+j]
                    var weight := weights[i*stride+j]
                    if weight <= .0001 or not binds.has(bind):
                        continue
                    var bone: int = binds[bind]
                    ids.append(bone)
                    amounts.append(weight)
                    total += weight
                    if allowed.has(bone):
                        influence += weight
                if total < .001 or influence/total < .8:
                    continue
                occupied[cell] = true
                for bone in ids:
                    layered_contact_bones[bone] = skeleton.get_bone_global_rest(bone).affine_inverse()
                layered_contact_samples.append({"point":local,"ids":ids,"weights":amounts,"total":total})
    print("LAYERED_ARM_CONTACT samples=",layered_contact_samples.size())

# Actual sleeve geometry, not joint centers: cache the weighted cuff
# and forearm surface separately from the torso/skirt contact cache.
func cache_fitted_sleeves(avatar: Node3D) -> void:
    for node in avatar.find_children("*","MeshInstance3D",true,false):
        var mesh_node := node as MeshInstance3D
        if str(mesh_node.name).to_lower() != "wardrobeopenhoodie" or mesh_node.mesh == null or mesh_node.skin == null:
            continue
        var skin := mesh_node.skin
        var binds: Dictionary = {}
        for i in range(skin.get_bind_count()):
            var bind_name := str(skin.get_bind_name(i))
            var bone := skeleton.find_bone(bind_name) if not bind_name.is_empty() else skin.get_bind_bone(i)
            if bone >= 0:
                binds[i] = bone
        var occupied: Dictionary = {}
        for surface in range(mesh_node.mesh.get_surface_count()):
            var arrays := mesh_node.mesh.surface_get_arrays(surface)
            var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
            var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
            var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
            if vertices.is_empty() or bones.is_empty() or indices.is_empty():
                continue
            var stride := int(bones.size()/vertices.size())
            for i in indices:
                var local := skeleton.to_local(mesh_node.to_global(vertices[i]))
                var common: Vector3 = rig.target_basis*local*float(rig.target_scale)
                var side := "left"
                # Determine side using actual anatomical upper arm axes.
                var left: int = rig.target_keys["leftUpperArm"]
                var right: int = rig.target_keys["rightUpperArm"]
                side = "left" if absf(common.x-common_rest(left).x)<absf(common.x-common_rest(right).x) else "right"
                var upper: int = rig.target_keys[side+"UpperArm"]
                var lower: int = rig.target_keys[side+"LowerArm"]
                var hand: int = rig.target_keys[side+"Hand"]
                var ids: Array[int] = []
                var amounts: Array[float] = []
                var influence := 0.0
                var total := 0.0
                for j in range(stride):
                    var bind := bones[i*stride+j]
                    var weight := weights[i*stride+j]
                    if weight <= .0001 or not binds.has(bind):
                        continue
                    var bone: int = binds[bind]
                    ids.append(bone)
                    amounts.append(weight)
                    total += weight
                    if bone==upper or bone==lower or bone==hand:
                        influence += weight
                if total < .001 or influence/total < .55 or absf(common.x)<.24:
                    continue
                var cell := Vector3i(roundi(common.x/.009),roundi(common.y/.009),roundi(common.z/.009))
                if occupied.has(cell):
                    continue
                occupied[cell] = true
                for bone in ids:
                    fitted_sleeve_bones[bone] = skeleton.get_bone_global_rest(bone).affine_inverse()
                fitted_sleeve_samples[side].append({"point":local,"ids":ids,"weights":amounts,"total":total})
    print("FITTED_SLEEVE_CACHE ",fitted_sleeve_samples["left"].size(),"/",fitted_sleeve_samples["right"].size())

func cache_fitted_skirt(avatar: Node3D) -> void:
    var occupied: Dictionary = {}
    for node in avatar.find_children("*","MeshInstance3D",true,false):
        var mesh_node := node as MeshInstance3D
        if not str(mesh_node.name).to_lower().begins_with("originalskirt") or mesh_node.skin == null or mesh_node.mesh == null:
            continue
        var skin := mesh_node.skin
        var binds: Dictionary = {}
        for i in range(skin.get_bind_count()):
            var bind_name := str(skin.get_bind_name(i))
            var bone := skeleton.find_bone(bind_name) if not bind_name.is_empty() else skin.get_bind_bone(i)
            if bone>=0:
                binds[i]=bone
        for surface in range(mesh_node.mesh.get_surface_count()):
            var arrays := mesh_node.mesh.surface_get_arrays(surface)
            var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
            var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
            var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
            if vertices.is_empty() or bones.is_empty() or indices.is_empty():
                continue
            var stride := int(bones.size()/vertices.size())
            var mapped: Dictionary = {}
            for i in indices:
                if mapped.has(i):
                    continue
                var point := skeleton.to_local(mesh_node.to_global(vertices[i]))
                var cell := Vector3i(roundi(point.x/.002),roundi(point.y/.002),roundi(point.z/.002))
                if occupied.has(cell):
                    mapped[i] = int(occupied[cell])
                    continue
                var ids: Array[int] = []
                var amounts: Array[float] = []
                var total := 0.0
                for j in range(stride):
                    var bind := bones[i*stride+j]
                    var weight := weights[i*stride+j]
                    if weight<=.0001 or not binds.has(bind):
                        continue
                    var bone: int = binds[bind]
                    ids.append(bone)
                    amounts.append(weight)
                    total += weight
                    fitted_skirt_bones[bone]=skeleton.get_bone_global_rest(bone).affine_inverse()
                if total<=.001:
                    continue
                occupied[cell]=fitted_skirt_samples.size()
                mapped[i]=fitted_skirt_samples.size()
                fitted_skirt_samples.append({"point":point,"ids":ids,"weights":amounts,"total":total})
            for i in range(0,indices.size(),3):
                var x := indices[i]
                var y := indices[i+1]
                var z := indices[i+2]
                if mapped.has(x) and mapped.has(y) and mapped.has(z):
                    fitted_skirt_triangles.append(Vector3i(int(mapped[x]),int(mapped[y]),int(mapped[z])))
    # Indexed edges are shared by neighboring triangles. Sample each
    # edge once rather than repeating identical skin contact queries.
    var unique_edges: Dictionary = {}
    for triangle in fitted_skirt_triangles:
        for pair in [Vector2i(triangle.x,triangle.y),Vector2i(triangle.y,triangle.z),Vector2i(triangle.z,triangle.x)]:
            var edge := Vector2i(mini(pair.x,pair.y),maxi(pair.x,pair.y))
            if edge.x!=edge.y and not unique_edges.has(edge):
                unique_edges[edge] = true
                fitted_skirt_edges.append(edge)
    print("FITTED_SKIRT_CACHE ",fitted_skirt_samples.size()," triangles=",fitted_skirt_triangles.size()," unique_edges=",fitted_skirt_edges.size())

# The fitted skirt retains the original skin and solver. Measure it in
# pelvis rest coordinates, and deform only the neighboring hoodie edge.
func cache_hoodie_hem() -> void:
    var hips: int = rig.target_keys["hips"]
    var origin := skeleton.get_bone_global_rest(hips).origin
    for bone in range(skeleton.get_bone_count()):
        var name := str(skeleton.get_bone_name(bone))
        if not name.begins_with("HOOD_HEM_"):
            continue
        if skeleton.get_bone_parent(bone) != hips:
            push_error("Hoodie hem driver is not a pelvis child")
            continue
        var point := skeleton.get_bone_global_rest(bone).origin-origin
        hoodie_hem_drivers.append({"bone":bone,"sector":int(name.get_slice("_",2)),"point":point})
    hoodie_hem_drivers.sort_custom(func(a,b): return int(a["sector"]) < int(b["sector"]))
    hoodie_hem_offsets.resize(hoodie_hem_drivers.size())
    manual_hem_offsets.resize(hoodie_hem_drivers.size())
    hoodie_hem_cached_goals.resize(hoodie_hem_drivers.size())
    if hoodie_hem_drivers.size()==28:
        hoodie_hem_low = INF
        hoodie_hem_high = -INF
        for entry in hoodie_hem_drivers:
            var p: Vector3 = entry["point"]
            hoodie_hem_low = minf(hoodie_hem_low,p.y)
            hoodie_hem_high = maxf(hoodie_hem_high,p.y)
        # Immutable rest geometry: do not recreate or normalize the same
        # 28 edge vectors for every live skirt contact point.
        for i in range(28):
            var a: Vector3 = hoodie_hem_drivers[i]["point"]
            var b: Vector3 = hoodie_hem_drivers[(i+1)%28]["point"]
            var a2 := Vector2(a.x,a.z)
            var edge := Vector2(b.x,b.z)-a2
            hoodie_edge_starts.append(a2)
            hoodie_edge_vectors.append(edge)
            hoodie_edge_units.append(a2.normalized())
            hoodie_edge_heights.append(a.y)
            hoodie_edge_cross.append(a2.cross(edge))
        for sector_bin in range(HOOD_CONTACT_ANGLES):
            var start_angle := TAU*float(sector_bin)/float(HOOD_CONTACT_ANGLES)
            var finish_angle := TAU*float(sector_bin+1)/float(HOOD_CONTACT_ANGLES)
            hoodie_bin_left.append(Vector2(cos(start_angle),sin(start_angle)))
            hoodie_bin_right.append(Vector2(cos(finish_angle),sin(finish_angle)))
            var candidates := PackedInt32Array()
            var lower := INF
            for i in range(28):
                var a2 := hoodie_edge_starts[i]
                var edge := hoodie_edge_vectors[i]
                var b2 := a2+edge
                if hoodie_wedge_possible(a2,b2,b2,sector_bin):
                    candidates.append(i)
                    var t := clampf(-a2.dot(edge)/maxf(edge.length_squared(),.000000001),0.0,1.0)
                    lower=minf(lower,(a2+edge*t).length()-.00001)
            hoodie_edge_bins[sector_bin] = candidates
            hoodie_edge_min_radius.append(lower)
    print("HOODIE_LOCAL_HEM_CACHE ",hoodie_hem_drivers.size())

func hoodie_angular_bin(direction: Vector2) -> int:
    return mini(HOOD_CONTACT_ANGLES-1,floori(fposmod(atan2(direction.y,direction.x),TAU)*float(HOOD_CONTACT_ANGLES)/TAU))

# A convex triangle/edge cannot intersect the wedge if all of its
# vertices lie strictly outside either of the wedge's half-planes.
# Include a tolerance so boundary rays are never lost to rounding.
func hoodie_wedge_possible(a: Vector2, b: Vector2, c: Vector2, sector_bin: int) -> bool:
    var left := hoodie_bin_left[sector_bin]
    var right := hoodie_bin_right[sector_bin]
    return maxf(left.cross(a),maxf(left.cross(b),left.cross(c)))>=-.0001 and minf(right.cross(a),minf(right.cross(b),right.cross(c)))<=.0001

# Cache the actual lower hoodie surface in pelvis-rest coordinates.
# The lower torso is pelvis-weighted; the new hem drivers contribute
# radial translation only. The undeformed section gives a stable
# target and avoids feedback from the previous frame's correction.
func cache_hoodie_contact_faces(avatar: Node3D) -> void:
    if hoodie_hem_drivers.size()!=28:
        return
    var hips: int = rig.target_keys["hips"]
    var origin := skeleton.get_bone_global_rest(hips).origin
    var low := INF
    var high := -INF
    for entry in hoodie_hem_drivers:
        var p: Vector3 = entry["point"]
        low = minf(low,p.y)
        high = maxf(high,p.y)
    for node in avatar.find_children("*","MeshInstance3D",true,false):
        var mesh_node := node as MeshInstance3D
        if str(mesh_node.name).to_lower() != "wardrobeopenhoodie" or mesh_node.mesh==null:
            continue
        var to_skeleton := skeleton.global_transform.affine_inverse()*mesh_node.global_transform
        var faces := mesh_node.mesh.get_faces()
        for i in range(0,faces.size(),3):
            var a := to_skeleton*faces[i]-origin
            var b := to_skeleton*faces[i+1]-origin
            var c := to_skeleton*faces[i+2]-origin
            if minf(a.y,minf(b.y,c.y))>high+.075 or maxf(a.y,maxf(b.y,c.y))<low-.010:
                continue
            if maxf(absf(a.x),maxf(absf(b.x),absf(c.x)))>.28:
                continue
            var face_index := hoodie_contact_faces.size()
            hoodie_contact_faces.append(a)
            hoodie_contact_faces.append(b)
            hoodie_contact_faces.append(c)
            var y0 := floori((minf(a.y,minf(b.y,c.y))-.00001)/HOOD_CONTACT_HEIGHT)
            var y1 := floori((maxf(a.y,maxf(b.y,c.y))+.00001)/HOOD_CONTACT_HEIGHT)
            var a2 := Vector2(a.x,a.z)
            var b2 := Vector2(b.x,b.z)
            var c2 := Vector2(c.x,c.z)
            for sector_bin in range(HOOD_CONTACT_ANGLES):
                if not hoodie_wedge_possible(a2,b2,c2,sector_bin):
                    continue
                for height_bin in range(y0,y1+1):
                    var key := Vector2i(sector_bin,height_bin)
                    var bucket: PackedInt32Array = hoodie_face_bins.get(key,PackedInt32Array())
                    bucket.append(face_index)
                    hoodie_face_bins[key] = bucket
                    # The horizontal AABB contains the entire triangle.
                    # Its distance to the origin is a conservative lower
                    # bound on every possible radial intersection.
                    var x_min := minf(a.x,minf(b.x,c.x))
                    var x_max := maxf(a.x,maxf(b.x,c.x))
                    var z_min := minf(a.z,minf(b.z,c.z))
                    var z_max := maxf(a.z,maxf(b.z,c.z))
                    var x_near := maxf(0.0,maxf(x_min,-x_max))
                    var z_near := maxf(0.0,maxf(z_min,-z_max))
                    var lower := Vector2(x_near,z_near).length()
                    hoodie_face_min_radius[key] = minf(float(hoodie_face_min_radius.get(key,INF)),lower)
    var max_bucket := 0
    for bucket in hoodie_face_bins.values():
        max_bucket = maxi(max_bucket,bucket.size())
    print("HOODIE_CONTACT_SURFACE ",hoodie_contact_faces.size()/3," bins=",hoodie_face_bins.size()," max_candidates=",max_bucket)

func hoodie_section_radius(height: float, direction: Vector2, brute_force: bool = false) -> float:
    var origin := Vector3(0.0,height,0.0)
    var ray := Vector3(direction.x,0.0,direction.y)
    var result := 0.0
    var candidates: PackedInt32Array
    if brute_force:
        candidates = PackedInt32Array(range(0,hoodie_contact_faces.size(),3))
    else:
        candidates = hoodie_face_bins.get(Vector2i(hoodie_angular_bin(direction),floori(height/HOOD_CONTACT_HEIGHT)),PackedInt32Array())
    for i in candidates:
        var a := hoodie_contact_faces[i]
        var b := hoodie_contact_faces[i+1]
        var c := hoodie_contact_faces[i+2]
        if height<minf(a.y,minf(b.y,c.y)) or height>maxf(a.y,maxf(b.y,c.y)):
            continue
        var hit: Variant = Geometry3D.ray_intersects_triangle(origin,ray,a,b,c)
        if hit==null:
            hit=Geometry3D.ray_intersects_triangle(origin,ray,c,b,a)
        if hit!=null:
            var p: Vector3 = hit
            result=maxf(result,Vector2(p.x,p.z).dot(direction))
    return result

# CI checks the index against the original exhaustive scan. This is
# not part of gameplay; the exact narrow-phase result must be preserved.
func verify_hoodie_contact_index() -> bool:
    if hoodie_face_bins.is_empty() or hoodie_edge_bins.size()!=HOOD_CONTACT_ANGLES:
        return false
    var queries := 0
    for height_index in range(ceili((hoodie_hem_high+.065-hoodie_hem_low+.008)/.009)+1):
        var height := hoodie_hem_low-.008+float(height_index)*.009
        for sample in range(HOOD_CONTACT_ANGLES*2):
            var angle := TAU*float(sample)/float(HOOD_CONTACT_ANGLES*2)
            var direction := Vector2(cos(angle),sin(angle))
            if absf(hoodie_section_radius(height,direction)-hoodie_section_radius(height,direction,true))>.00001:
                print("HOODIE_CONTACT_INDEX_MISMATCH ",height," ",angle)
                return false
            queries += 1
    print("HOODIE_CONTACT_INDEX_PASS queries=",queries)
    return true

# Intersect each live contact ray with the actual 28-edge resting hem.
# A point can only push its two neighboring sectors, not the entire
# waistband. Adjacent drivers are displaced radially, never lifted.
func hoodie_hem_goals(points: PackedVector3Array) -> PackedFloat32Array:
    var goals := PackedFloat32Array()
    var count := hoodie_hem_drivers.size()
    goals.resize(count)
    if count != 28:
        return goals
    for point in points:
        if point.y < hoodie_hem_low-.008 or point.y > hoodie_hem_high+.065:
            continue
        var radial := Vector2(point.x,point.z)
        var distance := radial.length()
        if distance < .001:
            continue
        var direction := radial/distance
        var angular_bin := hoodie_angular_bin(direction)
        var key := Vector2i(angular_bin,floori(point.y/HOOD_CONTACT_HEIGHT))
        var section_lower: float = hoodie_face_min_radius.get(key,INF)
        # No ray in this bin can demand a positive correction if the
        # point is strictly inside both the hem and triangle bounds.
        if distance+HOOD_HEM_MARGIN<=minf(section_lower,hoodie_edge_min_radius[angular_bin]):
            continue
        var candidates: PackedInt32Array = hoodie_edge_bins[angular_bin]
        var section := -1.0
        for i in candidates:
            var j := (i+1)%count
            var a2 := hoodie_edge_starts[i]
            var edge := hoodie_edge_vectors[i]
            var denominator := direction.cross(edge)
            if absf(denominator)<.000001:
                continue
            var t := a2.cross(direction)/denominator
            var radius := hoodie_edge_cross[i]/denominator
            if t < -.0001 or t > 1.0001 or radius <= 0.0:
                continue
            var height := lerpf(hoodie_edge_heights[i],hoodie_edge_heights[j],clampf(t,0.0,1.0))
            if point.y < height-.008 or point.y > height+.065:
                continue
            # The edge is often wider than the fabric just above it.
            # Compare against that actual section as well, so upper
            # pleat contacts are not missed by an edge-only proxy.
            var alignment := maxf(.70,minf(direction.dot(hoodie_edge_units[i]),direction.dot(hoodie_edge_units[j])))
            var influence := maxf(.55,1.0-smoothstep(.018,.110,point.y-height))
            # If even the smallest possible section cannot improve
            # either driver's current goal, skip the exact ray. This
            # also rejects points well inside the garment. Otherwise
            # evaluate the actual section once per point, not per edge.
            var lower := minf(radius,section_lower)
            var upper_demand := clampf((distance+HOOD_HEM_MARGIN-lower)/(alignment*influence),0.0,HOOD_HEM_LIMIT)
            if upper_demand<=minf(goals[i],goals[j]):
                continue
            if section<0.0:
                section = hoodie_section_radius(point.y,direction)
            var surface_radius := section if section>.025 else radius
            var demand := clampf((distance+HOOD_HEM_MARGIN-surface_radius)/(alignment*influence),0.0,HOOD_HEM_LIMIT)
            goals[i] = maxf(goals[i],demand)
            goals[j] = maxf(goals[j],demand)
    return goals

# Manual calibration is a separate, opt-in path. The actual same skinned
# hem drivers are moved; the expensive skirt triangle search is bypassed.
func set_manual_hem(enabled: bool) -> void:
    manual_hem_enabled = enabled
    hoodie_hem_clock = HOOD_HEM_PERIOD
    hoodie_hem_cached_goals.fill(0.0)

func set_manual_hem_mm(index: int, mm: float) -> void:
    if index < 0:
        for i in range(manual_hem_offsets.size()):
            manual_hem_offsets[i] = clampf(mm*.001,-.080,.080)
    elif index < manual_hem_offsets.size():
        manual_hem_offsets[index] = clampf(mm*.001,-.080,.080)

func manual_hem_profile() -> Dictionary:
    var sectors: Array[Dictionary] = []
    for i in range(hoodie_hem_drivers.size()):
        var p: Vector3 = hoodie_hem_drivers[i]["point"]
        var radius := Vector2(p.x,p.z).length()
        var correction := maxf(manual_hem_offsets[i],.025-radius)
        sectors.append({"sector":int(hoodie_hem_drivers[i]["sector"]),
            "angle_deg":rad_to_deg(atan2(p.z,p.x)),
            "rest_radius_mm":radius*1000.0,"rest_height_mm":p.y*1000.0,
            "requested_offset_mm":manual_hem_offsets[i]*1000.0,
            "target_radius_mm":(radius+correction)*1000.0,
            "applied_offset_mm":hoodie_hem_offsets[i]*1000.0})
    return {"schema":"storagegame.hem_calibration.v1","units":"mm",
        "manual_enabled":manual_hem_enabled,"build":str(ProjectSettings.get_setting("application/config/version")),
        "sectors":sectors}

func solve_hoodie_hem(delta: float, state: String) -> void:
    var started := Time.get_ticks_usec()
    hoodie_hem_last_usec = 0
    if hoodie_hem_drivers.size() != 28:
        return
    var hips: int = rig.target_keys["hips"]
    var rest_hips := skeleton.get_bone_global_rest(hips)
    var active := hoodie_enabled and skirt_enabled
    hoodie_hem_clock += delta
    var refresh := active and not manual_hem_enabled and (hoodie_hem_clock>=HOOD_HEM_PERIOD-.000001 or state!=hoodie_hem_previous_state)
    hoodie_hem_previous_state = state
    if refresh:
        hoodie_hem_clock = 0.0
        var to_rest := rest_hips*skeleton.get_bone_global_pose(hips).affine_inverse()
        var transforms: Dictionary = {}
        for bone in fitted_skirt_bones:
            var inverse_rest: Transform3D = fitted_skirt_bones[bone]
            transforms[bone] = to_rest*skeleton.get_bone_global_pose(bone)*inverse_rest
        var points := PackedVector3Array()
        for sample in fitted_skirt_samples:
            var position := Vector3.ZERO
            var ids: Array = sample["ids"]
            var weights: Array = sample["weights"]
            var rest: Vector3 = sample["point"]
            for i in range(ids.size()):
                var transform: Transform3D = transforms[ids[i]]
                position += (transform*rest)*float(weights[i])
            points.append(position/float(sample["total"])-rest_hips.origin)
        # A pleat's edge can intersect the hoodie even when neither
        # of its endpoints is inside the narrow waist-height band.
        # Sample the actual posed triangle edges and centers as well.
        var contacts := PackedVector3Array()
        var low := hoodie_hem_low-.008
        var high := hoodie_hem_high+.065
        for point in points:
            if point.y>=low and point.y<=high:
                contacts.append(point)
        for edge in fitted_skirt_edges:
            var p := points[edge.x]
            var q := points[edge.y]
            if minf(p.y,q.y)>high or maxf(p.y,q.y)<low:
                continue
            var steps := clampi(ceili(p.distance_to(q)/.008),1,16)
            for k in range(1,steps):
                var sample := p.lerp(q,float(k)/float(steps))
                if sample.y>=low and sample.y<=high:
                    contacts.append(sample)
        for triangle in fitted_skirt_triangles:
            var center := (points[triangle.x]+points[triangle.y]+points[triangle.z])/3.0
            if center.y>=low and center.y<=high:
                contacts.append(center)
        hoodie_hem_cached_goals = hoodie_hem_goals(contacts)
    if not active:
        hoodie_hem_cached_goals.fill(0.0)
        hoodie_hem_clock = HOOD_HEM_PERIOD
    var projected := PackedFloat32Array()
    if physics_backend == BACKEND_HUMANOIT and constraint_cloth != null and active and not manual_hem_enabled:
        projected = constraint_cloth.solve_hem(hoodie_hem_cached_goals,hoodie_hem_offsets,delta)
    var changed := false
    var inverse_hips_basis := rest_hips.basis.inverse()
    hoodie_hem_peak_offset = 0.0
    for i in range(hoodie_hem_drivers.size()):
        var entry: Dictionary = hoodie_hem_drivers[i]
        var bone: int = entry["bone"]
        var p: Vector3 = entry["point"]
        var radial := Vector3(p.x,0.0,p.z).normalized()
        # Immediate contact response and quick elastic return. With no
        # contact the fitted reference silhouette is the resting shape.
        var goal := hoodie_hem_cached_goals[i]
        var offset := maxf(goal,move_toward(hoodie_hem_offsets[i],goal,delta*.85))
        if not projected.is_empty():
            offset = projected[i]
        if manual_hem_enabled:
            goal = maxf(manual_hem_offsets[i],.025-Vector2(p.x,p.z).length())
            offset = move_toward(hoodie_hem_offsets[i],goal,delta*.60)
        if not active:
            offset = 0.0
        hoodie_hem_offsets[i] = offset
        hoodie_hem_peak_offset = maxf(hoodie_hem_peak_offset,absf(offset))
        var position := skeleton.get_bone_rest(bone).origin+inverse_hips_basis*(radial*offset)
        if not skeleton.get_bone_pose_position(bone).is_equal_approx(position):
            skeleton.set_bone_pose_position(bone,position)
            changed = true
    if changed:
        skeleton.force_update_all_bone_transforms()
    hoodie_hem_last_usec = Time.get_ticks_usec()-started

func fitted_skirt_grid() -> Dictionary:
    var result: Dictionary = {}
    var transforms: Dictionary = {}
    var to_visual := visual.global_transform.affine_inverse()*skeleton.global_transform
    for bone in fitted_skirt_bones:
        var inverse_rest: Transform3D = fitted_skirt_bones[bone]
        transforms[bone]=to_visual*skeleton.get_bone_global_pose(bone)*inverse_rest
    for sample in fitted_skirt_samples:
        var point := Vector3.ZERO
        var ids: Array = sample["ids"]
        var weights: Array = sample["weights"]
        var rest: Vector3 = sample["point"]
        for i in range(ids.size()):
            var transform: Transform3D = transforms[ids[i]]
            point += (transform*rest)*float(weights[i])
        point /= float(sample["total"])
        var key := Vector2i(floori(point.y/.025),floori(point.z/.025))
        if not result.has(key):
            result[key] = PackedVector3Array()
        var bucket: PackedVector3Array = result[key]
        bucket.append(point)
        result[key] = bucket
    return result

func fitted_sleeve_surface(side: String) -> PackedVector3Array:
    var result := PackedVector3Array()
    var transforms: Dictionary = {}
    var to_visual := visual.global_transform.affine_inverse()*skeleton.global_transform
    for bone in fitted_sleeve_bones:
        var inverse_rest: Transform3D = fitted_sleeve_bones[bone]
        transforms[bone] = to_visual*skeleton.get_bone_global_pose(bone)*inverse_rest
    for sample in fitted_sleeve_samples[side]:
        var position := Vector3.ZERO
        var ids: Array = sample["ids"]
        var weights: Array = sample["weights"]
        var point: Vector3 = sample["point"]
        for i in range(ids.size()):
            var transform: Transform3D = transforms[ids[i]]
            position += (transform*point)*float(weights[i])
        result.append(position/float(sample["total"]))
    return result

func sleeve_skirt_overlap(sleeve: PackedVector3Array,grid: Dictionary,side: float) -> float:
    var pelvis := at("hips")
    var overlap := 0.0
    for point in sleeve:
        if point.y>pelvis.y+.28:
            continue
        var key := Vector2i(floori(point.y/.025),floori(point.z/.025))
        for dy in range(-2,3):
            for dz in range(-2,3):
                var cell := key+Vector2i(dy,dz)
                if not grid.has(cell):
                    continue
                var samples: PackedVector3Array = grid[cell]
                for cloth in samples:
                    if (cloth.x-pelvis.x)*side<=0.0:
                        continue
                    var distance_y := absf(cloth.y-point.y)
                    var distance_z := absf(cloth.z-point.z)
                    # Continuous contact influence, independent of cell
                    # boundaries. Grid cells only accelerate lookup.
                    var proximity := (1.0-smoothstep(.020,.050,distance_y))*(1.0-smoothstep(.020,.050,distance_z))
                    overlap=maxf(overlap,maxf(0.0,(cloth.x-point.x)*side+.009)*proximity)
    return overlap

func hoodie_surface() -> PackedVector3Array:
    var result := PackedVector3Array()
    var transforms: Dictionary = {}
    var to_visual := visual.global_transform.affine_inverse() * skeleton.global_transform
    var samples := layered_contact_samples if skirt_enabled else hoodie_samples
    var sample_bones := layered_contact_bones if skirt_enabled else hoodie_sample_bones
    for bone in sample_bones:
        var inv: Transform3D = sample_bones[bone]
        transforms[bone] = to_visual * skeleton.get_bone_global_pose(bone) * inv
    for sample in samples:
        var p: Vector3 = sample["point"]
        var ids: Array = sample["ids"]
        var weights: Array = sample["weights"]
        var pos := Vector3.ZERO
        for i in range(ids.size()):
            var transform: Transform3D = transforms[ids[i]]
            pos += (transform*p)*float(weights[i])
        result.append(pos/float(sample["total"]))
    return result

# The free-arm base animation is unchanged. Trousers must not remove
# the relaxed outward clearance that was present with the original skirt.
func solve_trouser_arms(delta: float, gait: RefCounted, holding: bool, held_side: String) -> void:
    if skirt_enabled:
        return
    for side in ["left","right"]:
        if holding and (held_side == side or held_side == "both"):
            trouser_arm_offset[side] = 0.0
            continue
        var sign_side: float = gait.arm_sides[side]
        var upper: int = rig.target_keys[side+"UpperArm"]
        var lower: int = rig.target_keys[side+"LowerArm"]
        var axis: Vector3 = rig.target_basis * (skeleton.get_bone_global_pose(lower).origin-skeleton.get_bone_global_pose(upper).origin)
        var angle := atan2(axis.x*sign_side,maxf(0.001,-axis.y))
        var floor_angle := deg_to_rad(19.0 if gait.arm_state == "idle" else 15.0)
        var desired := clampf(floor_angle-angle,0.0,deg_to_rad(8.0))
        var offset := lerpf(float(trouser_arm_offset[side]),desired,1.0-exp(-delta*12.0))
        trouser_arm_offset[side] = offset
        gait.abduct_chain(side,sign_side,offset)

func solve_hoodie_arms(delta: float, gait: RefCounted, holding: bool, held_side: String) -> void:
    if not hoodie_enabled or hoodie_samples.is_empty():
        return
    if skirt_enabled:
        solve_fitted_arms(delta,gait,holding,held_side)
        return
    var surface := hoodie_surface()
    for side in ["left","right"]:
        if holding and (held_side == side or held_side == "both"):
            hoodie_arm_offset[side] = 0.0
            continue
        var sign_side: float = gait.arm_sides[side]
        var points: Array[Vector3] = gait.hand_points(side)
        var elbow := at(side+"LowerArm")
        var wrist := at(side+"Hand")
        points.append(elbow)
        points.append(elbow.lerp(wrist,0.5))
        var overlap := surface_overlap(points,surface,sign_side)
        var budget := maxf(0.0,deg_to_rad(12.0)-float(arm_residual[side])-float(trouser_arm_offset[side]))
        var desired := clampf(overlap/0.42,0.0,minf(budget,deg_to_rad(8.0)))
        var offset := minf(budget,lerpf(float(hoodie_arm_offset[side]),desired,1.0-exp(-delta*12.0)))
        hoodie_arm_offset[side] = offset
        gait.abduct_chain(side,sign_side,offset)

func turn_fitted_elbow(side: String, sign_side: float, correction: float, gait: RefCounted) -> void:
    if correction <= 0.00001:
        return
    var lower: int = rig.target_keys[side+"LowerArm"]
    var common: Basis = rig.target_basis
    var pose := skeleton.get_bone_global_pose(lower).basis.orthonormalized()
    var turn := common.inverse()*Basis(Vector3.BACK,sign_side*correction)*common
    gait.set_global_rotation(lower,turn*pose,1.0)

func solve_fitted_arms(delta: float, gait: RefCounted, holding: bool, held_side: String) -> void:
    var held := held_side if holding else ""
    fitted_contact_clock += delta
    var state: String = gait.arm_state
    var refresh := fitted_contact_clock >= FITTED_CONTACT_PERIOD or held != fitted_previous_held or state != fitted_previous_state
    fitted_previous_held = held
    fitted_previous_state = state
    var surface := PackedVector3Array()
    var skirt_grid: Dictionary = {}
    if refresh:
        fitted_contact_clock = fmod(fitted_contact_clock,FITTED_CONTACT_PERIOD)
        surface = hoodie_surface()
        skirt_grid = fitted_skirt_grid()
    for side in ["left","right"]:
        if holding and (held_side == side or held_side == "both"):
            hoodie_arm_offset[side] = 0.0
            fitted_shoulder_goal[side] = 0.0
            fitted_elbow_goal[side] = 0.0
            fitted_elbow_offset[side] = 0.0
            continue
        var sign_side: float = gait.arm_sides[side]
        # One solver owns the entire correction for this outfit.
        # The skirt solver still deforms the cloth but does not move
        # the shoulder independently or change our budget mid-frame.
        var budget := deg_to_rad(12.0)
        if refresh:
            var upper: int = rig.target_keys[side+"UpperArm"]
            var lower: int = rig.target_keys[side+"LowerArm"]
            var hand: int = rig.target_keys[side+"Hand"]
            var upper_pose := skeleton.get_bone_pose_rotation(upper)
            var lower_pose := skeleton.get_bone_pose_rotation(lower)
            var hand_pose := skeleton.get_bone_pose_rotation(hand)
            var points: Array[Vector3] = gait.hand_points(side)
            var elbow := at(side+"LowerArm")
            points.append(elbow)
            points.append(elbow.lerp(at(side+"Hand"),0.5))
            var axis: Vector3 = rig.target_basis*(skeleton.get_bone_global_pose(lower).origin-skeleton.get_bone_global_pose(upper).origin)
            var angle := atan2(axis.x*sign_side,maxf(.001,-axis.y))
            var floor_angle := deg_to_rad(19.0 if gait.arm_state=="idle" else 15.0)
            var shoulder := clampf(maxf(surface_overlap(points,surface,sign_side)/.42,floor_angle-angle),0.0,budget)
            gait.abduct_chain(side,sign_side,shoulder)
            var overlap := sleeve_skirt_overlap(fitted_sleeve_surface(side),skirt_grid,sign_side)
            var extra := minf(budget-shoulder,maxf(0.0,overlap/.40))
            gait.abduct_chain(side,sign_side,extra)
            fitted_shoulder_goal[side] = shoulder+extra
            var elbow_total := 0.0
            for iteration in range(4):
                var fingers: Array[Vector3] = gait.hand_points(side)
                var residual := maxf(layered_hand_overlap(fingers,surface,sign_side),sleeve_skirt_overlap(fitted_sleeve_surface(side),skirt_grid,sign_side))
                if residual <= .001:
                    break
                var correction := clampf(residual/.25,0.0,minf(deg_to_rad(6.0),deg_to_rad(24.0)-elbow_total))
                elbow_total += correction
                turn_fitted_elbow(side,sign_side,correction,gait)
            fitted_elbow_goal[side] = elbow_total
            # Temporary contact search never becomes the rendered pose.
            skeleton.set_bone_pose_rotation(upper,upper_pose)
            skeleton.set_bone_pose_rotation(lower,lower_pose)
            skeleton.set_bone_pose_rotation(hand,hand_pose)
            skeleton.force_update_all_bone_transforms()
        # Continuous bounded motion even when the sampled contact switches.
        # No hard per-frame residual jump and no correction feedback loop.
        var previous_shoulder: float = hoodie_arm_offset[side]
        var previous_elbow: float = fitted_elbow_offset[side]
        var shoulder_goal: float = fitted_shoulder_goal[side]
        var elbow_goal: float = fitted_elbow_goal[side]
        # A sub-millimetre contact fluctuation must not cause the arm
        # to repeatedly reverse direction around its settled target.
        if absf(shoulder_goal-previous_shoulder)<deg_to_rad(.15):
            shoulder_goal = previous_shoulder
        if absf(elbow_goal-previous_elbow)<deg_to_rad(.15):
            elbow_goal = previous_elbow
        var shoulder_filtered := lerpf(previous_shoulder,shoulder_goal,1.0-exp(-delta*(18.0 if shoulder_goal>previous_shoulder else 7.0)))
        var elbow_filtered := lerpf(previous_elbow,elbow_goal,1.0-exp(-delta*(18.0 if elbow_goal>previous_elbow else 7.0)))
        var shoulder_offset := minf(budget,move_toward(previous_shoulder,shoulder_filtered,delta*deg_to_rad(120.0)))
        var elbow_offset := move_toward(previous_elbow,elbow_filtered,delta*deg_to_rad(180.0))
        hoodie_arm_offset[side] = shoulder_offset
        fitted_elbow_offset[side] = elbow_offset
        gait.abduct_chain(side,sign_side,shoulder_offset)
        turn_fitted_elbow(side,sign_side,elbow_offset,gait)

func layered_hand_overlap(points: Array[Vector3], surface: PackedVector3Array, side: float) -> float:
    var pelvis := at("hips")
    var overlap := 0.0
    for hand in points:
        for cloth in surface:
            if (cloth.x-pelvis.x)*side <= 0.0:
                continue
            var dy := absf(cloth.y-hand.y)
            var dz := absf(cloth.z-hand.z)
            var proximity := (1.0-smoothstep(.020,.045,dy))*(1.0-smoothstep(.020,.045,dz))
            overlap = maxf(overlap,maxf(0.0,(cloth.x-hand.x)*side+.018)*proximity)
    return overlap

# The hood is behind the neck, not a spherical obstruction that pushes
# every strand sideways. Use a short, directional upper-back contact;
# only rear strands near the fabric are moved, and by at most 15 mm.
func hood_hair_goal(point: Vector3) -> Vector3:
    if not hoodie_enabled or hoodie_back_radius <= 0.0:
        return point
    var chest := at("chest")
    var neck := at("neck")
    var t := clampf((point.y-chest.y)/maxf(0.001,neck.y-chest.y),0.0,1.0)
    var center := chest.lerp(neck,t)
    var local := point-center
    if local.z >= -0.035 or absf(local.x)>=0.115 or point.y<chest.y-0.025 or point.y>neck.y+0.025:
        return point
    var lateral := 1.0-smoothstep(0.065,0.115,absf(local.x))
    var vertical := smoothstep(chest.y-0.025,chest.y+0.035,point.y)*(1.0-smoothstep(neck.y-0.015,neck.y+0.025,point.y))
    var back := hoodie_back_radius+0.020
    var correction := clampf(back+local.z,0.0,0.015)*lateral*vertical
    return point-Vector3(0,0,correction)

func skirt_surface() -> PackedVector3Array:
    var result := PackedVector3Array()
    var transforms: Dictionary = {}
    var to_visual := visual.global_transform.affine_inverse() * skeleton.global_transform
    for bone in skirt_sample_bones:
        var inverse_rest: Transform3D = skirt_sample_bones[bone]
        transforms[bone] = to_visual * skeleton.get_bone_global_pose(bone) * inverse_rest
    for sample in skirt_samples:
        var p: Vector3 = sample["point"]
        var ids: Array = sample["ids"]
        var weights: Array = sample["weights"]
        var pos := Vector3.ZERO
        for i in range(ids.size()):
            var transform: Transform3D = transforms[ids[i]]
            pos += (transform * p) * float(weights[i])
        result.append(pos / float(sample["total"]))
    return result

# Only compare against the local fabric patch next to each finger.
# A whole-skirt bounding box would falsely report contact at the waist
# and force the arms into an A-pose again.
func surface_overlap(points: Array[Vector3], surface: PackedVector3Array, sign_side: float) -> float:
    var pelvis := at("hips")
    var overlap := 0.0
    for hand in points:
        if (hand.x - pelvis.x) * sign_side < 0.015:
            continue
        for cloth in surface:
            if (cloth.x - pelvis.x) * sign_side <= 0.015:
                continue
            var dy := absf(cloth.y - hand.y)
            var dz := absf(cloth.z - hand.z)
            if dy >= 0.040 or dz >= 0.040:
                continue
            var proximity := (1.0 - smoothstep(0.015, 0.040, dy)) * (1.0 - smoothstep(0.015, 0.040, dz))
            overlap = maxf(overlap, maxf(0.0, (cloth.x - hand.x) * sign_side + HAND_MARGIN) * proximity)
    return overlap

func reset_skirt_positions() -> void:
    for bone in skirt_rest_positions:
        skeleton.set_bone_pose_position(bone, skirt_rest_positions[bone])
    skeleton.force_update_all_bone_transforms()

# Apply a bounded displacement to the garment's existing bones. Root
# offsets are tapered near the waist; children inherit their parent's
# displacement rather than accumulating compression down the chain.
func deform_skirt(gait: RefCounted) -> void:
    var hips := int(rig.target_keys["hips"])
    var pelvis := bone_at(hips)
    var rest_pelvis := common_rest(hips)
    var applied: Dictionary = {}
    var to_local := (visual.global_transform.affine_inverse() * skeleton.global_transform).basis.inverse()
    for bone in groups["SKIRT"]:
        var p := common_rest(bone) - rest_pelvis
        var side := "left" if p.x * float(gait.arm_sides["left"]) > 0.0 else "right"
        var direction: float = gait.arm_sides[side]
        var lateral_weight := smoothstep(0.025, 0.12, absf(p.x))
        var waist_weight := smoothstep(0.025, 0.22, -p.y)
        var requested := float(skirt_compression[side]) * lateral_weight * waist_weight
        var current := bone_at(bone)
        # Keep cloth outside the nearby thigh. The arm must yield if
        # there is no remaining space between garment and leg.
        var upper := at(side + "UpperLeg")
        var lower := at(side + "LowerLeg")
        var axis := lower - upper
        var t := clampf((current - upper).dot(axis) / maxf(axis.length_squared(), 0.00001), 0.0, 1.0)
        var center := upper + axis * t
        var depth := absf(current.z - center.z)
        if depth < 0.085:
            var leg_side := sqrt(maxf(0.0, 0.085 * 0.085 - depth * depth))
            requested = minf(requested, maxf(0.0, (current.x - center.x) * direction - leg_side))
        var absolute := Vector3(-direction * requested, 0.0, 0.0)
        var parent := skeleton.get_bone_parent(bone)
        var inherited: Vector3 = applied.get(parent, Vector3.ZERO)
        var local_delta: Vector3 = to_local * (absolute - inherited)
        if parent >= 0:
            local_delta = skeleton.get_bone_global_pose(parent).basis.inverse() * local_delta
        var rest: Vector3 = skirt_rest_positions[bone]
        skeleton.set_bone_pose_position(bone, rest + local_delta)
        skeleton.force_update_all_bone_transforms()
        applied[bone] = absolute

func solve_hand_skirt(delta: float, gait: RefCounted, holding: bool, held_side: String = "right") -> void:
    if not skirt_enabled or skirt_samples.is_empty():
        last_contact_overlap = 0.0
        last_contact_compression = 0.0
        return
    reset_skirt_positions()
    var surface := skirt_surface()
    last_contact_compression = 0.0
    last_contact_overlap = 0.0
    for side in ["left", "right"]:
        var sign_side: float = gait.arm_sides[side]
        var demand := 0.0
        if not (holding and (held_side == side or held_side == "both")):
            demand = surface_overlap(gait.hand_points(side), surface, sign_side)
        var old: float = skirt_compression[side]
        # Fast contact, slower elastic return. The cloth yields before
        # considering an arm adjustment.
        skirt_compression[side] = minf(MAX_COMPRESSION, maxf(demand, move_toward(old, demand, delta * 0.20)))
        last_contact_compression = maxf(last_contact_compression, float(skirt_compression[side]))
    deform_skirt(gait)
    if hoodie_enabled:
        # Fitted hoodie owns arm correction. Retain skirt deformation
        # and measure residual contact without applying a second pose.
        for side in ["left","right"]:
            arm_residual[side] = 0.0
        return
    surface = skirt_surface()
    for side in ["left", "right"]:
        if holding and (held_side == side or held_side == "both"):
            arm_residual[side] = 0.0
            continue
        var sign_side: float = gait.arm_sides[side]
        var overlap := surface_overlap(gait.hand_points(side), surface, sign_side)
        var previous: float = arm_residual[side]
        # Continuous low-pass contact. Do not solve multiple shoulder
        # candidates in one tick or spread an arm into an A-pose.
        var desired := clampf(overlap / 0.48, 0.0, deg_to_rad(10.0))
        var offset := lerpf(previous, desired, 1.0 - exp(-delta * 12.0))
        gait.abduct_chain(side, sign_side, offset)
        arm_residual[side] = offset
        last_contact_overlap = maxf(last_contact_overlap, surface_overlap(gait.hand_points(side), surface, sign_side))

# Cache real upper-leg skin samples once. The two cloth rows use
# their convex cross-section envelope, not upward capsule repulsion.
func cache_cloth_drivers(avatar: Node3D) -> void:
    for bone in range(skeleton.get_bone_count()):
        var bone_name := str(skeleton.get_bone_name(bone))
        if not bone_name.begins_with("CLOTH_RING_"):
            continue
        var fields := bone_name.split("_")
        var row := int(fields[2])
        var sector := int(fields[3])
        cloth_rows[row].append({"bone":bone,"sector":sector,"point":skeleton.get_bone_global_rest(bone).origin})
    if cloth_rows[0].size() != CLOTH_SECTORS or cloth_rows[1].size() != CLOTH_SECTORS or cloth_rows[2].size() != CLOTH_SECTORS:
        push_error("Missing layered skirt cloth drivers")
        return
    for row in cloth_rows:
        row.sort_custom(func(a,b): return int(a["sector"]) < int(b["sector"]))
    var top: Vector3 = cloth_rows[0][0]["point"]
    var bottom: Vector3 = cloth_rows[2][0]["point"]
    var occupied: Dictionary = {}
    for node in avatar.find_children("*","MeshInstance3D",true,false):
        var mesh_node := node as MeshInstance3D
        if not str(mesh_node.name).to_lower().begins_with("originalskin") or mesh_node.skin == null or mesh_node.mesh == null:
            continue
        var skin := mesh_node.skin
        var binds: Dictionary = {}
        for i in range(skin.get_bind_count()):
            var name := str(skin.get_bind_name(i))
            var bone := skeleton.find_bone(name) if not name.is_empty() else skin.get_bind_bone(i)
            if bone >= 0:
                binds[i] = bone
        for surface in range(mesh_node.mesh.get_surface_count()):
            var arrays := mesh_node.mesh.surface_get_arrays(surface)
            var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
            var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
            var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
            if vertices.is_empty() or bones.is_empty() or indices.is_empty():
                continue
            var stride := int(bones.size()/vertices.size())
            for i in indices:
                var point := skeleton.to_local(mesh_node.to_global(vertices[i]))
                # Include the entire thigh and knee. During a long
                # stride vertices well below the rest hem enter the
                # skirt's horizontal section.
                if point.y < bottom.y-.32 or point.y > top.y+.10 or absf(point.x-skeleton.get_bone_global_rest(int(rig.target_keys["hips"])).origin.x) > .31:
                    continue
                var cell := Vector3i(roundi(point.x/.008),roundi(point.y/.008),roundi(point.z/.008))
                if occupied.has(cell):
                    continue
                var ids: Array[int] = []
                var amounts: Array[float] = []
                for j in range(stride):
                    var bind := bones[i*stride+j]
                    var weight := weights[i*stride+j]
                    if weight <= .0001 or not binds.has(bind):
                        continue
                    var bone: int = binds[bind]
                    ids.append(bone)
                    amounts.append(weight)
                    cloth_skin_bones[bone] = skeleton.get_bone_global_rest(bone).affine_inverse()
                if ids.is_empty():
                    continue
                occupied[cell] = true
                cloth_skin_samples.append({"point":point,"ids":ids,"weights":amounts})
    print("LAYERED_CLOTH_CACHE drivers=",cloth_rows[0].size()+cloth_rows[1].size()+cloth_rows[2].size()," samples=",cloth_skin_samples.size())

func solve_layered_cloth() -> void:
    if cloth_skin_samples.is_empty() or cloth_rows[0].size() != CLOTH_SECTORS or cloth_rows[1].size() != CLOTH_SECTORS or cloth_rows[2].size() != CLOTH_SECTORS:
        return
    var hips: int = rig.target_keys["hips"]
    var rest_hips := skeleton.get_bone_global_rest(hips)
    var live_hips := skeleton.get_bone_global_pose(hips)
    var to_rest := rest_hips * live_hips.affine_inverse()
    var transforms: Dictionary = {}
    for bone in cloth_skin_bones:
        var inverse_rest: Transform3D = cloth_skin_bones[bone]
        transforms[bone] = to_rest * skeleton.get_bone_global_pose(bone) * inverse_rest
    var points := PackedVector3Array()
    for sample in cloth_skin_samples:
        var position := Vector3.ZERO
        var ids: Array = sample["ids"]
        var weights: Array = sample["weights"]
        var rest_point: Vector3 = sample["point"]
        for i in range(ids.size()):
            var transform: Transform3D = transforms[ids[i]]
            position += (transform * rest_point)*float(weights[i])
        points.append(position-rest_hips.origin)
    cloth_max_segment_strain = 1.0
    cloth_max_lift = 0.0
    var previous_points := PackedVector3Array()
    for row_index in range(cloth_rows.size()):
        var row: Array = cloth_rows[row_index]
        var next_points := PackedVector3Array()
        var directions: Array[Vector2] = []
        var supports := PackedFloat32Array()
        var row_point: Vector3 = row[0]["point"]
        var height := row_point.y-rest_hips.origin.y
        for entry in row:
            var p: Vector3 = entry["point"]
            directions.append(Vector2(p.x-rest_hips.origin.x,p.z-rest_hips.origin.z).normalized())
            supports.append(-INF)
        # Compensate for the inset waistband without widening the
        # whole garment. The open shell has no interior chords.
        var clearance := .032 if row_index==0 else (.027 if row_index==1 else .025)
        for point in points:
            # A row protects its adjacent interpolated fabric too.
            # Use a conservative vertical band so the space between
            # sparse skin vertices does not let a thigh escape.
            if absf(point.y-height) > .072:
                continue
            var horizontal := Vector2(point.x,point.z)
            for sector in range(CLOTH_SECTORS):
                supports[sector] = maxf(supports[sector],horizontal.dot(directions[sector])+clearance)
        for sector in range(CLOTH_SECTORS):
            var entry: Dictionary = row[sector]
            var bone: int = entry["bone"]
            var p: Vector3 = entry["point"]
            var direction := directions[sector]
            var base_radius := Vector2(p.x-rest_hips.origin.x,p.z-rest_hips.origin.z).length()
            var desired := INF
            for j in range(CLOTH_SECTORS):
                var dot := direction.dot(directions[j])
                if dot > .10 and is_finite(supports[j]):
                    desired = minf(desired,supports[j]/dot)
            # Never shrink the hoodie rim. It only yields outward when
            # the measured thigh/pelvis envelope actually requires it.
            var offset := clampf(desired-base_radius,0.0 if row_index==0 else -.015,.24) if is_finite(desired) else 0.0
            var target := p+Vector3(direction.x*offset,0.0,direction.y*offset)
            if row_index > 0:
                # Hinge the lower fabric around the previous row instead
                # of stretching it. Preserve the original material length
                # along this strip, allowing local lifting when a thigh
                # pushes it outward. The joined top row stays untouched.
                var prior: Vector3 = cloth_rows[row_index-1][sector]["point"]
                var anchor := previous_points[sector]
                var length := p.distance_to(prior)
                var delta_xz := Vector2(target.x-anchor.x,target.z-anchor.z)
                var horizontal := delta_xz.length()
                var limit := length*.96
                if horizontal > limit:
                    delta_xz *= limit/horizontal
                    horizontal = limit
                target.x = anchor.x+delta_xz.x
                target.z = anchor.z+delta_xz.y
                target.y = anchor.y-sqrt(maxf(0.0,length*length-horizontal*horizontal))
                cloth_max_segment_strain = maxf(cloth_max_segment_strain,target.distance_to(anchor)/maxf(length,.0001))
                cloth_max_lift = maxf(cloth_max_lift,target.y-p.y)
            next_points.append(target)
            var displacement := target-p
            skeleton.set_bone_pose_position(bone,skeleton.get_bone_rest(bone).origin+rest_hips.basis.inverse()*displacement)
        previous_points = next_points
    skeleton.force_update_all_bone_transforms()

func common_rest(bone: int) -> Vector3:
    return rig.target_basis * skeleton.get_bone_global_rest(bone).origin * float(rig.target_scale)

func at(key: String) -> Vector3:
    var bone: int = rig.target_keys[key]
    return visual.to_local(skeleton.to_global(skeleton.get_bone_global_pose(bone).origin))

func bone_at(bone: int) -> Vector3:
    return visual.to_local(skeleton.to_global(skeleton.get_bone_global_pose(bone).origin))

func outside_capsule(point: Vector3, a: Vector3, b: Vector3, radius: float, preferred: Vector3) -> Vector3:
    var axis := b - a
    var t := clampf((point - a).dot(axis) / maxf(axis.length_squared(), 0.000001), 0.0, 1.0)
    var center := a + axis * t
    var difference := point - center
    if difference.length() >= radius:
        return point
    var outward := difference.normalized()
    if difference.length_squared() < 0.000001:
        outward = preferred.normalized()
    return center + outward * radius

func colliders(kind: String) -> Array:
    var result: Array = []
    var pelvis := at("hips")
    var neck := at("neck") if rig.target_keys.has("neck") else at("head")
    var shoulders := at("leftUpperArm").distance_to(at("rightUpperArm"))
    if kind == "HAIR":
        var chest := at("chest") if rig.target_keys.has("chest") else pelvis.lerp(neck, 0.70)
        # Two slender overlapping torso capsules and a neck capsule.
        # The source hair is already styled; collision only corrects
        # strands that actually enter these body volumes.
        result.append([pelvis, chest, clampf(shoulders * 0.38, 0.10, 0.15)])
        result.append([chest, neck, clampf(shoulders * 0.38, 0.10, 0.15)])
        result.append([neck, at("head"), 0.078])
        for side in ["left", "right"]:
            result.append([at(side + "UpperArm"), at(side + "LowerArm"), 0.065])
    else:
        for side in ["left", "right"]:
            result.append([at(side + "UpperLeg"), at(side + "LowerLeg"), 0.082])
            var wrist := at(side + "Hand")
            var forearm := (wrist - at(side + "LowerArm")).normalized()
            result.append([wrist, wrist + forearm * 0.085, 0.048])
    return result

func tick(delta: float, gait: RefCounted = null, holding: bool = false, held_side: String = "right") -> void:
    if skeleton == null:
        return
    reset_skirt_positions()
    # Restore the authored pose gradually. Contact corrections are
    # applied after that, so a strand does not wait to exit the body.
    for i in last_pose:
        var rest := skeleton.get_bone_rest(i).basis.get_rotation_quaternion()
        var previous: Quaternion = last_pose[i]
        skeleton.set_bone_pose_rotation(i, previous.slerp(rest, 1.0 - exp(-delta * 12.0)))
    skeleton.force_update_all_bone_transforms()
    # Keep the original five torso/arm proxies and endpoint behavior.
    # Process skirt first so the sleeves follow the final arm pose.
    for kind in ["SKIRT", "HAIR"]:
        if kind == "SKIRT" and not skirt_enabled:
            continue
        if kind == "HAIR" and gait != null:
            # Both skirt combinations use the exact authored mesh and
            # its original leg and hand collision solver.
            # The original hand/shoulder collision response is independent of
            # cloth deformation and must remain active in both backends.
            solve_hand_skirt(delta, gait, holding, held_side)
            if physics_backend == BACKEND_HUMANOIT and constraint_cloth != null:
                # Replace the legacy garment displacement with the constraint
                # solution after the arm clearance has been resolved.
                constraint_cloth.solve_skirt(delta,gait,holding,held_side)
            solve_hoodie_hem(delta,str(gait.arm_state))
            solve_trouser_arms(delta, gait, holding, held_side)
            solve_hoodie_arms(delta, gait, holding, held_side)
        var volumes := colliders(str(kind))
        var sleeves := sleeve_colliders() if kind == "HAIR" else []
        # Hand/cloth contact is handled by the skinned-surface solver
        # after the leg collision pass. Do not repel fabric from hands
        # in both directions at the same time.
        if kind == "SKIRT" and gait != null and not skirt_samples.is_empty():
            volumes = [volumes[0], volumes[2]]
        var members: Array = groups[kind]
        for parent in members:
            var children := skeleton.get_bone_children(parent)
            for child in children:
                if not members.has(child):
                    continue
                var start := bone_at(parent)
                var end := bone_at(child)
                var goal := end
                var preferred := Vector3(0, 0, -1) if kind == "HAIR" else (end - at("hips")).normalized()
                for volume in volumes:
                    goal = outside_capsule(goal, volume[0], volume[1], float(volume[2]), preferred)
                if kind == "HAIR":
                    goal = sleeve_link_goal(start, goal, sleeves)
                    goal = hood_hair_goal(goal)
                if goal.distance_squared_to(end) < 0.000001:
                    continue
                # Fixed segment lengths, bounded rotations, no bone scaling.
                var old_axis := end - start
                var new_axis := goal - start
                if old_axis.length_squared() < 0.000001 or new_axis.length_squared() < 0.000001:
                    continue
                var turn := old_axis.angle_to(new_axis)
                var blend := minf(1.0, deg_to_rad(24.0) / maxf(turn, 0.0001))
                var desired := skeleton.to_local(visual.to_global(goal)) - skeleton.get_bone_global_pose(parent).origin
                rig.aim_arm_bone(parent, child, desired, blend)
                break
    for i in last_pose:
        last_pose[i] = skeleton.get_bone_pose_rotation(i)
