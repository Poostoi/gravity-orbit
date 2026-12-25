extends Control

@export var color := Color(0.95, 0.08, 0.12)
@export var outline_color := Color.BLACK
@export_range(1.0, 6.0, 0.5) var outline_width := 3.0


func _draw() -> void:
	var points := PackedVector2Array()
	var center := size * 0.5
	var scale := minf(size.x / 38.0, size.y / 34.0)

	for index in range(41):
		var angle := TAU * index / 40.0
		var x := 16.0 * pow(sin(angle), 3)
		var y := -(13.0 * cos(angle) - 5.0 * cos(2.0 * angle)
			- 2.0 * cos(3.0 * angle) - cos(4.0 * angle))
		points.append(center + Vector2(x, y) * scale)

	draw_colored_polygon(points, color)
	points.append(points[0])
	draw_polyline(points, outline_color, outline_width, true)
