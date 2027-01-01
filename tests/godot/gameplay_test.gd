extends SceneTree

const LEVEL_SCENE := preload("res://scenes/level.tscn")
const LEVEL_SCENES := [
	preload("res://scenes/levels/level_01.tscn"),
	preload("res://scenes/levels/level_02.tscn"),
	preload("res://scenes/levels/level_03.tscn"),
	preload("res://scenes/levels/level_04.tscn"),
	preload("res://scenes/levels/level_05.tscn"),
]
const PLANET_DEFINITIONS := [
	preload("res://resources/planets/earth.tres"),
	preload("res://resources/planets/mars.tres"),
	preload("res://resources/planets/ice.tres"),
	preload("res://resources/planets/machine.tres"),
	preload("res://resources/planets/acid.tres"),
	preload("res://resources/planets/obsidian.tres"),
]

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_rotation_direction()
	_test_surface_rotation_direction()
	await _test_planet_radii()

	var level := LEVEL_SCENE.instantiate() as Level
	root.add_child(level)
	await physics_frame
	await physics_frame

	_check(level.background_music.playing, "фоновая музыка должна запускаться вместе с уровнем")
	_test_respawn_gravity(level)
	await _test_surface_stability(level)
	await _test_charged_jump(level)
	await _test_side_landing(level)
	await _test_fast_planet_tilted_landing(level)
	_test_flyby_sound(level)
	await _test_landing_jump_buffer(level)
	_test_flight_path_intersection(level)
	await _test_void_flight_timeout(level)

	level.queue_free()
	await process_frame

	if failures == 0:
		print("Gameplay tests: OK")
	else:
		printerr("Gameplay tests: %d failure(s)" % failures)
	quit(failures)


func _test_rotation_direction() -> void:
	var current_angle := 0.0
	var moved_backwards := false
	var exceeded_limit := false
	for frame in 30:
		var next_angle := HeroPhysics.calculate_rotation(current_angle, Vector2.LEFT, 720.0, 1.0 / 60.0)
		var angle_step := next_angle - current_angle
		moved_backwards = moved_backwards or angle_step > 0.0001
		exceeded_limit = exceeded_limit or absf(rad_to_deg(angle_step)) > 12.01
		current_angle = next_angle

	var target_angle := Vector2.LEFT.angle() - PI / 2.0
	_check(not moved_backwards, "разворот к поверхности не должен менять согласованное направление")
	_check(not exceeded_limit, "разворот не должен перескакивать за лимит кадра")
	_check(absf(wrapf(target_angle - current_angle, -PI, PI)) < 0.001, "разворот должен точно завершаться на направлении к поверхности")


func _test_surface_rotation_direction() -> void:
	var next_angle := HeroPhysics.calculate_surface_rotation(
		0.0, Vector2.DOWN.rotated(0.1), 180.0, 1.0 / 60.0
	)
	_check(next_angle > 0.0, "на поверхности герой должен следовать повороту планеты без полного оборота")
	_check(next_angle < 0.1, "поворот на поверхности не должен перескакивать за цель")


func _test_planet_radii() -> void:
	for definition: PlanetDef in PLANET_DEFINITIONS:
		var scale := Planet.get_sprite_scale_for(definition)
		var largest_gap := _measure_planet_radius_gap(definition.texture, scale, definition.radius)
		_check(largest_gap <= 1.0, "%s: коллайдер выступает за видимый край на %.2f px" % [definition.resource_path, largest_gap])

	for level_scene: PackedScene in LEVEL_SCENES:
		var level := level_scene.instantiate() as Level
		root.add_child(level)
		await process_frame
		for child in level.planets.get_children():
			var planet := child as Planet
			if planet == null:
				continue
			var largest_gap := _measure_planet_radius_gap(planet.definition.texture, planet.sprite.scale.x, planet.radius)
			_check(largest_gap <= 1.0, "%s/%s: коллайдер выступает за видимый край на %.2f px" % [level_scene.resource_path, planet.name, largest_gap])
		level.queue_free()
		await process_frame


