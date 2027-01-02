extends SceneTree

const LevelCatalogScript := preload("res://scripts/level_catalog.gd")
const ProgressStoreScript := preload("res://scripts/progress_store.gd")
const GAME_SCENE := preload("res://scenes/game.tscn")
const TEST_SAVE := "user://progress-test.json"
const TEST_GAME_SAVE := "user://progress-game-test.json"

var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var levels := LevelCatalogScript.discover()
	_check(levels.has(1), "каталог должен находить сцену уровня №1")
	for number in range(1, 21):
		_check(levels.has(number), "каталог должен находить сцену уровня №%d" % number)

	var progress := ProgressStoreScript.create_progress(1)
	_check(progress.unlocked_levels == [1], "новый прогресс должен открывать только первый уровень")

	progress = ProgressStoreScript.record_result(progress, 1, 3, 5, 2)
	_check(progress.unlocked_levels == [1, 2], "финиш должен открывать следующий уровень")
	_check(progress.scores["1"].score == 3, "результат уровня должен сохраняться")

	progress = ProgressStoreScript.record_result(progress, 1, 1, 5, 2)
	_check(progress.scores["1"].score == 3, "худший результат не должен заменять лучший")
	progress = ProgressStoreScript.record_result(progress, 1, 1, 5, 2, 42.5)
	progress = ProgressStoreScript.record_result(progress, 1, 4, 5, 2, 50.0)
	_check(progress.scores["1"].score == 4 and progress.scores["1"].best_time == 42.5, "счёт и время сохраняются независимо")
	progress = ProgressStoreScript.record_result(progress, 1, 3, 5, 2, 39.25)
	_check(progress.scores["1"].best_time == 39.25, "быстрое прохождение обновляет лучшее время")

	_check(ProgressStoreScript.save_progress(progress, TEST_SAVE), "прогресс должен записываться")
	var loaded := ProgressStoreScript.load_progress(TEST_SAVE)
	_check(loaded == progress, "записанный прогресс должен читаться без изменений")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_GAME_SAVE))
	var first_run := GAME_SCENE.instantiate()
	first_run.progress_path = TEST_GAME_SAVE
	root.add_child(first_run)
	await process_frame
	_check(first_run.current_level != null, "первый запуск должен сразу открывать уровень")
	_check(not first_run.level_select.visible, "первый запуск не должен показывать меню")
	var first_level: Level = first_run.current_level
	var ui: GameUI = first_level.get_node("GameUI")
	var before_time := first_level.elapsed_time
	var before_hud_timer := ui.hud_timer_label.text
	_check(ui.hud_timer_panel.visible and ui.hud_pause_button.visible, "HUD показывает таймер и кнопку паузы")
	_check(ui.hud_level_panel.visible and ui.hud_level_label.text == "УРОВЕНЬ 01", "HUD показывает номер текущего уровня")
	_check(ui.hud_lanterns_panel.visible and ui.hud_lantern_icons.get_child_count() == first_level.lantern_planets.size(), "HUD показывает слоты всех фонарей уровня")
	for frame in 3:
		await process_frame
	_check(first_level.elapsed_time > before_time, "таймер идёт во время игры")
	_check(ui.hud_timer_label.text == LevelSelect.format_time(first_level.elapsed_time) and ui.hud_timer_label.text != before_hud_timer, "HUD таймер обновляется в реальном времени")
	first_level.score = 1
	first_level.lanterns_changed.emit(1, first_level.lantern_planets.size())
	_check((ui.hud_lantern_icons.get_child(0) as TextureRect).texture == ui._lantern_lit_tex, "зажжённый фонарь сразу обновляется в HUD")
	ui._set_pause(true)
	var paused_time := first_level.elapsed_time
	var paused_hud_timer := ui.hud_timer_label.text
	for frame in 3:
		await process_frame
	_check(first_level.elapsed_time == paused_time and ui.hud_timer_label.text == paused_hud_timer, "таймер не учитывает паузу")
	ui._set_pause(false)
	var time_before_life_loss := first_level.elapsed_time
	first_level._lose_life()
	for frame in 3:
		await process_frame
	_check(first_level.elapsed_time > time_before_life_loss and not first_level.is_game_over, "при потере жизни таймер продолжает тикать")
	_click_at(ui.hud_pause_button.get_global_rect().get_center())
	await process_frame
	_check(paused and ui.pause_open and not ui.hud_pause_button.visible, "клик по кнопке паузы открывает меню паузы")
	_check(first_level.hero.hero_state != Hero.HeroState.CHARGING, "клик по кнопке паузы не запускает заряд прыжка")
	_click_at(ui.pause_resume_button.get_global_rect().get_center())
	await process_frame
	_check(not paused and not ui.pause_open and ui.hud_pause_button.visible, "кнопка «Продолжить» закрывает меню паузы")
	first_level.is_level_completed = true
	first_level.level_completed.emit(3, 5)
	await process_frame
	_check(first_run.current_level == first_level, "после финиша экран результата сохраняет уровень")
	_check(paused and ui.result_center.visible, "после финиша результат должен ставить игру на паузу")
	_check(ui.lantern_card.visible and ui.lantern_value.text == "3 / 5", "результат показывает текущие очки")
	_check(ui.best_card.visible and not ui.best_value.text.is_empty(), "результат показывает лучшее время")
	_check(ui.next_button.visible and ui.next_button.has_focus(), "следующий уровень должен получать фокус")
	_check(first_run.progress.unlocked_levels.has(2), "финиш первого уровня должен открывать второй")
	ui.next_button.pressed.emit()
	await process_frame
	_check(first_run.current_level.level_number == 2 and not paused, "следующий уровень должен запускаться")
	var second_level: Level = first_run.current_level
	var second_ui: GameUI = second_level.get_node("GameUI")
	second_ui._set_pause(true)
	_check(second_ui.pause_resume_button.visible and second_ui.pause_resume_button.has_focus(), "меню паузы фокусирует кнопку «Продолжить»")
	_check(second_ui.pause_select_button.visible, "меню паузы показывает кнопку «Выбор уровня»")
	var pause_escape := InputEventKey.new()
	pause_escape.keycode = KEY_ESCAPE
	pause_escape.physical_keycode = KEY_ESCAPE
	pause_escape.pressed = true
	root.push_input(pause_escape)
	await process_frame
	_check(not paused and not second_ui.pause_open, "повторный Esc закрывает меню паузы")
	second_ui._set_pause(true)
	var pause_restart := InputEventKey.new()
	pause_restart.keycode = KEY_SPACE
	pause_restart.physical_keycode = KEY_SPACE
	pause_restart.pressed = true
	root.push_input(pause_restart)
	_check(first_run.current_level != second_level and not paused, "Space перезапускает уровень из паузы даже при фокусе на кнопках")
	_check((first_run.current_level.get_node("GameUI") as GameUI).hud_timer_label.text == "00:00.00", "полный рестарт сбрасывает HUD таймер")
	second_level = first_run.current_level
	second_ui = second_level.get_node("GameUI")
	second_ui._set_pause(true)
	await process_frame
	_click_at(second_ui.pause_select_button.get_global_rect().get_center())
	await process_frame
	_check(first_run.current_level == null and first_run.level_select.visible and not paused, "выбор уровня из паузы открывает маршрут и снимает паузу")
	_check(first_run.level_select.buttons[1].has_focus(), "маршрут из паузы фокусирует текущий уровень")
	first_run._start_level(2)
	second_level = first_run.current_level
	second_ui = second_level.get_node("GameUI")
	second_level.is_game_over = true
	second_level.game_over.emit()
	_check(paused and second_ui.result_title.text == "ВЫ ПРОЛЕТЕЛИ!", "поражение должно открывать экран")
	_check(not second_ui.next_button.visible and second_ui.retry_button.visible, "при поражении доступен повтор")
	second_ui.select_button.grab_focus()
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape)
	_check(paused and second_ui.result_open, "Esc не закрывает экран поражения")
	var jump := InputEventKey.new()
	jump.keycode = KEY_SPACE
	jump.physical_keycode = KEY_SPACE
	jump.pressed = true
	root.push_input(jump)
	jump.pressed = false
	root.push_input(jump)
	await process_frame
	_check(first_run.current_level != second_level and not paused, "Space перезапускает уровень после поражения")
	second_level = first_run.current_level
	second_ui = second_level.get_node("GameUI")
	second_level.is_game_over = true
	second_level.game_over.emit()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(-10, -10)
	root.push_input(click)
	click.pressed = false
	root.push_input(click)
	_check(paused and second_ui.result_open, "щелчок вне кнопок не запускает повтор")
	await process_frame
	var select_position := second_ui.select_button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = select_position
	motion.global_position = select_position
	root.push_input(motion, true)
	click.position = select_position
	click.global_position = select_position
	click.pressed = true
	root.push_input(click, true)
	click.pressed = false
	root.push_input(click, true)
	await process_frame
	_check(first_run.current_level == null and first_run.level_select.visible and not paused, "выбор открывает маршрут")
	_check(first_run.level_select.buttons[1].has_focus(), "маршрут фокусирует текущий доступный уровень")
	var route: LevelSelect = first_run.level_select
	_move_to(route.buttons[0].global_position + route.buttons[0].size * Vector2(0.5, 0.43))
	await process_frame
	_check(route.selected == 1 and route.buttons[0].has_focus() and route._best_pill.visible and route._lantern_pill.visible, "наведение синхронизирует описание, подсветку и клавиатурный фокус")
	_move_to(Vector2.ZERO)
	await process_frame
	_check(route.selected == 1 and route.buttons[0].has_focus(), "уход мыши сохраняет фокус уровня, доступного клавиатуре")
	first_run._start_level(1)
	var replay: Level = first_run.current_level
	var replay_ui: GameUI = replay.get_node("GameUI")
	replay.is_level_completed = true
	replay.level_completed.emit(1, 5)
	_check(replay_ui.lantern_card.visible and replay_ui.lantern_value.text == "1 / 5" and replay_ui.best_card.visible, "повтор показывает текущие очки и лучшее время")
	replay_ui.select_button.pressed.emit()
	await process_frame
	_check(first_run.level_select.buttons[1].has_focus(), "после финиша маршрут фокусирует следующий уровень")
	first_run.queue_free()
	await process_frame
	var map := preload("res://scenes/level_select.tscn").instantiate() as LevelSelect
	root.add_child(map)
	map.show_progress(levels, {"unlocked_levels": [1], "scores": {}}, 1)
	await process_frame
	var locked := map.buttons[1]
	_move_to(locked.global_position + locked.size * Vector2(0.5, 0.43))
	await process_frame
	_check(map.buttons[0].has_focus() and map.selected == 1, "наведение на закрытый уровень не меняет визуальный и клавиатурный выбор")
	_move_to(Vector2.ZERO)
	await process_frame
	var clicks: Array[int] = []
	map.level_selected.connect(func(number: int): clicks.append(number))
	var planet := map.buttons[0]
	_click_at(planet.global_position + Vector2(10, 10))
	_check(clicks.is_empty(), "нажатие по пустому фону ячейки не запускает уровень")
	_click_at(planet.global_position + planet.size * Vector2(0.5, 0.43))
	_check(clicks == [1], "нажатие по планете запускает уровень")
	_check(LevelSelect.format_time(65.25) == "01:05.25", "время отображается с точностью до сотых")
	map.queue_free()
	await process_frame

	var returning_run := GAME_SCENE.instantiate()
	returning_run.progress_path = TEST_GAME_SAVE
	var saved_progress := ProgressStoreScript.load_progress(TEST_GAME_SAVE)
	saved_progress.unlocked_levels.append(999)
	_check(ProgressStoreScript.save_progress(saved_progress, TEST_GAME_SAVE), "прогресс с недоступным уровнем должен сохраняться")
	root.add_child(returning_run)
	await process_frame
	_check(returning_run.current_level != null, "повторный запуск должен автоматически открывать последний доступный уровень")
	_check(returning_run.current_level.level_number == 2, "при запуске должен выбираться максимальный открытый номер из каталога")
	_check(returning_run._get_latest_unlocked_level() == 2, "недоступная запись не должна выбирать уровень вне каталога")
	_check(not returning_run.level_select.visible, "автозапуск уровня должен скрыть экран выбора")
	_check(returning_run.progress.unlocked_levels.has(2), "повторный запуск должен восстанавливать открытые уровни")
	_check(returning_run.progress.scores["1"].score == 3, "повторный запуск должен восстанавливать очки")
	_check(returning_run.current_level.process_mode == Node.PROCESS_MODE_PAUSABLE, "уровень должен останавливаться при паузе дерева")
	_check(returning_run.level_select.process_mode == Node.PROCESS_MODE_ALWAYS, "экран выбора должен работать при паузе дерева")
	paused = true
	var paused_level: Level = returning_run.current_level
	returning_run._start_level(1)
	_check(not paused_level.background_music.playing, "при рестарте во время паузы старая музыка должна остановиться до снятия паузы")
	_check(not paused, "выбор уровня из паузы должен снять паузу")
	_check(returning_run.current_level.level_number == 1, "после выбора должен открыться выбранный уровень")
	returning_run.progress.unlocked_levels.append(20)
	returning_run._start_level(20)
	var last_level: Level = returning_run.current_level
	var last_ui: GameUI = last_level.get_node("GameUI")
	last_level.is_level_completed = true
	last_level.level_completed.emit(0, 0)
	_check(not last_ui.next_button.visible and last_ui.select_button.has_focus(), "последний уровень фокусирует маршрут")
	_check(last_ui.result_title.text == "ПОБЕДА", "последний уровень показывает победу")
	_check(not last_ui.lantern_card.visible and last_ui.time_card.visible, "без фонарей показано время без нулевых очков")
	last_ui._set_lanterns(0, 0)
	_check(not last_ui.hud_lanterns_panel.visible, "HUD скрывает блок фонарей на уровне без фонарей")
	last_ui.retry_button.pressed.emit()
	_check(returning_run.current_level != last_level and not paused, "повтор последнего уровня запускает его заново")
	paused = false
	returning_run.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_GAME_SAVE))

	await _run_bonus_tests()

	await create_timer(0.15).timeout

	if failures == 0:
		print("Progression tests: OK (%d checks)" % checks)
	else:
		printerr("Progression tests: %d failure(s)" % failures)
	quit(failures)


