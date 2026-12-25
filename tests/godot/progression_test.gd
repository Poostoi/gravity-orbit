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
	for number in range(1, 6):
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
	for frame in 3:
		await process_frame
	_check(first_level.elapsed_time > before_time, "таймер идёт во время игры")
	ui._set_pause(true)
	var paused_time := first_level.elapsed_time
	for frame in 3:
		await process_frame
	_check(first_level.elapsed_time == paused_time, "таймер не учитывает паузу")
	ui._set_pause(false)
	first_level.is_level_completed = true
	first_level.level_completed.emit(3, 5)
	await process_frame
	_check(first_run.current_level == first_level, "после финиша экран результата сохраняет уровень")
	_check(paused and ui.result_center.visible, "после финиша результат должен ставить игру на паузу")
	_check(ui.result_score.text.contains("Очки: 3 / 5") and not ui.result_score.text.contains("Лучший счёт"), "результат показывает текущие очки")
	_check(ui.result_score.text.contains("Лучшее время"), "результат показывает лучшее время")
	_check(ui.next_button.visible and ui.next_button.has_focus(), "следующий уровень должен получать фокус")
	_check(first_run.progress.unlocked_levels.has(2), "финиш первого уровня должен открывать второй")
	ui.next_button.pressed.emit()
	await process_frame
	_check(first_run.current_level.level_number == 2 and not paused, "следующий уровень должен запускаться")
	var second_level: Level = first_run.current_level
	var second_ui: GameUI = second_level.get_node("GameUI")
	second_ui._set_pause(true)
	_check(second_ui.pause_select_button.visible and second_ui.pause_select_button.has_focus(), "меню паузы показывает выбор уровня и передаёт ему фокус")
	var pause_restart := InputEventKey.new()
	pause_restart.keycode = KEY_SPACE
	pause_restart.physical_keycode = KEY_SPACE
	pause_restart.pressed = true
	root.push_input(pause_restart)
	_check(first_run.current_level != second_level and not paused, "Space перезапускает уровень из паузы даже при фокусе на кнопке карты")
	second_level = first_run.current_level
	second_ui = second_level.get_node("GameUI")
	second_ui._set_pause(true)
	_click_at(second_ui.pause_select_button.get_global_rect().get_center())
	await process_frame
	_check(first_run.current_level == null and first_run.level_select.visible and not paused, "выбор уровня из паузы открывает маршрут и снимает паузу")
	_check(first_run.level_select.buttons[1].has_focus(), "маршрут из паузы фокусирует текущий уровень")
	first_run._start_level(2)
	second_level = first_run.current_level
	second_ui = second_level.get_node("GameUI")
	second_level.is_game_over = true
	second_level.game_over.emit()
	_check(paused and second_ui.result_title.text == "Вы пролетели!", "поражение должно открывать экран")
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
	_check(route.selected == 1 and route.buttons[0].has_focus() and route.detail.text.contains("Лучшее время") and not route.detail.text.contains("Очки"), "наведение синхронизирует описание, подсветку и клавиатурный фокус")
	_move_to(Vector2.ZERO)
	await process_frame
	_check(route.selected == 1 and route.buttons[0].has_focus(), "уход мыши сохраняет фокус уровня, доступного клавиатуре")
	first_run._start_level(1)
	var replay: Level = first_run.current_level
	var replay_ui: GameUI = replay.get_node("GameUI")
	replay.is_level_completed = true
	replay.level_completed.emit(1, 5)
	_check(replay_ui.result_score.text.contains("Очки: 1 / 5") and not replay_ui.result_score.text.contains("Лучший счёт") and replay_ui.result_score.text.contains("Лучшее время"), "повтор показывает текущие очки и лучшее время")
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
	returning_run.progress.unlocked_levels.append(5)
	returning_run._start_level(5)
	var last_level: Level = returning_run.current_level
	var last_ui: GameUI = last_level.get_node("GameUI")
	last_level.is_level_completed = true
	last_level.level_completed.emit(0, 0)
	_check(not last_ui.next_button.visible and last_ui.select_button.has_focus(), "последний уровень фокусирует маршрут")
	_check(last_ui.result_title.text == "Победа", "последний уровень показывает победу")
	_check(not last_ui.result_score.text.contains("Очки") and last_ui.result_score.text.contains("Время"), "без фонарей показано время без нулевых очков")
	last_ui.retry_button.pressed.emit()
	_check(returning_run.current_level != last_level and not paused, "повтор последнего уровня запускает его заново")
	paused = false
	returning_run.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_GAME_SAVE))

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
