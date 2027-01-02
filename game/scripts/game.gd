extends Node

const LevelCatalogScript := preload("res://scripts/level_catalog.gd")
const ProgressStoreScript := preload("res://scripts/progress_store.gd")

@export var progress_path := ProgressStoreScript.SAVE_PATH
@onready var level_select = $LevelSelect

var levels: Dictionary
var bonus_levels: Dictionary = {}
var progress: Dictionary
var current_level: Level


func _ready() -> void:
	level_select.level_selected.connect(_start_level)
	level_select.bonus_level_selected.connect(_start_bonus_level)
	level_select.bonus_unlock_requested.connect(_unlock_bonus_level)
	var bridge := _platform()
	if bridge != null:
		bridge.cloud_progress_loaded.connect(_on_cloud_progress_loaded)

	levels = LevelCatalogScript.discover()
	bonus_levels = LevelCatalogScript.discover_bonus()
	if not levels.has(1):
		level_select.show_error("Не найдена сцена уровня №1")
		if bridge != null:
			bridge.game_ready()
		return

	progress = ProgressStoreScript.load_progress(progress_path)
	var t := _telemetry()
	if progress.is_empty():
		progress = ProgressStoreScript.create_progress(1)
		ProgressStoreScript.save_progress(progress, progress_path)
		if t != null:
			t.track_session_start(1, 1)
		_start_level(1, "initial")
	else:
		_reconcile_progress()
		var latest := _get_latest_unlocked_level()
		if t != null:
			t.track_session_start(latest, (progress.get("unlocked_levels", []) as Array).size())
		_start_level(latest, "initial")

	if bridge != null:
		bridge.game_ready()
		bridge.request_cloud_progress()


func _start_level(level_number: int, start_reason: String = "select") -> void:
	if not levels.has(level_number):
		return
	if not (progress.get("unlocked_levels", []) as Array).has(level_number):
		return

	var t := _telemetry()
	if current_level != null:
		if t != null and not current_level.is_level_completed:
			var exit_reason := "restart" if start_reason == "restart" else "switch"
			t.track_level_exit(exit_reason, current_level.elapsed_time, current_level.score, current_level.lantern_planets.size())
		current_level.stop_music()
		current_level.queue_free()
	get_tree().paused = false

	current_level = (levels[level_number] as PackedScene).instantiate() as Level
	current_level.has_next_level = _get_next_level(level_number) != 0
	current_level.process_mode = Node.PROCESS_MODE_PAUSABLE
	current_level.level_completed.connect(_on_level_completed.bind(level_number))
	current_level.restart_requested.connect(_on_restart_requested.bind(level_number))
	current_level.next_requested.connect(_on_next_requested.bind(level_number))
	current_level.selection_requested.connect(_show_level_select)
	level_select.hide()
	add_child(current_level)
	if t != null:
		t.begin_level_run(_build_level_telemetry_info(current_level, level_number, false), start_reason)
	var bridge := _platform()
	if bridge != null:
		bridge.gameplay_start()


func _on_level_completed(score: int, max_score: int, level_number: int) -> void:
	var bridge := _platform()
	if bridge != null:
		bridge.gameplay_stop()
	if current_level != null:
		current_level.stop_music()
	var prev_entry := (progress.get("scores", {}) as Dictionary).get(str(level_number), {}) as Dictionary
	var prev_score := int(prev_entry.get("score", -1))
	var prev_best_time := float(prev_entry.get("best_time", -1.0))
	var elapsed := current_level.elapsed_time if current_level != null else -1.0
	var next_level := _get_next_level(level_number)
	progress = ProgressStoreScript.record_result(
		progress, level_number, score, max_score, next_level, elapsed
	)
	var new_entry := (progress.get("scores", {}) as Dictionary).get(str(level_number), {}) as Dictionary
	if current_level != null:
		current_level.best_score = int(new_entry.get("score", score))
		current_level.best_time = float(new_entry.get("best_time", -1))
	var t := _telemetry()
	if t != null and current_level != null:
		var is_new_best_time := elapsed >= 0.0 and (prev_best_time < 0.0 or elapsed < prev_best_time)
		var is_new_best_score := prev_score < 0 or int(new_entry.get("score", score)) > prev_score
		t.track_level_complete(elapsed, score, max_score, current_level.lives, is_new_best_time, is_new_best_score)
	ProgressStoreScript.save_progress(progress, progress_path)


func _on_restart_requested(level_number: int) -> void:
	_start_level(level_number, "restart")


func _on_next_requested(level_number: int) -> void:
	var next_level := _get_next_level(level_number)
	if next_level != 0:
		_start_level(next_level, "next")


func _start_bonus_level(level_id: String, start_reason: String = "select") -> void:
	if not bonus_levels.has(level_id):
		return
	var meta: Dictionary = bonus_levels[level_id]
	if not ProgressStoreScript.is_bonus_unlocked(progress, meta):
		return

	var t := _telemetry()
	if current_level != null:
		if t != null and not current_level.is_level_completed:
			var exit_reason := "restart" if start_reason == "restart" else "switch"
			t.track_level_exit(exit_reason, current_level.elapsed_time, current_level.score, current_level.lantern_planets.size())
		current_level.stop_music()
		current_level.queue_free()
	get_tree().paused = false

	current_level = (meta.scene as PackedScene).instantiate() as Level
	current_level.has_next_level = false
	current_level.process_mode = Node.PROCESS_MODE_PAUSABLE
	current_level.level_completed.connect(_on_bonus_level_completed.bind(level_id))
	current_level.restart_requested.connect(_start_bonus_level.bind(level_id, "restart"))
	current_level.selection_requested.connect(_show_level_select)
	level_select.hide()
	add_child(current_level)
	if t != null:
		t.begin_level_run(_build_level_telemetry_info(current_level, 0, true, level_id), start_reason)
	var bridge := _platform()
	if bridge != null:
		bridge.gameplay_start()


