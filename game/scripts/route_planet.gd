extends Button

const FONT_TECTUR := preload("res://assets/fonts/Tektur.ttf")
const LANTERN_SHEET := preload("res://assets/sprites/markers/lantern-states.png")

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
var can_unlock := false
var unlock_cost := 0
var available_lanterns := 0
var unlock_flash := 0.0

var _font_bold: FontVariation
var _lantern_lit_tex: AtlasTexture
var _lantern_off_tex: AtlasTexture


func _ready() -> void:
	flat = true
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	refresh_cursor()
	_font_bold = FontVariation.new()
	_font_bold.base_font = FONT_TECTUR
	_font_bold.variation_opentype = {"wght": 700}
	var l_size := LANTERN_SHEET.get_size()
	var half_w := l_size.x * 0.5
	_lantern_off_tex = _make_atlas(LANTERN_SHEET, Rect2(0, 0, half_w, l_size.y))
	_lantern_lit_tex = _make_atlas(LANTERN_SHEET, Rect2(half_w, 0, half_w, l_size.y))
	resized.connect(queue_redraw)


func refresh_cursor() -> void:
	var clickable := not disabled and (not locked or can_unlock)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if clickable else Control.CURSOR_ARROW


func _make_atlas(tex: Texture2D, rect: Rect2) -> AtlasTexture:
	var at := AtlasTexture.new()
	at.atlas = tex
	at.region = rect
	return at


func _process(delta: float) -> void:
	var active := not disabled and selected
	emphasis = move_toward(emphasis, 1.0 if active else 0.0, delta * 5.0)
	phase = fmod(phase + delta * (0.32 + emphasis * 0.65), TAU)
	if unlock_flash > 0.0:
		unlock_flash = maxf(0.0, unlock_flash - delta * 1.8)
	queue_redraw()


func _has_point(point: Vector2) -> bool:
	var center := Vector2(size.x * 0.5, size.y * 0.43 - emphasis * 5.0)
	var radius := minf(size.x, size.y) * (0.27 + emphasis * 0.025 + (0.025 if selected else 0.0))
	if is_bonus:
		radius *= 0.80
	var box_w := 148.0 if is_bonus else (78.0 if completed else 58.0)
	var caption := Rect2(Vector2(center.x - box_w * 0.5, center.y + radius * 1.25 + 8.0), Vector2(box_w, 32.0))
	return point.distance_to(center) <= radius + 12 or caption.has_point(point)


func _draw() -> void:
	var is_dimmed := disabled or locked
	var center := Vector2(size.x * 0.5, size.y * 0.43 - emphasis * 5.0)
	var radius := minf(size.x, size.y) * (0.27 + emphasis * 0.025 + (0.025 if selected else 0.0))
	if is_bonus:
		radius *= 0.80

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

	var box_w := 148.0 if is_bonus else (78.0 if completed else 58.0)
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
	var border_col := tint if (selected and not is_dimmed) else (Color("f2be54") if (locked and can_unlock) else (Color("c49c45") if (completed or has_seal) else Color("285770")))
	var border_w := 1.8 if (selected or (locked and can_unlock)) else (1.3 if completed else 1.0)
	var border_loop := box_poly.duplicate()
	border_loop.append(box_poly[0])
	draw_polyline(border_loop, border_col, border_w, true)

	if is_bonus and locked:
		_draw_padlock(center, Color("f2be54") if can_unlock else Color("8fa3b8"))

	if unlock_flash > 0.01:
		var flash_r := radius + (1.0 - unlock_flash) * 34.0
		draw_arc(center, flash_r, 0.0, TAU, 48, Color("f2be54", unlock_flash * 0.9), 3.0, true)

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
	if locked and can_unlock:
		var pulse := 0.55 + 0.35 * sin(phase * 3.0)
		draw_arc(center, radius + 12.0, 0.0, TAU, 64, Color("f2be54", pulse), 2.2, true)
		return
	var frame_col := Color(tint, 0.38 if is_dimmed else 0.72)
	if challenge_type == "speed":
		var r_out := radius + 10.0
		draw_arc(center, r_out, 0.0, TAU, 64, Color(frame_col, frame_col.a * 0.45), 1.4, true)
		for k in 4:
			var a0 := phase * 0.7 + k * (PI * 0.5)
			draw_arc(center, r_out + 4.0, a0, a0 + 0.45, 16, frame_col, 2.2, true)
	else:
		var d := radius + 11.0
		var oct := PackedVector2Array()
		for k in 9:
			var ang := k * (TAU / 8.0)
			oct.append(center + Vector2(cos(ang), sin(ang)) * d)
		draw_polyline(oct, frame_col, 1.8, true)


func _draw_padlock(center: Vector2, col: Color) -> void:
	draw_circle(center, 17.0, Color("071525", 0.78), true, -1, true)
	draw_arc(center + Vector2(0.0, -5.0), 6.5, PI, TAU, 16, col, 2.4, true)
	var body := Rect2(center + Vector2(-9.5, -4.0), Vector2(19.0, 14.0))
	draw_rect(body, col, true)
	draw_circle(center + Vector2(0.0, 3.0), 2.2, Color("071525"), true, -1, true)


func _draw_bonus_caption(font: Font, box_rect: Rect2, text_col: Color, tint: Color, is_dimmed: bool) -> void:
	var x0 := box_rect.position.x
	var y0 := box_rect.position.y
	var box_w := box_rect.size.x
	if locked:
		var icon_tex := _lantern_lit_tex if can_unlock else _lantern_off_tex
		if icon_tex != null:
			draw_texture_rect(icon_tex, Rect2(Vector2(x0 + 10.0, y0 + 5.0), Vector2(16.0, 22.0)), false)
		if can_unlock:
			var label_txt := "%d · ОТКРЫТЬ" % unlock_cost
			draw_string(font, Vector2(x0 + 28.0, y0 + 22.0), label_txt, HORIZONTAL_ALIGNMENT_CENTER, box_w - 34.0, 15, Color("f2be54"))
		else:
			var label_txt := "%d / %d" % [available_lanterns, unlock_cost]
			draw_string(font, Vector2(x0 + 28.0, y0 + 22.0), label_txt, HORIZONTAL_ALIGNMENT_CENTER, box_w - 34.0, 16, Color("ffc857"))
		return

	var badge_center := Vector2(x0 + 19.0, y0 + 16.0)
	if has_seal or completed:
		_draw_star_badge(badge_center)
	elif challenge_type == "speed":
		draw_arc(badge_center, 7.0, 0.0, TAU, 20, tint, 1.8, true)
		draw_line(badge_center, badge_center + Vector2(0.0, -4.5), tint, 1.8, true)
		draw_line(badge_center, badge_center + Vector2(3.8, 1.5), tint, 1.8, true)
	else:
		var diamond := PackedVector2Array([
			badge_center + Vector2(0.0, -7.0),
			badge_center + Vector2(6.5, 0.0),
			badge_center + Vector2(0.0, 7.0),
			badge_center + Vector2(-6.5, 0.0),
			badge_center + Vector2(0.0, -7.0),
		])
		draw_polyline(diamond, tint, 1.8, true)

	var type_txt := "НА ВРЕМЯ" if challenge_type == "speed" else "ПАЗЛ"
	var label_col := text_col if not is_dimmed else Color("8fa3b8")
	draw_string(font, Vector2(x0 + 30.0, y0 + 22.0), type_txt, HORIZONTAL_ALIGNMENT_CENTER, box_w - 38.0, 16, label_col)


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
