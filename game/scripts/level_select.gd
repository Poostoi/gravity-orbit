class_name LevelSelect
extends Control

signal level_selected(level_number: int)
signal bonus_level_selected(level_id: String)
signal bonus_unlock_requested(level_id: String)

const Catalog := preload("res://scripts/level_catalog.gd")
const ProgressStoreScript := preload("res://scripts/progress_store.gd")
const PlanetButton := preload("res://scripts/route_planet.gd")
const UI_FRAMES := preload("res://assets/ui/ui_frames.png")
const UI_ICONS := preload("res://assets/ui/ui_icons.png")
const LANTERN_SHEET := preload("res://assets/sprites/markers/lantern-states.png")
const FONT_TECTUR := preload("res://assets/fonts/Tektur.ttf")

const COLORS := [
	Color("78dce8"), Color("a995f5"), Color("f49f8c"), Color("8cddae"), Color("e7bd69"),
	Color("a995f5"), Color("c77dff"), Color("f06595"), Color("748ffc"), Color("e599f7"),
]
const SECTOR_ARC_EVEN := [
	Vector2(0.22, 0.25),
	Vector2(0.36, 0.50),
	Vector2(0.51, 0.26),
	Vector2(0.66, 0.51),
	Vector2(0.76, 0.77),
]
const PANEL_RECT := Rect2(4, 4, 64, 64)
const TILE_CYAN_RECT := Rect2(148, 4, 48, 48)
const TILE_GOLD_RECT := Rect2(204, 4, 48, 48)
const ICON_TROPHY_RECT := Rect2(384, 0, 128, 128)
const BTN_PRIMARY_RECTS := [Rect2(4, 76, 64, 40), Rect2(76, 76, 64, 40), Rect2(148, 76, 64, 40)]

var buttons: Array[Button] = []
var positions: Array[Vector2] = []
var numbers: Array = []
var scores: Dictionary = {}

var bonus_buttons: Array[Button] = []
var bonus_positions: Array[Vector2] = []
var bonus_metas: Array[Dictionary] = []
var bonus_scores: Dictionary = {}
var seals: Dictionary = {}
var selected_bonus_id := ""
var _progress_cache: Dictionary = {}

var heading: Label
var detail: Label
var progress_label: Label
var error_label: Label
var selected := 0

var _header_panel: PanelContainer
var _footer_panel: PanelContainer
var _map_viewport: Control
var _map_canvas: Control
var _scroll_down_btn: Button
var _scroll_up_btn: Button
var _progress_segments: HBoxContainer
var _status_label: Label
var _lantern_pill: PanelContainer
var _lantern_stat_label: Label
var _wallet_pill: PanelContainer
var _wallet_label: Label
var _best_pill: PanelContainer
var _best_stat_label: Label
var _play_button: Button
var _font_bold: FontVariation
var _font_medium: FontVariation

var _scroll_y := 0.0
var _target_scroll_y := 0.0
var _max_scroll_y := 0.0
var _sector_step := 0.0
var _sector_h := 680.0
var _dragging := false
var _drag_start_y := 0.0
var _drag_start_scroll := 0.0
var _suppress_auto_scroll := false


func _ready() -> void:
	_font_bold = _make_font(700)
	_font_medium = _make_font(500)
	_build_chrome()
	error_label = _label("", 28, Color("ffc857"), _font_bold)
	add_child(error_label)
	resized.connect(_layout)
	_layout()


func _process(delta: float) -> void:
	if not visible:
		return
	var prev_scroll := _scroll_y
	if absf(_target_scroll_y - _scroll_y) < 0.5:
		_scroll_y = _target_scroll_y
	else:
		_scroll_y = lerpf(_scroll_y, _target_scroll_y, minf(1.0, delta * 10.0))
	if _map_canvas != null:
		_map_canvas.position.y = -_scroll_y
	_update_scroll_buttons()
	if not is_equal_approx(prev_scroll, _scroll_y):
		queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible or _max_scroll_y <= 0.0:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_scroll_y = clampf(_target_scroll_y - 140.0, 0.0, _max_scroll_y)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_scroll_y = clampf(_target_scroll_y + 140.0, 0.0, _max_scroll_y)
			get_viewport().set_input_as_handled()


