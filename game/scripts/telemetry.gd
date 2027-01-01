extends Node

signal event_recorded(event: Dictionary)

const SCHEMA_VERSION := 1
const PLAYER_ID_PATH := "user://telemetry_id.json"
const DEFAULT_LOCAL_LOG_PATH := "user://telemetry/events.jsonl"
const MAX_RECENT_EVENTS := 200

var enabled := true
var local_log_path := ""
var flush_interval_sec := 5.0
var max_batch_size := 20
var idle_stuck_threshold_sec := 12.0
var repeat_stuck_threshold := 3
var build_version := "0.1.0"

var player_id := ""
var session_id := ""
var platform_id := "desktop"
var platform_user_hash := ""
var lang := "ru"
var is_mobile := false

var recent_events: Array[Dictionary] = []

var _seq := 0
var _session_start_ms := 0
var _flush_accum := 0.0
var _queue: Array[Dictionary] = []
var _level_attempts: Dictionary = {}
var _run: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_session_start_ms = Time.get_ticks_msec()
	session_id = _generate_uuid_v4()
	_init_identity()
	if not OS.has_feature("web"):
		var env_path := OS.get_environment("GRAVITY_ORBIT_TELEMETRY_LOG").strip_edges()
		local_log_path = env_path if not env_path.is_empty() else DEFAULT_LOCAL_LOG_PATH


