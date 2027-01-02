class_name TrailerCaptureDirector
extends Node

## Zero-overhead dormant autoload for offline Godot 4.7 Movie Maker trailer capture.
## When --trailer-capture is absent from OS.get_cmdline_user_args(), disables all processing
## immediately in _ready() with zero runtime, visual, input, or audio overhead.

const CAM_2D_SCRIPT: Script = preload("res://addons/trailer_capture/cinematic_cam_2d.gd")
const CAM_3D_SCRIPT: Script = preload("res://addons/trailer_capture/cinematic_cam_3d.gd")
const REPLAY_SCRIPT: Script = preload("res://addons/trailer_capture/input_replay_recorder.gd")

const DEFAULT_HUD_EXCLUSIONS: PackedStringArray = [
	"dither",
	"shader",
	"post",
	"ign",
	"fog",
	"vignette",
	"sanity",
	"x_dim",
	"xdim",
	"hallucination",
	"letterbox",
	"horizon",
	"grain",
	"grade",
	"bloom",
	"atmosphere",
	"world",
	"background",
	"parallax",
]

var _active: bool = false
var _shot_name: String = "shot"
var _out_dir: String = ""
var _fps: int = 60
var _target_frames: int = 180
var _hide_hud: bool = false
var _plus_ultra: bool = false
var _dimension: String = ""
var _cam_mode: String = "game"
var _cam_spec_path: String = ""
var _record_replay_path: String = ""
var _play_replay_path: String = ""
var _solo_bus_arg: String = ""
var _seed_value: int = 1337
var _hud_exclusions: PackedStringArray = []
var _world_hide_patterns: PackedStringArray = []
var _hud_keep_patterns: PackedStringArray = []
var _mute_buses: PackedStringArray = []
var _config_path: String = ""
var _take_spec_path: String = ""
var _config_data: Dictionary = {}
var _take_spec: Dictionary = {}
var _dread_clamp: Dictionary = {}
var _timed_events_by_frame: Dictionary = {}
var _setup_applied: bool = false
var _keep_player_alive: bool = false
var _hide_xdim_anchor: bool = true
var _xdim_instant: bool = false

var _render_frame: int = 0
var _physics_frame: int = 0
var _stems_flushed: bool = false
var _plus_ultra_applied: bool = false
var _dimension_applied: bool = false
var _camera_configured: bool = false
var _last_scene_id: int = 0

var _bus_recorders: Array[Dictionary] = []
var _solo_unmuted_buses: Dictionary = {}
var _cam_2d: Camera2D = null
var _cam_3d: Camera3D = null
var _replay: Node = null


func _ready() -> void:
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	if not _has_flag(user_args, "--trailer-capture"):
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		return
	_activate(user_args)


func _activate(user_args: PackedStringArray) -> void:
	_active = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -100
	process_priority = 100

	_shot_name = _get_arg_value(user_args, "--shot", "shot")
	_out_dir = _get_arg_value(user_args, "--out", "")
	_fps = maxi(1, int(_get_arg_value(user_args, "--fps", "60")))
	_target_frames = maxi(3, int(_get_arg_value(user_args, "--frames", "180")))
	_hide_hud = _has_flag(user_args, "--hide-hud")
	_plus_ultra = _has_flag(user_args, "--plus-ultra")
	_dimension = _get_arg_value(user_args, "--dimension", "").to_lower()
	_cam_mode = _get_arg_value(user_args, "--cam-mode", "game").to_lower()
	_cam_spec_path = _get_arg_value(user_args, "--cam-spec", "")
	_record_replay_path = _get_arg_value(user_args, "--record-replay", "")
	_play_replay_path = _get_arg_value(user_args, "--play-replay", "")
	_solo_bus_arg = _get_arg_value(user_args, "--solo-bus", "")
	_seed_value = int(_get_arg_value(user_args, "--seed", "1337"))
	_config_path = _get_arg_value(user_args, "--config", OS.get_environment("TRAILER_CAPTURE_CONFIG"))
	_take_spec_path = _get_arg_value(user_args, "--take-spec", OS.get_environment("TRAILER_TAKE_SPEC"))

	_hud_exclusions = DEFAULT_HUD_EXCLUSIONS.duplicate()
	var extra_excl: String = _get_arg_value(user_args, "--hud-exclude", "")
	if not extra_excl.is_empty():
		for tok: String in extra_excl.split(",", false):
			var clean: String = tok.strip_edges().to_lower()
			if not clean.is_empty():
				_hud_exclusions.append(clean)

	_load_config_and_take_spec()

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		var suppress_cin: bool = bool(_take_spec.get("suppress_cinematics", true))
		gs.set(&"cinematics_suppressed", suppress_cin)

	if not _out_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(_out_dir)

	seed(_seed_value)
	print("[TrailerCapture] Active: shot=%s fps=%d frames=%d hide_hud=%s plus_ultra=%s cam=%s dim=%s solo=%s" % [
		_shot_name,
		_fps,
		_target_frames,
		str(_hide_hud),
		str(_plus_ultra),
		_cam_mode,
		_dimension if not _dimension.is_empty() else "none",
		_solo_bus_arg if not _solo_bus_arg.is_empty() else "none",
	])

	_setup_replay()
	_setup_audio_capture()

	if _hide_hud:
		if not get_tree().node_added.is_connected(_on_tree_node_added):
			get_tree().node_added.connect(_on_tree_node_added)
		_apply_hud_hiding()

	set_process(true)
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	if not _active:
		return
	var cur_scene: Node = get_tree().current_scene
	if cur_scene != null:
		var scene_id: int = cur_scene.get_instance_id()
		if scene_id != _last_scene_id:
			_last_scene_id = scene_id
			_plus_ultra_applied = false
			_dimension_applied = false
			_camera_configured = false
			_setup_applied = false
		if not _setup_applied:
			_apply_take_setup()
		if not _dimension.is_empty() and not _dimension_applied:
			_apply_dimension_hook()
		if _hide_hud and (_physics_frame <= 5 or (_physics_frame % 15 == 0)):
			_apply_hud_hiding()
			_apply_world_prompt_hiding()
		if not _camera_configured:
			_configure_camera()
	if _keep_player_alive:
		_enforce_keep_player_alive()
	_fire_timed_events_for_frame(_physics_frame)
	if _replay != null and _replay.has_method("step_frame"):
		_replay.call("step_frame", _physics_frame)
	if _cam_mode == "dolly" and _cam_2d != null and is_instance_valid(_cam_2d):
		_cam_2d.call("apply_at_frame", _physics_frame, _fps)
	_physics_frame += 1


