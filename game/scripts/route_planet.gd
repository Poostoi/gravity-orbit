extends Button

const FONT_TECTUR := preload("res://assets/fonts/Tektur.ttf")

var number := 1
var completed := false
var selected := false
var accent := Color("78dce8")
var phase := 0.0
var emphasis := 0.0

var is_bonus := false
var bonus_id := ""
var challenge_type := ""
var badge_text := ""
var lock_hint := ""
var has_seal := false
var locked := false

var _font_bold: FontVariation


func _ready() -> void:
	flat = true
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	mouse_default_cursor_shape = Control.CURSOR_ARROW if (disabled or locked) else Control.CURSOR_POINTING_HAND
	_font_bold = FontVariation.new()
	_font_bold.base_font = FONT_TECTUR
	_font_bold.variation_opentype = {"wght": 700}
	resized.connect(queue_redraw)


func _process(delta: float) -> void:
	var active := not disabled and selected
	emphasis = move_toward(emphasis, 1.0 if active else 0.0, delta * 5.0)
	phase = fmod(phase + delta * (0.32 + emphasis * 0.65), TAU)
	queue_redraw()


func _has_point(point: Vector2) -> bool:
	var center := Vector2(size.x * 0.5, size.y * 0.43 - emphasis * 5.0)
	var radius := minf(size.x, size.y) * (0.27 + emphasis * 0.025 + (0.025 if selected else 0.0))
	if is_bonus:
		radius *= 0.83
	var box_w := 86.0 if is_bonus else (78.0 if completed else 58.0)
	var caption := Rect2(Vector2(center.x - box_w * 0.5, center.y + radius * 1.25 + 8.0), Vector2(box_w, 32.0))
	return point.distance_to(center) <= radius + 12 or caption.has_point(point)


func _draw() -> void:
	var is_dimmed := disabled or locked
	var center := Vector2(size.x * 0.5, size.y * 0.43 - emphasis * 5.0)
	var radius := minf(size.x, size.y) * (0.27 + emphasis * 0.025 + (0.025 if selected else 0.0))
	if is_bonus:
		radius *= 0.83

	var tint := accent if not is_dimmed else Color("43576b")
	tint = tint.lightened(emphasis * 0.30 + (0.15 if selected else 0.0))
	if not selected and not is_dimmed:
		tint = tint.darkened(0.08)

	if emphasis > 0.01:
		draw_circle(center, radius + 14, Color(tint, 0.09 * emphasis), true, -1, true)
		draw_arc(center, radius + 9, 0, TAU, 80, Color(tint, 0.85 * emphasis), 2.0, true)
		draw_arc(center, radius + 15, phase, phase + PI * 0.65, 32, Color(tint, 0.45 * emphasis), 1.5, true)
		draw_arc(center, radius + 15, phase + PI, phase + PI * 1.65, 32, Color(tint, 0.45 * emphasis), 1.5, true)

	if is_bonus:
		_draw_bonus_frame(center, radius, tint, is_dimmed)

	draw_circle(center, radius + 2, Color("0b192b"), true, -1, true)
	draw_circle(center, radius, tint.darkened(0.48), true, -1, true)
	for band in range(5):
		var y := (float(band) - 2.0) * radius * 0.33
		var half_width := sqrt(maxf(0.0, radius * radius - y * y)) * 0.92
		var points := PackedVector2Array()
		for step in range(17):
			var x := lerpf(-half_width, half_width, float(step) / 16.0)
			var wave := sin(float(step) * (0.25 + (number % 3) * 0.08) + phase + band) * radius * 0.055
			points.append(center + Vector2(x, y + wave))
		draw_polyline(points, Color(tint.lightened(0.13), 0.46), radius * 0.12, true)

	var box_w := 86.0 if is_bonus else (78.0 if completed else 58.0)
	var box_rect := Rect2(Vector2(center.x - box_w * 0.5, center.y + radius * 1.25 + 8.0), Vector2(box_w, 32.0))
	var x0 := box_rect.position.x
	var y0 := box_rect.position.y
	var x1 := box_rect.end.x
	var y1 := box_rect.end.y
	var c := 5.0
	var box_poly := PackedVector2Array([
		Vector2(x0 + c, y0), Vector2(x1 - c, y0),
		Vector2(x1, y0 + c), Vector2(x1, y1 - c),
		Vector2(x1 - c, y1), Vector2(x0 + c, y1),
		Vector2(x0, y1 - c), Vector2(x0, y0 + c),
	])
	draw_colored_polygon(box_poly, Color("091e32", 0.92))
	var border_col := tint if (selected and not is_dimmed) else (Color("c49c45") if (completed or has_seal) else Color("285770"))
	var border_w := 1.6 if (selected and not is_dimmed) else (1.3 if completed else 1.0)
	var border_loop := box_poly.duplicate()
	border_loop.append(box_poly[0])
	draw_polyline(border_loop, border_col, border_w, true)

	var font: Font = _font_bold if _font_bold != null else ThemeDB.fallback_font
	var text_col := Color("edf7fa") if not is_dimmed else Color("8fa3b8")

	if is_bonus:
		_draw_bonus_caption(font, box_rect, text_col, tint, is_dimmed)
	else:
		var caption := "%02d" % number
		if completed:
			_draw_star_badge(Vector2(x0 + 18.0, y0 + 16.5))
			draw_string(font, Vector2(x0 + 28.0, y0 + 23.0), caption, HORIZONTAL_ALIGNMENT_CENTER, box_w - 32.0, 20, text_col)
		else:
			draw_string(font, Vector2(x0, y0 + 23.0), caption, HORIZONTAL_ALIGNMENT_CENTER, box_w, 20, text_col)


