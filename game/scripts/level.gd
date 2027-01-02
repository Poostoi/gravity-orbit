class_name Level
extends Node2D

const GravityFieldsScript := preload("res://scripts/gravity_fields.gd")

signal lives_changed(value: int)
signal lanterns_changed(lit_count: int, total_count: int)
signal game_over
signal level_completed(score: int, max_score: int)
signal restart_requested
signal next_requested
signal selection_requested

@export_range(0, 99, 1) var level_number := 0
@export var level_id := ""
@export var challenge_type := ""
@export_range(0, 10, 1) var challenge_sector := 0
@export_range(0, 99, 1) var unlock_lanterns := 0
@export var display_code := ""
@export var display_title := ""
@export_range(0.0, 600.0, 0.5) var time_limit := 0.0
@export var seal_id := ""
@export_range(-1, 3, 1) var background_sector_override := -1
@export_range(1, 10, 1) var initial_lives := 3
@export var map_padding := 350.0
@export var max_void_flight_time := 3.0
@export var max_approach_flight_time := 8.0
@export var lantern_planets: Array[Planet] = []
@export var start_planet: Planet
@export var finish_planet: Planet

@onready var hero: Hero = $Hero
@onready var map_bounds: Area2D = $MapBounds
@onready var map_bounds_shape: CollisionShape2D = $MapBounds/CollisionShape2D
@onready var background: SpaceBackground = $Background
@onready var planet_markers = $PlanetMarkers
@onready var planets: Node2D = $Planets
@onready var game_camera = $GameCamera
@onready var background_music: AdaptiveMusic = $BackgroundMusic
@onready var gravity_fields: GravityFieldsScript = get_node_or_null("GravityFields")

var lives: int
var score := 0
var current_planet: Planet
var spawn_transform: Transform2D
var lit_lanterns: Dictionary = {}
var is_game_over := false
var is_level_completed := false
var has_next_level := false
var best_score := 0
var elapsed_time := 0.0
var best_time := -1.0
var is_time_out := false
var life_loss_pending := false
var revive_used := false
var void_flight_timer := 0.0
var _level_planets: Array[Planet] = []
var _grounded_wait_sec := 0.0
var _pending_life_loss_reason := "unknown"
var _world_bounds := Rect2()


func _ready() -> void:
	lives = initial_lives
	if not _validate_level_planets():
		return
	hero.takeoff.connect(_on_hero_takeoff)
	hero.charge_cancelled.connect(_on_hero_charge_cancelled)
	background_music.start_music()

	current_planet = start_planet
	spawn_transform = hero.get_surface_spawn_transform(start_planet, hero.global_position)
	for planet in lantern_planets:
		lit_lanterns[planet] = false
	hero.landed.connect(_on_hero_landed)
	hero.respawn(spawn_transform, current_planet)
	_level_planets.clear()
	for child in planets.get_children():
		var planet := child as Planet
		if planet != null:
			_level_planets.append(planet)
			planet.crumbled.connect(_on_planet_crumbled)
	if gravity_fields != null:
		gravity_fields.setup(_level_planets)
	planet_markers.set_level_markers(lantern_planets, finish_planet)
	_world_bounds = _calculate_world_bounds()
	_apply_world_bounds(_world_bounds)
	game_camera.set_world_bounds(_world_bounds)
	_apply_background_bounds(game_camera.get_coverage_bounds(_world_bounds))
	game_camera.reset_to_surface(current_planet)
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	map_bounds.body_exited.connect(_on_map_bounds_body_exited)
	lives_changed.emit(lives)


func _on_viewport_size_changed() -> void:
	if is_inside_tree() and is_instance_valid(game_camera) and _world_bounds.has_area():
		game_camera.set_world_bounds(_world_bounds)


func _exit_tree() -> void:
	stop_music()


func _process(delta: float) -> void:
	if not is_game_over and not is_level_completed:
		elapsed_time += delta
		var t := _telemetry()
		if has_time_limit() and elapsed_time >= time_limit:
			elapsed_time = time_limit
			is_time_out = true
			is_game_over = true
			background_music.on_life_lost()
			if t != null:
				t.track_level_fail("timeout", elapsed_time, score, lantern_planets.size())
			game_over.emit()
		elif hero.hero_state == Hero.HeroState.GROUNDED:
			_grounded_wait_sec += delta
			if t != null:
				t.check_idle_stuck(_planet_id(current_planet), _grounded_wait_sec)
		else:
			_grounded_wait_sec = 0.0
	if gravity_fields != null:
		gravity_fields.update_reactivity(hero, delta)


func _physics_process(delta: float) -> void:
	_update_void_flight_timer(delta)


func _update_void_flight_timer(delta: float) -> void:
	if is_game_over or is_level_completed or life_loss_pending or current_planet == null:
		void_flight_timer = 0.0
		return
	if hero.hero_state != Hero.HeroState.FLYING or not hero.active_planets.is_empty():
		void_flight_timer = 0.0
		return
	if HeroPhysics.has_planet_on_flight_path(
		hero.global_position, hero.linear_velocity, _level_planets, max_approach_flight_time
	):
		void_flight_timer = 0.0
		return

	void_flight_timer += delta
	if void_flight_timer >= max_void_flight_time:
		void_flight_timer = 0.0
		life_loss_pending = true
		_pending_life_loss_reason = "void_flight"
		_lose_life.call_deferred()


func stop_music() -> void:
	if is_instance_valid(background_music):
		background_music.stop()


func _on_map_bounds_body_exited(body: Node2D) -> void:
	if body != hero or is_game_over or is_level_completed or life_loss_pending:
		return

	life_loss_pending = true
	_pending_life_loss_reason = "map_bounds"
	_lose_life.call_deferred()