func _measure_planet_radius_gap(texture: Texture2D, scale: float, radius: float) -> float:
	var image := texture.get_image()
	var center := Vector2(image.get_width(), image.get_height()) * 0.5
	var max_distance := int(ceil(center.length()))
	var largest_gap := -INF

	for degree in 360:
		var direction := Vector2.RIGHT.rotated(deg_to_rad(degree))
		var visible_radius := 0.0
		for distance in range(max_distance + 1):
			var pixel := Vector2i(center + direction * distance)
			if pixel.x < 0 or pixel.y < 0 or pixel.x >= image.get_width() or pixel.y >= image.get_height():
				continue
			if image.get_pixelv(pixel).a >= 0.5:
				visible_radius = distance * scale
		largest_gap = maxf(largest_gap, radius - visible_radius)

	return largest_gap


func _test_respawn_gravity(level: Level) -> void:
	var hero := level.hero
	hero.active_planets.clear()
	hero.respawn(level.spawn_transform, level.start_planet)
	_check(hero.active_planets.has(level.start_planet), "возрождение должно сразу восстановить гравитацию текущей планеты")


func _test_surface_stability(level: Level) -> void:
	var hero := level.hero
	var planet := level.start_planet
	hero.respawn(level.spawn_transform, planet)
	await physics_frame
	await physics_frame
	var previous_angle := (hero.global_position - planet.global_position).angle()
	var moved_backwards := false
	var largest_radius_error := 0.0
	var largest_rotation_error := 0.0

	for frame in 120:
		await physics_frame
		var offset := hero.global_position - planet.global_position
		var angle_step := wrapf(offset.angle() - previous_angle, -PI, PI)
		if angle_step * planet.angular_speed < -0.0001:
			moved_backwards = true
		previous_angle = offset.angle()
		largest_radius_error = maxf(largest_radius_error, absf(offset.length() - hero._get_surface_distance(planet)))
		var target_rotation := (-offset).angle() - PI / 2.0
		largest_rotation_error = maxf(
			largest_rotation_error,
			absf(wrapf(target_rotation - hero.global_rotation, -PI, PI))
		)

	_check(not moved_backwards, "герой не должен периодически смещаться против вращения планеты")
	_check(largest_radius_error < 0.1, "герой не должен дрожать по радиусу на поверхности")
	_check(largest_rotation_error < deg_to_rad(6.0), "спрайт на поверхности не должен уходить в полный оборот")


func _test_charged_jump(level: Level) -> void:
	var hero := level.hero
	var planet := level.start_planet
	hero.respawn(level.spawn_transform, planet)
	await physics_frame
	Input.action_press("jump")
	hero._unhandled_input(_jump_event(true))

	for frame in 95:
		await physics_frame

	Input.action_release("jump")
	hero._unhandled_input(_jump_event(false))
	_check(hero.hero_state == Hero.HeroState.LAUNCHING, "полный заряд должен запускать отталкивание")

	for frame in 30:
		if hero.hero_state == Hero.HeroState.FLYING:
			break
		await physics_frame

	_check(hero.hero_state == Hero.HeroState.FLYING, "анимация отталкивания должна закончиться физическим прыжком")
	if hero.hero_state == Hero.HeroState.FLYING:
		var outward := (hero.global_position - planet.global_position).normalized()
		_check(hero.linear_velocity.dot(outward) > 0.0, "скорость прыжка должна быть направлена от планеты")
	hero.respawn(level.spawn_transform, planet)
	await physics_frame


func _test_side_landing(level: Level) -> void:
	var hero := level.hero
	var planet := level.start_planet
	var side_contact_distance := planet.radius + 22.5
	var contact_position := planet.global_position + Vector2.LEFT * side_contact_distance

	hero.respawn(Transform2D(0.0, contact_position), planet)
	await physics_frame
	hero._clear_surface_collision_exception()
	hero.linear_velocity = Vector2.DOWN * 300.0
	hero.angular_velocity = 10.0
	hero.sleeping = false
	hero.hero_state = Hero.HeroState.FLYING
	hero.current_surface_planet = null
	hero.departing_planet = null
	var landed := hero._land_on_planet(planet, contact_position)

	_check(landed, "боковой контакт должен распознаваться как посадка")
	await physics_frame
	await physics_frame
	var surface_distance := hero.global_position.distance_to(planet.global_position)
	_check(is_equal_approx(surface_distance, hero._get_surface_distance(planet)), "контакт должен сразу фиксировать героя на поверхности")
	_check(hero.linear_velocity.is_zero_approx(), "после контакта линейная скорость на дуге должна быть обнулена")
	_check(is_zero_approx(hero.angular_velocity), "после контакта герой не должен вращаться по инерции")

	var start_hero_angle := (hero.global_position - planet.global_position).angle()
	var start_planet_rotation := planet.global_rotation
	for frame in 10:
		await physics_frame
		_check(
			absf(hero.global_position.distance_to(planet.global_position) - hero._get_surface_distance(planet)) < 0.1,
			"герой должен сохранять точный радиус поверхности при вращении"
		)
	var hero_angle_delta := (hero.global_position - planet.global_position).angle() - start_hero_angle
	var planet_rotation_delta := planet.global_rotation - start_planet_rotation
	_check(
		absf(angle_difference(hero_angle_delta, planet_rotation_delta)) < 0.001,
		"угол героя на поверхности должен точно следовать за вращением планеты"
	)
	hero.respawn(level.spawn_transform, level.start_planet)