func _unlock_bonus_level(level_id: String) -> void:
	if not bonus_levels.has(level_id):
		return
	var meta: Dictionary = bonus_levels[level_id]
	if not ProgressStoreScript.can_unlock_bonus(progress, meta):
		return
	progress = ProgressStoreScript.unlock_bonus_level(progress, meta)
	ProgressStoreScript.save_progress(progress, progress_path)
	level_select.on_bonus_unlocked(level_id, progress)


func _on_bonus_level_completed(_score: int, _max_score: int, level_id: String) -> void:
	var bridge := _platform()
	if bridge != null:
		bridge.gameplay_stop()
	if current_level != null:
		current_level.stop_music()
	var meta: Dictionary = bonus_levels.get(level_id, {})
	var prev_entry := (progress.get("bonus_scores", {}) as Dictionary).get(level_id, {}) as Dictionary
	var prev_best_time := float(prev_entry.get("best_time", -1.0))
	var elapsed := current_level.elapsed_time if current_level != null else -1.0
	progress = ProgressStoreScript.record_bonus_result(
		progress,
		level_id,
		str(meta.get("seal_id", "")),
		str(meta.get("type", "")),
		int(meta.get("sector", 1)),
		elapsed,
		float(meta.get("time_limit", 0.0))
	)
	if current_level != null:
		var bonus_scores := progress.get("bonus_scores", {}) as Dictionary
		var entry := bonus_scores.get(level_id, {}) as Dictionary
		current_level.best_time = float(entry.get("best_time", -1.0))
		var t := _telemetry()
		if t != null:
			var is_new_best_time := elapsed >= 0.0 and (prev_best_time < 0.0 or elapsed < prev_best_time)
			t.track_level_complete(elapsed, _score, _max_score, current_level.lives, is_new_best_time, false)
	ProgressStoreScript.save_progress(progress, progress_path)


func _show_level_select() -> void:
	var focus_level := 0
	var focus_bonus_id := ""
	var from_key := ""
	var was_completed := false
	if current_level != null:
		was_completed = current_level.is_level_completed
		from_key = current_level.level_id if current_level.is_bonus_level() else ("L%02d" % current_level.level_number)
	if current_level != null and current_level.is_bonus_level():
		focus_bonus_id = current_level.level_id
	else:
		focus_level = current_level.level_number if current_level != null else 0
		if current_level != null and current_level.is_level_completed:
			var next_level := _get_next_level(focus_level)
			if next_level != 0:
				focus_level = next_level
	var t := _telemetry()
	if current_level != null:
		if t != null and not current_level.is_level_completed:
			t.track_level_exit("level_select", current_level.elapsed_time, current_level.score, current_level.lantern_planets.size())
		current_level.stop_music()
		current_level.queue_free()
		current_level = null
	if t != null:
		t.track_level_select_opened(from_key, was_completed)
	get_tree().paused = false
	var bridge := _platform()
	if bridge != null:
		bridge.gameplay_stop()
	level_select.show_progress(levels, progress, focus_level, bonus_levels, focus_bonus_id)


func _build_level_telemetry_info(lvl: Level, level_number: int, is_bonus: bool, bonus_id: String = "") -> Dictionary:
	return {
		"level_number": level_number,
		"level_id": bonus_id if is_bonus else "",
		"is_bonus": is_bonus,
		"challenge_type": lvl.challenge_type if lvl != null else "",
		"start_planet": String(lvl.start_planet.name) if lvl != null and lvl.start_planet != null else "",
		"max_score": lvl.lantern_planets.size() if lvl != null else 0,
		"initial_lives": lvl.initial_lives if lvl != null else 3,
	}


func _telemetry() -> Node:
	return get_node_or_null("/root/Telemetry")


func _platform() -> Node:
	return get_node_or_null("/root/PlatformBridge")


func _on_cloud_progress_loaded(cloud_data: Dictionary) -> void:
	if cloud_data.is_empty():
		return
	var merged := ProgressStoreScript.merge_progress(progress, cloud_data)
	if merged == progress:
		return
	progress = merged
	_reconcile_progress()
	ProgressStoreScript.save_progress(progress, progress_path, false)
	if level_select.visible:
		level_select.show_progress(levels, progress, _get_latest_unlocked_level(), bonus_levels)


func _get_next_level(level_number: int) -> int:
	var numbers := LevelCatalogScript.sorted_numbers(levels)
	var index := numbers.find(level_number)
	if index < 0 or index + 1 >= numbers.size():
		return 0
	return numbers[index + 1]


func _get_latest_unlocked_level() -> int:
	var latest := 0
	for level_number in progress.get("unlocked_levels", []) as Array:
		if levels.has(level_number):
			latest = maxi(latest, level_number)
	return latest


func _reconcile_progress() -> void:
	var numbers := LevelCatalogScript.sorted_numbers(levels)
	var unlocked := progress.get("unlocked_levels", []) as Array
	var scores := progress.get("scores", {}) as Dictionary
	var changed := false

	if not unlocked.has(1):
		unlocked.append(1)
		changed = true

	for index in range(numbers.size() - 1):
		if scores.has(str(numbers[index])) and not unlocked.has(numbers[index + 1]):
			unlocked.append(numbers[index + 1])
			changed = true

	if changed:
		unlocked.sort()
		progress["unlocked_levels"] = unlocked
		ProgressStoreScript.save_progress(progress, progress_path)
