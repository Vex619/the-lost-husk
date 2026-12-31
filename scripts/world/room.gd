class_name BunkerRoom
extends LevelController
## Modular Chapter 01 room controller handling spawn placement, camera bounds,
## persisted sanity sync, rest checkpoints, hallucination director, hyperglitch/dread shader
## drivers, boss titles, sorrowful whispers, toasts, and delta-timed respawn.

const HALLUCINATION_DIRECTOR_SCRIPT: Script = preload("res://scripts/systems/hallucination_director.gd")
const PHANTOM_DIRECTOR_SCRIPT: Script = preload("res://scripts/systems/phantom_director.gd")
const CINEMATIC_DIRECTOR_SCRIPT: Script = preload("res://scripts/systems/cinematic_director.gd")
const GRAND_MOMENTS_SCRIPT: Script = preload("res://scripts/systems/grand_moments.gd")
const LIGHT_TRAIL_MANAGER_SCRIPT: Script = preload("res://scripts/systems/light_trail_manager.gd")
const X_DIMENSION_DIRECTOR_SCRIPT: Script = preload("res://scripts/systems/x_dimension_director.gd")
const WORLD_WAKE_SYSTEM_SCRIPT: Script = preload("res://scripts/systems/world_wake_system.gd")
const MEMORY_WALL_SHADER: Shader = preload("res://shaders/bunker_memory_wall.gdshader")
const MEMORY_SEEPAGE_TEX: Texture2D = preload("res://assets/art/ch01/murals/bunker_memory_seepage.png")
const GLITCH_DECAY_SEC: float = 0.24
const GLITCH_COOLDOWN_SEC: float = 0.45
const REACTIVE_MEMORY_ROOMS: Array[StringName] = [&"R1", &"R_SCI", &"P5", &"P6", &"P11", &"P21", &"R17"]

@export var room_id: StringName = &""
@export var room_size: Vector2 = Vector2(1440.0, 800.0)
@export var is_rest_checkpoint: bool = false
@export var respawn_delay: float = 1.2
@export var base_dread_override: float = 0.0
@export var enable_zoom_creep: bool = false
@export var zoom_creep_max: float = 1.12
@export var zoom_creep_rate: float = 0.65
@export var tighten_vignette_scale: float = 1.0
@export var is_icy_terrain: bool = false
@export var is_haunted_zone: bool = false
@export var haunted_natural_phantom: bool = false
@export var haunted_warning_text: String = "Something unseen breathes behind the walls..."

var _base_cam_zoom: Vector2 = Vector2(0.85, 0.85)
var _current_zoom_mult: float = 1.0
var _gaslighting_stage: int = 0

var _death_timer: float = -1.0
var _death_in_progress: bool = false
var _death_overlay: DeathOverlay = null
var _room_ready_entered: bool = false
var _jar_flicker_phase: float = 0.0
var _spore_jar_light: PointLight2D = null
var _hallucination_director: Node = null
var _phantom_director: Node = null
var _cinematic_director: CinematicDirector = null
var _room_moment_timer: float = 0.16
var _room_moment_checked: bool = false
var _p13_hold_checked: bool = false

var _glitch_impulse: float = 0.0
var _glitch_cooldown: float = 0.0
var _dread_override: float = 0.0
var _dread_target: float = 0.0
var _dread_rate: float = 1.0
var _witness_clarity_override: float = -1.0
var _intensity_timer: float = 0.0

var _hud_layer: CanvasLayer = null
var _toast_label: Label = null
var _toast_timer: float = 0.0
var _toast_duration: float = 3.6
var _last_toast_text: String = ""

var _title_label: Label = null
var _title_timer: float = 0.0
var _title_duration: float = 3.2
var _last_title_text: String = ""

var _whisper_label: Label = null
var _whisper_timer: float = 0.0
var _whisper_duration: float = 3.4
var _last_whisper_text: String = ""

var _boss_bar_root: Control = null
var _boss_bar_name: Label = null
var _boss_bar_fill: ColorRect = null
var _player_hud: PlayerHUD = null
var _dialogue_box: DialogueBox = null


const ENEMY_BESTIARY_IDS: Dictionary = {
	&"RoachEnemy": &"roach",
	&"MoleEnemy": &"mole",
	&"BatEnemy": &"bat",
	&"RegularRat": &"regular_rat",
	&"CannibalApexRat": &"cannibal_apex_rat",
	&"HuskCrawler": &"husk_crawler",
	&"WeepingWatcher": &"weeping_watcher",
	&"SporeTick": &"spore_tick",
	&"UndertowLeech": &"undertow_leech",
	&"BriarStalker": &"briar_stalker",
	&"RimeSkater": &"rime_skater",
	&"EclipseWraith": &"eclipse_wraith",
	&"PhantomEnemy": &"phantom",
	&"GuardEnemy": &"guard_enemy",
	&"ScientistEnemy": &"scientist_enemy",
	&"SluiceMatriarchBoss": &"sluice_matriarch_boss",
	&"RatKingBoss": &"rat_king_boss",
	&"HollowShoebillBoss": &"hollow_shoebill_boss",
	&"SegmentChoir": &"segment_choir",
	&"SpikeBuster": &"spike_buster",
	&"WickLeech": &"wick_leech",
	&"NullHound": &"null_hound",
	&"SeamEater": &"seam_eater",
	&"GriefLantern": &"grief_lantern",
	&"AshWeaver": &"ash_weaver",
	&"BellowsMaw": &"bellows_maw",
	&"HollowDiver": &"hollow_diver",
	&"BorrowedFace": &"borrowed_face",
	&"GraveTender": &"grave_tender",
	&"UnlitChoirBoss": &"unlit_choir_boss",
}