func _on_map_gui_input(event: InputEvent) -> void:
	if _max_scroll_y <= 0.0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dragging = true
			_drag_start_y = event.position.y
			_drag_start_scroll = _target_scroll_y
		else:
			_dragging = false
	elif event is InputEventMouseMotion and _dragging:
		var dy: float = event.position.y - _drag_start_y
		_target_scroll_y = clampf(_drag_start_scroll - dy, 0.0, _max_scroll_y)
		_scroll_y = _target_scroll_y
		if _map_canvas != null:
			_map_canvas.position.y = -_scroll_y
		_update_scroll_buttons()
		queue_redraw()


func _build_chrome() -> void:
	_map_viewport = Control.new()
	_map_viewport.clip_contents = true
	_map_viewport.mouse_filter = Control.MOUSE_FILTER_PASS
	_map_viewport.gui_input.connect(_on_map_gui_input)
	add_child(_map_viewport)

	_map_canvas = Control.new()
	_map_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_canvas.draw.connect(_draw_map_canvas)
	_map_viewport.add_child(_map_canvas)

	_scroll_down_btn = _make_sector_nav_button("↓  СЕКТОР II · АМЕТИСТОВЫЙ ДРЕЙФ")
	_scroll_down_btn.pressed.connect(func(): _scroll_sector_step(1))
	add_child(_scroll_down_btn)

	_scroll_up_btn = _make_sector_nav_button("↑  СЕКТОР I · ОРБИТАЛЬНЫЙ")
	_scroll_up_btn.pressed.connect(func(): _scroll_sector_step(-1))
	add_child(_scroll_up_btn)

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

	var l_size := LANTERN_SHEET.get_size()
	var lantern_lit := _atlas(LANTERN_SHEET, Rect2(l_size.x * 0.5, 0, l_size.x * 0.5, l_size.y))

	var w_pill := _stat_pill(TILE_GOLD_RECT, lantern_lit, Vector2(22, 30), Color("f2be54"))
	_wallet_pill = w_pill.panel
	_wallet_label = w_pill.value
	_wallet_pill.tooltip_text = "Доступные фонари для открытия доп. уровней"
	h_row.add_child(_wallet_pill)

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
	var disabled_sb := _frame_style(TILE_CYAN_RECT, 14, 22, 10)
	disabled_sb.modulate_color = Color(0.55, 0.65, 0.75, 0.7)
	_play_button.add_theme_stylebox_override("disabled", disabled_sb)
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		_play_button.add_theme_color_override(state, Color("05141f"))
	_play_button.add_theme_color_override("font_disabled_color", Color("7a8fa6"))
	_play_button.pressed.connect(_play_selected)
	f_row.add_child(_play_button)


func _make_sector_nav_button(text_val: String) -> Button:
	var btn := Button.new()
	btn.text = text_val
	btn.visible = false
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_override("font", _font_bold)
	btn.add_theme_font_size_override("font_size", 15)
	var style_norm := _frame_style(TILE_CYAN_RECT, 12, 18, 6)
	btn.add_theme_stylebox_override("normal", style_norm)
	btn.add_theme_stylebox_override("hover", style_norm)
	btn.add_theme_stylebox_override("pressed", style_norm)
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		btn.add_theme_color_override(state, Color("78dce8"))
	return btn


func _current_sector_index() -> int:
	if _sector_step <= 1.0 or buttons.is_empty():
		return 0
	var sector_count := maxi(1, ceili(float(buttons.size()) / 5.0))
	return clampi(roundi(_scroll_y / _sector_step), 0, sector_count - 1)


func _sector_roman(sector_idx: int) -> String:
	match sector_idx:
		0: return "I"
		1: return "II"
		2: return "III"
		_: return "IV"


func _scroll_sector_step(delta: int) -> void:
	if _sector_step <= 1.0 or buttons.is_empty():
		return
	var sector_count := maxi(1, ceili(float(buttons.size()) / 5.0))
	var next_idx := clampi(_current_sector_index() + delta, 0, sector_count - 1)
	_target_scroll_y = clampf(float(next_idx) * _sector_step, 0.0, _max_scroll_y)


