extends Node
## Plain ConfigFile settings, accessibility, cross-run endings, and rebindable input autoload.
## Zero serialized objects, zero coroutines.

signal input_device_changed(device: StringName)
signal bindings_changed
signal settings_changed

const AUDIO_BUSES: Array[StringName] = [&"Master", &"Ambience", &"SFX", &"Voices", &"UI"]
const PROTECTED_ACTIONS: Array[StringName] = [&"pause"]
const ALLOWED_SHARED_PAIRS: Array[Array] = [[&"jump", &"move_up"]]
const REBINDABLE_ACTIONS: Array[StringName] = [
	&"move_left",
	&"move_right",
	&"move_up",
	&"move_down",
	&"jump",
	&"attack",
	&"parry",
	&"pebble_throw",
	&"heal",
	&"consume",
	&"shapeshift",
	&"ability_cast",
	&"slot_1",
	&"slot_2",
	&"toggle_map",
	&"pause",
]
const HUD_SCALE_OPTIONS: Array[float] = [1.0, 1.25, 1.5]

var last_input_device: StringName = &"kbm"

var _settings_path: String = "user://settings.cfg"
var _bus_volumes: Dictionary[StringName, float] = {
	&"Master": 1.0,
	&"Ambience": 1.0,
	&"SFX": 1.0,
	&"Voices": 1.0,
	&"UI": 1.0,
}
var _shake_strength: float = 1.0
var _reduce_flashing: bool = false
var _fullscreen: bool = false
var _vsync: bool = true
var _hud_scale: float = 1.0
var _endings_unlocked: Array[String] = []
var _binding_overrides: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()


func _input(event: InputEvent) -> void:
	var next_dev: StringName = &""
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.is_echo():
			next_dev = &"kbm"
	elif event is InputEventMouseButton:
		var em: InputEventMouseButton = event as InputEventMouseButton
		if em.pressed:
			next_dev = &"kbm"
	elif event is InputEventJoypadButton:
		var ej: InputEventJoypadButton = event as InputEventJoypadButton
		if ej.pressed:
			next_dev = &"gamepad"
	elif event is InputEventJoypadMotion:
		var jm: InputEventJoypadMotion = event as InputEventJoypadMotion
		if absf(jm.axis_value) > 0.35:
			next_dev = &"gamepad"
	if not next_dev.is_empty() and next_dev != last_input_device:
		last_input_device = next_dev
		input_device_changed.emit(last_input_device)


func set_settings_path_override(path: String) -> void:
	_settings_path = "user://settings.cfg" if path.is_empty() else path


func get_settings_path() -> String:
	return _settings_path


func set_bus_volume(bus_name: StringName, val01: float) -> void:
	var clamped: float = clampf(val01, 0.0, 1.0)
	_bus_volumes[bus_name] = clamped
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"set_bus_volume_slider"):
		ad.call(&"set_bus_volume_slider", bus_name, clamped)
	settings_changed.emit()


func get_bus_volume(bus_name: StringName) -> float:
	return float(_bus_volumes.get(bus_name, 1.0))


func set_shake_strength(val: float) -> void:
	_shake_strength = clampf(val, 0.0, 1.0)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.set(&"shake_strength", _shake_strength)
	settings_changed.emit()


func get_shake_strength() -> float:
	return _shake_strength


func set_reduce_flashing(enabled: bool) -> void:
	_reduce_flashing = enabled
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.set(&"reduce_flashing", _reduce_flashing)
	settings_changed.emit()


func get_reduce_flashing() -> bool:
	return _reduce_flashing


func set_fullscreen(enabled: bool) -> void:
	_fullscreen = enabled
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if enabled else DisplayServer.WINDOW_MODE_WINDOWED)
	settings_changed.emit()


func is_fullscreen() -> bool:
	return _fullscreen


func set_vsync(enabled: bool) -> void:
	_vsync = enabled
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if enabled else DisplayServer.VSYNC_DISABLED)
	settings_changed.emit()


func is_vsync() -> bool:
	return _vsync


func set_hud_scale(scale_val: float) -> void:
	var best: float = HUD_SCALE_OPTIONS[0]
	var best_dist: float = absf(scale_val - best)
	for opt: float in HUD_SCALE_OPTIONS:
		var d: float = absf(scale_val - opt)
		if d < best_dist:
			best = opt
			best_dist = d
	_hud_scale = best
	settings_changed.emit()


func get_hud_scale() -> float:
	return _hud_scale


func record_ending_unlocked(ending_id: String) -> void:
	if ending_id.is_empty() or _endings_unlocked.has(ending_id):
		return
	_endings_unlocked.append(ending_id)
	if DisplayServer.get_name() != "headless":
		save_settings()
	settings_changed.emit()