func _ready() -> void:
	_room_ready_entered = true
	GameState.current_room_id = room_id
	GameState.mark_room_visited(room_id)
	_record_room_bestiary_sightings()
	_dread_override = clampf(base_dread_override, 0.0, 1.0)
	_dread_target = _dread_override
	_place_player_at_spawn()
	_configure_camera()

	if player != null:
		player.set(&"floor_traction_scale", 0.36 if is_icy_terrain else 1.0)
		var tutorial_no_drain: bool = (room_id == &"R1" or room_id == &"P1") and not bool(GameState.visited_rooms.get(&"P2", false))
		player.sanity_drain_paused = is_rest_checkpoint or tutorial_no_drain
		player.set_hearts(GameState.hearts)
		player.set_sanity(GameState.sanity)
		player.set_last_safe_position(player.global_position)

	super._ready()
	_ensure_hud_overlay()
	if _player_hud != null:
		_player_hud.set_hearts(GameState.hearts, GameState.max_hearts)
		_player_hud.set_light(GameState.sanity, GameState.max_sanity)
		_player_hud.set_pebbles(GameState.pebbles, GameState.pebble_box_collected)
		_player_hud.set_x_dim_state(GameState.x_dim_active, GameState.x_dim_portal_open)
	if darkness_rect != null:
		var dark_mat: ShaderMaterial = darkness_rect.material as ShaderMaterial
		if dark_mat != null:
			dark_mat.set_shader_parameter(&"max_radius", 0.72 * clampf(tighten_vignette_scale, 0.55, 1.0))
	_mount_hallucination_director()
	_mount_phantom_director()
	_mount_cinematic_director()
	_mount_light_trail_manager()
	_mount_x_dimension_director()
	_mount_world_wake_system()
	if x_dim_director != null:
		_x_dim_collapse = x_dim_director.get_xdim_collapse()
		_grace_grayscale = _x_dim_collapse
	_update_player_screen_pos()
	_upload_post_uniforms()
	_apply_spatial_gaslighting()
	_apply_moral_bunker_reactivity()

	if not GameState.sanity_rewarded.is_connected(_on_sanity_rewarded):
		GameState.sanity_rewarded.connect(_on_sanity_rewarded)
	if not GameState.hearts_changed.is_connected(_on_hearts_changed):
		GameState.hearts_changed.connect(_on_hearts_changed)
	if not GameState.pebbles_changed.is_connected(_on_pebbles_changed):
		GameState.pebbles_changed.connect(_on_pebbles_changed)
	if not GameState.combat_impact.is_connected(trigger_impact):
		GameState.combat_impact.connect(trigger_impact)
	if not GameState.hyperglitch_triggered.is_connected(_on_hyperglitch_triggered):
		GameState.hyperglitch_triggered.connect(_on_hyperglitch_triggered)
	if GameState.has_signal(&"shapeshift_form_unlocked") and not GameState.shapeshift_form_unlocked.is_connected(_on_phase_c_state_changed):
		GameState.shapeshift_form_unlocked.connect(_on_phase_c_state_changed)
	if GameState.has_signal(&"ability_unlocked") and not GameState.ability_unlocked.is_connected(_on_phase_c_state_changed):
		GameState.ability_unlocked.connect(_on_phase_c_state_changed)
	if GameState.has_signal(&"ability_selection_changed") and not GameState.ability_selection_changed.is_connected(_on_phase_c_state_changed):
		GameState.ability_selection_changed.connect(_on_phase_c_state_changed)
	if GameState.has_signal(&"corpse_progress_changed") and not GameState.corpse_progress_changed.is_connected(_on_corpse_progress_changed):
		GameState.corpse_progress_changed.connect(_on_corpse_progress_changed)
	if GameState.has_signal(&"x_dim_state_changed") and not GameState.x_dim_state_changed.is_connected(_on_room_x_dim_state_changed):
		GameState.x_dim_state_changed.connect(_on_room_x_dim_state_changed)
	if player != null:
		if not player.died.is_connected(_on_player_died):
			player.died.connect(_on_player_died)
		if not player.grace_state_changed.is_connected(_on_grace_state_changed):
			player.grace_state_changed.connect(_on_grace_state_changed)
		if not player.heal_progress_changed.is_connected(_on_heal_progress_changed):
			player.heal_progress_changed.connect(_on_heal_progress_changed)
		if not player.parry_state_changed.is_connected(_on_parry_state_changed):
			player.parry_state_changed.connect(_on_parry_state_changed)
		if player.has_signal(&"nearby_corpse_changed") and not player.nearby_corpse_changed.is_connected(_on_nearby_corpse_changed):
			player.nearby_corpse_changed.connect(_on_nearby_corpse_changed)
		var sc: Node = player.call(&"get_shapeshift_controller") as Node if player.has_method(&"get_shapeshift_controller") else null
		if sc != null:
			if sc.has_signal(&"shapeshift_activated") and not sc.shapeshift_activated.is_connected(_on_player_shapeshifted):
				sc.shapeshift_activated.connect(_on_player_shapeshifted)
			if sc.has_signal(&"form_state_changed") and not sc.form_state_changed.is_connected(_on_form_state_changed):
				sc.form_state_changed.connect(_on_form_state_changed)
		var ac: Node = player.call(&"get_ability_controller") as Node if player.has_method(&"get_ability_controller") else null
		if ac != null and ac.has_signal(&"ability_state_changed") and not ac.ability_state_changed.is_connected(_on_ability_state_changed):
			ac.ability_state_changed.connect(_on_ability_state_changed)
	_refresh_phase_c_hud()
	_spore_jar_light = get_node_or_null("Scientist/NpcLight") as PointLight2D
	_push_horror_uniforms()
	AudioController.update_sanity_audio(GameState.sanity)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"enter_room", String(room_id))
		ad.call(&"set_dread_override", _dread_override)
		ad.call(&"play_sfx", &"door_fade_whoosh", -14.0, 0.03)
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	if save_mgr != null and save_mgr.has_method(&"request_safe_autosave"):
		save_mgr.call(&"request_safe_autosave", &"room_enter")


