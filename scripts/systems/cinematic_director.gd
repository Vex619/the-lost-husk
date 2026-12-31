class_name CinematicDirector
extends Node
## Delta-timed, zero-coroutine in-engine camera takeover director for grand vista
## and boss-intro moments. Guarantees full state restoration on finish, skip, or exit.

signal moment_started(moment_id: StringName)
signal moment_finished(moment_id: StringName, skipped: bool)

const LETTERBOX_SLIDE_SEC: float = 0.42
const SKIP_HOLD_SEC: float = 0.55
const HUD_FADE_SEC: float = 0.35
const TITLE_FADE_IN_SEC: float = 0.42
const TITLE_FADE_OUT_SEC: float = 0.48
const POST_MOMENT_GRACE_SEC: float = 0.45
const COL_VOID := Color("#040305")
const COL_BONE := Color("#D8E4DE")
const COL_KICKER := Color("#A8B8B2")

var _room: Node = null
var _active: bool = false
var _moment_id: StringName = &""
var _elapsed: float = 0.0
var _duration: float = 3.5
var _return_duration: float = 0.55
var _letterbox_ratio: float = 0.105
var _hide_hud: bool = true
var _suppress_distortion: bool = true
var _skippable: bool = true
var _skip_hold: float = 0.0
var _saved_drain_paused: bool = false
var _has_audio_cue: bool = false
var _base_zoom: Vector2 = Vector2(0.85, 0.85)
var _keyframes: Array[Dictionary] = []
var _beats: Array[Dictionary] = []
var _beats_fired: Array[bool] = []
var _frozen_actors: Array[Dictionary] = []
var _title_start: float = 0.65
var _title_end: float = 2.85

var _layer: CanvasLayer = null
var _top_bar: ColorRect = null
var _bot_bar: ColorRect = null
var _card_root: Control = null
var _kicker_lbl: Label = null
var _title_lbl: Label = null
var _skip_lbl: Label = null
var _serif_font: Font = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_ensure_overlay()


func _exit_tree() -> void:
	if _active:
		_restore_state(false, false)


func setup(room_node: Node) -> void:
	_room = room_node
	_ensure_overlay()


func is_playing() -> bool:
	return _active


func get_active_moment_id() -> StringName:
	return _moment_id


func get_elapsed() -> float:
	return _elapsed


func play_moment(spec: Dictionary) -> bool:
	if _active or _room == null or not is_inside_tree() or get_tree().paused:
		return false
	var id: StringName = StringName(spec.get("id", &""))
	if id.is_empty():
		return false
	var force_play: bool = bool(spec.get("force", false))
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		if not force_play and bool(gs.get(&"cinematics_suppressed")):
			return false
		if not force_play and bool(gs.call(&"is_cinematic_seen", id)):
			return false

	_ensure_overlay()
	_active = true
	_moment_id = id
	_elapsed = 0.0
	_skip_hold = 0.0
	_duration = maxf(float(spec.get("duration", 3.5)), 0.25)
	_return_duration = clampf(float(spec.get("return_duration", 0.55)), 0.0, _duration * 0.5)
	_letterbox_ratio = clampf(float(spec.get("letterbox_ratio", 0.105)), 0.0, 0.22)
	_hide_hud = bool(spec.get("hide_hud", true))
	_suppress_distortion = bool(spec.get("suppress_distortion", true))
	_skippable = bool(spec.get("skippable", true))
	_title_start = maxf(float(spec.get("title_start", 0.65)), 0.0)
	_title_end = clampf(float(spec.get("title_end", _duration - 0.65)), _title_start + 0.1, _duration)

	var player: Node = _get_player()
	if player != null:
		_saved_drain_paused = bool(player.get(&"sanity_drain_paused"))
		player.set(&"sanity_drain_paused", true)
		var cam: Camera2D = player.get_node_or_null("Camera2D") as Camera2D
		if cam != null:
			_base_zoom = cam.zoom
	else:
		_saved_drain_paused = false

	_keyframes.clear()
	var raw_kfs: Variant = spec.get("keyframes", [])
	if raw_kfs is Array:
		for item: Variant in (raw_kfs as Array):
			if item is Dictionary:
				_keyframes.append(item as Dictionary)
	_keyframes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("t", 0.0)) < float(b.get("t", 0.0))
	)

	_beats.clear()
	_beats_fired.clear()
	var raw_beats: Variant = spec.get("beats", [])
	if raw_beats is Array:
		for b: Variant in (raw_beats as Array):
			if b is Dictionary:
				_beats.append(b as Dictionary)
				_beats_fired.append(false)

	var exempt: Array = spec.get("exempt_actors", []) as Array if spec.get("exempt_actors", []) is Array else []
	if bool(spec.get("freeze_enemies", true)):
		_freeze_room_actors(exempt)

	if gs != null:
		gs.call(&"set_cinematic_active", true, id)

	var kicker_text: String = String(spec.get("kicker", ""))
	var title_text: String = String(spec.get("title", ""))
	if _kicker_lbl != null:
		_kicker_lbl.text = kicker_text
		_kicker_lbl.visible = not kicker_text.is_empty()
	if _title_lbl != null:
		_title_lbl.text = title_text
		_title_lbl.visible = not title_text.is_empty()
	if _card_root != null:
		_card_root.visible = (not kicker_text.is_empty()) or (not title_text.is_empty())
		_card_root.modulate.a = 0.0
	if _skip_lbl != null:
		_skip_lbl.modulate.a = 0.0
		_skip_lbl.visible = _skippable
	if _layer != null:
		_layer.visible = true

	var cue: StringName = StringName(spec.get("audio_cue", &""))
	_has_audio_cue = false
	if not cue.is_empty():
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null and ad.has_method(&"play_moment_cue"):
			ad.call(&"play_moment_cue", cue)
			_has_audio_cue = true

	_apply_frame(0.0)
	moment_started.emit(id)
	return true


