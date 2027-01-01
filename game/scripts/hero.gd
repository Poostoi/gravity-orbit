class_name Hero
extends RigidBody2D

enum HeroState {
	FLYING,
	LANDING,
	GROUNDED,
	CHARGING,
	LAUNCHING
}

signal charge_ratio_changed(ratio: float)
signal charge_cancelled(charge_ratio: float)
signal landed(planet: Planet)
signal takeoff

@export var min_jump_time: float = 0.25
@export var max_charge_time: float = 2.05
@export var min_jump_speed: float = 300.0
@export var max_jump_speed: float = 900.0
@export var tangential_velocity_factor: float = 0.45
@export var tangential_velocity_cap: float = 260.0
@export var takeoff_frame: int = 3

@export var turn_speed_degrees: float = 180.0
@export var max_arrival_turn_speed_degrees: float = 720.0
@export var surface_align_turn_speed_degrees: float = 900.0
@export var landing_prepare_gravity_strength: float = 600.0

@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var collision_shape: CollisionShape2D = $CollisionShape2D
@onready var flyby_sfx: AudioStreamPlayer = $FlybySfx

var hero_state: HeroState = HeroState.FLYING
var active_planets: Array[Planet] = []
var current_surface_planet: Planet = null
var departing_planet: Planet = null
var departing_clear_frames := 0
var ignored_surface_body: StaticBody2D = null
var surface_distance := 0.0
var surface_local_angle := 0.0
var charge_time := 0.0
var jump_speed := 0.0
var launch_charge_ratio := 0.0
var last_takeoff_charge_ratio := 0.0
var jump_queued := false
var respawn_pending := false
var respawn_transform := Transform2D.IDENTITY

func _ready() -> void:
	animated_sprite.animation_finished.connect(_on_animation_finished)
	animated_sprite.play("flight")


func _physics_process(_delta: float) -> void:
	if hero_state == HeroState.CHARGING and not Input.is_action_pressed("jump"):
		_release_jump()


func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	if respawn_pending:
		state.transform = respawn_transform
		state.linear_velocity = Vector2.ZERO
		state.angular_velocity = 0.0
		respawn_pending = false

	var body_position := state.transform.origin
	_update_departing_planet(state, body_position)

	if hero_state == HeroState.CHARGING:
		charge_time = minf(charge_time + state.step, max_charge_time)
		_send_charge_progress()

	_apply_takeoff(state, body_position)
	_land_on_surface_contact(state, body_position)

	var total_gravity := Vector2.ZERO
	if current_surface_planet == null:
		total_gravity = HeroPhysics.calculate_gravity(body_position, active_planets)
		state.apply_central_force(total_gravity * mass)

	var landing_gravity := total_gravity
	if current_surface_planet == null:
		landing_gravity = HeroPhysics.calculate_landing_gravity(body_position, active_planets)
	_follow_surface(state)
	_update_rotation(state, state.transform.origin, total_gravity)
	_update_flight_animation(state.linear_velocity, landing_gravity)

func _on_animation_finished() -> void:
	if animated_sprite.animation != &"land":
		return
	if hero_state != HeroState.LANDING:
		return
	if current_surface_planet == null:
		return

	hero_state = HeroState.GROUNDED
	animated_sprite.play("idle")
	if jump_queued:
		jump_queued = false
		if Input.is_action_pressed("jump"):
			_start_charge()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("jump"):
		if hero_state == HeroState.GROUNDED:
			_start_charge()
		elif hero_state == HeroState.LANDING:
			jump_queued = true

	if event.is_action_released("jump"):
		jump_queued = false
		_release_jump()


func _start_charge() -> void:
	hero_state = HeroState.CHARGING
	charge_time = 0.0
	_send_charge_progress()
	animated_sprite.play("charge")


func _release_jump() -> void:
	if hero_state != HeroState.CHARGING:
		return

	jump_speed = HeroPhysics.calculate_jump_speed(
		charge_time, min_jump_time, max_charge_time, min_jump_speed, max_jump_speed
	)

	if jump_speed == 0.0:
		var cancelled_ratio := clampf(charge_time / maxf(max_charge_time, 0.001), 0.0, 1.0)
		launch_charge_ratio = 0.0
		hero_state = HeroState.GROUNDED
		animated_sprite.play("idle")
		charge_cancelled.emit(cancelled_ratio)
	else:
		var linear_charge := clampf(inverse_lerp(min_jump_time, max_charge_time, charge_time), 0.0, 1.0)
		launch_charge_ratio = pow(linear_charge, 1.3)
		hero_state = HeroState.LAUNCHING
		animated_sprite.play("launch")

	charge_time = 0.0
	_send_charge_progress()


