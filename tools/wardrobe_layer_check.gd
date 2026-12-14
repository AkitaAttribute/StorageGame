extends RefCounted
## Offline verification only. Not called by the game loop.
const CELL := 0.045
# The actual welded seam may differ by sub-millimetre mesh compression.
# No other intersection is exempt from the triangle crossing test.
const SEAM_EPS := 0.00065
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

func vertex_key(p: Vector3) -> String:
    return "%d,%d,%d" % [roundi(p.x*100000.0),roundi(p.y*100000.0),roundi(p.z*100000.0)]

# Find the actual open boundary, welding duplicate UV vertices by rest
# position. Restrict to the measured original hoodie hem heights.
func hem_edges(node: MeshInstance3D, posed: PackedVector3Array) -> Array:
    var rest := node.mesh.get_faces()
    if rest.size() != posed.size():
        return []
    var counts: Dictionary = {}
    var segments: Dictionary = {}
    for i in range(0,rest.size(),3):
        for edge in [[i,i+1],[i+1,i+2],[i+2,i]]:
            var a: int = edge[0]
            var b: int = edge[1]
            var p := rest[a]
            var q := rest[b]
            var keys := [vertex_key(p),vertex_key(q)]
            keys.sort()
            if keys[0] == keys[1]:
                continue
            var key: String = keys[0]+"|"+keys[1]
            counts[key] = int(counts.get(key,0))+1
            if minf(p.y,q.y) >= .76 and maxf(p.y,q.y) <= .82 and maxf(absf(p.x),absf(q.x)) < .28 and maxf(absf(p.z),absf(q.z)) < .30:
                segments[key] = [posed[a],posed[b]]
    var result: Array = []
    for key in segments:
        if counts[key] == 1:
            result.append(segments[key])
    return result

func distance_to_edges(point: Vector3, edges: Array) -> float:
    var best := INF
    for edge in edges:
        var a: Vector3 = edge[0]
        var b: Vector3 = edge[1]
        var axis := b-a
        var t := clampf((point-a).dot(axis)/maxf(axis.length_squared(),0.0000000001),0.0,1.0)
        best = minf(best,point.distance_squared_to(a+axis*t))
    return sqrt(best)

func seam_gap(a: Array,b: Array) -> float:
    if a.is_empty() or b.is_empty():
        return INF
    var gap := 0.0
    for edge in a:
        var p: Vector3 = edge[0]
        var q: Vector3 = edge[1]
        for sample in [p,p.lerp(q,.5),q]:
            gap = maxf(gap,distance_to_edges(sample,b))
    return gap

func segment_crosses(a: Vector3,b: Vector3,c: Vector3,d: Vector3,e: Vector3,allowed_seam: Array) -> bool:
    var hit: Variant = Geometry3D.segment_intersects_triangle(a,b,c,d,e)
    if hit == null:
        return false
    var point: Vector3 = hit
    # A joined boundary is contact, not penetration. Only the exact
    # verified common edge is allowed; every other hit still fails.
    return allowed_seam.is_empty() or distance_to_edges(point,allowed_seam)>SEAM_EPS

func crosses(a: Vector3,b: Vector3,c: Vector3,d: Vector3,e: Vector3,f: Vector3,allowed_seam: Array = []) -> bool:
    # Both sets of edges, including the reverse direction for back faces.
    for edge in [[a,b],[b,c],[c,a]]:
        if segment_crosses(edge[0],edge[1],d,e,f,allowed_seam) or segment_crosses(edge[1],edge[0],d,e,f,allowed_seam):
            return true
    for edge in [[d,e],[e,f],[f,d]]:
        if segment_crosses(edge[0],edge[1],a,b,c,allowed_seam) or segment_crosses(edge[1],edge[0],a,b,c,allowed_seam):
            return true
    return false

func count_crossings(outer: PackedVector3Array,inner: PackedVector3Array,allowed_seam: Array = []) -> int:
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
            if crosses(outer[i],outer[i+1],outer[i+2],inner[j],inner[j+1],inner[j+2],allowed_seam):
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
    var outer := faces(hoodie)
    var inner := faces(skirt)
    var allowed_seam: Array = []
    if str(hoodie.name).to_lower().begins_with("wardrobeopenhoodie"):
        var hood_edges := hem_edges(hoodie,outer)
        var skirt_edges := hem_edges(skirt,inner)
        var gap := maxf(seam_gap(hood_edges,skirt_edges),seam_gap(skirt_edges,hood_edges))
        print("WARDROBE_JOIN_GAP ",gap," hoodie_edges=",hood_edges.size()," skirt_edges=",skirt_edges.size())
        if hood_edges.size() != 28 or skirt_edges.size() < 96 or gap > SEAM_EPS:
            push_error("Joined wardrobe seam is not continuous")
            return -1
        allowed_seam = hood_edges
    var count := count_crossings(outer,inner,allowed_seam)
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

