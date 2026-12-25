extends SceneTree

const ROUTE := preload("res://scenes/level_select.tscn")
const GAME := preload("res://scenes/game.tscn")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var output := OS.get_environment("GRAVITY_ROUTE_CAPTURE")
	var route := ROUTE.instantiate() as LevelSelect
	root.add_child(route)
	var levels := LevelCatalog.discover()
	route.show_progress(levels, {
		"unlocked_levels": [1, 2, 3],
		"scores": {"1": {"score": 2, "max_score": 3, "best_time": 83.0},
			"2": {"score": 0, "max_score": 0, "best_time": 54.0}}
	}, 3)
	for frame in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.save_png(output.path_join("route.png")) != OK:
		quit(1)
		return
	route.queue_free()
	await process_frame
	var game = GAME.instantiate()
	game.progress_path = "user://route-visual-test.json"
	root.add_child(game)
	await process_frame
	var level: Level = game.current_level
	level.elapsed_time = 83.0
	level.is_level_completed = true
	level.level_completed.emit(2, 3)
	for frame in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	image = root.get_texture().get_image()
	var ok := image != null and image.save_png(output.path_join("victory.png")) == OK
	level.game_over.emit()
	for frame in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	image = root.get_texture().get_image()
	ok = ok and image != null and image.save_png(output.path_join("defeat.png")) == OK
	paused = false
	game.queue_free()
	await process_frame
	print("Route capture: ", "OK" if ok else "FAIL")
	quit(0 if ok else 1)