func get_endings_unlocked() -> Array[String]:
	return _endings_unlocked.duplicate()


func apply_deadzone(stick: Vector2, dead: float = 0.2, curve: float = 1.0) -> Vector2:
	if not (dead >= 0.0 and dead < 1.0 and curve > 0.0):
		push_error("SettingsManager.apply_deadzone requires 0 <= dead < 1 and curve > 0.")
		return Vector2.ZERO
	var mag: float = stick.length()
	if mag <= dead:
		return Vector2.ZERO
	var scaled: float = minf((mag - dead) / (1.0 - dead), 1.0)
	return (stick / mag) * pow(scaled, curve)


func get_rebindable_actions() -> Array[StringName]:
	return REBINDABLE_ACTIONS.duplicate()


func is_bindable_event(ev: InputEvent) -> bool:
	if ev is InputEventKey:
		var ek: InputEventKey = ev as InputEventKey
		return ek.pressed and not ek.is_echo() and ek.physical_keycode != KEY_NONE
	if ev is InputEventJoypadButton or ev is InputEventMouseButton:
		return ev.is_pressed() and not ev.is_echo()
	if ev is InputEventJoypadMotion:
		return absf((ev as InputEventJoypadMotion).axis_value) > 0.5
	return false


func rebind_action(action: StringName, captured: InputEvent, allow_swap: bool = false) -> Dictionary:
	if not InputMap.has_action(action):
		return {"ok": false, "conflict_action": &"", "label": "", "error": "Unknown action."}
	if PROTECTED_ACTIONS.has(action):
		return {"ok": false, "conflict_action": &"", "label": "", "error": "Protected action cannot be rebound."}
	if not is_bindable_event(captured):
		return {"ok": false, "conflict_action": &"", "label": "", "error": "Input event is not bindable."}

	var new_ev: InputEvent = _to_binding(captured)
	var new_is_pad: bool = _is_gamepad_event(new_ev)
	var label: String = format_event_label(new_ev)

	var conflict_action: StringName = &""
	var conflict_event: InputEvent = null
	for other: StringName in InputMap.get_actions():
		if other == action or String(other).begins_with("ui_"):
			continue
		if _is_allowed_shared_pair(action, other):
			continue
		for oe: InputEvent in InputMap.action_get_events(other):
			if oe.is_match(new_ev, true):
				conflict_action = other
				conflict_event = oe
				break
		if not conflict_action.is_empty():
			break

	if not conflict_action.is_empty():
		if PROTECTED_ACTIONS.has(conflict_action):
			return {"ok": false, "conflict_action": conflict_action, "label": label, "error": "Cannot steal binding from protected action."}
		if not allow_swap:
			return {"ok": false, "conflict_action": conflict_action, "label": label, "error": "Already bound to %s." % String(conflict_action)}

	var old_same_family: Array[InputEvent] = []
	for old_ev: InputEvent in InputMap.action_get_events(action):
		if _is_gamepad_event(old_ev) == new_is_pad:
			old_same_family.append(old_ev)

	for old_ev: InputEvent in old_same_family:
		InputMap.action_erase_event(action, old_ev)

	if not conflict_action.is_empty() and allow_swap:
		if conflict_event != null:
			InputMap.action_erase_event(conflict_action, conflict_event)
		if not old_same_family.is_empty():
			var swap_ev: InputEvent = old_same_family[0].duplicate() as InputEvent
			if not InputMap.action_has_event(conflict_action, swap_ev):
				InputMap.action_add_event(conflict_action, swap_ev)
		_record_action_override(conflict_action)

	InputMap.action_add_event(action, new_ev)
	_record_action_override(action)
	if DisplayServer.get_name() != "headless":
		save_settings()
	bindings_changed.emit()
	return {"ok": true, "conflict_action": &"", "label": label, "error": ""}


func reset_bindings_to_defaults() -> void:
	InputMap.load_from_project_settings()
	_binding_overrides.clear()
	if DisplayServer.get_name() != "headless":
		save_settings()
	bindings_changed.emit()


func get_action_glyph(action: StringName, device_override: StringName = &"") -> String:
	var dev: StringName = last_input_device if device_override.is_empty() else device_override
	if not InputMap.has_action(action):
		return "?"
	var want_pad: bool = (dev == &"gamepad")
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	for ev: InputEvent in events:
		if _is_gamepad_event(ev) == want_pad:
			return format_event_label(ev)
	if not events.is_empty():
		return format_event_label(events[0])
	return "UNBOUND"