# Test hands against torso fabric, not their own sleeve cuff. Select
# anatomical regions in bind space and test the actual animated triangles.
func fitted_garment_crossings(hood: MeshInstance3D,skirt: MeshInstance3D) -> int:
    var outer := faces(hood)
    var inner := faces(skirt)
    var count := count_crossings(outer,inner)
    if count>0:
        var rest := hood.mesh.get_faces()
        var low := Vector3(INF,INF,INF)
        var high := Vector3(-INF,-INF,-INF)
        var sleeves := 0
        var torso := 0
        for index in last_outer_hits:
            var i: int = index
            if i+2>=rest.size():
                continue
            var center := (rest[i]+rest[i+1]+rest[i+2])/3.0
            low = low.min(center)
            high = high.max(center)
            if absf(center.x)>.25:
                sleeves += 1
            else:
                torso += 1
        print("WARDROBE_HOOD_HIT_BIND ",low," ",high," sleeve_faces=",sleeves," torso_faces=",torso)
    return count

func hand_torso_crossings(body: MeshInstance3D,hood: MeshInstance3D,rig: Skeleton3D) -> int:
    var hand_min := INF
    for side in ["left","right"]:
        var bone := rig.find_bone("VRM_"+side+"Hand")
        if bone < 0:
            return -1
        hand_min = minf(hand_min,absf(rig.get_bone_global_rest(bone).origin.x)-.018)
    var hands := PackedVector3Array()
    var torso := PackedVector3Array()
    var skin_rest := body.mesh.get_faces()
    var skin_live := faces(body)
    var hood_rest := hood.mesh.get_faces()
    var hood_live := faces(hood)
    if skin_rest.size()!=skin_live.size() or hood_rest.size()!=hood_live.size():
        return -1
    for i in range(0,skin_rest.size(),3):
        var point := (skin_rest[i]+skin_rest[i+1]+skin_rest[i+2])/3.0
        if absf(point.x)>=hand_min:
            hands.append_array(PackedVector3Array([skin_live[i],skin_live[i+1],skin_live[i+2]]))
    for i in range(0,hood_rest.size(),3):
        var point := (hood_rest[i]+hood_rest[i+1]+hood_rest[i+2])/3.0
        if absf(point.x)<.24 and point.y<1.22:
            torso.append_array(PackedVector3Array([hood_live[i],hood_live[i+1],hood_live[i+2]]))
    return count_crossings(torso,hands)

