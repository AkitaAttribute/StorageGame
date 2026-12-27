extends RefCounted
## Experimental runtime constraint cloth, adapted to StorageGame's skinned bone
## drivers. Inspired by Humanoit's public cloth-sheet.js (MIT), not NeDO/CUDA.
## https://github.com/azakhary/humanoit/blob/main/src/clothing/cloth-sheet.js
## Humanoit's Companion optimizer is NOT embedded in the Godot export.
const SKIRT_LIMIT := 0.065
const HEM_LIMIT := 0.075
var owner_ref: WeakRef
var skirt_offset: Dictionary = {}
var skirt_previous: Dictionary = {}
var skirt_links: Array[Vector2i] = []
var hem_velocity := PackedFloat32Array()

func setup(owner: RefCounted) -> void:
    owner_ref = weakref(owner)
    var bones: Array = owner.groups["SKIRT"]
    for bone in bones:
        skirt_offset[bone] = 0.0
        skirt_previous[bone] = 0.0
    # Connect neighboring garment drivers using their actual rest geometry.
    # Keep the mesh's existing skin weights and avoid creating a second shell.
    for i in range(bones.size()):
        var point: Vector3 = owner.common_rest(bones[i])
        var neighbors: Array = []
        for j in range(bones.size()):
            if i == j:
                continue
            var distance := point.distance_to(owner.common_rest(bones[j]))
            if distance > 0.001 and distance < 0.16:
                neighbors.append({"j":j,"distance":distance})
        neighbors.sort_custom(func(a,b): return a["distance"] < b["distance"])
        for n in range(mini(2,neighbors.size())):
            var j: int = neighbors[n]["j"]
            var a: int = mini(i,j)
            var b: int = maxi(i,j)
            var edge := Vector2i(a,b)
            if not skirt_links.has(edge):
                skirt_links.append(edge)
    hem_velocity.resize(owner.hoodie_hem_drivers.size())

func reset() -> void:
    for bone in skirt_offset:
        skirt_offset[bone] = 0.0
        skirt_previous[bone] = 0.0
    hem_velocity.fill(0.0)