func _process(_delta: float) -> void:
	if not _active:
		return

	var cur_scene: Node = get_tree().current_scene
	var scene_id: int = cur_scene.get_instance_id() if cur_scene != null else 0
	if scene_id != 0 and scene_id != _last_scene_id:
		_last_scene_id = scene_id
		_plus_ultra_applied = false
		_dimension_applied = false
		_camera_configured = false
		_setup_applied = false
		if _hide_hud:
			_apply_hud_hiding()
			_apply_world_prompt_hiding()

	if not _setup_applied and cur_scene != null:
		_apply_take_setup()

	if not _solo_bus_arg.is_empty():
		_enforce_solo_bus_mask()
	elif not _mute_buses.is_empty():
		_enforce_muted_buses()

	if _plus_ultra and (_render_frame <= 5 or not _plus_ultra_applied):
		_apply_plus_ultra()

	if not _dimension.is_empty() and not _dimension_applied and _render_frame >= 0:
		_apply_dimension_hook()

	if _hide_hud and (_render_frame <= 5 or (_render_frame % 15 == 0)):
		_apply_hud_hiding()
		_apply_world_prompt_hiding()

	if not _camera_configured and _render_frame >= 0:
		_configure_camera()

	if _cam_mode == "dolly":
		if _cam_3d != null and is_instance_valid(_cam_3d):
			_cam_3d.call("apply_at_frame", _render_frame, _fps)
		elif _cam_2d != null and is_instance_valid(_cam_2d):
			_cam_2d.call("apply_at_frame", _render_frame, _fps)
			if _render_frame <= 1:
				_cam_2d.reset_physics_interpolation()

	if not _dread_clamp.is_empty() or _hide_xdim_anchor:
		_apply_dread_clamp_and_xdim_polish()

	var flush_frame: int = maxi(1, _target_frames - 2)
	if not _stems_flushed and _render_frame >= flush_frame:
		_flush_outputs()

	_render_frame += 1


func _exit_tree() -> void:
	if not _active:
		return
	if not _stems_flushed:
		_flush_outputs()
	_cleanup_audio_effects()
	if _replay != null and is_instance_valid(_replay) and _replay.has_method("flush_and_stop"):
		_replay.call("flush_and_stop")


func _setup_replay() -> void:
	if _record_replay_path.is_empty() and _play_replay_path.is_empty():
		return
	_replay = REPLAY_SCRIPT.new() as Node
	_replay.name = "TrailerInputReplay"
	add_child(_replay)
	if not _play_replay_path.is_empty():
		_replay.call("start_playback", _play_replay_path, _seed_value)
	elif not _record_replay_path.is_empty():
		_replay.call("start_recording", _record_replay_path, _seed_value, _fps)


func _setup_audio_capture() -> void:
	_bus_recorders.clear()
	_solo_unmuted_buses.clear()
	var bus_count: int = AudioServer.bus_count
	if bus_count <= 0:
		push_warning("[TrailerCapture] AudioServer reports 0 buses; skipping stem capture.")
		return

	var buses_manifest: Array[Dictionary] = []
	for bus_idx: int in range(bus_count):
		var bname: String = AudioServer.get_bus_name(bus_idx)
		var bslug: String = _slugify(bname)
		var bsend: String = String(AudioServer.get_bus_send(bus_idx))
		var stem_path: String = ""
		if not _out_dir.is_empty():
			stem_path = _out_dir.path_join("%s_stem_%s.wav" % [_shot_name, bslug])
		buses_manifest.append({
			"index": bus_idx,
			"name": bname,
			"slug": bslug,
			"send": bsend,
			"stem_path": stem_path,
		})

	if not _solo_bus_arg.is_empty():
		_configure_solo_bus(_solo_bus_arg)
	else:
		for bus_info: Dictionary in buses_manifest:
			var bus_idx: int = int(bus_info["index"])
			var rec: AudioEffectRecord = AudioEffectRecord.new()
			AudioServer.add_bus_effect(bus_idx, rec)
			var eff_idx: int = AudioServer.get_bus_effect_count(bus_idx) - 1
			var attached: AudioEffectRecord = AudioServer.get_bus_effect(bus_idx, eff_idx) as AudioEffectRecord
			if attached != null:
				attached.set_recording_active(true)
				_bus_recorders.append({
					"bus_idx": bus_idx,
					"bus_name": str(bus_info["name"]),
					"bus_slug": str(bus_info["slug"]),
					"effect": attached,
					"stem_path": str(bus_info["stem_path"]),
				})

	if _solo_bus_arg.is_empty() and not _out_dir.is_empty():
		var meta_path: String = _out_dir.path_join("%s_buses.json" % _shot_name)
		var f: FileAccess = FileAccess.open(meta_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({
				"shot": _shot_name,
				"bus_count": bus_count,
				"buses": buses_manifest,
			}, "  "))
			f.close()


