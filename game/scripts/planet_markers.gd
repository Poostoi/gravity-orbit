class_name PlanetMarkers
extends Node2D

const FINISH_FLAG: Texture2D = preload("res://assets/sprites/markers/finish-flag.png")
const LANTERN_STATES: Texture2D = preload("res://assets/sprites/markers/lantern-states.png")

const FINISH_SIZE := Vector2(65.5, 60.0)
const LANTERN_SIZE := Vector2(50.0, 66.67)
const LANTERN_FRAME_SIZE := Vector2(768.0, 1024.0)
const FINISH_SURFACE_INSET := 2.0
const LANTERN_SURFACE_OFFSET := 10.0
const LANTERN_FLOAT_DISTANCE := 6.0
const LANTERN_SECONDARY_FLOAT_DISTANCE := 2.0
const LANTERN_SWAY_DISTANCE := 4.0

var lantern_planets: Array[Planet] = []
var lit_lanterns: Dictionary = {}
var finish_planet: Planet
var lantern_float_time := 0.0


func set_level_markers(lanterns: Array[Planet], finish: Planet) -> void:
	lantern_planets = lanterns
	finish_planet = finish
	lit_lanterns.clear()
	for planet in lantern_planets:
		lit_lanterns[planet] = false
	queue_redraw()


func light_lantern(planet: Planet) -> void:
	if lit_lanterns.has(planet):
		lit_lanterns[planet] = true
		queue_redraw()


func _process(delta: float) -> void:
	if lantern_planets.is_empty():
		return

	lantern_float_time += delta
	queue_redraw()


func _draw() -> void:
	for planet in lantern_planets:
		if planet == null or planet.is_broken():
			continue
		_draw_lantern(planet, lit_lanterns.get(planet, false))

	if finish_planet != null:
		_draw_finish_flag(finish_planet)


func _draw_lantern(planet: Planet, is_lit: bool) -> void:
	var center := to_local(planet.global_position)
	var outward := Vector2.UP.rotated(planet.global_rotation)
	var tangent := Vector2(-outward.y, outward.x)
	var phase := lantern_float_time + planet.global_position.dot(Vector2(0.011, 0.017))
	var float_offset := LANTERN_SURFACE_OFFSET
	float_offset += sin(phase * 1.1) * LANTERN_FLOAT_DISTANCE
	float_offset += sin(phase * 2.37 + 1.4) * LANTERN_SECONDARY_FLOAT_DISTANCE
	var sway_offset := sin(phase * 0.73 + 0.8) * LANTERN_SWAY_DISTANCE
	sway_offset += sin(phase * 1.91) * 1.5
	var base := center + outward * (planet.radius + float_offset) + tangent * sway_offset
	var source_x := LANTERN_FRAME_SIZE.x if is_lit else 0.0
	var source := Rect2(Vector2(source_x, 0.0), LANTERN_FRAME_SIZE)

	draw_set_transform_matrix(Transform2D(tangent, -outward, base))
	draw_texture_rect_region(
		LANTERN_STATES,
		Rect2(Vector2(-LANTERN_SIZE.x * 0.5, -LANTERN_SIZE.y), LANTERN_SIZE),
		source
	)
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_finish_flag(planet: Planet) -> void:
	var center := to_local(planet.global_position)
	var outward := Vector2(0.55, -0.835).normalized()
	var tangent := Vector2(outward.y, -outward.x)
	var base := center + outward * (planet.radius - FINISH_SURFACE_INSET)

	draw_set_transform_matrix(Transform2D(tangent, -outward, base))
	draw_texture_rect(
		FINISH_FLAG,
		Rect2(Vector2(-FINISH_SIZE.x * 0.15, -FINISH_SIZE.y), FINISH_SIZE),
		false
	)
	draw_set_transform_matrix(Transform2D.IDENTITY)