func _exit_tree() -> void:
	if _death_in_progress:
		_death_in_progress = false
		var gs_death: Node = get_node_or_null("/root/GameState")
		if gs_death != null:
			gs_death.set(&"death_overlay_active", false)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		for sig_pair: Array in [
			[&"sanity_rewarded", _on_sanity_rewarded],
			[&"hearts_changed", _on_hearts_changed],
			[&"pebbles_changed", _on_pebbles_changed],
			[&"combat_impact", trigger_impact],
			[&"hyperglitch_triggered", _on_hyperglitch_triggered],
			[&"shapeshift_form_unlocked", _on_phase_c_state_changed],
			[&"ability_unlocked", _on_phase_c_state_changed],
			[&"ability_selection_changed", _on_phase_c_state_changed],
			[&"corpse_progress_changed", _on_corpse_progress_changed],
			[&"x_dim_state_changed", _on_room_x_dim_state_changed],
		]:
			var sname: StringName = sig_pair[0] as StringName
			var cb: Callable = sig_pair[1] as Callable
			if gs.has_signal(sname) and gs.is_connected(sname, cb):
				gs.disconnect(sname, cb)
	if _hud_layer != null and is_instance_valid(_hud_layer) and _hud_layer.get_parent() == null:
		_hud_layer.free()
	_hud_layer = null
	if _dialogue_box != null and is_instance_valid(_dialogue_box) and _dialogue_box.get_parent() == null:
		_dialogue_box.free()
	_dialogue_box = null
	if _death_overlay != null and is_instance_valid(_death_overlay) and _death_overlay.get_parent() == null:
		_death_overlay.free()
	_death_overlay = null
	super._exit_tree()


func _on_room_x_dim_state_changed(active: bool) -> void:
	if _player_hud != null:
		_player_hud.set_x_dim_state(active, GameState.x_dim_portal_open)


func _record_room_bestiary_sightings() -> void:
	var seen_here: Dictionary = {}
	for ch: Node in get_children():
		var scr: Script = ch.get_script() as Script
		if scr == null:
			continue
		var gname: StringName = scr.get_global_name()
		if ENEMY_BESTIARY_IDS.has(gname):
			var bid: StringName = ENEMY_BESTIARY_IDS[gname] as StringName
			if not seen_here.has(bid):
				seen_here[bid] = true
				GameState.record_bestiary_seen(bid)


func _process(delta: float) -> void:
	super._process(delta)
	_push_camera_offset_to_shader()
	_update_glitch_and_dread(delta)
	_intensity_timer -= delta
	if _intensity_timer <= 0.0:
		_intensity_timer = 0.15
		_update_combat_audio_intensity()
	if not _room_moment_checked and not GameState.is_transitioning():
		_room_moment_timer -= delta
		if _room_moment_timer <= 0.0:
			_room_moment_checked = true
			if GRAND_MOMENTS_SCRIPT != null:
				var entry_spec: Dictionary = GRAND_MOMENTS_SCRIPT.call(&"build_room_entry_moment", self) as Dictionary
				if not entry_spec.is_empty():
					play_cinematic_moment(entry_spec)
	if room_id == &"P13" and not _p13_hold_checked and player != null and player.global_position.x >= 1680.0 and not GameState.cinematic_active:
		_p13_hold_checked = true
		if GRAND_MOMENTS_SCRIPT != null:
			play_cinematic_moment(GRAND_MOMENTS_SCRIPT.call(&"p13_funeral_hold", self) as Dictionary)
	if player != null and not GameState.cinematic_active:
		if enable_zoom_creep:
			var prog: float = clampf(player.global_position.x / maxf(room_size.x, 1.0), 0.0, 1.0)
			var target_mult: float = lerpf(1.0, maxf(zoom_creep_max, 1.0), prog)
			_current_zoom_mult = lerpf(_current_zoom_mult, target_mult, 1.0 - exp(-maxf(zoom_creep_rate, 0.05) * delta))
		var punch_mult: float = get_zoom_punch_mult()
		if enable_zoom_creep or not is_equal_approx(punch_mult, 1.0):
			var cam: Camera2D = player.get_node_or_null("Camera2D") as Camera2D
			if cam != null:
				cam.zoom = _base_cam_zoom * (_current_zoom_mult * punch_mult)
	if _spore_jar_light != null:
		_jar_flicker_phase += delta * 5.3
		_spore_jar_light.energy = 0.92 + 0.16 * sin(_jar_flicker_phase) + 0.07 * sin(_jar_flicker_phase * 2.9)
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		_update_label_fade(_toast_label, _toast_timer, _toast_duration, 1.0)
	if _title_timer > 0.0:
		_title_timer = maxf(0.0, _title_timer - delta)
		_update_label_fade(_title_label, _title_timer, _title_duration, 0.92)
	if _whisper_timer > 0.0:
		_whisper_timer = maxf(0.0, _whisper_timer - delta)
		_update_label_fade(_whisper_label, _whisper_timer, _whisper_duration, 0.88)
	if _death_timer >= 0.0:
		_death_timer -= delta
		if _death_timer <= 0.0:
			_death_timer = -1.0
			GameState.reset_for_respawn()


func add_camera_trauma(amount: float) -> void:
	if amount <= 0.0:
		return
	var normalized: float = amount if amount <= 1.2 else (amount / 18.0)
	add_trauma(clampf(normalized, 0.0, 1.0))


func trigger_hyperglitch(strength: float, ignore_cooldown: bool = false) -> bool:
	var s: float = clampf(strength, 0.0, 1.0)
	if s <= 0.001:
		return false
	if not ignore_cooldown and _glitch_cooldown > 0.0:
		return false
	_glitch_impulse = maxf(_glitch_impulse, s)
	_glitch_cooldown = GLITCH_COOLDOWN_SEC
	_push_horror_uniforms()
	return true


func set_dread_override(target: float, rate: float = 0.8) -> void:
	_dread_target = clampf(target, 0.0, 1.0)
	_dread_rate = maxf(rate, 0.05)


func set_dread_override_immediate(val: float) -> void:
	_dread_override = clampf(val, 0.0, 1.0)
	_dread_target = _dread_override
	_push_horror_uniforms()


func get_glitch_impulse() -> float:
	return _glitch_impulse


func get_dread_override() -> float:
	return _dread_override


func get_camera_zoom_ratio() -> float:
	return _current_zoom_mult


func get_gaslighting_stage() -> int:
	return _gaslighting_stage


func show_toast(message: String, duration: float = 3.6) -> void:
	_last_toast_text = message
	_toast_duration = maxf(duration, 0.5)
	_toast_timer = _toast_duration
	_ensure_hud_overlay()
	if _toast_label != null:
		_toast_label.text = message
		_toast_label.visible = true
	_update_label_fade(_toast_label, _toast_timer, _toast_duration, 1.0)


func show_boss_title(title: String, duration: float = 3.2) -> void:
	_last_title_text = title
	_title_duration = maxf(duration, 0.6)
	_title_timer = _title_duration
	_ensure_hud_overlay()
	if _title_label != null:
		_title_label.text = title
		_title_label.visible = true
	_update_label_fade(_title_label, _title_timer, _title_duration, 0.92)


