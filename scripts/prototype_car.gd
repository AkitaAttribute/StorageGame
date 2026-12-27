extends VehicleBody3D
## Standalone vehicle prototype. Forward is +Z (VehicleBody3D convention).
var hood: Node3D
var trunk: Node3D
var seat: Marker3D
var paint := StandardMaterial3D.new()
var trim := StandardMaterial3D.new()
var interior := StandardMaterial3D.new()
var glass := StandardMaterial3D.new()
var metal := StandardMaterial3D.new()
var wheels: Array[VehicleWheel3D] = []
var hood_open := false
var trunk_open := false
var driver: Node3D
func _ready():
    mass = 1200
    paint.albedo_color = Color("#326b9c")
    paint.metallic = 0.65
    trim.albedo_color = Color("#24272b")
    interior.albedo_color = Color("#80644c")
    metal.albedo_color = Color("#a9afb5")
    metal.metallic = 0.8
    glass.albedo_color = Color(0.35,0.65,0.8,0.24)
    glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    var shape := CollisionShape3D.new()
    var hull := BoxShape3D.new()
    hull.size = Vector3(1.8,0.48,4.4)
    shape.shape = hull
    shape.position.y = 0.12
    add_child(shape)
    box(self,Vector3(0,0.12,0),Vector3(1.85,0.38,4.5),paint)
    for x in [-0.91,0.91]:
        box(self,Vector3(x,0.47,0),Vector3(0.12,0.42,2.05),paint)
        for z in [-0.93,0.93]:
            box(self,Vector3(x,0.99,z),Vector3(0.09,0.95,0.12),trim)
        box(self,Vector3(x,1.02,0),Vector3(0.035,0.76,1.75),glass)
    box(self,Vector3(0,1.47,0),Vector3(1.87,0.10,2.05),paint)
    for z in [-0.98,0.98]:
        box(self,Vector3(0,1.03,z),Vector3(1.72,0.78,0.045),glass)
    for x in [-0.45,0.45]:
        box(self,Vector3(x,0.47,0.12),Vector3(0.62,0.18,0.65),interior)
        box(self,Vector3(x,0.82,-0.24),Vector3(0.62,0.78,0.16),interior)
    box(self,Vector3(0,0.72,0.79),Vector3(1.65,0.24,0.26),trim)
    seat = Marker3D.new()
    seat.name = "DriverSeat"
    seat.position = Vector3(-0.45,0.56,0.10)
    add_child(seat)
    for z in [-2.19,2.19]:
        box(self,Vector3(0,0.37,z),Vector3(1.87,0.23,0.16),trim)
        for x in [-0.68,0.68]:
            var lamp := StandardMaterial3D.new()
            lamp.albedo_color = Color("#f4e9c4") if z > 0 else Color("#b71c24")
            box(self,Vector3(x,0.62,z),Vector3(0.35,0.19,0.12),lamp)
    for x in [-0.87,0.87]:
        for z in [-1.64,1.64]:
            box(self,Vector3(x,0.48,z),Vector3(0.12,0.48,1.05),paint)
    box(self,Vector3(0,0.47,1.64),Vector3(0.86,0.36,0.65),metal)
    for x in [-0.30,0.30]:
        for z in [1.43,1.64,1.85]:
            box(self,Vector3(x,0.68,z),Vector3(0.20,0.13,0.15),trim)
    box(self,Vector3(0.65,0.48,1.82),Vector3(0.24,0.27,0.32),trim)
    box(self,Vector3(0,0.48,2.03),Vector3(1.28,0.27,0.10),metal)
    hood = pivot("Hood",Vector3(0,0.79,1.04))
    box(hood,Vector3(0,0,0.57),Vector3(1.83,0.10,1.15),paint)
    trunk = pivot("Trunk",Vector3(0,0.79,-1.04))
    box(trunk,Vector3(0,0,-0.57),Vector3(1.83,0.10,1.15),paint)
    for x in [-0.91,0.91]:
        for z in [-1.43,1.43]:
            var wheel := VehicleWheel3D.new()
            wheel.position = Vector3(x,-0.05,z)
            wheel.wheel_radius = 0.36
            wheel.wheel_rest_length = 0.20
            wheel.suspension_travel = 0.20
            wheel.use_as_steering = z > 0
            wheel.use_as_traction = z < 0
            add_child(wheel)
            wheels.append(wheel)
            cylinder(wheel,0.36,0.25,trim)
            cylinder(wheel,0.22,0.26,metal)
func pivot(label: String, at: Vector3) -> Node3D:
    var node := Node3D.new()
    node.name = label
    node.position = at
    add_child(node)
    return node
func box(parent: Node3D, at: Vector3, size: Vector3, material: Material):
    var node := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    node.mesh = mesh
    node.material_override = material
    node.position = at
    parent.add_child(node)
func cylinder(parent: Node3D, radius: float, width: float, material: Material):
    var node := MeshInstance3D.new()
    var mesh := CylinderMesh.new()
    mesh.top_radius = radius
    mesh.bottom_radius = radius
    mesh.height = width
    node.mesh = mesh
    node.rotation.z = PI / 2
    node.material_override = material
    parent.add_child(node)
func set_panels(open_hood: bool, open_trunk: bool):
    hood_open = open_hood
    trunk_open = open_trunk
    hood.rotation.x = -1.1 if hood_open else 0.0
    trunk.rotation.x = 1.1 if trunk_open else 0.0
func set_drive(throttle: float, turn: float, braking: float):
    engine_force = clampf(throttle,-1,1)*1800
    steering = clampf(turn,-1,1)*0.45
    brake = clampf(braking,0,1)*35
func set_colors(body: Color, accents: Color, cabin: Color):
    paint.albedo_color = body
    trim.albedo_color = accents
    interior.albedo_color = cabin