# Validate the generated facing in its live skeletal pose.
# Exact nearest point on a triangle (plane interior or an edge).
func closest_fabric_point(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
    var n := (b-a).cross(c-a)
    if n.length_squared()>0.000000000001:
        var projected := p-n*((p-a).dot(n)/n.length_squared())
        if (b-a).cross(projected-a).dot(n)>=0.0 and (c-b).cross(projected-b).dot(n)>=0.0 and (a-c).cross(projected-c).dot(n)>=0.0:
            return projected
    var best := Geometry3D.get_closest_point_to_segment(p,a,b)
    var q := Geometry3D.get_closest_point_to_segment(p,b,c)
    if p.distance_squared_to(q)<p.distance_squared_to(best):best=q
    q=Geometry3D.get_closest_point_to_segment(p,c,a)
    if p.distance_squared_to(q)<p.distance_squared_to(best):best=q
    return best

func nearest_fabric_point(p: Vector3, triangles: PackedVector3Array) -> Vector3:
    var best := Vector3(INF,INF,INF)
    var distance := INF
    for i in range(0,triangles.size(),3):
        var q := closest_fabric_point(p,triangles[i],triangles[i+1],triangles[i+2])
        var d := p.distance_squared_to(q)
        if d<distance:
            distance=d
            best=q
    return best

func waist_facing_coverage(hood: MeshInstance3D, facing: MeshInstance3D, reference: MeshInstance3D, skirt: MeshInstance3D) -> bool:
    var rest := facing.mesh.get_faces()
    var live := faces(facing)
    var hood_rest := hood.mesh.get_faces()
    var hood_live := faces(hood)
    if rest.size() != 252 or rest.size() != live.size() or hood_rest.size() != hood_live.size():
        return false
    var counts: Dictionary = {}
    var edges: Dictionary = {}
    for i in range(0,rest.size(),3):
        for pair in [[i,i+1],[i+1,i+2],[i+2,i]]:
            var a: int = pair[0]
            var b: int = pair[1]
            var keys := [vertex_key(rest[a]),vertex_key(rest[b])]
            keys.sort()
            if keys[0] == keys[1]:
                return false
            var edge_key: String = keys[0]+"|"+keys[1]
            counts[edge_key] = int(counts.get(edge_key,0))+1
            edges[edge_key] = [a,b]
    var boundary: Array = []
    var vertices: Dictionary = {}
    for edge_key in counts:
        if counts[edge_key] == 1:
            var boundary_edge: Array = edges[edge_key]
            boundary.append(boundary_edge)
            for index in boundary_edge:
                vertices[vertex_key(rest[index])] = index
        elif counts[edge_key] != 2:
            return false
    if boundary.size() != 28 or vertices.size() != 28:
        return false
    var center := Vector3.ZERO
    var max_gap := 0.0
    for index in vertices.values():
        center += live[index]
        var best := INF
        var gap := INF
        for j in range(hood_rest.size()):
            var distance := rest[index].distance_squared_to(hood_rest[j])
            if distance < best:
                best = distance
                gap = live[index].distance_to(hood_live[j])
            elif distance <= best+0.0000000001:
                gap = minf(gap,live[index].distance_to(hood_live[j]))
        if best > 0.000001 or gap > 0.0015:
            print("WARDROBE_FACING_GAP_FAIL ",sqrt(best)," ",gap)
            return false
        max_gap = maxf(max_gap,gap)
    center /= float(vertices.size())
    # Compare the exterior hem with the real shirt in the same posed
    # skeleton and with the actual skirt surface. A closed facing alone
    # can hide a hollow torso but does not prove a close-fitting seam.
    var reference_rest := reference.mesh.get_faces()
    var reference_live := faces(reference)
    var skirt_live := faces(skirt)
    var reference_waist := PackedVector3Array()
    if reference_rest.size()!=reference_live.size() or skirt_live.is_empty():
        return false
    for i in range(0,reference_rest.size(),3):
        var a := reference_rest[i]
        var b := reference_rest[i+1]
        var c := reference_rest[i+2]
        if minf(a.y,minf(b.y,c.y))>.99 or maxf(a.y,maxf(b.y,c.y))<.90:
            continue
        if maxf(absf(a.x),maxf(absf(b.x),absf(c.x)))>.26:
            continue
        reference_waist.append(reference_live[i])
        reference_waist.append(reference_live[i+1])
        reference_waist.append(reference_live[i+2])
    if reference_waist.is_empty():return false
    var max_excess := 0.0
    var max_reference_distance := 0.0
    var sum_excess := 0.0
    for segment in boundary:
        var p: Vector3 = live[segment[0]]
        var midpoint: Vector3 = (p+live[segment[1]])*.5
        for point in [p,midpoint]:
            var original := nearest_fabric_point(point,reference_waist)
            var gap: float = point.distance_to(nearest_fabric_point(point,skirt_live))
            var original_gap := original.distance_to(nearest_fabric_point(original,skirt_live))
            var excess := maxf(0.0,gap-original_gap)
            max_excess=maxf(max_excess,excess)
            max_reference_distance=maxf(max_reference_distance,point.distance_to(original))
            sum_excess+=excess
    var mean_excess := sum_excess/float(boundary.size()*2)
    print("WARDROBE_REFERENCE_CONTACT max_excess_m=",max_excess," mean_excess_m=",mean_excess," reference_distance_m=",max_reference_distance)
    # Allow small differences in fabric thickness and mesh tessellation,
    # but reject a pronounced shelf or gap compared with the original.
    if max_excess>.015 or mean_excess>.006 or max_reference_distance>.025:
        push_error("Fitted hoodie does not rest close to the reference shirt/skirt seam")
        return false
    var samples: Array[Vector3] = [center]
    for segment in boundary:
        var midpoint: Vector3 = (live[segment[0]]+live[segment[1]])*.5
        samples.append(center.lerp(midpoint,.80))
        samples.append(center.lerp(midpoint,.40))
    for sample in samples:
        var start := sample-Vector3.UP*.30
        var finish := sample+Vector3.UP*.30
        var blocked := false
        for i in range(0,live.size(),3):
            if Geometry3D.segment_intersects_triangle(start,finish,live[i],live[i+1],live[i+2]) != null or Geometry3D.segment_intersects_triangle(finish,start,live[i],live[i+1],live[i+2]) != null:
                blocked = true
                break
        if not blocked:
            print("WARDROBE_FACING_OPEN_RAY ",sample)
            return false
    print("WARDROBE_FACING_COVERAGE_PASS rays=",samples.size()," max_gap=",max_gap)
    return true
