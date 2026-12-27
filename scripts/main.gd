extends Node

const Saves = preload("res://scripts/save_store.gd")
const FACILITY := "res://assets/facility.glb"
const UNIT := "res://assets/unit.glb"
const CHARACTER := "res://assets/locomotion.glb"
const AVATAR := "res://assets/shino.glb"
const HumanoidRetarget = preload("res://scripts/humanoid_retarget.gd")
const HouseholdProps = preload("res://scripts/household_props.gd")
const GeneratedAssets = preload("res://scripts/generated_asset_registry.gd")
const NaturalGait = preload("res://scripts/natural_gait.gd")
const SecondaryCollision = preload("res://scripts/secondary_collision.gd")
const Wardrobe = preload("res://scripts/wardrobe.gd")
const DIRECTIONAL_CHARACTER := "res://assets/directional_walk.glb"
const SPEED := 3.4
const TRAVEL_TURN_RATE := deg_to_rad(420.0)
const TRAVEL_TURN_RESPONSE := 12.0
const CARRY_TURN_LIMIT := deg_to_rad(65.0)
var carry_backward := false
var carry_was_holding := false
var carry_was_moving := false
var carry_aim_ready := false
const ROLLUP_SCENE = preload("res://scenes/rollup_unit.tscn")
const CHARACTER_HEIGHT := 1.7
const PLAYER_CAPSULE_HEIGHT := 1.65
const PLAYER_CAPSULE_RADIUS := 0.27
const REACH := 2.0
const STEP_HEIGHT := 0.44
const STEP_PRESENTATION_RATE := 1.8
const STEP_EDGE_REACH := 0.27
const STEP_MARGIN := 0.002
const CAMERA_DISTANCE := 3.0
const CAMERA_PITCH_LIMIT := deg_to_rad(89.5)
const CAMERA_COLLISION_RADIUS := 0.16
const CAMERA_COLLISION_MARGIN := 0.035
const CAMERA_MIN_DISTANCE := 0.06
const CAMERA_RETURN_RATE := 10.0
const CAMERA_TARGET_HEIGHT := 1.1
const CAMERA_SENSITIVITY := 0.004
var camera_yaw := 0.0
var camera_pitch := 0.50
var camera_target := Vector3.ZERO
var camera_distance := CAMERA_DISTANCE
var camera_probe := SphereShape3D.new()
var camera_touch := -1
var camera_mouse_paused := false
var visual_step_offset := 0.0
var avatar_model: Node3D
var wardrobe: Wardrobe
const CharacterParts = preload("res://scripts/character_parts.gd")
const CharacterCreator = preload("res://scripts/character_creator.gd")
var character_parts: CharacterParts
var creator: CharacterCreator
var pause_button: Button
var pause_panel: Control
var pause_resume_button: Button
var pause_customize_button: Button
var pause_open := false
# Navigation has one pointer owner and one idempotent state transition.
var nav_pending := ""
var nav_target := ""
var nav_button: Button
var nav_touch_index := -1
var nav_mouse_down := false
var nav_emulation_guard := false
var preview_transform: Transform3D
var preview_active := false
var hidden_hud: Dictionary = {}
var avatar_base_y := 0.0
var foot_offset := 0.0
var movement_joystick: Control
var stepped_last_frame := false
var reference_unit_height := 2.4
var rollup_unit: Node3D
var rollup_units: Array[Node3D] = []
var household: HouseholdProps
var generated_definitions: Array[Dictionary] = []
var changed_generated: Array[String] = []
var prepared_assets := {}
var assets_ready := false
var asset_prepare_started := false
var asset_update_blocked := false
var asset_loading_overlay: Control
var asset_status: Label
var asset_progress: ProgressBar
var menu_start_buttons: Array[Button] = []
var natural_gait: NaturalGait
var secondary_collision: SecondaryCollision
var directional_animator: AnimationPlayer
var directional_rig: HumanoidRetarget
var direction_clips: Dictionary = {}
var gait_clip: StringName = &""
var gait_directional := false
var gait_blend := 1.0
var gait_from: Dictionary = {}
var carry_hand_side := "right"
var carry_hand_weights: Dictionary = {"left": 0.0, "right": 0.0}
var force_target := Vector3.ZERO
var state: Dictionary = {}
var doors: Array[Dictionary] = []
var world: Node3D
var player: CharacterBody3D
var visual: Node3D
var animator: AnimationPlayer
var retargeter: HumanoidRetarget
var avatar_ready := false
var walk: StringName
var idle: StringName
var camera: Camera3D
var menu: Control
var hud: Control
var use_button: Button
var prompt: Label
var nearby := -1
var save_clock := 0.0
var mobile := OS.get_name() == "Android"

func _ready() -> void:
    print("STARTUP_STAGE main_ready")
    process_mode = Node.PROCESS_MODE_ALWAYS
    # The mounted patch, not the original APK's updater, owns update dialogs.
    var startup_updater: Node = preload("res://scripts/update_bridge.gd").attach(self)
    startup_updater.connect("startup_check_finished", Callable(self, "_on_startup_update_result"))
    for pair in [["move_up", KEY_W], ["move_down", KEY_S], ["move_left", KEY_A], ["move_right", KEY_D], ["use", KEY_E], ["grab", KEY_G]]:
        var action := StringName(pair[0])
        if not InputMap.has_action(action):
            InputMap.add_action(action)
        var key := InputEventKey.new()
        key.physical_keycode = pair[1]
        InputMap.action_add_event(action, key)
    show_menu()
    print("STARTUP_STAGE menu_constructed")
    if "--storage-smoke" in OS.get_cmdline_user_args():
        call_deferred("_smoke")
    elif "--wardrobe-visual" in OS.get_cmdline_user_args():
        call_deferred("_wardrobe_visual")
    elif "--startup-menu-smoke" in OS.get_cmdline_user_args():
        call_deferred("_startup_menu_smoke")

func show_menu() -> void:
    var canvas := CanvasLayer.new()
    canvas.name = "MenuLayer"
    add_child(canvas)
    menu = Control.new()
    menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    canvas.add_child(menu)
    var bg := ColorRect.new()
    bg.color = Color(0.07, 0.09, 0.11)
    bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    menu.add_child(bg)
    var center := CenterContainer.new()
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    menu.add_child(center)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 20)
    center.add_child(column)
    var new_button := Button.new()
    new_button.text = "New Game"
    new_button.custom_minimum_size = Vector2(280, 64)
    new_button.disabled = true
    menu_start_buttons.append(new_button)
    new_button.add_theme_font_size_override("font_size", 26)
    column.add_child(new_button)
    new_button.pressed.connect(func(): start_game(Saves.new_slot()))
    var continue_button := Button.new()
    continue_button.text = "Continue"
    continue_button.custom_minimum_size = Vector2(280, 64)
    continue_button.add_theme_font_size_override("font_size", 26)
    continue_button.disabled = true
    menu_start_buttons.append(continue_button)
    column.add_child(continue_button)
    continue_button.pressed.connect(func():
        var saved := Saves.latest()
        if not saved.is_empty():
            start_game(saved)
    )
    var updater := get_node_or_null("PatchableUpdater")
    if updater != null:
        var build_label := Label.new()
        build_label.text = "Installed build %d" % int(updater.get("_current_build"))
        build_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        column.add_child(build_label)
        if OS.get_name() in ["Android","Windows"]:
            var check_button := Button.new()
            check_button.text = "Check for updates"
            check_button.custom_minimum_size = Vector2(280,56)
            check_button.pressed.connect(func(): updater.call("check_now"))
            column.add_child(check_button)

    # Full-screen, input-blocking loading presentation. It is visible before
    # the first frame, while update negotiation is still outstanding.
    asset_loading_overlay = Control.new()
    asset_loading_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
    asset_loading_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    menu.add_child(asset_loading_overlay)
    var cover := ColorRect.new()
    cover.color = Color(0.055, 0.075, 0.095)
    cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    asset_loading_overlay.add_child(cover)
    var loader_center := CenterContainer.new()
    loader_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
    loader_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    asset_loading_overlay.add_child(loader_center)
    var loader_column := VBoxContainer.new()
    loader_column.custom_minimum_size = Vector2(420, 120)
    loader_column.add_theme_constant_override("separation", 18)
    loader_center.add_child(loader_column)
    asset_status = Label.new()
    asset_status.text = "Checking for updates..."
    asset_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    asset_status.add_theme_font_size_override("font_size", 24)
    loader_column.add_child(asset_status)
    asset_progress = ProgressBar.new()
    asset_progress.custom_minimum_size = Vector2(420, 30)
    asset_progress.max_value = 100.0
    asset_progress.value = 0.0
    loader_column.add_child(asset_progress)
    var retry := Button.new()
    retry.text = "Check for updates again"
    retry.custom_minimum_size = Vector2(280, 52)
    retry.pressed.connect(func():
        var active_updater := get_node_or_null("PatchableUpdater")
        if active_updater != null:
            active_updater.call("check_now")
    )
    loader_column.add_child(retry)
    retry.hide()
    retry.name = "RetryUpdate"
    # Keep the retry button hidden until a newer build blocks preparation.

func _on_startup_update_result(update_available: bool) -> void:
    if asset_prepare_started or assets_ready or asset_update_blocked:
        return
    if not GeneratedAssets.should_prepare(update_available):
        asset_update_blocked = true
        asset_status.text = "A newer update is available. Install it before asset preparation."
        asset_progress.value = 0
        var retry := asset_loading_overlay.find_child("RetryUpdate", true, false) as Button
        if retry != null:
            retry.show()
        return
    asset_prepare_started = true
    call_deferred("_prepare_startup_assets")

func _asset_load_failed(message: String) -> void:
    asset_status.text = message
    asset_progress.value = 0.0
    push_error("Asset preparation failed: " + message)

func _prepare_startup_assets() -> void:
    print("STARTUP_STAGE assets_begin")
    var manifest := GeneratedAssets.read_manifest()
    if manifest.is_empty():
        _asset_load_failed("Missing generated asset manifest. Run tools/generate_assets.py.")
        return
    var definitions: Array[Dictionary] = GeneratedAssets.valid_assets(manifest)
    var expected: Variant = manifest.get("assets", [])
    if not expected is Array or definitions.size() != expected.size():
        _asset_load_failed("A generated model is missing or has invalid metadata.")
        return
    var changed := GeneratedAssets.reconcile_cache(definitions)
    var paths: Array[String] = [
        FACILITY, UNIT, CHARACTER, AVATAR, DIRECTIONAL_CHARACTER,
        "res://assets/prop_fridge.glb", "res://assets/prop_desk.glb",
        "res://assets/prop_screwdriver.glb", "res://assets/prop_boombox.glb"
    ]
    for definition in definitions:
        paths.append(str(definition["asset"]))
    asset_status.text = "Preparing models..."
    await get_tree().process_frame
    for index in range(paths.size()):
        var path := paths[index]
        print("STARTUP_STAGE loading_model ", path)
        asset_status.text = "Preparing models (%d/%d): %s" % [index + 1, paths.size(), path.get_file()]
        var request_error := ResourceLoader.load_threaded_request(path, "PackedScene")
        if request_error != OK:
            _asset_load_failed("Could not start loading " + path.get_file())
            return
        var load_status := ResourceLoader.load_threaded_get_status(path)
        while load_status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
            await get_tree().process_frame
            load_status = ResourceLoader.load_threaded_get_status(path)
        if load_status != ResourceLoader.THREAD_LOAD_LOADED:
            _asset_load_failed("Could not load " + path.get_file())
            return
        var loaded := ResourceLoader.load_threaded_get(path)
        if not loaded is PackedScene:
            _asset_load_failed("Invalid model " + path.get_file())
            return
        prepared_assets[path] = loaded
        asset_progress.value = 100.0 * float(index + 1) / float(paths.size())
        await get_tree().process_frame
    if not GeneratedAssets.save_registry(definitions):
        _asset_load_failed("Could not persist generated asset versions.")
        return
    generated_definitions = definitions
    changed_generated = changed
    assets_ready = true
    asset_status.text = "Models prepared."
    asset_loading_overlay.hide()
    for start_button in menu_start_buttons:
        start_button.disabled = start_button.text == "Continue" and Saves.latest().is_empty()
    print("ASSET_PREPARATION_PASS ", generated_definitions.size(), " generated models")

func _startup_menu_smoke() -> void:
    print("STARTUP_STAGE menu_smoke_entered")
    await get_tree().process_frame
    if not is_instance_valid(menu) or not menu.is_visible_in_tree() or menu_start_buttons.size() != 2:
        push_error("STARTUP_MENU_FAIL: New Game / Continue menu was not created")
        get_tree().quit(1)
        return
    var new_button: Button = menu_start_buttons[0]
    if new_button.text != "New Game" or not new_button.is_visible_in_tree():
        push_error("STARTUP_MENU_FAIL: New Game is not displayed")
        get_tree().quit(1)
        return
    # The original full-screen loader intentionally covers the menu until assets are ready.
    if not asset_loading_overlay.visible or asset_loading_overlay.mouse_filter != Control.MOUSE_FILTER_STOP:
        push_error("STARTUP_MENU_FAIL: original startup loading cover was not retained")
        get_tree().quit(1)
        return
    if not await _wait_for_startup_assets() or new_button.disabled or asset_loading_overlay.visible:
        push_error("STARTUP_MENU_FAIL: startup did not enable New Game and dismiss loading")
        get_tree().quit(1)
        return
    await get_tree().process_frame
    if DisplayServer.get_name() != "headless":
        await RenderingServer.frame_post_draw
        var picture: Image = get_viewport().get_texture().get_image()
        if picture == null or picture.is_empty():
            push_error("STARTUP_MENU_FAIL: no visible viewport image")
            get_tree().quit(1)
            return
        var corner: Color = picture.get_pixel(5, 5)
        if corner.r > 0.3 or corner.g > 0.3 or corner.b > 0.3:
            push_error("STARTUP_MENU_FAIL: rendered viewport still shows blue clear color")
            get_tree().quit(1)
            return
        if picture.save_png("/tmp/storage-startup-menu.png") != OK:
            push_error("STARTUP_MENU_FAIL: could not save viewport verification")
            get_tree().quit(1)
            return
    print("STARTUP_MENU_SMOKE_PASS menu_visible=true new_game_enabled=true assets_ready=true")
    get_tree().quit(0)

func _wait_for_startup_assets() -> bool:
    if not asset_prepare_started:
        _on_startup_update_result(false)
    var attempts := 0
    while not assets_ready and attempts < 600:
        await get_tree().process_frame
        attempts += 1
    return assets_ready

func model(path: String, parent: Node3D) -> Node3D:
    var scene := load(path) as PackedScene
    if scene == null:
        push_error("Missing imported asset: " + path + ". Run python tools/fetch_assets.py first.")
        return null
    var instance := scene.instantiate() as Node3D
    parent.add_child(instance)
    return instance

func animation_in(node: Node) -> AnimationPlayer:
    if node == null:
        return null
    if node is AnimationPlayer:
        return node
    for child in node.get_children():
        var found := animation_in(child)
        if found != null:
            return found
    return null

func named_animation(ap: AnimationPlayer, needle: String) -> StringName:
    if ap == null:
        return &""
    for clip in ap.get_animation_list():
        var lower := str(clip).to_lower().get_file()
        if lower == needle or lower.begins_with(needle + "_"):
            return clip
    for clip in ap.get_animation_list():
        if str(clip).to_lower().contains(needle):
            return clip
    return &""