func _configure_solo_bus(target_arg: String) -> void:
	var bus_count: int = AudioServer.bus_count
	var target_lower: String = target_arg.to_lower()
	var target_slug: String = _slugify(target_arg)
	var target_idx: int = -1
	for i: int in range(bus_count):
		var bname: String = AudioServer.get_bus_name(i)
		if bname.to_lower() == target_lower or _slugify(bname) == target_slug:
			target_idx = i
			break

	if target_idx == -1:
		push_warning("[TrailerCapture] --solo-bus=%s not found in AudioServer; leaving mix unchanged." % target_arg)
		return

	if target_idx == 0:
		for i: int in range(bus_count):
			_solo_unmuted_buses[i] = true
		return

	# Keep target bus + its downstream send chain up to Master unmuted; mute all sibling buses.
	_solo_unmuted_buses[target_idx] = true
	var cur: int = target_idx
	var guard: int = 0
	while cur > 0 and guard < bus_count + 2:
		var send_name: StringName = AudioServer.get_bus_send(cur)
		var next_idx: int = AudioServer.get_bus_index(send_name)
		if next_idx < 0:
			next_idx = 0
		_solo_unmuted_buses[next_idx] = true
		cur = next_idx
		guard += 1
	_solo_unmuted_buses[0] = true

	# Also keep upstream buses that directly send into target_idx (for submix buses like AmbienceDuck).
	var target_name: StringName = StringName(AudioServer.get_bus_name(target_idx))
	for i: int in range(1, bus_count):
		if AudioServer.get_bus_send(i) == target_name:
			_solo_unmuted_buses[i] = true

	_enforce_solo_bus_mask()
	print("[TrailerCapture] Solo bus armed: %s (idx=%d, unmuted=%s)" % [
		AudioServer.get_bus_name(target_idx), target_idx, str(_solo_unmuted_buses.keys())
	])


func _enforce_solo_bus_mask() -> void:
	if _solo_unmuted_buses.is_empty():
		return
	var bus_count: int = AudioServer.bus_count
	for i: int in range(bus_count):
		AudioServer.set_bus_solo(i, false)
		AudioServer.set_bus_mute(i, not _solo_unmuted_buses.has(i))


func _flush_outputs() -> void:
	_stems_flushed = true
	if _replay != null and is_instance_valid(_replay) and _replay.has_method("flush_and_stop"):
		_replay.call("flush_and_stop")

	if _bus_recorders.is_empty() or _out_dir.is_empty():
		return

	var saved_count: int = 0
	for entry: Dictionary in _bus_recorders:
		var rec: AudioEffectRecord = entry["effect"] as AudioEffectRecord
		var stem_path: String = str(entry["stem_path"])
		var bus_name: String = str(entry["bus_name"])
		if rec == null:
			continue
		rec.set_recording_active(false)
		var wav: AudioStreamWAV = rec.get_recording()
		if wav == null:
			print("[TrailerCapture] Stem %s returned null recording (silent/unused bus)" % bus_name)
			continue
		var err: Error = wav.save_to_wav(stem_path)
		if err != OK:
			push_warning("[TrailerCapture] Failed to save stem %s to %s (err=%d)" % [bus_name, stem_path, int(err)])
		else:
			saved_count += 1
	print("[TrailerCapture] Flushed %d/%d AudioServer stem WAVs at render frame %d" % [
		saved_count, _bus_recorders.size(), _render_frame
	])


func _cleanup_audio_effects() -> void:
	for entry: Dictionary in _bus_recorders:
		var bus_idx: int = int(entry["bus_idx"])
		var rec: AudioEffectRecord = entry["effect"] as AudioEffectRecord
		if rec == null or bus_idx < 0 or bus_idx >= AudioServer.bus_count:
			continue
		for eff_i: int in range(AudioServer.get_bus_effect_count(bus_idx) - 1, -1, -1):
			if AudioServer.get_bus_effect(bus_idx, eff_i) == rec:
				AudioServer.remove_bus_effect(bus_idx, eff_i)
				break
	_bus_recorders.clear()


func _apply_plus_ultra() -> void:
	var rigs: Array[Node] = get_tree().get_nodes_in_group("environment_rig")
	if not rigs.is_empty():
		var rig: Node = rigs[0]
		if rig != null and is_instance_valid(rig) and rig.has_method("apply_graphics_mode"):
			var current_mode: int = -1
			if rig.has_method("get_graphics_mode"):
				current_mode = int(rig.call("get_graphics_mode"))
			if current_mode != 1:
				rig.call("apply_graphics_mode", 1)
				print("[TrailerCapture] Activated Plus Ultra Cinema via environment_rig (frame=%d)" % _render_frame)
			_plus_ultra_applied = true
			return

	# Generic 3D fallback when no project-specific environment_rig exists.
	var vp: Viewport = get_viewport()
	if vp != null and vp.get_camera_3d() != null:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = 1.0
		vp.use_taa = true
		vp.msaa_3d = Viewport.MSAA_2X
		RenderingServer.directional_shadow_atlas_set_size(4096, true)
		print("[TrailerCapture] Applied generic 3D Plus Ultra viewport overrides (frame=%d)" % _render_frame)
		_plus_ultra_applied = true
	elif _render_frame >= 2:
		_plus_ultra_applied = true


