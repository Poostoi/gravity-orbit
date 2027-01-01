extends SceneTree

const SCENES := [
	preload("res://scenes/levels/level_01.tscn"),
	preload("res://scenes/levels/level_02.tscn"),
	preload("res://scenes/levels/level_03.tscn"),
	preload("res://scenes/levels/level_04.tscn"),
	preload("res://scenes/levels/level_05.tscn"),
	preload("res://scenes/levels/level_06.tscn"),
	preload("res://scenes/levels/level_07.tscn"),
	preload("res://scenes/levels/level_08.tscn"),
	preload("res://scenes/levels/level_09.tscn"),
	preload("res://scenes/levels/level_10.tscn"),
	preload("res://scenes/levels/level_11.tscn"),
	preload("res://scenes/levels/level_12.tscn"),
	preload("res://scenes/levels/level_13.tscn"),
	preload("res://scenes/levels/level_14.tscn"),
	preload("res://scenes/levels/level_15.tscn"),
	preload("res://scenes/levels/level_16.tscn"),
	preload("res://scenes/levels/level_17.tscn"),
	preload("res://scenes/levels/level_18.tscn"),
	preload("res://scenes/levels/level_19.tscn"),
	preload("res://scenes/levels/level_20.tscn"),
]
const ROUTES := [
	[0, "Step1", "HighOrb", "Step2", "Finish"],
	[1, "CloseStep", "MidTurn", "Step3", "Step4", "Finish"],
	[2, "Spin1", "UpperHub", "PreFin", "Finish"],
	[3, "DriftIsland", "LaunchPad", "PowerIsle", "Finish"],
	[4, "TopGate", "TopDrift", "MergeHub", "Finish"],
	[5, "Pend1", "HighSide", "Pend2", "Finish"],
	[6, "PendA", "FarArc", "PendB", "PreFin", "Finish"],
	[7, "PendDrift", "DriftIsland", "PendHigh", "PreFin", "Finish"],
	[8, "Entry", "PendChain1", "PendChain2", "PendChain3", "Finish"],
	[9, "PendEntry", "ClockMid", "GateFin", "Finish"],
	[10, "Entry", "SafeHigh", "Ice3", "Finish"],
	[11, "IceShort", "IceDrift", "FarSafe", "IceEnd", "Finish"],
	[12, "SafeSide", "PendLow", "PreFin", "Finish"],
	[13, "Gate1", "PendLow1", "PendLow2", "SafeJoin", "Finish"],
	[14, "PendStart", "PendHub", "Finish"],
	[15, "DockA", "FerryLine", "DockB", "PreFin", "Finish"],
	[16, "EntryDock", "RingLift", "StationEast", "ExitDock", "Finish"],
	[17, "PendWest", "RingLift", "StationEast", "ExitDock", "Finish"],
	[18, "DockWest", "RingLift", "IceEast", "ExitDock", "Finish"],
	[19, "PendSouth", "IceBridge", "ShuttleFerry", "Finish"],
]
const CHARGE_CANDIDATES := [0.65, 1.05, 1.50, 2.05]

var failures := 0
var launches := 0
var ticks := 0


func _initialize() -> void:
	physics_frame.connect(func() -> void: ticks += 1)
	_run.call_deferred()


func _run() -> void:
	for route: Array in ROUTES:
		var level := SCENES[route[0]].instantiate() as Level
		root.add_child(level)
		await _frames(4)
		var start_tick := ticks
		var success := true
		for index in range(1, route.size()):
			var target := level.planets.get_node(route[index]) as Planet
			if not await _jump_to(level, target):
				success = false
				break
		if not success:
			failures += 1
			printerr("FAIL route ", route)
		else:
			print("PASS route ", route, " seconds=", snappedf((ticks - start_tick) / 60.0, 0.01), " score=", level.score, "/", level.lantern_planets.size())
		level.queue_free()
		await process_frame
		paused = false
	if not await _test_miss_and_restart():
		failures += 1
	print("Input route tests: %s (%d routes, %d launches)" % [
		"OK" if failures == 0 else "FAIL", ROUTES.size(), launches
	])
	quit(1 if failures else 0)


