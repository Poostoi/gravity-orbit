class_name Level
extends Node2D

const GravityFieldsScript := preload("res://scripts/gravity_fields.gd")

signal lives_changed(value: int)
signal game_over
signal level_completed(score: int, max_score: int)
signal restart_requested
signal next_requested
signal selection_requested

@export_range(0, 99, 1) var level_number := 0
@export_range(-1, 3, 1) var background_sector_override := -1
@export_range(1, 10, 1) var initial_lives := 3
@export var map_padding := 350.0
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
var life_loss_pending := false
var revive_used := false


func _ready() -> void:
	lives = initial_lives
	if not _validate_level_planets():
		return
	hero.takeoff.connect(_on_hero_takeoff)
	background_music.start_music()

	current_planet = start_planet
	spawn_transform = hero.get_surface_spawn_transform(start_planet, hero.global_position)
	for planet in lantern_planets:
		lit_lanterns[planet] = false
	hero.landed.connect(_on_hero_landed)
	hero.respawn(spawn_transform, current_planet)
	if gravity_fields != null:
		var level_planets: Array[Planet] = []
		for child in planets.get_children():
			var planet := child as Planet
			if planet != null:
				level_planets.append(planet)
				planet.crumbled.connect(_on_planet_crumbled)
		gravity_fields.setup(level_planets)
	else:
		for child in planets.get_children():
			var planet := child as Planet
			if planet != null:
				planet.crumbled.connect(_on_planet_crumbled)
	planet_markers.set_level_markers(lantern_planets, finish_planet)
	var world_bounds := _calculate_world_bounds()
	_apply_world_bounds(world_bounds)
	game_camera.set_world_bounds(world_bounds)
	_apply_background_bounds(game_camera.get_coverage_bounds(world_bounds))
	game_camera.reset_to_surface(current_planet)
	map_bounds.body_exited.connect(_on_map_bounds_body_exited)
	lives_changed.emit(lives)


func _exit_tree() -> void:
	stop_music()


func _process(delta: float) -> void:
	if not is_game_over and not is_level_completed:
		elapsed_time += delta
	if gravity_fields != null:
		gravity_fields.update_reactivity(hero, delta)


func stop_music() -> void:
	if is_instance_valid(background_music):
		background_music.stop()


func _on_map_bounds_body_exited(body: Node2D) -> void:
	if body != hero or is_game_over or is_level_completed or life_loss_pending:
		return

	life_loss_pending = true
	_lose_life.call_deferred()


func _lose_life() -> void:
	background_music.on_life_lost()
	lives -= 1
	lives_changed.emit(lives)

	if lives == 0:
		is_game_over = true
		game_over.emit()
		return

	for child in planets.get_children():
		var planet := child as Planet
		if planet != null:
			planet.reset_state()
	hero.respawn(spawn_transform, current_planet)
	game_camera.reset_to_surface(current_planet)
	life_loss_pending = false


func can_revive() -> bool:
	return is_game_over and not is_level_completed and not revive_used and current_planet != null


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
	return true


func _on_hero_landed(planet: Planet) -> void:
	if is_game_over or is_level_completed:
		return
	var is_new_planet := planet != current_planet
	background_music.on_landed(is_new_planet)
	planet.on_hero_landed()

	if not planet.is_fragile():
		current_planet = planet
		spawn_transform = hero.get_surface_spawn_transform(planet, hero.global_position)

	if lit_lanterns.has(planet):
		if not lit_lanterns[planet]:
			lit_lanterns[planet] = true
			score += 1
			planet_markers.light_lantern(planet)

	if planet == finish_planet:
		is_level_completed = true
		level_completed.emit(score, lantern_planets.size())


func _on_planet_crumbled(planet: Planet) -> void:
	hero.release_from_broken_planet(planet)
	hero.unregister_gravity_field(planet)


func _on_hero_takeoff() -> void:
	background_music.on_takeoff()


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
		var planet_bounds := Rect2(planet.global_position - extent, extent * 2.0)
		result = result.merge(planet_bounds) if has_planet else planet_bounds
		has_planet = true

	if not has_planet:
		return Rect2(Vector2.ZERO, get_viewport_rect().size)

	return result.grow(map_padding)


func _apply_world_bounds(bounds: Rect2) -> void:
	map_bounds.global_position = bounds.get_center()
	(map_bounds_shape.shape as RectangleShape2D).size = bounds.size


func _apply_background_bounds(bounds: Rect2) -> void:
	background.configure(bounds, level_number, game_camera, background_sector_override)