func _apply_dimension_hook() -> void:
	_dimension_applied = true
	var want_x: bool = (_dimension == "x" or _dimension == "x_dim" or _dimension == "x-dimension")
	var want_light: bool = (_dimension == "light" or _dimension == "normal")
	if not want_x and not want_light:
		print("[TrailerCapture] --dimension=%s unrecognized (expected light|x); no-op." % _dimension)
		return

	var targets: Array[Node] = []
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		targets.append(gs)
	if get_tree().current_scene != null:
		targets.append(get_tree().current_scene)

	for target: Node in targets:
		if want_x and target.has_method("set_x_dim_active"):
			target.call("set_x_dim_active", true)
			print("[TrailerCapture] Dimension -> X-Dimension via %s.set_x_dim_active(true)" % target.name)
			return
		if want_light:
			if target.has_method("exit_x_dim_to_normal"):
				target.call("exit_x_dim_to_normal")
				print("[TrailerCapture] Dimension -> Light via %s.exit_x_dim_to_normal()" % target.name)
				return
			if target.has_method("set_x_dim_active"):
				target.call("set_x_dim_active", false)
				print("[TrailerCapture] Dimension -> Light via %s.set_x_dim_active(false)" % target.name)
				return

	print("[TrailerCapture] --dimension=%s: no dimension hook found on scene/autoload (no-op)." % _dimension)


func _configure_camera() -> void:
	_camera_configured = true
	if _cam_mode == "game" or _cam_mode.is_empty():
		return

	if _cam_mode == "1p" or _cam_mode == "3p":
		var want_fp: bool = (_cam_mode == "1p")
		var rig: Node = _find_node_with_method(get_tree().current_scene, "set_first_person")
		if rig != null:
			rig.call("set_first_person", want_fp, true)
			print("[TrailerCapture] Camera mode -> %s via %s.set_first_person(%s, true)" % [
				_cam_mode, rig.name, str(want_fp)
			])
		else:
			print("[TrailerCapture] --cam-mode=%s: no set_first_person camera rig found (preserving native camera)." % _cam_mode)
		return

	if _cam_mode == "dolly":
		var spec_dim: String = _peek_cam_spec_dimension(_cam_spec_path)
		var vp: Viewport = get_viewport()
		var active_3d: Camera3D = vp.get_camera_3d() if vp != null else null
		var active_2d: Camera2D = vp.get_camera_2d() if vp != null else null
		var use_3d: bool = (spec_dim == "3d") or (spec_dim.is_empty() and active_3d != null)
		var duration_s: float = float(_target_frames) / float(_fps)

		if use_3d:
			if _cam_3d == null or not is_instance_valid(_cam_3d):
				_cam_3d = CAM_3D_SCRIPT.new() as Camera3D
				_cam_3d.name = "TrailerCinematicCam3D"
				add_child(_cam_3d)
			var ok_3d: bool = false
			if not _cam_spec_path.is_empty():
				ok_3d = bool(_cam_3d.call("load_spec_file", _cam_spec_path, _fps))
			if not ok_3d:
				_cam_3d.call("configure_default_from_active", active_3d, duration_s)
			_cam_3d.call("activate")
			_cam_3d.call("apply_at_frame", _render_frame, _fps)
			print("[TrailerCapture] Activated 3D dolly camera (spec=%s)" % [
				_cam_spec_path if not _cam_spec_path.is_empty() else "default"
			])
		else:
			if _cam_2d == null or not is_instance_valid(_cam_2d):
				_cam_2d = CAM_2D_SCRIPT.new() as Camera2D
				_cam_2d.name = "TrailerCinematicCam2D"
				add_child(_cam_2d)
			var cur_room: Node = get_tree().current_scene
			if cur_room != null:
				var rs_val: Variant = cur_room.get(&"room_size")
				if rs_val is Vector2:
					var rs: Vector2 = rs_val as Vector2
					if rs.x > 0.0 and rs.y > 0.0:
						_cam_2d.call("set_room_bounds", Rect2(Vector2.ZERO, rs))
			var ok_2d: bool = false
			if not _cam_spec_path.is_empty():
				ok_2d = bool(_cam_2d.call("load_spec_file", _cam_spec_path, _fps))
			if not ok_2d:
				_cam_2d.call("configure_default_from_active", active_2d, duration_s)
			_cam_2d.call("activate")
			_cam_2d.call("apply_at_frame", _render_frame, _fps)
			print("[TrailerCapture] Activated 2D dolly camera (spec=%s)" % [
				_cam_spec_path if not _cam_spec_path.is_empty() else "default"
			])


func _on_tree_node_added(node: Node) -> void:
	if not _active or not _hide_hud:
		return
	if node is CanvasLayer:
		_process_canvas_layer(node as CanvasLayer)
	elif node.get_parent() is CanvasLayer:
		_process_canvas_layer(node.get_parent() as CanvasLayer)


func _apply_hud_hiding() -> void:
	var root: Window = get_tree().root
	if root == null:
		return
	_scan_canvas_layers(root)


func _scan_canvas_layers(node: Node) -> void:
	if node == self:
		return
	if node is CanvasLayer:
		_process_canvas_layer(node as CanvasLayer)
		return
	for child: Node in node.get_children():
		_scan_canvas_layers(child)


