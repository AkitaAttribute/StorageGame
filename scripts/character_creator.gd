extends Control
## Separate rendering world; the live character rig is temporarily hosted here.
const Parts = preload("res://scripts/character_parts.gd")
var parts: Parts
var solver: RefCounted
var wardrobe: RefCounted
var stage: SubViewport
var stage_camera: Camera3D
var stage_root: Node3D
var preview: Control
var region_picker: OptionButton
var outfit_picker: OptionButton
var piece_picker: OptionButton
var piece_ids: Array = []
var hide_piece: CheckButton
var color_source: OptionButton
var picker: ColorPickerButton
var darkness: HSlider
var opacity: HSlider
var ring_picker: OptionButton
var radius_slider: HSlider
var radius_label: Label
var hem_box: VBoxContainer
var hem_sector: OptionButton
var hem_slider: HSlider
var hem_label: Label
var manual: CheckButton
var status: Label
var walking := false
var yaw := 0.0
var pitch := .10
var zoom := 3.1
var selected_id := ""
var source_colors: Array[Color] = []
var syncing := false
var dragged := false
var touch := -1
var choose_outfit: Callable
var ring_pending := ""
var finish: Callable
var back_button: Button
var body_debug: CheckButton
var garment_debug: CheckButton
var physics_picker: OptionButton
var debug_overlay: RefCounted