func _update_scroll_buttons() -> void:
	if _scroll_down_btn == null or _scroll_up_btn == null:
		return
	var can_scroll := _max_scroll_y > 10.0 and not buttons.is_empty()
	if not can_scroll:
		_scroll_down_btn.visible = false
		_scroll_up_btn.visible = false
		return
	var sector_count := maxi(1, ceili(float(buttons.size()) / 5.0))
	var cur := _current_sector_index()
	_scroll_down_btn.visible = cur < sector_count - 1 and _scroll_y < _max_scroll_y - 10.0
	if _scroll_down_btn.visible:
		var nxt := cur + 1
		var theme_next := SpaceBackgroundTheme.for_level(nxt * 5 + 1)
		_scroll_down_btn.text = "↓  СЕКТОР %s · %s" % [_sector_roman(nxt), theme_next.sector_name]
		_scroll_down_btn.reset_size()
		var dw := maxf(300.0, _scroll_down_btn.size.x)
		_scroll_down_btn.size = Vector2(dw, 38.0)
		_scroll_down_btn.position.x = (size.x - dw) * 0.5
	_scroll_up_btn.visible = cur > 0 and _scroll_y > 10.0
	if _scroll_up_btn.visible:
		var prv := cur - 1
		var theme_prev := SpaceBackgroundTheme.for_level(prv * 5 + 1)
		_scroll_up_btn.text = "↑  СЕКТОР %s · %s" % [_sector_roman(prv), theme_prev.sector_name]
		_scroll_up_btn.reset_size()
		var uw := maxf(260.0, _scroll_up_btn.size.x)
		_scroll_up_btn.size = Vector2(uw, 38.0)
		_scroll_up_btn.position.x = (size.x - uw) * 0.5


func _ensure_visible(canvas_y: float, sector_idx: int, instant: bool = false) -> void:
	if _max_scroll_y <= 0.0 or _map_viewport == null:
		_scroll_y = 0.0
		_target_scroll_y = 0.0
		if _map_canvas != null:
			_map_canvas.position.y = 0.0
		_update_scroll_buttons()
		return
	var target := clampf(float(sector_idx) * _sector_step, 0.0, _max_scroll_y)
	if instant:
		_scroll_y = target
		_target_scroll_y = target
		_map_canvas.position.y = -_scroll_y
		_update_scroll_buttons()
		queue_redraw()
		return
	var vp_h := _map_viewport.size.y
	if canvas_y < _scroll_y + 90.0 or canvas_y > _scroll_y + vp_h - 90.0:
		_target_scroll_y = target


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