func _test_fast_planet_tilted_landing(level: Level) -> void:
	var hero := level.hero
	var planet := level.start_planet
	var original_angular_speed := planet.definition.angular_speed
	planet.definition.angular_speed = 3.1
	planet._apply_definition()

	var contact_offset := Vector2.UP * hero._get_surface_distance(planet)
	var contact_position := planet.global_position + contact_offset
	var normal_rotation := (-contact_offset).angle() - PI / 2.0
	var tilted_rotation := normal_rotation + PI * 0.5

	hero.respawn(Transform2D(tilted_rotation, contact_position), planet)
	await physics_frame
	hero._clear_surface_collision_exception()
	hero.linear_velocity = Vector2.DOWN * 300.0
	hero.angular_velocity = 0.0
	hero.sleeping = false
	hero.hero_state = Hero.HeroState.FLYING
	hero.current_surface_planet = null
	hero.departing_planet = null
	PhysicsServer2D.body_set_state(
		hero.get_rid(),
		PhysicsServer2D.BODY_STATE_TRANSFORM,
		Transform2D(tilted_rotation, contact_position)
	)

	var landed := hero._land_on_planet(planet, contact_position)
	_check(landed, "посадка под углом 90° на быструю планету должна фиксироваться")

	for frame in 15:
		await physics_frame

	var surface_distance := hero.global_position.distance_to(planet.global_position)
	_check(
		absf(surface_distance - hero._get_surface_distance(planet)) < 0.1,
		"на быстрой планете герой должен точно удерживаться на поверхности"
	)
	var current_offset := hero.global_position - planet.global_position
	var expected_rotation := (-current_offset).angle() - PI / 2.0
	var rotation_error := absf(wrapf(expected_rotation - hero.global_rotation, -PI, PI))
	_check(
		rotation_error < deg_to_rad(2.0),
		"на быстрой планете герой должен быстро выравниваться ногами к поверхности (ошибка %.2f°)" % rad_to_deg(rotation_error)
	)

	planet.definition.angular_speed = original_angular_speed
	planet._apply_definition()
	hero.respawn(level.spawn_transform, level.start_planet)
	await physics_frame


func _test_flyby_sound(level: Level) -> void:
	var hero := level.hero
	hero.hero_state = Hero.HeroState.FLYING
	hero.animated_sprite.play("approach")
	hero.flyby_sfx.stop()
	hero._update_flight_animation(Vector2.RIGHT, Vector2.ZERO)
	_check(hero.flyby_sfx.playing, "возврат из подготовки к посадке в полёт должен запускать звук пролёта")
	hero.respawn(level.spawn_transform, level.start_planet)


func _test_landing_jump_buffer(level: Level) -> void:
	var hero := level.hero
	hero.hero_state = Hero.HeroState.LANDING
	hero.current_surface_planet = level.start_planet
	hero.animated_sprite.play("land")
	Input.action_press("jump")
	hero._unhandled_input(_jump_event(true))
	_check(hero.jump_queued, "нажатие во время посадки должно запоминаться")

	hero._on_animation_finished()
	_check(hero.hero_state == Hero.HeroState.CHARGING, "после посадки удерживаемый прыжок должен начать заряд")

	Input.action_release("jump")
	hero._unhandled_input(_jump_event(false))
	hero.respawn(level.spawn_transform, level.start_planet)
	await physics_frame


