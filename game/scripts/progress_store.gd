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
		"bonus_scores": {},
		"unlocked_bonuses": {},
		"seals": {},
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
		"bonus_scores": {},
		"unlocked_bonuses": {},
		"seals": {},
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

	var bonus_scores: Dictionary = merged.bonus_scores
	var b_keys := {}
	for k in (a.get("bonus_scores", {}) as Dictionary).keys():
		b_keys[str(k)] = true
	for k in (b.get("bonus_scores", {}) as Dictionary).keys():
		b_keys[str(k)] = true
	for key in b_keys.keys():
		var ba: Dictionary = (a.bonus_scores as Dictionary).get(key, {})
		var bb: Dictionary = (b.bonus_scores as Dictionary).get(key, {})
		if ba.is_empty():
			bonus_scores[key] = bb.duplicate(true)
			continue
		if bb.is_empty():
			bonus_scores[key] = ba.duplicate(true)
			continue
		var entry := {"completed": bool(ba.get("completed", false)) or bool(bb.get("completed", false))}
		var best_t := -1.0
		for candidate in [ba, bb]:
			if candidate.has("best_time"):
				var t := float(candidate.best_time)
				if t >= 0.0 and (best_t < 0.0 or t < best_t):
					best_t = t
		if best_t >= 0.0:
			entry["best_time"] = best_t
		var best_rem := -1.0
		for candidate in [ba, bb]:
			if candidate.has("best_remaining"):
				var r := float(candidate.best_remaining)
				if r >= 0.0 and (best_rem < 0.0 or r > best_rem):
					best_rem = r
		if best_rem >= 0.0:
			entry["best_remaining"] = best_rem
		bonus_scores[key] = entry

	var unlocked_bonuses: Dictionary = merged.unlocked_bonuses
	for src_ub in [a.get("unlocked_bonuses", {}), b.get("unlocked_bonuses", {})]:
		for ub_key in (src_ub as Dictionary).keys():
			var key_str := str(ub_key)
			var cost := int((src_ub as Dictionary)[ub_key])
			if unlocked_bonuses.has(key_str):
				unlocked_bonuses[key_str] = maxi(int(unlocked_bonuses[key_str]), cost)
			else:
				unlocked_bonuses[key_str] = cost

	var seals: Dictionary = merged.seals
	for src_seals in [a.get("seals", {}), b.get("seals", {})]:
		for seal_key in (src_seals as Dictionary).keys():
			seals[str(seal_key)] = (src_seals[seal_key] as Dictionary).duplicate(true)

	return merged


