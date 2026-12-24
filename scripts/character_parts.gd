extends RefCounted
## Stable material-surface IDs; edited materials never mutate imported resources.
var avatar: Node3D
var wardrobe: RefCounted
var entries: Dictionary = {}
var regions: Dictionary = {}
var settings: Dictionary = {}
var originals: Dictionary = {}
var shader_cache: Dictionary = {}
var ring_cache: Dictionary = {}
var mesh_sources: Dictionary = {}

func setup(model: Node3D, clothes: RefCounted) -> void:
    avatar = model
    wardrobe = clothes
    for child in avatar.find_children("*","MeshInstance3D",true,false):
        var node := child as MeshInstance3D
        if node.mesh == null:
            continue
        mesh_sources[node] = node.mesh
        for i in range(node.mesh.get_surface_count()):
            var mat := node.mesh.surface_get_material(i)
            if mat == null:
                continue
            var id := str(avatar.get_path_to(node))+"#"+str(i)
            var region := region_for(mat.resource_name,str(node.name))
            entries[id] = {"node":node,"surface":i,"material":mat,"region":region,"name":mat.resource_name}
            if not regions.has(region):
                regions[region] = []
            regions[region].append(id)

static func region_for(material_name: String, mesh_name: String = "") -> String:
    var n := material_name.to_lower()
    if n.contains("wardrobewaist"):
        return "Connections / waist"
    if n.contains("wardrobebody") or n.contains("_body_"):
        return "Body / skin"
    if n.contains("wardrobevampire"):
        return "Tops" if mesh_name.to_lower().contains("wardrobevampiretop") else "Bottoms"
    if n.contains("wardrobetop") or n.contains("wardrobeopenhoodie") or n.contains("_tops_"):
        return "Tops"
    if n.contains("wardrobebottom") or n.contains("wardrobelayeredskirt") or n.contains("_bottoms_"):
        return "Bottoms"
    if n.contains("hair"):
        return "Hair"
    if n.contains("shoe") or n.contains("footwear"):
        return "Shoes"
    if n.contains("accessoryneck"):
        return "Neck accessories"
    if n.contains("accessory"):
        return "Accessories"
    if n.contains("eyebrow") or n.contains("eyelash") or n.contains("eye"):
        return "Eyes / brows"
    if n.contains("face") or n.contains("mouth") or n.contains("lip"):
        return "Face"
    return "Other model parts"

func config(id: String) -> Dictionary:
    if not settings.has(id):
        settings[id] = {"hidden":false,"colors":{},"radii":{}}
    return settings[id]

func is_available(id: String) -> bool:
    if not entries.has(id):
        return false
    var e: Dictionary = entries[id]
    var node: MeshInstance3D = e["node"]
    var baseline: Material = originals.get(id,node.get_surface_override_material(e["surface"]))
    return node.visible and baseline != wardrobe.hidden_material

func clear_overrides() -> void:
    for id in originals:
        var e: Dictionary = entries[id]
        var node: MeshInstance3D = e["node"]
        node.set_surface_override_material(e["surface"],originals[id])
    originals.clear()

func apply_all() -> void:
    clear_overrides()
    for id in settings:
        if entries.has(id):
            apply_part(id)