func _test_flight_path_intersection(level: Level) -> void:
	var planet := level._level_planets[0]
	var field_radius := (planet.field_shape.shape as CircleShape2D).radius
	var outside_pos := planet.global_position + Vector2(-field_radius - 300.0, 0.0)
	_check(
		HeroPhysics.has_planet_on_flight_path(outside_pos, Vector2.RIGHT * 400.0, level._level_planets),
		"луч в сторону поля планеты впереди должен считаться пересечением"
	)
	_check(
		not HeroPhysics.has_planet_on_flight_path(outside_pos, Vector2.RIGHT * 30.0, [planet], 8.0),
		"слишком долгий подлёт сверх max_approach_time не должен продлевать ожидание"
	)
	_check(
		not HeroPhysics.has_planet_on_flight_path(outside_pos, Vector2.LEFT * 400.0, [planet]),
		"планета позади вектора скорости не должна считаться пересечением"
	)
	_check(
		not HeroPhysics.has_planet_on_flight_path(outside_pos, Vector2.UP * 400.0, [planet]),
		"полёт мимо поля планеты не должен считаться пересечением"
	)
	_check(
		not HeroPhysics.has_planet_on_flight_path(outside_pos, Vector2.RIGHT * 10.0, [planet]),
		"слишком медленный полёт не должен продлевать ожидание"
	)
	planet._broken = true
	_check(
		not HeroPhysics.has_planet_on_flight_path(outside_pos, Vector2.RIGHT * 400.0, [planet]),
		"разрушенная планета не должна считаться пересечением"
	)
	planet._broken = false

	var was_repulsor := planet.definition.is_repulsor
	planet.definition.is_repulsor = true
	_check(
		not HeroPhysics.has_planet_on_flight_path(outside_pos, Vector2.RIGHT * 400.0, [planet]),
		"планета-репульсор не должна считаться пересечением"
	)
	planet.definition.is_repulsor = was_repulsor


func _test_void_flight_timeout(level: Level) -> void:
	var initial_lives := level.lives
	var original_max_time := level.max_void_flight_time
	level.max_void_flight_time = 0.2

	var hero := level.hero
	var planet := level.start_planet
	var field_radius := (planet.field_shape.shape as CircleShape2D).radius
	hero.respawn_pending = false
	hero.current_surface_planet = null
	hero.hero_state = Hero.HeroState.FLYING
	hero.active_planets.clear()

	# Полёт в сторону поля планеты впереди не должен приводить к потере жизни.
	var approach_pos := planet.global_position + Vector2(-field_radius - 150.0, 0.0)
	PhysicsServer2D.body_set_state(hero.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0.0, approach_pos))
	PhysicsServer2D.body_set_state(hero.get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.RIGHT * 300.0)
	hero.global_position = approach_pos
	hero.linear_velocity = Vector2.RIGHT * 300.0
	level.void_flight_timer = 0.0

	for _frame in 18:
		await physics_frame

	_check(level.lives == initial_lives, "полёт к полю планеты впереди не должен отнимать жизнь")
	_check(is_zero_approx(level.void_flight_timer), "при пересечении с полем планеты таймер должен сбрасываться")

	# Полёт в пустоту без пересечений должен отнимать жизнь по таймеру.
	var void_pos := planet.global_position + Vector2(-field_radius - 100.0, 0.0)
	hero.respawn_pending = false
	hero.current_surface_planet = null
	hero.hero_state = Hero.HeroState.FLYING
	hero.active_planets.clear()
	PhysicsServer2D.body_set_state(hero.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0.0, void_pos))
	PhysicsServer2D.body_set_state(hero.get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.UP * 50.0)
	hero.global_position = void_pos
	hero.linear_velocity = Vector2.UP * 50.0
	level.void_flight_timer = 0.0

	for _frame in 18:
		await physics_frame

	_check(level.lives == initial_lives - 1, "полёт в пустоту без пересечений должен отнимать жизнь по таймеру")
	level.max_void_flight_time = original_max_time
	level.lives = initial_lives
	level.life_loss_pending = false
	level.void_flight_timer = 0.0
	hero.respawn(level.spawn_transform, level.start_planet)
	await physics_frame


func _jump_event(pressed: bool) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = &"jump"
	event.pressed = pressed
	return event


func _check(condition: bool, message: String) -> void:
	if condition:
		return
	failures += 1
	printerr("FAIL: " + message)