func _process_canvas_layer(layer: CanvasLayer) -> void:
	if layer == null or not is_instance_valid(layer):
		return
	# Skip layers on negative indices (typically parallax / world backdrops).
	if layer.layer < 0:
		return
	if _is_hud_kept(layer.name):
		# Even inside kept layers (e.g. DeathOverlay), hide explicit hint labels like RiseHintLabel.
		_hide_named_descendants(layer, PackedStringArray(["risehintlabel"]))
		return
	if _is_excluded_name(layer.name):
		return

	# Inspect direct children: if the CanvasLayer mixes post-process shaders with HUD
	# controls (e.g., Ashen Skyline's OverlayLayer = IGNDitherRect + DiegeticHUD),
	# preserve the post-process shader children and hide only the HUD children.
	var has_preserved_child: bool = false
	for child: Node in layer.get_children():
		if _is_preserved_post_child(child):
			has_preserved_child = true
			break

	if has_preserved_child:
		for child: Node in layer.get_children():
			if _is_preserved_post_child(child):
				continue
			if child is CanvasItem:
				(child as CanvasItem).visible = false
	else:
		layer.visible = false


func _is_preserved_post_child(node: Node) -> bool:
	if _is_excluded_name(node.name):
		return true
	if (node is ColorRect or node is TextureRect or node is BackBufferCopy) and node is CanvasItem:
		var mat: Material = (node as CanvasItem).material
		if mat is ShaderMaterial:
			return true
	return false


func _is_excluded_name(node_name: String) -> bool:
	var lower: String = node_name.to_lower()
	for tok: String in _hud_exclusions:
		if lower.contains(tok):
			return true
	return false


func _is_hud_kept(node_name: String) -> bool:
	var lower: String = node_name.to_lower()
	for tok: String in _hud_keep_patterns:
		if lower.contains(tok):
			return true
	return false


func _hide_named_descendants(root: Node, patterns: PackedStringArray) -> void:
	for child: Node in root.get_children():
		var lname: String = child.name.to_lower()
		for pat: String in patterns:
			if lname.contains(pat) and child is CanvasItem:
				(child as CanvasItem).visible = false
				break
		_hide_named_descendants(child, patterns)


func _apply_world_prompt_hiding() -> void:
	if _world_hide_patterns.is_empty():
		return
	var cur: Node = get_tree().current_scene
	if cur == null:
		return
	_scan_world_prompts(cur)


func _scan_world_prompts(node: Node) -> void:
	if node == null or node is CanvasLayer:
		return
	var lname: String = node.name.to_lower()
	for pat: String in _world_hide_patterns:
		if lname == pat or lname.contains(pat):
			if node is CanvasItem:
				(node as CanvasItem).visible = false
			break
	for child: Node in node.get_children():
		_scan_world_prompts(child)


func _load_config_and_take_spec() -> void:
	_config_data.clear()
	_take_spec.clear()
	_dread_clamp.clear()
	_timed_events_by_frame.clear()
	_world_hide_patterns = PackedStringArray([
		"signpostdecal",
		"interacthint",
		"prompt",
		"lockedlabel",
		"burrowstublabel",
		"hint",
	])
	_hud_keep_patterns.clear()
	_mute_buses.clear()

	if not _config_path.is_empty() and FileAccess.file_exists(_config_path):
		var parsed_cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string(_config_path))
		if parsed_cfg is Dictionary:
			_config_data = parsed_cfg as Dictionary
			var whp: Variant = _config_data.get("world_hide_patterns", [])
			if whp is Array:
				_world_hide_patterns.clear()
				for item: Variant in (whp as Array):
					var s: String = str(item).strip_edges().to_lower()
					if not s.is_empty():
						_world_hide_patterns.append(s)
			var ab: Variant = _config_data.get("audio_buses", {})
			if ab is Dictionary:
				var m_list: Variant = (ab as Dictionary).get("bgm_mute", [])
				if m_list is Array:
					for mb: Variant in (m_list as Array):
						var s: String = str(mb).strip_edges()
						if not s.is_empty():
							_mute_buses.append(s)
			var dc: Variant = _config_data.get("dread_overlay_attenuation", {})
			if dc is Dictionary:
				var dc_dict: Dictionary = dc as Dictionary
				_hide_xdim_anchor = bool(dc_dict.get("hide_xdim_checkpoint_anchor", true))
				var want_x: bool = (_dimension == "x" or _dimension == "x_dim" or _dimension == "x-dimension")
				if want_x and bool(dc_dict.get("enabled_for_xdim", true)):
					_dread_clamp = dc_dict.duplicate(true)

	if not _take_spec_path.is_empty() and FileAccess.file_exists(_take_spec_path):
		var parsed_spec: Variant = JSON.parse_string(FileAccess.get_file_as_string(_take_spec_path))
		if parsed_spec is Dictionary:
			_take_spec = parsed_spec as Dictionary
			var keep_arr: Variant = _take_spec.get("hud_keep_patterns", [])
			if keep_arr is Array:
				for item: Variant in (keep_arr as Array):
					var s: String = str(item).strip_edges().to_lower()
					if not s.is_empty():
						_hud_keep_patterns.append(s)
			var take_mutes: Variant = _take_spec.get("mute_buses", null)
			if take_mutes is Array:
				_mute_buses.clear()
				for mb: Variant in (take_mutes as Array):
					var s: String = str(mb).strip_edges()
					if not s.is_empty():
						_mute_buses.append(s)
			var take_dc: Variant = _take_spec.get("dread_clamp", null)
			if take_dc is Dictionary:
				for k: Variant in (take_dc as Dictionary).keys():
					_dread_clamp[k] = (take_dc as Dictionary)[k]
			_keep_player_alive = bool(_take_spec.get("keep_player_alive", false))
			_xdim_instant = bool(_take_spec.get("x_dim_instant", false))
			var evs: Variant = _take_spec.get("timed_events", [])
			if evs is Array:
				for item: Variant in (evs as Array):
					if not (item is Dictionary):
						continue
					var ev: Dictionary = item as Dictionary
					var f_idx: int = int(ev.get("frame", 0))
					if not _timed_events_by_frame.has(f_idx):
						_timed_events_by_frame[f_idx] = []
					(_timed_events_by_frame[f_idx] as Array).append(ev)