func _jump_to(level: Level, target: Planet) -> bool:
	var hero := level.hero
	var old_score := level.score
	var earns_point: bool = level.lit_lanterns.has(target) and not level.lit_lanterns[target]
	var source := hero.current_surface_planet
	if source == null:
		return false
	var bounds := level._calculate_world_bounds()
	var launch_delay := 0.14
	var is_reversing := source.definition.reversal_rate > 0.0
	var is_dynamic := source.is_moving() or target.is_moving()
	var charge_duration := 1.5
	var aim_offset := INF
	var moving_windows: Array[Vector3] = []
	var orbit_ref: Planet = source if source.is_moving() else target
	var orbit_period := orbit_ref.definition.orbit_period if is_dynamic else 0.0
	if is_dynamic:
		moving_windows = _collect_moving_windows(level, source, target, bounds, orbit_ref)
		if moving_windows.is_empty():
			printerr("No moving ballistic window: ", source.name, " -> ", target.name)
			return false
	elif not is_reversing:
		var window := _best_launch_window(level, source, target, bounds, source.definition.angular_speed, source.is_fragile(), source.definition.crumble_time)
		charge_duration = window.x
		aim_offset = window.y
		if is_inf(aim_offset):
			printerr("No ballistic window: ", source.name, " -> ", target.name)
			return false
	var aligned := false
	var base_angle := (target.global_position - source.global_position).angle()
	for frame in 3000:
		var outward := (hero.global_position - source.global_position).angle()
		if is_dynamic:
			for w: Vector3 in moving_windows:
				var cd := w.x
				var t_launch := orbit_ref.orbit_time + cd + launch_delay
				var phase_diff := absf(fposmod(t_launch - w.z + orbit_period * 0.5, orbit_period) - orbit_period * 0.5)
				if phase_diff < 0.35:
					var src_p := source.get_orbit_position_at(t_launch) if source.is_moving() else source.global_position
					var tgt_p := target.get_orbit_position_at(t_launch) if target.is_moving() else target.global_position
					var aim := (tgt_p - src_p).angle() + w.y
					var predicted := outward + source.get_rotation_delta(cd + launch_delay)
					if absf(angle_difference(predicted, aim)) < 0.065:
						charge_duration = cd
						aligned = true
						break
			if aligned:
				break
		elif is_reversing:
			if frame % 6 == 0:
				var approx_delta := source.get_rotation_delta(1.1 + launch_delay)
				if absf(angle_difference(outward + approx_delta, base_angle)) < 0.95:
					var best_len := 0
					aim_offset = INF
					for cd: float in CHARGE_CANDIDATES:
						var future_omega := source._speed_at(source.rotation_time + cd + launch_delay)
						var res := _aim_offset(level, source, target, bounds, cd, future_omega, 3)
						if int(res.y) > best_len:
							best_len = int(res.y)
							charge_duration = cd
							aim_offset = res.x
				else:
					aim_offset = INF
			if not is_inf(aim_offset):
				var aim := base_angle + aim_offset
				var predicted := outward + source.get_rotation_delta(charge_duration + launch_delay)
				if absf(angle_difference(predicted, aim)) < 0.08:
					var exact_omega := source._speed_at(source.rotation_time + charge_duration + launch_delay)
					var exact := _aim_offset(level, source, target, bounds, charge_duration, exact_omega, 1)
					if not is_inf(exact.x) and absf(angle_difference(predicted, base_angle + exact.x)) < 0.035:
						aim_offset = exact.x
						aligned = true
						break
		else:
			var aim := base_angle + aim_offset
			var predicted := outward + source.get_rotation_delta(charge_duration + launch_delay)
			if absf(angle_difference(predicted, aim)) < 0.035:
				aligned = true
				break
		await physics_frame
	if not aligned:
		printerr("No launch window: ", source.name, " -> ", target.name)
		return false

	_send_jump(true)
	await _frames(roundi(charge_duration * 60.0) + 1)
	_send_jump(false)
	var takeoffs_before := launches
	hero.takeoff.connect(_on_takeoff, CONNECT_ONE_SHOT)
	for frame in 3600:
		await physics_frame
		if hero.current_surface_planet != null and hero.current_surface_planet != source:
			if hero.current_surface_planet != target:
				printerr("Wrong landing: ", source.name, " -> ", hero.current_surface_planet.name)
				return false
			if level.score != old_score + int(earns_point):
				printerr("Incorrect score at ", target.name)
				return false
			if target == level.finish_planet:
				return level.is_level_completed and launches == takeoffs_before + 1
			for landing_frame in 90:
				if hero.hero_state == Hero.HeroState.GROUNDED:
					return launches == takeoffs_before + 1
				await physics_frame
			return false
	printerr("Flight timeout: ", source.name, " -> ", target.name)
	return false


