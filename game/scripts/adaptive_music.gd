class_name AdaptiveMusic
extends AudioStreamPlayer

const MUTED_DB := -60.0
const LAYER_BASE := 0
const LAYER_BASS := 1
const LAYER_DRUMS := 2
const BASS_THRESHOLD := 0.25
const DRUMS_THRESHOLD := 0.65

@export var takeoff_boost := 0.40
@export var land_new_planet_boost := 0.45
@export var idle_delay := 1.4
@export var decay_rate := 0.25
@export var fade_in_speed := 3.5
@export var fade_out_speed := 1.4
@export var base_idle_db := -3.5
@export var idle_cutoff_hz := 1400.0
@export var active_cutoff_hz := 20000.0
@export var filter_speed := 3.0

var intensity := 0.0
var idle_timer := 0.0
var is_grounded := true
var filter_open := 0.0
var layer_gains: Array[float] = [1.0, 0.0, 0.0]
var _last_applied_cutoff := -1.0
var _last_applied_volumes: Array[float] = []


func start_music() -> void:
	intensity = 0.0
	idle_timer = 0.0
	is_grounded = true
	filter_open = 0.0
	layer_gains = [1.0, 0.0, 0.0]
	_last_applied_cutoff = -1.0
	_last_applied_volumes.clear()
	_apply_layer_volumes()
	_apply_filter()
	play()


func on_takeoff() -> void:
	is_grounded = false
	idle_timer = 0.0
	intensity = clampf(intensity + takeoff_boost, 0.0, 1.0)


func on_landed(is_new_planet: bool) -> void:
	is_grounded = true
	idle_timer = 0.0
	if is_new_planet:
		intensity = clampf(intensity + land_new_planet_boost, 0.0, 1.0)


func on_life_lost() -> void:
	is_grounded = true
	idle_timer = 0.0
	intensity = 0.0


func get_layer_volume_db(index: int) -> float:
	var sync_stream := stream as AudioStreamSynchronized
	if sync_stream == null:
		return MUTED_DB
	return sync_stream.get_sync_stream_volume(index)


func get_filter_cutoff_hz() -> float:
	var lowpass := _get_music_lowpass()
	if lowpass == null:
		return active_cutoff_hz
	return lowpass.cutoff_hz


func _process(delta: float) -> void:
	if not playing:
		return
	if is_grounded:
		idle_timer += delta
		if idle_timer >= idle_delay:
			intensity = maxf(0.0, intensity - decay_rate * delta)
	var target_filter := clampf(intensity / DRUMS_THRESHOLD, 0.0, 1.0)
	var f_speed := filter_speed if target_filter > filter_open else fade_out_speed
	filter_open = move_toward(filter_open, target_filter, f_speed * delta)
	_apply_filter()
	_update_layers(delta)


func _update_layers(delta: float) -> void:
	var targets := [
		1.0,
		1.0 if intensity >= BASS_THRESHOLD else 0.0,
		1.0 if intensity >= DRUMS_THRESHOLD else 0.0,
	]
	for i in range(1, layer_gains.size()):
		var target := float(targets[i])
		var speed := fade_in_speed if target > layer_gains[i] else fade_out_speed
		layer_gains[i] = move_toward(layer_gains[i], target, speed * delta)
	_apply_layer_volumes()


func _apply_layer_volumes() -> void:
	var sync_stream := stream as AudioStreamSynchronized
	if sync_stream == null:
		return
	var count := mini(layer_gains.size(), sync_stream.stream_count)
	if _last_applied_volumes.size() != count:
		_last_applied_volumes.resize(count)
		_last_applied_volumes.fill(-999.0)
	if count > 0:
		var base_db := lerpf(base_idle_db, 0.0, filter_open)
		var at_base_edge := (filter_open <= 0.0 or filter_open >= 1.0) and not is_equal_approx(_last_applied_volumes[LAYER_BASE], base_db)
		if absf(_last_applied_volumes[LAYER_BASE] - base_db) > 0.01 or at_base_edge:
			sync_stream.set_sync_stream_volume(LAYER_BASE, base_db)
			_last_applied_volumes[LAYER_BASE] = base_db
	for i in range(1, count):
		var gain := layer_gains[i]
		var db := MUTED_DB if gain <= 0.001 else linear_to_db(gain)
		var at_layer_edge := (gain <= 0.001 or gain >= 1.0) and not is_equal_approx(_last_applied_volumes[i], db)
		if absf(_last_applied_volumes[i] - db) > 0.01 or at_layer_edge:
			sync_stream.set_sync_stream_volume(i, db)
			_last_applied_volumes[i] = db


func _apply_filter() -> void:
	var lowpass := _get_music_lowpass()
	if lowpass == null:
		return
	var cutoff := exp(lerpf(log(idle_cutoff_hz), log(active_cutoff_hz), filter_open))
	var at_filter_edge := (filter_open <= 0.0 or filter_open >= 1.0) and not is_equal_approx(_last_applied_cutoff, cutoff)
	if _last_applied_cutoff < 0.0 or absf(_last_applied_cutoff - cutoff) > 0.5 or at_filter_edge:
		lowpass.cutoff_hz = cutoff
		_last_applied_cutoff = cutoff


func _get_music_lowpass() -> AudioEffectLowPassFilter:
	var music_bus := AudioServer.get_bus_index(bus)
	if music_bus < 0 or AudioServer.get_bus_effect_count(music_bus) == 0:
		return null
	return AudioServer.get_bus_effect(music_bus, 0) as AudioEffectLowPassFilter