func _enforce_muted_buses() -> void:
	for bname: String in _mute_buses:
		var idx: int = AudioServer.get_bus_index(StringName(bname))
		if idx > 0 and idx < AudioServer.bus_count:
			AudioServer.set_bus_mute(idx, true)


func _apply_take_setup() -> void:
	_setup_applied = true
	var room: Node = get_tree().current_scene
	if room == null:
		return
	var player: Node2D = room.get_node_or_null("Player") as Node2D
	var setup: Variant = _take_spec.get("setup", {})
	if not (setup is Dictionary):
		setup = {}
	var sdict: Dictionary = setup as Dictionary

	if player != null:
		if sdict.has("player_spawn"):
			var pos: Vector2 = _parse_vec2_arr(sdict.get("player_spawn"), player.global_position)
			player.global_position = pos
			if player.has_method("reset_physics_interpolation"):
				player.call("reset_physics_interpolation")
		if sdict.has("player_facing"):
			player.set(&"facing_direction", float(sdict.get("player_facing", 1.0)))
		if sdict.has("sanity_drain_paused"):
			player.set(&"sanity_drain_paused", bool(sdict.get("sanity_drain_paused", true)))
		if sdict.has("player_hearts") and player.has_method(&"set_hearts"):
			player.call(&"set_hearts", int(sdict.get("player_hearts", 5)))
		if sdict.has("player_sanity") and player.has_method(&"set_sanity"):
			player.call(&"set_sanity", float(sdict.get("player_sanity", 85.0)))
		if sdict.has("stored_form"):
			var gs_f: Node = get_node_or_null("/root/GameState")
			if gs_f != null:
				gs_f.set(&"last_consumed_form", StringName(str(sdict.get("stored_form", ""))))

	if _xdim_instant:
		_force_instant_xdim(room, player)

	var setup_actions: Variant = sdict.get("actions", [])
	if setup_actions is Array:
		for act: Variant in (setup_actions as Array):
			if act is Dictionary:
				_execute_director_event(act as Dictionary)

	if _hide_hud:
		_apply_hud_hiding()
		_apply_world_prompt_hiding()


func _force_instant_xdim(room: Node, player: Node2D) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"set_x_dim_active"):
		gs.call(&"set_x_dim_active", true)
	if player != null and player.has_method(&"set_sanity"):
		player.call(&"set_sanity", 0.0)
	var xdir: Node = room.get_node_or_null("XDimensionDirector")
	if xdir != null:
		xdir.set(&"_beat", 4) # TransitionBeat.ACTIVE_HOSTILE
		xdir.set(&"_beat_elapsed", 2.0)
		xdir.set(&"_xdim_collapse", 1.0)
		xdir.set(&"_hand_active", false)
		xdir.set(&"_hand_timer", 0.0)
		xdir.set(&"_distant_cue_fired", true)
	room.set(&"_x_dim_collapse", 1.0)
	room.set(&"_grace_grayscale", 1.0)
	# Cancel XDim intro silence drop so instant X-Dim takes keep active room audio.
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.set(&"_temp_silence_timer", 0.0)
	_dimension_applied = true


func _enforce_keep_player_alive() -> void:
	var room: Node = get_tree().current_scene
	if room == null:
		return
	var player: Node = room.get_node_or_null("Player")
	if player != null and player.has_method(&"get_hearts") and player.has_method(&"set_hearts"):
		var h: int = int(player.call(&"get_hearts"))
		if h < 4:
			player.call(&"set_hearts", 5)


func _fire_timed_events_for_frame(f_idx: int) -> void:
	if not _timed_events_by_frame.has(f_idx):
		return
	var list: Array = _timed_events_by_frame[f_idx] as Array
	for item: Variant in list:
		if item is Dictionary:
			_execute_director_event(item as Dictionary)