func show_sorrow_whisper(text: String, duration: float = 3.4) -> void:
	_last_whisper_text = text
	_whisper_duration = maxf(duration, 0.6)
	_whisper_timer = _whisper_duration
	_ensure_hud_overlay()
	if _whisper_label != null:
		_whisper_label.text = text
		_whisper_label.visible = true
	_update_label_fade(_whisper_label, _whisper_timer, _whisper_duration, 0.88)


func get_last_toast_text() -> String:
	return _last_toast_text


func get_last_title_text() -> String:
	return _last_title_text


func get_last_whisper_text() -> String:
	return _last_whisper_text


func show_boss_health(boss_title: String, current_hp: float, max_hp: float) -> void:
	_ensure_hud_overlay()
	if _boss_bar_root == null or _boss_bar_fill == null or _boss_bar_name == null:
		return
	var ratio: float = clampf(current_hp / maxf(max_hp, 1.0), 0.0, 1.0)
	_boss_bar_name.text = boss_title
	_boss_bar_fill.anchor_right = ratio
	_boss_bar_root.visible = ratio > 0.0


func hide_boss_health() -> void:
	if _boss_bar_root != null:
		_boss_bar_root.visible = false


func is_boss_health_visible() -> bool:
	return _boss_bar_root != null and _boss_bar_root.visible


func get_hallucination_director() -> Node:
	return _hallucination_director


func get_phantom_director() -> Node:
	return _phantom_director


func get_cinematic_director() -> CinematicDirector:
	return _cinematic_director


func play_cinematic_moment(spec: Dictionary) -> bool:
	if _cinematic_director == null:
		return false
	return _cinematic_director.play_moment(spec)


func set_hud_cinematic_alpha(alpha: float) -> void:
	var a: float = clampf(alpha, 0.0, 1.0)
	if _player_hud != null:
		_player_hud.modulate.a = a
	if _boss_bar_root != null:
		_boss_bar_root.modulate.a = a


func get_player_hud() -> PlayerHUD:
	return _player_hud


func get_dialogue_box() -> DialogueBox:
	_ensure_hud_overlay()
	return _dialogue_box


func open_dialogue_graph(graph_id: String) -> bool:
	_ensure_hud_overlay()
	if _dialogue_box == null or graph_id.is_empty():
		return false
	return _dialogue_box.open_graph(graph_id)


func try_open_nearby_dialogue() -> bool:
	if GameState.dialogue_active:
		return false
	for child in get_children():
		var scr: Script = child.get_script() as Script
		if scr != null and scr.get_global_name() == &"NpcDialogue":
			if child.has_method(&"is_player_in_range") and bool(child.call(&"is_player_in_range")):
				if child.has_method(&"open_dialogue") and bool(child.call(&"open_dialogue")):
					return true
	for child in get_children():
		var scr: Script = child.get_script() as Script
		if scr != null and scr.get_global_name() == &"GearSwitch":
			if child.has_method(&"is_player_in_range") and bool(child.call(&"is_player_in_range")):
				if child.has_method(&"open_dialogue") and bool(child.call(&"open_dialogue")):
					return true
	return false


func set_witness_clarity_override(val: float) -> void:
	_witness_clarity_override = clampf(val, 0.0, 1.0)
	_push_horror_uniforms()


func _on_hyperglitch_triggered(strength: float) -> void:
	trigger_hyperglitch(strength, false)


func _update_glitch_and_dread(delta: float) -> void:
	if _glitch_cooldown > 0.0:
		_glitch_cooldown = maxf(0.0, _glitch_cooldown - delta)
	if _glitch_impulse > 0.0:
		_glitch_impulse = maxf(0.0, _glitch_impulse - delta / GLITCH_DECAY_SEC)
	if not is_equal_approx(_dread_override, _dread_target):
		_dread_override = move_toward(_dread_override, _dread_target, _dread_rate * delta)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"set_dread_override", _dread_override)
	_push_horror_uniforms()


func _update_combat_audio_intensity() -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad == null or not ad.has_method(&"set_combat_intensity"):
		return
	var raw_intensity: float = 0.0
	if is_boss_health_visible():
		raw_intensity = maxf(raw_intensity, 0.88)
	if player != null:
		var near_count: int = 0
		for child: Node in get_children():
			if child == player or not (child is Node2D):
				continue
			if not child.has_method(&"take_damage"):
				continue
			if child.has_method(&"is_dead") and bool(child.call(&"is_dead")):
				continue
			if child.has_method(&"is_corpse") and bool(child.call(&"is_corpse")):
				continue
			if child.has_method(&"is_dissolving") and bool(child.call(&"is_dissolving")):
				continue
			if (child as Node2D).global_position.distance_to(player.global_position) <= 460.0:
				near_count += 1
		if near_count > 0:
			raw_intensity += minf(float(near_count) * 0.28, 0.72)
		if _phantom_director != null and _phantom_director.has_method(&"get_active_phantom"):
			var ph_val: Variant = _phantom_director.call(&"get_active_phantom")
			if is_instance_valid(ph_val) and ph_val is Node2D:
				if (ph_val as Node2D).global_position.distance_to(player.global_position) <= 520.0:
					raw_intensity = maxf(raw_intensity, 0.65)
		if player.sanity < 35.0:
			raw_intensity = maxf(raw_intensity, 0.35 * clampf((35.0 - player.sanity) / 35.0, 0.0, 1.0))
	if GameState.x_dim_active and x_dim_director != null and x_dim_director.get_transition_beat() == XDimensionDirector.TransitionBeat.ACTIVE_HOSTILE:
		raw_intensity = maxf(raw_intensity, 0.68)
	ad.call(&"set_combat_intensity", clampf(raw_intensity, 0.0, 1.0))


