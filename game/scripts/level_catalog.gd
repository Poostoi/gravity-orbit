class_name LevelCatalog
extends RefCounted

const SCENES_ROOT := "res://scenes/levels"


static func discover(root_path: String = SCENES_ROOT) -> Dictionary:
	var levels := {}
	_scan_directory(root_path, levels)
	return levels


static func discover_bonus(root_path: String = SCENES_ROOT) -> Dictionary:
	var bonus_levels := {}
	_scan_bonus_directory(root_path, bonus_levels)
	return bonus_levels


static func sorted_numbers(levels: Dictionary) -> Array[int]:
	var numbers: Array[int] = []
	for number in levels:
		numbers.append(int(number))
	numbers.sort()
	return numbers


static func sorted_bonus_ids(bonus_levels: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	for id in bonus_levels:
		ids.append(str(id))
	ids.sort_custom(func(a: String, b: String) -> bool:
		var ma: Dictionary = bonus_levels[a]
		var mb: Dictionary = bonus_levels[b]
		var sa := int(ma.get("sector", 0))
		var sb := int(mb.get("sector", 0))
		if sa != sb:
			return sa < sb
		var ta := 0 if str(ma.get("type", "")) == "speed" else 1
		var tb := 0 if str(mb.get("type", "")) == "speed" else 1
		if ta != tb:
			return ta < tb
		return a < b
	)
	return ids


static func _scan_directory(path: String, levels: Dictionary) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		push_error("LevelCatalog: не удалось открыть %s" % path)
		return

	for file_name in directory.get_files():
		var scene_name := file_name.trim_suffix(".remap")
		if scene_name.get_extension() != "tscn":
			continue
		_register_scene(path.path_join(scene_name), levels)

	for directory_name in directory.get_directories():
		_scan_directory(path.path_join(directory_name), levels)


static func _register_scene(path: String, levels: Dictionary) -> void:
	var scene := ResourceLoader.load(path, "PackedScene") as PackedScene
	if scene == null:
		return

	var instance := scene.instantiate()
	var level := instance as Level
	if level == null:
		instance.free()
		return

	var number := level.level_number
	instance.free()
	if number <= 0:
		return
	if levels.has(number):
		push_error("LevelCatalog: номер %d повторяется в %s" % [number, path])
		return
	levels[number] = scene


static func _scan_bonus_directory(path: String, bonus_levels: Dictionary) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return

	for file_name in directory.get_files():
		var scene_name := file_name.trim_suffix(".remap")
		if scene_name.get_extension() != "tscn":
			continue
		_register_bonus_scene(path.path_join(scene_name), bonus_levels)

	for directory_name in directory.get_directories():
		_scan_bonus_directory(path.path_join(directory_name), bonus_levels)


static func _register_bonus_scene(path: String, bonus_levels: Dictionary) -> void:
	var scene := ResourceLoader.load(path, "PackedScene") as PackedScene
	if scene == null:
		return

	var instance := scene.instantiate()
	var level := instance as Level
	if level == null:
		instance.free()
		return

	var id := level.level_id
	if id.is_empty():
		instance.free()
		return
	var meta := {
		"id": id,
		"scene": scene,
		"sector": level.challenge_sector,
		"type": level.challenge_type,
		"unlock_lanterns": level.unlock_lanterns,
		"code": level.display_code,
		"title": level.display_title,
		"time_limit": level.time_limit,
		"seal_id": level.seal_id,
	}
	instance.free()
	if bonus_levels.has(id):
		push_error("LevelCatalog: bonus level_id '%s' повторяется в %s" % [id, path])
		return
	bonus_levels[id] = meta
