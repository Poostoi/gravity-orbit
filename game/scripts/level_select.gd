class_name LevelSelect
extends Control

signal level_selected(level_number: int)

const Catalog := preload("res://scripts/level_catalog.gd")
const PlanetButton := preload("res://scripts/route_planet.gd")
const UI_FRAMES := preload("res://assets/ui/ui_frames.png")
const UI_ICONS := preload("res://assets/ui/ui_icons.png")
const LANTERN_SHEET := preload("res://assets/sprites/markers/lantern-states.png")
const FONT_TECTUR := preload("res://assets/fonts/Tektur.ttf")

const COLORS := [Color("78dce8"), Color("a995f5"), Color("f49f8c"), Color("8cddae"), Color("e7bd69")]
const PANEL_RECT := Rect2(4, 4, 64, 64)
const TILE_CYAN_RECT := Rect2(148, 4, 48, 48)
const TILE_GOLD_RECT := Rect2(204, 4, 48, 48)
const ICON_TROPHY_RECT := Rect2(384, 0, 128, 128)
const BTN_PRIMARY_RECTS := [Rect2(4, 76, 64, 40), Rect2(76, 76, 64, 40), Rect2(148, 76, 64, 40)]

var buttons: Array[Button] = []
var positions: Array[Vector2] = []
var numbers: Array = []
var scores: Dictionary = {}
var heading: Label
var detail: Label
var progress_label: Label
var error_label: Label
var selected := 0

var _header_panel: PanelContainer
var _footer_panel: PanelContainer
var _progress_segments: HBoxContainer
var _status_label: Label
var _lantern_pill: PanelContainer
var _lantern_stat_label: Label
var _best_pill: PanelContainer
var _best_stat_label: Label
var _play_button: Button
var _font_bold: FontVariation
var _font_medium: FontVariation


func _ready() -> void:
	_font_bold = _make_font(700)
	_font_medium = _make_font(500)
	_build_chrome()
	error_label = _label("", 28, Color("ffc857"), _font_bold)
	add_child(error_label)
	resized.connect(_layout)
	_layout()


func _build_chrome() -> void:
	_header_panel = PanelContainer.new()
	_header_panel.add_theme_stylebox_override("panel", _frame_style(PANEL_RECT, 18, 0, 0))
	add_child(_header_panel)

	var h_margin := MarginContainer.new()
	_set_margins(h_margin, 26, 14, 26, 14)
	_header_panel.add_child(h_margin)

	var h_row := HBoxContainer.new()
	h_row.add_theme_constant_override("separation", 20)
	h_margin.add_child(h_row)

	heading = _label("МАРШРУТ", 34, Color("edf7fa"), _font_bold)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h_row.add_child(heading)

	var prog_box := VBoxContainer.new()
	prog_box.alignment = BoxContainer.ALIGNMENT_CENTER
	prog_box.add_theme_constant_override("separation", 6)
	h_row.add_child(prog_box)

	progress_label = _label("", 17, Color("a4b7c9"), _font_bold)
	progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	prog_box.add_child(progress_label)

	_progress_segments = HBoxContainer.new()
	_progress_segments.custom_minimum_size = Vector2(200, 8)
	_progress_segments.add_theme_constant_override("separation", 4)
	prog_box.add_child(_progress_segments)

	_footer_panel = PanelContainer.new()
	_footer_panel.add_theme_stylebox_override("panel", _frame_style(PANEL_RECT, 18, 0, 0))
	add_child(_footer_panel)

	var f_margin := MarginContainer.new()
	_set_margins(f_margin, 26, 14, 26, 14)
	_footer_panel.add_child(f_margin)

	var f_row := HBoxContainer.new()
	f_row.add_theme_constant_override("separation", 18)
	f_row.alignment = BoxContainer.ALIGNMENT_CENTER
	f_margin.add_child(f_row)

	var info_box := VBoxContainer.new()
	info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_box.alignment = BoxContainer.ALIGNMENT_CENTER
	info_box.add_theme_constant_override("separation", 4)
	f_row.add_child(info_box)

	detail = _label("", 26, Color("edf7fa"), _font_bold)
	info_box.add_child(detail)

	_status_label = _label("", 15, Color("78dce8"), _font_medium)
	info_box.add_child(_status_label)

	var l_size := LANTERN_SHEET.get_size()
	var lantern_lit := _atlas(LANTERN_SHEET, Rect2(l_size.x * 0.5, 0, l_size.x * 0.5, l_size.y))
	var trophy_tex := _atlas(UI_ICONS, ICON_TROPHY_RECT)

	var l_pill := _stat_pill(TILE_CYAN_RECT, lantern_lit, Vector2(26, 34), Color("edf7fa"))
	_lantern_pill = l_pill.panel
	_lantern_stat_label = l_pill.value
	f_row.add_child(_lantern_pill)

	var b_pill := _stat_pill(TILE_GOLD_RECT, trophy_tex, Vector2(30, 30), Color("f2be54"))
	_best_pill = b_pill.panel
	_best_stat_label = b_pill.value
	f_row.add_child(_best_pill)

	_play_button = Button.new()
	_play_button.text = "ИГРАТЬ  »"
	_play_button.custom_minimum_size = Vector2(210, 52)
	_play_button.focus_mode = Control.FOCUS_NONE
	_play_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_play_button.add_theme_font_override("font", _font_bold)
	_play_button.add_theme_font_size_override("font_size", 20)
	_play_button.add_theme_stylebox_override("normal", _frame_style(BTN_PRIMARY_RECTS[0], 14, 22, 10))
	_play_button.add_theme_stylebox_override("hover", _frame_style(BTN_PRIMARY_RECTS[1], 14, 22, 10))
	_play_button.add_theme_stylebox_override("pressed", _frame_style(BTN_PRIMARY_RECTS[2], 14, 22, 10))
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		_play_button.add_theme_color_override(state, Color("05141f"))
	_play_button.pressed.connect(_play_selected)
	f_row.add_child(_play_button)


