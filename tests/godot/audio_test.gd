extends SceneTree

const LEVEL_SCENE := preload("res://scenes/level.tscn")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level := LEVEL_SCENE.instantiate() as Level
	var player := level.get_node("BackgroundMusic") as AdaptiveMusic
	root.add_child(level)
	await physics_frame

	var master_bus := AudioServer.get_bus_index("Master")
	var master_limiter := AudioServer.get_bus_effect(master_bus, 0) as AudioEffectHardLimiter
	var music_bus := AudioServer.get_bus_index("Music")
	var music_lowpass := AudioServer.get_bus_effect(music_bus, 0) as AudioEffectLowPassFilter if music_bus >= 0 else null
	_check(player != null and player.playing, "музыка должна запускаться вместе с уровнем")
	var sync_stream := player.stream as AudioStreamSynchronized
	_check(sync_stream != null and sync_stream.stream_count == 3, "должен использоваться AudioStreamSynchronized с 3 слоями")
	if sync_stream != null and sync_stream.stream_count == 3:
		var base_wav := sync_stream.get_sync_stream(0) as AudioStreamWAV
		_check(base_wav != null, "базовый слой должен быть AudioStreamWAV")
		var base_length := base_wav.get_length() if base_wav != null else 0.0
		for i in range(3):
			var layer := sync_stream.get_sync_stream(i) as AudioStreamWAV
			_check(layer != null, "слой %d должен быть AudioStreamWAV" % i)
			if layer != null:
				_check(layer.loop_mode == AudioStreamWAV.LOOP_FORWARD, "слой %d должен быть зациклен" % i)
				_check(is_equal_approx(layer.get_length(), base_length), "длина слоя %d должна совпадать с базой" % i)

	_check(player.playback_type == 1 and player.bus == "Music", "музыка должна проходить через шину Music в режиме Stream")
	_check(music_lowpass != null, "на шине Music должен быть AudioEffectLowPassFilter")
	_check(is_zero_approx(player.volume_db), "базовая громкость плеера должна быть 0 dB")
	_check(master_limiter != null and is_equal_approx(master_limiter.pre_gain_db, 6.0) and is_equal_approx(master_limiter.ceiling_db, -1.0), "согласованный Master boost и limiter должны оставаться без изменений")
	_check(level.hero.flyby_sfx.bus == "Master" and level.hero.flyby_sfx.playback_type == 1, "SFX должен проходить через Master bus effects в Web")
	_check(level.hero.flyby_sfx.stream != null, "звук пролёта должен оставаться доступным")

	_check(is_zero_approx(player.intensity), "начальная интенсивность должна быть 0.0")
	_check(is_equal_approx(player.get_layer_volume_db(AdaptiveMusic.LAYER_BASE), player.base_idle_db), "базовый слой на старте должен быть приглушён к base_idle_db")
	_check(is_equal_approx(player.get_filter_cutoff_hz(), player.idle_cutoff_hz), "на старте фильтр должен быть на idle_cutoff_hz")
	_check(player.get_layer_volume_db(AdaptiveMusic.LAYER_BASS) <= -59.0, "слой баса на старте должен быть приглушён")
	_check(player.get_layer_volume_db(AdaptiveMusic.LAYER_DRUMS) <= -59.0, "слой ударных на старте должен быть приглушён")

	var hero := level.hero
	var baseline_position := player.get_playback_position()
	Input.action_press("jump")
	hero._start_charge()
	hero.charge_time = hero.max_charge_time
	hero._send_charge_progress()
	_check(is_zero_approx(player.volume_db), "зарядка прыжка не должна менять громкость плеера")

	hero._release_jump()
	Input.action_release("jump")
	for frame in 45:
		await physics_frame
		if hero.hero_state == Hero.HeroState.FLYING:
			break
	_check(hero.hero_state == Hero.HeroState.FLYING, "герой должен оторваться от планеты")
	_check(player.intensity >= AdaptiveMusic.BASS_THRESHOLD and player.intensity < AdaptiveMusic.DRUMS_THRESHOLD, "первый отрыв должен активировать только порог баса")
	player._process(0.5)
	_check(is_zero_approx(player.get_layer_volume_db(AdaptiveMusic.LAYER_BASS)), "после отрыва должен включиться слой баса")
	_check(player.get_filter_cutoff_hz() > player.idle_cutoff_hz * 1.2, "после отрыва фильтр должен заметно открыться")
	_check(player.get_layer_volume_db(AdaptiveMusic.LAYER_DRUMS) <= -59.0, "после первого отрыва ударные ещё не должны включаться")

	_check(hero._land_on_planet(level.lantern_planets[0], hero.global_position), "контакт должен завершить полёт на новую планету")
	_check(player.intensity >= AdaptiveMusic.DRUMS_THRESHOLD, "перелёт на новую планету должен активировать порог ударных")
	player._process(0.5)
	_check(is_zero_approx(player.get_layer_volume_db(AdaptiveMusic.LAYER_DRUMS)), "после посадки на новую планету должны включиться ударные")
	_check(is_zero_approx(player.get_layer_volume_db(AdaptiveMusic.LAYER_BASE)), "на пике драйва базовый слой должен выйти на 0 dB")
	_check(is_equal_approx(player.get_filter_cutoff_hz(), player.active_cutoff_hz), "на пике драйва фильтр должен полностью открыться")

	var intensity_after_new_planet := player.intensity
	hero.landed.emit(level.lantern_planets[0])
	_check(is_equal_approx(player.intensity, intensity_after_new_planet), "повторная посадка на ту же планету не должна повышать интенсивность")

	player._process(player.idle_delay)
	player._process(2.0)
	_check(player.intensity < intensity_after_new_planet, "длительный простой на планете должен снижать интенсивность")

	player.on_takeoff()
	player._process(0.5)
	level._lose_life()
	_check(is_zero_approx(player.intensity), "потеря жизни должна сбрасывать интенсивность к 0.0")
	player._process(1.5)
	_check(player.playing and player.get_playback_position() >= baseline_position, "потеря жизни не должна останавливать или перезапускать трек")
	_check(is_equal_approx(player.get_filter_cutoff_hz(), player.idle_cutoff_hz), "после потери жизни фильтр должен вернуться к idle_cutoff_hz")
	_check(player.get_layer_volume_db(AdaptiveMusic.LAYER_BASS) <= -59.0, "после потери жизни бас должен уйти в тишину")
	_check(player.get_layer_volume_db(AdaptiveMusic.LAYER_DRUMS) <= -59.0, "после потери жизни ударные должны уйти в тишину")

	player.stop()
	level.queue_free()
	await process_frame
	print("Audio tests: OK" if failures == 0 else "Audio tests: %d failure(s)" % failures)
	quit(failures)


func _check(condition: bool, message: String) -> void:
	if condition:
		return
	failures += 1
	printerr("FAIL: " + message)
