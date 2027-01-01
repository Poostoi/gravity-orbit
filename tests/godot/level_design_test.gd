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
const COUNTS := [6, 7, 7, 7, 9, 7, 7, 8, 8, 9, 8, 8, 8, 9, 9, 8, 8, 9, 9, 9]
const LANTERN_COUNTS := [1, 2, 2, 2, 3, 2, 2, 3, 3, 3, 2, 3, 3, 3, 3, 2, 3, 3, 3, 3]
const STEP := 1.0 / 60.0
const NEUTRAL_PLANET_TEXTURES := [
	"res://assets/sprites/planet/mars-planet.png",
	"res://assets/sprites/planet/rose-desert-planet.png",
	"res://assets/sprites/planet/mineral-planet.png",
	"res://assets/sprites/planet/copper-patina-planet.png",
	"res://assets/sprites/planet/ocean-planet.png",
	"res://assets/sprites/planet/violet-gas-planet.png",
]
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_launch_velocity()
	for index in SCENES.size():
		var level := SCENES[index].instantiate() as Level
		root.add_child(level)
		await physics_frame
		await physics_frame
		_check(level.level_number == index + 1, "Level number")
		var planets: Array[Planet] = []
		for child in level.planets.get_children():
			if child is Planet:
				planets.append(child)
		_check(planets.size() == COUNTS[index], "Planet count L%d" % (index + 1))
		_check(level.lantern_planets.size() == LANTERN_COUNTS[index], "Lantern count L%d" % (index + 1))
		var bounds := level._calculate_world_bounds()
		for planet in planets:
			_check_planet_archetype(level, planet, index + 1)
			var field := (planet.field_shape.shape as CircleShape2D).radius
			_check(bounds.encloses(Rect2(planet.global_position - Vector2.ONE * field, Vector2.ONE * field * 2)), "Bounds")
		for i in planets.size():
			for j in range(i + 1, planets.size()):
				var a := planets[i]
				var b := planets[j]
				_check(_min_surface_clearance(a, b) > 150.0, "Surface separation L%d %s-%s" % [index + 1, a.name, b.name])
		for planet in planets:
			if planet == level.finish_planet or planet.is_repulsor():
				continue
			_check(not _reachable(planet, planets, bounds).is_empty(), "Anti-softlock L%d from %s" % [index + 1, planet.name])
		var first_hops := _reachable(level.start_planet, planets, bounds)
		_check(not _has_shortcut_window(level.start_planet, level.finish_planet, planets, bounds), "Direct finish L%d" % (index + 1))
		for source: Planet in _shortcut_reachable(level.start_planet, planets, bounds):
			_check(not _has_shortcut_window(source, level.finish_planet, planets, bounds), "Two-hop finish L%d via %s" % [index + 1, source.name])
		print("L%d first-hop candidates: %d" % [index + 1, first_hops.size()])
		if index == 5:
			for p in planets:
				if p.definition.reversal_rate > 0.0:
					_test_rotation(p)
					break
		if index == 10:
			await _test_fragile_planet(level)
		if index == 15:
			await _test_moving_asteroid(level)
		if index == 0:
			await _test_synthetic_specials(level)
		level.queue_free()
		await process_frame
	print("Level design tests: %s" % ("OK" if failures == 0 else "FAIL"))
	quit(1 if failures else 0)


func _test_launch_velocity() -> void:
	var v_zero := HeroPhysics.calculate_launch_velocity(Vector2.UP, 300.0, Vector2(400.0, 0.0), 0.0, 0.45, 260.0)
	_check(v_zero.is_equal_approx(Vector2(0.0, -300.0)), "Zero charge must not inherit tangential velocity")
	var v_mid := HeroPhysics.calculate_launch_velocity(Vector2.UP, 600.0, Vector2(400.0, 0.0), 1.0, 0.45, 260.0)
	_check(v_mid.is_equal_approx(Vector2(180.0, -600.0)), "Full charge must add 45% tangential velocity")
	var v_cap := HeroPhysics.calculate_launch_velocity(Vector2.UP, 900.0, Vector2(1000.0, 0.0), 1.0, 0.45, 260.0)
	_check(v_cap.is_equal_approx(Vector2(260.0, -900.0)), "Tangential velocity must respect cap")
	_check(is_equal_approx(HeroPhysics.calculate_jump_speed(0.25, 0.25, 2.05, 300.0, 900.0), 300.0), "Min charge jump speed")
	_check(is_equal_approx(HeroPhysics.calculate_jump_speed(2.05, 0.25, 2.05, 300.0, 900.0), 900.0), "Max charge jump speed")
	var mid_speed := HeroPhysics.calculate_jump_speed(1.15, 0.25, 2.05, 300.0, 900.0)
	_check(mid_speed > 300.0 and mid_speed < 600.0, "Charge curve must ease low charges")


