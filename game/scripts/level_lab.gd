extends Node2D

const LEVEL_BASE_SCENE := preload("res://scenes/level_base.tscn")
const PLANET_SCENE := preload("res://scenes/planet.tscn")
const FALLBACK_LEVEL_SCENE := preload("res://scenes/levels/level_01.tscn")
const LEVEL_LAB_OVERLAY_SCRIPT := preload("res://scripts/level_lab_overlay.gd")

var spec_path := ""
var raw_spec: Dictionary = {}
var level: Level
var overlay: LEVEL_LAB_OVERLAY_SCRIPT
var overview_camera: Camera2D
var planet_list: Array[Planet] = []
var selected_planet: Planet
var selected_index := 0
var edit_mode := false
var overview_mode := false
var dragging_planet: Planet
var drag_offset := Vector2.ZERO

var hud_layer: CanvasLayer
var top_bar: PanelContainer
var status_label: Label
var inspector_panel: PanelContainer
var planet_title: Label
var controls: Dictionary = {}
var _updating_ui := false


func _ready() -> void:
	_build_hud()
	spec_path = _resolve_spec_path()
	if not spec_path.is_empty() and FileAccess.file_exists(spec_path):
		load_spec_file(spec_path)
	else:
		_load_fallback_scene()


func _resolve_spec_path() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--spec="):
			return arg.substr("--spec=".length())
	var env_path := OS.get_environment("GRAVITY_LEVEL_LAB_SPEC")
	if not env_path.is_empty():
		return env_path
	return ""


