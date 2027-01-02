class_name InputReplayRecorder
extends Node

## Deterministic frame-indexed InputEvent action & mouse-motion recorder/injector.
## Indexed by physics step counter so a single recorded gameplay performance replays
## identically across 60 fps, 120 fps, 1P, 3P, and cinematic dolly camera passes.

enum Mode {
	IDLE = 0,
	RECORD = 1,
	PLAY = 2,
}

var _mode: int = Mode.IDLE
var _replay_path: String = ""
var _replay_seed: int = 1337
var _capture_fps: int = 60
var _current_frame: int = 0
var _tracked_actions: Array[StringName] = []
var _action_states: Dictionary = {}
var _recorded_events: Array[Dictionary] = []
var _playback_by_frame: Dictionary = {}
var _active_playback_actions: Dictionary = {}
var _saved: bool = false


func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	set_process_input(false)


func start_recording(path: String, replay_seed: int, fps: int) -> void:
	_mode = Mode.RECORD
	_replay_path = path
	_replay_seed = replay_seed
	_capture_fps = maxi(1, fps)
	_current_frame = 0
	_recorded_events.clear()
	_action_states.clear()
	_saved = false
	_collect_tracked_actions()
	seed(_replay_seed)
	set_process_input(true)
	print("[TrailerCapture][Replay] Recording to %s (seed=%d, actions=%d)" % [
		_replay_path, _replay_seed, _tracked_actions.size()
	])


func start_playback(path: String, fallback_seed: int = 1337) -> bool:
	_mode = Mode.IDLE
	_playback_by_frame.clear()
	_active_playback_actions.clear()
	if path.is_empty() or not FileAccess.file_exists(path):
		push_warning("[TrailerCapture][Replay] Replay file not found: %s" % path)
		return false

	var raw: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		push_warning("[TrailerCapture][Replay] Invalid replay JSON: %s" % path)
		return false

	var data: Dictionary = parsed as Dictionary
	_replay_path = path
	_replay_seed = int(data.get("seed", fallback_seed))
	var events: Variant = data.get("events", [])
	if events is Array:
		for item: Variant in (events as Array):
			if not (item is Dictionary):
				continue
			var ev: Dictionary = item as Dictionary
			var f: int = int(ev.get("frame", 0))
			if not _playback_by_frame.has(f):
				_playback_by_frame[f] = []
			(_playback_by_frame[f] as Array).append(ev)

	_mode = Mode.PLAY
	_current_frame = 0
	set_process_input(false)
	seed(_replay_seed)
	print("[TrailerCapture][Replay] Playback armed from %s (seed=%d, event_frames=%d)" % [
		_replay_path, _replay_seed, _playback_by_frame.size()
	])
	return true


func step_frame(frame_idx: int) -> void:
	_current_frame = frame_idx
	if _mode != Mode.PLAY:
		return
	if not _playback_by_frame.has(frame_idx):
		return
	var frame_events: Array = _playback_by_frame[frame_idx] as Array
	for item: Variant in frame_events:
		if not (item is Dictionary):
			continue
		var d: Dictionary = item as Dictionary
		var ev_type: String = str(d.get("type", "action"))
		if ev_type == "action":
			var act: StringName = StringName(str(d.get("action", "")))
			if act == &"":
				continue
			var pressed: bool = bool(d.get("pressed", false))
			var strength: float = float(d.get("strength", 1.0 if pressed else 0.0))
			var ev: InputEventAction = InputEventAction.new()
			ev.action = act
			ev.pressed = pressed
			ev.strength = strength
			Input.parse_input_event(ev)
			if pressed:
				_active_playback_actions[act] = true
			else:
				_active_playback_actions.erase(act)
		elif ev_type == "mouse_motion":
			var rel_arr: Variant = d.get("relative", [0.0, 0.0])
			var vel_arr: Variant = d.get("velocity", [0.0, 0.0])
			var mev: InputEventMouseMotion = InputEventMouseMotion.new()
			mev.relative = _parse_vec2(rel_arr)
			mev.velocity = _parse_vec2(vel_arr)
			Input.parse_input_event(mev)


func _input(event: InputEvent) -> void:
	if _mode != Mode.RECORD:
		return
	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if mm.relative.length_squared() > 0.0001:
			_recorded_events.append({
				"frame": _current_frame,
				"type": "mouse_motion",
				"relative": [snappedf(mm.relative.x, 0.01), snappedf(mm.relative.y, 0.01)],
				"velocity": [snappedf(mm.velocity.x, 0.01), snappedf(mm.velocity.y, 0.01)],
			})
		return

	for act: StringName in _tracked_actions:
		if event.is_action_pressed(act, false, true):
			if not bool(_action_states.get(act, false)):
				_action_states[act] = true
				_recorded_events.append({
					"frame": _current_frame,
					"type": "action",
					"action": String(act),
					"pressed": true,
					"strength": snappedf(event.get_action_strength(act), 0.001),
				})
		elif event.is_action_released(act, true):
			if bool(_action_states.get(act, false)):
				_action_states[act] = false
				_recorded_events.append({
					"frame": _current_frame,
					"type": "action",
					"action": String(act),
					"pressed": false,
					"strength": 0.0,
				})


func flush_and_stop() -> void:
	if _mode == Mode.RECORD and not _saved:
		_save_recording()
	elif _mode == Mode.PLAY:
		_release_playback_actions()
	_mode = Mode.IDLE
	set_process_input(false)


func _exit_tree() -> void:
	flush_and_stop()


func _save_recording() -> void:
	if _replay_path.is_empty():
		return
	var parent_dir: String = _replay_path.get_base_dir()
	if not parent_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(parent_dir)
	var payload: Dictionary = {
		"version": 1,
		"seed": _replay_seed,
		"fps": _capture_fps,
		"physics_tps": Engine.physics_ticks_per_second,
		"total_frames": _current_frame,
		"events": _recorded_events,
	}
	var f: FileAccess = FileAccess.open(_replay_path, FileAccess.WRITE)
	if f == null:
		push_error("[TrailerCapture][Replay] Failed to write replay: %s" % _replay_path)
		return
	f.store_string(JSON.stringify(payload, "  "))
	f.close()
	_saved = true
	print("[TrailerCapture][Replay] Saved %d events to %s" % [_recorded_events.size(), _replay_path])


func _release_playback_actions() -> void:
	var keys: Array = _active_playback_actions.keys()
	for k: Variant in keys:
		var act: StringName = StringName(str(k))
		var ev: InputEventAction = InputEventAction.new()
		ev.action = act
		ev.pressed = false
		ev.strength = 0.0
		Input.parse_input_event(ev)
	_active_playback_actions.clear()


func _collect_tracked_actions() -> void:
	_tracked_actions.clear()
	for act: StringName in InputMap.get_actions():
		var name_str: String = String(act)
		if name_str.begins_with("ui_") and name_str != "ui_accept" and name_str != "ui_cancel":
			continue
		_tracked_actions.append(act)


static func _parse_vec2(val: Variant) -> Vector2:
	if val is Array:
		var arr: Array = val as Array
		if arr.size() >= 2:
			return Vector2(float(arr[0]), float(arr[1]))
	return Vector2.ZERO
