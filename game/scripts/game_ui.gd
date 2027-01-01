class_name GameUI
extends CanvasLayer

const UI_ICONS := preload("res://assets/ui/ui_icons.png")
const UI_FRAMES := preload("res://assets/ui/ui_frames.png")
const LANTERN_SHEET := preload("res://assets/sprites/markers/lantern-states.png")
const FONT_TECTUR := preload("res://assets/fonts/Tektur.ttf")
const ROUTE_EDGE_HINT_SCRIPT := preload("res://scripts/route_edge_hint.gd")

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
@onready var hud_lanterns_panel: PanelContainer = $Screen/HudLanternsPanel
@onready var hud_lantern_icons: HBoxContainer = $Screen/HudLanternsPanel/Margin/Row/HudLanternIcons
@onready var hud_lantern_count: Label = $Screen/HudLanternsPanel/Margin/Row/HudLanternCount
@onready var hud_timer_panel: PanelContainer = $Screen/HudTimerPanel
@onready var hud_timer_icon: TextureRect = $Screen/HudTimerPanel/Margin/Row/TimerIcon
@onready var hud_timer_label: Label = $Screen/HudTimerPanel/Margin/Row/TimerValue
@onready var hud_level_panel: PanelContainer = $Screen/HudLevelPanel
@onready var hud_level_label: Label = $Screen/HudLevelPanel/Margin/LevelLabel
@onready var hud_pause_button: Button = $Screen/HudPauseButton
@onready var pause_overlay: ColorRect = $Screen/PauseOverlay
@onready var pause_center: CenterContainer = $Screen/PauseOverlay/PauseCenter
@onready var pause_panel: PanelContainer = $Screen/PauseOverlay/PauseCenter/Panel
@onready var pause_title: Label = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/PauseTitle
@onready var pause_resume_button: Button = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/ResumeButton
@onready var pause_select_button: Button = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/SelectLevel
@onready var resume_key_badge: PanelContainer = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/PauseHints/ResumeHint/Row/KeyBadge
@onready var resume_key_label: Label = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/PauseHints/ResumeHint/Row/KeyBadge/KeyLabel
@onready var resume_hint_label: Label = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/PauseHints/ResumeHint/Row/ResumeLabel
@onready var key_badge: PanelContainer = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/PauseHints/RestartHint/Row/KeyBadge
@onready var key_label: Label = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/PauseHints/RestartHint/Row/KeyBadge/KeyLabel
@onready var restart_label: Label = $Screen/PauseOverlay/PauseCenter/Panel/Margin/Content/PauseHints/RestartHint/Row/RestartLabel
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
var _last_hud_lit_count := 0
var _seal_card: PanelContainer
var _seal_label: Label


func _ready() -> void:
	if hero == null:
		push_error("GameUI: Hero не назначен")
		return
	if level == null:
		push_error("GameUI: Level не найден")
		return

	_init_assets_and_theme()

	var edge_hint := ROUTE_EDGE_HINT_SCRIPT.new()
	edge_hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	$Screen.add_child(edge_hint)
	$Screen.move_child(edge_hint, 0)
	edge_hint.setup(level)

	charge_bar.set_minimum_charge_ratio(
		hero.min_jump_time / maxf(hero.max_charge_time, 0.001)
	)
	charge_bar.set_charge_ratio(0.0)
	hero.charge_ratio_changed.connect(charge_bar.set_charge_ratio)
	level.lives_changed.connect(_set_lives)
	level.lanterns_changed.connect(_set_lanterns)
	level.game_over.connect(_show_game_over)
	level.level_completed.connect(_show_completion)
	retry_button.pressed.connect(_restart_level)
	revive_button.pressed.connect(_on_revive_pressed)
	next_button.pressed.connect(func(): level.next_requested.emit())
	select_button.pressed.connect(func(): level.selection_requested.emit())
	pause_resume_button.pressed.connect(_on_pause_resume_pressed)
	pause_select_button.pressed.connect(func(): level.selection_requested.emit())
	hud_pause_button.pressed.connect(_on_hud_pause_pressed)
	_set_lives(level.initial_lives)
	_set_lanterns(level.score, level.lantern_planets.size())
	_update_hud_level()
	_update_hud_timer()