func cancel_moment(mark_seen: bool = false) -> void:
	if not _active:
		return
	var id: StringName = _moment_id
	_restore_state(mark_seen, true)
	moment_finished.emit(id, true)


func _process(delta: float) -> void:
	if not _active:
		return
	if _skippable and _is_skip_held():
		_skip_hold = minf(SKIP_HOLD_SEC, _skip_hold + delta)
		if _skip_lbl != null:
			_skip_lbl.modulate.a = clampf(_skip_hold / 0.16, 0.0, 0.72)
		if _skip_hold >= SKIP_HOLD_SEC:
			var skipped_id: StringName = _moment_id
			_restore_state(true, true)
			moment_finished.emit(skipped_id, true)
			return
	else:
		_skip_hold = maxf(0.0, _skip_hold - delta * 2.5)
		if _skip_lbl != null:
			_skip_lbl.modulate.a = clampf(_skip_hold / 0.16, 0.0, 0.72)

	_elapsed += delta
	_fire_due_beats()
	if _elapsed >= _duration:
		var done_id: StringName = _moment_id
		_restore_state(true, true)
		moment_finished.emit(done_id, false)
		return
	_apply_frame(_elapsed)


func _apply_frame(t: float) -> void:
	var bar_in: float = _smoothstep(clampf(t / maxf(LETTERBOX_SLIDE_SEC, 0.001), 0.0, 1.0))
	var bar_out: float = _smoothstep(clampf((_duration - t) / maxf(LETTERBOX_SLIDE_SEC, 0.001), 0.0, 1.0))
	var bar_frac: float = _letterbox_ratio * minf(bar_in, bar_out)
	if _top_bar != null:
		_top_bar.anchor_bottom = bar_frac
	if _bot_bar != null:
		_bot_bar.anchor_top = 1.0 - bar_frac

	if _hide_hud and _room != null and _room.has_method(&"set_hud_cinematic_alpha"):
		var hud_out: float = clampf(t / maxf(HUD_FADE_SEC, 0.001), 0.0, 1.0)
		var hud_in: float = clampf((_duration - t) / maxf(HUD_FADE_SEC, 0.001), 0.0, 1.0)
		var hud_alpha: float = 1.0 - minf(hud_out, hud_in)
		_room.call(&"set_hud_cinematic_alpha", hud_alpha)

	if _card_root != null and _card_root.visible:
		var card_a: float = 0.0
		if t >= _title_start and t <= _title_end:
			var a_in: float = clampf((t - _title_start) / maxf(TITLE_FADE_IN_SEC, 0.001), 0.0, 1.0)
			var a_out: float = clampf((_title_end - t) / maxf(TITLE_FADE_OUT_SEC, 0.001), 0.0, 1.0)
			card_a = _smoothstep(minf(a_in, a_out))
		_card_root.modulate.a = card_a

	if _room == null or not _room.has_method(&"set_cinematic_camera"):
		return
	var cam_state: Dictionary = _sample_keyframes(t)
	var cam_pos: Vector2 = cam_state["pos"] as Vector2
	var cam_zoom_f: float = float(cam_state["zoom"])
	var ret_start: float = _duration - _return_duration
	if _return_duration > 0.001 and t > ret_start and _room.has_method(&"get_player_follow_world_pos"):
		var u: float = _smoothstep(clampf((t - ret_start) / _return_duration, 0.0, 1.0))
		var follow_pos: Vector2 = _room.call(&"get_player_follow_world_pos") as Vector2
		cam_pos = cam_pos.lerp(follow_pos, u)
		cam_zoom_f = lerpf(cam_zoom_f, _base_zoom.x, u)
	_room.call(&"set_cinematic_camera", true, cam_pos, Vector2(cam_zoom_f, cam_zoom_f), _suppress_distortion)