func _push_horror_uniforms() -> void:
	if darkness_rect == null:
		return
	var mat: ShaderMaterial = darkness_rect.material as ShaderMaterial
	if mat == null:
		return
	var eff_glitch: float = 0.0 if _cinematic_suppress_distortion else _glitch_impulse
	mat.set_shader_parameter(&"glitch_impulse", eff_glitch)
	mat.set_shader_parameter(&"dread_override", 0.0 if _cinematic_suppress_distortion else _dread_override)
	var tier: int = GameState.get_reckoning_tier()
	var ratio: float = GameState.get_assimilation_ratio()
	var vein: float = 0.0 if tier <= 0 else lerpf(0.18, 0.92, ratio)
	var w_clar: float = 0.0
	if _witness_clarity_override >= 0.0:
		w_clar = _witness_clarity_override
	elif GameState.has_flag(&"true_ending_witnessed") and tier < 2:
		w_clar = 0.55
	mat.set_shader_parameter(&"assimilation_vein", vein)
	mat.set_shader_parameter(&"witness_clarity", w_clar)


func _mount_hallucination_director() -> void:
	_hallucination_director = get_node_or_null("HallucinationDirector")
	if _hallucination_director == null and HALLUCINATION_DIRECTOR_SCRIPT != null:
		_hallucination_director = HALLUCINATION_DIRECTOR_SCRIPT.new() as Node
		_hallucination_director.name = &"HallucinationDirector"
		add_child(_hallucination_director)


func _mount_phantom_director() -> void:
	_phantom_director = get_node_or_null("PhantomDirector")
	if _phantom_director == null and PHANTOM_DIRECTOR_SCRIPT != null:
		_phantom_director = PHANTOM_DIRECTOR_SCRIPT.new() as Node
		_phantom_director.name = &"PhantomDirector"
		_phantom_director.set(&"is_haunted_zone", is_haunted_zone)
		_phantom_director.set(&"haunted_natural_phantom", haunted_natural_phantom)
		_phantom_director.set(&"haunted_warning_text", haunted_warning_text)
		_phantom_director.set(&"room_size", room_size)
		add_child(_phantom_director)
	if _phantom_director != null and player != null:
		_phantom_director.call(&"ensure_pursuing_phantom", player.global_position)
	if is_haunted_zone:
		show_sorrow_whisper(haunted_warning_text, 4.0)


func _mount_cinematic_director() -> void:
	_cinematic_director = get_node_or_null("CinematicDirector") as CinematicDirector
	if _cinematic_director == null and CINEMATIC_DIRECTOR_SCRIPT != null:
		_cinematic_director = CINEMATIC_DIRECTOR_SCRIPT.new() as CinematicDirector
		_cinematic_director.name = &"CinematicDirector"
		add_child(_cinematic_director)
	if _cinematic_director != null:
		_cinematic_director.setup(self)


func _mount_light_trail_manager() -> void:
	light_trail_manager = get_node_or_null("LightTrailManager") as LightTrailManager
	if light_trail_manager == null and LIGHT_TRAIL_MANAGER_SCRIPT != null:
		light_trail_manager = LIGHT_TRAIL_MANAGER_SCRIPT.new() as LightTrailManager
		light_trail_manager.name = &"LightTrailManager"
		add_child(light_trail_manager)


func _mount_x_dimension_director() -> void:
	x_dim_director = get_node_or_null("XDimensionDirector") as XDimensionDirector
	if x_dim_director == null and X_DIMENSION_DIRECTOR_SCRIPT != null:
		x_dim_director = X_DIMENSION_DIRECTOR_SCRIPT.new() as XDimensionDirector
		x_dim_director.name = &"XDimensionDirector"
		add_child(x_dim_director)
	if x_dim_director != null:
		x_dim_director.setup(self, player, light_trail_manager)


func _mount_world_wake_system() -> void:
	world_wake_system = get_node_or_null("WorldWakeSystem") as WorldWakeSystem
	if world_wake_system == null and WORLD_WAKE_SYSTEM_SCRIPT != null:
		world_wake_system = WORLD_WAKE_SYSTEM_SCRIPT.new() as WorldWakeSystem
		world_wake_system.name = &"WorldWakeSystem"
		add_child(world_wake_system)
	if world_wake_system != null:
		world_wake_system.setup(self, player, room_size)


func get_light_trail_manager() -> LightTrailManager:
	return light_trail_manager


func get_x_dimension_director() -> XDimensionDirector:
	return x_dim_director


func _on_player_shapeshifted(_form: StringName) -> void:
	if _phantom_director != null and player != null:
		var ph: Node2D = _phantom_director.call(&"on_player_shapeshifted", player.global_position) as Node2D
		if ph != null:
			show_sorrow_whisper("Something unseen just felt you shift...", 3.4)


func _on_form_state_changed(active_form: StringName, time_left: float, cooldown_left: float) -> void:
	if _player_hud != null and _player_hud.has_method(&"set_form_status"):
		_player_hud.call(&"set_form_status", GameState.last_consumed_form, active_form, time_left, cooldown_left)


func _on_ability_state_changed(selected_id: StringName, cooldown_left: float) -> void:
	if _player_hud != null and _player_hud.has_method(&"set_ability_status"):
		_player_hud.call(&"set_ability_status", selected_id, cooldown_left, GameState.consumed_guard_count, GameState.consumed_scientist_count)


func _on_nearby_corpse_changed(corpse_type: StringName) -> void:
	if _player_hud != null and _player_hud.has_method(&"set_consume_prompt"):
		_player_hud.call(&"set_consume_prompt", corpse_type)


func _on_phase_c_state_changed(_id: StringName) -> void:
	_refresh_phase_c_hud()


func _on_corpse_progress_changed(_ctype: StringName, _cnt: int) -> void:
	_refresh_phase_c_hud()


func _refresh_phase_c_hud() -> void:
	if _player_hud == null:
		return
	var active_f: StringName = &""
	var t_left: float = 0.0
	var f_cd: float = 0.0
	var ab_cd: float = 0.0
	if player != null and player.has_method(&"get_shapeshift_controller"):
		var sc: Node = player.call(&"get_shapeshift_controller") as Node
		if sc != null:
			active_f = StringName(sc.get(&"active_form"))
			t_left = float(sc.get(&"form_time_remaining"))
			f_cd = float(sc.get(&"transform_cooldown_remaining"))
	if player != null and player.has_method(&"get_ability_controller"):
		var ac: Node = player.call(&"get_ability_controller") as Node
		if ac != null:
			ab_cd = float(ac.call(&"get_cooldown_remaining"))
	if _player_hud.has_method(&"set_form_status"):
		_player_hud.call(&"set_form_status", GameState.last_consumed_form, active_f, t_left, f_cd)
	if _player_hud.has_method(&"set_ability_status"):
		_player_hud.call(&"set_ability_status", GameState.selected_ability, ab_cd, GameState.consumed_guard_count, GameState.consumed_scientist_count)