func show_progress(
	levels: Dictionary,
	progress: Dictionary,
	focus_level: int = 0,
	bonus_levels: Dictionary = {},
	focus_bonus_id: String = ""
) -> void:
	show()
	_clear_route()
	error_label.text = ""
	_footer_panel.show()
	_progress_segments.show()
	_progress_cache = progress
	numbers = Catalog.sorted_numbers(levels)
	scores = progress.get("scores", {}) as Dictionary
	bonus_scores = progress.get("bonus_scores", {}) as Dictionary
	seals = progress.get("seals", {}) as Dictionary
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
		_map_canvas.add_child(button)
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

	var bonus_focus: Button
	var available_lanterns := ProgressStoreScript.get_available_lanterns(progress)
	if _wallet_label != null:
		_wallet_label.text = str(available_lanterns)
	for id in Catalog.sorted_bonus_ids(bonus_levels):
		var meta: Dictionary = bonus_levels[id]
		var b_btn := PlanetButton.new()
		b_btn.is_bonus = true
		b_btn.bonus_id = id
		b_btn.challenge_type = str(meta.get("type", "speed"))
		b_btn.badge_text = _bonus_type_label(b_btn.challenge_type)
		b_btn.completed = bonus_scores.has(id)
		b_btn.has_seal = seals.has(str(meta.get("seal_id", "")))
		b_btn.locked = not ProgressStoreScript.is_bonus_unlocked(progress, meta)
		var need_lanterns := int(meta.get("unlock_lanterns", 0))
		b_btn.unlock_cost = need_lanterns
		b_btn.available_lanterns = available_lanterns
		b_btn.can_unlock = ProgressStoreScript.can_unlock_bonus(progress, meta)
		b_btn.lock_hint = "%d / %d" % [available_lanterns, need_lanterns]
		b_btn.accent = Color("f2be54") if b_btn.challenge_type == "speed" else Color("4de8a8")
		b_btn.focus_mode = Control.FOCUS_NONE if b_btn.locked else Control.FOCUS_ALL
		b_btn.tooltip_text = "%s · %s" % [_bonus_type_label(b_btn.challenge_type), str(meta.get("title", ""))]
		b_btn.refresh_cursor()
		_map_canvas.add_child(b_btn)
		bonus_buttons.append(b_btn)
		bonus_metas.append(meta)
		b_btn.pressed.connect(_on_bonus_pressed.bind(id))
		b_btn.focus_entered.connect(_inspect_bonus.bind(id))
		b_btn.mouse_entered.connect(_hover_bonus.bind(b_btn))
		b_btn.mouse_exited.connect(_restore_focus)
		if id == focus_bonus_id:
			bonus_focus = b_btn

	progress_label.text = "ПРОЙДЕНО  %d / %d" % [completed_count, numbers.size()]
	_layout()
	if bonus_focus != null:
		var b_idx := bonus_buttons.find(bonus_focus)
		_inspect_bonus(bonus_focus.bonus_id)
		if b_idx >= 0 and b_idx < bonus_positions.size():
			var b_sec := maxi(0, int(bonus_metas[b_idx].get("sector", 1)) - 1)
			_ensure_visible(bonus_positions[b_idx].y, b_sec, true)
		if not bonus_focus.locked:
			bonus_focus.grab_focus.call_deferred()
	elif focus != null:
		var f_idx := buttons.find(focus)
		_inspect(focus.number)
		if f_idx >= 0 and f_idx < positions.size():
			_ensure_visible(positions[f_idx].y, f_idx / 5, true)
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
	_max_scroll_y = 0.0
	_update_scroll_buttons()
	queue_redraw()


func _inspect(number: int) -> void:
	selected = number
	selected_bonus_id = ""
	for button in buttons:
		button.selected = button.number == number
		button.queue_redraw()
	for b_btn in bonus_buttons:
		b_btn.selected = false
		b_btn.queue_redraw()

	var result := scores.get(str(number), {}) as Dictionary
	var num_idx := numbers.find(number)
	var button := buttons[num_idx] if num_idx >= 0 else null
	if button == null:
		return
	if num_idx < positions.size() and not _suppress_auto_scroll:
		_ensure_visible(positions[num_idx].y, num_idx / 5, false)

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
	_play_button.disabled = false
	_play_button.text = "ИГРАТЬ  »"
	queue_redraw()


func _bonus_type_label(ctype: String) -> String:
	return "НА ВРЕМЯ" if ctype == "speed" else "ГОЛОВОЛОМКА"