func setup(p: Parts, collision: RefCounted, clothes: RefCounted, on_outfit: Callable, on_finish: Callable) -> void:
    parts=p
    solver=collision
    wardrobe=clothes
    choose_outfit=on_outfit
    finish=on_finish
    process_mode=Node.PROCESS_MODE_ALWAYS
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    mouse_filter=Control.MOUSE_FILTER_STOP
    var bg := ColorRect.new()
    bg.color=Color(.10,.12,.15)
    bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    bg.mouse_filter=Control.MOUSE_FILTER_IGNORE
    add_child(bg)
    var layout := HBoxContainer.new()
    layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    layout.add_theme_constant_override("separation",0)
    add_child(layout)
    var view := SubViewportContainer.new()
    view.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    view.custom_minimum_size=Vector2(200,100)
    view.stretch=true
    layout.add_child(view)
    stage=SubViewport.new()
    stage.own_world_3d=true
    stage.process_mode=Node.PROCESS_MODE_ALWAYS
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    view.add_child(stage)
    stage_root=Node3D.new()
    stage.add_child(stage_root)
    var environment := WorldEnvironment.new()
    environment.environment=Environment.new()
    environment.environment.background_mode=Environment.BG_COLOR
    environment.environment.background_color=Color(.10,.12,.15)
    environment.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    environment.environment.ambient_light_color=Color(.85,.88,.94)
    environment.environment.ambient_light_energy=.9
    stage_root.add_child(environment)
    var light := DirectionalLight3D.new()
    light.rotation_degrees=Vector3(-35,-35,0)
    light.light_energy=1.1
    stage_root.add_child(light)
    var fill := DirectionalLight3D.new()
    fill.rotation_degrees=Vector3(-15,150,0)
    fill.light_energy=.55
    stage_root.add_child(fill)
    stage_camera=Camera3D.new()
    stage_camera.fov=38.0
    stage_camera.near=.02
    stage_root.add_child(stage_camera)
    stage_camera.current=true
    preview=Control.new()
    preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    preview.mouse_filter=Control.MOUSE_FILTER_STOP
    view.add_child(preview)
    preview.gui_input.connect(_drag)
    var hint := Label.new()
    hint.text="Drag to rotate • Scroll to zoom"
    hint.position=Vector2(18,16)
    hint.mouse_filter=Control.MOUSE_FILTER_IGNORE
    preview.add_child(hint)
    var panel := PanelContainer.new()
    panel.custom_minimum_size.x=410
    layout.add_child(panel)
    var margin := MarginContainer.new()
    for side in ["left","right","top","bottom"]:
        margin.add_theme_constant_override("margin_"+side,14)
    panel.add_child(margin)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation",8)
    margin.add_child(column)
    var title := Label.new()
    title.text="Customize Character"
    title.add_theme_font_size_override("font_size",25)
    column.add_child(title)
    var walk := CheckButton.new()
    walk.text="Walk animation"
    walk.toggled.connect(func(value: bool): walking=value)
    column.add_child(walk)
    _setup_debug_controls(column)
    _setup_physics_controls(column)
    var scroll := ScrollContainer.new()
    scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    column.add_child(scroll)
    var options := VBoxContainer.new()
    options.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    options.add_theme_constant_override("separation",8)
    scroll.add_child(options)
    _label(options,"Region")
    region_picker=OptionButton.new()
    var names: Array=parts.regions.keys()
    names.sort()
    for name in names:
        region_picker.add_item(str(name))
    region_picker.item_selected.connect(_region_changed)
    options.add_child(region_picker)
    _label(options,"Model item")
    outfit_picker=OptionButton.new()
    outfit_picker.item_selected.connect(_outfit_changed)
    options.add_child(outfit_picker)
    _label(options,"Material / mesh piece")
    piece_picker=OptionButton.new()
    piece_picker.clip_text=true
    piece_picker.item_selected.connect(_piece_changed)
    options.add_child(piece_picker)
    hide_piece=CheckButton.new()
    hide_piece.text="Remove this piece"
    hide_piece.toggled.connect(_hide_changed)
    options.add_child(hide_piece)
    _label(options,"Original texture color")
    color_source=OptionButton.new()
    color_source.item_selected.connect(_source_changed)
    options.add_child(color_source)
    _label(options,"Replacement color")
    picker=ColorPickerButton.new()
    picker.edit_alpha=false
    picker.custom_minimum_size.y=42
    picker.color_changed.connect(func(_value: Color): _color_changed())
    options.add_child(picker)
    darkness=_slider(options,"Darkness (0 = original brightness)",0.0,1.0,.01,0.0,func(_v: float): _color_changed())
    opacity=_slider(options,"Opacity",0.0,1.0,.01,1.0,func(_v: float): _color_changed())
    var reset_color := Button.new()
    reset_color.text="Reset selected color"
    reset_color.pressed.connect(_reset_color)
    options.add_child(reset_color)
    _label(options,"Mesh connections (open boundary rings)")
    ring_picker=OptionButton.new()
    ring_picker.item_selected.connect(_ring_changed)
    options.add_child(ring_picker)
    radius_label=Label.new()
    options.add_child(radius_label)
    radius_slider=_slider(options,"Radius offset (mm)",-80.0,80.0,1.0,0.0,_ring_offset)
    radius_slider.drag_ended.connect(func(_changed: bool): _flush_ring())
    hem_box=VBoxContainer.new()
    options.add_child(hem_box)
    _label(hem_box,"Hoodie / skirt connection")
    manual=CheckButton.new()
    manual.text="Manual hem radius (bypass solver)"
    manual.toggled.connect(func(value: bool): solver.set_manual_hem(value); hem_slider.editable=value)
    hem_box.add_child(manual)
    hem_sector=OptionButton.new()
    hem_sector.add_item("All sectors")
    for i in range(solver.hoodie_hem_drivers.size()):
        var p0: Vector3=solver.hoodie_hem_drivers[i]["point"]
        hem_sector.add_item("Sector %02d / %d°"%[i,roundi(rad_to_deg(atan2(p0.z,p0.x)))])
    hem_sector.item_selected.connect(_hem_selected)
    hem_box.add_child(hem_sector)
    hem_label=Label.new()
    hem_box.add_child(hem_label)
    hem_slider=_slider(hem_box,"Hem radius offset (mm)",-80.0,80.0,1.0,0.0,_hem_changed)
    var reset_hem := Button.new()
    reset_hem.text="Reset all hem sectors"
    reset_hem.pressed.connect(func(): solver.set_manual_hem_mm(-1,0.0); _hem_selected(hem_sector.selected))
    hem_box.add_child(reset_hem)
    status=Label.new()
    status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    column.add_child(status)
    var actions := HBoxContainer.new()
    column.add_child(actions)
    var export := Button.new()
    export.text="Export JSON"
    export.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    export.custom_minimum_size.y=48
    export.pressed.connect(_export)
    actions.add_child(export)
    back_button=Button.new()
    back_button.text="Back"
    back_button.custom_minimum_size=Vector2(95,48)
    back_button.mouse_filter=Control.MOUSE_FILTER_IGNORE
    back_button.pressed.connect(finish)
    actions.add_child(back_button)
    _region_changed(region_picker.selected)
    update_camera()