func _process(_delta: float) -> void:
	if hero == null or pause_open or result_open:
		return

	_update_hud_timer()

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
	var timer_tex := _atlas(UI_ICONS, ICON_TIMER_RECT)
	hud_timer_icon.texture = timer_tex
	time_icon.texture = timer_tex
	best_icon.texture = _atlas(UI_ICONS, ICON_TROPHY_RECT)

	var l_size := LANTERN_SHEET.get_size()
	var half_w := l_size.x * 0.5
	_lantern_off_tex = _atlas(LANTERN_SHEET, Rect2(0, 0, half_w, l_size.y))
	_lantern_lit_tex = _atlas(LANTERN_SHEET, Rect2(half_w, 0, half_w, l_size.y))

	hud_timer_panel.add_theme_stylebox_override("panel", _frame_style(PANEL_TILE_RECT, 12, 0, 0))
	hud_lanterns_panel.add_theme_stylebox_override("panel", _frame_style(PANEL_TILE_RECT, 12, 0, 0))
	hud_level_panel.add_theme_stylebox_override("panel", _frame_style(PANEL_TILE_RECT, 12, 0, 0))
	pause_panel.add_theme_stylebox_override("panel", _frame_style(PANEL_VICTORY_RECT, 18, 0, 0))
	resume_key_badge.add_theme_stylebox_override("panel", _frame_style(KEYCAP_RECT, 8, 12, 4))
	key_badge.add_theme_stylebox_override("panel", _frame_style(KEYCAP_RECT, 8, 12, 4))
	lantern_card.add_theme_stylebox_override("panel", _frame_style(PANEL_TILE_RECT, 12, 0, 0))
	time_card.add_theme_stylebox_override("panel", _frame_style(PANEL_TILE_RECT, 12, 0, 0))
	best_card.add_theme_stylebox_override("panel", _frame_style(PANEL_TILE_GOLD_RECT, 12, 0, 0))
	time_badge.add_theme_stylebox_override("panel", _frame_style(BADGE_CYAN_RECT, 10, 6, 6))
	best_badge.add_theme_stylebox_override("panel", _frame_style(BADGE_GOLD_RECT, 10, 6, 6))

	_style_button(hud_pause_button, "secondary")
	_style_button(pause_resume_button, "primary")
	_style_button(pause_select_button, "secondary")

	for label in [hud_timer_label, hud_level_label, hud_lantern_count, pause_title, resume_key_label, key_label, result_title, lantern_value, time_value, best_value]:
		label.add_theme_font_override("font", _font_bold)
	for label in [resume_hint_label, restart_label, lantern_label, time_label, best_label]:
		label.add_theme_font_override("font", _font_medium)

	_seal_card = PanelContainer.new()
	_seal_card.add_theme_stylebox_override("panel", _frame_style(PANEL_TILE_GOLD_RECT, 12, 0, 0))
	_seal_card.visible = false
	var seal_margin := MarginContainer.new()
	seal_margin.add_theme_constant_override("margin_left", 16)
	seal_margin.add_theme_constant_override("margin_top", 10)
	seal_margin.add_theme_constant_override("margin_right", 16)
	seal_margin.add_theme_constant_override("margin_bottom", 10)
	_seal_card.add_child(seal_margin)
	_seal_label = Label.new()
	_seal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_seal_label.add_theme_font_override("font", _font_bold)
	_seal_label.add_theme_font_size_override("font_size", 18)
	_seal_label.add_theme_color_override("font_color", Color("f2be54"))
	seal_margin.add_child(_seal_label)
	stats_box.add_child(_seal_card)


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
	hud_pause_button.visible = not value and not result_open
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
		pause_resume_button.grab_focus()
	var t := _telemetry()
	if t != null:
		t.track_pause(value)


func _on_hud_pause_pressed() -> void:
	if result_open or pause_open:
		return
	_set_pause(true)


func _on_pause_resume_pressed() -> void:
	if not pause_open:
		return
	_set_pause(false)


func _update_hud_level() -> void:
	if level == null or hud_level_panel == null or hud_level_label == null:
		return
	if level.is_bonus_level():
		var is_speed := level.challenge_type == "speed"
		var sym := "⚡" if is_speed else "◈"
		var code := level.display_code if not level.display_code.is_empty() else level.level_id.to_upper()
		var title := level.display_title.strip_edges()
		hud_level_label.text = ("%s %s · %s" % [sym, code, title.to_upper()]) if not title.is_empty() else ("%s %s" % [sym, code])
		hud_level_label.add_theme_color_override("font_color", Color("f2be54") if is_speed else Color("4de8a8"))
		hud_level_panel.add_theme_stylebox_override("panel", _frame_style(PANEL_TILE_GOLD_RECT if is_speed else PANEL_TILE_RECT, 12, 0, 0))
		hud_level_panel.visible = true
	elif level.level_number > 0:
		var title := level.display_title.strip_edges()
		hud_level_label.text = ("УРОВЕНЬ %02d · %s" % [level.level_number, title.to_upper()]) if not title.is_empty() else ("УРОВЕНЬ %02d" % level.level_number)
		hud_level_label.add_theme_color_override("font_color", Color("edf7fa"))
		hud_level_panel.add_theme_stylebox_override("panel", _frame_style(PANEL_TILE_RECT, 12, 0, 0))
		hud_level_panel.visible = true
	else:
		hud_level_panel.visible = false


func _update_hud_timer() -> void:
	if level == null:
		return
	if level.has_time_limit():
		var remaining := level.get_remaining_time()
		hud_timer_label.text = LevelSelect.format_time(remaining)
		if remaining <= 5.0 and not level.is_level_completed:
			var pulse := 0.72 + 0.28 * sin(Time.get_ticks_msec() * 0.015)
			hud_timer_label.add_theme_color_override("font_color", Color("ff6b6b"))
			hud_timer_icon.modulate = Color("ff6b6b")
			hud_timer_panel.modulate = Color(1.0, pulse, pulse, 1.0)
		else:
			hud_timer_label.add_theme_color_override("font_color", Color("edf7fa"))
			hud_timer_icon.modulate = Color.WHITE
			hud_timer_panel.modulate = Color.WHITE
	else:
		hud_timer_label.text = LevelSelect.format_time(level.elapsed_time)
		hud_timer_label.add_theme_color_override("font_color", Color("edf7fa"))
		hud_timer_icon.modulate = Color.WHITE
		hud_timer_panel.modulate = Color.WHITE