func _apply_spatial_gaslighting() -> void:
	var stage: int = clampi(maxi(GameState.get_seal_count(), int(GameState.has_boss_key) + int(GameState.r12_boss_dead)), 0, 3)
	_gaslighting_stage = stage
	if stage <= 0:
		return

	var base_max_rad: float = 0.72 * clampf(tighten_vignette_scale, 0.55, 1.0)
	match room_id:
		&"P5":
			var shrine: Node2D = get_node_or_null("RestCheckpoint") as Node2D
			var beacon: PointLight2D = get_node_or_null("RestCheckpoint/BeaconLight") as PointLight2D
			if beacon != null:
				beacon.energy *= lerpf(1.0, 0.55, float(stage) / 3.0)
			if shrine != null and get_node_or_null("GaslightShrineRoots") == null:
				var roots := Node2D.new()
				roots.name = &"GaslightShrineRoots"
				roots.z_index = -1
				roots.position = shrine.position
				var rot_scr: Script = load("res://scripts/environment/rot_prop.gd") as Script
				if rot_scr != null:
					for i in range(2 + stage):
						var tend := Node2D.new()
						tend.name = StringName("Root_%d" % i)
						tend.set_script(rot_scr)
						tend.set(&"kind", 6)
						tend.set(&"prop_seed", 5500 + i * 17)
						tend.set(&"prop_scale", 0.75 + 0.12 * float(i))
						tend.position = Vector2(-58.0 + float(i) * 34.0, -76.0)
						roots.add_child(tend)
				add_child(roots)
			_add_fog_alpha_delta(0.06 * float(stage))
			var burrow_lbl: Label = get_node_or_null("BurrowStubLabel") as Label
			if burrow_lbl != null:
				if stage >= 3:
					burrow_lbl.text = "THREE SEALS BROKEN -- ASCEND TO P9"
				elif stage == 2:
					burrow_lbl.text = "THE WALLS ARE BREATHING FASTER"
			if stage >= 2:
				_set_vignette_max_radius(base_max_rad * (0.84 if stage >= 3 else 0.90))
				_set_all_eyes_unblinking(self)
		&"P6":
			var voss_light: PointLight2D = get_node_or_null("TechnicianVoss/NpcLight") as PointLight2D
			if voss_light != null:
				voss_light.energy *= 0.65
			var lamp_l: Node2D = get_node_or_null("RotProps/BridgeLampL") as Node2D
			var lamp_r: Node2D = get_node_or_null("RotProps/BridgeLampR") as Node2D
			if lamp_l != null:
				lamp_l.position.x += 18.0
				lamp_l.modulate = Color(0.62, 0.54, 0.58, 1.0)
			if lamp_r != null:
				lamp_r.position.x -= 18.0
				lamp_r.modulate = Color(0.62, 0.54, 0.58, 1.0)
			_add_fog_alpha_delta(0.06 * float(stage))
			if stage >= 2:
				var voss_spr: Sprite2D = get_node_or_null("TechnicianVoss/Sprite2D") as Sprite2D
				if voss_spr != null:
					voss_spr.modulate = Color(0.34, 0.28, 0.32, 0.68)
					voss_spr.scale.y *= 0.55
					voss_spr.position.y += 18.0
		&"R_SCI":
			var jar_b: Node2D = get_node_or_null("HandDrawnArt/SpecimenJarB") as Node2D
			if jar_b != null:
				jar_b.modulate = Color(0.24, 0.20, 0.24, 0.65)
			var sci_light: PointLight2D = get_node_or_null("Scientist/NpcLight") as PointLight2D
			if sci_light != null:
				sci_light.energy *= 0.68
			_add_fog_alpha_delta(0.06 * float(stage))
			if stage >= 2:
				_set_all_eyes_unblinking(self)
				_dread_override = maxf(_dread_override, 0.12 * float(stage - 1))
				_dread_target = _dread_override
		&"P11":
			_add_fog_alpha_delta(0.05 * float(stage))
			_set_vignette_max_radius(base_max_rad * lerpf(1.0, 0.88, float(stage) / 3.0))
			_set_all_eyes_unblinking(self)
		&"P19":
			if stage >= 2 or GameState.seal_prison:
				_add_fog_alpha_delta(0.06)
				_set_all_eyes_unblinking(self)


func _apply_moral_bunker_reactivity() -> void:
	var tier: int = GameState.get_reckoning_tier()
	var assim: float = GameState.get_assimilation_ratio()
	var witness: bool = GameState.has_flag(&"true_ending_witnessed")
	var stage: int = _gaslighting_stage
	if stage <= 0 and tier <= 0 and not witness:
		return

	if REACTIVE_MEMORY_ROOMS.has(room_id) and get_node_or_null("ReactiveMemoryPlate") == null:
		var mem_stage: float = clampf(maxf(float(stage) / 3.0, maxf(assim, 0.55 if witness else 0.0)), 0.0, 1.0)
		var plate := Sprite2D.new()
		plate.name = &"ReactiveMemoryPlate"
		plate.texture = MEMORY_SEEPAGE_TEX
		plate.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		plate.z_index = -4
		plate.position = _get_memory_plate_pos()
		plate.scale = Vector2(2.2, 2.0)
		var sm := ShaderMaterial.new()
		sm.shader = MEMORY_WALL_SHADER
		sm.set_shader_parameter(&"memory_stage", mem_stage)
		sm.set_shader_parameter(&"assimilation", assim)
		plate.material = sm
		add_child(plate)

	match room_id:
		&"R1":
			if tier >= 1:
				var fresco: Node2D = get_node_or_null("HandDrawnArt/CivicFresco") as Node2D
				if fresco != null:
					fresco.modulate = Color(0.68, 0.62, 0.64, 0.85)
				_set_all_eyes_unblinking(self)
			if tier >= 2:
				_fire_once_reckon_whisper(&"seen_reckon_whisper_R1", "RECKON_TOAST_R1")
		&"R_SCI":
			if tier >= 2:
				for jname in ["SpecimenJarA", "SpecimenJarB", "SpecimenJarC"]:
					var jar: Node2D = get_node_or_null("HandDrawnArt/" + jname) as Node2D
					if jar != null:
						jar.modulate = Color(0.45, 0.36, 0.40, 0.78)
				_set_all_eyes_unblinking(self)
		&"P5":
			if tier >= 2:
				var beacon: PointLight2D = get_node_or_null("RestCheckpoint/BeaconLight") as PointLight2D
				if beacon != null:
					beacon.color = Color(0.65, 0.25, 0.28, 1.0)
				_fire_once_reckon_whisper(&"seen_reckon_whisper_P5", "RECKON_TOAST_P5")
		&"P6":
			if tier >= 2:
				var vlight: PointLight2D = get_node_or_null("TechnicianVoss/NpcLight") as PointLight2D
				if vlight != null:
					vlight.energy *= 0.58
				_add_fog_alpha_delta(0.05)
		&"P11", &"P21":
			if tier >= 1 or witness:
				_set_all_eyes_unblinking(self)
		&"R17":
			if tier >= 1 or witness:
				_set_all_eyes_unblinking(self)
			if witness and tier < 2:
				_witness_clarity_override = 0.62
			if tier >= 2:
				_fire_once_reckon_whisper(&"seen_reckon_whisper_R17", "RECKON_TOAST_R17")
	_push_horror_uniforms()


