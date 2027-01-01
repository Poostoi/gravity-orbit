extends SceneTree

const LEVEL_LAB_SCENE := preload("res://scenes/level_lab.tscn")
const LEVEL_CATALOG_SCRIPT := preload("res://scripts/level_catalog.gd")
const STEP := 1.0 / 60.0

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var fixture_path := OS.get_environment("GRAVITY_LEVEL_LAB_PARITY_JSON")
	_check(not fixture_path.is_empty() and FileAccess.file_exists(fixture_path), "Parity fixture JSON exists")
	if failures > 0:
		quit(1)
		return

	var fixture = JSON.parse_string(FileAccess.open(fixture_path, FileAccess.READ).get_as_text())
	_check(typeof(fixture) == TYPE_DICTIONARY, "Parity fixture parsed")
	var spec_path := str(fixture.get("spec_path", ""))
	var probes: Array = fixture.get("probes", [])

	# 1. Verify LevelCatalog does NOT include level_lab.tscn
	var discovered: Dictionary = LEVEL_CATALOG_SCRIPT.discover()
	for num in discovered:
		var packed: PackedScene = discovered[num]
		_check(not str(packed.resource_path).ends_with("level_lab.tscn"), "LevelCatalog excludes level_lab.tscn")

	# 2. Boot LevelLab scene and load JSON spec
	var lab := LEVEL_LAB_SCENE.instantiate()
	root.add_child(lab)
	await process_frame
	_check(lab.load_spec_file(spec_path), "LevelLab loads JSON spec")
	await physics_frame
	await physics_frame

	var level: Level = lab.level
	_check(level != null, "Level mounted inside LevelLab")
	_check(lab.planet_list.size() == int(fixture.get("planet_count", 0)), "Planet count matches spec")

	# 3. Verify interactive sandbox actions (teleport, overlay, overview, mouse drag without pause/jump, save)
	_check(lab.teleport_to_index(1), "Teleport to planet index 1 succeeds")
	await physics_frame
	_check(level.hero.current_surface_planet == lab.planet_list[1], "Hero stands on teleported planet")
	lab.toggle_overlay()
	lab.toggle_overlay()
	lab.toggle_overview()
	lab.toggle_overview()
	await process_frame
	await process_frame

	# 3b. Simulate RMB drag on planet 1 -> must move planet and NOT pause GameUI
	var target_planet: Planet = lab.planet_list[1]
	var orig_pos := target_planet.global_position
	var screen_xform: Transform2D = lab.get_viewport().get_screen_transform() * lab.get_viewport().get_canvas_transform()
	var screen_p0: Vector2 = screen_xform * orig_pos
	var screen_p1: Vector2 = screen_xform * (orig_pos + Vector2(60.0, 40.0))
	var rmb_down := InputEventMouseButton.new()
	rmb_down.button_index = MOUSE_BUTTON_RIGHT
	rmb_down.pressed = true
	rmb_down.position = screen_p0
	Input.parse_input_event(rmb_down)
	await process_frame
	var rmb_move := InputEventMouseMotion.new()
	rmb_move.position = screen_p1
	Input.parse_input_event(rmb_move)
	await process_frame
	var rmb_up := InputEventMouseButton.new()
	rmb_up.button_index = MOUSE_BUTTON_RIGHT
	rmb_up.pressed = false
	rmb_up.position = screen_p1
	Input.parse_input_event(rmb_up)
	await process_frame
	_check(not paused, "RMB planet drag must NOT pause scene")
	_check(target_planet.global_position.distance_to(orig_pos) > 5.0, "RMB drag moves target planet")
	# Restore position before parity probes
	target_planet.global_position = orig_pos
	target_planet._origin_position = orig_pos
	lab._refresh_level_geometry()

	# 3c. Simulate edit_mode LMB drag -> must NOT start hero jump charge
	lab.edit_mode = true
	var lmb_down := InputEventMouseButton.new()
	lmb_down.button_index = MOUSE_BUTTON_LEFT
	lmb_down.pressed = true
	lmb_down.position = screen_p0
	Input.parse_input_event(lmb_down)
	await physics_frame
	_check(level.hero.hero_state != Hero.HeroState.CHARGING, "Edit-mode LMB drag must NOT start hero charge")
	var lmb_up := InputEventMouseButton.new()
	lmb_up.button_index = MOUSE_BUTTON_LEFT
	lmb_up.pressed = false
	lmb_up.position = screen_p0
	Input.parse_input_event(lmb_up)
	lab.edit_mode = false
	await process_frame

	var saved_path := str(fixture.get("save_out_path", "/tmp/level_lab_test_save.json"))
	var actual_saved: String = lab.save_spec_file(saved_path)
	_check(actual_saved == saved_path and FileAccess.file_exists(saved_path), "Save JSON succeeds")
	var saved_json = JSON.parse_string(FileAccess.open(saved_path, FileAccess.READ).get_as_text())
	_check(typeof(saved_json) == TYPE_DICTIONARY and saved_json.get("planets", []).size() == lab.planet_list.size(), "Saved JSON has matching planets")

	# 4. Physics parity: compare Godot HeroPhysics + Planet.get_gravity_at against Python FastPhysicsWorld
	var planets: Array[Planet] = lab.planet_list
	var bounds := level._calculate_world_bounds()
	for probe in probes:
		var src_idx := int(probe["source_idx"])
		var angle := float(probe["angle_rad"])
		var charge_time := float(probe["charge_time"])
		var py_hit := int(probe["hit_index"])
		var py_end := Vector2(float(probe["end_x"]), float(probe["end_y"]))

		var gd_res := _simulate_godot(planets[src_idx], planets, bounds, angle, charge_time)
		var gd_hit: int = gd_res[0]
		var gd_end: Vector2 = gd_res[1]
		var err := gd_end.distance_to(py_end)
		_check(gd_hit == py_hit, "Parity hit_index src=%d angle=%.2f (gd=%d py=%d)" % [src_idx, angle, gd_hit, py_hit])
		_check(err < 1.0, "Parity end position diff=%.4fpx < 1.0px" % err)

	lab.queue_free()
	await process_frame
	print("Level Lab parity & sandbox tests: %s (%d probes)" % ["OK" if failures == 0 else "FAIL", probes.size()])
	quit(1 if failures else 0)


