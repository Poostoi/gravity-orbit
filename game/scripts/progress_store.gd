class_name ProgressStore
extends RefCounted

const SAVE_PATH := "user://progress.json"


static func load_progress(path: String = SAVE_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}

	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("ProgressStore: не удалось открыть файл прогресса")
		return {}

	var data = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(data) != TYPE_DICTIONARY:
		push_error("ProgressStore: файл прогресса повреждён")
		return {}

	return _normalize(data as Dictionary)


static func create_progress(first_level: int) -> Dictionary:
	return {
		"version": 1,
		"unlocked_levels": [first_level],
		"scores": {},
	}


static func record_result(
	progress: Dictionary,
	level_number: int,
	score: int,
	max_score: int,
	next_level: int,
	elapsed_time: float = -1.0
) -> Dictionary:
	var updated := progress.duplicate(true)
	var scores := updated.get("scores", {}) as Dictionary
	var key := str(level_number)
	var previous := scores.get(key, {}) as Dictionary
	var previous_score := int(previous.get("score", -1))
	var previous_max := int(previous.get("max_score", -1))
	var clamped_score := mini(score, max_score) if max_score >= 0 else score

	if previous.is_empty() or previous_max != max_score or previous_score > max_score or clamped_score > previous_score:
		scores[key] = {"score": clamped_score, "max_score": max_score}
	else:
		scores[key] = previous
	if previous.has("best_time"):
		scores[key]["best_time"] = previous.best_time
	if elapsed_time >= 0:
		var best := float(scores[key].get("best_time", -1))
		if best < 0 or elapsed_time < best:
			scores[key]["best_time"] = elapsed_time
	updated["scores"] = scores

	var unlocked := updated.get("unlocked_levels", []) as Array
	if next_level > 0 and not unlocked.has(next_level):
		unlocked.append(next_level)
		unlocked.sort()
	updated["unlocked_levels"] = unlocked
	return updated


static func save_progress(progress: Dictionary, path: String = SAVE_PATH) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("ProgressStore: не удалось сохранить прогресс")
		return false

	file.store_string(JSON.stringify(progress, "\t"))
	var succeeded := file.get_error() == OK
	file.close()
	return succeeded


static func _normalize(data: Dictionary) -> Dictionary:
	var normalized := {
		"version": int(data.get("version", 1)),
		"unlocked_levels": [],
		"scores": {},
	}

	var unlocked = data.get("unlocked_levels", [])
	if unlocked is Array:
		for value in unlocked:
			var number := int(value)
			if number > 0 and not normalized.unlocked_levels.has(number):
				normalized.unlocked_levels.append(number)
	normalized.unlocked_levels.sort()

	var scores = data.get("scores", {})
	if scores is Dictionary:
		for key in scores:
			var result = scores[key]
			if result is Dictionary:
				var loaded_score := int(result.get("score", 0))
				var loaded_max := int(result.get("max_score", 0))
				if loaded_max >= 0:
					loaded_score = mini(loaded_score, loaded_max)
				normalized.scores[str(key)] = {
					"score": loaded_score,
					"max_score": loaded_max,
				}
				if result.has("best_time") and float(result.best_time) >= 0:
					normalized.scores[str(key)]["best_time"] = float(result.best_time)

	return normalized