func _get_memory_plate_pos() -> Vector2:
	match room_id:
		&"P5":
			return Vector2(760.0, 820.0)
		&"P6":
			return Vector2(980.0, 380.0)
		&"R_SCI":
			return Vector2(740.0, 460.0)
		&"P11":
			return Vector2(1180.0, 440.0)
		&"P21":
			return Vector2(820.0, 420.0)
		&"R17":
			return Vector2(800.0, 440.0)
		_:
			return Vector2(room_size.x * 0.5, room_size.y * 0.55)


func _fire_once_reckon_whisper(flag_name: StringName, text_key: String) -> void:
	if GameState.has_flag(flag_name):
		return
	GameState.set_flag(flag_name, true)
	var msg: String = DialogueRunner.localize_static(text_key)
	if not msg.begins_with("<MISSING:"):
		show_sorrow_whisper(msg, 4.2)


func _add_fog_alpha_delta(extra: float) -> void:
	var atmo: Node = get_node_or_null("BunkerAtmosphere")
	if atmo == null:
		return
	var next_alpha: float = clampf(float(atmo.get(&"fog_alpha")) + extra, 0.0, 0.85)
	atmo.set(&"fog_alpha", next_alpha)
	var fog_rect: ColorRect = atmo.get_node_or_null("FogOverlay") as ColorRect
	if fog_rect != null and fog_rect.material is ShaderMaterial:
		(fog_rect.material as ShaderMaterial).set_shader_parameter(&"fog_alpha", next_alpha)


func _set_vignette_max_radius(radius: float) -> void:
	if darkness_rect == null:
		return
	var mat: ShaderMaterial = darkness_rect.material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter(&"max_radius", clampf(radius, 0.25, 1.0))


func _set_all_eyes_unblinking(node: Node) -> void:
	var scr: Script = node.get_script() as Script
	if scr != null and scr.get_global_name() == &"WatchingEye":
		node.set(&"unblinking", true)
	for child in node.get_children():
		_set_all_eyes_unblinking(child)


func _ensure_hud_overlay() -> void:
	if _hud_layer == null:
		_hud_layer = CanvasLayer.new()
		_hud_layer.name = &"RoomHudLayer"
		_hud_layer.layer = 12

		_player_hud = PlayerHUD.new()
		_player_hud.name = &"PlayerHUD"
		_hud_layer.add_child(_player_hud)

		if _dialogue_box == null:
			_dialogue_box = DialogueBox.new()
			_dialogue_box.name = &"DialogueBox"

		if _death_overlay == null:
			_death_overlay = DeathOverlay.new()
			_death_overlay.name = &"DeathOverlay"
			if not _death_overlay.finished.is_connected(_on_death_overlay_finished):
				_death_overlay.finished.connect(_on_death_overlay_finished)

		_toast_label = _make_hud_label(&"ToastLabel", 0.12, 0.20, 18, Color(0.227, 1.0, 0.612, 1.0))
		_title_label = _make_hud_label(&"BossTitleLabel", 0.05, 0.12, 20, Color(0.84, 0.88, 0.85, 1.0))
		_whisper_label = _make_hud_label(&"SorrowWhisperLabel", 0.80, 0.88, 17, Color(0.76, 0.82, 0.79, 1.0))

		_boss_bar_root = Control.new()
		_boss_bar_root.name = &"BossHealthBar"
		_boss_bar_root.anchor_left = 0.24
		_boss_bar_root.anchor_right = 0.76
		_boss_bar_root.anchor_top = 0.905
		_boss_bar_root.anchor_bottom = 0.965
		_boss_bar_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_boss_bar_root.visible = false
		_hud_layer.add_child(_boss_bar_root)

		_boss_bar_name = Label.new()
		_boss_bar_name.name = &"BossBarName"
		_boss_bar_name.anchor_left = 0.0
		_boss_bar_name.anchor_right = 1.0
		_boss_bar_name.anchor_top = 0.0
		_boss_bar_name.anchor_bottom = 0.56
		_boss_bar_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_boss_bar_name.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		_boss_bar_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_boss_bar_name.add_theme_font_size_override(&"font_size", 14)
		_boss_bar_name.add_theme_color_override(&"font_color", Color(0.490, 0.522, 0.482, 1.0)) # #7D857B
		_boss_bar_name.add_theme_color_override(&"font_outline_color", Color(0.016, 0.012, 0.020, 1.0)) # #040305
		_boss_bar_name.add_theme_constant_override(&"outline_size", 3)
		_boss_bar_root.add_child(_boss_bar_name)

		var bar_border := ColorRect.new()
		bar_border.name = &"BossBarBorder"
		bar_border.color = Color(0.016, 0.012, 0.020, 0.95) # #040305
		bar_border.anchor_left = 0.0
		bar_border.anchor_right = 1.0
		bar_border.anchor_top = 0.62
		bar_border.anchor_bottom = 0.62
		bar_border.offset_top = 0.0
		bar_border.offset_bottom = 12.0
		bar_border.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_boss_bar_root.add_child(bar_border)

		var bar_track := ColorRect.new()
		bar_track.name = &"BossBarTrack"
		bar_track.color = Color(0.090, 0.039, 0.059, 0.96) # #170A0F
		bar_track.anchor_left = 0.0
		bar_track.anchor_right = 1.0
		bar_track.anchor_top = 0.0
		bar_track.anchor_bottom = 1.0
		bar_track.offset_left = 1.0
		bar_track.offset_right = -1.0
		bar_track.offset_top = 1.0
		bar_track.offset_bottom = -1.0
		bar_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_border.add_child(bar_track)

		_boss_bar_fill = ColorRect.new()
		_boss_bar_fill.name = &"BossBarFill"
		_boss_bar_fill.color = Color(0.651, 0.204, 0.204, 1.0) # #A63434
		_boss_bar_fill.anchor_left = 0.0
		_boss_bar_fill.anchor_right = 1.0
		_boss_bar_fill.anchor_top = 0.0
		_boss_bar_fill.anchor_bottom = 1.0
		_boss_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_track.add_child(_boss_bar_fill)

	if _room_ready_entered:
		if _hud_layer != null and _hud_layer.get_parent() == null:
			add_child(_hud_layer)
		if _dialogue_box != null and _dialogue_box.get_parent() == null:
			add_child(_dialogue_box)
		if _death_overlay != null and _death_overlay.get_parent() == null:
			add_child(_death_overlay)