func _best_launch_window(level: Level, source: Planet, target: Planet, bounds: Rect2, omega: float, is_fragile: bool = false, crumble_time: float = 0.0) -> Vector2:
	var best_charge := 1.5
	var best_offset := INF
	var best_length := 0
	for charge_duration: float in CHARGE_CANDIDATES:
		if is_fragile and charge_duration > crumble_time - 0.65:
			continue
		var result := _aim_offset(level, source, target, bounds, charge_duration, omega)
		if int(result.y) > best_length:
			best_length = int(result.y)
			best_charge = charge_duration
			best_offset = result.x
	return Vector2(best_charge, best_offset)


func _collect_moving_windows(level: Level, source: Planet, target: Planet, bounds: Rect2, orbit_ref: Planet) -> Array[Vector3]:
	var period := orbit_ref.definition.orbit_period
	var windows: Array[Vector3] = []
	var samples := 12
	for s in samples:
		var t_launch := period * float(s) / float(samples)
		var best_cd := 0.0
		var best_off := INF
		var best_len := 0
		for charge_duration: float in CHARGE_CANDIDATES:
			if source.is_fragile() and charge_duration > source.definition.crumble_time - 0.65:
				continue
			var res := _aim_offset(level, source, target, bounds, charge_duration, source.definition.angular_speed, 4, t_launch)
			if int(res.y) > best_len:
				best_len = int(res.y)
				best_cd = charge_duration
				best_off = res.x
		if best_len >= 4:
			windows.append(Vector3(best_cd, best_off, t_launch))
	return windows


func _aim_offset(level: Level, source: Planet, target: Planet, bounds: Rect2, charge_duration: float, omega: float, step_deg: int = 1, launch_orbit_time: float = -1.0) -> Vector2:
	var planets: Array[Planet] = []
	for child in level.planets.get_children():
		if child is Planet:
			planets.append(child)
	var src_start := source.get_orbit_position_at(launch_orbit_time) if (launch_orbit_time >= 0.0 and source.is_moving()) else source.global_position
	var tgt_start := target.get_orbit_position_at(launch_orbit_time) if (launch_orbit_time >= 0.0 and target.is_moving()) else target.global_position
	var base := (tgt_start - src_start).angle()
	var charge_ratio := pow(clampf(inverse_lerp(0.25, 2.05, charge_duration), 0.0, 1.0), 1.3)
	var jump_speed := lerpf(300.0, 900.0, charge_ratio)
	var surface_radius := source.radius + 75.0
	var src_lin_vel := source.get_orbit_velocity_at(launch_orbit_time) if (launch_orbit_time >= 0.0 and source.is_moving()) else Vector2.ZERO
	var best_start := 0
	var best_length := 0
	var run_start := 0
	var run_length := 0
	for degree in range(-55, 56, step_deg):
		var direction := Vector2.RIGHT.rotated(base + deg_to_rad(degree))
		var position := src_start + direction * surface_radius
		var effective_speed := jump_speed * source.get_launch_boost_for_direction(direction)
		var surface_velocity := Vector2(-direction.y, direction.x) * (surface_radius * omega) + src_lin_vel
		var velocity := HeroPhysics.calculate_launch_velocity(
			direction, effective_speed, surface_velocity, charge_ratio, 0.45, 260.0
		)
		var hit: Planet = null
		var cleared := false
		for step in 420:
			var t_step := launch_orbit_time + float(step) / 60.0 if launch_orbit_time >= 0.0 else 0.0
			for planet in planets:
				var p_pos := planet.get_orbit_position_at(t_step) if (launch_orbit_time >= 0.0 and planet.is_moving()) else planet.global_position
				if planet.is_broken():
					continue
				var field_r := (planet.field_shape.shape as CircleShape2D).radius
				var offset := p_pos - position
				var dist := offset.length()
				if dist < field_r and dist > 0.0:
					var s := planet.gravity_strength * (1.0 - smoothstep(planet.radius, field_r, dist))
					velocity += (-offset.normalized() if planet.is_repulsor() else offset.normalized()) * s / 60.0
			position += velocity / 60.0
			if not bounds.has_point(position):
				break
			var src_pos_step := source.get_orbit_position_at(t_step) if (launch_orbit_time >= 0.0 and source.is_moving()) else source.global_position
			var dist_to_source := position.distance_to(src_pos_step)
			if not cleared and dist_to_source > surface_radius + 4.0:
				cleared = true
			if cleared and dist_to_source <= surface_radius:
				hit = source
				break
			for planet in planets:
				var p_pos := planet.get_orbit_position_at(t_step) if (launch_orbit_time >= 0.0 and planet.is_moving()) else planet.global_position
				if planet != source and not planet.is_repulsor() and position.distance_to(p_pos) <= planet.radius + 75.0:
					hit = planet
					break
			if hit != null:
				break
		if hit == target:
			if run_length == 0:
				run_start = degree
			run_length += step_deg
			if run_length > best_length:
				best_start = run_start
				best_length = run_length
		else:
			run_length = 0
	var center_offset := INF if best_length == 0 else deg_to_rad(best_start + (best_length - step_deg) * 0.5)
	return Vector2(center_offset, float(best_length))