func _click_at(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	var click := InputEventMouseButton.new()
	click.position = point
	click.global_position = point
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	root.push_input(click, true)
	click.pressed = false
	root.push_input(click, true)


func _move_to(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		return
	failures += 1
	printerr("FAIL: " + message)


func _run_bonus_tests() -> void:
	var levels := LevelCatalogScript.discover()
	_check(levels.size() == 20, "основной каталог должен содержать только 20 уровней")
	var bonus := LevelCatalogScript.discover_bonus()
	_check(bonus.has("1a") and bonus.has("1b"), "бонусный каталог должен находить 1a и 1b")
	if not bonus.has("1a") or not bonus.has("1b"):
		return
	_check(bonus["1a"].sector == 1 and bonus["1a"].unlock_lanterns == 8 and bonus["1a"].time_limit > 0.0, "метаданные 1a корректны")
	_check(bonus["1b"].sector == 1 and bonus["1b"].unlock_lanterns == 12 and bonus["1b"].time_limit == 0.0, "метаданные 1b корректны")

	var legacy := ProgressStoreScript.normalize_progress({"version": 1, "unlocked_levels": [1, 2], "scores": {"1": {"score": 3, "max_score": 3}}, "bonus_scores": {"1a": {"completed": true}}})
	_check(legacy.has("bonus_scores") and legacy.has("seals") and legacy.has("unlocked_bonuses"), "старое сохранение мигрирует с bonus_scores, unlocked_bonuses и seals")
	_check(ProgressStoreScript.is_bonus_unlocked(legacy, bonus["1a"]), "старое сохранение с пройденным bonus_scores сохраняет доступ к 1a")
	var p := ProgressStoreScript.create_progress(1)
	p = ProgressStoreScript.record_result(p, 1, 2, 2, 2, 10.0)
	p = ProgressStoreScript.record_result(p, 2, 3, 3, 3, 12.0)
	p = ProgressStoreScript.record_result(p, 3, 2, 3, 4, 15.0)
	_check(ProgressStoreScript.get_total_lanterns(p) == 7, "сумма фонарей считается точно")
	_check(ProgressStoreScript.get_available_lanterns(p) == 7, "доступные фонари равны 7")
	_check(not ProgressStoreScript.is_bonus_unlocked(p, bonus["1a"]), "при 7 фонарях 1a закрыт")
	_check(not ProgressStoreScript.can_unlock_bonus(p, bonus["1a"]), "при 7 фонарях 1a нельзя открыть")
	p = ProgressStoreScript.record_result(p, 4, 1, 3, 5, 18.0)
	_check(ProgressStoreScript.get_total_lanterns(p) == 8, "сумма фонарей стала 8")
	_check(not ProgressStoreScript.is_bonus_unlocked(p, bonus["1a"]), "сам по себе сбор 8 фонарей не открывает 1a без траты")
	_check(ProgressStoreScript.can_unlock_bonus(p, bonus["1a"]), "при 8 доступных фонарях 1a можно открыть")
	_check(not ProgressStoreScript.can_unlock_bonus(p, bonus["1b"]), "при 8 доступных фонарях 1b нельзя открыть")
	var p_unlocked := ProgressStoreScript.unlock_bonus_level(p, bonus["1a"])
	_check(ProgressStoreScript.is_bonus_unlocked(p_unlocked, bonus["1a"]), "после траты 8 фонарей 1a открыт")
	_check(ProgressStoreScript.get_spent_lanterns(p_unlocked) == 8, "потрачено 8 фонарей")
	_check(ProgressStoreScript.get_available_lanterns(p_unlocked) == 0, "доступно 0 фонарей после траты")
	var p12 := ProgressStoreScript.record_result(p_unlocked, 5, 4, 4, 6, 20.0)
	_check(ProgressStoreScript.get_available_lanterns(p12) == 4, "после траты 8 и сбора 4 доступно 4 фонаря, 1b ещё нельзя открыть")
	_check(not ProgressStoreScript.can_unlock_bonus(p12, bonus["1b"]), "при 4 доступных фонарях 1b нельзя открыть")
	_check(legacy.unlocked_levels == [1, 2] and legacy.scores["1"].score == 3, "миграция сохраняет старые уровни и очки")

	var p2 := ProgressStoreScript.record_bonus_result(p_unlocked, "1a", "sector1_speed", "speed", 1, 20.0, 35.0)
	_check(p2.bonus_scores["1a"].best_time == 20.0 and is_equal_approx(p2.bonus_scores["1a"].best_remaining, 15.0), "бонусный результат сохраняет время и остаток")
	_check(p2.seals.has("sector1_speed"), "печать скорости сохраняется")
	var p_other := ProgressStoreScript.record_bonus_result(p, "1a", "sector1_speed", "speed", 1, 18.5, 35.0)
	var merged := ProgressStoreScript.merge_progress(p2, p_other)
	_check(merged.bonus_scores["1a"].best_time == 18.5 and is_equal_approx(merged.bonus_scores["1a"].best_remaining, 16.5), "merge_progress выбирает лучшее время и остаток")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_GAME_SAVE))
	var game_run := GAME_SCENE.instantiate()
	game_run.progress_path = TEST_GAME_SAVE
	root.add_child(game_run)
	await process_frame
	game_run.progress = p2.duplicate(true)
	game_run._show_level_select()
	await process_frame
	_check(game_run.level_select.bonus_buttons.size() >= 2, "карта маршрута создаёт кнопки доп-уровней")
	_check(game_run.level_select._max_scroll_y > 0.0, "карта с 20 уровнями включает вертикальную прокрутку")
	var min_main_x := INF
	var max_main_x := -INF
	for i in mini(5, game_run.level_select.positions.size()):
		min_main_x = minf(min_main_x, game_run.level_select.positions[i].x)
		max_main_x = maxf(max_main_x, game_run.level_select.positions[i].x)
	for b_pos in game_run.level_select.bonus_positions:
		_check(b_pos.x < min_main_x or b_pos.x > max_main_x, "боковые планеты вынесены за пределы коридора основных планет")
	var p6 := p2.duplicate(true)
	p6["unlocked_levels"] = [1, 2, 3, 4, 5, 6]
	game_run.level_select.show_progress(game_run.levels, p6, 6, game_run.bonus_levels)
	_check(game_run.level_select._scroll_y > 0.0, "фокус на уровне 6 прокручивает карту вниз ко второму сектору")
	game_run.level_select._inspect_bonus("1b")
	_check(game_run.level_select._play_button.visible and game_run.level_select._play_button.disabled, "закрытый 1b при нехватке фонарей показывает неактивную кнопку")
	game_run.level_select._inspect_bonus("1a")
	_check(game_run.level_select._play_button.visible and not game_run.level_select._play_button.disabled, "открытый 1a показывает активную кнопку ИГРАТЬ")

	var unlock_run := GAME_SCENE.instantiate()
	unlock_run.progress_path = TEST_GAME_SAVE
	root.add_child(unlock_run)
	await process_frame
	unlock_run.progress = p.duplicate(true)
	unlock_run._show_level_select()
	await process_frame
	unlock_run.level_select._inspect_bonus("1a")
	_check(not unlock_run.level_select._play_button.disabled and unlock_run.level_select._play_button.text.contains("ОТКРЫТЬ"), "при достаточных фонарях кнопка предлагает открыть 1a")
	unlock_run.level_select._play_button.pressed.emit()
	await process_frame
	_check(ProgressStoreScript.is_bonus_unlocked(unlock_run.progress, bonus["1a"]), "нажатие ОТКРЫТЬ разблокирует 1a и тратит фонари")
	_check(ProgressStoreScript.get_available_lanterns(unlock_run.progress) == 0, "баланс фонарей уменьшился после открытия 1a")
	_check(unlock_run.level_select._play_button.text == "ИГРАТЬ  »", "после открытия кнопка сразу меняется на ИГРАТЬ")
	unlock_run.queue_free()
	await process_frame

	game_run._start_bonus_level("1a")
	await process_frame
	var bonus_lvl: Level = game_run.current_level
	_check(bonus_lvl != null and bonus_lvl.is_bonus_level() and bonus_lvl.has_time_limit(), "бонусный уровень 1a запускается")
	var b_ui: GameUI = bonus_lvl.get_node("GameUI")
	_check(b_ui.hud_level_panel.visible and b_ui.hud_level_label.text == "НА ВРЕМЯ · ТОНКИЙ ЛЁД", "HUD показывает тип и название бонусного уровня")
	var rem_before := bonus_lvl.get_remaining_time()
	for frame in 3:
		await process_frame
	_check(bonus_lvl.get_remaining_time() < rem_before, "обратный таймер уменьшается")
	bonus_lvl._lose_life()
	_check(bonus_lvl.get_remaining_time() < rem_before, "потеря жизни не сбрасывает обратный таймер")
	bonus_lvl.elapsed_time = bonus_lvl.time_limit - 0.001
	for frame in 3:
		await process_frame
	_check(bonus_lvl.is_time_out and bonus_lvl.is_game_over, "истечение времени завершает уровень поражением")
	_check(not bonus_lvl.can_revive(), "при истечении времени revive запрещён")
	_check(b_ui.result_title.text == "ВРЕМЯ ВЫШЛО!", "экран поражения показывает ВРЕМЯ ВЫШЛО!")
	_check(b_ui.hud_timer_label.text == "00:00.00", "при таймауте HUD таймер показывает 00:00.00")
	paused = false
	game_run._start_bonus_level("1a")
	await process_frame
	var win_lvl: Level = game_run.current_level
	var win_ui: GameUI = win_lvl.get_node("GameUI")
	win_lvl.elapsed_time = 21.5
	win_lvl.is_level_completed = true
	win_lvl.level_completed.emit(0, 0)
	await process_frame
	_check(win_ui._seal_card.visible, "при победе на бонусном уровне показана карточка печати")
	_check(win_ui.time_label.text.contains("ОСТАТОК"), "при победе с таймером показан остаток времени")
	_check(not win_ui.next_button.visible, "на бонусном уровне кнопка Следующий скрыта")
	win_ui.select_button.pressed.emit()
	await process_frame
	_check(game_run.level_select.selected_bonus_id == "1a", "возврат на карту фокусирует пройденный бонусный уровень")
	paused = false
	game_run.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_GAME_SAVE))