func _sample_keyframes(t: float) -> Dictionary:
	var fallback_pos: Vector2 = _room.call(&"get_player_follow_world_pos") as Vector2 if (_room != null and _room.has_method(&"get_player_follow_world_pos")) else Vector2.ZERO
	if _keyframes.is_empty():
		return {"pos": fallback_pos, "zoom": _base_zoom.x}
	if t <= float(_keyframes[0].get("t", 0.0)) or _keyframes.size() == 1:
		return {
			"pos": _keyframes[0].get("pos", fallback_pos),
			"zoom": float(_keyframes[0].get("zoom", _base_zoom.x)),
		}
	for i: int in range(_keyframes.size() - 1):
		var k0: Dictionary = _keyframes[i]
		var k1: Dictionary = _keyframes[i + 1]
		var t0: float = float(k0.get("t", 0.0))
		var t1: float = float(k1.get("t", t0))
		if t <= t1:
			var span: float = maxf(t1 - t0, 0.0001)
			var u: float = _apply_ease(clampf((t - t0) / span, 0.0, 1.0), StringName(k1.get("ease", &"smoothstep")))
			var p0: Vector2 = k0.get("pos", fallback_pos) as Vector2
			var p1: Vector2 = k1.get("pos", p0) as Vector2
			var z0: float = float(k0.get("zoom", _base_zoom.x))
			var z1: float = float(k1.get("zoom", z0))
			return {"pos": p0.lerp(p1, u), "zoom": lerpf(z0, z1, u)}
	var last_kf: Dictionary = _keyframes[_keyframes.size() - 1]
	return {
		"pos": last_kf.get("pos", fallback_pos),
		"zoom": float(last_kf.get("zoom", _base_zoom.x)),
	}


func _fire_due_beats() -> void:
	for i: int in range(_beats.size()):
		if _beats_fired[i]:
			continue
		var beat: Dictionary = _beats[i]
		if _elapsed < float(beat.get("t", 0.0)):
			continue
		_beats_fired[i] = true
		var kind: StringName = StringName(beat.get("kind", &""))
		match kind:
			&"shake":
				if _room != null and _room.has_method(&"add_trauma"):
					_room.call(&"add_trauma", float(beat.get("amount", 0.45)), beat.get("dir", Vector2.ZERO))
			&"flash":
				if _room != null and _room.has_method(&"trigger_impact"):
					_room.call(
						&"trigger_impact",
						beat.get("pos", Vector2.ZERO),
						float(beat.get("ring", 0.0)),
						float(beat.get("aberration", 0.0)),
						float(beat.get("flash", 0.18)),
						float(beat.get("shake_px", 0.0)),
						0.0
					)
			&"sfx":
				var ad: Node = get_node_or_null("/root/AudioDirector")
				var sfx_id: StringName = StringName(beat.get("sfx", &""))
				if ad != null and not sfx_id.is_empty():
					ad.call(&"play_sfx", sfx_id, float(beat.get("db", -6.0)), float(beat.get("pitch_var", 0.03)))
			&"lightning":
				var atmo: Node = _room.get_node_or_null("BunkerAtmosphere") if _room != null else null
				if atmo != null:
					if atmo.has_method(&"trigger_ambient_lightning_now"):
						atmo.call(&"trigger_ambient_lightning_now")
					if (beat.has("flash_pos") or beat.has("intensity")) and atmo.has_method(&"inject_flash_light"):
						atmo.call(
							&"inject_flash_light",
							beat.get("flash_pos", Vector2(640.0, 260.0)),
							float(beat.get("intensity", 0.85)),
							float(beat.get("radius", 520.0)),
							beat.get("color", Color(0.85, 0.94, 0.92, 1.0)),
							float(beat.get("decay", 4.5))
						)
			&"callback":
				var cb_val: Variant = beat.get("callable", null)
				if cb_val is Callable and (cb_val as Callable).is_valid():
					(cb_val as Callable).call()


