extends VBoxContainer
## Live, session-only calibration of the actual skinned hoodie hem.
var solver: RefCounted
var selection: OptionButton
var radius_slider: HSlider
var radius_label: Label
var status: Label
var auto_toggle: CheckButton
var walking := false
var orbit_deg := 0.0
var tilt_deg := 8.0
var zoom := 1.8
var bottom_id := "original"
var close_editor: Callable
var outfit_changed: Callable

func setup(collision: RefCounted, on_close: Callable, on_outfit: Callable) -> void:
    solver = collision
    close_editor = on_close
    outfit_changed = on_outfit
    add_theme_constant_override("separation",5)
    var title := Label.new()
    title.text = "Character creator / hem"
    title.add_theme_font_size_override("font_size",22)
    add_child(title)
    var row := HBoxContainer.new()
    add_child(row)
    var back := Button.new()
    back.text = "Wardrobe"
    back.pressed.connect(close_editor)
    row.add_child(back)
    var walk_button := CheckButton.new()
    walk_button.text = "Walk preview"
    walk_button.toggled.connect(func(value: bool): walking = value)
    row.add_child(walk_button)
    var outfit_row := HBoxContainer.new()
    add_child(outfit_row)
    for item in [["hoodie","Hoodie"],["original","Original shirt"]]:
        var button := Button.new()
        button.text = str(item[1])
        button.pressed.connect(_select_top.bind(str(item[0])))
        outfit_row.add_child(button)
    auto_toggle = CheckButton.new()
    auto_toggle.text = "Manual hem (skip contact solver)"
    auto_toggle.toggled.connect(_manual_changed)
    add_child(auto_toggle)
    selection = OptionButton.new()
    selection.add_item("All sectors (set equal)",0)
    for i in range(solver.hoodie_hem_drivers.size()):
        var p: Vector3 = solver.hoodie_hem_drivers[i]["point"]
        selection.add_item("Sector %02d / %d deg" % [i,roundi(rad_to_deg(atan2(p.z,p.x)))],i+1)
    selection.item_selected.connect(_select_sector)
    add_child(selection)
    radius_label = Label.new()
    add_child(radius_label)
    radius_slider = HSlider.new()
    radius_slider.min_value = -80.0
    radius_slider.max_value = 80.0
    radius_slider.step = 1.0
    radius_slider.custom_minimum_size = Vector2(320,30)
    radius_slider.value_changed.connect(_radius_changed)
    add_child(radius_slider)
    var nudge := HBoxContainer.new()
    add_child(nudge)
    for amount in [-5,-1,1,5]:
        var button := Button.new()
        button.text = "%+d mm" % amount
        button.pressed.connect(_nudge.bind(float(amount)))
        nudge.add_child(button)
    var reset := Button.new()
    reset.text = "Reset all"
    reset.pressed.connect(_reset)
    nudge.add_child(reset)
    _camera_slider("Orbit",-180.0,180.0,orbit_deg,func(value: float): orbit_deg = value)
    _camera_slider("Tilt",-25.0,45.0,tilt_deg,func(value: float): tilt_deg = value)
    _camera_slider("Zoom",1.0,3.0,zoom,func(value: float): zoom = value)
    var export_button := Button.new()
    export_button.text = "Export JSON + copy to clipboard"
    export_button.custom_minimum_size.y = 42
    export_button.pressed.connect(_export)
    add_child(export_button)
    status = Label.new()
    status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    status.custom_minimum_size.x = 330
    status.text = "Manual offsets remain active after closing this menu for gameplay testing."
    add_child(status)
    _select_sector(0)

func _select_top(id: String) -> void:
    outfit_changed.call(id)

func _camera_slider(caption: String, low: float, high: float, initial: float, callback: Callable) -> void:
    var row := HBoxContainer.new()
    add_child(row)
    var label := Label.new()
    label.text = caption
    label.custom_minimum_size.x = 58
    row.add_child(label)
    var slider := HSlider.new()
    slider.min_value = low
    slider.max_value = high
    slider.step = .05 if caption == "Zoom" else 1.0
    slider.value = initial
    slider.custom_minimum_size = Vector2(260,28)
    slider.value_changed.connect(callback)
    row.add_child(slider)

func _manual_changed(enabled: bool) -> void:
    solver.set_manual_hem(enabled)
    radius_slider.editable = enabled

func activate(bottom: String) -> void:
    bottom_id = bottom
    auto_toggle.set_pressed_no_signal(solver.manual_hem_enabled)
    radius_slider.editable = solver.manual_hem_enabled
    _select_sector(selection.selected)

func _select_sector(index: int) -> void:
    var value := 0.0
    if index > 0:
        value = float(solver.manual_hem_offsets[index-1])*1000.0
    else:
        for offset in solver.manual_hem_offsets:
            value += float(offset)*1000.0
        value /= maxf(1.0,float(solver.manual_hem_offsets.size()))
    radius_slider.set_value_no_signal(value)
    _update_label()

func _update_label() -> void:
    var index := selection.selected-1
    if index < 0:
        radius_label.text = "All sectors: %.1f mm (mean / set all)" % radius_slider.value
    else:
        var p: Vector3 = solver.hoodie_hem_drivers[index]["point"]
        var radius := Vector2(p.x,p.z).length()*1000.0
        radius_label.text = "Offset %.1f mm / radius %.1f mm" % [radius_slider.value,maxf(25.0,radius+radius_slider.value)]

func _radius_changed(value: float) -> void:
    if solver.manual_hem_enabled:
        solver.set_manual_hem_mm(selection.selected-1,value)
    _update_label()

func _nudge(amount: float) -> void:
    if not solver.manual_hem_enabled:
        return
    radius_slider.value += amount

func _reset() -> void:
    solver.set_manual_hem_mm(-1,0.0)
    _select_sector(selection.selected)

func export_json() -> String:
    var profile: Dictionary = solver.manual_hem_profile()
    profile["bottom"] = bottom_id
    profile["preview_walk"] = walking
    profile["preview_orbit_deg"] = orbit_deg
    profile["preview_tilt_deg"] = tilt_deg
    profile["preview_zoom"] = zoom
    profile["last_hem_solver_usec"] = solver.hoodie_hem_last_usec
    return JSON.stringify(profile,"  ")

func _export() -> void:
    var payload := export_json()
    var path := "user://hoodie_hem_calibration.json"
    var file := FileAccess.open(path,FileAccess.WRITE)
    if file != null:
        file.store_string(payload)
        file.close()
    DisplayServer.clipboard_set(payload)
    status.text = "JSON copied. Saved to "+path if file != null else "JSON copied; file write failed."
