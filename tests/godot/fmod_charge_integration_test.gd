extends SceneTree

var level: Level
var checks := 0
var failed := false


func _initialize() -> void:
	call_deferred("run")


func _check_parameter(label: String, expected: float) -> void:
	await create_timer(0.2).timeout
	var user_value: float = level.fmod_music_event.get_parameter_user_value_by_name("charge_ratio")
	var final_value: float = level.fmod_music_event.get_parameter_by_name("charge_ratio")
	print("CHECK=", label, " EXPECTED=", expected, " USER=", user_value, " FINAL=", final_value)
	if not is_equal_approx(user_value, expected) or not is_equal_approx(final_value, expected):
		push_error("FMOD charge_ratio mismatch at %s" % label)
		failed = true
	else:
		checks += 1


func run() -> void:
	var packed: PackedScene = load("res://scenes/levels/level_01.tscn")
	level = packed.instantiate()
	root.add_child(level)
	await process_frame
	if not level.fmod_music_enabled or not level.fmod_charge_parameter_available:
		push_error("FMOD event or charge_ratio parameter unavailable")
		quit(1)
		return

	var hero := level.hero
	hero.process_mode = Node.PROCESS_MODE_DISABLED
	hero.current_surface_planet = null
	Input.action_press("jump")
	await create_timer(0.2).timeout
	hero.hero_state = Hero.HeroState.CHARGING
	hero.charge_time = 0.645
	hero._send_charge_progress()
	await _check_parameter("charging", 0.43)
	hero._release_jump()
	Input.action_release("jump")
	await _check_parameter("held-through-release", 0.43)
	hero.takeoff.emit()
	await _check_parameter("takeoff-reset", 0.0)
	hero._start_charge()
	hero.charge_time = 0.9
	hero._send_charge_progress()
	await _check_parameter("charging-before-cancel", 0.6)
	hero.cancel_charge()
	await _check_parameter("cancel-reset", 0.0)
	hero._start_charge()
	hero.charge_time = 1.2
	hero._send_charge_progress()
	await _check_parameter("charging-before-respawn", 0.8)
	level._lose_life()
	await _check_parameter("respawn-reset", 0.0)

	print("FMOD_CHARGE_CHECKS=", checks)
	level.stop_music()
	quit(1 if failed or checks != 7 else 0)