func _stat_pill(frame_rect: Rect2, icon_tex: Texture2D, icon_size: Vector2, text_color: Color) -> Dictionary:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _frame_style(frame_rect, 12, 0, 0))

	var margin := MarginContainer.new()
	_set_margins(margin, 14, 8, 16, 8)
	panel.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(row)

	var icon := TextureRect.new()
	icon.custom_minimum_size = icon_size
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.texture = icon_tex
	row.add_child(icon)

	var val := _label("", 20, text_color, _font_bold)
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(val)
	return {"panel": panel, "value": val}


func _label(value: String, font_size: int, color: Color, font_res: Font) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_override("font", font_res)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_font(weight: int) -> FontVariation:
	var fv := FontVariation.new()
	fv.base_font = FONT_TECTUR
	fv.variation_opentype = {"wght": weight}
	return fv


func _atlas(tex: Texture2D, rect: Rect2) -> AtlasTexture:
	var at := AtlasTexture.new()
	at.atlas = tex
	at.region = rect
	return at


func _frame_style(rect: Rect2, margin: int, pad_h: int, pad_v: int) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = UI_FRAMES
	sb.region_rect = rect
	sb.texture_margin_left = margin
	sb.texture_margin_top = margin
	sb.texture_margin_right = margin
	sb.texture_margin_bottom = margin
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


func _set_margins(margin: MarginContainer, left: int, top: int, right: int, bottom: int) -> void:
	margin.add_theme_constant_override("margin_left", left)
	margin.add_theme_constant_override("margin_top", top)
	margin.add_theme_constant_override("margin_right", right)
	margin.add_theme_constant_override("margin_bottom", bottom)


func show_progress(levels: Dictionary, progress: Dictionary, focus_level: int = 0) -> void:
	show()
	_clear_route()
	error_label.text = ""
	_footer_panel.show()
	_progress_segments.show()
	numbers = Catalog.sorted_numbers(levels)
	scores = progress.get("scores", {}) as Dictionary
	var unlocked := progress.get("unlocked_levels", []) as Array
	var focus: Button
	var completed_count := 0

	for child in _progress_segments.get_children():
		child.queue_free()

	for number in numbers:
		var button := PlanetButton.new()
		button.number = number
		button.completed = scores.has(str(number))
		button.disabled = not unlocked.has(number)
		button.focus_mode = Control.FOCUS_NONE if button.disabled else Control.FOCUS_ALL
		button.accent = COLORS[(number - 1) % COLORS.size()]
		button.tooltip_text = "Уровень %d" % number
		add_child(button)
		buttons.append(button)
		button.pressed.connect(_select_level.bind(number))
		button.focus_entered.connect(_inspect.bind(number))
		button.mouse_entered.connect(_hover_level.bind(button))
		button.mouse_exited.connect(_restore_focus)
		if button.completed:
			completed_count += 1
		if not button.disabled and (focus == null or number == focus_level):
			focus = button

		var seg := ColorRect.new()
		seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		seg.custom_minimum_size = Vector2(0, 8)
		seg.color = Color("4de8a8") if button.completed else Color("1d3c52")
		_progress_segments.add_child(seg)

	progress_label.text = "ПРОЙДЕНО  %d / %d" % [completed_count, numbers.size()]
	_layout()
	if focus != null:
		_inspect(focus.number)
		focus.grab_focus.call_deferred()