func start_game(data: Dictionary) -> void:
    if is_instance_valid(world) or not assets_ready:
        return
    for path in [FACILITY, UNIT, CHARACTER, AVATAR, DIRECTIONAL_CHARACTER, "res://assets/prop_fridge.glb", "res://assets/prop_desk.glb", "res://assets/prop_screwdriver.glb", "res://assets/prop_boombox.glb"]:
        if not (ResourceLoader.load(path) is PackedScene):
            OS.alert("Run python tools/fetch_assets.py and import the project first.", "Missing model assets")
            return
    var base_ids: Array[String] = []
    for base_definition in HouseholdProps.DEFINITIONS:
        base_ids.append(str(base_definition["id"]))
    state = GeneratedAssets.filter_save(data, generated_definitions, changed_generated, base_ids)
    menu.get_parent().queue_free()
    world = Node3D.new()
    world.name = "FacilityWorld"
    world.process_mode = Node.PROCESS_MODE_PAUSABLE
    add_child(world)
    var env := WorldEnvironment.new()
    env.environment = Environment.new()
    env.environment.background_mode = Environment.BG_COLOR
    env.environment.background_color = Color(0.55, 0.65, 0.75)
    env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.environment.ambient_light_color = Color(0.85, 0.89, 1.0)
    env.environment.ambient_light_energy = 0.8
    world.add_child(env)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-55, -35, 0)
    sun.light_energy = 1.1
    sun.shadow_enabled = true
    world.add_child(sun)
    var ground := MeshInstance3D.new()
    var slab := BoxMesh.new()
    slab.size = Vector3(64, 0.2, 64)
    ground.mesh = slab
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.37, 0.39, 0.39)
    ground.material_override = mat
    ground.position = Vector3(0, -0.13, 0)
    world.add_child(ground)
    # A solid primitive floor gives small fast-moving rigid bodies reliable
    # volume contact rather than depending on a thin triangle mesh.
    wall(world, ground.position, slab.size)
    # Invisible containment for physics props only. Player/camera behavior
    # and facility appearance are unchanged.
    for side in [-1.0, 1.0]:
        var x_boundary := wall(world, Vector3(side * 30.25, 9.0, 0), Vector3(0.5, 20.0, 61.0))
        x_boundary.collision_layer = HouseholdProps.PROP_BOUNDARY_LAYER
        x_boundary.collision_mask = HouseholdProps.PROP_LAYER
        var z_boundary := wall(world, Vector3(0, 9.0, side * 30.25), Vector3(61.0, 20.0, 0.5))
        z_boundary.collision_layer = HouseholdProps.PROP_BOUNDARY_LAYER
        z_boundary.collision_mask = HouseholdProps.PROP_LAYER
    var facility := model(FACILITY, world)
    add_static_mesh_collisions(facility)
    # Starter scene is static. An additional row uses the pack's actual
    # animated, standalone units, with per-door collision and persistent IDs.
    for i in range(4):
        make_unit("unit_%02d" % i, Vector3(-13.0, 0, -4.5 + i * 3.15))
    make_rollup_unit(facility)
    make_rollup_row()
    player = CharacterBody3D.new()
    player.name = "Player"
    player.collision_mask = 3
    player.floor_snap_length = STEP_HEIGHT + 0.04
    player.floor_max_angle = deg_to_rad(50.0)
    player.floor_constant_speed = true
    player.floor_stop_on_slope = true
    player.safe_margin = STEP_MARGIN
    world.add_child(player)
    var collision := CollisionShape3D.new()
    var capsule := CapsuleShape3D.new()
    capsule.radius = PLAYER_CAPSULE_RADIUS
    capsule.height = PLAYER_CAPSULE_HEIGHT
    collision.shape = capsule
    collision.position.y = PLAYER_CAPSULE_HEIGHT * 0.5
    player.add_child(collision)
    visual = Node3D.new()
    visual.name = "CharacterVisual"
    player.add_child(visual)
    var donor := model(CHARACTER, visual)
    var avatar := model(AVATAR, visual)
    avatar_model = avatar
    wardrobe = Wardrobe.new()
    wardrobe.setup(avatar)
    wardrobe.restore(state.get("wardrobe", {}))
    character_parts = CharacterParts.new()
    character_parts.setup(avatar,wardrobe)
    # The original VRM 0.x model faces -Z, while the game uses +Z forward.
    avatar.rotation.y = PI
    var bounds := model_bounds(avatar)
    if bounds.size.y > 0.01:
        var factor := CHARACTER_HEIGHT / bounds.size.y
        avatar.scale = Vector3.ONE * factor
        avatar.position.y = -bounds.position.y * factor
    avatar_base_y = avatar.position.y
    retargeter = HumanoidRetarget.new()
    avatar_ready = retargeter.setup(donor, avatar, visual)
    donor.visible = not avatar_ready
    avatar.visible = avatar_ready
    if not avatar_ready:
        push_error("Avatar retarget failed; showing the original character.")
    animator = animation_in(donor)
    walk = named_animation(animator, "walk_loop")
    if walk == &"":
        walk = named_animation(animator, "walk")
    idle = named_animation(animator, "idle_loop")
    if idle == &"":
        idle = named_animation(animator, "idle")
    if animator != null:
        for clip in [walk, idle]:
            if clip != &"":
                animator.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
        if idle != &"":
            animator.play(idle)
        animator.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
        animator.advance(0.0)
        if avatar_ready:
            retargeter.apply_pose()
    var p: Array = state["position"]
    player.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
    visual.rotation.y = float(state.get("rotation", 0.0))
    if avatar_ready:
        natural_gait = NaturalGait.new()
        natural_gait.setup(retargeter, player, visual, avatar_model, avatar_base_y)
        secondary_collision = SecondaryCollision.new()
        secondary_collision.setup(retargeter, visual, avatar_model)
        secondary_collision.set_physics_backend(str(state.get("physics_backend","humanoit")))
        secondary_collision.set_outfit(str(wardrobe.selected["top"]), str(wardrobe.selected["bottom"]))
        var calibration: Variant = state.get("hem_calibration",{})
        if calibration is Dictionary:
            for sector in calibration.get("sectors",[]):
                if sector is Dictionary:
                    secondary_collision.set_manual_hem_mm(int(sector.get("sector",0)),float(sector.get("requested_offset_mm",0.0)))
            secondary_collision.set_manual_hem(bool(calibration.get("manual_enabled",false)))
        character_parts.restore(state.get("character_parts",{}))
        natural_gait.skirt_half_width = secondary_collision.skirt_half_width
        var directional_donor := model(DIRECTIONAL_CHARACTER, visual)
        directional_donor.visible = false
        directional_rig = HumanoidRetarget.new()
        if directional_rig.setup(directional_donor, avatar, visual):
            directional_animator = animation_in(directional_donor)
            if directional_animator != null:
                directional_animator.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
                for suffix in ["fwd", "fwd_l", "l", "bwd_l", "bwd", "bwd_r", "r", "fwd_r"]:
                    # Godot's scene importer can strip the _Loop suffix
                    # when inferring looping playback. Match the exact
                    # normalized direction, not a prefix of a diagonal.
                    var expected := "walk" + str(suffix).replace("_", "")
                    for clip in directional_animator.get_animation_list():
                        var key := str(clip).get_file().to_lower().replace("_", "").replace("-", "").replace(" ", "").trim_suffix("loop")
                        if key == expected:
                            direction_clips[suffix] = clip
                            directional_animator.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
                            break
                print("DIRECTIONAL_RIG ", direction_clips, " imported=", directional_animator.get_animation_list())
        # Prepare masked arm streams once, with the same donor clips that
        # drive the existing lower-body locomotion.
        natural_gait.prepare_arm_clip("idle", animator, idle, retargeter, false)
        natural_gait.prepare_arm_clip("walk", animator, walk, retargeter, true)
        if direction_clips.has("bwd"):
            natural_gait.prepare_arm_clip("backward", directional_animator, direction_clips["bwd"], directional_rig, true)
        animator.play(idle)
        animator.seek(0.0, true)
        retargeter.apply_pose()
    camera = Camera3D.new()
    camera.fov = 65
    camera.near = 0.035
    camera_probe.radius = CAMERA_COLLISION_RADIUS
    world.add_child(camera)
    camera.current = true
    camera_yaw = float(state.get("camera_yaw", 0.0))
    camera_pitch = clampf(float(state.get("camera_pitch", 0.50)), -CAMERA_PITCH_LIMIT, CAMERA_PITCH_LIMIT)
    camera_target = player.position + Vector3.UP * CAMERA_TARGET_HEIGHT
    update_camera(0.0)
    create_hud()
    household = HouseholdProps.new()
    household.name = "HouseholdProps"
    world.add_child(household)
    household.setup(player, camera, hud, mobile)
    household.configure_generated(generated_definitions)
    household.spawn_items(state.get("props", {}), int(state.get("prop_layout", 0)))
    if not mobile and DisplayServer.get_name() != "headless":
        Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
    save_game()

func add_static_mesh_collisions(node: Node) -> void:
    if node == null:
        return
    if node is MeshInstance3D and node.mesh != null:
        node.create_trimesh_collision()
    for child in node.get_children():
        if child is Node3D and not child is CollisionObject3D:
            add_static_mesh_collisions(child)

func model_bounds(root: Node3D) -> AABB:
    var result := AABB()
    var first := true
    for child in root.find_children("*", "MeshInstance3D", true, false):
        var mesh_node := child as MeshInstance3D
        if str(mesh_node.name).to_lower().begins_with("wardrobe") or mesh_node.mesh == null:
            continue
        var local := root.global_transform.affine_inverse() * mesh_node.global_transform
        var bounds: AABB = local * mesh_node.get_aabb()
        result = bounds if first else result.merge(bounds)
        first = false
    return result

func wall(parent: Node3D, center: Vector3, size: Vector3) -> StaticBody3D:
    var body := StaticBody3D.new()
    parent.add_child(body)
    body.position = center
    var col := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = size
    col.shape = shape
    body.add_child(col)
    return body

func make_unit(id: String, at: Vector3) -> void:
    var unit := Node3D.new()
    unit.name = id
    world.add_child(unit)
    unit.position = at
    unit.rotation.y = PI / 2.0
    var asset := model(UNIT, unit)
    if doors.is_empty():
        var bounds := model_bounds(asset)
        if bounds.size.y > 1.8:
            reference_unit_height = bounds.size.y
    var ap := animation_in(asset)
    wall(unit, Vector3(-1.45, 1.2, 0), Vector3(0.12, 2.4, 3.0))
    wall(unit, Vector3(1.45, 1.2, 0), Vector3(0.12, 2.4, 3.0))
    wall(unit, Vector3(0, 1.2, -1.45), Vector3(3.0, 2.4, 0.12))
    var blocker := wall(unit, Vector3(0, 1.12, 1.42), Vector3(2.8, 2.24, 0.14))
    var opened := bool(state.get("doors", {}).get(id, false))
    var door := {"id": id, "node": unit, "player": ap, "blocker": blocker, "open": opened, "busy": false}
    doors.append(door)
    if ap != null:
        var clip := named_animation(ap, "open" if opened else "close")
        if clip != &"":
            ap.get_animation(clip).loop_mode = Animation.LOOP_NONE
            ap.play(clip)
            ap.seek(ap.get_animation(clip).length, true)
            ap.pause()
    blocker.collision_layer = 0 if opened else 1

# Choose a vacant ground-level footprint using the actual imported mesh
# triangles, not a guessed interior coordinate or a facility-wide AABB.
func make_rollup_unit(facility: Node3D) -> void:
    var obstacles: Array[AABB] = []
    for child in facility.find_children("*", "MeshInstance3D", true, false):
        var mesh_node := child as MeshInstance3D
        if mesh_node.mesh == null:
            continue
        var transform := mesh_node.global_transform
        var faces := mesh_node.mesh.get_faces()
        for i in range(0, faces.size(), 3):
            var p0 := transform * faces[i]
            var p1 := transform * faces[i + 1]
            var p2 := transform * faces[i + 2]
            var bounds := AABB(p0, Vector3.ZERO).expand(p1).expand(p2)
            # Ignore ground-level slabs and geometry wholly above the roof.
            if bounds.end.y <= 0.08 or bounds.position.y >= reference_unit_height + 0.1:
                continue
            obstacles.append(bounds.grow(0.025))
    for entry in doors:
        var existing: Node3D = entry["node"]
        obstacles.append(AABB(existing.position - Vector3(1.6, 0, 1.6), Vector3(3.2, reference_unit_height, 3.2)))
    var candidates: Array[Vector3] = [Vector3(-13, 0, 8.1), Vector3(-13, 0, -7.8)]
    # Search outward from the existing row, within the existing playable slab.
    for z in range(-26, 27, 4):
        for x in range(-26, 27, 4):
            candidates.append(Vector3(x, 0, z))
    var chosen := Vector3.ZERO
    var found := false
    for candidate in candidates:
        # Include a clear approach to the +X-facing entrance.
        var footprint := AABB(candidate + Vector3(-1.65, 0.08, -1.65), Vector3(5.1, reference_unit_height - 0.08, 3.3))
        if footprint.has_point(Vector3(-10.4, 0.1, 5)):
            continue
        var occupied := false
        for obstacle in obstacles:
            if footprint.intersects(obstacle):
                occupied = true
                break
        if not occupied:
            chosen = candidate
            found = true
            break
    if not found:
        push_error("No clear floor footprint for roll-up prototype")
        return
    var unit := ROLLUP_SCENE.instantiate()
    unit.name = "rollup_00"
    world.add_child(unit)
    unit.position = chosen
    unit.rotation.y = PI / 2.0
    var opened := bool(state.get("doors", {}).get("rollup_00", false))
    unit.build(reference_unit_height, opened)
    rollup_unit = unit
    doors.append({"id": "rollup_00", "node": unit, "player": unit.animator, "blocker": unit.blocker, "open": opened, "busy": false})
    print("ROLLUP_UNIT placement=", chosen, " height=", reference_unit_height)

# A separate row of modern roll-up units, offset from the existing imported
# row. Doors face +X, with a dedicated clear aisle and independent save IDs.
func make_rollup_row() -> void:
    const ROW_COUNT := 4
    const ROW_X := 10.0
    const ROW_FIRST_Z := -12.0
    const ROW_PITCH := 3.15
    for i in range(ROW_COUNT):
        var id := "rollup_row_%02d" % i
        var unit := ROLLUP_SCENE.instantiate()
        unit.name = id
        world.add_child(unit)
        unit.position = Vector3(ROW_X, 0.0, ROW_FIRST_Z + i * ROW_PITCH)
        unit.rotation.y = PI / 2.0
        var opened := bool(state.get("doors", {}).get(id, false))
        unit.build(reference_unit_height, opened)
        rollup_units.append(unit)
        doors.append({"id": id, "node": unit, "player": unit.animator, "blocker": unit.blocker, "open": opened, "busy": false})
    print("ROLLUP_ROW count=", ROW_COUNT, " x=", ROW_X)

func create_hud() -> void:
    var layer := CanvasLayer.new()
    layer.process_mode = Node.PROCESS_MODE_ALWAYS
    add_child(layer)
    hud = Control.new()
    hud.process_mode = Node.PROCESS_MODE_ALWAYS
    hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
    layer.add_child(hud)
    prompt = Label.new()
    prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
    prompt.offset_left = -170
    prompt.offset_right = 170
    prompt.offset_top = -75
    prompt.offset_bottom = -30
    prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    prompt.add_theme_font_size_override("font_size", 24)
    hud.add_child(prompt)
    create_pause_ui()
    if not mobile:
        return
    var joystick := VirtualJoystick.new()
    joystick.name = "MovementJoystick"
    joystick.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
    joystick.offset_left = -242.0
    joystick.offset_top = -242.0
    joystick.offset_right = -22.0
    joystick.offset_bottom = -22.0
    joystick.joystick_size = 164.0
    joystick.tip_size = 62.0
    joystick.deadzone_ratio = 0.10
    joystick.joystick_mode = VirtualJoystick.JOYSTICK_FIXED
    joystick.visibility_mode = VirtualJoystick.VISIBILITY_ALWAYS
    joystick.action_up = &"move_up"
    joystick.action_down = &"move_down"
    joystick.action_left = &"move_left"
    joystick.action_right = &"move_right"

    var joystick_style := StyleBoxFlat.new()
    joystick_style.bg_color = Color(0.72, 0.78, 0.90, 0.11)
    joystick_style.border_color = Color(0.84, 0.89, 1.0, 0.28)
    joystick_style.set_border_width_all(2)
    joystick_style.set_corner_radius_all(999)

    var joystick_pressed := joystick_style.duplicate() as StyleBoxFlat
    joystick_pressed.bg_color = Color(0.72, 0.78, 0.90, 0.16)

    var tip_style := StyleBoxFlat.new()
    tip_style.bg_color = Color(0.84, 0.89, 1.0, 0.24)
    tip_style.border_color = Color(0.90, 0.94, 1.0, 0.40)
    tip_style.set_border_width_all(2)
    tip_style.set_corner_radius_all(999)

    var tip_pressed := tip_style.duplicate() as StyleBoxFlat
    tip_pressed.bg_color = Color(0.84, 0.89, 1.0, 0.32)

    joystick.add_theme_stylebox_override("normal_joystick", joystick_style)
    joystick.add_theme_stylebox_override("pressed_joystick", joystick_pressed)
    joystick.add_theme_stylebox_override("normal_tip", tip_style)
    joystick.add_theme_stylebox_override("pressed_tip", tip_pressed)
    hud.add_child(joystick)
    movement_joystick = joystick
    use_button = Button.new()
    use_button.text = "Use"
    use_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
    use_button.offset_left = -230
    use_button.offset_right = -34
    use_button.offset_top = -330
    use_button.offset_bottom = -258
    use_button.add_theme_font_size_override("font_size", 26)
    use_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
    use_button.hide()
    hud.add_child(use_button)