func format_event_label(ev: InputEvent) -> String:
	if ev is InputEventKey:
		var ek: InputEventKey = ev as InputEventKey
		var phys: Key = ek.physical_keycode if ek.physical_keycode != KEY_NONE else ek.keycode
		match phys:
			KEY_ESCAPE: return "ESC"
			KEY_SPACE: return "SPACE"
			KEY_ENTER, KEY_KP_ENTER: return "ENTER"
			KEY_TAB: return "TAB"
			KEY_SHIFT: return "SHIFT"
			KEY_CTRL: return "CTRL"
			KEY_ALT: return "ALT"
			KEY_UP: return "UP"
			KEY_DOWN: return "DOWN"
			KEY_LEFT: return "LEFT"
			KEY_RIGHT: return "RIGHT"
			_:
				if DisplayServer.get_name() != "headless":
					var disp: Key = DisplayServer.keyboard_get_label_from_physical(phys)
					var k_str: String = OS.get_keycode_string(disp if disp != KEY_NONE else phys)
					return k_str.to_upper() if not k_str.is_empty() else ("KEY %d" % int(phys))
				var fallback_str: String = OS.get_keycode_string(phys)
				return fallback_str.to_upper() if not fallback_str.is_empty() else ("KEY %d" % int(phys))
	if ev is InputEventMouseButton:
		match (ev as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT: return "LMB"
			MOUSE_BUTTON_RIGHT: return "RMB"
			MOUSE_BUTTON_MIDDLE: return "MMB"
			MOUSE_BUTTON_XBUTTON1: return "MB4"
			MOUSE_BUTTON_XBUTTON2: return "MB5"
			_: return "MB%d" % int((ev as InputEventMouseButton).button_index)
	if ev is InputEventJoypadButton:
		match (ev as InputEventJoypadButton).button_index:
			JOY_BUTTON_A: return "A"
			JOY_BUTTON_B: return "B"
			JOY_BUTTON_X: return "X"
			JOY_BUTTON_Y: return "Y"
			JOY_BUTTON_BACK: return "BACK"
			JOY_BUTTON_START: return "START"
			JOY_BUTTON_LEFT_STICK: return "LS"
			JOY_BUTTON_RIGHT_STICK: return "RS"
			JOY_BUTTON_LEFT_SHOULDER: return "LB"
			JOY_BUTTON_RIGHT_SHOULDER: return "RB"
			JOY_BUTTON_DPAD_UP: return "D-UP"
			JOY_BUTTON_DPAD_DOWN: return "D-DN"
			JOY_BUTTON_DPAD_LEFT: return "D-L"
			JOY_BUTTON_DPAD_RIGHT: return "D-R"
			_: return "BTN %d" % int((ev as InputEventJoypadButton).button_index)
	if ev is InputEventJoypadMotion:
		var jm: InputEventJoypadMotion = ev as InputEventJoypadMotion
		var pos: bool = jm.axis_value >= 0.0
		match jm.axis:
			JOY_AXIS_LEFT_X: return "LS-R" if pos else "LS-L"
			JOY_AXIS_LEFT_Y: return "LS-D" if pos else "LS-U"
			JOY_AXIS_RIGHT_X: return "RS-R" if pos else "RS-L"
			JOY_AXIS_RIGHT_Y: return "RS-D" if pos else "RS-U"
			JOY_AXIS_TRIGGER_LEFT: return "LT"
			JOY_AXIS_TRIGGER_RIGHT: return "RT"
			_: return "AX%d%s" % [int(jm.axis), "+" if pos else "-"]
	return "?"


func save_settings() -> Error:
	var cfg := ConfigFile.new()
	for bus: StringName in AUDIO_BUSES:
		cfg.set_value("audio", String(bus), get_bus_volume(bus))
	cfg.set_value("access", "shake_strength", _shake_strength)
	cfg.set_value("access", "reduce_flashing", _reduce_flashing)
	cfg.set_value("display", "fullscreen", _fullscreen)
	cfg.set_value("display", "vsync", _vsync)
	cfg.set_value("display", "hud_scale", _hud_scale)
	cfg.set_value("profile", "endings_unlocked", _endings_unlocked)
	for act_key: Variant in _binding_overrides.keys():
		cfg.set_value("bindings", String(act_key), _binding_overrides[act_key])
	return cfg.save(_settings_path)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	var err: Error = cfg.load(_settings_path)
	if err != OK:
		_apply_all_settings()
		return
	for bus: StringName in AUDIO_BUSES:
		_bus_volumes[bus] = clampf(float(cfg.get_value("audio", String(bus), 1.0)), 0.0, 1.0)
	_shake_strength = clampf(float(cfg.get_value("access", "shake_strength", 1.0)), 0.0, 1.0)
	_reduce_flashing = bool(cfg.get_value("access", "reduce_flashing", false))
	_fullscreen = bool(cfg.get_value("display", "fullscreen", false))
	_vsync = bool(cfg.get_value("display", "vsync", true))
	_hud_scale = float(cfg.get_value("display", "hud_scale", 1.0))
	_endings_unlocked.clear()
	var raw_end: Variant = cfg.get_value("profile", "endings_unlocked", [])
	if raw_end is Array:
		for e: Variant in (raw_end as Array):
			var s: String = String(e)
			if not s.is_empty() and not _endings_unlocked.has(s):
				_endings_unlocked.append(s)

	_binding_overrides.clear()
	if cfg.has_section("bindings"):
		for key_s: String in cfg.get_section_keys("bindings"):
			var raw_list: Variant = cfg.get_value("bindings", key_s, [])
			var act := StringName(key_s)
			if not InputMap.has_action(act) or not (raw_list is Array):
				continue
			var rebuilt: Array[InputEvent] = []
			for entry: Variant in (raw_list as Array):
				if entry is Dictionary:
					var ev: InputEvent = _deserialize_event(entry as Dictionary)
					if ev != null:
						rebuilt.append(ev)
			if not rebuilt.is_empty():
				InputMap.action_erase_events(act)
				for ev: InputEvent in rebuilt:
					InputMap.action_add_event(act, ev)
				_binding_overrides[key_s] = raw_list

	_apply_all_settings()
	bindings_changed.emit()


func _apply_all_settings() -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"set_bus_volume_slider"):
		for bus: StringName in AUDIO_BUSES:
			ad.call(&"set_bus_volume_slider", bus, get_bus_volume(bus))
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.set(&"shake_strength", _shake_strength)
		gs.set(&"reduce_flashing", _reduce_flashing)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if _fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if _vsync else DisplayServer.VSYNC_DISABLED)
	settings_changed.emit()


