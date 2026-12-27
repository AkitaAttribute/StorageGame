extends SceneTree
func _initialize():
    call_deferred("render")
func render():
    var car = load("res://scripts/prototype_car.gd").new()
    root.add_child(car)
    car.freeze = true
    var camera = Camera3D.new()
    root.add_child(camera)
    camera.position = Vector3(-5,3.1,5)
    camera.look_at(Vector3(0,0.7,0))
    camera.current = true
    var light = DirectionalLight3D.new()
    root.add_child(light)
    light.rotation_degrees = Vector3(-45,-35,0)
    light.light_energy = 1.5
    var env = WorldEnvironment.new()
    env.environment = Environment.new()
    env.environment.background_mode = Environment.BG_COLOR
    env.environment.background_color = Color(0.25,0.28,0.32)
    env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.environment.ambient_light_color = Color.WHITE
    env.environment.ambient_light_energy = 0.7
    root.add_child(env)
    await capture("empty")
    car.set_panels(true,true)
    await capture("panels")
    car.set_panels(false,false)
    var doc = GLTFDocument.new()
    var state = GLTFState.new()
    if doc.append_from_file("res://assets/shino.glb",state) != OK:
        quit(1)
        return
    var player = doc.generate_scene(state)
    car.seat.add_child(player)
    player.position = Vector3(0,-0.78,0)
    player.rotation.y = PI
    var skeleton = player.find_children("*","Skeleton3D",true,false)
    for sk in skeleton:
        for i in sk.get_bone_count():
            var n = sk.get_bone_name(i).to_lower()
            if "upperleg" in n:
                sk.set_bone_pose_rotation(i,sk.get_bone_pose_rotation(i)*Quaternion(Vector3.RIGHT,-PI/2))
            elif "lowerleg" in n:
                sk.set_bone_pose_rotation(i,sk.get_bone_pose_rotation(i)*Quaternion(Vector3.RIGHT,PI/2))
    await capture("player")
    quit()
func capture(label):
    await process_frame
    await process_frame
    await RenderingServer.frame_post_draw
    var img = root.get_texture().get_image()
    if img.save_png("res://car-renders/"+label+".png") != OK:
        quit(1)
