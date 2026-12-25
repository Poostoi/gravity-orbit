extends Node

const LevelCatalogScript := preload("res://scripts/level_catalog.gd")
const ProgressStoreScript := preload("res://scripts/progress_store.gd")

@export var progress_path := ProgressStoreScript.SAVE_PATH
@onready var level_select = $LevelSelect

var levels: Dictionary
var progress: Dictionary
var current_level: Level


func _ready() -> void:
	level_select.level_selected.connect(_start_level)
	var bridge := _platform()
	if bridge != null:
		bridge.cloud_progress_loaded.connect(_on_cloud_progress_loaded)

	levels = LevelCatalogScript.discover()
	if not levels.has(1):
		level_select.show_error("Не найдена сцена уровня №1")
		if bridge != null:
			bridge.game_ready()
		return

	progress = ProgressStoreScript.load_progress(progress_path)
	if progress.is_empty():
		progress = ProgressStoreScript.create_progress(1)
		ProgressStoreScript.save_progress(progress, progress_path)
		_start_level(1)
	else:
		_reconcile_progress()
		_start_level(_get_latest_unlocked_level())

	if bridge != null:
		bridge.game_ready()
		bridge.request_cloud_progress()


func _start_level(level_number: int) -> void:
	if not levels.has(level_number):
		return
	if not (progress.get("unlocked_levels", []) as Array).has(level_number):
		return

	if current_level != null:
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
	var bridge := _platform()
	if bridge != null:
		bridge.gameplay_start()


func _on_level_completed(score: int, max_score: int, level_number: int) -> void:
	var bridge := _platform()
	if bridge != null:
		bridge.gameplay_stop()
	if current_level != null:
		current_level.stop_music()
	var next_level := _get_next_level(level_number)
	progress = ProgressStoreScript.record_result(
		progress, level_number, score, max_score, next_level,
		current_level.elapsed_time if current_level != null else -1.0
	)
	if current_level != null:
		current_level.best_score = int(progress.scores[str(level_number)].score)
		current_level.best_time = float(progress.scores[str(level_number)].get("best_time", -1))
	ProgressStoreScript.save_progress(progress, progress_path)


func _on_restart_requested(level_number: int) -> void:
	_start_level(level_number)


func _on_next_requested(level_number: int) -> void:
	var next_level := _get_next_level(level_number)
	if next_level != 0:
		_start_level(next_level)


func _show_level_select() -> void:
	var focus_level := current_level.level_number if current_level != null else 0
	if current_level != null and current_level.is_level_completed:
		var next_level := _get_next_level(focus_level)
		if next_level != 0:
			focus_level = next_level
	if current_level != null:
		current_level.stop_music()
		current_level.queue_free()
		current_level = null
	get_tree().paused = false
	var bridge := _platform()
	if bridge != null:
		bridge.gameplay_stop()
	level_select.show_progress(levels, progress, focus_level)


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
		level_select.show_progress(levels, progress, _get_latest_unlocked_level())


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