func _to_binding(ev: InputEvent) -> InputEvent:
	if ev is InputEventKey:
		var k := InputEventKey.new()
		k.physical_keycode = (ev as InputEventKey).physical_keycode
		k.keycode = KEY_NONE
		k.device = -1
		return k
	var b: InputEvent = ev.duplicate() as InputEvent
	b.device = -1
	if b is InputEventJoypadMotion:
		var jm: InputEventJoypadMotion = b as InputEventJoypadMotion
		jm.axis_value = signf(jm.axis_value)
	return b


func _is_gamepad_event(ev: InputEvent) -> bool:
	return ev is InputEventJoypadButton or ev is InputEventJoypadMotion


func _is_allowed_shared_pair(a: StringName, b: StringName) -> bool:
	for pair: Array in ALLOWED_SHARED_PAIRS:
		if (pair[0] == a and pair[1] == b) or (pair[0] == b and pair[1] == a):
			return true
	return false


func _record_action_override(action: StringName) -> void:
	var serialized: Array = []
	for ev: InputEvent in InputMap.action_get_events(action):
		var d: Dictionary = _serialize_event(ev)
		if not d.is_empty():
			serialized.append(d)
	_binding_overrides[String(action)] = serialized


func _serialize_event(ev: InputEvent) -> Dictionary:
	if ev is InputEventKey:
		var ek: InputEventKey = ev as InputEventKey
		var phys: int = int(ek.physical_keycode if ek.physical_keycode != KEY_NONE else ek.keycode)
		return {"kind": "key", "physical": phys}
	if ev is InputEventMouseButton:
		return {"kind": "mouse", "button": int((ev as InputEventMouseButton).button_index)}
	if ev is InputEventJoypadButton:
		return {"kind": "joy_btn", "button": int((ev as InputEventJoypadButton).button_index)}
	if ev is InputEventJoypadMotion:
		var jm: InputEventJoypadMotion = ev as InputEventJoypadMotion
		return {"kind": "joy_axis", "axis": int(jm.axis), "dir": 1 if jm.axis_value >= 0.0 else -1}
	return {}


func _deserialize_event(d: Dictionary) -> InputEvent:
	var kind: String = String(d.get("kind", ""))
	match kind:
		"key":
			var k := InputEventKey.new()
			k.physical_keycode = int(d.get("physical", 0)) as Key
			k.keycode = KEY_NONE
			k.device = -1
			return k
		"mouse":
			var mb := InputEventMouseButton.new()
			mb.button_index = int(d.get("button", 1)) as MouseButton
			mb.device = -1
			return mb
		"joy_btn":
			var jb := InputEventJoypadButton.new()
			jb.button_index = int(d.get("button", 0)) as JoyButton
			jb.device = -1
			return jb
		"joy_axis":
			var ja := InputEventJoypadMotion.new()
			ja.axis = int(d.get("axis", 0)) as JoyAxis
			ja.axis_value = 1.0 if int(d.get("dir", 1)) >= 0 else -1.0
			ja.device = -1
			return ja
		_:
			return null