func _setup_debug_controls(parent: VBoxContainer) -> void:
    var overlay_script: GDScript = load("res://scripts/character_mesh_debug.gd") as GDScript
    if overlay_script == null:
        push_error("Missing character mesh debug overlay")
        return
    debug_overlay = overlay_script.new()
    debug_overlay.setup(parts,wardrobe)
    _label(parent,"Mesh alignment diagnostics (preview only)")
    body_debug = CheckButton.new()
    body_debug.text="Body reference through clothes (cyan)"
    body_debug.toggled.connect(func(enabled: bool): debug_overlay.set_body_enabled(enabled))
    parent.add_child(body_debug)
    garment_debug = CheckButton.new()
    garment_debug.text="Highlight clothing meshes (unique colors)"
    garment_debug.toggled.connect(func(enabled: bool): debug_overlay.set_clothing_enabled(enabled))
    parent.add_child(garment_debug)

func _setup_physics_controls(parent: VBoxContainer) -> void:
    _label(parent,"Clothing physics")
    physics_picker = OptionButton.new()
    physics_picker.add_item("Humanoit-style constraints (experimental)")
    physics_picker.set_item_metadata(0,"humanoit")
    physics_picker.add_item("Legacy bone collision")
    physics_picker.set_item_metadata(1,"legacy")
    physics_picker.select(0 if solver.physics_backend == "humanoit" else 1)
    physics_picker.item_selected.connect(func(index: int): solver.set_physics_backend(str(physics_picker.get_item_metadata(index))))
    parent.add_child(physics_picker)

func refresh_debug_overlay() -> void:
    if debug_overlay != null:
        debug_overlay.refresh()

func cleanup_debug_overlay() -> void:
    if debug_overlay != null:
        debug_overlay.clear()
        debug_overlay = null

func _label(parent: Control, caption: String) -> void:
    var label := Label.new()
    label.text=caption
    parent.add_child(label)

func _slider(parent: Control, caption: String, lo: float, hi: float, step: float, initial: float, callback: Callable) -> HSlider:
    _label(parent,caption)
    var slider := HSlider.new()
    slider.min_value=lo
    slider.max_value=hi
    slider.step=step
    slider.value=initial
    slider.custom_minimum_size.y=30
    slider.value_changed.connect(callback)
    parent.add_child(slider)
    return slider

func _region() -> String:
    return region_picker.get_item_text(region_picker.selected) if region_picker.selected>=0 else ""

func _region_changed(_index: int) -> void:
    _flush_ring()
    syncing=true
    var region := _region()
    outfit_picker.clear()
    if region in ["Tops","Bottoms"]:
        var slot := "top" if region=="Tops" else "bottom"
        for item in wardrobe.CATALOG[slot]:
            outfit_picker.add_item(item["label"])
            outfit_picker.set_item_metadata(outfit_picker.item_count-1,item["id"])
        outfit_picker.add_item("None")
        outfit_picker.set_item_metadata(outfit_picker.item_count-1,"none")
        for i in range(outfit_picker.item_count):
            if outfit_picker.get_item_metadata(i)==wardrobe.selected[slot]:
                outfit_picker.select(i)
    else:
        outfit_picker.add_item("Original pieces")
        outfit_picker.add_item("None (remove region)")
        var hidden := true
        for id in parts.regions.get(region,[]):
            if not bool(parts.settings.get(id,{}).get("hidden",false)):
                hidden=false
        outfit_picker.select(1 if hidden else 0)
    syncing=false
    _refresh_pieces()

func _outfit_changed(index: int) -> void:
    if syncing:
        return
    _flush_ring()
    var region := _region()
    if region in ["Tops","Bottoms"]:
        choose_outfit.call("top" if region=="Tops" else "bottom",str(outfit_picker.get_item_metadata(index)))
    else:
        for id in parts.regions.get(region,[]):
            parts.config(id)["hidden"]=index==1
        parts.apply_all()
    _refresh_pieces()
    refresh_debug_overlay()