func _inspect_bonus(bonus_id: String) -> void:
	selected_bonus_id = bonus_id
	selected = 0
	for button in buttons:
		button.selected = false
		button.queue_redraw()
	var meta := {}
	var b_btn: Button = null
	var b_idx := -1
	for i in bonus_buttons.size():
		var is_match: bool = bonus_buttons[i].bonus_id == bonus_id
		bonus_buttons[i].selected = is_match
		bonus_buttons[i].queue_redraw()
		if is_match:
			b_btn = bonus_buttons[i]
			meta = bonus_metas[i]
			b_idx = i
	if b_btn == null:
		return
	if b_idx >= 0 and b_idx < bonus_positions.size() and not _suppress_auto_scroll:
		var b_sec := maxi(0, int(meta.get("sector", 1)) - 1)
		_ensure_visible(bonus_positions[b_idx].y, b_sec, false)

	var ctype := str(meta.get("type", "speed"))
	var type_label := _bonus_type_label(ctype)
	var title := str(meta.get("title", "")).to_upper()
	detail.text = "%s · %s" % [type_label, title]

	var avail := ProgressStoreScript.get_available_lanterns(_progress_cache)
	var need := int(meta.get("unlock_lanterns", 0))
	var result := bonus_scores.get(bonus_id, {}) as Dictionary

	if b_btn.locked and b_btn.can_unlock:
		_status_label.text = "МОЖНО ОТКРЫТЬ · ПОТРАТИТЬ %d ФОНАРЕЙ" % need
		_status_label.add_theme_color_override("font_color", Color("f2be54"))
	elif b_btn.locked:
		_status_label.text = "НУЖНО %d ФОНАРЕЙ · НЕ ХВАТАЕТ ЕЩЁ %d" % [need, maxi(0, need - avail)]
		_status_label.add_theme_color_override("font_color", Color("ffc857"))
	elif not result.is_empty():
		_status_label.text = "ПРОЙДЕН · НАГРАДА ПОЛУЧЕНА"
		_status_label.add_theme_color_override("font_color", Color("4de8a8"))
	else:
		var limit := float(meta.get("time_limit", 0.0))
		if limit > 0.0:
			_status_label.text = "ДОСТУПЕН · ЛИМИТ %s" % format_time(limit)
		else:
			_status_label.text = "ДОСТУПЕН · ПРОЙДИТЕ МАРШРУТ"
		_status_label.add_theme_color_override("font_color", Color("f2be54") if ctype == "speed" else Color("4de8a8"))

	_lantern_pill.visible = b_btn.locked
	if _lantern_pill.visible:
		_lantern_stat_label.text = "%d / %d" % [avail, need]

	var best_t := float(result.get("best_time", -1.0))
	_best_pill.visible = not result.is_empty() and best_t >= 0.0
	if _best_pill.visible:
		_best_stat_label.text = format_time(best_t)

	_play_button.visible = true
	if b_btn.locked:
		if b_btn.can_unlock:
			_play_button.disabled = false
			_play_button.text = "ОТКРЫТЬ · %d" % need
		else:
			_play_button.disabled = true
			_play_button.text = "НУЖНО %d ФОН." % need
	else:
		_play_button.disabled = false
		_play_button.text = "ИГРАТЬ  »"
	queue_redraw()


func _hover_level(button: Button) -> void:
	if button.disabled:
		return
	_suppress_auto_scroll = true
	button.grab_focus()
	_inspect(button.number)
	_suppress_auto_scroll = false


func _hover_bonus(button: Button) -> void:
	_suppress_auto_scroll = true
	if not button.locked:
		button.grab_focus()
	_inspect_bonus(button.bonus_id)
	_suppress_auto_scroll = false


func _on_bonus_pressed(bonus_id: String) -> void:
	for b_btn in bonus_buttons:
		if b_btn.bonus_id == bonus_id:
			if b_btn.locked:
				if selected_bonus_id == bonus_id and b_btn.can_unlock:
					bonus_unlock_requested.emit(bonus_id)
				else:
					_inspect_bonus(bonus_id)
			else:
				bonus_level_selected.emit(bonus_id)
			return