func apply_part(id: String) -> void:
    var e: Dictionary = entries[id]
    var node: MeshInstance3D = e["node"]
    var index: int = e["surface"]
    if not originals.has(id):
        originals[id] = node.get_surface_override_material(index)
    var baseline: Material = originals[id]
    if baseline == wardrobe.hidden_material:
        return
    var cfg := config(id)
    if bool(cfg.get("hidden",false)):
        node.set_surface_override_material(index,wardrobe.hidden_material)
        return
    var changes: Dictionary = cfg.get("colors",{})
    if changes.is_empty():
        node.set_surface_override_material(index,baseline)
        return
    var source := e["material"] as StandardMaterial3D
    if source == null:
        return
    var keys: Array = changes.keys()
    keys.sort()
    var count := mini(keys.size(),12)
    var shader: Shader = shader_cache.get(count)
    if shader == null:
        shader = Shader.new()
        var code := "shader_type spatial; render_mode cull_disabled;\nuniform sampler2D tex : source_color, hint_default_white;\nuniform vec4 base : source_color = vec4(1.0);\nuniform float roughness_value = 1.0;\nuniform float metallic_value = 0.0;\n"
        for i in range(count):
            code += "uniform vec4 src%d : source_color; uniform vec4 dst%d : source_color; uniform float dark%d; uniform float opacity%d;\n" % [i,i,i,i]
        code += "void fragment(){ vec4 original=texture(tex, UV)*base; vec3 rgb=original.rgb; float alpha=original.a; float nearest=0.20;\n"
        for i in range(count):
            code += "float d%d=distance(original.rgb,src%d.rgb); if(d%d<nearest){nearest=d%d; float weight=1.0-smoothstep(0.035,0.20,d%d); float shade=clamp((dot(original.rgb,vec3(0.2126,0.7152,0.0722))+0.025)/(dot(src%d.rgb,vec3(0.2126,0.7152,0.0722))+0.025),0.25,2.5); rgb=mix(original.rgb,clamp(dst%d.rgb*shade*dark%d,vec3(0.0),vec3(1.0)),weight); alpha=original.a*mix(1.0,opacity%d,weight); }\n" % [i,i,i,i,i,i,i,i,i]
        code += "ALBEDO=rgb; ROUGHNESS=roughness_value; METALLIC=metallic_value; ALPHA=alpha; if(alpha<0.015){discard;} }"
        shader.code = code
        shader_cache[count] = shader
    var mat := ShaderMaterial.new()
    mat.shader = shader
    mat.set_shader_parameter("base",source.albedo_color)
    if source.albedo_texture != null:
        mat.set_shader_parameter("tex",source.albedo_texture)
    mat.set_shader_parameter("roughness_value",source.roughness)
    mat.set_shader_parameter("metallic_value",source.metallic)
    for i in range(count):
        var key: String = keys[i]
        var rule: Dictionary = changes[key]
        mat.set_shader_parameter("src%d"%i,Color.from_string(key,Color.WHITE))
        mat.set_shader_parameter("dst%d"%i,Color.from_string(str(rule.get("color",key)),Color.WHITE))
        mat.set_shader_parameter("dark%d"%i,float(rule.get("darkness",1.0)))
        mat.set_shader_parameter("opacity%d"%i,float(rule.get("opacity",1.0)))
    node.set_surface_override_material(index,mat)

