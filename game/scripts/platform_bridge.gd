extends Node

const ProgressStoreScript := preload("res://scripts/progress_store.gd")

signal cloud_progress_loaded(data: Dictionary)
signal visibility_pause_changed(is_hidden: bool)
signal _rewarded_finished(rewarded: bool)
signal _interstitial_finished()

var mock_rewarded_in_dev := false

var _js_callbacks: Array = []
var _game_ready_sent := false
var _rewarded_in_flight := false
var _interstitial_in_flight := false
var _last_interstitial_ms := -1
var _visibility_hidden := false
var _saved_paused_before_ad := false
var _saved_muted_before_ad := false
var _saved_paused_before_hide := false
var _saved_muted_before_hide := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not is_web():
		return

	var api := _get_js_api()
	if api == null:
		return

	mock_rewarded_in_dev = bool(api.isMockAds())

	var vis_cb := JavaScriptBridge.create_callback(_on_js_visibility_changed)
	_js_callbacks.append(vis_cb)
	api.onVisibilityChange(vis_cb)


func is_web() -> bool:
	return OS.has_feature("web")


func get_platform_id() -> String:
	var api := _get_js_api()
	if api == null:
		return "desktop"
	return str(api.getPlatformId())


func get_language() -> String:
	var api := _get_js_api()
	if api == null:
		return "ru"
	return str(api.getLanguage())


func is_mobile() -> bool:
	var api := _get_js_api()
	if api == null:
		return false
	return bool(api.isMobile())


func game_ready() -> void:
	if _game_ready_sent:
		return
	_game_ready_sent = true
	var api := _get_js_api()
	if api != null:
		api.gameReady()


func gameplay_start() -> void:
	var api := _get_js_api()
	if api != null:
		api.gameplayStart()


func gameplay_stop() -> void:
	var api := _get_js_api()
	if api != null:
		api.gameplayStop()


func is_rewarded_available() -> bool:
	if mock_rewarded_in_dev:
		return true
	var api := _get_js_api()
	if api == null:
		return false
	return bool(api.isRewardedAvailable())


func show_rewarded(placement: String = "revive") -> bool:
	if _rewarded_in_flight or _interstitial_in_flight:
		return false

	_rewarded_in_flight = true
	_saved_paused_before_ad = get_tree().paused
	_saved_muted_before_ad = AudioServer.is_bus_mute(0)
	get_tree().paused = true
	AudioServer.set_bus_mute(0, true)

	var started_ms := Time.get_ticks_msec()
	var rewarded := false
	var api := _get_js_api()
	var has_native := api != null and bool(api.isRewardedAvailable())

	if mock_rewarded_in_dev and (not is_web() or not has_native):
		await get_tree().create_timer(0.15, true).timeout
		rewarded = true
	elif api != null:
		var cb := JavaScriptBridge.create_callback(_on_js_rewarded_done)
		_js_callbacks.append(cb)
		api.showRewarded(placement, cb)
		rewarded = await _rewarded_finished
		_js_callbacks.erase(cb)

	AudioServer.set_bus_mute(0, _saved_muted_before_ad)
	get_tree().paused = _saved_paused_before_ad
	_rewarded_in_flight = false
	var t := _telemetry()
	if t != null:
		t.track_ad_result("rewarded", placement, "completed" if rewarded else "failed", Time.get_ticks_msec() - started_ms)
	return rewarded


