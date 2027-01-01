class_name HeroPhysics
extends RefCounted

static func calculate_gravity(body_position: Vector2, planets: Array[Planet]) -> Vector2:
	var total_gravity := Vector2.ZERO

	for planet in planets:
		total_gravity += planet.get_gravity_at(body_position)

	return total_gravity


static func calculate_landing_gravity(body_position: Vector2, planets: Array[Planet]) -> Vector2:
	var total_gravity := Vector2.ZERO

	for planet in planets:
		if planet.is_repulsor():
			continue
		total_gravity += planet.get_gravity_at(body_position)

	return total_gravity


static func calculate_rotation(current_angle: float, direction: Vector2, turn_speed_degrees: float, delta: float) -> float:
	if direction.is_zero_approx():
		return current_angle

	var target_angle := direction.angle() - PI / 2.0
	var turn_step := deg_to_rad(turn_speed_degrees) * delta
	var angle_to_turn := fposmod(current_angle - target_angle, TAU)
	return current_angle - minf(angle_to_turn, turn_step)


static func calculate_surface_rotation(current_angle: float, direction: Vector2, turn_speed_degrees: float, delta: float) -> float:
	if direction.is_zero_approx():
		return current_angle

	var target_angle := direction.angle() - PI / 2.0
	var turn_step := deg_to_rad(turn_speed_degrees) * delta
	return rotate_toward(current_angle, target_angle, turn_step)


static func calculate_arrival_turn_speed(
	current_angle: float,
	rotation_direction: Vector2,
	surface_direction: Vector2,
	velocity: Vector2,
	gravity: Vector2,
	surface_gap: float,
	delta: float
) -> float:
	if rotation_direction.is_zero_approx() or surface_direction.is_zero_approx():
		return 0.0

	var target_angle := rotation_direction.angle() - PI / 2.0
	var angle_to_turn := fposmod(current_angle - target_angle, TAU)
	if is_zero_approx(angle_to_turn):
		return 0.0

	var inward := surface_direction.normalized()
	var approach_speed := velocity.dot(inward)
	var approach_acceleration := maxf(gravity.dot(inward), 0.0)
	var time_to_surface := INF

	if approach_acceleration > 0.0:
		time_to_surface = (
			-approach_speed
			+ sqrt(approach_speed * approach_speed + 2.0 * approach_acceleration * maxf(surface_gap, 0.0))
		) / approach_acceleration
	elif approach_speed > 0.0:
		time_to_surface = maxf(surface_gap, 0.0) / approach_speed

	if is_inf(time_to_surface):
		return 0.0

	return rad_to_deg(angle_to_turn) / maxf(time_to_surface, delta)


static func should_prepare_landing(velocity: Vector2, total_gravity: Vector2, min_gravity_strength: float) -> bool:
	if total_gravity.length() < min_gravity_strength:
		return false

	return velocity.dot(total_gravity) > 0.0

static func calculate_jump_speed(charge_time: float, min_jump_time: float, max_charge_time: float, min_jump_speed: float, max_jump_speed: float) -> float:
	if charge_time < min_jump_time:
		return 0.0

	var charge := clampf(inverse_lerp(min_jump_time, max_charge_time, charge_time), 0.0, 1.0)
	return lerpf(min_jump_speed, max_jump_speed, pow(charge, 1.3))


static func calculate_launch_velocity(
	outward: Vector2,
	jump_speed: float,
	surface_velocity: Vector2,
	charge_ratio: float,
	tangential_factor: float,
	tangential_cap: float
) -> Vector2:
	var tangential := surface_velocity * (tangential_factor * clampf(charge_ratio, 0.0, 1.0))
	if tangential_cap > 0.0 and tangential.length() > tangential_cap:
		tangential = tangential.normalized() * tangential_cap
	return outward * jump_speed + tangential


static func has_planet_on_flight_path(
	position: Vector2,
	velocity: Vector2,
	planets: Array[Planet],
	max_approach_time: float = 8.0,
	min_speed: float = 20.0
) -> bool:
	var speed := velocity.length()
	if speed < min_speed:
		return false

	var direction := velocity / speed
	for planet in planets:
		if planet == null or planet.is_broken() or planet.is_repulsor() or planet.field_shape == null:
			continue
		var field_shape := planet.field_shape.shape as CircleShape2D
		if field_shape == null:
			continue

		var field_radius := field_shape.radius
		var to_planet := planet.global_position - position
		var along := to_planet.dot(direction)
		if along <= 0.0:
			continue

		var perp_sq := maxf(to_planet.length_squared() - along * along, 0.0)
		var radius_sq := field_radius * field_radius
		if perp_sq > radius_sq:
			continue

		var entry_distance := maxf(along - sqrt(radius_sq - perp_sq), 0.0)
		if entry_distance / speed <= max_approach_time:
			return true

	return false