func on_bonus_unlocked(bonus_id: String, new_progress: Dictionary) -> void:
	_progress_cache = new_progress
	var available_lanterns := ProgressStoreScript.get_available_lanterns(new_progress)
	if _wallet_label != null:
		_wallet_label.text = str(available_lanterns)
		if _wallet_pill != null:
			_wallet_pill.pivot_offset = _wallet_pill.size * 0.5
			_wallet_pill.scale = Vector2.ONE * 1.22
			var tween := create_tween()
			tween.tween_property(_wallet_pill, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	for i in bonus_buttons.size():
		var b_btn := bonus_buttons[i]
		var meta := bonus_metas[i]
		b_btn.locked = not ProgressStoreScript.is_bonus_unlocked(new_progress, meta)
		b_btn.available_lanterns = available_lanterns
		b_btn.can_unlock = ProgressStoreScript.can_unlock_bonus(new_progress, meta)
		b_btn.lock_hint = "%d / %d" % [available_lanterns, b_btn.unlock_cost]
		b_btn.focus_mode = Control.FOCUS_NONE if b_btn.locked else Control.FOCUS_ALL
		b_btn.refresh_cursor()
		if b_btn.bonus_id == bonus_id:
			b_btn.unlock_flash = 1.0
		b_btn.queue_redraw()

	_inspect_bonus(bonus_id)
	if _map_canvas != null:
		_map_canvas.queue_redraw()


func _restore_focus() -> void:
	for index in buttons.size():
		if buttons[index].has_focus():
			_inspect(numbers[index])
			return
	for b_btn in bonus_buttons:
		if b_btn.has_focus():
			_inspect_bonus(b_btn.bonus_id)
			return


func _play_selected() -> void:
	if not selected_bonus_id.is_empty():
		for b_btn in bonus_buttons:
			if b_btn.bonus_id == selected_bonus_id:
				if b_btn.locked:
					if b_btn.can_unlock:
						bonus_unlock_requested.emit(selected_bonus_id)
				else:
					bonus_level_selected.emit(selected_bonus_id)
				return
		return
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
	_header_panel.position = Vector2(margin, size.y * 0.03)
	_header_panel.size = Vector2(bar_w, 82.0)
	_footer_panel.position = Vector2(margin, size.y * 0.855)
	_footer_panel.size = Vector2(bar_w, 102.0)
	error_label.position = Vector2(margin, size.y * 0.45)

	var vp_top := _header_panel.position.y + _header_panel.size.y + 6.0
	var vp_bottom := _footer_panel.position.y - 6.0
	var vp_h := maxf(200.0, vp_bottom - vp_top)
	_map_viewport.position = Vector2(0.0, vp_top)
	_map_viewport.size = Vector2(size.x, vp_h)

	if _scroll_down_btn != null:
		_scroll_down_btn.reset_size()
		var dw := maxf(300.0, _scroll_down_btn.size.x)
		_scroll_down_btn.size = Vector2(dw, 38.0)
		_scroll_down_btn.position = Vector2((size.x - dw) * 0.5, vp_bottom - 44.0)
	if _scroll_up_btn != null:
		_scroll_up_btn.reset_size()
		var uw := maxf(260.0, _scroll_up_btn.size.x)
		_scroll_up_btn.size = Vector2(uw, 38.0)
		_scroll_up_btn.position = Vector2((size.x - uw) * 0.5, vp_top + 6.0)

	positions.clear()
	bonus_positions.clear()
	if buttons.is_empty():
		_max_scroll_y = 0.0
		_scroll_y = 0.0
		_target_scroll_y = 0.0
		_map_canvas.size = Vector2(size.x, vp_h)
		_map_canvas.position = Vector2.ZERO
		_update_scroll_buttons()
		_map_canvas.queue_redraw()
		queue_redraw()
		return

	_sector_h = maxf(680.0, vp_h * 0.96)
	var sector_gap := 64.0
	_sector_step = _sector_h + sector_gap
	var sector_count := maxi(1, ceili(float(buttons.size()) / 5.0))
	var canvas_h := float(sector_count) * _sector_h + float(maxi(0, sector_count - 1)) * sector_gap
	_map_canvas.size = Vector2(size.x, canvas_h)
	_max_scroll_y = maxf(0.0, canvas_h - vp_h)
	_scroll_y = clampf(_scroll_y, 0.0, _max_scroll_y)
	_target_scroll_y = clampf(_target_scroll_y, 0.0, _max_scroll_y)
	_map_canvas.position = Vector2(0.0, -_scroll_y)

	var scale_k := clampf(minf(size.x / 1920.0, size.y / 1080.0), 0.72, 1.15)
	var btn_size := Vector2(210.0, 210.0) * scale_k
	var bonus_size := Vector2(204.0, 196.0) * scale_k

	for index in buttons.size():
		var sector_idx := index / 5
		var slot := index % 5
		var pt: Vector2 = SECTOR_ARC_EVEN[slot]
		var nx := pt.x if sector_idx % 2 == 0 else (1.0 - pt.x)
		var center := Vector2(nx * size.x, float(sector_idx) * _sector_step + pt.y * _sector_h)
		var button := buttons[index]
		button.size = btn_size
		button.position = center - Vector2(btn_size.x * 0.5, btn_size.y * 0.43)
		positions.append(center)

	for i in bonus_buttons.size():
		var b_btn := bonus_buttons[i]
		var meta := bonus_metas[i]
		var sector_idx := maxi(0, int(meta.get("sector", 1)) - 1)
		var ctype := str(meta.get("type", "speed"))
		var is_even_sector := sector_idx % 2 == 0
		var flank_x := (0.105 if ctype == "speed" else 0.895) if is_even_sector else (0.895 if ctype == "speed" else 0.105)
		var flank_y := 0.60 if ctype == "speed" else 0.28
		var center := Vector2(flank_x * size.x, float(sector_idx) * _sector_step + flank_y * _sector_h)
		var min_cx := margin + bonus_size.x * 0.5
		var max_cx := size.x - margin - bonus_size.x * 0.5
		center.x = clampf(center.x, min_cx, maxf(min_cx, max_cx))
		b_btn.size = bonus_size
		b_btn.position = center - Vector2(bonus_size.x * 0.5, bonus_size.y * 0.43)
		bonus_positions.append(center)

	_update_scroll_buttons()
	_map_canvas.queue_redraw()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("071525"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 184
	for index in 210:
		var sx := rng.randf_range(0, size.x)
		var sy := fposmod(rng.randf_range(0, size.y) - _scroll_y * 0.22, maxf(1.0, size.y))
		draw_circle(Vector2(sx, sy), rng.randf_range(0.7, 2.1), Color(0.55, 0.75, 0.9, rng.randf_range(0.12, 0.42)))

	if _max_scroll_y > 10.0 and _map_viewport != null:
		var track_x := size.x - 16.0
		var track_top := _map_viewport.position.y + 18.0
		var track_h := maxf(40.0, _map_viewport.size.y - 36.0)
		draw_line(Vector2(track_x, track_top), Vector2(track_x, track_top + track_h), Color("1d3c52", 0.55), 3.0, true)
		var total_h := _map_canvas.size.y if _map_canvas != null else _map_viewport.size.y
		var thumb_h := maxf(36.0, track_h * (_map_viewport.size.y / maxf(1.0, total_h)))
		var ratio := clampf(_scroll_y / _max_scroll_y, 0.0, 1.0)
		var thumb_y := track_top + ratio * (track_h - thumb_h)
		draw_line(Vector2(track_x, thumb_y), Vector2(track_x, thumb_y + thumb_h), Color("78dce8", 0.75), 4.0, true)


func _draw_map_canvas() -> void:
	if buttons.is_empty():
		return
	var margin := size.x * 0.05
	var sector_count := maxi(1, ceili(float(buttons.size()) / 5.0))
	if _font_bold != null:
		for s in sector_count:
			var sy := float(s) * _sector_step
			var theme := SpaceBackgroundTheme.for_level(s * 5 + 1)
			var roman: String = ["I", "II", "III", "IV"][s] if s < 4 else str(s + 1)
			var title := "СЕКТОР %s · %s" % [roman, theme.sector_name.to_upper()]
			var col := Color(theme.nav_accent.r, theme.nav_accent.g, theme.nav_accent.b, 0.82)
			_map_canvas.draw_string(_font_bold, Vector2(margin + 6.0, sy + 30.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col)
			if s > 0:
				var div_y := sy - 32.0
				_map_canvas.draw_line(Vector2(margin, div_y), Vector2(size.x - margin, div_y), Color("285770", 0.45), 1.5, true)

	for index in maxi(0, positions.size() - 1):
		var a := positions[index]
		var b := positions[index + 1]
		var c1: Vector2
		var c2: Vector2
		if index % 5 == 4:
			var out_dir := 1.0 if (index / 5) % 2 == 0 else -1.0
			var out_x := out_dir * size.x * 0.11
			c1 = a + Vector2(out_x, (b.y - a.y) * 0.35)
			c2 = b + Vector2(out_x, -(b.y - a.y) * 0.35)
		else:
			var prev := positions[index - 1] if index > 0 else a
			var next := positions[index + 2] if index + 2 < positions.size() else b
			c1 = a + (b - prev) * 0.25
			c2 = b - (next - a) * 0.25
		var radius := minf(buttons[index].size.x, buttons[index].size.y) * 0.33
		var cleared: bool = buttons[index].completed
		var theme_accent := SpaceBackgroundTheme.for_level(index + 1).nav_accent
		var tip_col := theme_accent if cleared else theme_accent.darkened(0.45)
		var line_col := theme_accent.darkened(0.18) if cleared else theme_accent.darkened(0.62)
		_draw_dashed_cubic(a, c1, c2, b, radius, line_col, tip_col)

	for i in bonus_positions.size():
		var b_center := bonus_positions[i]
		var meta := bonus_metas[i]
		var b_btn := bonus_buttons[i]
		var sector := maxi(1, int(meta.get("sector", 1)))
		var anchor_idx := mini((sector - 1) * 5 + (1 if str(meta.get("type", "speed")) == "speed" else 3), positions.size() - 1)
		if anchor_idx < 0:
			continue
		var a := positions[anchor_idx]
		var ctrl_x_shift := -36.0 if b_center.x < a.x else 36.0
		var ctrl_y_shift := 28.0 if str(meta.get("type", "speed")) == "speed" else -28.0
		var ctrl := (a + b_center) * 0.5 + Vector2(ctrl_x_shift, ctrl_y_shift)
		var col := (Color("f2be54") if b_btn.challenge_type == "speed" else Color("4de8a8"))
		if b_btn.locked:
			col = Color("43576b", 0.55)
		else:
			col.a = 0.72 if b_btn.completed else 0.45
		_draw_dashed_quad(a, ctrl, b_center, 46.0, 38.0, col)


func _draw_dashed_cubic(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, trim_r: float, line_col: Color, tip_col: Color) -> void:
	var pts: Array[Vector2] = []
	var steps := 24
	for s in range(steps + 1):
		var t := float(s) / float(steps)
		var pt := _cubic_bezier(p0, p1, p2, p3, t)
		if pt.distance_to(p0) > trim_r and pt.distance_to(p3) > trim_r:
			pts.append(pt)
	if pts.size() < 2:
		return
	for i in range(0, pts.size() - 1, 2):
		_map_canvas.draw_line(pts[i], pts[i + 1], line_col, 2.0, true)

	var tip := _cubic_bezier(p0, p1, p2, p3, 0.72)
	var tip_next := _cubic_bezier(p0, p1, p2, p3, 0.76)
	var dir := tip.direction_to(tip_next)
	if not dir.is_zero_approx():
		var side := dir.orthogonal()
		_map_canvas.draw_colored_polygon(
			PackedVector2Array([tip, tip - dir * 13 + side * 6, tip - dir * 10, tip - dir * 13 - side * 6]),
			tip_col
		)


func _draw_dashed_quad(p0: Vector2, p1: Vector2, p2: Vector2, trim_start: float, trim_end: float, col: Color) -> void:
	var pts: Array[Vector2] = []
	var steps := 16
	for s in range(steps + 1):
		var t := float(s) / float(steps)
		var u := 1.0 - t
		var pt := u * u * p0 + 2.0 * u * t * p1 + t * t * p2
		if pt.distance_to(p0) > trim_start and pt.distance_to(p2) > trim_end:
			pts.append(pt)
	for i in range(0, pts.size() - 1, 2):
		_map_canvas.draw_line(pts[i], pts[i + 1], col, 1.6, true)


func _cubic_bezier(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return u * u * u * p0 + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3


func _select_level(number: int) -> void:
	level_selected.emit(number)


func _clear_route() -> void:
	_dragging = false
	for button in buttons:
		if button.get_parent() != null:
			button.get_parent().remove_child(button)
		button.queue_free()
	buttons.clear()
	positions.clear()
	for b_btn in bonus_buttons:
		if b_btn.get_parent() != null:
			b_btn.get_parent().remove_child(b_btn)
		b_btn.queue_free()
	bonus_buttons.clear()
	bonus_positions.clear()
	bonus_metas.clear()
