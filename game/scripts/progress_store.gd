class_name ProgressStore
extends RefCounted

const SAVE_PATH := "user://progress.json"


static func load_progress(path: String = SAVE_PATH) -> Dictionary:
	var file_data := {}
	if FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			push_error("ProgressStore: не удалось открыть файл прогресса")
		else:
			var data = JSON.parse_string(file.get_as_text())
			file.close()
			if typeof(data) != TYPE_DICTIONARY:
				push_error("ProgressStore: файл прогресса повреждён")
			else:
				file_data = normalize_progress(data as Dictionary)

	if OS.has_feature("web") and path == SAVE_PATH:
		var bridge := _get_platform_bridge()
		if bridge != null:
			var raw := str(bridge.load_local_progress_json())
			if not raw.is_empty():
				var web_parsed = JSON.parse_string(raw)
				if typeof(web_parsed) == TYPE_DICTIONARY:
					return merge_progress(file_data, web_parsed as Dictionary)

	return file_data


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


static func save_progress(progress: Dictionary, path: String = SAVE_PATH, sync_cloud: bool = true) -> bool:
	var web_ok := false
	if OS.has_feature("web") and path == SAVE_PATH:
		var bridge := _get_platform_bridge()
		if bridge != null:
			web_ok = bool(bridge.save_local_progress_json(JSON.stringify(progress)))
			if sync_cloud:
				bridge.save_cloud_progress(progress)

	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		if not web_ok:
			push_error("ProgressStore: не удалось сохранить прогресс")
		return web_ok

	file.store_string(JSON.stringify(progress, "\t"))
	var succeeded := file.get_error() == OK
	file.close()
	return succeeded or web_ok


static func merge_progress(primary: Dictionary, secondary: Dictionary) -> Dictionary:
	if primary.is_empty() and secondary.is_empty():
		return {}
	if primary.is_empty():
		return normalize_progress(secondary)
	if secondary.is_empty():
		return normalize_progress(primary)

	var a := normalize_progress(primary)
	var b := normalize_progress(secondary)
	var merged := {
		"version": maxi(int(a.get("version", 1)), int(b.get("version", 1))),
		"unlocked_levels": [],
		"scores": {},
	}

	var unlocked: Array = merged.unlocked_levels
	for src in [a.get("unlocked_levels", []), b.get("unlocked_levels", [])]:
		for value in src:
			var number := int(value)
			if number > 0 and not unlocked.has(number):
				unlocked.append(number)
	unlocked.sort()

	var scores: Dictionary = merged.scores
	var keys := {}
	for k in (a.get("scores", {}) as Dictionary).keys():
		keys[str(k)] = true
	for k in (b.get("scores", {}) as Dictionary).keys():
		keys[str(k)] = true

	for key in keys.keys():
		var sa: Dictionary = (a.scores as Dictionary).get(key, {})
		var sb: Dictionary = (b.scores as Dictionary).get(key, {})
		if sa.is_empty():
			scores[key] = sb.duplicate(true)
			continue
		if sb.is_empty():
			scores[key] = sa.duplicate(true)
			continue

		var max_score := maxi(int(sa.get("max_score", 0)), int(sb.get("max_score", 0)))
		var best_score := maxi(int(sa.get("score", 0)), int(sb.get("score", 0)))
		if max_score >= 0:
			best_score = mini(best_score, max_score)
		var entry := {
			"score": best_score,
			"max_score": max_score,
		}
		var best_time := -1.0
		for candidate in [sa, sb]:
			if candidate.has("best_time"):
				var t := float(candidate.best_time)
				if t >= 0.0 and (best_time < 0.0 or t < best_time):
					best_time = t
		if best_time >= 0.0:
			entry["best_time"] = best_time
		scores[key] = entry

	return merged


static func normalize_progress(data: Dictionary) -> Dictionary:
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


static func _get_platform_bridge() -> Node:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return null
	return loop.root.get_node_or_null("PlatformBridge")
