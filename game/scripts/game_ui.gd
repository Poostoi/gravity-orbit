class_name GameUI
extends CanvasLayer

const UI_ICONS := preload("res://assets/ui/ui_icons.png")
const UI_FRAMES := preload("res://assets/ui/ui_frames.png")
const LANTERN_SHEET := preload("res://assets/sprites/markers/lantern-states.png")
const FONT_TECTUR := preload("res://assets/fonts/Tektur.ttf")

const HEART_FULL_RECT := Rect2(0, 0, 128, 128)
const HEART_EMPTY_RECT := Rect2(128, 0, 128, 128)
const ICON_TIMER_RECT := Rect2(256, 0, 128, 128)
const ICON_TROPHY_RECT := Rect2(384, 0, 128, 128)
const VICTORY_EMBLEM_RECT := Rect2(0, 144, 384, 192)

const PANEL_VICTORY_RECT := Rect2(4, 4, 64, 64)
const PANEL_DEFEAT_RECT := Rect2(76, 4, 64, 64)
const PANEL_TILE_RECT := Rect2(148, 4, 48, 48)
const PANEL_TILE_GOLD_RECT := Rect2(204, 4, 48, 48)
const BTN_FOCUS_RECT := Rect2(220, 76, 64, 40)
const KEYCAP_RECT := Rect2(220, 124, 48, 32)
const BADGE_CYAN_RECT := Rect2(220, 164, 48, 48)
const BADGE_GOLD_RECT := Rect2(276, 164, 48, 48)

const BTN_RECTS := {
	"primary": [Rect2(4, 76, 64, 40), Rect2(76, 76, 64, 40), Rect2(148, 76, 64, 40)],
	"secondary": [Rect2(4, 124, 64, 40), Rect2(76, 124, 64, 40), Rect2(148, 124, 64, 40)],
	"defeat": [Rect2(4, 172, 64, 40), Rect2(76, 172, 64, 40), Rect2(148, 172, 64, 40)],
}

@export_node_path("Hero") var hero_path: NodePath

@onready var charge_bar: JumpChargeBar = $Screen/JumpChargeBar
@onready var lives_container: HBoxContainer = $Screen/LivesContainer
@onready var pause_overlay: ColorRect = $Screen/PauseOverlay
@onready var pause_center: CenterContainer = $Screen/PauseOverlay/PauseCenter
@onready var pause_panel: PanelContainer = $Screen/PauseOverlay/PauseCenter/Panel
@onready var pause_title: Label = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/PauseTitle
@onready var pause_select_button: Button = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/SelectLevel
@onready var key_badge: PanelContainer = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/RestartHint/Row/KeyBadge
@onready var key_label: Label = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/RestartHint/Row/KeyBadge/KeyLabel
@onready var restart_label: Label = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/RestartHint/Row/RestartLabel
@onready var result_center: CenterContainer = $Screen/PauseOverlay/ResultCenter
@onready var result_panel: PanelContainer = $Screen/PauseOverlay/ResultCenter/Panel
@onready var victory_emblem: TextureRect = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/VictoryEmblem
@onready var result_title: Label = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/Title
@onready var stats_box: VBoxContainer = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox
@onready var lantern_card: PanelContainer = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/LanternCard
@onready var lantern_icons: HBoxContainer = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/LanternCard/Margin/Row/LanternIcons
@onready var lantern_meta: VBoxContainer = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/LanternCard/Margin/Row/LanternMeta
@onready var lantern_label: Label = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/LanternCard/Margin/Row/LanternMeta/LanternHeader/LanternLabel
@onready var lantern_value: Label = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/LanternCard/Margin/Row/LanternMeta/LanternHeader/LanternValue
@onready var lantern_progress: HBoxContainer = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/LanternCard/Margin/Row/LanternMeta/LanternProgress
@onready var time_card: PanelContainer = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/MetricsRow/TimeCard
@onready var time_badge: PanelContainer = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/MetricsRow/TimeCard/Margin/Row/TimeBadge
@onready var time_icon: TextureRect = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/MetricsRow/TimeCard/Margin/Row/TimeBadge/TimeIcon
@onready var time_label: Label = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/MetricsRow/TimeCard/Margin/Row/TimeText/TimeLabel
@onready var time_value: Label = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/MetricsRow/TimeCard/Margin/Row/TimeText/TimeValue
@onready var best_card: PanelContainer = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/MetricsRow/BestCard
@onready var best_badge: PanelContainer = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/MetricsRow/BestCard/Margin/Row/BestBadge
@onready var best_icon: TextureRect = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/MetricsRow/BestCard/Margin/Row/BestBadge/BestIcon
@onready var best_label: Label = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/MetricsRow/BestCard/Margin/Row/BestText/BestLabel
@onready var best_value: Label = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/StatsBox/MetricsRow/BestCard/Margin/Row/BestText/BestValue
@onready var next_button: Button = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/ActionsMargin/ActionsBox/Next
@onready var revive_button: Button = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/ActionsMargin/ActionsBox/Revive
@onready var retry_button: Button = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/ActionsMargin/ActionsBox/Retry
@onready var select_button: Button = $Screen/PauseOverlay/ResultCenter/Panel/Margin/Content/ActionsMargin/ActionsBox/Select
@onready var hero: Hero = get_node_or_null(hero_path) as Hero
@onready var level: Level = get_parent() as Level