func solve_skirt(delta: float, gait: RefCounted, holding: bool, held_side: String) -> void:
    var collision: RefCounted = owner_ref.get_ref()
    if collision == null:
        return
    if not collision.skirt_enabled or collision.groups["SKIRT"].is_empty():
        collision.last_contact_overlap = 0.0
        collision.last_contact_compression = 0.0
        reset()
        return
    collision.reset_skirt_positions()
    var surface: PackedVector3Array = collision.skirt_surface()
    var contacts: Dictionary = {}
    var strongest := 0.0
    for side in ["left","right"]:
        var demand := 0.0
        if not holding or (held_side != side and held_side != "both"):
            demand = collision.surface_overlap(gait.hand_points(side),surface,float(gait.arm_sides[side]))
        contacts[side] = clampf(demand,0.0,SKIRT_LIMIT)
        strongest = maxf(strongest,contacts[side])
    collision.last_contact_compression = strongest
    collision.last_contact_overlap = 0.0
    var bones: Array = collision.groups["SKIRT"]
    var rest_hips: Vector3 = collision.common_rest(int(collision.rig.target_keys["hips"]))
    var step := clampf(delta,0.0,1.0/30.0)
    var proposed: Dictionary = {}
    # Verlet-like damped integration toward the collision-constrained rest
    # position; do not accumulate bone displacement across animation frames.
    for bone in bones:
        var point: Vector3 = collision.common_rest(bone)-rest_hips
        var side := "left" if point.x*float(gait.arm_sides["left"])>0.0 else "right"
        var weight := smoothstep(0.025,0.12,absf(point.x))*smoothstep(0.025,0.22,-point.y)
        var goal := float(contacts[side])*weight
        var old: float = skirt_offset[bone]
        var prior: float = skirt_previous[bone]
        var inertia := (old-prior)*exp(-step*15.0)
        var next := clampf(old+inertia+(goal-old)*minf(1.0,step*step*520.0),0.0,SKIRT_LIMIT)
        proposed[bone] = next
    # Structural edge constraints spread a local hand impact to nearby
    # garment drivers while preventing abrupt per-bone shearing.
    for iteration in range(4):
        for edge in skirt_links:
            var a: int = bones[edge.x]
            var b: int = bones[edge.y]
            var av: float = proposed[a]
            var bv: float = proposed[b]
            var excess := absf(av-bv)-0.018
            if excess <= 0.0:
                continue
            var shift := signf(av-bv)*excess*0.24
            proposed[a] = clampf(av-shift,0.0,SKIRT_LIMIT)
            proposed[b] = clampf(bv+shift,0.0,SKIRT_LIMIT)
    var skel: Skeleton3D = collision.skeleton
    var rest: Transform3D = skel.get_bone_global_rest(int(collision.rig.target_keys["hips"]))
    for bone in bones:
        var point: Vector3 = collision.common_rest(bone)-rest_hips
        var side := "left" if point.x*float(gait.arm_sides["left"])>0.0 else "right"
        var sign_side: float = gait.arm_sides[side]
        var compression: float = proposed[bone]
        # Keep the original thigh clearance guard: compress only available
        # room, rather than driving a garment into the character's leg.
        var current: Vector3 = collision.bone_at(bone)
        var upper: Vector3 = collision.at(side+"UpperLeg")
        var lower: Vector3 = collision.at(side+"LowerLeg")
        var axis := lower-upper
        var t := clampf((current-upper).dot(axis)/maxf(axis.length_squared(),0.00001),0.0,1.0)
        var center := upper+axis*t
        var depth := absf(current.z-center.z)
        if depth < 0.085:
            var outside := sqrt(maxf(0.0,0.085*0.085-depth*depth))
            compression = minf(compression,maxf(0.0,(current.x-center.x)*sign_side-outside))
        var displacement := Vector3(-sign_side*compression,0.0,0.0)
        skirt_previous[bone] = skirt_offset[bone]
        skirt_offset[bone] = compression
        # Use the same local transform as the authored skinning correction.
        var to_local: Basis = (collision.visual.global_transform.affine_inverse()*skel.global_transform).basis.inverse()
        var parent: int = skel.get_bone_parent(bone)
        var local_delta: Vector3 = to_local*displacement
        if parent >= 0:
            local_delta = skel.get_bone_global_pose(parent).basis.inverse()*local_delta
        skel.set_bone_pose_position(bone,collision.skirt_rest_positions[bone]+local_delta)
    skel.force_update_all_bone_transforms()

func solve_hem(goals: PackedFloat32Array, current: PackedFloat32Array, delta: float) -> PackedFloat32Array:
    var output := PackedFloat32Array()
    output.resize(goals.size())
    if hem_velocity.size() != goals.size():
        hem_velocity.resize(goals.size())
        hem_velocity.fill(0.0)
    var step := clampf(delta,0.0,1.0/30.0)
    for i in range(goals.size()):
        var goal := clampf(goals[i],0.0,HEM_LIMIT)
        var prev := current[i]
        var immediate := maxf(goal,prev)
        var acceleration := (goal-prev)*460.0
        var velocity := (hem_velocity[i]+acceleration*step)*exp(-step*18.0)
        hem_velocity[i] = velocity
        output[i] = clampf(maxf(immediate if goal>prev else 0.0,prev+velocity*step),0.0,HEM_LIMIT)
    # A stitched closed ring must not develop isolated sharp spikes.
    # Project circumferential edge strain with opposing neighbor updates.
    for iteration in range(4):
        for i in range(output.size()):
            var j := (i+1)%output.size()
            var a := output[i]
            var b := output[j]
            var excess := absf(a-b)-0.018
            if excess <= 0.0:
                continue
            var correction := signf(a-b)*excess*0.30
            output[i] = clampf(a-correction,0.0,HEM_LIMIT)
            output[j] = clampf(b+correction,0.0,HEM_LIMIT)
    for i in range(goals.size()):
        output[i] = maxf(output[i],clampf(goals[i],0.0,HEM_LIMIT))
    return output