static func normalize_progress(data: Dictionary) -> Dictionary:
	var normalized := {
		"version": int(data.get("version", 1)),
		"unlocked_levels": [],
		"scores": {},
		"bonus_scores": {},
		"unlocked_bonuses": {},
		"seals": {},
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

	var bonus_scores = data.get("bonus_scores", {})
	if bonus_scores is Dictionary:
		for key in bonus_scores:
			var entry = bonus_scores[key]
			if entry is Dictionary:
				var norm_entry := {"completed": bool(entry.get("completed", false))}
				if entry.has("best_time") and float(entry.best_time) >= 0.0:
					norm_entry["best_time"] = float(entry.best_time)
				if entry.has("best_remaining") and float(entry.best_remaining) >= 0.0:
					norm_entry["best_remaining"] = float(entry.best_remaining)
				normalized.bonus_scores[str(key)] = norm_entry

	var unlocked_bonuses = data.get("unlocked_bonuses", {})
	if unlocked_bonuses is Dictionary:
		for key in unlocked_bonuses:
			normalized.unlocked_bonuses[str(key)] = maxi(0, int(unlocked_bonuses[key]))

	for b_key in normalized.bonus_scores.keys():
		if not normalized.unlocked_bonuses.has(b_key):
			normalized.unlocked_bonuses[b_key] = 0

	var seals = data.get("seals", {})
	if seals is Dictionary:
		for key in seals:
			var seal = seals[key]
			if seal is Dictionary:
				normalized.seals[str(key)] = {
					"type": str(seal.get("type", "")),
					"sector": int(seal.get("sector", 0)),
					"level_id": str(seal.get("level_id", "")),
				}

	return normalized


static func get_sector_lanterns(progress: Dictionary, sector: int) -> int:
	if sector <= 0:
		return 0
	var scores := progress.get("scores", {}) as Dictionary
	var total := 0
	var start_num := (sector - 1) * 5 + 1
	for n in range(start_num, start_num + 5):
		var entry := scores.get(str(n), {}) as Dictionary
		total += int(entry.get("score", 0))
	return total


static func get_total_lanterns(progress: Dictionary) -> int:
	var scores := progress.get("scores", {}) as Dictionary
	var total := 0
	for key in scores:
		var entry = scores[key]
		if entry is Dictionary:
			total += maxi(0, int(entry.get("score", 0)))
	return total


static func get_spent_lanterns(progress: Dictionary) -> int:
	var unlocked_bonuses := progress.get("unlocked_bonuses", {}) as Dictionary
	var spent := 0
	for key in unlocked_bonuses:
		spent += maxi(0, int(unlocked_bonuses[key]))
	return spent


static func get_available_lanterns(progress: Dictionary) -> int:
	return maxi(0, get_total_lanterns(progress) - get_spent_lanterns(progress))


static func is_bonus_unlocked(progress: Dictionary, meta: Dictionary) -> bool:
	var required := int(meta.get("unlock_lanterns", 0))
	if required <= 0:
		return true
	var id := str(meta.get("id", ""))
	if id.is_empty():
		return false
	var unlocked_bonuses := progress.get("unlocked_bonuses", {}) as Dictionary
	if unlocked_bonuses.has(id):
		return true
	var bonus_scores := progress.get("bonus_scores", {}) as Dictionary
	return bonus_scores.has(id)


static func can_unlock_bonus(progress: Dictionary, meta: Dictionary) -> bool:
	if is_bonus_unlocked(progress, meta):
		return false
	var required := int(meta.get("unlock_lanterns", 0))
	return get_available_lanterns(progress) >= required


static func unlock_bonus_level(progress: Dictionary, meta: Dictionary) -> Dictionary:
	var updated := normalize_progress(progress)
	if not can_unlock_bonus(updated, meta):
		return updated
	var id := str(meta.get("id", ""))
	var cost := maxi(0, int(meta.get("unlock_lanterns", 0)))
	var unlocked_bonuses := updated.get("unlocked_bonuses", {}) as Dictionary
	unlocked_bonuses[id] = cost
	updated["unlocked_bonuses"] = unlocked_bonuses
	return updated


static func record_bonus_result(
	progress: Dictionary,
	level_id: String,
	seal_id: String,
	challenge_type: String,
	sector: int,
	elapsed_time: float,
	time_limit: float = 0.0
) -> Dictionary:
	var updated := normalize_progress(progress)
	var bonus_scores := updated.get("bonus_scores", {}) as Dictionary
	var previous := bonus_scores.get(level_id, {}) as Dictionary
	var entry := previous.duplicate(true)
	entry["completed"] = true
	if elapsed_time >= 0.0:
		var best := float(entry.get("best_time", -1.0))
		if best < 0.0 or elapsed_time < best:
			entry["best_time"] = elapsed_time
		if time_limit > 0.0:
			var rem := maxf(0.0, time_limit - elapsed_time)
			var best_rem := float(entry.get("best_remaining", -1.0))
			if best_rem < 0.0 or rem > best_rem:
				entry["best_remaining"] = rem
	bonus_scores[level_id] = entry
	updated["bonus_scores"] = bonus_scores

	if not seal_id.is_empty():
		var seals := updated.get("seals", {}) as Dictionary
		seals[seal_id] = {
			"type": challenge_type,
			"sector": sector,
			"level_id": level_id,
		}
		updated["seals"] = seals

	return updated


static func _get_platform_bridge() -> Node:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return null
	return loop.root.get_node_or_null("PlatformBridge")