var pause_open := false
var result_open := false
var _revive_in_progress := false

var _heart_full_tex: AtlasTexture
var _heart_empty_tex: AtlasTexture
var _lantern_off_tex: AtlasTexture
var _lantern_lit_tex: AtlasTexture
var _font_bold: FontVariation
var _font_medium: FontVariation


func _ready() -> void:
	if hero == null:
		push_error("GameUI: Hero не назначен")
		return
	if level == null:
		push_error("GameUI: Level не найден")
		return

	_init_assets_and_theme()

	charge_bar.set_minimum_charge_ratio(
		hero.min_jump_time / maxf(hero.max_charge_time, 0.001)
	)
	charge_bar.set_charge_ratio(0.0)
	hero.charge_ratio_changed.connect(charge_bar.set_charge_ratio)
	level.lives_changed.connect(_set_lives)
	level.game_over.connect(_show_game_over)
	level.level_completed.connect(_show_completion)
	retry_button.pressed.connect(_restart_level)
	revive_button.pressed.connect(_on_revive_pressed)
	next_button.pressed.connect(func(): level.next_requested.emit())
	select_button.pressed.connect(func(): level.selection_requested.emit())
	pause_select_button.pressed.connect(func(): level.selection_requested.emit())
	_set_lives(level.initial_lives)


func _process(_delta: float) -> void:
	if hero == null or pause_open or result_open:
		return

	var hero_screen := hero.get_global_transform_with_canvas().origin
	var launch_dir := -hero.global_transform.y.normalized()
	if hero.current_surface_planet != null:
		var outward := hero.global_position - hero.current_surface_planet.global_position
		if not outward.is_zero_approx():
			launch_dir = outward.normalized()

	var side_dir := hero.global_transform.x.normalized()
	charge_bar.position = hero_screen + side_dir * 8.0 - charge_bar.size * 0.5
	charge_bar.set_launch_direction(launch_dir)


