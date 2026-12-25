extends SceneTree

const SCENES := [
	preload("res://scenes/levels/level_01.tscn"),
	preload("res://scenes/levels/level_02.tscn"),
	preload("res://scenes/levels/level_03.tscn"),
	preload("res://scenes/levels/level_04.tscn"),
	preload("res://scenes/levels/level_05.tscn"),
]
const ROUTES := [
	[0, "RouteA", "RouteB", "RouteC", "Finish"],
	[0, "RouteA", "BranchA", "RouteA", "RouteB", "RouteC", "BranchB", "RouteC", "Finish"],
	[1, "RouteA", "RouteB", "RouteC", "Finish"],
	[1, "RouteA", "BranchA", "RouteA", "Giant", "BranchB", "RouteC", "Finish"],
	[2, "RouteA", "IceA", "RouteB", "IceB", "RouteC", "Finish"],
	[2, "RouteA", "IceA", "RouteB", "BranchA", "RouteB", "IceB", "RouteC", "BranchB", "Finish"],
	[3, "RouteA", "RouteB", "RouteC", "Finish"],
	[3, "RouteA", "BranchA", "RouteA", "RouteB", "RouteC", "BranchB", "RouteC", "Finish"],
	[4, "RouteA", "IceA", "RouteB", "RouteC", "Finish"],
	[4, "RouteA", "BranchA", "Giant", "IceB", "BranchB", "RouteC", "Finish"],
]
const CHARGE_CANDIDATES := [0.65, 0.85, 1.1, 1.5]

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
	var charge_duration := 1.5
	var aim_offset := INF
	if not is_reversing:
		var window := _best_launch_window(level, source, target, bounds, source.definition.angular_speed, source.is_fragile(), source.definition.crumble_time)
		charge_duration = window.x
		aim_offset = window.y
		if is_inf(aim_offset):
			printerr("No ballistic window: ", source.name, " -> ", target.name)
			return false
	var aligned := false
	var base_angle := (target.global_position - source.global_position).angle()
	for frame in 2400:
		var outward := (hero.global_position - source.global_position).angle()
		if is_reversing:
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
		if is_fragile and charge_duration > crumble_time - 0.55:
			continue
		var result := _aim_offset(level, source, target, bounds, charge_duration, omega)
		if int(result.y) > best_length:
			best_length = int(result.y)
			best_charge = charge_duration
			best_offset = result.x
	return Vector2(best_charge, best_offset)


func _aim_offset(level: Level, source: Planet, target: Planet, bounds: Rect2, charge_duration: float, omega: float, step_deg: int = 1) -> Vector2:
	var planets: Array[Planet] = []
	for child in level.planets.get_children():
		if child is Planet:
			planets.append(child)
	var base := (target.global_position - source.global_position).angle()
	var charge_ratio := clampf(inverse_lerp(0.5, 1.5, charge_duration), 0.0, 1.0)
	var jump_speed := lerpf(300.0, 900.0, charge_ratio)
	var surface_radius := source.radius + 75.0
	var best_start := 0
	var best_length := 0
	var run_start := 0
	var run_length := 0
	for degree in range(-55, 56, step_deg):
		var direction := Vector2.RIGHT.rotated(base + deg_to_rad(degree))
		var position := source.global_position + direction * surface_radius
		var surface_velocity := Vector2(-direction.y, direction.x) * (surface_radius * omega)
		var velocity := HeroPhysics.calculate_launch_velocity(
			direction, jump_speed, surface_velocity, charge_ratio, 0.45, 260.0
		)
		var hit: Planet = null
		var cleared := false
		for step in 420:
			for planet in planets:
				velocity += planet.get_gravity_at(position) / 60.0
			position += velocity / 60.0
			if not bounds.has_point(position):
				break
			var dist_to_source := position.distance_to(source.global_position)
			if not cleared and dist_to_source > surface_radius + 4.0:
				cleared = true
			if cleared and dist_to_source <= surface_radius:
				hit = source
				break
			for planet in planets:
				if planet != source and not planet.is_repulsor() and position.distance_to(planet.global_position) <= planet.radius + 75.0:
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
	var route_a := level.planets.get_node("RouteA") as Planet
	if not await _jump_to(level, route_a):
		level.queue_free()
		return false
	var checkpoint := level.lantern_planets[0]
	if not await _jump_to(level, checkpoint):
		level.queue_free()
		return false
	var score_before := level.score
	if score_before != 1:
		level.queue_free()
		return false
	_send_jump(true)
	await _frames(95)
	var aligned := false
	for frame in 1800:
		var outward := (level.hero.global_position - checkpoint.global_position).angle()
		var launch_angle := outward + checkpoint.get_rotation_delta(0.14)
		if absf(angle_difference(launch_angle, Vector2.DOWN.angle())) < 0.035:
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