func show_interstitial(cooldown_sec: float = 90.0) -> void:
	if _interstitial_in_flight or _rewarded_in_flight:
		return

	var now_ms := Time.get_ticks_msec()
	if _last_interstitial_ms >= 0 and (now_ms - _last_interstitial_ms) < int(cooldown_sec * 1000.0):
		return

	var api := _get_js_api()
	if api == null:
		return

	_interstitial_in_flight = true
	_saved_paused_before_ad = get_tree().paused
	_saved_muted_before_ad = AudioServer.is_bus_mute(0)
	get_tree().paused = true
	AudioServer.set_bus_mute(0, true)

	var started_ms := Time.get_ticks_msec()
	var cb := JavaScriptBridge.create_callback(_on_js_interstitial_done)
	_js_callbacks.append(cb)
	api.showInterstitial(cb)
	await _interstitial_finished
	_js_callbacks.erase(cb)

	_last_interstitial_ms = Time.get_ticks_msec()
	AudioServer.set_bus_mute(0, _saved_muted_before_ad)
	get_tree().paused = _saved_paused_before_ad
	_interstitial_in_flight = false
	var t := _telemetry()
	if t != null:
		t.track_ad_result("interstitial", "between_levels", "completed", Time.get_ticks_msec() - started_ms)


func get_player_id() -> String:
	var api := _get_js_api()
	if api == null:
		return ""
	var raw = api.getOrCreatePlayerId()
	return str(raw) if raw != null else ""


func get_platform_user_hash() -> String:
	var api := _get_js_api()
	if api == null:
		return ""
	var raw = api.getPlatformUserHash()
	return str(raw) if raw != null else ""


func send_telemetry_batch(batch_json: String, use_beacon: bool = false) -> bool:
	var api := _get_js_api()
	if api == null:
		return false
	return bool(api.sendTelemetryBatch(batch_json, use_beacon))


func track_platform_goal(goal_name: String, params_json: String = "{}") -> void:
	var api := _get_js_api()
	if api == null:
		return
	api.trackPlatformGoal(goal_name, params_json)


func load_local_progress_json() -> String:
	var api := _get_js_api()
	if api == null:
		return ""
	var raw = api.loadLocal()
	return str(raw) if raw != null else ""


func save_local_progress_json(json_text: String) -> bool:
	var api := _get_js_api()
	if api == null:
		return false
	return bool(api.saveLocal(json_text))


func save_cloud_progress(progress: Dictionary) -> void:
	var api := _get_js_api()
	if api == null:
		return
	api.saveCloud(JSON.stringify(progress))


func request_cloud_progress() -> void:
	var api := _get_js_api()
	if api == null:
		return
	var cb := JavaScriptBridge.create_callback(_on_js_cloud_loaded)
	_js_callbacks.append(cb)
	api.loadCloud(cb)


func _get_js_api() -> JavaScriptObject:
	if not is_web():
		return null
	return JavaScriptBridge.get_interface("GravityPlatform")


func _on_js_rewarded_done(args: Array) -> void:
	var rewarded := args.size() > 0 and bool(args[0])
	_rewarded_finished.emit(rewarded)


func _on_js_interstitial_done(_args: Array) -> void:
	_interstitial_finished.emit()


func _on_js_cloud_loaded(args: Array) -> void:
	if args.is_empty() or args[0] == null:
		return
	var raw := str(args[0])
	if raw.is_empty():
		return
	var parsed = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	cloud_progress_loaded.emit(ProgressStoreScript.normalize_progress(parsed as Dictionary))


func _on_js_visibility_changed(args: Array) -> void:
	var hidden := args.size() > 0 and bool(args[0])
	if hidden == _visibility_hidden:
		return
	_visibility_hidden = hidden

	if _rewarded_in_flight or _interstitial_in_flight:
		var t := _telemetry()
		if t != null:
			t.track_visibility_changed(hidden)
		visibility_pause_changed.emit(hidden)
		return

	if hidden:
		_saved_paused_before_hide = get_tree().paused
		_saved_muted_before_hide = AudioServer.is_bus_mute(0)
		get_tree().paused = true
		AudioServer.set_bus_mute(0, true)
	else:
		AudioServer.set_bus_mute(0, _saved_muted_before_hide)
		get_tree().paused = _saved_paused_before_hide

	var t := _telemetry()
	if t != null:
		t.track_visibility_changed(hidden)
	visibility_pause_changed.emit(hidden)


func _telemetry() -> Node:
	return get_node_or_null("/root/Telemetry")