func _init_assets_and_theme() -> void:
	_font_bold = _make_font(700)
	_font_medium = _make_font(500)

	_heart_full_tex = _atlas(UI_ICONS, HEART_FULL_RECT)
	_heart_empty_tex = _atlas(UI_ICONS, HEART_EMPTY_RECT)
	victory_emblem.texture = _atlas(UI_ICONS, VICTORY_EMBLEM_RECT)
	time_icon.texture = _atlas(UI_ICONS, ICON_TIMER_RECT)
	best_icon.texture = _atlas(UI_ICONS, ICON_TROPHY_RECT)

	var l_size := LANTERN_SHEET.get_size()
	var half_w := l_size.x * 0.5
	_lantern_off_tex = _atlas(LANTERN_SHEET, Rect2(0, 0, half_w, l_size.y))
	_lantern_lit_tex = _atlas(LANTERN_SHEET, Rect2(half_w, 0, half_w, l_size.y))

	pause_panel.add_theme_stylebox_override("panel", _frame_style(PANEL_VICTORY_RECT, 18, 0, 0))
	key_badge.add_theme_stylebox_override("panel", _frame_style(KEYCAP_RECT, 8, 12, 4))
	lantern_card.add_theme_stylebox_override("panel", _frame_style(PANEL_TILE_RECT, 12, 0, 0))
	time_card.add_theme_stylebox_override("panel", _frame_style(PANEL_TILE_RECT, 12, 0, 0))
	best_card.add_theme_stylebox_override("panel", _frame_style(PANEL_TILE_GOLD_RECT, 12, 0, 0))
	time_badge.add_theme_stylebox_override("panel", _frame_style(BADGE_CYAN_RECT, 10, 6, 6))
	best_badge.add_theme_stylebox_override("panel", _frame_style(BADGE_GOLD_RECT, 10, 6, 6))

	_style_button(pause_select_button, "secondary")

	for label in [pause_title, key_label, result_title, lantern_value, time_value, best_value]:
		label.add_theme_font_override("font", _font_bold)
	for label in [restart_label, lantern_label, time_label, best_label]:
		label.add_theme_font_override("font", _font_medium)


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


func _input(event: InputEvent) -> void:
	if pause_open and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_SPACE:
		get_viewport().set_input_as_handled()
		_restart_level()
		return

	if result_open and level.is_game_over and not _revive_in_progress and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		get_viewport().set_input_as_handled()
		_restart_level()


func _unhandled_input(event: InputEvent) -> void:
	if result_open:
		return

	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_set_pause(not pause_open)
		return

	if pause_open and event.is_action_pressed("jump"):
		get_viewport().set_input_as_handled()
		_restart_level()


func _set_pause(value: bool) -> void:
	if value:
		charge_bar.hide_immediately()
		if hero != null:
			hero.cancel_charge()

	pause_open = value
	charge_bar.visible = not value
	result_center.hide()
	pause_center.visible = value
	pause_overlay.visible = value
	get_tree().paused = value
	var bridge := _platform()
	if bridge != null:
		if value:
			bridge.gameplay_stop()
		else:
			bridge.gameplay_start()
	if value:
		pause_select_button.grab_focus()


func _set_lives(value: int) -> void:
	var visible_lives := clampi(value, 0, lives_container.get_child_count())

	for index in range(lives_container.get_child_count()):
		var heart := lives_container.get_child(index) as TextureRect
		if heart != null:
			heart.visible = true
			heart.texture = _heart_full_tex if index < visible_lives else _heart_empty_tex


func _show_game_over() -> void:
	_show_result("ВЫ ПРОЛЕТЕЛИ!", false)


func _show_completion(score: int, max_score: int) -> void:
	_populate_lanterns(score, max_score)
	time_value.text = LevelSelect.format_time(level.elapsed_time)
	best_card.visible = level.best_time >= 0
	if best_card.visible:
		best_value.text = LevelSelect.format_time(level.best_time)
	_show_result("ПОБЕДА", true)