func _execute_director_event(ev: Dictionary) -> void:
	var room: Node = get_tree().current_scene
	if room == null:
		return
	var kind: String = str(ev.get("kind", "")).to_lower()
	var player: Node2D = room.get_node_or_null("Player") as Node2D
	match kind:
		"set_player_pos":
			if player != null:
				player.global_position = _parse_vec2_arr(ev.get("pos"), player.global_position)
				if player.has_method("reset_physics_interpolation"):
					player.call("reset_physics_interpolation")
		"set_node_pos":
			var target: Node2D = _resolve_scene_node(room, str(ev.get("node", ""))) as Node2D
			if target != null:
				target.global_position = _parse_vec2_arr(ev.get("pos"), target.global_position)
				if target.has_method("reset_physics_interpolation"):
					target.call("reset_physics_interpolation")
		"set_node_prop":
			var target_p: Node = _resolve_scene_node(room, str(ev.get("node", "")))
			if target_p != null:
				var prop_name: StringName = StringName(str(ev.get("prop", "")))
				var raw_val: Variant = ev.get("value")
				if raw_val is Array and (raw_val as Array).size() == 2 and bool(ev.get("as_vec2", false)):
					raw_val = _parse_vec2_arr(raw_val, Vector2.ZERO)
				target_p.set(prop_name, raw_val)
		"call_node":
			var target_c: Node = _resolve_scene_node(room, str(ev.get("node", "")))
			if target_c != null:
				var method_name: StringName = StringName(str(ev.get("method", "")))
				if target_c.has_method(method_name):
					var call_args: Variant = ev.get("args", [])
					if call_args is Array and not (call_args as Array).is_empty():
						target_c.callv(method_name, call_args as Array)
					else:
						target_c.call(method_name)
		"prepare_corpse":
			var enemy: Node2D = _resolve_scene_node(room, str(ev.get("node", ""))) as Node2D
			if enemy != null:
				if ev.has("pos"):
					enemy.global_position = _parse_vec2_arr(ev.get("pos"), enemy.global_position)
				if enemy.has_method(&"take_damage"):
					enemy.call(&"take_damage", 9999.0)
				if ev.has("pos"):
					enemy.global_position = _parse_vec2_arr(ev.get("pos"), enemy.global_position)
		"consume_corpse":
			if player != null and player.has_method(&"try_consume_nearby_corpse"):
				player.call(&"try_consume_nearby_corpse")
		"shapeshift":
			if player != null and player.has_method(&"get_shapeshift_controller"):
				if ev.has("form"):
					var gs_s: Node = get_node_or_null("/root/GameState")
					if gs_s != null:
						gs_s.set(&"last_consumed_form", StringName(str(ev.get("form", ""))))
				var sc: Node = player.call(&"get_shapeshift_controller") as Node
				if sc != null and sc.has_method(&"try_toggle_shapeshift"):
					sc.call(&"try_toggle_shapeshift")
		"trigger_hyperglitch":
			if room.has_method(&"trigger_hyperglitch"):
				room.call(&"trigger_hyperglitch", float(ev.get("strength", 0.75)), true)
		"inject_flash_light":
			var atmo: Node = room.get_node_or_null("BunkerAtmosphere")
			if atmo != null and atmo.has_method(&"inject_flash_light"):
				var fpos: Vector2 = _parse_vec2_arr(ev.get("pos"), Vector2(720.0, 560.0))
				var intensity: float = float(ev.get("intensity", 1.15))
				var radius_px: float = float(ev.get("radius", 460.0))
				var col_arr: Variant = ev.get("color", [0.32, 0.96, 1.0, 1.0])
				var fcol: Color = Color(0.32, 0.96, 1.0, 1.0)
				if col_arr is Array and (col_arr as Array).size() >= 3:
					var ca: Array = col_arr as Array
					fcol = Color(float(ca[0]), float(ca[1]), float(ca[2]), float(ca[3]) if ca.size() >= 4 else 1.0)
				atmo.call(&"inject_flash_light", fpos, intensity, radius_px, fcol, float(ev.get("decay", 3.5)))
		"spawn_phantom":
			var ph_scene: PackedScene = load("res://scenes/enemies/phantom.tscn") as PackedScene
			if ph_scene != null:
				var ph: Node2D = ph_scene.instantiate() as Node2D
				ph.name = StringName(str(ev.get("name", "TrailerPhantom")))
				ph.position = _parse_vec2_arr(ev.get("pos"), player.global_position + Vector2(240.0, -40.0) if player != null else Vector2(800.0, 600.0))
				room.add_child(ph)
				if bool(ev.get("sonar_revealed", true)) and ph.has_method(&"set_sonar_revealed"):
					ph.call(&"set_sonar_revealed", true)
		"trigger_death_quote":
			var quote_txt: String = str(ev.get("quote", "Men fear death, as children fear to go in the dark."))
			var d_ov: Node = room.call(&"get_death_overlay") as Node if room.has_method(&"get_death_overlay") else room.get_node_or_null("DeathOverlay")
			if d_ov != null and d_ov.has_method(&"show_death_quote"):
				d_ov.call(&"show_death_quote", quote_txt)
				_hide_named_descendants(d_ov, PackedStringArray(["risehintlabel"]))
			var ad_d: Node = get_node_or_null("/root/AudioDirector")
			if ad_d != null and ad_d.has_method(&"play_death_toll"):
				ad_d.call(&"play_death_toll", float(ev.get("volume_db", -2.0)))
		"play_sfx":
			var ad_s: Node = get_node_or_null("/root/AudioDirector")
			if ad_s != null and ad_s.has_method(&"play_sfx"):
				ad_s.call(&"play_sfx", StringName(str(ev.get("key", ""))), float(ev.get("volume_db", -6.0)), float(ev.get("pitch_jitter", 0.02)))
		"play_psycho":
			var ad_p: Node = get_node_or_null("/root/AudioDirector")
			if ad_p != null and ad_p.has_method(&"play_psycho"):
				ad_p.call(&"play_psycho", StringName(str(ev.get("key", ""))), float(ev.get("volume_db", -8.0)), float(ev.get("pitch", 1.0)))
		"xdim_instant":
			_force_instant_xdim(room, player)
		"disable_node":
			var target_d: Node = _resolve_scene_node(room, str(ev.get("node", "")))
			if target_d != null:
				if target_d is CanvasItem:
					(target_d as CanvasItem).visible = false
				if target_d is Area2D:
					(target_d as Area2D).set_deferred(&"monitoring", false)
					(target_d as Area2D).set_deferred(&"monitorable", false)
				if target_d is CollisionObject2D:
					(target_d as CollisionObject2D).collision_layer = 0
					(target_d as CollisionObject2D).collision_mask = 0
				target_d.set_process(false)
				target_d.set_physics_process(false)