func _draw_bonus_frame(center: Vector2, radius: float, tint: Color, is_dimmed: bool) -> void:
	var frame_col := Color(tint, 0.48 if is_dimmed else 0.78)
	if challenge_type == "speed":
		var r_out := radius + 12.0
		for side in [-1.0, 1.0]:
			var pts := PackedVector2Array([
				center + Vector2(side * (r_out - 5.0), -radius * 0.55),
				center + Vector2(side * (r_out + 4.0), 0.0),
				center + Vector2(side * (r_out - 5.0), radius * 0.55),
			])
			draw_polyline(pts, frame_col, 2.2, true)
	else:
		var d := radius + 11.0
		var diamond := PackedVector2Array([
			center + Vector2(0.0, -d),
			center + Vector2(d, 0.0),
			center + Vector2(0.0, d),
			center + Vector2(-d, 0.0),
			center + Vector2(0.0, -d),
		])
		draw_polyline(diamond, frame_col, 1.8, true)


func _draw_bonus_caption(font: Font, box_rect: Rect2, text_col: Color, tint: Color, is_dimmed: bool) -> void:
	var x0 := box_rect.position.x
	var y0 := box_rect.position.y
	var box_w := box_rect.size.x
	if locked:
		var dot_pos := Vector2(x0 + 16.0, y0 + 16.0)
		draw_circle(dot_pos, 4.5, Color("f2be54", 0.75), true, -1, true)
		draw_string(font, Vector2(x0 + 22.0, y0 + 22.5), lock_hint, HORIZONTAL_ALIGNMENT_CENTER, box_w - 26.0, 17, Color("ffc857"))
		return

	var badge_center := Vector2(x0 + 18.0, y0 + 16.5)
	if has_seal:
		draw_circle(badge_center, 10.0, Color(tint, 0.25), true, -1, true)
	var sym := "⚡" if challenge_type == "speed" else "◈"
	var sym_col := tint if not is_dimmed else Color("718398")
	draw_string(font, Vector2(x0 + 6.0, y0 + 22.5), sym, HORIZONTAL_ALIGNMENT_CENTER, 24.0, 18, sym_col)
	draw_string(font, Vector2(x0 + 26.0, y0 + 22.5), badge_text, HORIZONTAL_ALIGNMENT_CENTER, box_w - 30.0, 19, text_col)


func _draw_star_badge(star_pos: Vector2) -> void:
	draw_circle(star_pos, 11.0, Color("ffd25a", 0.22), true, -1, true)
	var star_pts := PackedVector2Array()
	var inner_pts := PackedVector2Array()
	for i in range(10):
		var angle := -PI * 0.5 + i * PI * 0.2
		var dir := Vector2(cos(angle), sin(angle))
		star_pts.append(star_pos + dir * (8.8 if i % 2 == 0 else 4.0))
		inner_pts.append(star_pos + dir * (4.5 if i % 2 == 0 else 2.1))
	draw_colored_polygon(star_pts, Color("ffd55e"))
	draw_colored_polygon(inner_pts, Color("fff3b8"))
	var star_loop := star_pts.duplicate()
	star_loop.append(star_pts[0])
	draw_polyline(star_loop, Color("ffea99"), 1.2, true)