func _refresh_pieces() -> void:
    var previous := selected_id
    piece_picker.clear()
    piece_ids=[]
    for id in parts.regions.get(_region(),[]):
        if parts.is_available(id):
            piece_ids.append(id)
    # Include hidden variant surfaces only when no item is currently worn.
    if piece_ids.is_empty():
        for id in parts.regions.get(_region(),[]):
            piece_ids.append(id)
    for id in piece_ids:
        var e: Dictionary=parts.entries[id]
        piece_picker.add_item(str(e["name"]))
    var index := piece_ids.find(previous)
    if index<0:
        index=0
    if not piece_ids.is_empty():
        piece_picker.select(index)
    _piece_changed(index)
    hem_box.visible=_region() in ["Tops","Bottoms","Connections / waist"] and wardrobe.selected["top"]=="hoodie" and wardrobe.selected["bottom"] in ["original","uniform"]
    manual.set_pressed_no_signal(solver.manual_hem_enabled)
    hem_slider.editable=solver.manual_hem_enabled
    _hem_selected(hem_sector.selected)

func _piece_changed(index: int) -> void:
    _flush_ring()
    syncing=true
    selected_id=str(piece_ids[index]) if index>=0 and index<piece_ids.size() else ""
    color_source.clear()
    ring_picker.clear()
    source_colors=[]
    if not selected_id.is_empty():
        var cfg: Dictionary=parts.config(selected_id)
        hide_piece.set_pressed_no_signal(bool(cfg.get("hidden",false)))
        source_colors=parts.palette(selected_id)
        for color in source_colors:
            var icon:=Image.create(24,24,false,Image.FORMAT_RGBA8)
            icon.fill(color)
            color_source.add_icon_item(ImageTexture.create_from_image(icon),"#"+color.to_html(false))
        var rings: Array[Dictionary]=parts.rings(selected_id)
        for i in range(rings.size()):
            var ring: Dictionary=rings[i]
            var center: Vector3=ring["center"]
            ring_picker.add_item("Ring %d / Y %.0f mm / R %.0f mm"%[i+1,center.y*1000.0,float(ring["radius"])*1000.0])
        if rings.is_empty():
            ring_picker.add_item("No open connection ring")
        ring_picker.select(0)
        color_source.select(0)
    hide_piece.disabled=selected_id.is_empty()
    picker.disabled=source_colors.is_empty()
    syncing=false
    _source_changed(0)
    _ring_changed(0)

func _hide_changed(value: bool) -> void:
    if syncing or selected_id.is_empty():
        return
    parts.config(selected_id)["hidden"]=value
    parts.apply_part(selected_id)

func _source_changed(index: int) -> void:
    if selected_id.is_empty() or index<0 or index>=source_colors.size():
        return
    syncing=true
    var c: Color=source_colors[index]
    var rule: Dictionary=parts.config(selected_id)["colors"].get(c.to_html(false),{})
    picker.color=Color.from_string(str(rule.get("color",c.to_html(false))),c)
    darkness.set_value_no_signal(1.0-float(rule.get("darkness",1.0)))
    opacity.set_value_no_signal(float(rule.get("opacity",1.0)))
    syncing=false

func _color_changed() -> void:
    if syncing or selected_id.is_empty() or color_source.selected<0 or color_source.selected>=source_colors.size():
        return
    var key:=source_colors[color_source.selected].to_html(false)
    parts.config(selected_id)["colors"][key]={"color":picker.color.to_html(false),"darkness":1.0-darkness.value,"opacity":opacity.value}
    parts.apply_part(selected_id)

func _reset_color() -> void:
    if selected_id.is_empty() or color_source.selected<0 or color_source.selected>=source_colors.size():
        return
    parts.config(selected_id)["colors"].erase(source_colors[color_source.selected].to_html(false))
    parts.apply_part(selected_id)
    _source_changed(color_source.selected)