func _simulate_godot(source: Planet, planets: Array[Planet], bounds: Rect2, angle: float, charge_time: float) -> Array:
	var dir := Vector2.RIGHT.rotated(angle)
	var surf_r := source.radius + 75.0
	var pos := source.global_position + dir * surf_r
	var linear := clampf(inverse_lerp(0.25, 2.05, charge_time), 0.0, 1.0)
	var charge_ratio := pow(linear, 1.3)
	var jump_speed := HeroPhysics.calculate_jump_speed(charge_time, 0.25, 2.05, 300.0, 900.0)
	var eff_speed := jump_speed * source.get_launch_boost_for_direction(dir)
	var surf_vel := Vector2(-dir.y, dir.x) * (surf_r * source.definition.angular_speed) + source.linear_velocity
	var vel := HeroPhysics.calculate_launch_velocity(dir, eff_speed, surf_vel, charge_ratio, 0.45, 260.0)
	var cleared := false
	var hit_idx := -1
	var src_idx := planets.find(source)

	for step in 420:
		for planet in planets:
			vel += planet.get_gravity_at(pos) * STEP
		pos += vel * STEP
		if not bounds.has_point(pos):
			hit_idx = -1
			break
		var d_src := pos.distance_to(source.global_position)
		if not cleared and d_src > surf_r + 4.0:
			cleared = true
		if cleared and d_src <= surf_r:
			hit_idx = src_idx
			break
		for i in planets.size():
			var p := planets[i]
			if i != src_idx and not p.is_repulsor() and pos.distance_to(p.global_position) <= p.radius + 75.0:
				hit_idx = i
				break
		if hit_idx != -1:
			break
	return [hit_idx, pos]


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)