func create_pause_ui() -> void:
    pause_button=Button.new()
    pause_button.text="☰"
    pause_button.add_theme_font_size_override("font_size",32)
    pause_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    pause_button.offset_left=-82
    pause_button.offset_right=-16
    pause_button.offset_top=16
    pause_button.offset_bottom=82
    pause_button.mouse_filter=Control.MOUSE_FILTER_IGNORE
    pause_button.focus_mode=Control.FOCUS_NONE
    hud.add_child(pause_button)
    pause_button.visible=mobile
    pause_panel=Control.new()
    pause_panel.process_mode=Node.PROCESS_MODE_ALWAYS
    pause_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    pause_panel.mouse_filter=Control.MOUSE_FILTER_STOP
    hud.add_child(pause_panel)
    var shade:=ColorRect.new()
    shade.color=Color(.035,.045,.06,.94)
    shade.mouse_filter=Control.MOUSE_FILTER_IGNORE
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    pause_panel.add_child(shade)
    var center:=CenterContainer.new()
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    pause_panel.add_child(center)
    var column:=VBoxContainer.new()
    column.add_theme_constant_override("separation",14)
    center.add_child(column)
    var title:=Label.new()
    title.text="Paused"
    title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    title.add_theme_font_size_override("font_size",30)
    column.add_child(title)
    pause_resume_button=Button.new()
    pause_resume_button.text="Resume"
    pause_resume_button.custom_minimum_size=Vector2(320,60)
    pause_resume_button.process_mode=Node.PROCESS_MODE_ALWAYS
    pause_resume_button.mouse_filter=Control.MOUSE_FILTER_IGNORE
    pause_resume_button.pressed.connect(request_navigation.bind("resume"))
    column.add_child(pause_resume_button)
    pause_customize_button=Button.new()
    pause_customize_button.text="Customize Character"
    pause_customize_button.custom_minimum_size=Vector2(320,60)
    pause_customize_button.process_mode=Node.PROCESS_MODE_ALWAYS
    pause_customize_button.disabled=wardrobe==null or not wardrobe.ready or secondary_collision==null
    if pause_customize_button.disabled:
        pause_customize_button.text="Character model unavailable"
    pause_customize_button.mouse_filter=Control.MOUSE_FILTER_IGNORE
    pause_customize_button.pressed.connect(request_navigation.bind("customize"))
    column.add_child(pause_customize_button)
    pause_panel.hide()

func release_game_input() -> void:
    camera_touch=-1
    for action in ["move_up","move_down","move_left","move_right","grab","use"]:
        Input.action_release(action)
    if is_instance_valid(player):
        player.velocity=Vector3.ZERO

func toggle_pause() -> void:
    request_navigation("back" if preview_active else ("resume" if pause_open else "pause"))

func request_navigation(target: String) -> void:
    if not nav_pending.is_empty():
        return
    if not navigation_allowed(target):
        return
    nav_pending=target
    call_deferred("_apply_navigation",target)

func navigation_allowed(target: String) -> bool:
    match target:
        "pause":
            return is_instance_valid(pause_panel) and not pause_open and not preview_active
        "resume":
            return pause_open and not preview_active
        "customize":
            return pause_open and not preview_active and secondary_collision!=null and is_instance_valid(pause_customize_button) and not pause_customize_button.disabled
        "back":
            return preview_active and is_instance_valid(creator)
    return false

func _apply_navigation(target: String) -> void:
    if nav_pending!=target:
        return
    nav_pending=""
    if not navigation_allowed(target):
        return
    match target:
        "pause":
            set_pause_state(true)
        "resume":
            set_pause_state(false)
        "customize":
            open_creator()
        "back":
            close_creator()
    print("NAVIGATION ",target," paused=",pause_open," preview=",preview_active)

func set_pause_state(value: bool) -> void:
    if pause_open==value or preview_active:
        return
    release_game_input()
    pause_open=value
    camera_mouse_paused=value
    if value:
        hidden_hud.clear()
        for child in hud.get_children():
            if child is Control and child!=pause_panel and child!=creator:
                hidden_hud[child]={"visible":child.visible,"process":child.process_mode}
                child.hide()
                child.process_mode=Node.PROCESS_MODE_DISABLED
        release_game_input()
        pause_panel.show()
        get_tree().paused=true
    else:
        pause_panel.hide()
        get_tree().paused=false
        for child in hidden_hud:
            if is_instance_valid(child):
                child.process_mode=int(hidden_hud[child]["process"])
                child.visible=bool(hidden_hud[child]["visible"])
        hidden_hud.clear()
        release_game_input()
    if not mobile and DisplayServer.get_name()!="headless":
        Input.mouse_mode=Input.MOUSE_MODE_VISIBLE if value else Input.MOUSE_MODE_CAPTURED

func open_creator() -> void:
    if not pause_open or preview_active or secondary_collision==null:
        return
    creator=CharacterCreator.new()
    creator.process_mode=Node.PROCESS_MODE_ALWAYS
    hud.add_child(creator)
    creator.setup(character_parts,secondary_collision,wardrobe,choose_character_outfit,request_navigation.bind("back"))
    preview_transform=visual.transform
    visual.reparent(creator.stage_root,false)
    visual.transform=Transform3D.IDENTITY
    preview_active=true
    pause_panel.hide()
    print("CHARACTER_CREATOR_OPEN viewport=",creator.stage.size)

func hit_menu_button(button: Button, position: Vector2) -> bool:
    if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled:
        return false
    var local := button.get_global_transform_with_canvas().affine_inverse()*position
    return Rect2(Vector2.ZERO,button.size).has_point(local)

func navigation_button_at(point: Vector2) -> Button:
    if preview_active:
        if is_instance_valid(creator) and hit_menu_button(creator.back_button,point):
            return creator.back_button
        return null
    if pause_open:
        if hit_menu_button(pause_resume_button,point):
            return pause_resume_button
        if hit_menu_button(pause_customize_button,point):
            return pause_customize_button
        return null
    if mobile and hit_menu_button(pause_button,point):
        return pause_button
    return null

func capture_navigation(button: Button) -> void:
    nav_button=button
    if button==pause_button:
        nav_target="pause"
    elif button==pause_resume_button:
        nav_target="resume"
    elif button==pause_customize_button:
        nav_target="customize"
    else:
        nav_target="back"

func release_navigation(point: Vector2, canceled: bool = false) -> void:
    var target:=nav_target
    var matched:=not canceled and hit_menu_button(nav_button,point)
    nav_target=""
    nav_button=null
    if matched:
        request_navigation(target)

func route_navigation_pointer(event: InputEvent) -> bool:
    # Godot emits both a real screen touch and emulated mouse events on
    # Android. A captured navigation gesture owns the whole sequence.
    # No native mouse button signal is connected to a pointer action.
    if event is InputEventScreenTouch:
        if event.pressed:
            if nav_touch_index>=0:
                return true
            nav_emulation_guard=false
            var button:=navigation_button_at(event.position)
            if button==null:
                return false
            nav_emulation_guard=true
            nav_touch_index=event.index
            capture_navigation(button)
            return true
        if event.index==nav_touch_index:
            nav_touch_index=-1
            release_navigation(event.position,event.canceled)
            return true
        return false
    if event is InputEventScreenDrag:
        return event.index==nav_touch_index
    if event is InputEventMouseButton:
        if event.device==InputEvent.DEVICE_ID_EMULATION and (nav_emulation_guard or nav_touch_index>=0 or navigation_button_at(event.position)!=null):
            if not event.pressed:
                nav_emulation_guard=false
            return true
        if event.button_index!=MOUSE_BUTTON_LEFT:
            return false
        if event.pressed:
            if nav_mouse_down:
                return true
            var button:=navigation_button_at(event.position)
            if button==null:
                return false
            nav_mouse_down=true
            capture_navigation(button)
            return true
        if nav_mouse_down:
            nav_mouse_down=false
            release_navigation(event.position)
            return true
    if event is InputEventMouseMotion and (nav_mouse_down or (event.device==InputEvent.DEVICE_ID_EMULATION and nav_emulation_guard)):
        return true
    return false

# Exercise the same viewport input dispatch used by the real buttons.
# Mobile test includes emulated mouse down/up interleaved with touch.
func test_navigation_pointer(button: Button,touch_event: bool) -> void:
    var point:=button.get_global_transform_with_canvas()*(button.size*.5)
    if touch_event:
        var down:=InputEventScreenTouch.new()
        down.position=point
        down.index=0
        down.pressed=true
        get_viewport().push_input(down,true)
    var mouse_down:=InputEventMouseButton.new()
    mouse_down.position=point
    mouse_down.global_position=point
    mouse_down.button_index=MOUSE_BUTTON_LEFT
    mouse_down.pressed=true
    if touch_event:
        mouse_down.device=InputEvent.DEVICE_ID_EMULATION
    get_viewport().push_input(mouse_down,true)
    await get_tree().process_frame
    if touch_event:
        var up:=InputEventScreenTouch.new()
        up.position=point
        up.index=0
        up.pressed=false
        get_viewport().push_input(up,true)
    var mouse_up:=InputEventMouseButton.new()
    mouse_up.position=point
    mouse_up.global_position=point
    mouse_up.button_index=MOUSE_BUTTON_LEFT
    mouse_up.pressed=false
    if touch_event:
        mouse_up.device=InputEvent.DEVICE_ID_EMULATION
    get_viewport().push_input(mouse_up,true)
    await get_tree().process_frame
    await get_tree().process_frame

func test_escape() -> void:
    var event:=InputEventKey.new()
    event.physical_keycode=KEY_ESCAPE
    event.pressed=true
    get_viewport().push_input(event,true)
    await get_tree().process_frame
    await get_tree().process_frame

func test_full_navigation(touch_event: bool) -> bool:
    var was_mobile:=mobile
    var temporary_use:=false
    if touch_event and not is_instance_valid(use_button):
        use_button=Button.new()
        use_button.hide()
        hud.add_child(use_button)
        temporary_use=true
    mobile=touch_event
    pause_button.visible=touch_event
    await get_tree().process_frame
    if touch_event:
        await test_navigation_pointer(pause_button,true)
    else:
        await test_escape()
    if not pause_open or preview_active or not get_tree().paused or not pause_panel.is_visible_in_tree():
        push_error("Navigation failed to pause")
        return false
    # Resume must work on the first click, even with touch + emulated mouse.
    await test_navigation_pointer(pause_resume_button,touch_event)
    if pause_open or preview_active or get_tree().paused or pause_panel.is_visible_in_tree():
        push_error("Navigation failed first-click resume")
        return false
    if touch_event:
        await test_navigation_pointer(pause_button,true)
    else:
        await test_escape()
    await test_navigation_pointer(pause_customize_button,touch_event)
    if not preview_active or not pause_open or not get_tree().paused or not is_instance_valid(creator) or not creator.is_visible_in_tree():
        push_error("Navigation failed first-click customize")
        return false
    await test_navigation_pointer(creator.back_button,touch_event)
    if preview_active or not pause_open or not get_tree().paused or not pause_panel.is_visible_in_tree():
        push_error("Navigation failed first-click return from creator")
        return false
    await test_navigation_pointer(pause_resume_button,touch_event)
    if pause_open or preview_active or get_tree().paused or pause_panel.is_visible_in_tree() or visual.get_parent()!=player:
        push_error("Navigation failed resume after customization")
        return false
    mobile=was_mobile
    pause_button.visible=was_mobile
    if temporary_use:
        use_button.queue_free()
        use_button=null
    print("NAVIGATION_ROUNDTRIP_PASS ", "touch+emulated mouse" if touch_event else "keyboard+mouse")
    return true

func close_creator() -> void:
    if not preview_active:
        return
    creator._flush_ring()
    creator.cleanup_debug_overlay()
    visual.reparent(player,false)
    visual.transform=preview_transform
    preview_active=false
    creator.hide()
    creator.queue_free()
    creator=null
    pause_panel.show()
    release_game_input()
    save_game()

func choose_character_outfit(slot: String,id: String) -> void:
    character_parts.clear_overrides()
    if wardrobe.choose(slot,id):
        secondary_collision.set_outfit(str(wardrobe.selected["top"]),str(wardrobe.selected["bottom"]))
    character_parts.apply_all()
    if is_instance_valid(creator):
        creator.refresh_debug_overlay()

func tick_creator(delta: float) -> void:
    var moving: bool=creator.walking
    var velocity:=Vector3(0,0,SPEED) if moving else Vector3.ZERO
    animate_directional(delta,velocity,moving,"fwd")
    var phase:=animator.current_animation_position/maxf(.001,animator.get_animation(gait_clip).length)
    natural_gait.limit_torso(1.0 if moving else 0.0)
    natural_gait.keep_arms_clear(delta,SPEED if moving else 0.0,false,"walk" if moving else "idle",phase)
    secondary_collision.tick(delta,natural_gait,false)

func orbit_camera(relative: Vector2) -> void:
    camera_yaw = wrapf(camera_yaw - relative.x * CAMERA_SENSITIVITY, -PI, PI)
    camera_pitch = clampf(camera_pitch + relative.y * CAMERA_SENSITIVITY, -CAMERA_PITCH_LIMIT, CAMERA_PITCH_LIMIT)

func _input(event: InputEvent) -> void:
    if not is_instance_valid(player):
        return
    if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
        toggle_pause()
        get_viewport().set_input_as_handled()
        return
    if route_navigation_pointer(event):
        get_viewport().set_input_as_handled()
        return
    if pause_open:
        return
    if mobile:
        if event is InputEventScreenTouch:
            if not event.pressed:
                if event.index == camera_touch:
                    camera_touch = -1
                return
            if is_instance_valid(household) and household.button.visible and household.button.get_global_rect().has_point(event.position):
                household.toggle_grab()
                get_viewport().set_input_as_handled()
                return
            if is_instance_valid(use_button) and use_button.visible and use_button.get_global_rect().has_point(event.position):
                use_nearby()
                get_viewport().set_input_as_handled()
                return
            if is_instance_valid(movement_joystick) and movement_joystick.get_global_rect().has_point(event.position):
                return
            if camera_touch == -1:
                camera_touch = event.index
                get_viewport().set_input_as_handled()
        elif event is InputEventScreenDrag and event.index == camera_touch:
            orbit_camera(event.relative)
            get_viewport().set_input_as_handled()
        return
    if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
        orbit_camera(event.relative)
        get_viewport().set_input_as_handled()

func update_camera(delta: float) -> void:
    var target := player.position + Vector3.UP * (CAMERA_TARGET_HEIGHT + visual_step_offset)
    if delta <= 0.0:
        camera_target = target
    else:
        camera_target = camera_target.lerp(target, 1.0 - exp(-delta * 14.0))
    var offset := Vector3(0.0, sin(camera_pitch), cos(camera_pitch)).rotated(Vector3.UP, camera_yaw)
    # Never interpolate through an obstruction. Contract immediately and
    # ease outward only while the entire requested path remains clear.
    var allowed := camera_clear_distance(camera_target, offset)
    if delta <= 0.0 or allowed < camera_distance:
        camera_distance = allowed
    else:
        camera_distance = minf(allowed, lerpf(camera_distance, allowed, 1.0 - exp(-delta * CAMERA_RETURN_RATE)))
    camera.position = camera_target + offset * camera_distance
    camera.look_at(camera_target)

func camera_clear_distance(origin: Vector3, direction: Vector3) -> float:
    var space := player.get_world_3d().direct_space_state
    var motion := direction.normalized() * CAMERA_DISTANCE
    # A volume sweep accounts for near-plane clearance at wall edges,
    # unlike a ray alone. Ignore the player's own capsule and prop-only
    # perimeter boundaries, but include actual household props and walls.
    var query := PhysicsShapeQueryParameters3D.new()
    query.shape = camera_probe
    query.transform = Transform3D(Basis.IDENTITY, origin)
    query.motion = motion
    query.collision_mask = 3
    query.exclude = [player.get_rid()]
    query.margin = CAMERA_COLLISION_MARGIN
    var fractions := space.cast_motion(query)
    var allowed := CAMERA_DISTANCE
    if fractions.size() >= 2:
        allowed = CAMERA_DISTANCE * fractions[0]
    # cast_motion can ignore shapes that overlap the starting sphere.
    # A center ray also prevents passing through a solid in that case.
    var ray := PhysicsRayQueryParameters3D.create(origin, origin + motion, 3, [player.get_rid()])
    ray.hit_from_inside = true
    var hit := space.intersect_ray(ray)
    if not hit.is_empty():
        var hit_distance := origin.distance_to(Vector3(hit["position"]))
        allowed = minf(allowed, hit_distance - CAMERA_COLLISION_RADIUS - CAMERA_COLLISION_MARGIN)
    return clampf(allowed, CAMERA_MIN_DISTANCE, CAMERA_DISTANCE)