func _ring_changed(index: int) -> void:
    _flush_ring()
    var rings: Array[Dictionary]=parts.rings(selected_id) if not selected_id.is_empty() else []
    radius_slider.editable=index>=0 and index<rings.size()
    if radius_slider.editable:
        var radius: float=rings[index]["radius"]
        radius_slider.min_value=maxf(-80.0,-radius*650.0)
        radius_slider.set_value_no_signal(float(parts.config(selected_id)["radii"].get(str(index),0.0)))
        radius_label.text="Radius %.1f mm"%[radius*1000.0+radius_slider.value]
    else:
        radius_label.text="No measurable open boundary on this piece."
        radius_slider.set_value_no_signal(0.0)

func _ring_offset(value: float) -> void:
    if syncing or selected_id.is_empty() or not radius_slider.editable:
        return
    var index:=ring_picker.selected
    var rings: Array[Dictionary]=parts.rings(selected_id)
    if index<0 or index>=rings.size():
        return
    parts.config(selected_id)["radii"][str(index)]=value
    radius_label.text="Radius %.1f mm"%[float(rings[index]["radius"])*1000.0+value]
    ring_pending=selected_id
    # Commit on slider release; keyboard changes commit deferred.
    if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
        call_deferred("_flush_ring")

func _flush_ring() -> void:
    if not ring_pending.is_empty():
        parts.rebuild_mesh(ring_pending)
        ring_pending=""

func _hem_selected(index: int) -> void:
    var value:=0.0
    if index>0:
        value=float(solver.manual_hem_offsets[index-1])*1000.0
    hem_slider.set_value_no_signal(value)
    _hem_label(value)

func _hem_label(value: float) -> void:
    var index:=hem_sector.selected-1
    if index<0:
        hem_label.text="All sectors: set offset %.1f mm"%value
    else:
        var p: Vector3=solver.hoodie_hem_drivers[index]["point"]
        hem_label.text="Radius %.1f mm"%maxf(25.0,Vector2(p.x,p.z).length()*1000.0+value)

func _hem_changed(value: float) -> void:
    if solver.manual_hem_enabled:
        solver.set_manual_hem_mm(hem_sector.selected-1,value)
    _hem_label(value)

func _drag(event: InputEvent) -> void:
    if event is InputEventScreenTouch:
        touch=event.index if event.pressed else -1
    elif event is InputEventScreenDrag and event.index==touch:
        _rotate(event.relative)
    elif event is InputEventMouseButton and OS.get_name()!="Android":
        if event.button_index==MOUSE_BUTTON_LEFT:
            dragged=event.pressed
        elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            zoom=clampf(zoom+(-.15 if event.button_index==MOUSE_BUTTON_WHEEL_UP else .15),1.25,4.5)
            update_camera()
    elif event is InputEventMouseMotion and dragged:
        _rotate(event.relative)

func _rotate(relative: Vector2) -> void:
    yaw=wrapf(yaw-relative.x*.004,-PI,PI)
    pitch=clampf(pitch+relative.y*.004,-1.45,1.45)
    update_camera()

func update_camera() -> void:
    var focus:=Vector3(0,.85,0)
    var direction:=Vector3(0,sin(pitch),cos(pitch)).rotated(Vector3.UP,yaw)
    stage_camera.position=focus+direction*zoom
    stage_camera.look_at(focus)

func export_json() -> String:
    _flush_ring()
    var data: Dictionary=solver.manual_hem_profile()
    data["schema"]="storagegame.character_customization.v2"
    data["outfit"]=wardrobe.selected.duplicate()
    data["parts"]=parts.profile()
    data["preview_walk"]=walking
    data["physics_backend"]=solver.physics_backend
    data["last_hem_solver_usec"]=solver.hoodie_hem_last_usec
    return JSON.stringify(data,"  ")

func _export() -> void:
    var payload:=export_json()
    var file:=FileAccess.open("user://character_customization.json",FileAccess.WRITE)
    if file!=null:
        file.store_string(payload)
        file.close()
    DisplayServer.clipboard_set(payload)
    status.text="Copied JSON to clipboard; saved character_customization.json." if file!=null else "Copied JSON; file write failed."