func _test_rotation(planet: Planet) -> void:
	for dt in [1.0 / 30.0, 1.0 / 60.0, 1.0 / 120.0]:
		planet.rotation_time = 0.0
		planet.rotation = 0.0
		var duration := 3.0
		var expected := planet.get_rotation_delta(duration)
		var reversed := false
		var warned_before := false
		var clear_during_reverse := false
		for frame in roundi(duration / dt):
			planet._physics_process(dt)
			var going_back: bool = planet.angular_speed * planet.definition.angular_speed < 0.0
			warned_before = warned_before or (not going_back and planet.is_reversal_warning())
			clear_during_reverse = clear_during_reverse or (going_back and not planet.is_reversal_warning())
			reversed = reversed or going_back
		_check(absf(planet.rotation - expected) < 0.0001, "Rotation integration dt=%s" % dt)
		_check(reversed, "Reversal dt=%s" % dt)
		_check(warned_before and clear_during_reverse, "Reversal warning dt=%s" % dt)


func _speed_samples(planet: Planet) -> Array[float]:
	var base := planet.definition.angular_speed
	if planet.definition.reversal_rate <= 0.0:
		return [base]
	return [base, 0.0, -0.5 * base]


func _reachable(source: Planet, planets: Array[Planet], bounds: Rect2) -> Array[Planet]:
	var result: Array[Planet] = []
	for omega in _speed_samples(source):
		for speed in [450.0, 630.0, 900.0]:
			for degree in range(0, 360, 3):
				var hit := _simulate(source, planets, bounds, deg_to_rad(degree), speed, omega)
				if hit != null and not result.has(hit):
					result.append(hit)
	return result


func _can_reach(source: Planet, target: Planet, planets: Array[Planet], bounds: Rect2) -> bool:
	for omega in _speed_samples(source):
		for speed in [450.0, 630.0, 900.0]:
			for degree in range(0, 360, 6):
				if _simulate(source, planets, bounds, deg_to_rad(degree), speed, omega) == target:
					return true
	return false


func _has_shortcut_window(source: Planet, target: Planet, planets: Array[Planet], bounds: Rect2) -> bool:
	for omega in _speed_samples(source):
		for speed in [450.0, 630.0, 900.0]:
			var run := 0
			for degree in range(0, 360, 3):
				if _simulate(source, planets, bounds, deg_to_rad(degree), speed, omega) == target:
					run += 1
					if run >= 3:
						return true
				else:
					run = 0
	return false


func _shortcut_reachable(source: Planet, planets: Array[Planet], bounds: Rect2) -> Array[Planet]:
	var result: Array[Planet] = []
	for p in _reachable(source, planets, bounds):
		if p != source and p != null and _has_shortcut_window(source, p, planets, bounds):
			result.append(p)
	return result


func _test_synthetic_specials(level: Level) -> void:
	var planet_scene := preload("res://scenes/planet.tscn")
	var rep := planet_scene.instantiate() as Planet
	var rep_def := PlanetDef.new()
	rep_def.is_repulsor = true
	rep_def.gravity_strength = 2200.0
	rep_def.radius = 130.0
	rep_def.field_radius = 390.0
	rep.definition = rep_def
	rep.global_position = Vector2(-5000, -5000)
	root.add_child(rep)
	var probe := rep.global_position + Vector2.RIGHT * (rep.radius + 40.0)
	_check(rep.get_gravity_at(probe).dot(probe - rep.global_position) > 0.0, "Synthetic repulsor pushes outward")
	level.hero.hero_state = Hero.HeroState.FLYING
	level.hero.departing_planet = null
	_check(not level.hero._land_on_planet(rep, probe), "Cannot land on synthetic repulsor")
	rep.queue_free()

	var cat := planet_scene.instantiate() as Planet
	var cat_def := PlanetDef.new()
	cat_def.launch_sector_boost = 1.45
	cat_def.launch_sector_angle_deg = -20.0
	cat_def.launch_sector_half_width_deg = 28.0
	cat.definition = cat_def
	var sector_dir := Vector2.RIGHT.rotated(deg_to_rad(-20.0))
	_check(cat.get_launch_boost_for_direction(sector_dir) > 1.2, "Synthetic launch sector boosts matching direction")
	_check(is_equal_approx(cat.get_launch_boost_for_direction(-sector_dir), 1.0), "Synthetic launch sector does not boost opposite")
	cat.free()