# Step up only when grounded, blocked by an obstacle, and a capsule sweep
# confirms clearance upward, forward, and a walkable landing below.
# This does not disable collision or let the player pass through tall walls.
func try_step_up(body: CharacterBody3D, motion: Vector3) -> bool:
    if motion.length_squared() < 0.000001:
        return false
    var start := body.global_transform
    var obstacle := KinematicCollision3D.new()
    if not body.test_move(start, motion, obstacle, STEP_MARGIN):
        return false
    if obstacle.get_normal().dot(Vector3.UP) >= cos(body.floor_max_angle):
        return false
    var rise := Vector3.UP * STEP_HEIGHT
    if body.test_move(start, rise, null, STEP_MARGIN):
        return false
    var raised := start
    raised.origin += rise
    # Advance exactly the requested movement, never a larger probe distance.
    if body.test_move(raised, motion, null, STEP_MARGIN):
        return false
    var ahead := raised
    ahead.origin += motion
    var landing := KinematicCollision3D.new()
    var down := -Vector3.UP * (STEP_HEIGHT + 0.08)
    var collided := body.test_move(ahead, down, landing, STEP_MARGIN)
    if not collided:
        return false
    var destination := ahead.origin + landing.get_travel()
    # A capsule meeting the edge of a tread may report an angled contact
    # instead of the actual horizontal landing. Probe the leading edge,
    # but do not move the body horizontally to that probe position.
    if landing.get_normal().dot(Vector3.UP) < cos(body.floor_max_angle):
        var edge := ahead.origin + motion.normalized() * STEP_EDGE_REACH
        var query := PhysicsRayQueryParameters3D.create(edge + Vector3.UP * 0.02, edge + down, body.collision_mask, [body.get_rid()])
        var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
        if hit.is_empty() or Vector3(hit["normal"]).dot(Vector3.UP) < cos(body.floor_max_angle):
            return false
        var surface: Vector3 = hit["position"]
        var target_y := surface.y + STEP_MARGIN
        var edge_descent := Vector3.UP * (target_y - ahead.origin.y)
        if edge_descent.y > 0.0:
            return false
        var clearance := KinematicCollision3D.new()
        if body.test_move(ahead, edge_descent, clearance, STEP_MARGIN):
            if clearance.get_travel().distance_to(edge_descent) > 0.012:
                return false
        destination = Vector3(ahead.origin.x, target_y, ahead.origin.z)
    var height := destination.y - start.origin.y
    if height <= 0.005 or height > STEP_HEIGHT + STEP_MARGIN:
        return false
    destination.x = ahead.origin.x
    destination.z = ahead.origin.z
    body.global_position = destination
    return true

func _physics_process(delta: float) -> void:
    if not is_instance_valid(player):
        return
    if preview_active:
        tick_creator(delta)
        return
    if pause_open or get_tree().paused:
        return
    var input := Input.get_vector("move_left", "move_right", "move_up", "move_down")
    var direction := Vector3(input.x, 0, input.y).rotated(Vector3.UP, camera_yaw)
    # All joystick headings use the same shortest-arc turn. Ease translation
    # while making a large turn so the feet do not slide backward.
    if direction.length() > 0.05 and not (is_instance_valid(household) and is_instance_valid(household.held)):
        var target_yaw := travel_yaw(direction)
        var turn_error := absf(angle_difference(visual.rotation.y, target_yaw))
        var alignment := clampf(cos(turn_error), 0.0, 1.0)
        direction *= lerpf(0.48, 1.0, alignment)
    if is_instance_valid(rollup_unit):
        direction = rollup_unit.filter_player_motion(player, direction, PLAYER_CAPSULE_HEIGHT, PLAYER_CAPSULE_RADIUS)
    for unit in rollup_units:
        direction = unit.filter_player_motion(player, direction, PLAYER_CAPSULE_HEIGHT, PLAYER_CAPSULE_RADIUS)
    var grounded := player.is_on_floor() or stepped_last_frame
    var previous_position := player.position
    player.velocity.x = direction.x * SPEED
    player.velocity.z = direction.z * SPEED
    if not grounded:
        player.velocity.y -= 18.0 * delta
    else:
        player.velocity.y = -0.1
    var stepped := grounded and try_step_up(player, direction * SPEED * delta)
    if stepped:
        player.velocity.x = 0.0
        player.velocity.z = 0.0
        player.velocity.y = -0.1
    player.move_and_slide()
    if grounded and not player.is_on_floor() and player.velocity.y <= 0.0:
        player.apply_floor_snap()
    stepped_last_frame = stepped
    if is_instance_valid(rollup_unit):
        # Push before advancing the descending collision to avoid trapping
        # the capsule inside a suddenly enlarged shape.
        rollup_unit.push_player(player, delta, PLAYER_CAPSULE_HEIGHT, PLAYER_CAPSULE_RADIUS)
        rollup_unit.advance_door(delta)
    for unit in rollup_units:
        unit.push_player(player, delta, PLAYER_CAPSULE_HEIGHT, PLAYER_CAPSULE_RADIUS)
        unit.advance_door(delta)
    var height_change := player.position.y - previous_position.y
    if grounded and absf(height_change) > 0.025:
        visual_step_offset = clampf(visual_step_offset - height_change, -0.30, 0.30)
    visual_step_offset = move_toward(visual_step_offset, 0.0, STEP_PRESENTATION_RATE * delta)
    visual.position.y = visual_step_offset
    player.position.x = clampf(player.position.x, -29, 29)
    player.position.z = clampf(player.position.z, -29, 29)
    if player.position.y < -5:
        player.position = Vector3(-10.4, 0.1, 5)
        visual_step_offset = 0.0
        visual.position.y = 0.0
    var carrying := is_instance_valid(household) and is_instance_valid(household.held)
    if carrying:
        var facing := household.held.global_position - player.global_position
        facing.y = 0.0
        if facing.length_squared() > 0.01:
            var moving_input := direction.length() > 0.05
            var aim_yaw := travel_yaw(facing)
            if moving_input:
                var relative := facing.normalized().dot(direction.normalized())
                carry_backward = carry_reverse_mode(relative, carry_backward and carry_was_holding and carry_was_moving)
                # Turn toward travel (or the opposite for backpedaling),
                # but stay within reach of the held object. There are no
                # lateral/diagonal gait switches.
                var walk_yaw := travel_yaw(direction) + (PI if carry_backward else 0.0)
                aim_yaw += clampf(angle_difference(aim_yaw, walk_yaw), -CARRY_TURN_LIMIT, CARRY_TURN_LIMIT)
            else:
                carry_backward = false
            visual.rotation.y = smooth_travel_turn(visual.rotation.y, aim_yaw, delta)
            carry_was_moving = moving_input
    elif direction.length() > 0.05:
        visual.rotation.y = smooth_travel_turn(visual.rotation.y, travel_yaw(direction), delta)
    carry_was_holding = carrying
    if not carrying:
        carry_backward = false
        carry_was_moving = false
    if animator != null:
        var displacement := player.position - previous_position
        var ground_speed := Vector2(displacement.x, displacement.z).length() / maxf(delta, 0.001)
        var moving := ground_speed > 0.08 and direction.length() > 0.05
        if avatar_ready:
            var animation_velocity := displacement / maxf(delta, 0.001)
            # Explicit two-clip carrying locomotion. Never classify measured
            # diagonal velocity into a new animation on every physics tick.
            var requested_suffix := "bwd" if carrying and carry_backward else "fwd"
            animate_directional(delta, animation_velocity, moving, requested_suffix)
            if natural_gait != null and natural_gait.ready:
                # Both arms get a stable base clip before the carry overlay.
                var arm_state := "idle" if not moving else ("backward" if gait_directional else "walk")
                var arm_player := directional_animator if gait_directional else animator
                var arm_phase := 0.0
                if arm_player != null and gait_clip != &"" and arm_player.has_animation(gait_clip):
                    arm_phase = arm_player.current_animation_position / maxf(arm_player.get_animation(gait_clip).length, 0.001)
                natural_gait.tick(delta, animation_velocity, player.is_on_floor() or stepped_last_frame, false, arm_state, arm_phase)
            else:
                foot_offset = lerpf(foot_offset, retargeter.foot_ground_correction(), 1.0 - exp(-delta * 24.0))
                avatar_model.position.y = avatar_base_y + foot_offset
    update_camera(delta)
    if is_instance_valid(household):
        household.tick(delta)
        if Input.is_action_just_pressed("grab"):
            household.toggle_grab()
        var holding := is_instance_valid(household.held)
        if holding:
            var target_point := household.held.global_position
            if not carry_aim_ready:
                force_target = target_point
                carry_aim_ready = true
            else:
                force_target = force_target.lerp(target_point, 1.0 - exp(-delta * 16.0))
        else:
            carry_aim_ready = false
        if avatar_ready:
            if holding:
                carry_hand_side = retargeter.carry_hand(force_target, carry_hand_side)
            for side in ["left", "right"]:
                var desired := 1.0 if holding and side == carry_hand_side else 0.0
                var weight := move_toward(float(carry_hand_weights[side]), desired, delta * 8.0)
                carry_hand_weights[side] = weight
                if weight > 0.0:
                    retargeter.apply_force_pose(force_target, weight, side)
    if secondary_collision != null:
        var left_aim := float(carry_hand_weights["left"]) > 0.001
        var right_aim := float(carry_hand_weights["right"]) > 0.001
        var contact_mask := "both" if left_aim and right_aim else ("left" if left_aim else "right")
        secondary_collision.tick(delta, natural_gait, left_aim or right_aim, contact_mask)
    update_nearby()
    if Input.is_action_just_pressed("use"):
        use_nearby()
    save_clock += delta
    if save_clock >= 2.0:
        save_clock = 0
        save_game()

# Direction classification occurs in the character's own anatomical
# coordinate space, not global axes or camera pitch.
func gait_suffix(local_velocity: Vector3) -> String:
    var left_sign := 1.0
    if avatar_ready:
        var left_bone: int = retargeter.target_keys["leftUpperLeg"]
        var right_bone: int = retargeter.target_keys["rightUpperLeg"]
        var left_axis: Vector3 = retargeter.target_basis * (retargeter.target.get_bone_global_rest(left_bone).origin - retargeter.target.get_bone_global_rest(right_bone).origin)
        left_sign = signf(left_axis.x)
    var heading := atan2(local_velocity.x * left_sign, local_velocity.z)
    var sector := posmod(roundi(heading / (PI / 4.0)), 8)
    return ["fwd", "fwd_l", "l", "bwd_l", "bwd", "bwd_r", "r", "fwd_r"][sector]

# Hysteresis prevents diagonal or jittering input from repeatedly
# switching the carry cycle. Rearward entry and exit have different limits.
func carry_reverse_mode(forward_dot: float, previously_backward: bool) -> bool:
    return forward_dot < (0.05 if previously_backward else -0.40)

func travel_yaw(direction: Vector3) -> float:
    return atan2(direction.x, direction.z)

func smooth_travel_turn(current: float, target: float, delta: float) -> float:
    var error := angle_difference(current, target)
    var step := clampf(error * (1.0 - exp(-delta * TRAVEL_TURN_RESPONSE)), -TRAVEL_TURN_RATE * delta, TRAVEL_TURN_RATE * delta)
    return wrapf(current + step, -PI, PI)

func animate_directional(delta: float, velocity: Vector3, moving: bool, requested_suffix: String = "") -> void:
    var suffix := gait_suffix(visual.global_transform.basis.inverse() * velocity) if moving else ""
    if moving and not requested_suffix.is_empty():
        suffix = requested_suffix
    var use_directional := moving and suffix == "bwd" and direction_clips.has("bwd")
    var ap := directional_animator if use_directional else animator
    var active_rig := directional_rig if use_directional else retargeter
    var clip: StringName = direction_clips[suffix] if use_directional else (walk if moving else idle)
    if clip == &"" or ap == null:
        return
    if clip != gait_clip or use_directional != gait_directional:
        var old_ap := directional_animator if gait_directional else animator
        var phase := 0.0
        if old_ap != null and gait_clip != &"" and old_ap.has_animation(gait_clip) and moving and gait_clip != idle:
            phase = fposmod(old_ap.current_animation_position / maxf(old_ap.get_animation(gait_clip).length, 0.001), 1.0)
        gait_from.clear()
        for bone in retargeter.target_keys.values():
            gait_from[bone] = retargeter.target.get_bone_pose_rotation(bone)
        gait_blend = 0.0
        gait_clip = clip
        gait_directional = use_directional
        ap.play(clip)
        ap.advance(0.0)
        if moving:
            ap.seek(phase * ap.get_animation(clip).length, true)
    var speed := Vector2(velocity.x, velocity.z).length()
    var playback := 1.0
    if moving:
        var cycle := lerpf(1.35, 1.02, clampf(speed / SPEED, 0.0, 1.0))
        if use_directional:
            cycle = lerpf(1.30, 1.05, clampf(speed / (SPEED * 0.68), 0.0, 1.0))
        playback = clampf(ap.get_animation(clip).length / cycle, 0.25, 1.15)
    ap.advance(delta * playback)
    active_rig.apply_pose()
    gait_blend = minf(1.0, gait_blend + delta / 0.12)
    if gait_blend < 1.0:
        var weight := smoothstep(0.0, 1.0, gait_blend)
        for bone in gait_from:
            var from_pose: Quaternion = gait_from[bone]
            retargeter.target.set_bone_pose_rotation(bone, from_pose.slerp(retargeter.target.get_bone_pose_rotation(bone), weight))
        retargeter.target.force_update_all_bone_transforms()

func update_nearby() -> void:
    if is_instance_valid(household) and household.has_panel_action():
        nearby = -2
        var text := household.panel_action_text()
        if mobile:
            use_button.visible = true
            use_button.text = text
        else:
            prompt.text = "E  " + text
        return
    nearby = -1
    var best := REACH
    for i in range(doors.size()):
        var door: Dictionary = doors[i]
        var node: Node3D = door["node"]
        var point := node.to_global(Vector3(0, 0, 1.7))
        var distance := player.position.distance_to(point)
        if distance < best and not door["busy"] and door["player"] != null:
            best = distance
            nearby = i
    if mobile:
        use_button.visible = nearby >= 0
        if nearby >= 0:
            use_button.text = "Close" if doors[nearby]["open"] else "Open"
    else:
        prompt.text = "" if nearby < 0 else ("E  Close" if doors[nearby]["open"] else "E  Open")

func use_nearby() -> void:
    if nearby == -2 and is_instance_valid(household):
        household.use_panel()
        return
    if nearby < 0 or nearby >= doors.size():
        return
    var door: Dictionary = doors[nearby]
    if door["busy"]:
        return
    var ap: AnimationPlayer = door["player"]
    var opening := not bool(door["open"])
    var node: Node3D = door["node"]
    var local := node.to_local(player.position)
    var rolling := node == rollup_unit or rollup_units.has(node)
    if not rolling and not opening and absf(local.z - 1.42) < 0.55 and absf(local.x) < 1.6:
        return
    var clip := named_animation(ap, "open" if opening else "close")
    if clip == &"":
        return
    door["busy"] = true
    var blocker: StaticBody3D = door["blocker"]
    if rolling:
        node.start_door_motion(opening)
    elif not opening:
        blocker.set_deferred("collision_layer", 1)
    ap.stop()
    ap.get_animation(clip).loop_mode = Animation.LOOP_NONE
    ap.play(clip)
    await ap.animation_finished
    door["open"] = opening
    door["busy"] = false
    if rolling:
        node.stop_door_motion()
    else:
        blocker.set_deferred("collision_layer", 0 if opening else 1)
    state["doors"][door["id"]] = opening
    save_game()

func save_game() -> bool:
    if not is_instance_valid(player) or state.is_empty():
        return true
    var p := player.position
    state["position"] = [p.x, p.y, p.z]
    state["rotation"] = preview_transform.basis.get_euler().y if preview_active else visual.rotation.y
    state["camera_yaw"] = camera_yaw
    state["camera_pitch"] = camera_pitch
    if wardrobe != null:
        state["wardrobe"] = wardrobe.selected.duplicate()
    if character_parts != null:
        state["character_parts"] = character_parts.profile()
    if secondary_collision != null:
        state["hem_calibration"] = secondary_collision.manual_hem_profile()
        state["physics_backend"] = secondary_collision.physics_backend
    state["generated_versions"] = GeneratedAssets.versions(generated_definitions)
    if is_instance_valid(household) and household.placement_complete and household.items.size() == household.definition_count():
        state["props"] = household.snapshot()
        state["prop_layout"] = HouseholdProps.LAYOUT_VERSION
    if not Saves.write_slot(state):
        push_warning("Unable to write save slot.")
        return false
    return true

func _notification(what: int) -> void:
    if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
        camera_touch = -1
        nav_touch_index=-1
        nav_mouse_down=false
        nav_emulation_guard=false
        nav_target=""
        nav_button=null
        if not mobile and is_instance_valid(player):
            Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    if what == NOTIFICATION_APPLICATION_FOCUS_IN and not mobile and is_instance_valid(player) and not camera_mouse_paused and DisplayServer.get_name() != "headless":
        Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
    if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
        save_game()
    if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_instance_valid(player):
        toggle_pause()