func _populate_lanterns(score: int, max_score: int) -> void:
	for child in lantern_icons.get_children():
		child.queue_free()
	for child in lantern_progress.get_children():
		child.queue_free()

	lantern_card.visible = max_score > 0
	if max_score <= 0:
		return

	lantern_value.text = "%d / %d" % [score, max_score]

	if max_score <= 5:
		lantern_icons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lantern_meta.size_flags_horizontal = Control.SIZE_SHRINK_END
		lantern_progress.hide()
		for i in range(max_score):
			var icon := TextureRect.new()
			icon.custom_minimum_size = Vector2(40, 50)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			icon.texture = _lantern_lit_tex if i < score else _lantern_off_tex
			lantern_icons.add_child(icon)
	else:
		lantern_icons.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		lantern_meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lantern_progress.show()

		var badge := PanelContainer.new()
		badge.custom_minimum_size = Vector2(56, 56)
		badge.add_theme_stylebox_override("panel", _frame_style(BADGE_CYAN_RECT, 10, 6, 6))
		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.texture = _lantern_lit_tex if score > 0 else _lantern_off_tex
		badge.add_child(icon)
		lantern_icons.add_child(badge)

		for i in range(max_score):
			var seg := ColorRect.new()
			seg.custom_minimum_size = Vector2(0, 8)
			seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			seg.color = Color("4de8a8") if i < score else Color("1d3c52")
			lantern_progress.add_child(seg)


func _show_result(title: String, completed: bool) -> void:
	result_open = true
	pause_open = false
	charge_bar.hide_immediately()
	charge_bar.hide()
	pause_center.hide()
	result_title.text = title
	victory_emblem.visible = completed
	stats_box.visible = completed
	next_button.visible = completed and level.has_next_level
	var show_revive := (not completed) and level.can_revive() and _is_rewarded_available()
	revive_button.visible = show_revive
	revive_button.disabled = false
	retry_button.disabled = false
	select_button.disabled = false
	result_center.show()
	pause_overlay.visible = true
	get_tree().paused = true
	var bridge := _platform()
	if bridge != null:
		bridge.gameplay_stop()

	var accent := Color("f2be54") if completed else Color("f08f9c")
	result_title.add_theme_color_override("font_color", accent)
	result_panel.add_theme_stylebox_override(
		"panel",
		_frame_style(PANEL_VICTORY_RECT if completed else PANEL_DEFEAT_RECT, 18, 0, 0)
	)

	var primary: Button
	var primary_kind: String
	if show_revive:
		primary = revive_button
		primary_kind = "primary"
	elif completed:
		primary = next_button if next_button.visible else select_button
		primary_kind = "primary"
	else:
		primary = retry_button
		primary_kind = "defeat"

	for button in [next_button, revive_button, retry_button, select_button]:
		_style_button(button, primary_kind if button == primary else "secondary")
	primary.grab_focus()


func _style_button(button: Button, kind: String) -> void:
	var rects: Array = BTN_RECTS[kind]
	button.add_theme_stylebox_override("normal", _frame_style(rects[0], 14, 20, 10))
	button.add_theme_stylebox_override("hover", _frame_style(rects[1], 14, 20, 10))
	button.add_theme_stylebox_override("pressed", _frame_style(rects[2], 14, 20, 10))
	button.add_theme_stylebox_override("focus", _frame_style(BTN_FOCUS_RECT, 14, 20, 10))
	button.add_theme_font_override("font", _font_bold)

	var text_col := Color("05141f") if kind == "primary" else (Color("ffffff") if kind == "defeat" else Color("edf7fa"))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, text_col)


func _restart_level() -> void:
	level.restart_requested.emit()


func _platform() -> Node:
	return get_node_or_null("/root/PlatformBridge")


func _is_rewarded_available() -> bool:
	var bridge := _platform()
	return bridge != null and bool(bridge.is_rewarded_available())


func _on_revive_pressed() -> void:
	if _revive_in_progress or not level.can_revive():
		return
	var bridge := _platform()
	if bridge == null:
		return

	_revive_in_progress = true
	revive_button.disabled = true
	retry_button.disabled = true
	select_button.disabled = true

	var rewarded := bool(await bridge.show_rewarded("revive"))

	_revive_in_progress = false
	revive_button.disabled = false
	retry_button.disabled = false
	select_button.disabled = false

	if rewarded and level.revive():
		result_open = false
		result_center.hide()
		pause_overlay.visible = false
		charge_bar.visible = true
		get_tree().paused = false
		bridge.gameplay_start()
		return

	if not _is_rewarded_available():
		revive_button.visible = false
		retry_button.grab_focus()