func _restore_state(mark_seen: bool, stop_audio: bool) -> void:
	var finished_id: StringName = _moment_id
	_active = false
	_moment_id = &""
	_elapsed = 0.0
	_skip_hold = 0.0

	if _has_audio_cue and stop_audio:
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null and ad.has_method(&"stop_moment_cue"):
			ad.call(&"stop_moment_cue")
	_has_audio_cue = false

	if _top_bar != null:
		_top_bar.anchor_bottom = 0.0
	if _bot_bar != null:
		_bot_bar.anchor_top = 1.0
	if _card_root != null:
		_card_root.visible = false
		_card_root.modulate.a = 0.0
	if _skip_lbl != null:
		_skip_lbl.modulate.a = 0.0
		_skip_lbl.visible = false
	if _layer != null:
		_layer.visible = false

	if _room != null:
		if _room.has_method(&"set_hud_cinematic_alpha"):
			_room.call(&"set_hud_cinematic_alpha", 1.0)
		if _room.has_method(&"set_cinematic_camera"):
			_room.call(&"set_cinematic_camera", false)

	var player: Node = _get_player()
	if player != null:
		player.set(&"sanity_drain_paused", _saved_drain_paused)
		if player.has_method(&"grant_cinematic_grace"):
			player.call(&"grant_cinematic_grace", POST_MOMENT_GRACE_SEC)

	for entry: Dictionary in _frozen_actors:
		var n_val: Variant = entry.get("node", null)
		if is_instance_valid(n_val) and n_val is Node:
			var n: Node = n_val as Node
			n.set_process(bool(entry.get("proc", true)))
			n.set_physics_process(bool(entry.get("phys", true)))
	_frozen_actors.clear()

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		if mark_seen and not finished_id.is_empty():
			gs.call(&"mark_cinematic_seen", finished_id)
		gs.call(&"set_cinematic_active", false)


func _freeze_room_actors(exempt_actors: Array) -> void:
	_frozen_actors.clear()
	if _room == null:
		return
	var player: Node = _get_player()
	for child: Node in _room.get_children():
		if child == player or not (child is CharacterBody2D) or exempt_actors.has(child):
			continue
		_frozen_actors.append({
			"node": child,
			"proc": child.is_processing(),
			"phys": child.is_physics_processing(),
		})
		child.set_process(false)
		child.set_physics_process(false)
	if _room.has_method(&"get_phantom_director"):
		var pd: Node = _room.call(&"get_phantom_director") as Node
		if pd != null and pd.has_method(&"get_active_phantom"):
			var ph_val: Variant = pd.call(&"get_active_phantom")
			if is_instance_valid(ph_val) and ph_val is Node and not exempt_actors.has(ph_val):
				var ph: Node = ph_val as Node
				_frozen_actors.append({
					"node": ph,
					"proc": ph.is_processing(),
					"phys": ph.is_physics_processing(),
				})
				ph.set_process(false)
				ph.set_physics_process(false)


func _is_skip_held() -> bool:
	return (
		Input.is_action_pressed(&"jump")
		or Input.is_action_pressed(&"ui_accept")
		or Input.is_action_pressed(&"ui_cancel")
	)