func load_spec_file(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("LevelLab: cannot open spec file: " + path)
		return false
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("LevelLab: invalid JSON spec: " + path)
		return false

	spec_path = path
	raw_spec = parsed
	_mount_level_from_dict(raw_spec)
	_set_status("Loaded: %s (%d planets)" % [path.get_file(), planet_list.size()])
	return true


func _load_fallback_scene() -> void:
	_clear_level()
	level = FALLBACK_LEVEL_SCENE.instantiate() as Level
	add_child(level)
	_after_level_mounted()
	_set_status("Loaded fallback level_01.tscn (pass --spec=file.json to open custom spec)")


func _clear_level() -> void:
	if overview_camera != null and is_instance_valid(overview_camera):
		overview_camera.queue_free()
		overview_camera = null
	if level != null and is_instance_valid(level):
		level.queue_free()
		level = null
	overlay = null
	overview_mode = false
	planet_list.clear()
	selected_planet = null
	dragging_planet = null


func _mount_level_from_dict(data: Dictionary) -> void:
	_clear_level()
	level = LEVEL_BASE_SCENE.instantiate() as Level
	level.level_number = int(data.get("level_number", 1))
	level.map_padding = float(data.get("map_padding", 350.0))
	level.background_sector_override = int(data.get("background_sector_override", -1))

	var planets_root := level.get_node("Planets") as Node2D
	var by_name: Dictionary = {}
	var p_entries: Array = data.get("planets", [])
	for item in p_entries:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var p := PLANET_SCENE.instantiate() as Planet
		p.name = str(item.get("name", "Planet"))
		p.position = Vector2(float(item.get("x", 0.0)), float(item.get("y", 0.0)))
		p.definition = _build_planet_def(item)
		planets_root.add_child(p)
		by_name[p.name] = p

	var start_name := str(data.get("start_planet", "Start"))
	var finish_name := str(data.get("finish_planet", "Finish"))
	level.start_planet = by_name.get(start_name)
	level.finish_planet = by_name.get(finish_name)

	var lanterns: Array[Planet] = []
	for lname in data.get("lantern_planets", []):
		var lp: Planet = by_name.get(str(lname))
		if lp != null:
			lanterns.append(lp)
	level.lantern_planets = lanterns

	if level.start_planet != null:
		var hero_node := level.get_node("Hero") as Node2D
		hero_node.position = level.start_planet.position + Vector2(0.0, -(level.start_planet.definition.radius + 75.0))

	add_child(level)
	_after_level_mounted()


func _after_level_mounted() -> void:
	planet_list.clear()
	for child in level.planets.get_children():
		if child is Planet:
			planet_list.append(child)

	overlay = LEVEL_LAB_OVERLAY_SCRIPT.new()
	overlay.name = "LevelLabOverlay"
	overlay.z_index = 40
	overlay.level = level
	level.add_child(overlay)

	overview_camera = Camera2D.new()
	overview_camera.name = "OverviewCamera"
	overview_camera.enabled = false
	level.add_child(overview_camera)
	_update_overview_camera()

	if not planet_list.is_empty():
		select_planet(0)


func _build_planet_def(item: Dictionary) -> PlanetDef:
	var def := PlanetDef.new()
	var tex_path := str(item.get("texture", "res://assets/sprites/planet/mars-planet.png"))
	if ResourceLoader.exists(tex_path):
		def.texture = load(tex_path)
	def.radius = float(item.get("radius", 145.0))
	def.visual_diameter = float(item.get("visual_diameter", def.radius * 2.0 + 10.0))
	def.field_radius = float(item.get("field_radius", 375.0))
	def.gravity_strength = float(item.get("gravity_strength", 1450.0))
	def.angular_speed = float(item.get("angular_speed", 1.6))
	def.reversal_rate = float(item.get("reversal_rate", 0.0))
	def.reversal_phase = float(item.get("reversal_phase", 0.0))
	def.crumble_time = float(item.get("crumble_time", 0.0))
	def.respawn_time = float(item.get("respawn_time", 3.0))
	def.is_repulsor = bool(item.get("is_repulsor", false))
	var ax_a = item.get("orbit_axis_a", [0.0, 0.0])
	var ax_b = item.get("orbit_axis_b", [0.0, 0.0])
	def.orbit_axis_a = Vector2(float(ax_a[0]), float(ax_a[1]))
	def.orbit_axis_b = Vector2(float(ax_b[0]), float(ax_b[1]))
	def.orbit_period = float(item.get("orbit_period", 0.0))
	def.orbit_phase = float(item.get("orbit_phase", 0.0))
	def.launch_sector_boost = float(item.get("launch_sector_boost", 1.0))
	def.launch_sector_angle_deg = float(item.get("launch_sector_angle_deg", 0.0))
	def.launch_sector_half_width_deg = float(item.get("launch_sector_half_width_deg", 28.0))
	return def


func select_planet(index: int) -> void:
	if planet_list.is_empty():
		return
	selected_index = posmod(index, planet_list.size())
	selected_planet = planet_list[selected_index]
	if overlay != null:
		overlay.selected_planet = selected_planet
		overlay.invalidate_cache()
	_sync_inspector_from_planet()


func teleport_to_index(index: int) -> bool:
	if level == null or planet_list.is_empty():
		return false
	select_planet(index)
	var target := selected_planet
	if target == null or target.is_repulsor():
		_set_status("Cannot teleport to repulsor '%s'" % (target.name if target != null else "?"))
		return false
	for p in planet_list:
		p.reset_state()
	var spawn_xform := level.hero.get_surface_spawn_transform(target, target.global_position + Vector2.UP * (target.radius + 75.0))
	level.current_planet = target
	level.spawn_transform = spawn_xform
	level.is_game_over = false
	level.is_level_completed = false
	level.life_loss_pending = false
	level.hero.respawn(spawn_xform, target)
	if not overview_mode:
		level.game_camera.reset_to_surface(target)
	_set_status("Teleported to [%d] %s" % [selected_index + 1, target.name])
	return true


func toggle_overlay() -> void:
	if overlay == null:
		return
	overlay.overlay_enabled = not overlay.overlay_enabled
	overlay.queue_redraw()
	_set_status("Overlay: " + ("ON" if overlay.overlay_enabled else "OFF"))


func toggle_overview() -> void:
	if level == null or overview_camera == null:
		return
	overview_mode = not overview_mode
	_update_overview_camera()
	overview_camera.enabled = overview_mode
	if overview_mode:
		overview_camera.make_current()
	else:
		level.game_camera.make_current()
	_set_status("Camera: " + ("OVERVIEW" if overview_mode else "GAME"))


func _update_overview_camera() -> void:
	if level == null or overview_camera == null:
		return
	var bounds := level._calculate_world_bounds()
	overview_camera.global_position = bounds.get_center()
	var vp := get_viewport_rect().size
	var zoom_x := vp.x / maxf(bounds.size.x, 1.0)
	var zoom_y := vp.y / maxf(bounds.size.y, 1.0)
	var z := clampf(minf(zoom_x, zoom_y) * 0.92, 0.12, 1.0)
	overview_camera.zoom = Vector2.ONE * z


func save_spec_file(out_path: String = "") -> String:
	if level == null:
		return ""
	var target := out_path
	if target.is_empty():
		target = spec_path if not spec_path.is_empty() else "/tmp/level_lab_saved.json"

	var planets_arr: Array = []
	for p in planet_list:
		var d := p.definition
		var origin := p.get_orbit_origin()
		planets_arr.append({
			"name": p.name,
			"x": snappedf(origin.x, 0.1),
			"y": snappedf(origin.y, 0.1),
			"radius": d.radius,
			"visual_diameter": d.visual_diameter,
			"field_radius": d.field_radius,
			"gravity_strength": d.gravity_strength,
			"angular_speed": d.angular_speed,
			"reversal_rate": d.reversal_rate,
			"reversal_phase": d.reversal_phase,
			"crumble_time": d.crumble_time,
			"respawn_time": d.respawn_time,
			"is_repulsor": d.is_repulsor,
			"orbit_axis_a": [d.orbit_axis_a.x, d.orbit_axis_a.y],
			"orbit_axis_b": [d.orbit_axis_b.x, d.orbit_axis_b.y],
			"orbit_period": d.orbit_period,
			"orbit_phase": d.orbit_phase,
			"launch_sector_boost": d.launch_sector_boost,
			"launch_sector_angle_deg": d.launch_sector_angle_deg,
			"launch_sector_half_width_deg": d.launch_sector_half_width_deg,
			"texture": d.texture.resource_path if d.texture != null else "",
		})

	var lantern_names: Array = []
	for lp in level.lantern_planets:
		if lp != null:
			lantern_names.append(lp.name)

	var payload := {
		"level_number": level.level_number,
		"design_id": str(raw_spec.get("design_id", "L-LAB")),
		"name": str(raw_spec.get("name", "level_lab_saved")),
		"start_planet": level.start_planet.name if level.start_planet != null else "Start",
		"finish_planet": level.finish_planet.name if level.finish_planet != null else "Finish",
		"lantern_planets": lantern_names,
		"map_padding": level.map_padding,
		"background_sector_override": level.background_sector_override,
		"macro_shape": str(raw_spec.get("macro_shape", "")),
		"meta": raw_spec.get("meta", {}),
		"planets": planets_arr,
	}
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		_set_status("ERROR: cannot write " + target)
		return ""
	file.store_string(JSON.stringify(payload, "  ") + "\n")
	file.close()
	spec_path = target
	_set_status("Saved JSON: " + target)
	return target


func _is_over_lab_ui(screen_pos: Vector2) -> bool:
	if inspector_panel != null and inspector_panel.visible and inspector_panel.get_global_rect().has_point(screen_pos):
		return true
	if top_bar != null and top_bar.visible and top_bar.get_global_rect().has_point(screen_pos):
		return true
	return false


func _input(event: InputEvent) -> void:
	if level == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var is_drag_btn := mb.button_index == MOUSE_BUTTON_RIGHT or (edit_mode and mb.button_index == MOUSE_BUTTON_LEFT)
		if not is_drag_btn:
			return
		if dragging_planet == null and _is_over_lab_ui(mb.position):
			return
		if mb.pressed:
			var world_pos := _screen_to_world(mb.position)
			var hit_idx := _find_planet_at(world_pos)
			if hit_idx >= 0:
				select_planet(hit_idx)
				dragging_planet = planet_list[hit_idx]
				drag_offset = dragging_planet.global_position - world_pos
				get_viewport().set_input_as_handled()
			elif mb.button_index == MOUSE_BUTTON_RIGHT or edit_mode:
				# Prevent RMB from opening pause menu and LMB in edit mode from charging jump
				get_viewport().set_input_as_handled()
		elif dragging_planet != null:
			dragging_planet = null
			_refresh_level_geometry()
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT or edit_mode:
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and dragging_planet != null:
		var mm := event as InputEventMouseMotion
		var world_pos := _screen_to_world(mm.position) + drag_offset
		dragging_planet.global_position = world_pos
		dragging_planet._origin_position = world_pos
		if level.hero.current_surface_planet == dragging_planet:
			var xform := level.hero.get_surface_spawn_transform(
				dragging_planet,
				dragging_planet.global_position + Vector2.UP * (dragging_planet.radius + 75.0)
			)
			level.spawn_transform = xform
			level.hero.respawn(xform, dragging_planet)
		_refresh_level_geometry()
		get_viewport().set_input_as_handled()


func _screen_to_world(screen_pos: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * screen_pos


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_ev := event as InputEventKey
		if key_ev.ctrl_pressed and key_ev.keycode == KEY_S:
			save_spec_file()
			get_viewport().set_input_as_handled()
			return
		match key_ev.keycode:
			KEY_T:
				toggle_overlay()
			KEY_O:
				toggle_overview()
			KEY_E:
				edit_mode = not edit_mode
				_set_status("Edit drag mode: " + ("ON (LMB drag planets)" if edit_mode else "OFF"))
			KEY_R:
				teleport_to_index(selected_index)
			KEY_BRACKETLEFT:
				teleport_to_index(selected_index - 1)
			KEY_BRACKETRIGHT:
				teleport_to_index(selected_index + 1)
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
				teleport_to_index(key_ev.keycode - KEY_1)
			KEY_0:
				teleport_to_index(9)


func _find_planet_at(world_pos: Vector2) -> int:
	for i in planet_list.size():
		var p := planet_list[i]
		if world_pos.distance_to(p.global_position) <= p.radius + 20.0:
			return i
	return -1


func _refresh_level_geometry() -> void:
	if level == null:
		return
	var bounds := level._calculate_world_bounds()
	level._apply_world_bounds(bounds)
	level.game_camera.set_world_bounds(bounds)
	if level.gravity_fields != null:
		level.gravity_fields.setup(planet_list)
	level.planet_markers.set_level_markers(level.lantern_planets, level.finish_planet)
	_update_overview_camera()
	if overlay != null:
		overlay.invalidate_cache()
		overlay.queue_redraw()


func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 20
	add_child(hud_layer)

	top_bar = PanelContainer.new()
	top_bar.position = Vector2(12, 12)
	hud_layer.add_child(top_bar)
	var top_box := VBoxContainer.new()
	top_bar.add_child(top_box)

	var help := Label.new()
	help.text = "LEVEL LAB  |  1-9 / [ ]: Teleport  |  T: Overlay  |  O: Overview  |  E / RMB: Drag  |  R: Reset  |  Ctrl+S: Save"
	top_box.add_child(help)

	status_label = Label.new()
	status_label.text = "Ready"
	top_box.add_child(status_label)

	inspector_panel = PanelContainer.new()
	inspector_panel.anchor_left = 1.0
	inspector_panel.anchor_right = 1.0
	inspector_panel.offset_left = -310
	inspector_panel.offset_right = -12
	inspector_panel.offset_top = 12
	inspector_panel.offset_bottom = 520
	hud_layer.add_child(inspector_panel)

	var vbox := VBoxContainer.new()
	inspector_panel.add_child(vbox)

	planet_title = Label.new()
	planet_title.text = "Planet: -"
	vbox.add_child(planet_title)

	_add_spin(vbox, "radius", "Radius", 60.0, 380.0, 5.0)
	_add_spin(vbox, "field_radius", "Field Radius", 140.0, 900.0, 10.0)
	_add_spin(vbox, "gravity_strength", "Gravity", 400.0, 5000.0, 50.0)
	_add_spin(vbox, "angular_speed", "Spin (rad/s)", -4.0, 4.0, 0.1)
	_add_spin(vbox, "reversal_rate", "Reversal Rate", 0.0, 4.0, 0.1)
	_add_spin(vbox, "crumble_time", "Crumble (s)", 0.0, 8.0, 0.2)
	_add_spin(vbox, "launch_sector_boost", "Catapult Boost", 1.0, 2.5, 0.05)
	_add_spin(vbox, "launch_sector_angle_deg", "Sector Angle", -180.0, 180.0, 5.0)

	var rep_chk := CheckBox.new()
	rep_chk.text = "Is Repulsor"
	rep_chk.toggled.connect(func(v: bool) -> void: _on_bool_edited("is_repulsor", v))
	vbox.add_child(rep_chk)
	controls["is_repulsor"] = rep_chk

	var lan_chk := CheckBox.new()
	lan_chk.text = "Has Lantern"
	lan_chk.toggled.connect(_on_lantern_toggled)
	vbox.add_child(lan_chk)
	controls["is_lantern"] = lan_chk

	var btn_row := HBoxContainer.new()
	vbox.add_child(btn_row)
	var tp_btn := Button.new()
	tp_btn.text = "Teleport"
	tp_btn.pressed.connect(func() -> void: teleport_to_index(selected_index))
	btn_row.add_child(tp_btn)

	var ov_btn := Button.new()
	ov_btn.text = "Overview (O)"
	ov_btn.pressed.connect(toggle_overview)
	btn_row.add_child(ov_btn)

	var save_btn := Button.new()
	save_btn.text = "Save JSON"
	save_btn.pressed.connect(func() -> void: save_spec_file())
	btn_row.add_child(save_btn)


func _add_spin(parent: Control, key: String, title: String, min_v: float, max_v: float, step_v: float) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = title
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = step_v
	spin.value_changed.connect(func(v: float) -> void: _on_spin_edited(key, v))
	row.add_child(spin)
	controls[key] = spin


func _sync_inspector_from_planet() -> void:
	if selected_planet == null or selected_planet.definition == null:
		return
	_updating_ui = true
	var d := selected_planet.definition
	planet_title.text = "[%d/%d] %s" % [selected_index + 1, planet_list.size(), selected_planet.name]
	(controls["radius"] as SpinBox).value = d.radius
	(controls["field_radius"] as SpinBox).value = d.field_radius
	(controls["gravity_strength"] as SpinBox).value = d.gravity_strength
	(controls["angular_speed"] as SpinBox).value = d.angular_speed
	(controls["reversal_rate"] as SpinBox).value = d.reversal_rate
	(controls["crumble_time"] as SpinBox).value = d.crumble_time
	(controls["launch_sector_boost"] as SpinBox).value = d.launch_sector_boost
	(controls["launch_sector_angle_deg"] as SpinBox).value = d.launch_sector_angle_deg
	(controls["is_repulsor"] as CheckBox).button_pressed = d.is_repulsor
	(controls["is_lantern"] as CheckBox).button_pressed = level.lantern_planets.has(selected_planet)
	_updating_ui = false


func _on_spin_edited(key: String, val: float) -> void:
	if _updating_ui or selected_planet == null or selected_planet.definition == null:
		return
	selected_planet.definition.set(key, val)
	if key == "radius":
		selected_planet.definition.visual_diameter = val * 2.0 + 10.0
	_refresh_level_geometry()


func _on_bool_edited(key: String, val: bool) -> void:
	if _updating_ui or selected_planet == null or selected_planet.definition == null:
		return
	selected_planet.definition.set(key, val)
	_refresh_level_geometry()


func _on_lantern_toggled(enabled: bool) -> void:
	if _updating_ui or selected_planet == null or level == null:
		return
	var has := level.lantern_planets.has(selected_planet)
	if enabled and not has:
		level.lantern_planets.append(selected_planet)
		level.lit_lanterns[selected_planet] = false
	elif not enabled and has:
		level.lantern_planets.erase(selected_planet)
		level.lit_lanterns.erase(selected_planet)
	_refresh_level_geometry()


func _set_status(msg: String) -> void:
	if status_label != null:
		status_label.text = msg