func _test_miss_and_restart() -> bool:
	var level := SCENES[0].instantiate() as Level
	root.add_child(level)
	await _frames(4)
	var step1 := level.planets.get_node("Step1") as Planet
	var checkpoint := level.planets.get_node("HighOrb") as Planet
	if not await _jump_to(level, step1) or not await _jump_to(level, checkpoint):
		level.queue_free()
		return false
	var score_before := level.score
	if score_before != 1:
		level.queue_free()
		return false
	_send_jump(true)
	await _frames(125)
	var aligned := false
	for frame in 1800:
		var outward := (level.hero.global_position - checkpoint.global_position).angle()
		var launch_angle := outward + checkpoint.get_rotation_delta(0.14)
		if absf(angle_difference(launch_angle, Vector2.UP.angle())) < 0.035:
			aligned = true
			break
		await physics_frame
	_send_jump(false)
	if not aligned:
		level.queue_free()
		return false
	var lost_life := false
	for frame in 3600:
		await physics_frame
		if level.lives == 2 and level.hero.current_surface_planet == checkpoint:
			lost_life = level.current_planet == checkpoint and level.score == score_before
			break
	var restart_events := [0]
	level.restart_requested.connect(func() -> void: restart_events[0] += 1)
	var pause_event := InputEventAction.new()
	pause_event.action = &"pause"
	pause_event.pressed = true
	Input.parse_input_event(pause_event)
	await process_frame
	pause_event = InputEventAction.new()
	pause_event.action = &"pause"
	pause_event.pressed = false
	Input.parse_input_event(pause_event)
	_send_jump(true)
	await process_frame
	_send_jump(false)
	var restart_requested: bool = restart_events[0] == 1
	paused = false
	var remaining_lives := level.lives
	level.queue_free()
	await process_frame
	var restarted := SCENES[0].instantiate() as Level
	root.add_child(restarted)
	await _frames(4)
	var reset_ok := restarted.lives == 3 and restarted.score == 0 and restarted.current_planet == restarted.start_planet
	restarted.queue_free()
	await process_frame
	print("Miss details lost=", lost_life, " restart=", restart_requested, " reset=", reset_ok, " lives=", remaining_lives)
	print("Miss/respawn/restart: ", "OK" if lost_life and restart_requested and reset_ok else "FAIL")
	return lost_life and restart_requested and reset_ok


func _on_takeoff() -> void:
	launches += 1


func _send_jump(pressed: bool) -> void:
	if pressed:
		Input.action_press("jump")
	else:
		Input.action_release("jump")
	var event := InputEventAction.new()
	event.action = &"jump"
	event.pressed = pressed
	Input.parse_input_event(event)


func _frames(count: int) -> void:
	for frame in count:
		await physics_frame