func _make_hud_label(lbl_name: StringName, top_a: float, bot_a: float, font_sz: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.name = lbl_name
	lbl.z_index = 9
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.anchor_left = 0.06
	lbl.anchor_right = 0.94
	lbl.anchor_top = top_a
	lbl.anchor_bottom = bot_a
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override(&"font_size", font_sz)
	lbl.add_theme_color_override(&"font_color", col)
	lbl.add_theme_color_override(&"font_outline_color", Color(0.02, 0.03, 0.03, 0.98))
	lbl.add_theme_constant_override(&"outline_size", 5)
	lbl.visible = false
	_hud_layer.add_child(lbl)
	return lbl


func _update_label_fade(lbl: Label, timer_val: float, dur: float, peak_alpha: float) -> void:
	if lbl == null:
		return
	if timer_val <= 0.0:
		lbl.visible = false
		lbl.modulate.a = 0.0
		return
	var elapsed: float = dur - timer_val
	var alpha: float = peak_alpha
	if elapsed < 0.28:
		alpha *= elapsed / 0.28
	elif timer_val < 0.75:
		alpha *= timer_val / 0.75
	lbl.modulate = Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, peak_alpha))


func _push_camera_offset_to_shader() -> void:
	if darkness_rect == null:
		return
	var mat: ShaderMaterial = darkness_rect.material as ShaderMaterial
	if mat == null:
		return
	var cam: Camera2D = get_viewport().get_camera_2d()
	if cam != null:
		mat.set_shader_parameter(&"camera_offset_px", cam.get_screen_center_position())


func _on_sanity_changed(current_sanity: float, max_sanity_val: float) -> void:
	GameState.sanity = current_sanity
	GameState.max_sanity = max_sanity_val
	if _player_hud != null:
		_player_hud.set_light(current_sanity, max_sanity_val)
	AudioController.update_sanity_audio(current_sanity)
	super._on_sanity_changed(current_sanity, max_sanity_val)


func _on_hearts_changed(current_hearts: int, max_hearts_val: int) -> void:
	if _player_hud != null:
		_player_hud.set_hearts(current_hearts, max_hearts_val)


func _on_pebbles_changed(count: int) -> void:
	if _player_hud != null:
		_player_hud.set_pebbles(count, GameState.pebble_box_collected)


func _on_grace_state_changed(active: bool, remaining_sec: float) -> void:
	if _player_hud != null:
		_player_hud.set_grace_state(active, remaining_sec)


func _on_heal_progress_changed(progress: float, active: bool) -> void:
	if _player_hud != null:
		_player_hud.set_heal_progress(progress, active)


func _on_parry_state_changed(active: bool) -> void:
	if _player_hud != null:
		_player_hud.set_parry_active(active)


func _on_sanity_rewarded(amount: float) -> void:
	if player != null:
		player.restore_sanity(amount)
		player.set_hearts(GameState.hearts)


func get_death_overlay() -> DeathOverlay:
	return _death_overlay


func _on_player_died() -> void:
	if _death_in_progress:
		return
	_death_in_progress = true
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method(&"clear_stack"):
		ui.call(&"clear_stack", false)
	GameState.record_player_death()
	GameState.death_overlay_active = true
	trigger_hyperglitch(0.65 if GameState.reduce_flashing else 1.0, true)
	add_camera_trauma(0.45 if GameState.reduce_flashing else 0.75)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		if ad.has_method(&"play_death_toll"):
			ad.call(&"play_death_toll")
		else:
			ad.call(&"play_psycho", &"flatline_sag", -5.0)
	_ensure_hud_overlay()
	if _death_overlay != null:
		_death_overlay.show_death_quote(DeathQuotes.next_quote())
	else:
		_death_timer = respawn_delay


func _on_death_overlay_finished() -> void:
	if not _death_in_progress:
		return
	_death_in_progress = false
	GameState.death_overlay_active = false
	GameState.reset_for_respawn()


func _place_player_at_spawn() -> void:
	if player == null:
		return
	var spawns := get_node_or_null("Spawns")
	if spawns == null:
		return

	var target_marker: Marker2D = null
	if not GameState.next_spawn.is_empty():
		target_marker = spawns.get_node_or_null(NodePath(GameState.next_spawn)) as Marker2D
	if target_marker == null:
		target_marker = spawns.get_node_or_null("start") as Marker2D
	if target_marker == null:
		for child in spawns.get_children():
			if child is Marker2D:
				target_marker = child as Marker2D
				break

	if target_marker != null:
		player.global_position = target_marker.global_position
		player.reset_physics_interpolation()


func _configure_camera() -> void:
	if player == null:
		return
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam == null:
		return
	_player_camera = cam
	cam.limit_left = 0
	cam.limit_top = 0
	cam.limit_right = int(room_size.x)
	cam.limit_bottom = int(room_size.y)
	_base_cam_zoom = cam.zoom
	reset_camera_look_ahead()
	cam.reset_smoothing()
	cam.force_update_scroll()
