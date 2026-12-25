extends SceneTree

const ProgressStoreScript := preload("res://scripts/progress_store.gd")
const LEVEL_SCENE := preload("res://scenes/level.tscn")

var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_progress_merge()
	await _test_level_revive_and_ui()

	if failures == 0:
		print("Platform pilot tests: OK (%d checks)" % checks)
	else:
		printerr("Platform pilot tests: %d failure(s)" % failures)
	quit(failures)


func _test_progress_merge() -> void:
	var local_data := {
		"version": 1,
		"unlocked_levels": [1, 2],
		"scores": {
			"1": {"score": 2, "max_score": 3, "best_time": 18.5},
		},
	}
	var cloud_data := {
		"version": 1,
		"unlocked_levels": [1, 3],
		"scores": {
			"1": {"score": 3, "max_score": 3, "best_time": 21.0},
			"2": {"score": 1, "max_score": 4, "best_time": 30.0},
		},
	}
	var merged := ProgressStoreScript.merge_progress(local_data, cloud_data)
	_check(merged.unlocked_levels == [1, 2, 3], "мерж должен объединять открытые уровни")
	_check(merged.scores["1"].score == 3, "мерж должен сохранять лучший счёт")
	_check(is_equal_approx(float(merged.scores["1"].best_time), 18.5), "мерж должен сохранять лучшее время")
	_check(merged.scores["2"].score == 1, "мерж должен переносить результаты с других устройств")
	_check(ProgressStoreScript.merge_progress({}, cloud_data).unlocked_levels == [1, 3], "мерж с пустым словарём должен возвращать непустой")


func _test_level_revive_and_ui() -> void:
	var bridge := root.get_node_or_null("PlatformBridge")
	_check(bridge != null, "PlatformBridge должен быть зарегистрирован как autoload")
	if bridge == null:
		return

	bridge.mock_rewarded_in_dev = false

	var level := LEVEL_SCENE.instantiate() as Level
	root.add_child(level)
	await physics_frame
	await physics_frame

	var ui: GameUI = level.get_node("GameUI")
	level.score = 2
	if level.lantern_planets.size() > 0:
		level.lit_lanterns[level.lantern_planets[0]] = true

	# Поражение без доступной рекламы — кнопка ревайва скрыта
	level.lives = 1
	level._lose_life()
	await process_frame
	_check(level.is_game_over and paused, "поражение должно ставить игру на паузу")
	_check(not ui.revive_button.visible, "без рекламы кнопка второго шанса должна быть скрыта")

	# Сбрасываем в новый забег для проверки с mock_rewarded_in_dev
	paused = false
	level.queue_free()
	await process_frame

	bridge.mock_rewarded_in_dev = true
	level = LEVEL_SCENE.instantiate() as Level
	root.add_child(level)
	await physics_frame
	await physics_frame
	ui = level.get_node("GameUI")
	level.score = 2
	if level.lantern_planets.size() > 0:
		level.lit_lanterns[level.lantern_planets[0]] = true

	level.lives = 1
	level._lose_life()
	await process_frame
	_check(ui.revive_button.visible and ui.revive_button.has_focus(), "при доступной рекламе кнопка второго шанса видна и в фокусе")

	ui.revive_button.pressed.emit()
	await create_timer(0.25).timeout
	await process_frame

	_check(not level.is_game_over and not paused, "после просмотра рекламы игра продолжается")
	_check(level.lives == 1, "второй шанс восстанавливает ровно 1 жизнь")
	_check(level.score == 2, "второй шанс сохраняет набранные очки")
	_check(not ui.result_center.visible and not ui.pause_overlay.visible, "оверлей результата закрывается после оживления")
	_check(level.revive_used and not level.can_revive(), "второй шанс доступен только один раз за забег")
	_check(not level.revive(), "повторный вызов revive() должен быть отклонён")

	# Повторное поражение — кнопка второго шанса больше не показывается
	level._lose_life()
	await process_frame
	_check(level.is_game_over and not ui.revive_button.visible, "после использования второго шанса кнопка больше не показывается")

	paused = false
	bridge.mock_rewarded_in_dev = false
	level.queue_free()
	await process_frame


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		return
	failures += 1
	printerr("FAIL: " + message)