func palette(id: String) -> Array[Color]:
    var e: Dictionary = entries[id]
    if e.has("palette"):
        return e["palette"]
    var mat := e["material"] as StandardMaterial3D
    var result: Array[Color] = []
    if mat == null:
        result.append(Color.WHITE)
        return result
    var tex := mat.albedo_texture
    var img: Image = tex.get_image() if tex != null else null
    if img != null and img.is_compressed():
        if img.decompress()!=OK:
            img = null
    if img != null and not img.is_empty():
        # Restrict sampling to the surface's UV triangles, rather than
        # showing unrelated colors from a shared texture atlas.
        var node: MeshInstance3D = e["node"]
        var arrays: Array = mesh_sources[node].surface_get_arrays(e["surface"])
        var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
        var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
        var histogram: Dictionary = {}
        if not uv.is_empty():
            var total := indices.size() if not indices.is_empty() else uv.size()
            var stride := maxi(3,ceili(float(total)/6000.0/3.0)*3)
            for j in range(0,total-2,stride):
                var a := uv[indices[j] if not indices.is_empty() else j]
                var b := uv[indices[j+1] if not indices.is_empty() else j+1]
                var c := uv[indices[j+2] if not indices.is_empty() else j+2]
                for p in [(a+b+c)/3.0,a*.6+b*.2+c*.2,a*.2+b*.6+c*.2]:
                    var point: Vector2 = p
                    var color := img.get_pixel(clampi(int(fposmod(point.x,1.0)*img.get_width()),0,img.get_width()-1),clampi(int(fposmod(point.y,1.0)*img.get_height()),0,img.get_height()-1))*mat.albedo_color
                    if color.a < .3:
                        continue
                    color = Color(roundf(color.r*15.0)/15.0,roundf(color.g*15.0)/15.0,roundf(color.b*15.0)/15.0,1.0)
                    var key := color.to_html(false)
                    histogram[key] = int(histogram.get(key,0))+1
        var keys: Array = histogram.keys()
        keys.sort_custom(func(a,b): return int(histogram[a]) > int(histogram[b]))
        for key in keys:
            var candidate := Color.from_string(str(key),Color.WHITE)
            var distinct := true
            for existing in result:
                if Vector3(candidate.r-existing.r,candidate.g-existing.g,candidate.b-existing.b).length()<.13:
                    distinct = false
                    break
            if distinct:
                result.append(candidate)
            if result.size()>=12:
                break
    if result.is_empty():
        result.append(Color(mat.albedo_color.r,mat.albedo_color.g,mat.albedo_color.b,1.0))
    e["palette"] = result
    return result

# Identify actual open mesh boundary loops, welding UV-seam duplicates.
# Closed meshes and non-planar boundaries intentionally have no ring slider.
func rings(id: String) -> Array[Dictionary]:
    if ring_cache.has(id):
        return ring_cache[id]
    var result: Array[Dictionary] = []
    var e: Dictionary = entries[id]
    var node: MeshInstance3D = e["node"]
    var mesh := mesh_sources[node] as ArrayMesh
    if mesh == null or mesh.surface_get_primitive_type(e["surface"]) != Mesh.PRIMITIVE_TRIANGLES:
        ring_cache[id] = result
        return result
    var arrays: Array = mesh.surface_get_arrays(e["surface"])
    var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
    var welded: Dictionary = {}
    var points := PackedVector3Array()
    var remap := PackedInt32Array()
    for v in vertices:
        var key := Vector3i(roundi(v.x*10000.0),roundi(v.y*10000.0),roundi(v.z*10000.0))
        if not welded.has(key):
            welded[key] = points.size()
            points.append(v)
        remap.append(int(welded[key]))
    var edges: Dictionary = {}
    var n := indices.size() if not indices.is_empty() else vertices.size()
    for i in range(0,n-2,3):
        var a := remap[indices[i] if not indices.is_empty() else i]
        var b := remap[indices[i+1] if not indices.is_empty() else i+1]
        var c := remap[indices[i+2] if not indices.is_empty() else i+2]
        for pair in [Vector2i(a,b),Vector2i(b,c),Vector2i(c,a)]:
            var edge := Vector2i(mini(pair.x,pair.y),maxi(pair.x,pair.y))
            if edge.x != edge.y:
                edges[edge] = int(edges.get(edge,0))+1
    var neighbors: Dictionary = {}
    for edge in edges:
        if edges[edge]!=1:
            continue
        if not neighbors.has(edge.x):
            neighbors[edge.x] = []
        if not neighbors.has(edge.y):
            neighbors[edge.y] = []
        neighbors[edge.x].append(edge.y)
        neighbors[edge.y].append(edge.x)
    var visited: Dictionary = {}
    for start in neighbors:
        if visited.has(start) or neighbors[start].size()!=2:
            continue
        var loop: Array[int] = []
        var current: int = start
        var previous := -1
        var closed := false
        while not visited.has(current) and neighbors.get(current,[]).size()==2:
            visited[current] = true
            loop.append(current)
            var next: int = neighbors[current][0] if neighbors[current][0]!=previous else neighbors[current][1]
            previous = current
            current = next
            if current==start:
                closed = true
                break
        if not closed or loop.size()<6:
            continue
        var center := Vector3.ZERO
        for k in loop:
            center += points[k]
        center /= float(loop.size())
        var normal := Vector3.ZERO
        var radius := 0.0
        for j in range(loop.size()):
            var v := points[loop[j]]-center
            normal += v.cross(points[loop[(j+1)%loop.size()]]-center)
            radius += v.length()
        radius /= float(loop.size())
        if normal.length_squared()<.00000001 or radius<.012 or radius>.35:
            continue
        normal = normal.normalized()
        var thickness := 0.0
        for k in loop:
            thickness = maxf(thickness,absf((points[k]-center).dot(normal)))
        if thickness > maxf(.008,radius*.27):
            continue
        result.append({"center":center,"axis":normal,"radius":radius})
        if result.size()>=12:
            break
    ring_cache[id] = result
    return result