func _set_lanterns(lit_count: int, total_count: int) -> void:
	hud_lanterns_panel.visible = total_count > 0
	if total_count <= 0:
		_clear_lantern_icons()
		_last_hud_lit_count = 0
		return

	var clamped_lit := clampi(lit_count, 0, total_count)
	var gained := clamped_lit > _last_hud_lit_count
	_last_hud_lit_count = clamped_lit

	if total_count <= 5:
		hud_lantern_count.hide()
		hud_lantern_icons.show()
		if hud_lantern_icons.get_child_count() != total_count:
			_clear_lantern_icons()
			for i in range(total_count):
				hud_lantern_icons.add_child(_create_lantern_icon(i < clamped_lit, Vector2(30, 38)))
		else:
			for i in range(total_count):
				var icon := hud_lantern_icons.get_child(i) as TextureRect
				if icon != null:
					icon.texture = _lantern_lit_tex if i < clamped_lit else _lantern_off_tex
		if gained:
			var lit_icon := hud_lantern_icons.get_child(clamped_lit - 1) as TextureRect
			if lit_icon != null:
				lit_icon.pivot_offset = lit_icon.custom_minimum_size * 0.5
				lit_icon.scale = Vector2.ONE * 1.25
				var tween := create_tween()
				tween.tween_property(lit_icon, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		hud_lantern_icons.show()
		if hud_lantern_icons.get_child_count() != 1:
			_clear_lantern_icons()
			hud_lantern_icons.add_child(_create_lantern_icon(clamped_lit > 0, Vector2(28, 36)))
		else:
			var icon := hud_lantern_icons.get_child(0) as TextureRect
			if icon != null:
				icon.texture = _lantern_lit_tex if clamped_lit > 0 else _lantern_off_tex
		hud_lantern_count.text = "%d / %d" % [clamped_lit, total_count]
		hud_lantern_count.show()


func _clear_lantern_icons() -> void:
	for child in hud_lantern_icons.get_children():
		hud_lantern_icons.remove_child(child)
		child.queue_free()


func _create_lantern_icon(is_lit: bool, min_size: Vector2) -> TextureRect:
	var icon := TextureRect.new()
	icon.custom_minimum_size = min_size
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.texture = _lantern_lit_tex if is_lit else _lantern_off_tex
	return icon


func _set_lives(value: int) -> void:
	var visible_lives := clampi(value, 0, lives_container.get_child_count())

	for index in range(lives_container.get_child_count()):
		var heart := lives_container.get_child(index) as TextureRect
		if heart != null:
			heart.visible = true
			heart.texture = _heart_full_tex if index < visible_lives else _heart_empty_tex


func _show_game_over() -> void:
	_show_result("ВРЕМЯ ВЫШЛО!" if level.is_time_out else "ВЫ ПРОЛЕТЕЛИ!", false)


func _show_completion(score: int, max_score: int) -> void:
	_populate_lanterns(score, max_score)
	if level.has_time_limit():
		time_label.text = "ВРЕМЯ · ОСТАТОК +%s" % LevelSelect.format_time(level.get_remaining_time())
	else:
		time_label.text = "ВРЕМЯ"
	time_value.text = LevelSelect.format_time(level.elapsed_time)
	best_card.visible = level.best_time >= 0
	if best_card.visible:
		best_value.text = LevelSelect.format_time(level.best_time)
	if level.is_bonus_level():
		_seal_card.visible = true
		_seal_label.text = "⚡ ПЕЧАТЬ СКОРОСТИ ПОЛУЧЕНА" if level.challenge_type == "speed" else "◈ ПЕЧАТЬ ТАКТИКИ ПОЛУЧЕНА"
	else:
		_seal_card.visible = false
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
	_update_hud_timer()
	result_open = true
	pause_open = false
	charge_bar.hide_immediately()
	charge_bar.hide()
	hud_pause_button.hide()
	pause_center.hide()
	result_title.text = title
	victory_emblem.visible = completed
	stats_box.visible = completed
	next_button.visible = completed and level.has_next_level
	var show_revive := (not completed) and level.can_revive() and _is_rewarded_available()
	revive_button.visible = show_revive
	if show_revive:
		var t := _telemetry()
		if t != null:
			var lvl_key := level.level_id if level.is_bonus_level() else ("L%02d" % level.level_number)
			t.track_ad_offer("rewarded", "revive", {"level_key": lvl_key})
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


func _telemetry() -> Node:
	return get_node_or_null("/root/Telemetry")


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
		hud_pause_button.visible = true
		get_tree().paused = false
		bridge.gameplay_start()
		return

	if not _is_rewarded_available():
		revive_button.visible = false
		retry_button.grab_focus()
