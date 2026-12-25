extends SceneTree

const LEVEL_SCENES := [
	preload("res://scenes/levels/level_01.tscn"),
	preload("res://scenes/levels/level_02.tscn"),
	preload("res://scenes/levels/level_03.tscn"),
	preload("res://scenes/levels/level_04.tscn"),
	preload("res://scenes/levels/level_05.tscn"),
]

const OUTPUT_DIR := "/tmp/gravity-orbit-level-previews"


func _initialize() -> void:
	_render.call_deferred()


func _render() -> void:
	DirAccess.make_dir_recursive_absolute(OUTPUT_DIR)
	for index in LEVEL_SCENES.size():
		var level := LEVEL_SCENES[index].instantiate() as Level
		root.add_child(level)
		await process_frame
		await physics_frame
		await process_frame
		root.get_viewport().get_texture().get_image().save_png(
			"%s/level_%02d_initial.png" % [OUTPUT_DIR, index + 1]
		)

		var bounds := level._calculate_world_bounds()
		var viewport_size := root.get_viewport().get_visible_rect().size
		var zoom := minf(viewport_size.x / bounds.size.x, viewport_size.y / bounds.size.y) * 0.92
		level.game_camera.set_physics_process(false)
		level.game_camera.global_position = bounds.get_center()
		level.game_camera.zoom = Vector2.ONE * zoom
		await process_frame
		await process_frame

		var image := root.get_viewport().get_texture().get_image()
		image.save_png("%s/level_%02d.png" % [OUTPUT_DIR, index + 1])
		level.queue_free()
		await process_frame

	quit()