func cancel_charge() -> void:
	jump_queued = false
	if hero_state != HeroState.CHARGING:
		return

	hero_state = HeroState.GROUNDED
	charge_time = 0.0
	jump_speed = 0.0
	launch_charge_ratio = 0.0
	animated_sprite.play("idle")
	_send_charge_progress()


func get_surface_spawn_transform(planet: Planet, marker_position: Vector2) -> Transform2D:
	var outward := marker_position - planet.global_position
	if outward.is_zero_approx():
		outward = Vector2.UP
	else:
		outward = outward.normalized()

	var position := planet.global_position + outward * _get_surface_distance(planet)
	var rotation_angle := (-outward).angle() - PI / 2.0
	return Transform2D(rotation_angle, position)


func respawn(target_transform: Transform2D, target_planet: Planet) -> void:
	respawn_transform = target_transform
	respawn_pending = true
	sleeping = false

	hero_state = HeroState.GROUNDED
	active_planets.clear()
	register_gravity_field(target_planet)
	current_surface_planet = target_planet
	departing_planet = null
	departing_clear_frames = 0
	_set_surface_collision_exception(target_planet)
	surface_local_angle = _get_surface_local_angle(target_planet, target_transform.origin)
	surface_distance = target_transform.origin.distance_to(target_planet.global_position)
	charge_time = 0.0
	jump_speed = 0.0
	launch_charge_ratio = 0.0
	jump_queued = false

	animated_sprite.play("idle")
	animated_sprite.frame = 0
	flyby_sfx.stop()
	_send_charge_progress()


func _send_charge_progress() -> void:
	var ratio := charge_time / maxf(max_charge_time, 0.001)
	charge_ratio_changed.emit(clampf(ratio, 0.0, 1.0))
			
func register_gravity_field(planet: Planet) -> void:
	if not active_planets.has(planet):
		active_planets.append(planet)


func unregister_gravity_field(planet: Planet) -> void:
	active_planets.erase(planet)
	
func _apply_takeoff(state: PhysicsDirectBodyState2D, body_position: Vector2) -> void:
	if hero_state != HeroState.LAUNCHING:
		return
	if current_surface_planet == null:
		return
	if animated_sprite.frame < takeoff_frame:
		return

	var outward := (body_position - current_surface_planet.global_position).normalized()
	var surface_velocity := current_surface_planet.get_surface_velocity_at(body_position)
	var effective_jump_speed := jump_speed * current_surface_planet.get_launch_boost_for_direction(outward)
	current_surface_planet.on_hero_departed()

	departing_planet = current_surface_planet
	departing_clear_frames = 0
	state.linear_velocity = HeroPhysics.calculate_launch_velocity(
		outward,
		effective_jump_speed,
		surface_velocity,
		launch_charge_ratio,
		tangential_velocity_factor,
		tangential_velocity_cap
	)
	last_takeoff_charge_ratio = launch_charge_ratio
	launch_charge_ratio = 0.0
	current_surface_planet = null
	hero_state = HeroState.FLYING
	animated_sprite.play("flight")
	takeoff.emit()


func _update_departing_planet(state: PhysicsDirectBodyState2D, body_position: Vector2) -> void:
	if departing_planet == null:
		return

	var half_size := (collision_shape.shape as RectangleShape2D).size * 0.5
	var separation_distance := departing_planet.radius + half_size.length()

	if body_position.distance_to(departing_planet.global_position) <= separation_distance:
		departing_clear_frames = 0
		return

	for contact_index in state.get_contact_count():
		var surface := state.get_contact_collider_object(contact_index) as Node
		if surface != null and surface.get_parent() == departing_planet:
			departing_clear_frames = 0
			return

	departing_clear_frames += 1
	if departing_clear_frames >= 2:
		_clear_surface_collision_exception()
		departing_planet = null
		departing_clear_frames = 0


func _land_on_surface_contact(state: PhysicsDirectBodyState2D, body_position: Vector2) -> void:
	if hero_state != HeroState.FLYING:
		return

	for contact_index in state.get_contact_count():
		var surface := state.get_contact_collider_object(contact_index) as Node
		if surface == null:
			continue
		var planet := surface.get_parent() as Planet
		if _land_on_planet(planet, body_position):
			return


func _land_on_planet(planet: Planet, body_position: Vector2) -> bool:
	if hero_state != HeroState.FLYING or planet == null or planet == departing_planet:
		return false
	if planet.is_repulsor() or planet.is_broken():
		return false

	hero_state = HeroState.LANDING
	departing_planet = null
	departing_clear_frames = 0
	current_surface_planet = planet
	_set_surface_collision_exception(planet)
	surface_local_angle = _get_surface_local_angle(planet, body_position)
	surface_distance = body_position.distance_to(planet.global_position)
	animated_sprite.play("land")
	landed.emit(planet)
	return true