func rebuild_mesh(id: String) -> void:
    var e: Dictionary = entries[id]
    var node: MeshInstance3D = e["node"]
    var source := mesh_sources[node] as ArrayMesh
    if source == null:
        return
    var replacement := ArrayMesh.new()
    replacement.blend_shape_mode = source.blend_shape_mode
    for i in range(source.get_blend_shape_count()):
        replacement.add_blend_shape(source.get_blend_shape_name(i))
    for surface in range(source.get_surface_count()):
        var arrays: Array = source.surface_get_arrays(surface)
        var part_id := str(avatar.get_path_to(node))+"#"+str(surface)
        var cfg: Dictionary = settings.get(part_id,{})
        var changes: Dictionary = cfg.get("radii",{})
        if not changes.is_empty() and entries.has(part_id):
            var definitions := rings(part_id)
            var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
            for key in changes:
                var index := int(key)
                if index<0 or index>=definitions.size():
                    continue
                var ring: Dictionary = definitions[index]
                var center: Vector3 = ring["center"]
                var axis: Vector3 = ring["axis"]
                var radius: float = ring["radius"]
                var offset := clampf(float(changes[key])*.001,-radius*.65,.080)
                var band := clampf(radius*.55,.015,.060)
                for j in range(verts.size()):
                    var v := verts[j]-center
                    var height := v.dot(axis)
                    var radial := v-axis*height
                    var distance := radial.length()
                    if distance<.0001:
                        continue
                    var weight := (1.0-smoothstep(0.0,band,absf(height)))*(1.0-smoothstep(radius*.2,radius*.7,absf(distance-radius)))
                    verts[j] += radial/distance*offset*weight
            arrays[Mesh.ARRAY_VERTEX] = verts
        var flags := source.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
        replacement.add_surface_from_arrays(source.surface_get_primitive_type(surface),arrays,source.surface_get_blend_shape_arrays(surface),{},flags)
        replacement.surface_set_material(surface,source.surface_get_material(surface))
        replacement.surface_set_name(surface,source.surface_get_name(surface))
    node.mesh = replacement
    apply_all()

func profile() -> Dictionary:
    var data: Dictionary = {}
    for id in settings:
        var cfg: Dictionary = settings[id]
        if not bool(cfg.get("hidden",false)) and cfg.get("colors",{}).is_empty() and cfg.get("radii",{}).is_empty():
            continue
        data[id] = cfg.duplicate(true)
    return data

func restore(data: Variant) -> void:
    if not data is Dictionary:
        return
    settings = {}
    for id in data:
        if entries.has(id) and data[id] is Dictionary:
            settings[id] = data[id].duplicate(true)
    var done: Dictionary = {}
    for id in settings:
        var node: MeshInstance3D = entries[id]["node"]
        if not settings[id].get("radii",{}).is_empty() and not done.has(node):
            rebuild_mesh(id)
            done[node] = true
    apply_all()