func _apply_dread_clamp_and_xdim_polish() -> void:
	var room: Node = get_tree().current_scene
	if room == null:
		return
	var dark_rect: ColorRect = room.get_node_or_null("SanityOverlay/DarknessVignette") as ColorRect
	if dark_rect != null and dark_rect.material is ShaderMaterial and not _dread_clamp.is_empty():
		var mat: ShaderMaterial = dark_rect.material as ShaderMaterial
		if _dread_clamp.has("darkness_alpha_max"):
			var max_a: float = float(_dread_clamp["darkness_alpha_max"])
			var cur_col: Color = mat.get_shader_parameter(&"darkness_color") as Color
			if cur_col.a > max_a:
				mat.set_shader_parameter(&"darkness_color", Color(cur_col.r, cur_col.g, cur_col.b, max_a))
		if _dread_clamp.has("x_dim_exterior_dark_max"):
			var max_xd: float = float(_dread_clamp["x_dim_exterior_dark_max"])
			var cur_xd: Variant = mat.get_shader_parameter(&"x_dim_exterior_dark")
			var val_xd: float = float(cur_xd) if (cur_xd is float or cur_xd is int) else 0.52
			mat.set_shader_parameter(&"x_dim_exterior_dark", minf(val_xd, max_xd))
		if _dread_clamp.has("dread_override_max"):
			var max_dr: float = float(_dread_clamp["dread_override_max"])
			var cur_dr: Variant = mat.get_shader_parameter(&"dread_override")
			var val_dr: float = float(cur_dr) if (cur_dr is float or cur_dr is int) else 0.0
			mat.set_shader_parameter(&"dread_override", minf(val_dr, max_dr))
		if _dread_clamp.has("assimilation_vein_max"):
			var max_av: float = float(_dread_clamp["assimilation_vein_max"])
			mat.set_shader_parameter(&"assimilation_vein", max_av)
		if _dread_clamp.has("dither_strength_low_max"):
			mat.set_shader_parameter(&"dither_strength_low", float(_dread_clamp["dither_strength_low_max"]))
		if _dread_clamp.has("dither_strength_high_max"):
			mat.set_shader_parameter(&"dither_strength_high", float(_dread_clamp["dither_strength_high_max"]))
		if _dread_clamp.has("grain_strength_max"):
			mat.set_shader_parameter(&"grain_strength", float(_dread_clamp["grain_strength_max"]))

	if _hide_xdim_anchor:
		var xdir: Node = room.get_node_or_null("XDimensionDirector")
		if xdir != null:
			var xov: Node = xdir.get_node_or_null("XDimOverlayLayer/XDimOverlay")
			if xov != null and bool(xov.get(&"show_anchor")):
				xov.set(&"show_anchor", false)
				if xov is CanvasItem:
					(xov as CanvasItem).queue_redraw()


static func _resolve_scene_node(room: Node, path: String) -> Node:
	if path.is_empty() or path == "." or path == "Room":
		return room
	if path.begins_with("/root/"):
		return room.get_node_or_null(path)
	return room.get_node_or_null(path)


static func _parse_vec2_arr(val: Variant, fallback: Vector2) -> Vector2:
	if val is Array:
		var arr: Array = val as Array
		if arr.size() >= 2:
			return Vector2(float(arr[0]), float(arr[1]))
	return fallback


static func _find_node_with_method(root: Node, method_name: String) -> Node:
	if root == null:
		return null
	if root.has_method(method_name):
		return root
	for child: Node in root.get_children():
		var found: Node = _find_node_with_method(child, method_name)
		if found != null:
			return found
	return null


static func _peek_cam_spec_dimension(path: String) -> String:
	if path.is_empty() or not FileAccess.file_exists(path):
		return ""
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return ""
	var d: Dictionary = parsed as Dictionary
	var dim: String = str(d.get("dimension", "")).to_lower()
	if dim == "2d" or dim == "3d":
		return dim
	var kfs: Variant = d.get("keyframes", [])
	if kfs is Array and not (kfs as Array).is_empty():
		var first: Variant = (kfs as Array)[0]
		if first is Dictionary:
			var pos: Variant = (first as Dictionary).get("position", [])
			if pos is Array:
				if (pos as Array).size() >= 3:
					return "3d"
				if (pos as Array).size() == 2:
					return "2d"
	return ""


static func _has_flag(args: PackedStringArray, flag: String) -> bool:
	for a: String in args:
		if a == flag:
			return true
	return false


static func _get_arg_value(args: PackedStringArray, key: String, default_val: String) -> String:
	var prefix: String = key + "="
	for i: int in range(args.size()):
		var a: String = args[i]
		if a.begins_with(prefix):
			return a.substr(prefix.length())
		if a == key and i + 1 < args.size() and not args[i + 1].begins_with("--"):
			return args[i + 1]
	return default_val


static func _slugify(raw: String) -> String:
	var out: String = ""
	var lower: String = raw.to_lower()
	for i: int in range(lower.length()):
		var ch: String = lower.substr(i, 1)
		var code: int = ch.unicode_at(0)
		var is_alnum: bool = (code >= 97 and code <= 122) or (code >= 48 and code <= 57)
		if is_alnum:
			out += ch
		elif not out.ends_with("_"):
			out += "_"
	out = out.trim_prefix("_").trim_suffix("_")
	return out if not out.is_empty() else "bus"
