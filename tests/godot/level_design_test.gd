extends SceneTree

const SCENES := [
	preload("res://scenes/levels/level_01.tscn"),
	preload("res://scenes/levels/level_02.tscn"),
	preload("res://scenes/levels/level_03.tscn"),
	preload("res://scenes/levels/level_04.tscn"),
	preload("res://scenes/levels/level_05.tscn"),
]
const COUNTS := [7, 8, 9, 8, 11]
const LANTERN_COUNTS := [2, 3, 3, 3, 4]
const STEP := 1.0 / 60.0
const NEUTRAL_PLANET_TEXTURES := [
	"res://assets/sprites/planet/mars-planet.png",
	"res://assets/sprites/planet/rose-desert-planet.png",
	"res://assets/sprites/planet/mineral-planet.png",
	"res://assets/sprites/planet/copper-patina-planet.png",
	"res://assets/sprites/planet/ocean-planet.png",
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
				_check(a.global_position.distance_to(b.global_position) > a.radius + b.radius + 150, "Surface separation")
		for planet in planets:
			if planet == level.finish_planet or planet.is_repulsor():
				continue
			_check(not _reachable(planet, planets, bounds).is_empty(), "Anti-softlock L%d from %s" % [index + 1, planet.name])
		var first_hops := _reachable(level.start_planet, planets, bounds)
		_check(not first_hops.has(level.finish_planet), "Direct finish L%d" % (index + 1))
		for source: Planet in first_hops:
			_check(not _can_reach(source, level.finish_planet, planets, bounds), "Two-hop finish L%d via %s" % [index + 1, source.name])
		print("L%d first-hop candidates: %d" % [index + 1, first_hops.size()])
		if index == 2:
			await _test_fragile_planet(level)
		if index == 3:
			_test_repulsor_planet(level)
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
			for degree in range(0, 360, 6):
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


func _simulate(source: Planet, planets: Array[Planet], bounds: Rect2, angle: float, speed: float, omega: float) -> Planet:
	var direction := Vector2.RIGHT.rotated(angle)
	var surface_radius := source.radius + 75.0
	var position := source.global_position + direction * surface_radius
	var charge_ratio := clampf(inverse_lerp(300.0, 900.0, speed), 0.0, 1.0)
	var surface_velocity := Vector2(-direction.y, direction.x) * (surface_radius * omega)
	var velocity := HeroPhysics.calculate_launch_velocity(
		direction, speed, surface_velocity, charge_ratio, 0.45, 260.0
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


func _test_fragile_planet(level: Level) -> void:
	var fragile := level.planets.get_node("IceA") as Planet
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
	var repulsor := level.planets.get_node("RepulsorA") as Planet
	_check(repulsor != null and repulsor.is_repulsor(), "Repulsor planet present")
	if repulsor == null:
		return
	var probe := repulsor.global_position + Vector2.RIGHT * (repulsor.radius + 40.0)
	var force := repulsor.get_gravity_at(probe)
	_check(force.dot(probe - repulsor.global_position) > 0.0, "Repulsor pushes outward")
	level.hero.hero_state = Hero.HeroState.FLYING
	level.hero.departing_planet = null
	_check(not level.hero._land_on_planet(repulsor, probe), "Cannot land on repulsor")


func _check_planet_archetype(level: Level, planet: Planet, level_num: int) -> void:
	var def := planet.definition
	var ctx := "L%d %s" % [level_num, planet.name]
	if def == null:
		_check(false, "Missing PlanetDef " + ctx)
		return
	var tex := def.texture.resource_path if def.texture != null else ""
	var is_giant := def.radius >= 230.0 and def.gravity_strength >= 2000.0 and absf(def.angular_speed) <= 0.75
	var is_light := def.gravity_strength <= 1000.0 and not planet.is_repulsor() and not planet.is_fragile()
	if planet == level.start_planet:
		_check(tex == "res://assets/sprites/planet/earth-stylized-centered.png", "Start archetype " + ctx)
	elif planet == level.finish_planet:
		_check(tex == "res://assets/sprites/planet/marble-planet.png", "Finish archetype " + ctx)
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
