class_name LevelLabOverlay
extends Node2D

const STEP := 1.0 / 60.0
const CHARGE_SAMPLES := [
	[0.65, Color(0.38, 0.88, 1.0, 0.85)],
	[1.30, Color(0.43, 0.92, 0.57, 0.85)],
	[2.05, Color(1.0, 0.63, 0.29, 0.85)],
]

var level: Level
var selected_planet: Planet
var overlay_enabled := true
var show_windows := true

var _cached_planet: Planet
var _cached_ticks: Array = []
var _cache_dirty := true
var _dynamic_refresh_timer := 0.0


func invalidate_cache() -> void:
	_cache_dirty = true


func _process(delta: float) -> void:
	if not overlay_enabled or not visible:
		return
	var active := _active_source()
	if active != _cached_planet:
		_cache_dirty = true
	if active != null and (active.is_moving() or active.definition.reversal_rate > 0.0):
		_dynamic_refresh_timer += delta
		if _dynamic_refresh_timer >= 0.25:
			_dynamic_refresh_timer = 0.0
			_cache_dirty = true
	queue_redraw()


func _active_source() -> Planet:
	if selected_planet != null:
		return selected_planet
	if level != null and level.hero != null and level.hero.current_surface_planet != null:
		return level.hero.current_surface_planet
	if level != null:
		return level.start_planet
	return null


func _draw() -> void:
	if not overlay_enabled or level == null:
		return

	var planets := _get_planets()
	if planets.is_empty():
		return

	var bounds := level._calculate_world_bounds()
	draw_rect(bounds, Color(0.45, 0.72, 1.0, 0.25), false, 3.0)

	var source := _active_source()
	if source == null or source.is_repulsor():
		return

	# Highlight selected planet
	draw_arc(source.global_position, source.radius + 24.0, 0.0, TAU, 48, Color(1.0, 0.92, 0.45, 0.85), 3.0, true)

	# Draw live trajectories from Hero's current outward angle on this planet
	if level.hero != null and level.hero.current_surface_planet == source:
		var outward := (level.hero.global_position - source.global_position).normalized()
		if not outward.is_zero_approx():
			var angle := outward.angle()
			for item in CHARGE_SAMPLES:
				var pts := _trace_trajectory(source, planets, bounds, angle, float(item[0]))
				if pts.size() >= 2:
					draw_polyline(pts, item[1], 3.0, true)

	# Draw cached angular launch windows around selected planet
	if show_windows:
		if _cache_dirty or _cached_planet != source:
			_rebuild_window_cache(source, planets, bounds)
		var ring_r := source.radius + 36.0
		for tick in _cached_ticks:
			var dir: Vector2 = tick[0]
			var col: Color = tick[1]
			draw_line(
				source.global_position + dir * (ring_r - 5.0),
				source.global_position + dir * (ring_r + 7.0),
				col,
				3.0,
				true
			)


func _rebuild_window_cache(source: Planet, planets: Array[Planet], bounds: Rect2) -> void:
	_cached_ticks.clear()
	_cached_planet = source
	_cache_dirty = false
	for deg in range(0, 360, 6):
		var ang := deg_to_rad(deg)
		var hit_mid := _sim_hit(source, planets, bounds, ang, 1.15)
		var hit_full := _sim_hit(source, planets, bounds, ang, 2.05)
		var col := Color(0, 0, 0, 0)
		if hit_mid != null and hit_mid != source and hit_full != hit_mid:
			col = Color(0.38, 0.88, 1.0, 0.9)
		elif hit_full != null and hit_full != source:
			col = Color(0.45, 0.92, 0.57, 0.85)
		elif hit_full == source:
			col = Color(0.95, 0.35, 0.35, 0.45)
		if col.a > 0.0:
			_cached_ticks.append([Vector2.RIGHT.rotated(ang), col])


func _get_planets() -> Array[Planet]:
	var result: Array[Planet] = []
	if level == null or level.planets == null:
		return result
	for child in level.planets.get_children():
		if child is Planet:
			result.append(child)
	return result


func _launch_params(source: Planet, angle: float, charge_time: float) -> Array:
	var dir := Vector2.RIGHT.rotated(angle)
	var surf_r := source.radius + 75.0
	var pos := source.global_position + dir * surf_r
	var linear := clampf(inverse_lerp(0.25, 2.05, charge_time), 0.0, 1.0)
	var ratio := pow(linear, 1.3)
	var speed := lerpf(300.0, 900.0, ratio) * source.get_launch_boost_for_direction(dir)
	var surf_vel := Vector2(-dir.y, dir.x) * (surf_r * source.angular_speed) + source.linear_velocity
	var vel := HeroPhysics.calculate_launch_velocity(dir, speed, surf_vel, ratio, 0.45, 260.0)
	return [pos, vel, surf_r]


func _trace_trajectory(source: Planet, planets: Array[Planet], bounds: Rect2, angle: float, charge_time: float) -> PackedVector2Array:
	var init := _launch_params(source, angle, charge_time)
	var pos: Vector2 = init[0]
	var vel: Vector2 = init[1]
	var surf_r: float = init[2]
	var pts := PackedVector2Array([pos])
	var cleared := false
	for step in 360:
		for planet in planets:
			vel += planet.get_gravity_at(pos) * STEP
		pos += vel * STEP
		if step % 3 == 0:
			pts.append(pos)
		if not bounds.has_point(pos):
			break
		var d_src := pos.distance_to(source.global_position)
		if not cleared and d_src > surf_r + 4.0:
			cleared = true
		if cleared and d_src <= surf_r:
			break
		var hit_other := false
		for planet in planets:
			if planet != source and not planet.is_repulsor() and pos.distance_to(planet.global_position) <= planet.radius + 75.0:
				hit_other = true
				break
		if hit_other:
			break
	pts.append(pos)
	return pts


func _sim_hit(source: Planet, planets: Array[Planet], bounds: Rect2, angle: float, charge_time: float) -> Planet:
	var init := _launch_params(source, angle, charge_time)
	var pos: Vector2 = init[0]
	var vel: Vector2 = init[1]
	var surf_r: float = init[2]
	var cleared := false
	for step in 280:
		for planet in planets:
			vel += planet.get_gravity_at(pos) * STEP
		pos += vel * STEP
		if not bounds.has_point(pos):
			return null
		var d_src := pos.distance_to(source.global_position)
		if not cleared and d_src > surf_r + 4.0:
			cleared = true
		if cleared and d_src <= surf_r:
			return source
		for planet in planets:
			if planet != source and not planet.is_repulsor() and pos.distance_to(planet.global_position) <= planet.radius + 75.0:
				return planet
	return null