func _process(delta: float) -> void:
	if not enabled or _queue.is_empty():
		return
	_flush_accum += delta
	if _flush_accum >= flush_interval_sec:
		flush(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		track_session_end("window_close")


func reset_for_test(log_path: String = "") -> void:
	_queue.clear()
	recent_events.clear()
	_level_attempts.clear()
	_run.clear()
	_seq = 0
	_flush_accum = 0.0
	_session_start_ms = Time.get_ticks_msec()
	session_id = _generate_uuid_v4()
	if not log_path.is_empty():
		local_log_path = log_path


func track_session_start(max_unlocked_level: int, unlocked_count: int) -> void:
	_refresh_platform_context()
	record("session_start", {
		"max_unlocked_level": max_unlocked_level,
		"unlocked_count": unlocked_count,
	})


func track_visibility_changed(hidden: bool) -> void:
	record("visibility_changed", {"hidden": hidden})
	if hidden:
		flush(true)


func track_session_end(reason: String = "quit") -> void:
	if bool(_run.get("is_active", false)) and not bool(_run.get("completed", false)):
		track_level_exit("session_end", _run_elapsed_sec(), int(_run.get("score", 0)), int(_run.get("max_score", 0)))
	var duration_sec := maxf(0.0, float(Time.get_ticks_msec() - _session_start_ms) / 1000.0)
	record("session_end", {
		"reason": reason,
		"duration_sec": snappedf(duration_sec, 0.01),
	})
	flush(true)


func begin_level_run(level_info: Dictionary, start_reason: String = "select") -> void:
	if platform_user_hash.is_empty():
		_refresh_platform_context()
	if bool(_run.get("is_active", false)) and not bool(_run.get("completed", false)):
		track_level_exit("switch", _run_elapsed_sec(), int(_run.get("score", 0)), int(_run.get("max_score", 0)))

	var level_number := int(level_info.get("level_number", 0))
	var level_id := str(level_info.get("level_id", "")).strip_edges()
	var is_bonus := bool(level_info.get("is_bonus", not level_id.is_empty()))
	var level_key := level_id if is_bonus else ("L%02d" % level_number)
	var attempt := int(_level_attempts.get(level_key, 0)) + 1
	_level_attempts[level_key] = attempt

	var start_planet := str(level_info.get("start_planet", ""))
	var now_ms := Time.get_ticks_msec()
	_run = {
		"is_active": true,
		"completed": false,
		"failed": false,
		"run_id": _generate_uuid_v4(),
		"level_key": level_key,
		"level_number": level_number,
		"is_bonus": is_bonus,
		"challenge_type": str(level_info.get("challenge_type", "")),
		"attempt_number": attempt,
		"start_reason": start_reason,
		"started_ms": now_ms,
		"pause_total_sec": 0.0,
		"pause_started_ms": -1,
		"jumps": 0,
		"weak_cancels": 0,
		"consecutive_weak_cancels": 0,
		"same_planet_jumps": 0,
		"deaths": 0,
		"deaths_on_checkpoint": 0,
		"revive_used": false,
		"last_planet_id": start_planet,
		"last_checkpoint_id": start_planet,
		"planet_entered_ms": now_ms,
		"idle_stuck_emitted": false,
		"last_charge_ratio": 0.0,
		"flight_started_ms": -1,
		"score": 0,
		"max_score": int(level_info.get("max_score", 0)),
		"lives_left": int(level_info.get("initial_lives", 3)),
	}

	record("level_start", {
		"run_id": _run.run_id,
		"level_key": level_key,
		"level_number": level_number,
		"is_bonus": is_bonus,
		"challenge_type": _run.challenge_type,
		"attempt_number": attempt,
		"start_reason": start_reason,
	})


func track_charge_cancel(planet_id: String, charge_ratio: float) -> void:
	if not bool(_run.get("is_active", false)):
		return
	var p_id := planet_id if not planet_id.is_empty() else str(_run.get("last_planet_id", ""))
	_run["weak_cancels"] = int(_run.get("weak_cancels", 0)) + 1
	var streak := int(_run.get("consecutive_weak_cancels", 0)) + 1
	_run["consecutive_weak_cancels"] = streak

	record("charge_cancel", {
		"run_id": _run.run_id,
		"level_key": _run.level_key,
		"planet_id": p_id,
		"charge_ratio": snappedf(charge_ratio, 0.001),
	})

	if streak >= repeat_stuck_threshold and streak % repeat_stuck_threshold == 0:
		_emit_stuck_signal(p_id, "weak_charge_loop", streak)


func track_jump_takeoff(planet_id: String, charge_ratio: float, jump_speed: float) -> void:
	if not bool(_run.get("is_active", false)):
		return
	var now_ms := Time.get_ticks_msec()
	var p_id := planet_id if not planet_id.is_empty() else str(_run.get("last_planet_id", ""))
	var entered_ms := int(_run.get("planet_entered_ms", now_ms))
	var wait_sec := maxf(0.0, float(now_ms - entered_ms) / 1000.0)

	_run["jumps"] = int(_run.get("jumps", 0)) + 1
	_run["consecutive_weak_cancels"] = 0
	_run["last_planet_id"] = p_id
	_run["last_charge_ratio"] = charge_ratio
	_run["flight_started_ms"] = now_ms

	record("jump_takeoff", {
		"run_id": _run.run_id,
		"level_key": _run.level_key,
		"planet_id": p_id,
		"charge_ratio": snappedf(charge_ratio, 0.001),
		"jump_speed": snappedf(jump_speed, 0.1),
		"wait_on_planet_sec": snappedf(wait_sec, 0.01),
	})


func track_planet_landed(
	to_planet_id: String,
	is_new_planet: bool,
	is_checkpoint: bool,
	lantern_lit: bool,
	total_score: int,
	max_score: int
) -> void:
	if not bool(_run.get("is_active", false)):
		return
	var now_ms := Time.get_ticks_msec()
	var from_planet := str(_run.get("last_planet_id", ""))
	var flight_started := int(_run.get("flight_started_ms", -1))
	var flight_sec := maxf(0.0, float(now_ms - flight_started) / 1000.0) if flight_started >= 0 else 0.0

	_run["flight_started_ms"] = -1
	_run["planet_entered_ms"] = now_ms
	_run["idle_stuck_emitted"] = false
	_run["score"] = total_score
	_run["max_score"] = max_score

	if to_planet_id == from_planet and not to_planet_id.is_empty():
		var same_streak := int(_run.get("same_planet_jumps", 0)) + 1
		_run["same_planet_jumps"] = same_streak
		if same_streak >= repeat_stuck_threshold and same_streak % repeat_stuck_threshold == 0:
			_emit_stuck_signal(to_planet_id, "same_planet_loop", same_streak)
	else:
		_run["same_planet_jumps"] = 0

	_run["last_planet_id"] = to_planet_id
	if is_checkpoint and to_planet_id != str(_run.get("last_checkpoint_id", "")):
		_run["last_checkpoint_id"] = to_planet_id
		_run["deaths_on_checkpoint"] = 0

	record("planet_landed", {
		"run_id": _run.run_id,
		"level_key": _run.level_key,
		"from_planet": from_planet,
		"to_planet": to_planet_id,
		"flight_sec": snappedf(flight_sec, 0.01),
		"is_new_planet": is_new_planet,
		"is_checkpoint": is_checkpoint,
		"lantern_lit": lantern_lit,
		"score": total_score,
		"max_score": max_score,
	})


func check_idle_stuck(planet_id: String, grounded_elapsed_sec: float) -> void:
	if not bool(_run.get("is_active", false)):
		return
	if bool(_run.get("idle_stuck_emitted", false)):
		return
	if grounded_elapsed_sec < idle_stuck_threshold_sec:
		return
	_run["idle_stuck_emitted"] = true
	var p_id := planet_id if not planet_id.is_empty() else str(_run.get("last_planet_id", ""))
	_emit_stuck_signal(p_id, "wait_idle", snappedf(grounded_elapsed_sec, 0.1))


func track_life_lost(reason: String, checkpoint_id: String, lives_left: int) -> void:
	if not bool(_run.get("is_active", false)):
		return
	var now_ms := Time.get_ticks_msec()
	var flight_started := int(_run.get("flight_started_ms", -1))
	var flight_sec := maxf(0.0, float(now_ms - flight_started) / 1000.0) if flight_started >= 0 else 0.0
	var cp_id := checkpoint_id if not checkpoint_id.is_empty() else str(_run.get("last_checkpoint_id", ""))

	var from_planet := str(_run.get("last_planet_id", ""))
	_run["flight_started_ms"] = -1
	_run["planet_entered_ms"] = now_ms
	_run["idle_stuck_emitted"] = false
	_run["same_planet_jumps"] = 0
	if lives_left > 0 and not cp_id.is_empty():
		_run["last_planet_id"] = cp_id
	_run["deaths"] = int(_run.get("deaths", 0)) + 1
	_run["lives_left"] = lives_left
	var cp_deaths := int(_run.get("deaths_on_checkpoint", 0)) + 1
	_run["deaths_on_checkpoint"] = cp_deaths

	record("life_lost", {
		"run_id": _run.run_id,
		"level_key": _run.level_key,
		"reason": reason,
		"from_planet": from_planet,
		"checkpoint_id": cp_id,
		"flight_sec": snappedf(flight_sec, 0.01),
		"charge_ratio": snappedf(float(_run.get("last_charge_ratio", 0.0)), 0.001),
		"lives_left": lives_left,
	})

	if cp_deaths >= repeat_stuck_threshold and cp_deaths % repeat_stuck_threshold == 0:
		_emit_stuck_signal(cp_id, "checkpoint_deaths", cp_deaths)


func track_level_complete(
	elapsed_sec: float,
	score: int,
	max_score: int,
	lives_left: int,
	is_new_best_time: bool,
	is_new_best_score: bool
) -> void:
	if not bool(_run.get("is_active", false)):
		return
	var pause_sec := _finalize_pause_sec()
	var active_play_sec := maxf(0.0, _run_elapsed_sec() - pause_sec)
	_run["completed"] = true
	_run["is_active"] = false
	_run["score"] = score
	_run["max_score"] = max_score
	_run["lives_left"] = lives_left

	var level_key := str(_run.get("level_key", ""))
	record("level_complete", {
		"run_id": _run.run_id,
		"level_key": level_key,
		"level_number": _run.level_number,
		"is_bonus": _run.is_bonus,
		"attempt_number": _run.attempt_number,
		"elapsed_sec": snappedf(elapsed_sec, 0.01),
		"active_play_sec": snappedf(active_play_sec, 0.01),
		"pause_sec": snappedf(pause_sec, 0.01),
		"score": score,
		"max_score": max_score,
		"lives_left": lives_left,
		"jumps": int(_run.get("jumps", 0)),
		"weak_cancels": int(_run.get("weak_cancels", 0)),
		"deaths": int(_run.get("deaths", 0)),
		"revive_used": bool(_run.get("revive_used", false)),
		"is_new_best_time": is_new_best_time,
		"is_new_best_score": is_new_best_score,
	})
	_reach_platform_goal("level_complete", {"level_key": level_key, "score": score})
	flush(false)


func track_level_fail(reason: String, elapsed_sec: float, score: int, max_score: int) -> void:
	if not bool(_run.get("is_active", false)):
		return
	_run["failed"] = true
	_run["score"] = score
	_run["max_score"] = max_score
	_run["lives_left"] = 0

	var level_key := str(_run.get("level_key", ""))
	record("level_fail", {
		"run_id": _run.run_id,
		"level_key": level_key,
		"level_number": _run.level_number,
		"is_bonus": _run.is_bonus,
		"attempt_number": _run.attempt_number,
		"reason": reason,
		"elapsed_sec": snappedf(elapsed_sec, 0.01),
		"score": score,
		"max_score": max_score,
		"last_planet_id": str(_run.get("last_planet_id", "")),
		"last_checkpoint_id": str(_run.get("last_checkpoint_id", "")),
	})
	_reach_platform_goal("level_fail", {"level_key": level_key, "reason": reason})
	flush(false)


func track_revive_used(checkpoint_id: String) -> void:
	if not bool(_run.get("is_active", false)):
		return
	var cp_id := checkpoint_id if not checkpoint_id.is_empty() else str(_run.get("last_checkpoint_id", ""))
	_run["revive_used"] = true
	_run["failed"] = false
	_run["lives_left"] = 1
	if not cp_id.is_empty():
		_run["last_planet_id"] = cp_id
	_run["planet_entered_ms"] = Time.get_ticks_msec()
	_run["idle_stuck_emitted"] = false

	record("revive_used", {
		"run_id": _run.run_id,
		"level_key": _run.level_key,
		"checkpoint_id": cp_id,
	})


func track_level_exit(reason: String, elapsed_sec: float, score: int, max_score: int) -> void:
	if not bool(_run.get("is_active", false)) or bool(_run.get("completed", false)):
		return
	var pause_sec := _finalize_pause_sec()
	_run["is_active"] = false

	record("level_exit", {
		"run_id": _run.run_id,
		"level_key": _run.level_key,
		"level_number": _run.level_number,
		"is_bonus": _run.is_bonus,
		"attempt_number": _run.attempt_number,
		"reason": reason,
		"elapsed_sec": snappedf(elapsed_sec, 0.01),
		"pause_sec": snappedf(pause_sec, 0.01),
		"score": score,
		"max_score": max_score,
		"last_planet_id": str(_run.get("last_planet_id", "")),
		"last_checkpoint_id": str(_run.get("last_checkpoint_id", "")),
		"lives_left": int(_run.get("lives_left", 0)),
		"had_failed": bool(_run.get("failed", false)),
	})
	flush(false)


func track_pause(opened: bool) -> void:
	if not bool(_run.get("is_active", false)):
		return
	var now_ms := Time.get_ticks_msec()
	if opened:
		if int(_run.get("pause_started_ms", -1)) >= 0:
			return
		_run["pause_started_ms"] = now_ms
		record("pause_opened", {
			"run_id": _run.run_id,
			"level_key": _run.level_key,
			"planet_id": str(_run.get("last_planet_id", "")),
		})
	else:
		var started_ms := int(_run.get("pause_started_ms", -1))
		var pause_sec := 0.0
		if started_ms >= 0:
			pause_sec = maxf(0.0, float(now_ms - started_ms) / 1000.0)
			_run["pause_total_sec"] = float(_run.get("pause_total_sec", 0.0)) + pause_sec
			_run["pause_started_ms"] = -1
		record("pause_resumed", {
			"run_id": _run.run_id,
			"level_key": _run.level_key,
			"pause_sec": snappedf(pause_sec, 0.01),
		})


func track_level_select_opened(from_level_key: String, was_completed: bool) -> void:
	record("level_select_opened", {
		"from_level_key": from_level_key,
		"was_completed": was_completed,
	})


func track_ad_offer(ad_type: String, placement: String, context: Dictionary = {}) -> void:
	var payload := context.duplicate(true)
	payload["ad_type"] = ad_type
	payload["placement"] = placement
	if bool(_run.get("is_active", false)) and not payload.has("level_key"):
		payload["level_key"] = _run.level_key
	record("ad_offer_shown", payload)


func track_ad_result(ad_type: String, placement: String, outcome: String, duration_ms: int) -> void:
	var payload := {
		"ad_type": ad_type,
		"placement": placement,
		"outcome": outcome,
		"duration_ms": maxi(0, duration_ms),
	}
	if bool(_run.get("is_active", false)):
		payload["level_key"] = _run.level_key
	record("ad_result", payload)
	if ad_type == "rewarded" and outcome == "completed":
		_reach_platform_goal("ad_rewarded", {"placement": placement})


func track_currency_earned(
	currency: String,
	amount: float,
	source: String,
	balance_after: float = -1.0,
	meta: Dictionary = {}
) -> void:
	var payload := meta.duplicate(true)
	payload["currency"] = currency
	payload["amount"] = amount
	payload["source"] = source
	if balance_after >= 0.0:
		payload["balance_after"] = balance_after
	record("currency_earned", payload)


func track_currency_spent(
	currency: String,
	amount: float,
	sink: String,
	item_id: String = "",
	balance_after: float = -1.0,
	meta: Dictionary = {}
) -> void:
	var payload := meta.duplicate(true)
	payload["currency"] = currency
	payload["amount"] = amount
	payload["sink"] = sink
	if not item_id.is_empty():
		payload["item_id"] = item_id
	if balance_after >= 0.0:
		payload["balance_after"] = balance_after
	record("currency_spent", payload)


func track_purchase(
	stage: String,
	product_id: String,
	price: float,
	currency: String,
	meta: Dictionary = {}
) -> void:
	var payload := meta.duplicate(true)
	payload["stage"] = stage
	payload["product_id"] = product_id
	payload["price"] = price
	payload["currency"] = currency
	record("purchase", payload)


func record(event_name: String, payload: Dictionary = {}) -> void:
	if not enabled:
		return
	_seq += 1
	var evt := {
		"schema_version": SCHEMA_VERSION,
		"event": event_name,
		"ts_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"seq": _seq,
		"player_id": player_id,
		"session_id": session_id,
		"platform_id": platform_id,
		"platform_user_hash": platform_user_hash,
		"lang": lang,
		"is_mobile": is_mobile,
		"build_version": build_version,
		"payload": payload,
	}
	recent_events.append(evt)
	if recent_events.size() > MAX_RECENT_EVENTS:
		recent_events.pop_front()
	_queue.append(evt)
	event_recorded.emit(evt)

	if _queue.size() >= max_batch_size:
		flush(false)


func flush(use_beacon: bool = false) -> void:
	_flush_accum = 0.0
	if _queue.is_empty():
		return

	var batch := _queue.duplicate()
	_queue.clear()

	if OS.has_feature("web"):
		var bridge := _platform()
		if bridge != null and bridge.has_method("send_telemetry_batch"):
			bridge.send_telemetry_batch(JSON.stringify({"events": batch}), use_beacon)
		return

	if not local_log_path.is_empty():
		_append_jsonl(local_log_path, batch)


func _emit_stuck_signal(planet_id: String, kind: String, value: Variant) -> void:
	if not bool(_run.get("is_active", false)):
		return
	record("stuck_signal", {
		"run_id": _run.run_id,
		"level_key": _run.level_key,
		"planet_id": planet_id,
		"kind": kind,
		"value": value,
	})


func _run_elapsed_sec() -> float:
	if not bool(_run.get("is_active", false)):
		return 0.0
	return maxf(0.0, float(Time.get_ticks_msec() - int(_run.get("started_ms", Time.get_ticks_msec()))) / 1000.0)


func _finalize_pause_sec() -> float:
	var started_ms := int(_run.get("pause_started_ms", -1))
	var total := float(_run.get("pause_total_sec", 0.0))
	if started_ms >= 0:
		total += maxf(0.0, float(Time.get_ticks_msec() - started_ms) / 1000.0)
		_run["pause_started_ms"] = -1
		_run["pause_total_sec"] = total
	return total


func _init_identity() -> void:
	_refresh_platform_context()
	if OS.has_feature("web"):
		var bridge := _platform()
		if bridge != null and bridge.has_method("get_player_id"):
			player_id = str(bridge.get_player_id()).strip_edges()
	if player_id.is_empty():
		player_id = _load_or_create_local_player_id()


func _refresh_platform_context() -> void:
	var bridge := _platform()
	if bridge == null:
		return
	if bridge.has_method("get_platform_id"):
		platform_id = str(bridge.get_platform_id())
	if bridge.has_method("get_language"):
		lang = str(bridge.get_language())
	if bridge.has_method("is_mobile"):
		is_mobile = bool(bridge.is_mobile())
	if bridge.has_method("get_platform_user_hash"):
		platform_user_hash = str(bridge.get_platform_user_hash())


func _reach_platform_goal(goal_name: String, params: Dictionary = {}) -> void:
	if not OS.has_feature("web"):
		return
	var bridge := _platform()
	if bridge != null and bridge.has_method("track_platform_goal"):
		bridge.track_platform_goal(goal_name, JSON.stringify(params))


func _load_or_create_local_player_id() -> String:
	if FileAccess.file_exists(PLAYER_ID_PATH):
		var f := FileAccess.open(PLAYER_ID_PATH, FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Dictionary and not str(parsed.get("player_id", "")).is_empty():
				return str(parsed.player_id)

	var new_id := _generate_uuid_v4()
	var w := FileAccess.open(PLAYER_ID_PATH, FileAccess.WRITE)
	if w != null:
		w.store_string(JSON.stringify({"player_id": new_id}))
		w.close()
	return new_id


func _append_jsonl(path: String, events: Array) -> void:
	var dir_path := path.get_base_dir()
	if not dir_path.is_empty() and dir_path != "user://" and dir_path != ".":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))

	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	for evt in events:
		file.store_line(JSON.stringify(evt))
	file.close()


func _generate_uuid_v4() -> String:
	var b: PackedByteArray = []
	b.resize(16)
	for i in range(16):
		b[i] = _rng.randi_range(0, 255)
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	return "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x" % [
		b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
		b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]
	]


func _platform() -> Node:
	return get_node_or_null("/root/PlatformBridge")