func _smoke() -> void:
    var updater := get_node_or_null("PatchableUpdater")
    var bootstrap := get_tree().root.get_node_or_null("UpdateManager")
    if updater == null or bootstrap == null or int(updater.get("_current_build")) < int(bootstrap.get("_current_build")):
        push_error("Patchable updater bridge did not preserve active build")
        get_tree().quit(1)
        return
    if not await _wait_for_startup_assets():
        push_error("Startup asset preparation did not complete")
        get_tree().quit(1)
        return
    var initial := Saves.new_slot()
    start_game(initial)
    await get_tree().process_frame
    if not is_instance_valid(player) or animator == null or walk == &"" or idle == &"" or doors.size() != 9 or not avatar_ready:
        push_error("Player, animations, or units failed to initialize")
        get_tree().quit(1)
        return
    if natural_gait == null or not natural_gait.ready:
        push_error("Footstep-driven gait did not initialize")
        get_tree().quit(1)
        return
    if direction_clips.size() != 8 or directional_rig == null or secondary_collision == null or secondary_collision.groups["HAIR"].is_empty():
        push_error("Directional animation or hair rig failed to initialize")
        get_tree().quit(1)
        return
    # Both physics implementations must remain selectable without changing the avatar.
    if secondary_collision.physics_backend != "humanoit" or secondary_collision.constraint_cloth == null:
        push_error("Constraint cloth is not the default backend")
        get_tree().quit(1)
        return
    secondary_collision.set_physics_backend("legacy")
    if secondary_collision.physics_backend != "legacy":
        push_error("Legacy cloth fallback is unavailable")
        get_tree().quit(1)
        return
    secondary_collision.set_physics_backend("humanoit")
    print("CLOTH_BACKEND_SELECTION_PASS")
    # Verify the calibration uses the real hem driver and round-trips JSON,
    # without affecting the existing automatic garment regression cases.
    secondary_collision.set_outfit("hoodie","original")
    secondary_collision.set_manual_hem(true)
    secondary_collision.set_manual_hem_mm(-1,0.0)
    secondary_collision.set_manual_hem_mm(0,-12.0)
    secondary_collision.set_manual_hem_mm(1,17.0)
    secondary_collision.solve_hoodie_hem(1.0,"idle")
    var manual_data: Variant = JSON.parse_string(JSON.stringify(secondary_collision.manual_hem_profile()))
    if not manual_data is Dictionary or manual_data["sectors"].size()!=28 or not is_equal_approx(secondary_collision.hoodie_hem_offsets[0],-.012) or not is_equal_approx(secondary_collision.hoodie_hem_offsets[1],.017) or not is_equal_approx(secondary_collision.hoodie_hem_offsets[14],0.0):
        push_error("Hem creator failed signed local radius or JSON regression")
        get_tree().quit(1)
        return
    var manual_bone: int = secondary_collision.hoodie_hem_drivers[0]["bone"]
    if not is_equal_approx(retargeter.target.get_bone_pose_position(manual_bone).distance_to(retargeter.target.get_bone_rest(manual_bone).origin),.012):
        push_error("Hem creator did not move actual skinned driver")
        get_tree().quit(1)
        return
    secondary_collision.set_manual_hem_mm(-1,0.0)
    secondary_collision.set_manual_hem(false)
    secondary_collision.set_outfit("original","original")
    secondary_collision.solve_hoodie_hem(1.0,"idle")
    print("WARDROBE_HEM_CREATOR_PASS")
    # Test the complete first-click round trips before manipulating model data.
    if not await test_full_navigation(true) or not await test_full_navigation(false):
        get_tree().quit(1)
        return
    await test_escape()
    await test_navigation_pointer(pause_customize_button,false)
    if not preview_active or visual.get_parent()!=creator.stage_root or visual.get_world_3d()==world.get_world_3d() or not get_tree().paused:
        push_error("Character creator is not isolated from gameplay")
        get_tree().quit(1)
        return
    if character_parts.regions.get("Hair",[]).is_empty() or character_parts.regions.get("Shoes",[]).is_empty():
        push_error("Character creator did not discover hair and shoe materials")
        get_tree().quit(1)
        return
    choose_character_outfit("top","none")
    choose_character_outfit("bottom","none")
    if wardrobe.selected["top"]!="none" or wardrobe.selected["bottom"]!="none" or secondary_collision.skirt_enabled or secondary_collision.hoodie_enabled:
        push_error("Character creator removal did not update outfit and collision")
        get_tree().quit(1)
        return
    var hair_id: String=character_parts.regions["Hair"][0]
    character_parts.config(hair_id)["hidden"]=true
    character_parts.apply_part(hair_id)
    var hair_entry: Dictionary=character_parts.entries[hair_id]
    if hair_entry["node"].get_surface_override_material(hair_entry["surface"])!=wardrobe.hidden_material:
        push_error("Character creator material removal failed")
        get_tree().quit(1)
        return
    var exported: Variant=JSON.parse_string(creator.export_json())
    if not exported is Dictionary or not exported["parts"].has(hair_id) or exported["outfit"]["top"]!="none":
        push_error("Character creator JSON export lost part settings")
        get_tree().quit(1)
        return
    character_parts.clear_overrides()
    character_parts.settings.clear()
    choose_character_outfit("top","original")
    choose_character_outfit("bottom","original")
    await test_navigation_pointer(creator.back_button,false)
    await test_navigation_pointer(pause_resume_button,false)
    if get_tree().paused or visual.get_parent()!=player or preview_active or pause_open:
        push_error("Character creator failed to return to gameplay")
        get_tree().quit(1)
        return
    print("CHARACTER_CREATOR_ISOLATION_PASS regions=",character_parts.regions.keys())
    print("CHARACTER_CREATOR_POINTER_PASS touch and mouse")
    # The visually preferred Build 40 hair solver uses exactly five
    # collision proxies and leaves a non-contacting point unchanged.
    var hair_volumes := secondary_collision.colliders("HAIR")
    var hair_clear := Vector3(0.2, 0, 0)
    var hair_free: Vector3 = secondary_collision.outside_capsule(hair_clear, Vector3(0, -0.1, 0), Vector3(0, 0.1, 0), 0.08, Vector3.BACK)
    var hair_contact: Vector3 = secondary_collision.outside_capsule(Vector3(0.04, 0, 0), Vector3(0, -0.1, 0), Vector3(0, 0.1, 0), 0.08, Vector3.BACK)
    if hair_volumes.size() != 5 or not hair_free.is_equal_approx(hair_clear) or not hair_contact.is_equal_approx(Vector3(0.08, 0, 0)):
        push_error("Original localized hair capsule behavior changed")
        get_tree().quit(1)
        return
    print("ORIGINAL_HAIR_CONTACT_PASS")
    var sleeve_volumes := secondary_collision.sleeve_colliders()
    if sleeve_volumes.size() != 2:
        push_error("Both sleeve collision profiles are required")
        get_tree().quit(1)
        return
    for side in ["left", "right"]:
        var profile: Dictionary = secondary_collision.sleeve_profiles[side]
        if int(profile["samples"]) < 8 or float(profile["radius"]) < 0.045 or float(profile["radius"]) > 0.105:
            push_error("Sleeve envelope not measured from avatar mesh: " + side)
            get_tree().quit(1)
            return
    var sleeve_center: Vector3 = (sleeve_volumes[0][0] + sleeve_volumes[0][1]) * 0.5
    var sleeve_radius: float = sleeve_volumes[0][2]
    var sleeve_axis: Vector3 = (sleeve_volumes[0][1] - sleeve_volumes[0][0]).normalized()
    var radial := sleeve_axis.cross(Vector3.BACK).normalized()
    if radial.length_squared() < 0.001:
        radial = sleeve_axis.cross(Vector3.RIGHT).normalized()
    var sleeve_inside := sleeve_center + radial * (sleeve_radius - 0.015)
    var sleeve_outside := sleeve_center + radial * (sleeve_radius + 0.06)
    var sleeve_hit: Vector3 = secondary_collision.sleeve_link_goal(sleeve_outside, sleeve_inside, [sleeve_volumes[0]])
    var sleeve_clear: Vector3 = secondary_collision.sleeve_link_goal(sleeve_outside + radial * 0.03, sleeve_outside, [sleeve_volumes[0]])
    if sleeve_hit.distance_to(sleeve_inside) < 0.009 or not sleeve_clear.is_equal_approx(sleeve_outside):
        push_error("Local sleeve hair contact or non-contact isolation failed")
        get_tree().quit(1)
        return
    print("LOCAL_SLEEVE_CONTACT_PASS")
    if wardrobe == null or not wardrobe.ready:
        push_error("Wardrobe imported garment slots missing")
        get_tree().quit(1)
        return
    for top_item in Wardrobe.CATALOG["top"]:
        for bottom_item in Wardrobe.CATALOG["bottom"]:
            if not wardrobe.choose("top",str(top_item["id"])) or not wardrobe.choose("bottom",str(bottom_item["id"])) or not wardrobe.consistent():
                push_error("Independent wardrobe combination failed")
                get_tree().quit(1)
                return
    # Both generated halves must bind to the existing live skeleton.
    if not wardrobe.choose("top","vampire") or not wardrobe.choose("bottom","vampire"):
        push_error("Vampire dress could not be equipped")
        get_tree().quit(1)
        return
    for variant in wardrobe.variants.values():
        var garment_node := variant as MeshInstance3D
        if garment_node.skin == null or garment_node.get_node_or_null(garment_node.skeleton) != retargeter.target:
            push_error("Wardrobe garment does not share the character skeleton")
            get_tree().quit(1)
            return
    # Keep the baseline save-state assertion independent of catalog order.
    wardrobe.choose("top","hoodie")
    wardrobe.choose("bottom","trousers")
    save_game()
    var saved_wardrobe: Dictionary = Saves.read_slot(str(initial["id"])).get("wardrobe",{})
    if saved_wardrobe.get("top") != "hoodie" or saved_wardrobe.get("bottom") != "trousers":
        push_error("Wardrobe selections were not saved")
        get_tree().quit(1)
        return
    wardrobe.restore(saved_wardrobe)
    if not wardrobe.consistent():
        push_error("Wardrobe restoration failed")
        get_tree().quit(1)
        return
    wardrobe.restore({})
    if not wardrobe.consistent() or wardrobe.selected["top"] != "original" or wardrobe.selected["bottom"] != "original":
        push_error("Legacy save wardrobe defaults failed")
        get_tree().quit(1)
        return
    print("WARDROBE_SMOKE_PASS")
    # No clothing-dependent skeleton scaling or clip preparation.
    var body_bounds := model_bounds(avatar_model)
    var original_scale := avatar_model.scale
    if not wardrobe.choose("top","hoodie") or not wardrobe.choose("bottom","trousers"):
        push_error("Hoodie/trousers selection failed")
        get_tree().quit(1)
        return
    secondary_collision.set_outfit("hoodie","trousers")
    if secondary_collision.skirt_enabled or not secondary_collision.hoodie_enabled or secondary_collision.hoodie_samples.size() < 12 or secondary_collision.hoodie_sleeve_profiles.size() != 2 or secondary_collision.sleeve_colliders().size() < 2:
        push_error("Outfit-specific collision cache missing")
        get_tree().quit(1)
        return
    if not model_bounds(avatar_model).is_equal_approx(body_bounds) or not avatar_model.scale.is_equal_approx(original_scale) or not wardrobe.consistent():
        push_error("Outfit changed avatar scale or body coverage visibility")
        get_tree().quit(1)
        return
    for entry in wardrobe.originals["bottom"]:
        var original_skirt: MeshInstance3D = entry["node"]
        if original_skirt.visible or not str(original_skirt.name).to_lower().begins_with("originalskirt"):
            push_error("Original skirt was not physically disabled for trousers")
            get_tree().quit(1)
            return
    for part in [wardrobe.layered_skirts["original"],wardrobe.layered_skirts["uniform"],wardrobe.hoodie_body,wardrobe.both_body]:
        var piece := part as MeshInstance3D
        if piece.skin == null or piece.get_node_or_null(piece.skeleton) != retargeter.target:
            push_error("Outfit-specific geometry does not share skeleton")
            get_tree().quit(1)
            return
    if wardrobe.trouser_body.skin == null or wardrobe.trouser_body.get_node_or_null(wardrobe.trouser_body.skeleton) != retargeter.target:
        push_error("Masked body does not share the original skeleton")
        get_tree().quit(1)
        return
    secondary_collision.tick(1.0/60.0,natural_gait,false)
    for side in ["left","right"]:
        if float(secondary_collision.hoodie_arm_offset[side]) > deg_to_rad(8.01):
            push_error("Hoodie arm contact exceeded angle budget")
            get_tree().quit(1)
            return
    wardrobe.restore({})
    secondary_collision.set_outfit("original","original")
    # Sample all combinations with the real idle/walk clips and final
    # contact pipeline. Check arm clearance, not just mesh visibility.
    for top_item in Wardrobe.CATALOG["top"]:
        for bottom_item in Wardrobe.CATALOG["bottom"]:
            var top_id := str(top_item["id"])
            var bottom_id := str(bottom_item["id"])
            wardrobe.choose("top",top_id)
            wardrobe.choose("bottom",bottom_id)
            secondary_collision.set_outfit(top_id,bottom_id)
            for state_name in ["idle","walk"]:
                var clip: StringName = idle if state_name == "idle" else walk
                animator.play(clip)
                animator.seek(0.0,true)
                var min_angle := 90.0
                var max_angle := 0.0
                var fitted := top_id == "hoodie" and bottom_id != "trousers"
                var last_correction: Dictionary = {}
                var peak_step := Vector2.ZERO
                var peak_reversal := Vector2.ZERO
                var hem_time_total := 0
                var hem_time_max := 0
                var hem_peak_offset := 0.0
                var last_step: Dictionary = {}
                for frame in range(36):
                    animator.advance(animator.get_animation(clip).length/24.0)
                    retargeter.apply_pose()
                    natural_gait.limit_torso(0.0 if state_name == "idle" else 1.0)
                    natural_gait.keep_arms_clear(1.0/60.0,0.0 if state_name == "idle" else SPEED,false,state_name,animator.current_animation_position/animator.get_animation(clip).length)
                    secondary_collision.tick(1.0/60.0,natural_gait,false)
                    if fitted:
                        var hem_usec: int = secondary_collision.hoodie_hem_last_usec
                        hem_time_total += hem_usec
                        hem_time_max = maxi(hem_time_max,hem_usec)
                        hem_peak_offset = maxf(hem_peak_offset,float(secondary_collision.hoodie_hem_peak_offset))
                    if frame<12:continue
                    for side in ["left","right"]:
                        if fitted:
                            var correction := Vector2(float(secondary_collision.hoodie_arm_offset[side]),float(secondary_collision.fitted_elbow_offset[side]))
                            if last_correction.has(side):
                                var step: Vector2 = correction-Vector2(last_correction[side])
                                peak_step = peak_step.max(step.abs())
                                if last_step.has(side):
                                    var previous: Vector2 = last_step[side]
                                    # A reversal of correction direction, not
                                    # natural animation motion, signals twitch.
                                    if step.x*previous.x<0.0:
                                        peak_reversal.x = maxf(peak_reversal.x,minf(absf(step.x),absf(previous.x)))
                                    if step.y*previous.y<0.0:
                                        peak_reversal.y = maxf(peak_reversal.y,minf(absf(step.y),absf(previous.y)))
                                last_step[side] = step
                            last_correction[side] = correction
                        var upper: int = retargeter.target_keys[side+"UpperArm"]
                        var lower: int = retargeter.target_keys[side+"LowerArm"]
                        var axis := retargeter.target_basis*(retargeter.target.get_bone_global_pose(lower).origin-retargeter.target.get_bone_global_pose(upper).origin)
                        var angle := rad_to_deg(atan2(axis.x*float(natural_gait.arm_sides[side]),maxf(0.001,-axis.y)))
                        min_angle = minf(min_angle,angle)
                        max_angle = maxf(max_angle,angle)
                if fitted:
                    var hem_mean := float(hem_time_total)/36.0
                    print("WARDROBE_HEM_TIMING ",bottom_id," ",state_name," mean_us=",hem_mean," max_us=",hem_time_max," peak_offset_m=",hem_peak_offset)
                    # Build 98 passed collision checks at ~9 ms every
                    # frame, but the user reported severe gameplay lag.
                    # Require a substantial reduction on the CI runner.
                    if hem_mean>2500.0 or hem_time_max>12000:
                        push_error("Fitted hoodie contact exceeds runtime budget")
                        get_tree().quit(1)
                        return
                    print("WARDROBE_ARM_STABILITY ",bottom_id," ",state_name," peak_step_deg=",peak_step*180.0/PI," reversal_deg=",peak_reversal*180.0/PI)
                    if peak_step.x>deg_to_rad(2.01) or peak_step.y>deg_to_rad(3.01) or peak_reversal.x>deg_to_rad(1.5) or peak_reversal.y>deg_to_rad(2.0):
                        push_error("Fitted outfit arm correction is discontinuous or oscillating")
                        get_tree().quit(1)
                        return
                print("WARDROBE_ANIMATED ",top_id,"/",bottom_id," ",state_name," min=",min_angle," max=",max_angle)
                if min_angle < (16.0 if state_name == "idle" else 10.0) or max_angle > 32.0:
                    push_error("Outfit arm clearance regression: "+top_id+"/"+bottom_id+" "+state_name)
                    get_tree().quit(1)
                    return
    wardrobe.restore({})
    secondary_collision.set_outfit("original","original")
    wardrobe.choose("top","hoodie")
    wardrobe.choose("bottom","trousers")
    var full_hoodie: MeshInstance3D = wardrobe.variants["tophoodie"]
    var hoodie_transform := full_hoodie.transform
    var hoodie_mesh := full_hoodie.mesh
    var open_mesh := wardrobe.open_hoodie.mesh
    # Godot may compact/reorder imported vertex arrays after dropping
    # unused cap vertices. Compare indexed faces by position instead.
    var original_faces := hoodie_mesh.get_faces()
    var open_faces := open_mesh.get_faces()
    if original_faces.size() - open_faces.size() != 84:
        push_error("Open hoodie must remove exactly 28 hidden cap faces")
        get_tree().quit(1)
        return
    # The fitted torso deliberately changes below y=1.38. Only the
    # unaffected collar/upper shoulder region should match exactly.
    # Compare protected source faces against the complete candidate
    # multiset so movement across a region boundary cannot hide a loss.
    var protected_faces: Dictionary = {}
    var protected_count := 0
    for i in range(0,original_faces.size(),3):
        if minf(original_faces[i].y,minf(original_faces[i+1].y,original_faces[i+2].y)) > 1.38 and maxf(absf(original_faces[i].x),maxf(absf(original_faces[i+1].x),absf(original_faces[i+2].x)))<.22:
            var key := wardrobe_face_key(original_faces[i],original_faces[i+1],original_faces[i+2])
            protected_faces[key] = int(protected_faces.get(key,0))+1
            protected_count += 1
    for i in range(0,open_faces.size(),3):
        var key := wardrobe_face_key(open_faces[i],open_faces[i+1],open_faces[i+2])
        if int(protected_faces.get(key,0)) > 0:
            protected_faces[key] = int(protected_faces[key])-1
    if protected_count == 0:
        push_error("Hoodie protected collar region has no test faces")
        get_tree().quit(1)
        return
    for key in protected_faces:
        if int(protected_faces[key]) != 0:
            push_error("Protected hoodie collar/shoulder exterior changed")
            get_tree().quit(1)
            return
    print("WARDROBE_PROTECTED_HOODIE_PASS faces=",protected_count)
    var source_skirt: MeshInstance3D = wardrobe.originals["bottom"][0]["node"]
    for skirt_id in ["original","uniform"]:
        var source_faces := source_skirt.mesh.get_faces()
        var fitted_faces: PackedVector3Array = wardrobe.layered_skirts[skirt_id].mesh.get_faces()
        if source_faces != fitted_faces:
            push_error("Original skirt geometry changed in hoodie outfit")
            get_tree().quit(1)
            return
    print("WARDROBE_ORIGINAL_SKIRT_FIDELITY PASS")
    if wardrobe.open_hoodie.skin == null or wardrobe.open_hoodie.get_node_or_null(wardrobe.open_hoodie.skeleton) != retargeter.target:
        push_error("Open hoodie must use the original skeleton")
        get_tree().quit(1)
        return
    for skirt_id in ["original","uniform"]:
        wardrobe.choose("bottom",skirt_id)
        if full_hoodie.visible or not wardrobe.open_hoodie.visible or full_hoodie.mesh != hoodie_mesh or not wardrobe.open_hoodie.transform.is_equal_approx(hoodie_transform) or not wardrobe.consistent():
            push_error("Hoodie changed when selecting inner skirt")
            get_tree().quit(1)
            return
    wardrobe.restore({})
    secondary_collision.set_outfit("original","original")
    print("WARDROBE_OUTER_HOODIE_PASS")
    print("WARDROBE_FIT_SMOKE_PASS")
    # Verify directions classify distinctly and authored clips actually
    # animate the target's thigh. No rendering-dependent assertions.
    var smoke_thigh: int = retargeter.target_keys["leftUpperLeg"]
    var back_clip: StringName = direction_clips["bwd"]
    directional_animator.play(back_clip)
    directional_animator.advance(0.0)
    directional_rig.apply_pose()
    var backward_before := retargeter.target.get_bone_pose_rotation(smoke_thigh)
    directional_animator.advance(0.25)
    directional_rig.apply_pose()
    if backward_before.angle_to(retargeter.target.get_bone_pose_rotation(smoke_thigh)) < 0.01 or gait_suffix(Vector3(0, 0, -1)) != "bwd" or gait_suffix(Vector3(1, 0, 0)) not in ["l", "r"]:
        push_error("Directional locomotion retarget regression")
        get_tree().quit(1)
        return
    # Every heading, including directly behind the player, turns by the
    # shorter arc without the old rear-sector discontinuity.
    var turn := smooth_travel_turn(deg_to_rad(179.0), deg_to_rad(-179.0), 1.0 / 60.0)
    var turn_step := angle_difference(deg_to_rad(179.0), turn)
    if turn_step <= 0.0 or turn_step > deg_to_rad(2.0) or absf(angle_difference(travel_yaw(Vector3.RIGHT), PI * 0.5)) > 0.001 or absf(angle_difference(travel_yaw(Vector3.BACK), 0.0)) > 0.001 or absf(angle_difference(travel_yaw(Vector3.FORWARD), PI)) > 0.001:
        push_error("Shortest-arc travel turning regression")
        get_tree().quit(1)
        return
    # Sample the actual forward clip after the arm constraint. Both arms
    # must retain visible sagittal motion instead of a static A-pose.
    animator.play(walk)
    animator.advance(0.0)
    var arm_min := {"left": INF, "right": INF}
    var arm_max := {"left": -INF, "right": -INF}
    var walk_abduction := 0.0
    var walk_forearm_angle := 0.0
    for frame in range(120):
        animator.advance(animator.get_animation(walk).length / 60.0)
        retargeter.apply_pose()
        # Match the gameplay pose pipeline and the clip preparation.
        natural_gait.limit_torso(1.0)
        natural_gait.keep_arms_clear(1.0 / 60.0, SPEED, false, "walk", animator.current_animation_position / animator.get_animation(walk).length)
        secondary_collision.tick(1.0 / 60.0, natural_gait, false)
        if frame >= 60:
            for side in ["left", "right"]:
                var arm: int = retargeter.target_keys[side + "UpperArm"]
                var elbow: int = retargeter.target_keys[side + "LowerArm"]
                var axis := retargeter.target_basis * (retargeter.target.get_bone_global_pose(elbow).origin - retargeter.target.get_bone_global_pose(arm).origin)
                var swing := atan2(axis.z, -axis.y)
                var wrist_bone: int = retargeter.target_keys[side + "Hand"]
                var forearm := retargeter.target_basis * (retargeter.target.get_bone_global_pose(wrist_bone).origin - retargeter.target.get_bone_global_pose(elbow).origin)
                walk_abduction = maxf(walk_abduction, rad_to_deg(atan2(absf(axis.x), maxf(0.001, -axis.y))))
                walk_forearm_angle = maxf(walk_forearm_angle, rad_to_deg(atan2(absf(forearm.x), maxf(0.001, -forearm.y))))
                arm_min[side] = minf(float(arm_min[side]), swing)
                arm_max[side] = maxf(float(arm_max[side]), swing)
    print("WALK_ARM_ENVELOPE upper=", walk_abduction, " forearm=", walk_forearm_angle)
    if walk_abduction > 30.0 or walk_forearm_angle > 30.0:
        push_error("Walking arms spread outside relaxed envelope")
        get_tree().quit(1)
        return
    for side in ["left", "right"]:
        var range_degrees := rad_to_deg(float(arm_max[side]) - float(arm_min[side]))
        print("ARM_SWING ", side, " degrees=", range_degrees)
        if range_degrees < 12.0:
            push_error("Arm motion is too stiff: " + side)
            get_tree().quit(1)
            return
    if carry_reverse_mode(-0.2, false) or not carry_reverse_mode(-0.8, false) or not carry_reverse_mode(-0.2, true) or carry_reverse_mode(0.8, true):
        push_error("Carry forward/backward hysteresis regression")
        get_tree().quit(1)
        return
    if natural_gait.hand_frames.size() != 2 or natural_gait.hand_points("left").size() < 5 or natural_gait.hand_points("right").size() < 5:
        push_error("Anatomical hand rig failed to initialize")
        get_tree().quit(1)
        return
    # Check free-hand local FK stability across a full idle cycle and
    # ensure the carrying layer does not replace the aiming arm.
    animator.play(idle)
    animator.advance(0.0)
    var idle_wrist_max := 0.0
    var idle_overlap := 0.0
    var idle_compression := 0.0
    var idle_abduction := 0.0
    var idle_min_abduction := 90.0
    var idle_max_step := 0.0
    var idle_previous: Dictionary = {}
    for frame in range(120):
        animator.advance(1.0 / 60.0)
        retargeter.apply_pose()
        natural_gait.limit_torso(0.0)
        natural_gait.keep_arms_clear(1.0 / 60.0, 0.0, false, "idle", animator.current_animation_position / animator.get_animation(idle).length)
        secondary_collision.tick(1.0 / 60.0, natural_gait, false)
        if frame >= 60:
            idle_compression = maxf(idle_compression, secondary_collision.last_contact_compression)
            idle_overlap = maxf(idle_overlap, secondary_collision.last_contact_overlap)
            for side in ["left", "right"]:
                var hand: int = retargeter.target_keys[side + "Hand"]
                var neutral: Quaternion = natural_gait.idle_neutral[hand]
                idle_wrist_max = maxf(idle_wrist_max, rad_to_deg(neutral.angle_to(retargeter.target.get_bone_pose_rotation(hand))))
                var upper: int = retargeter.target_keys[side + "UpperArm"]
                var lower: int = retargeter.target_keys[side + "LowerArm"]
                var axis := retargeter.target_basis * (retargeter.target.get_bone_global_pose(lower).origin - retargeter.target.get_bone_global_pose(upper).origin)
                var signed_abduction := rad_to_deg(atan2(axis.x * float(natural_gait.arm_sides[side]), maxf(0.001, -axis.y)))
                idle_abduction = maxf(idle_abduction, signed_abduction)
                idle_min_abduction = minf(idle_min_abduction, signed_abduction)
                for bone in [upper, lower, hand]:
                    var pose := retargeter.target.get_bone_global_pose(bone).basis.get_rotation_quaternion()
                    if idle_previous.has(bone):
                        var previous: Quaternion = idle_previous[bone]
                        idle_max_step = maxf(idle_max_step, rad_to_deg(previous.angle_to(pose)))
                    idle_previous[bone] = pose
    print("FK_IDLE wrist_deviation=", idle_wrist_max, " deformed_clearance_overlap=", idle_overlap, " skirt_compression=", idle_compression, " abduction=", idle_abduction, " min_abduction=", idle_min_abduction, " max_frame_step=", idle_max_step)
    if idle_max_step > 5.0:
        push_error("Idle arm animation has a discontinuous frame step")
        get_tree().quit(1)
        return
    if idle_min_abduction < 5.0 or idle_abduction > 30.0:
        push_error("Idle elbow leaves relaxed outward shoulder envelope")
        get_tree().quit(1)
        return
    if natural_gait.arm_clips.size() != 3 or secondary_collision.skirt_samples.is_empty() or idle_overlap > 0.025:
        push_error("Prepared idle arm layer missing or exceeds skirt clearance")
        get_tree().quit(1)
        return
    if idle_wrist_max > 12.1:
        push_error("Idle wrist exceeded local retarget limit")
        get_tree().quit(1)
        return
    var fk_test_right_arm: int = retargeter.target_keys["rightUpperArm"]
    var right_before := retargeter.target.get_bone_pose_rotation(fk_test_right_arm)
    natural_gait.keep_arms_clear(1.0 / 60.0, 0.0, true)
    if right_before.angle_to(retargeter.target.get_bone_pose_rotation(fk_test_right_arm)) > 0.001:
        push_error("Free-arm layer modified carrying arm")
        get_tree().quit(1)
        return
    print("DIRECTIONAL_SMOKE_PASS")
    var prop_wait := 0
    while not household.placement_complete and prop_wait < 120:
        await get_tree().physics_frame
        prop_wait += 1
    if household.items.size() != household.definition_count():
        push_error("Household prop placement failed")
        get_tree().quit(1)
        return
    var generated_refrigerator := household.get_node_or_null("generated_refrigerator_00") as RigidBody3D
    if generated_refrigerator == null or generated_refrigerator.get_meta("clearance", 0.0) < 1.0:
        push_error("The generated refrigerator was not placed with the one-metre policy")
        get_tree().quit(1)
        return
    var generated_dims: Vector3 = generated_refrigerator.get_meta("dimensions")
    var expanded := AABB(generated_refrigerator.global_position - generated_dims * 0.5, generated_dims).grow(1.0)
    for other in household.items:
        if other == generated_refrigerator:
            continue
        var other_dims: Vector3 = other.get_meta("dimensions")
        if expanded.intersects(AABB(other.global_position - other_dims * 0.5, other_dims)):
            push_error("Generated refrigerator is within one metre of another prop")
            get_tree().quit(1)
            return
    if not household.clear_at(generated_refrigerator, generated_refrigerator.global_position, Basis.IDENTITY, 1.0):
        push_error("Generated refrigerator lacks one metre of static clearance")
        get_tree().quit(1)
        return
    print("GENERATED_REFRIGERATOR_CLEARANCE_PASS")
    # Untouched items must actually remain at the placed floor locations,
    # not merely exist at the instant the initialization test runs.
    if natural_gait.feet.size() != 2:
        push_error("Gait foot contacts missing")
        get_tree().quit(1)
        return
    var initial_prop_positions: Array[Vector3] = []
    for item in household.items:
        initial_prop_positions.append(item.global_position)
    for i in range(120):
        await get_tree().physics_frame
    for i in range(household.items.size()):
        var item: RigidBody3D = household.items[i]
        if not item.freeze or item.global_position.distance_to(initial_prop_positions[i]) > 0.01 or household.needs_recovery(item):
            push_error("Untouched household prop drifted or escaped")
            get_tree().quit(1)
            return
    # Force an invalid old position and verify recovery returns it to the
    # playable floor without moving or deleting other items.
    var lost: RigidBody3D = household.items[-1]
    lost.global_position = Vector3(3736, -20, 0)
    for i in range(12):
        await get_tree().physics_frame
    if household.needs_recovery(lost) or bool(lost.get_meta("recovering", false)) or not lost.visible or not lost.freeze or lost.collision_layer != HouseholdProps.PROP_LAYER:
        push_error("Escaped prop recovery failed")
        get_tree().quit(1)
        return
    var test_prop: RigidBody3D = household.items[0]
    var fridge := test_prop.get_node_or_null("InteractiveFridge") as Node3D
    if fridge == null or fridge.panels.size() != 2:
        push_error("Refrigerator hinges missing")
        get_tree().quit(1)
        return
    # Isolate the fridge to exercise actual ray picking and both hinge
    # colliders without relying on a particular facility layout.
    set_physics_process(false)
    var saved_fridge_transform := test_prop.global_transform
    test_prop.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 23, 0))
    await get_tree().physics_frame
    await get_tree().physics_frame
    for panel in fridge.panels:
        var origin: Vector3 = test_prop.to_global(panel.position + Vector3(-0.25, 0, 1.0))
        var finish: Vector3 = origin - Vector3(0, 0, 2.0)
        var ray := PhysicsRayQueryParameters3D.create(origin, finish, HouseholdProps.PROP_LAYER)
        var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
        if hit.is_empty() or household.panel_from_hit(test_prop, hit) != panel:
            push_error("Independent refrigerator door ray selection failed")
            get_tree().quit(1)
            return
    fridge.panels[0].toggle()
    for i in range(65):
        fridge.step(1.0 / 60.0)
        await get_tree().physics_frame
    if fridge.panels[0].angle < 1.6 or not is_zero_approx(fridge.panels[1].angle):
        push_error("Fridge door did not open independently")
        get_tree().quit(1)
        return
    fridge.panels[1].toggle()
    for i in range(65):
        fridge.step(1.0 / 60.0)
        await get_tree().physics_frame
    fridge.panels[0].toggle()
    for i in range(65):
        fridge.step(1.0 / 60.0)
        await get_tree().physics_frame
    if not is_zero_approx(fridge.panels[0].angle) or fridge.panels[1].angle < 1.6:
        push_error("Fridge door close affected the freezer")
        get_tree().quit(1)
        return
    # The visible hinge pins are fixed to the cabinet, and the rotating
    # center knuckles remain coaxial with them even at full opening.
    for panel in fridge.panels:
        var fixed_mount := fridge.get_node(panel.panel_id.capitalize() + "CabinetHinges") as Node3D
        var moving_mount := panel.get_node("DoorHinges") as Node3D
        for index in range(2):
            var pin := fixed_mount.get_node("Pin%d" % index) as MeshInstance3D
            var knuckle := moving_mount.get_node("MovingKnuckle%d" % index) as MeshInstance3D
            if pin.global_position.distance_to(knuckle.global_position) > 0.001:
                push_error("Refrigerator hinge hardware detached")
                get_tree().quit(1)
                return
    # Verify the opaque fixed seam spans both door edges.
    var seam := fridge.get_node("CenterSeamSeal") as MeshInstance3D
    var seam_height := (seam.mesh as BoxMesh).size.y
    if seam_height < 0.02:
        push_error("Refrigerator door seam is not sealed")
        get_tree().quit(1)
        return
    var hinge_state: Dictionary = fridge.snapshot()
    if float(hinge_state.get("freezer", 0.0)) < 1.6:
        push_error("Refrigerator hinge state not captured")
        get_tree().quit(1)
        return
    fridge.reset()
    var cargo: RigidBody3D = household.items[2]
    var cargo_original := cargo.global_transform
    var lower_volume: AABB = fridge.storage.compartments["fridge"]["volume"]
    var cargo_dimensions: Vector3 = cargo.get_meta("dimensions")
    # Place cargo with the door open and the cabinet stationary. Include
    # a realistic 6 mm floor contact offset (the old inset rejected it).
    fridge.panels[0].apply_angle(1.7)
    var cargo_local := Transform3D(Basis.IDENTITY, Vector3(0, lower_volume.position.y + cargo_dimensions.y * 0.5 - 0.006, lower_volume.get_center().z))
    cargo.freeze = true
    cargo.global_transform = test_prop.global_transform * cargo_local
    await get_tree().physics_frame
    if cargo.has_meta("storage_owner"):
        push_error("Open compartment secured cargo prematurely")
        get_tree().quit(1)
        return
    # A moving, held item must also be captured if enclosed at closure.
    household.grab(cargo)
    cargo.freeze = true
    cargo.linear_velocity = Vector3(0.25, 0.0, 0.0)
    var stationary_pose := test_prop.global_transform
    fridge.panels[0].toggle()
    for i in range(65):
        fridge.step(1.0 / 60.0)
        if fridge.panels[0].angle > 0.005 and cargo.has_meta("storage_owner"):
            push_error("Cargo secured before door fully closed")
            get_tree().quit(1)
            return
        await get_tree().physics_frame
    if not test_prop.global_transform.is_equal_approx(stationary_pose) or not cargo.has_meta("storage_owner") or cargo.collision_layer != 0 or not cargo.freeze or not is_zero_approx(cargo.gravity_scale) or is_instance_valid(household.held):
        push_error("Stationary container did not secure moving/held cargo on closure")
        get_tree().quit(1)
        return
    test_prop.global_transform = Transform3D(Basis(Vector3.UP, 0.65), Vector3(1, 23, 0))
    if cargo.get_parent() != fridge.storage or cargo.process_mode != Node.PROCESS_MODE_DISABLED or not cargo.global_transform.is_equal_approx(test_prop.global_transform * cargo_local):
        push_error("Stored item did not follow container transform")
        get_tree().quit(1)
        return
    if not household.stored_outline.meshes.has(cargo) or household.stored_outline.meshes.has(test_prop):
        push_error("Outline must highlight stored cargo, not the container")
        get_tree().quit(1)
        return
    var cargo_record: Dictionary = fridge.storage.serialize_item(cargo)
    if str(cargo_record.get("slot", "")) != "fridge":
        push_error("Stored item save record missing compartment")
        get_tree().quit(1)
        return
    fridge.panels[1].apply_angle(1.7)
    if not cargo.has_meta("storage_owner"):
        push_error("Opening freezer released refrigerator contents")
        get_tree().quit(1)
        return
    fridge.panels[0].apply_angle(1.7)
    if cargo.has_meta("storage_owner") or cargo.get_parent() != household or cargo.process_mode == Node.PROCESS_MODE_DISABLED or cargo.freeze or not is_equal_approx(cargo.gravity_scale, 1.0):
        push_error("Opening refrigerator did not release cargo physics")
        get_tree().quit(1)
        return
    cargo.freeze = true
    cargo.global_transform = cargo_original
    if household.stored_outline.meshes.has(cargo):
        push_error("Removed cargo retained its stored-item outline")
        get_tree().quit(1)
        return
    cargo.linear_velocity = Vector3.ZERO
    cargo.angular_velocity = Vector3.ZERO
    fridge.reset()
    # Test a fixed obstruction with a real floor beneath the dynamic
    # refrigerator. A hinge reaction must move it without cancelling its goal.
    var hinge_probe: Node3D = fridge.panels[0]
    var fridge_dimensions: Vector3 = test_prop.get_meta("dimensions")
    var reaction_floor := wall(world, test_prop.global_position - Vector3.UP * (fridge_dimensions.y * 0.5 + 0.11), Vector3(8, 0.2, 8))
    var swing_point: Vector3 = hinge_probe.to_global(Basis(Vector3.UP, 0.45) * hinge_probe.local_box)
    var hinge_wall := wall(world, swing_point + Vector3(0, 0, 0.04), Vector3(0.12, 0.24, 0.12))
    await get_tree().physics_frame
    await get_tree().physics_frame
    var before_push := test_prop.global_position
    hinge_probe.toggle()
    for i in range(180):
        fridge.step(1.0 / 60.0)
        await get_tree().physics_frame
        if not hinge_probe.busy:
            break
    if hinge_probe.goal < 1.6 or test_prop.freeze or test_prop.global_position.distance_to(before_push) < 0.005:
        push_error("Obstructed hinge cancelled or failed to apply cabinet reaction")
        get_tree().quit(1)
        return
    hinge_wall.queue_free()
    reaction_floor.queue_free()
    test_prop.freeze = true
    test_prop.linear_velocity = Vector3.ZERO
    test_prop.angular_velocity = Vector3.ZERO
    fridge.reset()
    # Face-down regression: the floor must generate an upward reaction
    # with a torque, rather than the previous horizontal-only displacement.
    var face_fixture := Vector3(0, 26, 0)
    var face_floor := wall(world, face_fixture - Vector3.UP * 0.10, Vector3(10, 0.2, 10))
    test_prop.global_transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), face_fixture + Vector3.UP * (fridge_dimensions.z * 0.5 + 0.008))
    await get_tree().physics_frame
    await get_tree().physics_frame
    var face_start := test_prop.global_transform
    hinge_probe.toggle()
    var max_lift := 0.0
    var max_tilt := 0.0
    var paused_ticks := 0
    var previous_angle: float = hinge_probe.angle
    var elapsed_ticks := 0
    for i in range(120):
        fridge.step(1.0 / 60.0)
        elapsed_ticks += 1
        if absf(float(hinge_probe.angle) - previous_angle) < 0.0001 and hinge_probe.busy:
            paused_ticks += 1
        previous_angle = hinge_probe.angle
        await get_tree().physics_frame
        max_lift = maxf(max_lift, test_prop.global_position.y - face_start.origin.y)
        max_tilt = maxf(max_tilt, face_start.basis.get_rotation_quaternion().angle_to(test_prop.global_transform.basis.get_rotation_quaternion()))
        if not hinge_probe.busy:
            break
    print("HINGE_FACE_DOWN ticks=", elapsed_ticks, " paused=", paused_ticks, " lift=", max_lift, " tilt=", max_tilt)
    # A free door needs 53 ticks at 60 Hz. Allow a small tolerance for
    # transient solver contacts, but reject the old push/wait behavior.
    if hinge_probe.busy or hinge_probe.angle < 1.82 or test_prop.freeze or max_lift < 0.008 or max_tilt < 0.015 or elapsed_ticks > 63 or paused_ticks > 10:
        push_error("Face-down hinge failed continuous opening: ticks=%d pauses=%d lift=%f tilt=%f" % [elapsed_ticks, paused_ticks, max_lift, max_tilt])
        get_tree().quit(1)
        return
    face_floor.queue_free()
    test_prop.freeze = true
    test_prop.linear_velocity = Vector3.ZERO
    test_prop.angular_velocity = Vector3.ZERO
    fridge.reset()
    test_prop.global_transform = saved_fridge_transform
    await get_tree().physics_frame
    await get_tree().physics_frame
    set_physics_process(true)
    household.grab(test_prop)
    if test_prop.freeze or not is_zero_approx(test_prop.gravity_scale):
        push_error("Grab did not disable gravity")
        get_tree().quit(1)
        return
    var right_arm: int = retargeter.target_keys["rightUpperArm"]
    var left_arm: int = retargeter.target_keys["leftUpperArm"]
    var shoulder_center := (retargeter.target.get_bone_global_pose(right_arm).origin + retargeter.target.get_bone_global_pose(left_arm).origin) * 0.5
    var left_axis := (retargeter.target_basis * (retargeter.target.get_bone_global_rest(left_arm).origin - retargeter.target.get_bone_global_rest(right_arm).origin)).normalized()
    var forward_axis := retargeter.target_basis.inverse() * Vector3.BACK
    var center_goal := retargeter.target.to_global(shoulder_center + forward_axis)
    var left_goal := retargeter.target.to_global(shoulder_center + forward_axis + retargeter.target_basis.inverse() * left_axis)
    var right_goal := retargeter.target.to_global(shoulder_center + forward_axis - retargeter.target_basis.inverse() * left_axis)
    if retargeter.carry_hand(left_goal, "right") != "left" or retargeter.carry_hand(right_goal, "left") != "right" or retargeter.carry_hand(center_goal, "left") != "left" or retargeter.carry_hand(center_goal, "right") != "right":
        push_error("Carry hand switch or center hysteresis failed")
        get_tree().quit(1)
        return
    for side in ["left", "right"]:
        var aimed_bone: int = retargeter.target_keys[side + "UpperArm"]
        var free_bone: int = right_arm if side == "left" else left_arm
        var arm_before := retargeter.target.get_bone_pose_rotation(aimed_bone)
        var free_before := retargeter.target.get_bone_pose_rotation(free_bone)
        retargeter.apply_force_pose(left_goal if side == "left" else right_goal, 1.0, side)
        if arm_before.angle_to(retargeter.target.get_bone_pose_rotation(aimed_bone)) < 0.01 or free_before.angle_to(retargeter.target.get_bone_pose_rotation(free_bone)) > 0.001:
            push_error("Side-specific grab pose failed: " + side)
            get_tree().quit(1)
            return
    print("CARRY_HAND_SWITCH_PASS")
    var original_prop_position := test_prop.global_position
    var original_prop_rotation := test_prop.rotation
    test_prop.linear_velocity = Vector3.ZERO
    household.pull_toward(original_prop_position + Vector3.UP * 2.0, 1.0 / 60.0)
    if not test_prop.global_position.is_equal_approx(original_prop_position) or test_prop.linear_velocity.length() > 0.81:
        push_error("Grab teleported or exceeded the pull acceleration limit")
        get_tree().quit(1)
        return
    test_prop.linear_velocity = Vector3(2, 1, 0)
    household.drop()
    if test_prop.freeze or not is_equal_approx(test_prop.gravity_scale, 1.0) or not test_prop.linear_velocity.is_equal_approx(Vector3(2, 1, 0)):
        push_error("Drop did not restore gravity and momentum")
        get_tree().quit(1)
        return
    test_prop.linear_velocity = Vector3.ZERO
    # Exercise the actual dynamic grab solver against a test floor and wall,
    # isolated from the facility and the camera-driven main physics loop.
    set_physics_process(false)
    var pull_fixture := Node3D.new()
    world.add_child(pull_fixture)
    pull_fixture.position = Vector3(0, 24, 0)
    wall(pull_fixture, Vector3(0, -0.2, 0), Vector3(8, 0.4, 8))
    wall(pull_fixture, Vector3(2.0, 2.0, 0), Vector3(0.2, 4, 8))
    var size: Vector3 = test_prop.get_meta("dimensions")
    test_prop.freeze = true
    test_prop.rotation = Vector3.ZERO
    test_prop.global_position = pull_fixture.global_position + Vector3(0, size.y * 0.5 + 0.15, 0)
    await get_tree().physics_frame
    await get_tree().physics_frame
    household.grab(test_prop)
    for i in range(60):
        household.pull_toward(pull_fixture.global_position + Vector3(4, -2, 0), 1.0 / 60.0)
        await get_tree().physics_frame
    var local_prop := pull_fixture.to_local(test_prop.global_position)
    if local_prop.y < size.y * 0.5 - 0.035 or local_prop.x > 1.9 - size.x * 0.5 + 0.035:
        push_error("Grab penetrated a solid floor or wall")
        get_tree().quit(1)
        return
    household.drop()
    test_prop.freeze = true
    test_prop.global_position = original_prop_position
    test_prop.rotation = original_prop_rotation
    test_prop.linear_velocity = Vector3.ZERO
    test_prop.angular_velocity = Vector3.ZERO
    pull_fixture.queue_free()
    await get_tree().physics_frame
    test_prop.freeze = false
    set_physics_process(true)
    var thigh: int = retargeter.target_keys["leftUpperLeg"]
    animator.play(walk)
    animator.advance(0.0)
    retargeter.apply_pose()
    var pose_before: Quaternion = retargeter.target.get_bone_pose_rotation(thigh)
    animator.advance(0.23)
    retargeter.apply_pose()
    var pose_after: Quaternion = retargeter.target.get_bone_pose_rotation(thigh)
    if pose_before.angle_to(pose_after) < 0.01:
        push_error("Shino walking animation did not move the mapped thigh")
        get_tree().quit(1)
        return
    animator.play(idle)
    for door in doors:
        if named_animation(door["player"], "open") == &"" or named_animation(door["player"], "close") == &"":
            push_error("Door clips missing")
            get_tree().quit(1)
            return
    var saved := Saves.read_slot(str(initial["id"]))
    if saved.is_empty() or saved["position"].size() != 3:
        push_error("Save round trip failed")
        get_tree().quit(1)
        return
    var second := Saves.new_slot()
    if second["id"] == initial["id"] or not Saves.write_slot(second) or Saves.read_slot(str(second["id"])).is_empty() or Saves.read_slot(str(initial["id"])).is_empty():
        push_error("Independent save slots failed")
        get_tree().quit(1)
        return
    nearby = 0
    use_nearby()
    var elapsed := 0.0
    while doors[0]["busy"] and elapsed < 10:
        await get_tree().process_frame
        elapsed += get_process_delta_time()
    if not doors[0]["open"] or not Saves.read_slot(str(initial["id"])).get("doors", {}).get("unit_00", false):
        push_error("Door interaction or persistence failed")
        get_tree().quit(1)
        return
    # The new roll-up row must be separate, non-overlapping, and interactive.
    if rollup_units.size() != 4:
        push_error("Separate roll-up row count mismatch")
        get_tree().quit(1)
        return
    for i in range(rollup_units.size()):
        var row_unit: Node3D = rollup_units[i]
        if row_unit.position.x < 5.0 or row_unit.position.distance_to(rollup_unit.position) < 3.2:
            push_error("Roll-up row was not separated from the existing units")
            get_tree().quit(1)
            return
        if i > 0 and absf(row_unit.position.z - rollup_units[i - 1].position.z) < 3.0:
            push_error("Adjacent roll-up row units overlap")
            get_tree().quit(1)
            return
        if not doors.any(func(door: Dictionary) -> bool: return door["id"] == row_unit.name and door["node"] == row_unit):
            push_error("Roll-up row door missing from interaction registry")
            get_tree().quit(1)
            return
    # Exercise the new door through the same interaction and save pipeline.
    var roll_index := -1
    for i in range(doors.size()):
        if doors[i]["id"] == "rollup_00":
            roll_index = i
            break
    if roll_index < 0:
        push_error("Roll-up prototype not registered")
        get_tree().quit(1)
        return
    nearby = roll_index
    use_nearby()
    elapsed = 0.0
    var observed_partial := false
    while doors[roll_index]["busy"] and elapsed < 10.0:
        await get_tree().physics_frame
        elapsed += get_physics_process_delta_time()
        if rollup_unit.opening > 0.2 and rollup_unit.opening < 0.6:
            var physical_bottom: float = rollup_unit.blocker.position.y - rollup_unit.blocker_shape.size.y * 0.5
            if absf(physical_bottom - rollup_unit.bottom_edge) > 0.002 or rollup_unit.blocker.collision_layer != 1:
                push_error("Rising curtain collider does not follow the bar")
                get_tree().quit(1)
                return
            observed_partial = true
    if not observed_partial or rollup_unit.blocker.collision_layer != 0:
        push_error("Door collision did not clear during opening")
        get_tree().quit(1)
        return
    if not doors[roll_index]["open"] or not Saves.read_slot(str(initial["id"])).get("doors", {}).get("rollup_00", false):
        push_error("Roll-up door interaction or persistence failed")
        get_tree().quit(1)
        return
    if not is_equal_approx(rollup_unit.opening, 1.0) or not is_equal_approx(rollup_unit.unit_height, reference_unit_height):
        push_error("Roll-up door travel or height mismatch")
        get_tree().quit(1)
        return
    for slat in rollup_unit.slats:
        if slat.position.y < rollup_unit.clear_height - 0.01 or slat.position.y > rollup_unit.unit_height:
            push_error("Rolled curtain outside headroom")
            get_tree().quit(1)
            return
    # Start closing while the actual player stands directly in the doorway.
    var original_player_position := player.global_position
    player.global_position = rollup_unit.to_global(Vector3(0.0, 0.03, 1.43))
    player.velocity = Vector3.ZERO
    await get_tree().physics_frame
    await get_tree().physics_frame
    nearby = roll_index
    use_nearby()
    elapsed = 0.0
    while doors[roll_index]["busy"] and elapsed < 10.0:
        await get_tree().physics_frame
        elapsed += get_physics_process_delta_time()
    var pushed_position: Vector3 = rollup_unit.to_local(player.global_position)
    if absf(pushed_position.z - 1.42) < PLAYER_CAPSULE_RADIUS + 0.045:
        push_error("Closing curtain did not push player clear")
        get_tree().quit(1)
        return
    player.global_position = original_player_position
    player.velocity = Vector3.ZERO
    if doors[roll_index]["open"] or not is_zero_approx(rollup_unit.opening):
        push_error("Roll-up door close regression")
        get_tree().quit(1)
        return
    # Roof is the only shell piece reaching the exterior top plane.
    var roof_mesh := rollup_unit.get_node("Roof") as MeshInstance3D
    var roof_bottom := roof_mesh.position.y - (roof_mesh.mesh as BoxMesh).size.y * 0.5
    for piece_name in ["LeftWall", "RightWall", "BackWall", "FrontFascia"]:
        var piece := rollup_unit.get_node(piece_name) as MeshInstance3D
        var piece_top := piece.position.y + (piece.mesh as BoxMesh).size.y * 0.5
        if not is_equal_approx(piece_top, roof_bottom):
            push_error("Roll-up shell meets roof incorrectly: " + piece_name)
            get_tree().quit(1)
            return
    # Closed slats must overlap instead of leaving see-through seams.
    for i in range(rollup_unit.slats.size() - 1):
        var lower := rollup_unit.slats[i] as Node3D
        var upper := rollup_unit.slats[i + 1] as Node3D
        var lower_sheet := (lower.get_child(0) as MeshInstance3D).mesh as BoxMesh
        var upper_sheet := (upper.get_child(0) as MeshInstance3D).mesh as BoxMesh
        var lower_top := lower.position.y + lower_sheet.size.y * 0.5
        var upper_bottom := upper.position.y - upper_sheet.size.y * 0.5
        if lower_top <= upper_bottom:
            push_error("Closed roll-up curtain has a visible gap")
            get_tree().quit(1)
            return
    # Independent collision fixture above the facility: one ordinary stair
    # riser and one full wall. Exercise the same sweep used during gameplay.
    var fixture := Node3D.new()
    world.add_child(fixture)
    fixture.position = Vector3(0, 20, 0)
    wall(fixture, Vector3(0, -0.1, 0), Vector3(10, 0.2, 10))
    wall(fixture, Vector3(0.8, 0.10, 0), Vector3(0.6, 0.2, 2))
    wall(fixture, Vector3(-0.8, 0.75, 0), Vector3(0.6, 1.5, 2))
    var probe := CharacterBody3D.new()
    fixture.add_child(probe)
    var probe_collision := CollisionShape3D.new()
    var probe_capsule := CapsuleShape3D.new()
    probe_capsule.radius = 0.27
    probe_capsule.height = 1.65
    probe_collision.shape = probe_capsule
    probe_collision.position.y = 0.825
    probe.add_child(probe_collision)
    probe.position = Vector3(0.18, 0.003, 0)
    await get_tree().physics_frame
    await get_tree().physics_frame
    if not try_step_up(probe, Vector3(0.40, 0, 0)) or probe.position.y < 0.15:
        push_error("Stair step-up regression")
        get_tree().quit(1)
        return
    probe.position = Vector3(-0.18, 0.003, 0)
    if try_step_up(probe, Vector3(-0.40, 0, 0)):
        push_error("Step-up passed through a tall wall")
        get_tree().quit(1)
        return
    # Check that a step cannot move the capsule farther than the requested
    # horizontal displacement and that a compound top lip is also climbable.
    wall(fixture, Vector3(1.4, 0.22, 0), Vector3(0.6, 0.44, 2))
    probe.position = Vector3(0.84, 0.203, 0)
    await get_tree().physics_frame
    await get_tree().physics_frame
    if not try_step_up(probe, Vector3(0.40, 0, 0)) or probe.position.y < 0.38 or probe.position.x > 1.241:
        push_error("Top landing or horizontal step distance regression")
        get_tree().quit(1)
        return
    fixture.queue_free()
    # Isolated camera collision fixture: a floor and an obstruction behind
    # the target. This also tests the full unobstructed distance above it.
    var camera_fixture := Node3D.new()
    world.add_child(camera_fixture)
    camera_fixture.position = Vector3(0, 27, 0)
    wall(camera_fixture, Vector3(0, -0.1, 0), Vector3(8, 0.2, 8))
    var camera_wall := wall(camera_fixture, Vector3(0, 1.1, 1.4), Vector3(4, 3, 0.2))
    await get_tree().physics_frame
    await get_tree().physics_frame
    var pivot := camera_fixture.global_position + Vector3.UP * 1.1
    var down_distance := camera_clear_distance(pivot, Vector3.DOWN)
    var wall_distance := camera_clear_distance(pivot, Vector3.BACK)
    var up_distance := camera_clear_distance(pivot, Vector3.UP)
    if down_distance < 0.65 or down_distance > 1.0 or wall_distance < 0.85 or wall_distance > 1.2 or not is_equal_approx(up_distance, CAMERA_DISTANCE):
        push_error("Camera sweep failed floor/wall/open-space clearance")
        get_tree().quit(1)
        return
    camera_wall.queue_free()
    await get_tree().physics_frame
    await get_tree().physics_frame
    if not is_equal_approx(camera_clear_distance(pivot, Vector3.BACK), CAMERA_DISTANCE):
        push_error("Camera did not recover unobstructed radius")
        get_tree().quit(1)
        return
    camera_fixture.queue_free()
    var original_pitch := camera_pitch
    orbit_camera(Vector2(0, -10000))
    if not is_equal_approx(camera_pitch, -CAMERA_PITCH_LIMIT):
        push_error("Downward camera orbit range regression")
        get_tree().quit(1)
        return
    orbit_camera(Vector2(0, 20000))
    if not is_equal_approx(camera_pitch, CAMERA_PITCH_LIMIT):
        push_error("Upward camera orbit range regression")
        get_tree().quit(1)
        return
    camera_pitch = original_pitch
    var original_yaw := camera_yaw
    orbit_camera(Vector2(100, 50))
    if is_equal_approx(original_yaw, camera_yaw):
        push_error("Camera orbit regression")
        get_tree().quit(1)
        return
    update_camera(0.0)
    var orbit_direction := (camera.position - camera_target).normalized()
    if not is_equal_approx(camera.position.distance_to(camera_target), camera_clear_distance(camera_target, orbit_direction)):
        push_error("Camera collision-adjusted orbit radius regression")
        get_tree().quit(1)
        return
    save_game()
    if not is_equal_approx(float(Saves.read_slot(str(initial["id"])).get("camera_yaw", 99.0)), camera_yaw):
        push_error("Camera orientation persistence regression")
        get_tree().quit(1)
        return
    print("STORAGE_SMOKE_PASS")
    get_tree().quit()