func release_from_broken_planet(planet: Planet) -> void:
	if current_surface_planet != planet:
		return
	var offset := global_position - planet.global_position
	var outward := Vector2.UP if offset.is_zero_approx() else offset.normalized()
	var surface_velocity := planet.get_surface_velocity_at(global_position)
	linear_velocity = surface_velocity * 0.45 + outward * 80.0
	current_surface_planet = null
	departing_planet = null
	departing_clear_frames = 0
	_clear_surface_collision_exception()
	hero_state = HeroState.FLYING
	charge_time = 0.0
	jump_speed = 0.0
	launch_charge_ratio = 0.0
	jump_queued = false
	animated_sprite.play("flight")
	_send_charge_progress()


func _get_surface_local_angle(planet: Planet, body_position: Vector2) -> float:
	var offset := body_position - planet.global_position
	if offset.is_zero_approx():
		return -PI * 0.5 - planet.global_rotation
	return offset.angle() - planet.global_rotation


func _set_surface_collision_exception(planet: Planet) -> void:
	_clear_surface_collision_exception()
	ignored_surface_body = planet.surface_body
	add_collision_exception_with(ignored_surface_body)


func _clear_surface_collision_exception() -> void:
	if ignored_surface_body == null:
		return
	if is_instance_valid(ignored_surface_body):
		remove_collision_exception_with(ignored_surface_body)
	ignored_surface_body = null


func _get_surface_distance(planet: Planet) -> float:
	var clearance := 0.0
	if collision_shape.shape is RectangleShape2D:
		clearance = (collision_shape.shape as RectangleShape2D).size.y * 0.5
	return planet.radius + clearance


func _update_rotation(state: PhysicsDirectBodyState2D, body_position: Vector2, total_gravity: Vector2) -> void:
	var rotation_direction := total_gravity
	var rotation_speed := turn_speed_degrees

	if current_surface_planet != null:
		rotation_direction = current_surface_planet.global_position - body_position
	else:
		rotation_speed = 0.0

		var landing_clearance := 0.0
		if collision_shape.shape is RectangleShape2D:
			landing_clearance = (collision_shape.shape as RectangleShape2D).size.y * 0.5

		for planet in active_planets:
			if planet.is_repulsor() or planet.is_broken():
				continue
			var surface_direction := planet.global_position - body_position
			var surface_gap := surface_direction.length() - planet.radius - landing_clearance
			var field_radius := (planet.field_shape.shape as CircleShape2D).radius
			var turn_distance := maxf(field_radius - planet.radius - landing_clearance, 1.0)
			var proximity := 1.0 - clampf(surface_gap / turn_distance, 0.0, 1.0)
			var distance_factor := smoothstep(0.0, 1.0, proximity)
			var smooth_speed := turn_speed_degrees * distance_factor
			var arrival_speed := HeroPhysics.calculate_arrival_turn_speed(
				state.transform.get_rotation(), rotation_direction, surface_direction,
				state.linear_velocity, total_gravity, surface_gap, state.step
			)
			arrival_speed = minf(arrival_speed, max_arrival_turn_speed_degrees)
			var planet_speed := lerpf(smooth_speed, maxf(smooth_speed, arrival_speed), distance_factor)
			rotation_speed = maxf(rotation_speed, planet_speed)

	var next_angle: float
	if current_surface_planet != null:
		var base_angle := state.transform.get_rotation() + current_surface_planet.last_rotation_delta
		next_angle = HeroPhysics.calculate_surface_rotation(
			base_angle, rotation_direction, surface_align_turn_speed_degrees, state.step
		)
	else:
		next_angle = HeroPhysics.calculate_rotation(
			state.transform.get_rotation(), rotation_direction, rotation_speed, state.step
		)
	state.transform = Transform2D(next_angle, body_position)

func _update_flight_animation(velocity: Vector2, total_gravity: Vector2) -> void:
	if hero_state != HeroState.FLYING:
		return

	var preparing_landing := HeroPhysics.should_prepare_landing(
		velocity,
		total_gravity,
		landing_prepare_gravity_strength
	)
	var next_animation: StringName = &"approach" if preparing_landing else &"flight"

	if animated_sprite.animation != next_animation:
		if animated_sprite.animation == &"approach" and next_animation == &"flight":
			flyby_sfx.play()
		animated_sprite.play(next_animation)
		
func _follow_surface(state: PhysicsDirectBodyState2D) -> void:
	if current_surface_planet == null:
		return

	var world_angle := current_surface_planet.global_rotation + surface_local_angle
	surface_distance = _get_surface_distance(current_surface_planet)
	var target_position := current_surface_planet.global_position + Vector2.RIGHT.rotated(world_angle) * surface_distance
	state.transform = Transform2D(state.transform.get_rotation(), target_position)
	state.linear_velocity = Vector2.ZERO
	state.angular_velocity = 0.0