func _get_player() -> Node:
	if _room == null:
		return null
	var p: Variant = _room.get(&"player")
	return p as Node if (is_instance_valid(p) and p is Node) else null


func _apply_ease(u: float, ease_name: StringName) -> float:
	match ease_name:
		&"linear":
			return u
		&"ease_out":
			var inv: float = 1.0 - u
			return 1.0 - inv * inv * inv
		&"ease_in_out":
			return u * u * (3.0 - 2.0 * u)
		_:
			return _smoothstep(u)


func _smoothstep(u: float) -> float:
	var c: float = clampf(u, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


func _ensure_overlay() -> void:
	if _layer != null:
		return
	_serif_font = _build_serif_font()

	_layer = CanvasLayer.new()
	_layer.name = &"CinematicLayer"
	_layer.layer = 14
	_layer.visible = false
	add_child(_layer)

	_top_bar = ColorRect.new()
	_top_bar.name = &"LetterboxTop"
	_top_bar.color = COL_VOID
	_top_bar.anchor_left = 0.0
	_top_bar.anchor_right = 1.0
	_top_bar.anchor_top = 0.0
	_top_bar.anchor_bottom = 0.0
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_top_bar)

	_bot_bar = ColorRect.new()
	_bot_bar.name = &"LetterboxBottom"
	_bot_bar.color = COL_VOID
	_bot_bar.anchor_left = 0.0
	_bot_bar.anchor_right = 1.0
	_bot_bar.anchor_top = 1.0
	_bot_bar.anchor_bottom = 1.0
	_bot_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_bot_bar)

	_card_root = Control.new()
	_card_root.name = &"RevealCard"
	_card_root.anchor_left = 0.0
	_card_root.anchor_right = 1.0
	_card_root.anchor_top = 0.16
	_card_root.anchor_bottom = 0.38
	_card_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_root.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_card_root.visible = false
	_layer.add_child(_card_root)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override(&"separation", 6)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_root.add_child(vbox)

	_kicker_lbl = Label.new()
	_kicker_lbl.name = &"RevealKicker"
	_kicker_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_kicker_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_kicker_lbl.add_theme_font_override(&"font", _serif_font)
	_kicker_lbl.add_theme_font_size_override(&"font_size", 16)
	_kicker_lbl.add_theme_color_override(&"font_color", COL_KICKER)
	_kicker_lbl.add_theme_color_override(&"font_outline_color", COL_VOID)
	_kicker_lbl.add_theme_constant_override(&"outline_size", 4)
	vbox.add_child(_kicker_lbl)

	_title_lbl = Label.new()
	_title_lbl.name = &"RevealTitle"
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_lbl.add_theme_font_override(&"font", _serif_font)
	_title_lbl.add_theme_font_size_override(&"font_size", 44)
	_title_lbl.add_theme_color_override(&"font_color", COL_BONE)
	_title_lbl.add_theme_color_override(&"font_outline_color", COL_VOID)
	_title_lbl.add_theme_constant_override(&"outline_size", 6)
	vbox.add_child(_title_lbl)

	_skip_lbl = Label.new()
	_skip_lbl.name = &"SkipHint"
	_skip_lbl.text = "HOLD TO SKIP"
	_skip_lbl.anchor_left = 0.78
	_skip_lbl.anchor_right = 0.97
	_skip_lbl.anchor_top = 0.90
	_skip_lbl.anchor_bottom = 0.96
	_skip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_skip_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_skip_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_skip_lbl.add_theme_font_override(&"font", _serif_font)
	_skip_lbl.add_theme_font_size_override(&"font_size", 13)
	_skip_lbl.add_theme_color_override(&"font_color", COL_KICKER)
	_skip_lbl.add_theme_color_override(&"font_outline_color", COL_VOID)
	_skip_lbl.add_theme_constant_override(&"outline_size", 3)
	_skip_lbl.modulate.a = 0.0
	_skip_lbl.visible = false
	_layer.add_child(_skip_lbl)


func _build_serif_font() -> Font:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Noto Serif SemiCondensed", "Noto Serif", "Georgia", "DejaVu Serif", "serif"])
	sf.font_weight = 700
	sf.allow_system_fallback = true
	return sf
