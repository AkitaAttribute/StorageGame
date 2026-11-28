extends RefCounted
## Offline verification only. Not called by the game loop.
const CELL := 0.045
var last_outer_hits: Dictionary = {}
var last_inner_hits: Dictionary = {}

func faces(node: MeshInstance3D) -> PackedVector3Array:
    var mesh := node.bake_mesh_from_current_skeleton_pose()
    if mesh == null:
        return PackedVector3Array()
    var verts := mesh.get_faces()
    for i in range(verts.size()):
        verts[i] = node.to_global(verts[i])
    return verts

func triangle_bounds(a: Vector3,b: Vector3,c: Vector3) -> AABB:
    return AABB(a,Vector3.ZERO).expand(b).expand(c).grow(0.00005)

func cell(p: Vector3) -> Vector3i:
    return Vector3i(floori(p.x/CELL),floori(p.y/CELL),floori(p.z/CELL))

func crosses(a: Vector3,b: Vector3,c: Vector3,d: Vector3,e: Vector3,f: Vector3) -> bool:
    # Both sets of edges, including the reverse direction for back faces.
    for edge in [[a,b],[b,c],[c,a]]:
        if Geometry3D.segment_intersects_triangle(edge[0],edge[1],d,e,f) != null or Geometry3D.segment_intersects_triangle(edge[1],edge[0],d,e,f) != null:
            return true
    for edge in [[d,e],[e,f],[f,d]]:
        if Geometry3D.segment_intersects_triangle(edge[0],edge[1],a,b,c) != null or Geometry3D.segment_intersects_triangle(edge[1],edge[0],a,b,c) != null:
            return true
    return false

func count_crossings(outer: PackedVector3Array,inner: PackedVector3Array) -> int:
    last_outer_hits.clear()
    last_inner_hits.clear()
    if outer.size()<3 or inner.size()<3:
        return -1
    var grid: Dictionary = {}
    var boxes: Array[AABB] = []
    for i in range(0,outer.size(),3):
        var box := triangle_bounds(outer[i],outer[i+1],outer[i+2])
        boxes.append(box)
        var lo := cell(box.position)
        var hi := cell(box.end)
        for x in range(lo.x,hi.x+1):
            for y in range(lo.y,hi.y+1):
                for z in range(lo.z,hi.z+1):
                    var key := Vector3i(x,y,z)
                    if not grid.has(key):
                        grid[key] = []
                    grid[key].append(i)
    var count := 0
    var hit_min := Vector3(INF,INF,INF)
    var hit_max := Vector3(-INF,-INF,-INF)
    for j in range(0,inner.size(),3):
        var box := triangle_bounds(inner[j],inner[j+1],inner[j+2])
        var lo := cell(box.position)
        var hi := cell(box.end)
        var candidates: Dictionary = {}
        for x in range(lo.x,hi.x+1):
            for y in range(lo.y,hi.y+1):
                for z in range(lo.z,hi.z+1):
                    for i in grid.get(Vector3i(x,y,z),[]):
                        candidates[i] = true
        for i in candidates:
            if not box.intersects(boxes[int(i/3)]):
                continue
            if crosses(outer[i],outer[i+1],outer[i+2],inner[j],inner[j+1],inner[j+2]):
                count += 1
                last_outer_hits[i] = true
                last_inner_hits[j] = true
                var center := (inner[j]+inner[j+1]+inner[j+2])/3.0
                hit_min = hit_min.min(center)
                hit_max = hit_max.max(center)
    if count > 0:
        print("WARDROBE_CROSSING_BOUNDS ",hit_min," ",hit_max)
    return count

func check(hoodie: MeshInstance3D,skirt: MeshInstance3D) -> int:
    var count := count_crossings(faces(hoodie),faces(skirt))
    if count > 0:
        var skirt_bind := skirt.mesh.get_faces()
        var skirt_low := Vector3(INF,INF,INF)
        var skirt_high := Vector3(-INF,-INF,-INF)
        for i in last_inner_hits:
            if int(i)+2 >= skirt_bind.size():
                continue
            var center := (skirt_bind[i]+skirt_bind[i+1]+skirt_bind[i+2])/3.0
            skirt_low = skirt_low.min(center)
            skirt_high = skirt_high.max(center)
        print("WARDROBE_SKIRT_HIT_BIND ",skirt_low," ",skirt_high," faces=",last_inner_hits.size())
    # Identify intersecting skin by its original unposed location.
    # This distinguishes hand/arm intersections from thighs without
    # removing either category from the zero-crossing release gate.
    if count > 0 and str(hoodie.name).to_lower().begins_with("wardrobebody"):
        var bind_faces := hoodie.mesh.get_faces()
        var low := Vector3(INF,INF,INF)
        var high := Vector3(-INF,-INF,-INF)
        var limb_faces := 0
        for i in last_outer_hits:
            if int(i)+2 >= bind_faces.size():
                continue
            var point := (bind_faces[i]+bind_faces[i+1]+bind_faces[i+2])/3.0
            low = low.min(point)
            high = high.max(point)
            if absf(point.x) > .32:
                limb_faces += 1
        print("WARDROBE_BODY_HIT_BIND ",low," ",high," outer_faces=",last_outer_hits.size()," arms=",limb_faces)
    return count