# Real rendered pose capture, separate from headless smoke tests.
func _wardrobe_visual() -> void:
    if not await _wait_for_startup_assets():
        push_error("Visual test asset preparation did not complete")
        get_tree().quit(1)
        return
    start_game(Saves.new_slot())
    await get_tree().process_frame
    if not avatar_ready or wardrobe == null or not wardrobe.ready:
        get_tree().quit(1)
        return
    # Verify the complete navigation round trip in the scaled rendered viewport.
    if not await test_full_navigation(true) or not await test_full_navigation(false):
        get_tree().quit(1)
        return
    await test_escape()
    await test_navigation_pointer(pause_customize_button,false)
    await RenderingServer.frame_post_draw
    if not preview_active or not creator.is_visible_in_tree() or creator.stage.size.x<64 or creator.stage.size.y<64:
        push_error("Rendered customize button failed to open a visible viewport")
        get_tree().quit(1)
        return
    var capture := creator.stage.get_texture().get_image()
    if capture==null or capture.is_empty():
        push_error("Character creator rendered no preview")
        get_tree().quit(1)
        return
    var sample_bg := capture.get_pixel(2,2)
    var non_background := 0
    for y in range(0,capture.get_height(),8):
        for x in range(0,capture.get_width(),8):
            var pixel := capture.get_pixel(x,y)
            if Vector3(pixel.r-sample_bg.r,pixel.g-sample_bg.g,pixel.b-sample_bg.b).length()>.12:
                non_background+=1
    if non_background<15:
        push_error("Character creator preview is blank")
        get_tree().quit(1)
        return
    DirAccess.make_dir_recursive_absolute("/tmp/storage-wardrobe-visual")
    get_viewport().get_texture().get_image().save_png("/tmp/storage-wardrobe-visual/character-creator.png")
    print("CHARACTER_CREATOR_RENDER_PASS pixels=",non_background)
    await test_navigation_pointer(creator.back_button,false)
    await test_navigation_pointer(pause_resume_button,false)
    if pause_open or preview_active or get_tree().paused or visual.get_parent()!=player:
        push_error("Rendered navigation failed to return to gameplay")
        get_tree().quit(1)
        return
    set_physics_process(false)
    set_process(false)
    hud.hide()
    # Isolate the avatar from facility walls for every verification angle.
    for child in world.get_children():
        if child is Node3D and child != player and child != camera and not child is Light3D:
            (child as Node3D).hide()
    var output := "/tmp/storage-wardrobe-visual"
    DirAccess.make_dir_recursive_absolute(output)
    camera.fov = 37.0
    var focus := visual.global_position + Vector3(0,1.03,0)
    var combinations := [["original","trousers"],["hoodie","trousers"],["hoodie","original"],["original","original"],["vampire","vampire"]]
    # This verifier is only used in source-tree CI, never by exported builds.
    # Do not preload a tools/ script: the Windows/Android exports exclude tools/.
    var layer_script: GDScript = load("res://tools/wardrobe_layer_check.gd") as GDScript
    if layer_script == null:
        push_error("Missing wardrobe verification script")
        get_tree().quit(1)
        return
    var layer_check: RefCounted = layer_script.new()
    # Prove contact locality independently of the animation/mesh test:
    # an artificial point on the first hem sector must push that area,
    # but not the opposite side of the garment.
    if secondary_collision.hoodie_hem_drivers.size() != 28:
        push_error("Missing localized hoodie hem drivers")
        get_tree().quit(1)
        return
    if not secondary_collision.verify_hoodie_contact_index():
        push_error("Hoodie contact spatial index changed exact ray results")
        get_tree().quit(1)
        return
    var driver_point: Vector3 = secondary_collision.hoodie_hem_drivers[0]["point"]
    var driver_radial := Vector3(driver_point.x,0.0,driver_point.z).normalized()
    var local_goals: PackedFloat32Array = secondary_collision.hoodie_hem_goals(PackedVector3Array([driver_point+driver_radial*.020]))
    if local_goals[0] < .015 or local_goals[14] > .0001:
        push_error("Hoodie contact correction is not local")
        get_tree().quit(1)
        return
    print("WARDROBE_LOCAL_HEM_PASS contact=",local_goals[0]," opposite=",local_goals[14])
    var seam_crossings := 0
    var skirt_body_crossings := 0
    var hand_torso_crossings := 0
    var baseline_body_crossings := 0
    for outfit in combinations:
        var top_id: String = outfit[0]
        var bottom_id: String = outfit[1]
        wardrobe.choose("top",top_id)
        wardrobe.choose("bottom",bottom_id)
        secondary_collision.set_outfit(top_id,bottom_id)
        if top_id == "hoodie" and bottom_id == "original":
            # Check 12 distinct phases of both complete animation cycles
            # after the actual secondary collision pass, using the rendered
            # skin rather than the original bind pose or bone proxies.
            for pose_name in ["idle","walk"]:
                var test_clip: StringName = idle if pose_name == "idle" else walk
                animator.play(test_clip)
                for sample in range(12):
                    var phase := float(sample)/12.0
                    animator.seek(animator.get_animation(test_clip).length*phase,true)
                    for repeat in range(12):
                        retargeter.apply_pose()
                        natural_gait.limit_torso(0.0 if pose_name == "idle" else 1.0)
                        natural_gait.keep_arms_clear(1.0/60.0,0.0 if pose_name == "idle" else SPEED,false,pose_name,phase)
                        secondary_collision.tick(1.0/60.0,natural_gait,false)
                    await get_tree().process_frame
                    await RenderingServer.frame_post_draw
                    var crossings: int = layer_check.fitted_garment_crossings(wardrobe.open_hoodie,wardrobe.layered_skirts["original"])
                    print("WARDROBE_LAYER_POSE ",pose_name," phase=",phase," intersections=",crossings)
                    if crossings < 0:
                        push_error("Unable to bake garment geometry for verification")
                        get_tree().quit(1)
                        return
                    seam_crossings += crossings
                    if not layer_check.waist_facing_coverage(wardrobe.open_hoodie,wardrobe.waist_facing):
                        push_error("Waist facing is open or detached in an animated pose")
                        get_tree().quit(1)
                        return
                    var body_crossings: int = layer_check.check(wardrobe.hoodie_body,wardrobe.layered_skirts["original"])
                    print("WARDROBE_SKIRT_BODY_POSE ",pose_name," phase=",phase," intersections=",body_crossings)
                    if body_crossings < 0:
                        push_error("Unable to bake body geometry for skirt verification")
                        get_tree().quit(1)
                        return
                    # The authored skirt can contain intentional hidden
                    # intersections with its own original body. Do not
                    # allow the hoodie variant to introduce any new ones.
                    var original_body: MeshInstance3D = wardrobe.originals["skin"][0]["node"]
                    var baseline: int = layer_check.check(original_body,wardrobe.layered_skirts["original"])
                    if baseline < 0:
                        get_tree().quit(1)
                        return
                    baseline_body_crossings += baseline
                    skirt_body_crossings += maxi(0,body_crossings-baseline)
                    var hand_crossings: int = layer_check.hand_torso_crossings(wardrobe.hoodie_body,wardrobe.open_hoodie,retargeter.target)
                    print("WARDROBE_HAND_TORSO_POSE ",pose_name," phase=",phase," intersections=",hand_crossings)
                    if hand_crossings < 0:
                        get_tree().quit(1)
                        return
                    hand_torso_crossings += hand_crossings
                    print("WARDROBE_SKIRT_BASELINE ",baseline," fitted=",body_crossings)
        for pose in ["idle","walk"]:
            var clip: StringName = idle if pose == "idle" else walk
            animator.play(clip)
            animator.seek(animator.get_animation(clip).length*0.30,true)
            for frame in range(30):
                retargeter.apply_pose()
                natural_gait.limit_torso(0.0 if pose == "idle" else 1.0)
                natural_gait.keep_arms_clear(1.0/60.0,0.0 if pose == "idle" else SPEED,false,pose,0.30)
                secondary_collision.tick(1.0/60.0,natural_gait,false)
            var views := ["front","back"]
            if bottom_id == "original":
                views.append_array(["left","right","low_front","low_back","steep_front","steep_back"])
            elif bottom_id == "vampire":
                views.append_array(["left","right"])
            for view in views:
                var offset := Vector3(0.25,-0.10,2.65 if view == "front" else -2.65)
                if view == "left" or view == "right":
                    offset = Vector3(2.65 if view == "left" else -2.65,-0.10,0.25)
                if view == "low_front" or view == "low_back":
                    offset = Vector3(0.25,-1.05,2.35 if view=="low_front" else -2.35)
                if view == "steep_front" or view == "steep_back":
                    offset = Vector3(0.25,-1.65,1.30 if view=="steep_front" else -1.30)
                camera.global_position = focus+visual.global_transform.basis*offset
                camera.look_at(focus,Vector3.UP)
                await get_tree().process_frame
                await RenderingServer.frame_post_draw
                var frame_image := get_viewport().get_texture().get_image()
                if frame_image == null or frame_image.is_empty():
                    get_tree().quit(1)
                    return
                var width := frame_image.get_width()
                var height := frame_image.get_height()
                var cropped := frame_image.get_region(Rect2i(int(width*0.30),0,int(width*0.40),height))
                var colors: Dictionary = {}
                for py in range(0,cropped.get_height(),12):
                    for px in range(0,cropped.get_width(),12):
                        colors[cropped.get_pixel(px,py).to_rgba32()] = true
                if colors.size() < 20:
                    push_error("Blank or obscured wardrobe view: "+top_id+"/"+bottom_id+" "+view)
                    get_tree().quit(1)
                    return
                var filename := output.path_join(top_id+"_"+bottom_id+"_"+pose+"_"+view+".png")
                if cropped.save_png(filename) != OK:
                    get_tree().quit(1)
                    return
    print("WARDROBE_LAYER_TOTAL ",seam_crossings)
    print("WARDROBE_SKIRT_BODY_TOTAL ",skirt_body_crossings)
    print("WARDROBE_HAND_TORSO_TOTAL ",hand_torso_crossings)
    print("WARDROBE_ORIGINAL_BODY_BASELINE ",baseline_body_crossings)
    if seam_crossings != 0:
        push_error("Fitted hoodie intersects original skirt")
        get_tree().quit(1)
        return
    if hand_torso_crossings != 0:
        push_error("Hand penetrates hoodie torso")
        get_tree().quit(1)
        return
    if skirt_body_crossings != 0:
        push_error("Layered skirt still intersects the visible body")
        get_tree().quit(1)
        return
    print("WARDROBE_VISUAL_PASS")
    get_tree().quit()

func wardrobe_face_key(a: Vector3,b: Vector3,c: Vector3) -> String:
    var keys: Array[String] = []
    for v in [a,b,c]:
        keys.append("%d,%d,%d" % [roundi(v.x*100000.0),roundi(v.y*100000.0),roundi(v.z*100000.0)])
    keys.sort()
    return "|".join(keys)