func _simulate(source: Planet, planets: Array[Planet], bounds: Rect2, angle: float, speed: float, omega: float) -> Planet:
	var direction := Vector2.RIGHT.rotated(angle)
	var surface_radius := source.radius + 75.0
	var position := source.global_position + direction * surface_radius
	var charge_ratio := clampf(inverse_lerp(300.0, 900.0, speed), 0.0, 1.0)
	var effective_speed := speed * source.get_launch_boost_for_direction(direction)
	var surface_velocity := Vector2(-direction.y, direction.x) * (surface_radius * omega) + source.linear_velocity
	var velocity := HeroPhysics.calculate_launch_velocity(
		direction, effective_speed, surface_velocity, charge_ratio, 0.45, 260.0
	)
	var cleared := false
	for step in 420:
		for planet in planets:
			velocity += planet.get_gravity_at(position) * STEP
		position += velocity * STEP
		if not bounds.has_point(position):
			return null
		var dist_to_source := position.distance_to(source.global_position)
		if not cleared and dist_to_source > surface_radius + 4.0:
			cleared = true
		if cleared and dist_to_source <= surface_radius:
			return source
		for planet in planets:
			if planet != source and not planet.is_repulsor() and position.distance_to(planet.global_position) <= planet.radius + 75.0:
				return planet
	return null


func _find_fragile_planet(level: Level) -> Planet:
	for child in level.planets.get_children():
		if child is Planet and (child as Planet).is_fragile():
			return child as Planet
	return null


func _find_repulsor_planet(level: Level) -> Planet:
	for child in level.planets.get_children():
		if child is Planet and (child as Planet).is_repulsor():
			return child as Planet
	return null


func _find_moving_planet(level: Level) -> Planet:
	for child in level.planets.get_children():
		if child is Planet and (child as Planet).is_moving():
			return child as Planet
	return null


func _find_launch_sector_planet(level: Level) -> Planet:
	for child in level.planets.get_children():
		if child is Planet and (child as Planet).has_launch_sector():
			return child as Planet
	return null


func _test_fragile_planet(level: Level) -> void:
	var fragile := _find_fragile_planet(level)
	_check(fragile != null and fragile.is_fragile(), "Fragile planet present")
	if fragile == null:
		return
	var prev_checkpoint := level.current_planet
	level.hero.hero_state = Hero.HeroState.FLYING
	level.hero.departing_planet = null
	var landed_ok := level.hero._land_on_planet(fragile, fragile.global_position + Vector2.UP * (fragile.radius + 75.0))
	_check(landed_ok, "Hero can land on fragile planet")
	_check(level.current_planet == prev_checkpoint, "Fragile planet must not become respawn checkpoint")
	for step in roundi((fragile.definition.crumble_time + 0.2) * 60.0):
		await physics_frame
	_check(fragile.is_broken(), "Fragile planet crumbles after crumble_time")
	_check(level.hero.current_surface_planet == null and level.hero.hero_state == Hero.HeroState.FLYING, "Hero detached when fragile planet crumbles")
	for step in roundi((fragile.definition.respawn_time + 0.2) * 60.0):
		await physics_frame
	_check(not fragile.is_broken(), "Fragile planet respawns after respawn_time")


func _test_repulsor_planet(level: Level) -> void:
	var repulsor := _find_repulsor_planet(level)
	_check(repulsor != null and repulsor.is_repulsor(), "Repulsor planet present")
	if repulsor == null:
		return
	var probe := repulsor.global_position + Vector2.RIGHT * (repulsor.radius + 40.0)
	var force := repulsor.get_gravity_at(probe)
	_check(force.dot(probe - repulsor.global_position) > 0.0, "Repulsor pushes outward")
	level.hero.hero_state = Hero.HeroState.FLYING
	level.hero.departing_planet = null
	_check(not level.hero._land_on_planet(repulsor, probe), "Cannot land on repulsor")


func _min_surface_clearance(a: Planet, b: Planet) -> float:
	var samples_a := 16 if a.is_moving() else 1
	var samples_b := 16 if b.is_moving() else 1
	var min_dist := INF
	for ia in samples_a:
		var pa := a.get_orbit_position_at(a.definition.orbit_period * float(ia) / float(samples_a)) if a.is_moving() else a.global_position
		for ib in samples_b:
			var pb := b.get_orbit_position_at(b.definition.orbit_period * float(ib) / float(samples_b)) if b.is_moving() else b.global_position
			min_dist = minf(min_dist, pa.distance_to(pb))
	return min_dist - a.radius - b.radius


