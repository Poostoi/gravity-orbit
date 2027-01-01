class_name GameCamera
extends Camera2D

@export_range(0.1, 2.0, 0.01) var overview_zoom := 0.70
@export_range(0.1, 2.0, 0.01) var charge_zoom := 0.65
@export_range(0.1, 2.0, 0.01) var takeoff_zoom := 1.07
@export_range(0.1, 2.0, 0.01) var flight_zoom := 1.02
@export var takeoff_zoom_duration := 0.2
@export var takeoff_settle_duration := 0.18
@export var landing_zoom_duration := 0.65
@export var charge_zoom_speed := 3.0
@export var ground_zoom_speed := 3.0
@export var flight_follow_speed := 7.0
@export var ground_follow_speed := 2.5
@export var look_ahead_time := 0.45
@export var max_look_ahead := 420.0
@export var look_ahead_speed := 3.0
@export var look_ahead_return_speed := 2.0
@export var composition_lead := 0.35
@export var dead_zone_ratio := Vector2(0.14, 0.18)
@export_range(0.0, 1.0, 0.01) var ground_world_bias := 0.2
@export var max_ground_world_pull := 140.0

@onready var level: Level = get_parent()

var framing_anchor := Vector2.ZERO
var look_ahead := Vector2.ZERO
var was_flying := false
var world_center := Vector2.ZERO
var previous_hero_state := -1
var takeoff_zoom_elapsed := -1.0
var landing_zoom_elapsed := -1.0
var zoom_transition_start := 1.0


func _ready() -> void:
	zoom = Vector2.ONE * overview_zoom


func _physics_process(delta: float) -> void:
	if level.hero == null:
		return

	var hero_state := level.hero.hero_state
	var is_flying := hero_state == Hero.HeroState.FLYING
	if is_flying:
		_update_framing_anchor(level.hero.global_position)
	elif was_flying or (level.hero.current_surface_planet != null and level.hero.current_surface_planet.is_moving()):
		framing_anchor = _calculate_surface_focus(level.hero.current_surface_planet)
	_update_look_ahead(is_flying, delta)

	var target_position := framing_anchor + look_ahead * composition_lead
	var follow_speed := flight_follow_speed if is_flying else ground_follow_speed
	var position_weight := 1.0 - exp(-follow_speed * delta)
	global_position = global_position.lerp(target_position, position_weight)

	_update_zoom(hero_state, delta)
	was_flying = is_flying
	previous_hero_state = hero_state


func set_world_bounds(bounds: Rect2) -> void:
	world_center = bounds.get_center()
	var camera_bounds := get_coverage_bounds(bounds)
	limit_left = floori(camera_bounds.position.x)
	limit_top = floori(camera_bounds.position.y)
	limit_right = ceili(camera_bounds.end.x)
	limit_bottom = ceili(camera_bounds.end.y)


func get_coverage_bounds(bounds: Rect2) -> Rect2:
	var half_view := get_viewport_rect().size / (overview_zoom * 2.0)
	return Rect2(bounds.position - half_view, bounds.size + half_view * 2.0)


func reset_to_surface(planet: Planet) -> void:
	if level.hero == null:
		return

	var target_position := _calculate_surface_focus(planet)
	global_position = target_position
	framing_anchor = target_position
	look_ahead = Vector2.ZERO
	was_flying = false
	previous_hero_state = level.hero.hero_state
	takeoff_zoom_elapsed = -1.0
	landing_zoom_elapsed = -1.0
	offset = Vector2.ZERO
	zoom = Vector2.ONE * overview_zoom
	reset_smoothing()


func _calculate_surface_focus(planet: Planet) -> Vector2:
	if planet == null:
		return level.hero.global_position

	var pull := (world_center - planet.global_position) * ground_world_bias
	return planet.global_position + pull.limit_length(max_ground_world_pull)


func _update_framing_anchor(hero_position: Vector2) -> void:
	var view_size := get_viewport_rect().size / maxf(zoom.x, 0.001)
	var dead_zone_half_size := view_size * dead_zone_ratio * 0.5
	var offset := hero_position - framing_anchor

	if absf(offset.x) > dead_zone_half_size.x:
		framing_anchor.x = hero_position.x - signf(offset.x) * dead_zone_half_size.x
	if absf(offset.y) > dead_zone_half_size.y:
		framing_anchor.y = hero_position.y - signf(offset.y) * dead_zone_half_size.y


func _update_look_ahead(is_flying: bool, delta: float) -> void:
	var target := Vector2.ZERO
	var speed := look_ahead_return_speed
	if is_flying:
		target = (level.hero.linear_velocity * look_ahead_time).limit_length(max_look_ahead)
		speed = look_ahead_speed

	var weight := 1.0 - exp(-speed * delta)
	look_ahead = look_ahead.lerp(target, weight)


func _update_zoom(hero_state: Hero.HeroState, delta: float) -> void:
	if hero_state == Hero.HeroState.FLYING and previous_hero_state != Hero.HeroState.FLYING:
		takeoff_zoom_elapsed = 0.0
		landing_zoom_elapsed = -1.0
		zoom_transition_start = zoom.x
	elif previous_hero_state == Hero.HeroState.FLYING and hero_state != Hero.HeroState.FLYING:
		takeoff_zoom_elapsed = -1.0
		landing_zoom_elapsed = 0.0
		zoom_transition_start = zoom.x

	if hero_state == Hero.HeroState.CHARGING or hero_state == Hero.HeroState.LAUNCHING:
		landing_zoom_elapsed = -1.0
		_set_smooth_zoom(charge_zoom, charge_zoom_speed, delta)
	elif hero_state == Hero.HeroState.FLYING:
		_update_takeoff_zoom(delta)
	elif landing_zoom_elapsed >= 0.0:
		_update_landing_zoom(delta)
	else:
		_set_smooth_zoom(overview_zoom, ground_zoom_speed, delta)


func _update_takeoff_zoom(delta: float) -> void:
	if takeoff_zoom_elapsed < 0.0:
		zoom = Vector2.ONE * flight_zoom
		return

	takeoff_zoom_elapsed += delta
	if takeoff_zoom_elapsed < takeoff_zoom_duration:
		var progress := takeoff_zoom_elapsed / maxf(takeoff_zoom_duration, 0.001)
		var eased := 1.0 - pow(1.0 - progress, 3.0)
		zoom = Vector2.ONE * lerpf(zoom_transition_start, takeoff_zoom, eased)
		return

	var settle_elapsed := takeoff_zoom_elapsed - takeoff_zoom_duration
	if settle_elapsed < takeoff_settle_duration:
		var progress := settle_elapsed / maxf(takeoff_settle_duration, 0.001)
		var eased := smoothstep(0.0, 1.0, progress)
		zoom = Vector2.ONE * lerpf(takeoff_zoom, flight_zoom, eased)
		return

	takeoff_zoom_elapsed = -1.0
	zoom = Vector2.ONE * flight_zoom


func _update_landing_zoom(delta: float) -> void:
	landing_zoom_elapsed += delta
	var progress := clampf(landing_zoom_elapsed / maxf(landing_zoom_duration, 0.001), 0.0, 1.0)
	var eased := 0.5 - cos(progress * PI) * 0.5
	zoom = Vector2.ONE * lerpf(zoom_transition_start, overview_zoom, eased)
	if progress >= 1.0:
		landing_zoom_elapsed = -1.0


func _set_smooth_zoom(target: float, speed: float, delta: float) -> void:
	var weight := 1.0 - exp(-speed * delta)
	zoom = Vector2.ONE * lerpf(zoom.x, target, weight)
