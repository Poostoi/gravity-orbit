extends SceneTree

const LEVEL := preload("res://scenes/levels/level_01.tscn")

var checks := 0
var failures := 0
var takeoffs := 0
var frame_number := 0
var tick := 0
var output_dir := ""
var last_image: Image


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	output_dir = OS.get_environment("GRAVITY_CAPTURE_DIR")
	if not output_dir.is_absolute_path() or DirAccess.make_dir_recursive_absolute(output_dir) != OK:
		printerr("Capture requires an absolute writable GRAVITY_CAPTURE_DIR")
		quit(1)
		return

	var level := LEVEL.instantiate() as Level
	root.add_child(level)
	await _advance(20)
	var hero := level.hero
	hero.takeoff.connect(func() -> void: takeoffs += 1)
	_check(hero.hero_state == Hero.HeroState.GROUNDED, "hero starts grounded")

	_send_jump(true)
	await _advance(45)
	_check(hero.hero_state == Hero.HeroState.CHARGING and hero.charge_time > 0, "jump input charges")
	_send_jump(false)
	await _advance(30)
	_check(takeoffs == 1, "release produces one takeoff")
	await _advance(45)
	_check(frame_number >= 30, "rendered frames captured")
	if last_image == null or last_image.save_png(output_dir.path_join("gameplay.png")) != OK:
		failures += 1
		printerr("Capture failed: cannot save screenshot")

	Input.action_release("jump")
	print("Agent capture: %s (%d checks, %d frames)" % ["OK" if failures == 0 else "FAIL", checks, frame_number])
	level.queue_free()
	await process_frame
	quit(1 if failures else 0)


func _send_jump(pressed: bool) -> void:
	if pressed:
		Input.action_press("jump")
	else:
		Input.action_release("jump")
	var event := InputEventAction.new()
	event.action = &"jump"
	event.pressed = pressed
	Input.parse_input_event(event)


func _advance(frames: int) -> void:
	for _i in frames:
		await physics_frame
		await process_frame
		tick += 1
		if tick % 2 != 0:
			continue
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image == null or image.is_empty():
			failures += 1
			printerr("Capture failed: no rendered image")
			continue
		var path := output_dir.path_join("frame_%05d.png" % frame_number)
		if image.save_png(path) != OK:
			failures += 1
			printerr("Capture failed: cannot save PNG")
			continue
		last_image = image
		frame_number += 1


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: " + message)
