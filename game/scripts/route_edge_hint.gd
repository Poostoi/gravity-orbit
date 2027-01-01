class_name RouteEdgeHint
extends Control

const FINISH_COLOR := Color("f2be54")
const EDGE_MARGIN := 34.0

var _level: Level


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(target_level: Level) -> void:
	_level = target_level
	queue_redraw()


func _process(_delta: float) -> void:
	if visible and _level != null:
		queue_redraw()


func _draw() -> void:
	if _level == null or _level.finish_planet == null:
		return
	if _level.is_level_completed or _level.is_game_over:
		return

	var finish_screen := _level.finish_planet.get_global_transform_with_canvas().origin
	if Rect2(Vector2.ZERO, size).grow(40.0).has_point(finish_screen):
		return

	var center := size * 0.5
	var dir := finish_screen - center
	if dir.is_zero_approx():
		return
	dir = dir.normalized()

	var half := Vector2(maxf(size.x * 0.5 - EDGE_MARGIN, 1.0), maxf(size.y * 0.5 - EDGE_MARGIN, 1.0))
	var tx := half.x / absf(dir.x) if absf(dir.x) > 0.0001 else INF
	var ty := half.y / absf(dir.y) if absf(dir.y) > 0.0001 else INF
	var anchor := center + dir * minf(tx, ty)

	var side := dir.orthogonal()
	var tip := anchor + dir * 9.0
	var left := anchor - dir * 7.0 + side * 8.0
	var right := anchor - dir * 7.0 - side * 8.0
	draw_circle(anchor - dir * 2.0, 14.0, Color(FINISH_COLOR, 0.10))
	draw_polyline(PackedVector2Array([left, tip, right]), Color(FINISH_COLOR, 0.45), 2.5, true)