func _lose_life() -> void:
	if is_game_over or is_level_completed:
		return
	background_music.on_life_lost()
	lives -= 1
	lives_changed.emit(lives)

	var t := _telemetry()
	if t != null:
		t.track_life_lost(_pending_life_loss_reason, _planet_id(current_planet), lives)
	_pending_life_loss_reason = "unknown"
	_grounded_wait_sec = 0.0

	if lives == 0:
		is_game_over = true
		if t != null:
			t.track_level_fail("lives_depleted", elapsed_time, score, lantern_planets.size())
		game_over.emit()
		return

	for child in planets.get_children():
		var planet := child as Planet
		if planet != null:
			planet.reset_state()
	hero.respawn(spawn_transform, current_planet)
	game_camera.reset_to_surface(current_planet)
	life_loss_pending = false


func is_bonus_level() -> bool:
	return not level_id.is_empty()


func has_time_limit() -> bool:
	return time_limit > 0.0


func get_remaining_time() -> float:
	return maxf(0.0, time_limit - elapsed_time) if has_time_limit() else 0.0


func can_revive() -> bool:
	return is_game_over and not is_level_completed and not revive_used and not is_time_out and current_planet != null


func revive() -> bool:
	if not can_revive():
		return false

	revive_used = true
	is_game_over = false
	life_loss_pending = false
	lives = 1
	lives_changed.emit(lives)
	for child in planets.get_children():
		var planet := child as Planet
		if planet != null:
			planet.reset_state()
	hero.respawn(spawn_transform, current_planet)
	game_camera.reset_to_surface(current_planet)
	_grounded_wait_sec = 0.0
	var t := _telemetry()
	if t != null:
		t.track_revive_used(_planet_id(current_planet))
	return true


func _on_hero_landed(planet: Planet) -> void:
	if is_game_over or is_level_completed:
		return
	var is_new_planet := planet != current_planet
	background_music.on_landed(is_new_planet)
	planet.on_hero_landed()

	var is_checkpoint := not planet.is_fragile() and not planet.is_moving()
	if is_checkpoint:
		current_planet = planet
		spawn_transform = hero.get_surface_spawn_transform(planet, hero.global_position)

	var lit_now := false
	if lit_lanterns.has(planet):
		if not lit_lanterns[planet]:
			lit_lanterns[planet] = true
			lit_now = true
			score += 1
			planet_markers.light_lantern(planet)
			lanterns_changed.emit(score, lantern_planets.size())

	_grounded_wait_sec = 0.0
	var t := _telemetry()
	if t != null:
		t.track_planet_landed(
			_planet_id(planet),
			is_new_planet,
			is_checkpoint,
			lit_now,
			score,
			lantern_planets.size()
		)

	if planet == finish_planet:
		is_level_completed = true
		level_completed.emit(score, lantern_planets.size())


func _on_planet_crumbled(planet: Planet) -> void:
	hero.release_from_broken_planet(planet)
	hero.unregister_gravity_field(planet)


func _on_hero_takeoff() -> void:
	background_music.on_takeoff()
	_grounded_wait_sec = 0.0
	var t := _telemetry()
	if t != null:
		var from_planet := hero.departing_planet if hero.departing_planet != null else current_planet
		t.track_jump_takeoff(_planet_id(from_planet), hero.last_takeoff_charge_ratio, hero.jump_speed)


func _on_hero_charge_cancelled(charge_ratio: float) -> void:
	var t := _telemetry()
	if t != null:
		t.track_charge_cancel(_planet_id(current_planet), charge_ratio)


func _planet_id(planet: Planet) -> String:
	return String(planet.name) if planet != null else ""


func _telemetry() -> Node:
	return get_node_or_null("/root/Telemetry")


func _validate_level_planets() -> bool:
	if start_planet == null or finish_planet == null:
		push_error("Level: стартовая или конечная планета не назначена")
		return false

	for planet in lantern_planets:
		if planet == null or lantern_planets.count(planet) > 1:
			push_error("Level: список фонарей содержит пустую или повторяющуюся планету")
			return false

	return true


func _calculate_world_bounds() -> Rect2:
	var result := Rect2()
	var has_planet := false

	for child in planets.get_children():
		var planet := child as Planet
		if planet == null:
			continue

		var field_radius := (planet.field_shape.shape as CircleShape2D).radius
		var extent := Vector2.ONE * field_radius
		var origin := planet.get_orbit_origin()
		var sweep := Vector2.ZERO
		if planet.is_moving():
			var def := planet.definition
			sweep = Vector2(absf(def.orbit_axis_a.x) + absf(def.orbit_axis_b.x), absf(def.orbit_axis_a.y) + absf(def.orbit_axis_b.y))
		var planet_bounds := Rect2(origin - extent - sweep, (extent + sweep) * 2.0)
		result = result.merge(planet_bounds) if has_planet else planet_bounds
		has_planet = true

	if not has_planet:
		return Rect2(Vector2.ZERO, get_viewport_rect().size)

	return result.grow(map_padding)


func _apply_world_bounds(bounds: Rect2) -> void:
	map_bounds.global_position = bounds.get_center()
	(map_bounds_shape.shape as RectangleShape2D).size = bounds.size


func _apply_background_bounds(bounds: Rect2) -> void:
	var bg_seed_level := level_number
	var sector_ov := background_sector_override
	if level_number <= 0 and is_bonus_level():
		bg_seed_level = 100 + challenge_sector * 10 + (1 if challenge_type == "speed" else 2)
		if sector_ov < 0 and challenge_sector > 0:
			sector_ov = challenge_sector - 1
	background.configure(bounds, bg_seed_level, game_camera, sector_ov)
