class_name LevelCatalog
extends RefCounted

const SCENES_ROOT := "res://scenes/levels"


static func discover(root_path: String = SCENES_ROOT) -> Dictionary:
	var levels := {}
	_scan_directory(root_path, levels)
	return levels


static func sorted_numbers(levels: Dictionary) -> Array[int]:
	var numbers: Array[int] = []
	for number in levels:
		numbers.append(int(number))
	numbers.sort()
	return numbers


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
