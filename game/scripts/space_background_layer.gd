class_name SpaceBackgroundLayer
extends Node2D

const TWINKLE_REDRAW_INTERVAL := 0.05

var parallax_factor := 0.1
var stars: Array[Dictionary] = []
var bright_stars: Array[Dictionary] = []
var distant_moons: Array[Dictionary] = []
var arcs: Array[Dictionary] = []
var guide_lines: Array[Dictionary] = []
var has_twinkle := false
var _time := 0.0
var _redraw_accum := 0.0


func _draw() -> void:
	for star in stars:
		var color: Color = star["color"]
		var speed: float = star["twinkle_speed"]
		if speed > 0.0:
			color.a *= 0.68 + 0.32 * sin(_time * speed + float(star["phase"]))
		draw_circle(star["pos"], star["radius"], color)

	for star in bright_stars:
		var pos: Vector2 = star["pos"]
		var radius: float = star["radius"]
		var color: Color = star["color"]
		var speed: float = star["twinkle_speed"]
		if speed > 0.0:
			color.a *= 0.72 + 0.28 * sin(_time * speed + float(star["phase"]))

		var halo_color := color
		halo_color.a *= 0.22
		draw_circle(pos, radius * 2.6, halo_color)
		draw_circle(pos, radius, color)

		var flare_len: float = star["flare_len"]
		var flare_color := color
		flare_color.a *= 0.45
		draw_line(pos - Vector2(flare_len, 0.0), pos + Vector2(flare_len, 0.0), flare_color, 1.0, false)
		draw_line(pos - Vector2(0.0, flare_len), pos + Vector2(0.0, flare_len), flare_color, 1.0, false)

	for moon in distant_moons:
		var pos: Vector2 = moon["pos"]
		var radius: float = moon["radius"]
		var lit_angle: float = moon["lit_angle"]
		draw_circle(pos, radius, moon["body_color"])
		draw_arc(pos, radius, lit_angle - 1.15, lit_angle + 1.15, 32, moon["rim_color"], 1.4, true)

	for arc in arcs:
		var center: Vector2 = arc["center"]
		var radius: float = arc["radius"]
		var start_angle: float = arc["start_angle"]
		var end_angle: float = arc["end_angle"]
		var color: Color = arc["color"]
		var width: float = arc["width"]
		draw_arc(center, radius, start_angle, end_angle, 72, color, width, true)
		var ticks: int = arc["ticks"]
		if ticks > 0:
			for i in ticks:
				var ratio := float(i + 1) / float(ticks + 1)
				var angle := lerpf(start_angle, end_angle, ratio)
				var dir := Vector2.from_angle(angle)
				var tick_len := 10.0 if i % 2 == 0 else 6.0
				draw_line(center + dir * (radius - tick_len), center + dir * (radius + tick_len), color, width, true)

	for guide in guide_lines:
		draw_dashed_line(guide["from"], guide["to"], guide["color"], guide["width"], guide["dash"], true)


func advance(delta: float) -> void:
	if not has_twinkle:
		return
	_time += delta
	_redraw_accum += delta
	if _redraw_accum >= TWINKLE_REDRAW_INTERVAL:
		_redraw_accum = fmod(_redraw_accum, TWINKLE_REDRAW_INTERVAL)
		queue_redraw()
