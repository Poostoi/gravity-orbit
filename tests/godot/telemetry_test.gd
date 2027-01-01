extends SceneTree

const LEVEL_SCENE := preload("res://scenes/level.tscn")

var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var telemetry := root.get_node_or_null("Telemetry")
	_check(telemetry != null, "Telemetry должен быть зарегистрирован как autoload")
	if telemetry == null:
		quit(1)
		return

	var tmp_log := "/tmp/gravity-telemetry-test-%d.jsonl" % Time.get_ticks_msec()
	telemetry.reset_for_test(tmp_log)
	telemetry.idle_stuck_threshold_sec = 0.25
	telemetry.repeat_stuck_threshold = 2

	_check(not str(telemetry.player_id).is_empty(), "player_id должен быть сгенерирован")
	_check(not str(telemetry.session_id).is_empty(), "session_id должен быть сгенерирован")

	telemetry.track_session_start(2, 2)
	await _test_level_flow(telemetry)
	_test_economy_events(telemetry)

	telemetry.track_session_end("test_done")

	var events := _read_jsonl(tmp_log)
	_check(events.size() >= 10, "в JSONL должно быть записано не менее 10 событий")
	var names := []
	for e in events:
		names.append(str(e.get("event", "")))
		_check(int(e.get("schema_version", 0)) == 1, "каждое событие имеет schema_version=1")
		_check(not str(e.get("player_id", "")).is_empty(), "каждое событие имеет player_id")
		_check(not str(e.get("session_id", "")).is_empty(), "каждое событие имеет session_id")

	for required in [
		"session_start",
		"level_start",
		"charge_cancel",
		"jump_takeoff",
		"planet_landed",
		"stuck_signal",
		"life_lost",
		"pause_opened",
		"pause_resumed",
		"level_fail",
		"revive_used",
		"level_complete",
		"currency_earned",
		"currency_spent",
		"purchase",
		"session_end",
	]:
		_check(names.has(required), "должно быть зафиксировано событие " + required)

	if FileAccess.file_exists(tmp_log):
		DirAccess.remove_absolute(tmp_log)

	if failures == 0:
		print("Telemetry tests: OK (%d checks)" % checks)
	else:
		printerr("Telemetry tests: %d failure(s)" % failures)
	quit(failures)


func _test_level_flow(telemetry: Node) -> void:
	var level := LEVEL_SCENE.instantiate() as Level
	root.add_child(level)
	await physics_frame
	await physics_frame

	telemetry.begin_level_run({
		"level_number": level.level_number,
		"is_bonus": false,
		"start_planet": String(level.start_planet.name),
		"max_score": level.lantern_planets.size(),
		"initial_lives": level.initial_lives,
	}, "initial")

	# Ждём срабатывания wait_idle
	await create_timer(0.32).timeout

	# Слабые отмены заряда -> weak_charge_loop
	level.hero.charge_cancelled.emit(0.05)
	level.hero.charge_cancelled.emit(0.06)

	# Отрыв и посадка на ту же планету -> same_planet_loop
	level.hero.departing_planet = level.start_planet
	level.hero.last_takeoff_charge_ratio = 0.55
	level.hero.jump_speed = 480.0
	level.hero.takeoff.emit()
	level.hero.landed.emit(level.start_planet)
	level.hero.takeoff.emit()
	level.hero.landed.emit(level.start_planet)

	# Пауза и возобновление
	var ui: GameUI = level.get_node("GameUI")
	ui._set_pause(true)
	ui._set_pause(false)

	# Потеря жизней и revive
	level.lives = 1
	level._pending_life_loss_reason = "void_flight"
	level._lose_life()
	await process_frame
	_check(level.is_game_over, "уровень должен перейти в game_over")
	_check(level.revive(), "revive должен сработать")

	# Победа
	level.hero.landed.emit(level.finish_planet)
	await process_frame
	_check(level.is_level_completed, "посадка на финишную планету завершает уровень")
	telemetry.track_level_complete(level.elapsed_time, level.score, level.lantern_planets.size(), level.lives, true, true)
	var complete_evt: Dictionary = telemetry.recent_events[telemetry.recent_events.size() - 1]
	_check(complete_evt.event == "level_complete", "последнее событие — level_complete")
	_check(float(complete_evt.payload.active_play_sec) >= 0.0, "active_play_sec неотрицателен")

	# Режим enabled = false не должен писать новые события
	var prev_count: int = telemetry.recent_events.size()
	telemetry.enabled = false
	telemetry.record("ignored_event", {})
	_check(telemetry.recent_events.size() == prev_count, "при enabled=false события не записываются")
	telemetry.enabled = true

	paused = false
	level.queue_free()
	await process_frame


func _test_economy_events(telemetry: Node) -> void:
	telemetry.track_currency_earned("stardust", 50.0, "level_complete", 50.0, {"level_key": "L01"})
	telemetry.track_currency_spent("stardust", 30.0, "shop", "skin_astro_gold", 20.0)
	telemetry.track_purchase("completed", "starter_pack", 1.99, "USD")


func _read_jsonl(path: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not FileAccess.file_exists(path):
		return result
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return result
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty():
			continue
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary:
			result.append(parsed)
	f.close()
	return result


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		return
	failures += 1
	printerr("FAIL: " + message)