func show_error(message: String) -> void:
	show()
	_clear_route()
	error_label.text = message
	progress_label.text = ""
	detail.text = ""
	_status_label.text = ""
	_footer_panel.hide()
	_progress_segments.hide()


func _inspect(number: int) -> void:
	selected = number
	for button in buttons:
		button.selected = button.number == number
		button.queue_redraw()
	var result := scores.get(str(number), {}) as Dictionary
	var button := buttons[numbers.find(number)] if numbers.has(number) else null
	if button == null:
		return

	detail.text = "УРОВЕНЬ %02d" % number
	if not result.is_empty():
		_status_label.text = "ПРОЙДЕН"
		_status_label.add_theme_color_override("font_color", Color("4de8a8"))
	elif button.disabled:
		_status_label.text = "ЗАКРЫТ"
		_status_label.add_theme_color_override("font_color", Color("718398"))
	else:
		_status_label.text = "ДОСТУПЕН"
		_status_label.add_theme_color_override("font_color", Color("78dce8"))

	var max_s := int(result.get("max_score", 0))
	var sc := int(result.get("score", 0))
	_lantern_pill.visible = not result.is_empty() and max_s > 0
	if _lantern_pill.visible:
		_lantern_stat_label.text = "%d / %d" % [sc, max_s]

	var time := float(result.get("best_time", -1))
	_best_pill.visible = not result.is_empty() and time >= 0
	if _best_pill.visible:
		_best_stat_label.text = format_time(time)

	_play_button.visible = not button.disabled
	queue_redraw()


func _hover_level(button: Button) -> void:
	if button.disabled:
		return
	button.grab_focus()
	_inspect(button.number)


func _restore_focus() -> void:
	for index in buttons.size():
		if buttons[index].has_focus():
			_inspect(numbers[index])
			return


func _play_selected() -> void:
	if numbers.has(selected):
		var button := buttons[numbers.find(selected)]
		if not button.disabled:
			_select_level(selected)


static func format_time(seconds: float) -> String:
	var hundredths := maxi(0, int(seconds * 100))
	var whole := hundredths / 100
	return "%02d:%02d.%02d" % [whole / 60, whole % 60, hundredths % 100]


func _layout() -> void:
	if not is_node_ready() and _header_panel == null:
		return
	var margin := size.x * 0.05
	var bar_w := size.x - margin * 2.0
	_header_panel.position = Vector2(margin, size.y * 0.035)
	_header_panel.size = Vector2(bar_w, 86.0)
	_footer_panel.position = Vector2(margin, size.y * 0.84)
	_footer_panel.size = Vector2(bar_w, 108.0)
	error_label.position = Vector2(margin, size.y * 0.45)

	positions.clear()
	if buttons.is_empty():
		queue_redraw()
		return

	var columns := mini(5, buttons.size())
	var rows := ceili(float(buttons.size()) / columns)
	var cell := Vector2((size.x - margin * 2) / columns, size.y * 0.63 / rows)
	for index in buttons.size():
		var row := index / columns
		var col := index % columns if row % 2 == 0 else columns - 1 - index % columns
		var button := buttons[index]
		var wave := sin(float(index) * 1.7) * size.y * 0.065 if rows == 1 else 0.0
		button.position = Vector2(margin + col * cell.x, size.y * 0.175 + row * cell.y + wave)
		button.size = cell
		positions.append(button.position + Vector2(cell.x * 0.5, cell.y * 0.43))
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("071525"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 184
	for index in 210:
		var point := Vector2(rng.randf_range(0, size.x), rng.randf_range(0, size.y))
		draw_circle(point, rng.randf_range(0.7, 2.1), Color(0.55, 0.75, 0.9, rng.randf_range(0.12, 0.42)))

	for index in maxi(0, positions.size() - 1):
		var a := positions[index]
		var b := positions[index + 1]
		var direction := a.direction_to(b)
		var radius := minf(buttons[index].size.x, buttons[index].size.y) * 0.33
		var start := a + direction * radius
		var end := b - direction * radius
		if start.distance_to(end) < 12:
			continue
		var cleared: bool = buttons[index].completed
		var line_col := Color("52a8bd") if cleared else Color("2e5066")
		var tip_col := Color("78dce8") if cleared else Color("4d7891")
		draw_dashed_line(start, end, line_col, 2.0, 10.0, true)
		var tip := start.lerp(end, 0.73)
		var side := direction.orthogonal()
		draw_colored_polygon(
			PackedVector2Array([tip, tip - direction * 13 + side * 6, tip - direction * 10, tip - direction * 13 - side * 6]),
			tip_col
		)


func _select_level(number: int) -> void:
	level_selected.emit(number)


func _clear_route() -> void:
	for button in buttons:
		remove_child(button)
		button.queue_free()
	buttons.clear()
	positions.clear()