func _test_moving_asteroid(level: Level) -> void:
	var asteroid := _find_moving_planet(level)
	_check(asteroid != null and asteroid.is_moving(), "Moving asteroid present")
	if asteroid == null:
		return
	var pos_0 := asteroid.global_position
	for step in 45:
		await physics_frame
	_check(asteroid.global_position.distance_to(pos_0) > 20.0, "Asteroid moves over time")
	var prev_checkpoint := level.current_planet
	level.hero.hero_state = Hero.HeroState.FLYING
	level.hero.departing_planet = null
	var landed_ok := level.hero._land_on_planet(asteroid, asteroid.global_position + Vector2.UP * (asteroid.radius + 75.0))
	_check(landed_ok, "Hero can land on moving asteroid")
	_check(level.current_planet == prev_checkpoint, "Moving asteroid must not become respawn checkpoint")
	var surf_vel := asteroid.get_surface_velocity_at(asteroid.global_position + Vector2.UP * (asteroid.radius + 75.0))
	_check(surf_vel.distance_to(asteroid.linear_velocity) > 1.0 and asteroid.linear_velocity.length() > 10.0, "Surface velocity includes asteroid linear velocity")


func _test_launch_sector(level: Level) -> void:
	var catapult := _find_launch_sector_planet(level)
	_check(catapult != null and catapult.has_launch_sector(), "Launch sector planet present")
	if catapult == null:
		return
	var sector_dir := Vector2.RIGHT.rotated(deg_to_rad(catapult.definition.launch_sector_angle_deg))
	var opposite_dir := -sector_dir
	_check(catapult.get_launch_boost_for_direction(sector_dir) > 1.2, "Launch sector boosts matching direction")
	_check(is_equal_approx(catapult.get_launch_boost_for_direction(opposite_dir), 1.0), "Launch sector does not boost outside angle")


func _check_planet_archetype(level: Level, planet: Planet, level_num: int) -> void:
	var def := planet.definition
	var ctx := "L%d %s" % [level_num, planet.name]
	if def == null:
		_check(false, "Missing PlanetDef " + ctx)
		return
	var tex := def.texture.resource_path if def.texture != null else ""
	var is_giant := def.radius >= 230.0 and def.gravity_strength >= 2000.0 and absf(def.angular_speed) <= 0.75 and not planet.is_repulsor()
	var is_light := def.gravity_strength <= 1000.0 and not planet.is_repulsor() and not planet.is_fragile() and not planet.is_moving() and not planet.has_launch_sector()
	if planet == level.start_planet:
		_check(tex == "res://assets/sprites/planet/earth-stylized-centered.png", "Start archetype " + ctx)
	elif planet == level.finish_planet:
		_check(tex == "res://assets/sprites/planet/marble-planet.png", "Finish archetype " + ctx)
	elif planet.is_moving():
		_check(tex == "res://assets/sprites/planet/obsidian-planet.png", "Asteroid archetype " + ctx)
	elif planet.has_launch_sector():
		_check(tex == "res://assets/sprites/planet/machine-planet.png", "LaunchSector archetype " + ctx)
	elif planet.is_repulsor():
		_check(tex == "res://assets/sprites/planet/amethyst-planet.png", "Repulsor archetype " + ctx)
	elif planet.is_fragile():
		_check(tex == "res://assets/sprites/planet/ice-planet.png", "Fragile archetype " + ctx)
	elif is_giant:
		_check(tex == "res://assets/sprites/planet/monochrome-storm-planet.png", "Giant archetype " + ctx)
	elif is_light:
		_check(tex == "res://assets/sprites/planet/pastel-gas-planet.png", "Light archetype " + ctx)
	else:
		_check(NEUTRAL_PLANET_TEXTURES.has(tex), "Neutral archetype " + ctx)
	if not planet.is_moving():
		_check(tex != "res://assets/sprites/planet/obsidian-planet.png", "Obsidian texture only on moving asteroid " + ctx)
	if not planet.has_launch_sector():
		_check(tex != "res://assets/sprites/planet/machine-planet.png", "Machine texture only on launch sector " + ctx)
	if not planet.is_repulsor():
		_check(tex != "res://assets/sprites/planet/amethyst-planet.png", "Amethyst texture only on repulsor " + ctx)
	if not planet.is_fragile():
		_check(tex != "res://assets/sprites/planet/ice-planet.png", "Ice texture only on fragile " + ctx)
	if not is_giant:
		_check(tex != "res://assets/sprites/planet/monochrome-storm-planet.png", "Giant texture only on giant " + ctx)
	if not is_light or planet == level.start_planet or planet == level.finish_planet:
		_check(tex != "res://assets/sprites/planet/pastel-gas-planet.png", "Light texture only on light " + ctx)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)
