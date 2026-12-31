extends Node
## Chapter 01 8-bus horror audio director autoload (strict GDScript 2.0, delta-only, headless-safe).

const BUS_AMBIENCE: StringName = &"Ambience"
const BUS_AMBIENCE_DUCK: StringName = &"AmbienceDuck"
const BUS_SFX: StringName = &"SFX"
const BUS_VOICES: StringName = &"Voices"
const BUS_HEARTSUB: StringName = &"HeartSub"
const BUS_PSYCHO: StringName = &"Psycho"
const BUS_UI: StringName = &"UI"
const BUS_MOMENTS: StringName = &"Moments"
const SFX_POOL_SIZE: int = 10
const SPATIAL_SFX_POOL_SIZE: int = 8
const SILENCE_DB: float = -80.0
const DUCK_DB: float = -6.0
const MOMENT_DUCK_DB: float = -10.0
const MOMENT_FADE_OUT_SEC: float = 0.65
const DUCK_DURATION: float = 1.8
const FOOTSTEP_BASE_DB: float = -22.0
const FOOTSTEP_SCALE: float = 1.0
const ECHO_OFFSET_DB: float = -7.0
const JUMP_WHOOSH_DB: float = -17.5
const WALL_KICK_DB: float = -16.5
const TURN_WHIP_DB: float = -24.5
const LAND_SOFT_DB: float = -20.5
const LAND_HEAVY_DB: float = -15.5
const SURFACE_STONE: StringName = &"stone"
const SURFACE_TILE: StringName = &"tile"
const SURFACE_METAL: StringName = &"metal_grate"
const SURFACE_WET: StringName = &"wet_sludge"
const SURFACE_ROT: StringName = &"organic_rot"
const SURFACE_STEMS: Dictionary = {
	&"stone": ["step_stone_01", "step_stone_02", "step_stone_03", "step_stone_04"],
	&"tile": ["step_tile_01", "step_tile_02", "step_tile_03", "step_tile_04"],
	&"metal_grate": ["step_metal_01", "step_metal_02", "step_metal_03", "step_metal_04"],
	&"wet_sludge": ["step_wet_01", "step_wet_02", "step_wet_03", "step_wet_04"],
	&"organic_rot": ["step_rot_01", "step_rot_02", "step_rot_03", "step_rot_04"],
}
const BEEP_CADENCE: Array[float] = [2.4, 4.9, 3.8, 5.7, 4.3]
const LOOP_KEYS: Array[StringName] = [
	&"civic_skull_drone",
	&"industrial_thought_loop",
	&"biome_lake_ambience",
	&"biome_forest_ambience",
	&"biome_ice_ambience",
	&"biome_bloodmoon_wind",
	&"tension_pulse_loop",
]
const LAKE_ROOMS: Array[String] = ["P16", "P17", "R16"]
const FOREST_ROOMS: Array[String] = ["P18", "P19", "P20", "P21"]
const ICE_ROOMS: Array[String] = ["P22", "P23"]
const ICY_FOOTSTEP_ROOMS: Array[String] = ["P22", "P23", "P24"]
const CIVIC_ROOMS: Array[String] = ["R1", "P1", "P2", "P3", "P4", "P5", "P6", "P16", "P17", "R16", "R17"]
const LAB_ROOMS: Array[String] = ["R_SCI", "P10", "P11", "R12", "P18", "P19", "P20", "P21"]
const CRYPT_ROOMS: Array[String] = ["P14", "R15", "P22", "P23"]
const BLOOD_MOON_ROOMS: Array[String] = ["P25", "P26"]
const SILENCE_ROOMS: Array[String] = ["R8", "P9", "P24", "P27"]
const WET_ROOMS: Array[String] = ["R8", "P14", "R15", "P16", "P17", "R16", "P22", "P23"]
const MANIFEST_BY_DIR: Dictionary = {
	"ambience": [
		"civic_skull_drone", "industrial_thought_loop",
		"biome_lake_ambience", "biome_forest_ambience", "biome_ice_ambience", "biome_bloodmoon_wind", "tension_pulse_loop",
		"creepy_ambi_groan_01", "creepy_ambi_groan_02", "cistern_bell", "wet_drip_01", "wet_drip_02",
	],
	"psycho": ["uncomfortable_beep_pulse", "flatline_sag", "bowed_metal_sting", "heartbeat_thud", "phantom_sob", "phantom_step", "shoebill_sonic_scream"],
	"foley": [
		"step_stone_01", "step_stone_02", "step_stone_03", "step_stone_04",
		"step_tile_01", "step_tile_02", "step_tile_03", "step_tile_04",
		"step_metal_01", "step_metal_02", "step_metal_03", "step_metal_04",
		"step_wet_01", "step_wet_02", "step_wet_03", "step_wet_04",
		"step_rot_01", "step_rot_02", "step_rot_03", "step_rot_04",
		"land_soft", "land_heavy", "jump_swish", "wall_kick_swish", "turn_whip", "eye_wet_blink",
		"shard_fire", "shard_poison_fire", "melee_slash", "flesh_impact", "bayer_dissolve", "gear_tendon_snap",
		"shrine_vigil_chime", "pickup_vial_clink", "bulkhead_slam", "door_fade_whoosh", "hyperglitch_tear", "false_horizon_shudder",
		"shoebill_bill_clack", "shoebill_wing_sever", "shoebill_rubble_rip", "ice_crunch_step",
		"parry_glint_cue", "unparryable_warn_cue", "parry_clang_impact",
		"mv_burrow_breach", "mv_sonar_echo", "mv_bridge_crumble", "mv_updraft_gust", "mv_shapeshift_morph",
		"mv_cache_unlock", "mv_hazard_undertow", "mv_hazard_spore", "mv_hazard_frost", "mv_hazard_eclipse",
	],
	"voices": ["evp_human_01", "evp_human_02", "evp_choir_weep_01", "evp_choir_weep_02", "evp_rat_chitter", "evp_whisper_breath"],
	"moments": [
		"moment_awakening", "moment_vista_hollow", "moment_boss_matriarch",
		"moment_boss_ratking", "moment_boss_shoebill", "moment_wing_sever", "moment_funeral_requiem",
		"death_toll",
	],
	"xdim": ["dry_click", "low_inhale", "stone_scrape", "segment_rattle", "short_silence", "death_rattle"],
}

var _streams: Dictionary = {}
var _surface_randomizers: Dictionary[StringName, AudioStreamRandomizer] = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _amb_bus_idx: int = -1
var _amb_duck_bus_idx: int = -1
var _amb_lpf: AudioEffectLowPassFilter = null
var _amb_dist: AudioEffectDistortion = null
var _amb_dist_idx: int = -1
var _amb_active: AudioStreamPlayer = null
var _amb_fade: AudioStreamPlayer = null
var _tension_player: AudioStreamPlayer = null
var _sync_stream: AudioStreamSynchronized = null
var _creepy_player: AudioStreamPlayer = null
var _voice_player: AudioStreamPlayer = null
var _heart_player: AudioStreamPlayer = null
var _beep_player: AudioStreamPlayer = null
var _psycho_player: AudioStreamPlayer = null
var _moment_player: AudioStreamPlayer = null
var _moment_active: bool = false
var _moment_fade_out: bool = false
var _moment_cur_db: float = -2.0
var _moment_fade_rate: float = 120.0
var _active_moment_key: StringName = &""
var _death_player: AudioStreamPlayer = null
var _death_fade_out: bool = false
var _death_cur_db: float = -1.0
var _death_fade_rate: float = 120.0
var _death_toll_count: int = 0
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _spatial_sfx_pool: Array[AudioStreamPlayer2D] = []
var _spatial_sfx_cursor: int = 0
var _spatial_sfx_count: int = 0
var _last_spatial_pos: Vector2 = Vector2.ZERO
var _slider_values: Dictionary[StringName, float] = {}
var _current_room: String = ""
var _active_drone_key: StringName = &""
var _is_lab_room: bool = false
var _is_civic_room: bool = false
var _is_crypt_room: bool = false
var _is_blood_moon_room: bool = false
var _biome_silence: bool = false
var _funeral_silence_t: float = 0.0
var _temp_silence_timer: float = 0.0
var _dread_override: float = 0.0
var _mental_strain: float = 0.0
var _raw_intensity: float = 0.0
var _smoothed_intensity: float = 0.0
var _intensity_tier: int = 0
var _tension_db: float = SILENCE_DB
var _bm_wind_db: float = SILENCE_DB
var _blood_moon_wind_active: bool = false
var _amb_base_db: float = -18.0
var _amb_target_db: float = -18.0
var _amb_current_db: float = -18.0
var _amb_crossfade: float = 1.0
var _duck_timer: float = 0.0
var _duck_current_db: float = 0.0
var _lpf_current_hz: float = 18000.0
var _dist_current_drive: float = 0.0
var _heart_timer: float = 0.0
var _beep_timer: float = 1.8
var _beep_idx: int = 0
var _drip_timer: float = 9.0
var _groan_timer: float = 22.0
var _bell_timer: float = 28.0
var _shoebill_echo_timer: float = 18.0
var _eye_blink_cd: float = 0.0
var _hyperglitch_cd: float = 0.0
var _step_toggle: int = 0
var _voice_toggle: int = 0
var _echo_queue: Array[float] = []
var _beep_count: int = 0
var _heart_count: int = 0
var _echo_fired_count: int = 0
var _hyperglitch_sfx_count: int = 0
var _jump_count: int = 0
var _wall_kick_count: int = 0
var _footstep_count: int = 0
var _last_footstep_surface: StringName = SURFACE_STONE
var _xdim_cue_counts: Dictionary = {}
var _last_xdim_cue: StringName = &""
var _has_played_any: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 441007
	_cache_bus_effects()
	_load_all_streams()
	_build_players()
	_suppress_legacy_audio_controller()
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_signal(&"hyperglitch_triggered"):
		var cb := Callable(self, &"_on_hyperglitch_triggered")
		if not gs.is_connected(&"hyperglitch_triggered", cb):
			gs.connect(&"hyperglitch_triggered", cb)


func _exit_tree() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_signal(&"hyperglitch_triggered"):
		var cb := Callable(self, &"_on_hyperglitch_triggered")
		if gs.is_connected(&"hyperglitch_triggered", cb):
			gs.disconnect(&"hyperglitch_triggered", cb)
	for p in [_amb_active, _amb_fade, _creepy_player, _voice_player, _heart_player, _beep_player, _psycho_player, _tension_player, _moment_player, _death_player]:
		if p != null:
			if p.playing:
				p.stop()
			p.stream = null
	for p in _sfx_pool:
		if p != null:
			if p.playing:
				p.stop()
			p.stream = null
	for p2d in _spatial_sfx_pool:
		if p2d != null:
			if p2d.playing:
				p2d.stop()
			p2d.stream = null
	_amb_active = null
	_amb_fade = null
	_creepy_player = null
	_voice_player = null
	_heart_player = null
	_beep_player = null
	_psycho_player = null
	_moment_player = null
	_death_player = null
	_tension_player = null
	_sfx_pool.clear()
	_spatial_sfx_pool.clear()
	_streams.clear()
	_surface_randomizers.clear()
	_sync_stream = null
	_amb_lpf = null
	_amb_dist = null
	if _has_played_any:
		AudioServer.lock()
		AudioServer.unlock()
		OS.delay_msec(120)

func _process(delta: float) -> void: step_simulation(delta)
func is_wet_room() -> bool: return WET_ROOMS.has(_current_room)
func set_dread_override(value: float) -> void: _dread_override = clampf(value, 0.0, 1.0)
func set_combat_intensity(raw: float) -> void: _raw_intensity = clampf(raw, 0.0, 1.0)
func get_smoothed_intensity() -> float: return _smoothed_intensity
func get_intensity_tier() -> int: return _intensity_tier
func get_tension_sync_stream() -> AudioStreamSynchronized: return _sync_stream
func get_tension_layer_db() -> float: return _tension_db
func get_blood_moon_wind_db() -> float: return _bm_wind_db
func get_spatial_sfx_count() -> int: return _spatial_sfx_count
func get_last_spatial_position() -> Vector2: return _last_spatial_pos
func get_spatial_pool() -> Array[AudioStreamPlayer2D]: return _spatial_sfx_pool
func set_bus_volume_slider(bus_name: StringName, slider01: float) -> void:
	var gain: float = clampf(slider01, 0.0, 1.0)
	_slider_values[bus_name] = gain
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	AudioServer.set_bus_mute(idx, gain <= 0.0)
	if gain > 0.0:
		AudioServer.set_bus_volume_linear(idx, gain * gain)
	if bus_name == BUS_AMBIENCE:
		var m_idx: int = AudioServer.get_bus_index(BUS_MOMENTS)
		if m_idx >= 0:
			AudioServer.set_bus_mute(m_idx, gain <= 0.0)
			if gain > 0.0:
				AudioServer.set_bus_volume_linear(m_idx, gain * gain)
func get_bus_volume_slider(bus_name: StringName) -> float: return float(_slider_values.get(bus_name, 1.0))
func set_funeral_silence(progress_t: float) -> void: _funeral_silence_t = clampf(progress_t, 0.0, 1.0)
func trigger_silence(duration: float = 3.0) -> void: _temp_silence_timer = maxf(_temp_silence_timer, duration)
func queue_echo_footstep(delay: float = 0.45) -> void: _echo_queue.append(maxf(delay, 0.01))
func get_loaded_count() -> int: return _streams.size()
func get_stream(key: StringName) -> AudioStream: return _streams.get(key) as AudioStream
func get_mental_strain() -> float: return _mental_strain
func get_ambience_target_db() -> float: return _amb_target_db
func get_ambience_bus_db() -> float:
	var duck_idx: int = _amb_duck_bus_idx if _amb_duck_bus_idx >= 0 else _amb_bus_idx
	return AudioServer.get_bus_volume_db(duck_idx) if duck_idx >= 0 else _duck_current_db
func get_ambience_lowpass_hz() -> float: return _lpf_current_hz
func get_ambience_distortion() -> float: return _dist_current_drive
func get_beep_count() -> int: return _beep_count
func get_heartbeat_count() -> int: return _heart_count
func get_echo_fired_count() -> int: return _echo_fired_count
func get_hyperglitch_sfx_count() -> int: return _hyperglitch_sfx_count
func get_jump_count() -> int: return _jump_count
func get_wall_kick_count() -> int: return _wall_kick_count
func get_footstep_count() -> int: return _footstep_count
func get_last_footstep_surface() -> StringName: return _last_footstep_surface
func get_xdim_cue_count(key: StringName) -> int: return int(_xdim_cue_counts.get(key, 0))
func get_last_xdim_cue() -> StringName: return _last_xdim_cue
func get_surface_randomizer(surface: StringName) -> AudioStreamRandomizer: return _surface_randomizers.get(surface) as AudioStreamRandomizer
func get_footstep_db() -> float: return FOOTSTEP_BASE_DB + linear_to_db(FOOTSTEP_SCALE)
func get_echo_footstep_db() -> float: return get_footstep_db() + ECHO_OFFSET_DB
func is_ducking() -> bool: return _moment_active or _duck_timer > 0.0 or _duck_current_db < -0.5
func is_moment_cue_playing() -> bool: return _moment_active and _moment_player != null and _moment_player.playing
func get_active_moment_cue() -> StringName: return _active_moment_key
func get_death_toll_count() -> int: return _death_toll_count
func is_death_toll_playing() -> bool: return _death_player != null and _death_player.playing

func resolve_room_surface(room_id: String = "") -> StringName:
	var rid: String = _current_room if room_id.is_empty() else room_id
	match rid:
		"R_SCI", "P10", "P11", "R12", "R17", "P18", "P20", "P21":
			return SURFACE_TILE
		"P5", "P9", "P19":
			return SURFACE_METAL
		"R8", "P16", "P17", "R16":
			return SURFACE_WET
		"P14", "R15", "P13", "P22", "P23", "P24":
			return SURFACE_ROT
		"P25", "P26", "P27":
			return SURFACE_STONE
		_:
			return SURFACE_STONE

func resolve_audio_path(subdir: String, filename: String) -> String:
	var override_path: String = "res://assets/audio/cc0_overrides/" + filename
	return override_path if ResourceLoader.exists(override_path) else "res://assets/audio/ch01/" + subdir + "/" + filename

func step_simulation(delta: float) -> void:
	if delta <= 0.0:
		return
	_eye_blink_cd = maxf(0.0, _eye_blink_cd - delta)
	_hyperglitch_cd = maxf(0.0, _hyperglitch_cd - delta)
	_temp_silence_timer = maxf(0.0, _temp_silence_timer - delta)
	_update_ducking(delta)
	_update_ambience_mix(delta)
	_update_mental_strain(delta)
	_update_adaptive_intensity(delta)
	_update_clinical_beep(delta)
	_update_ambient_emitters(delta)
	_update_echo_queue(delta)

func enter_room(room_id: String) -> void:
	_suppress_legacy_audio_controller()
	_current_room = room_id
	_is_civic_room = CIVIC_ROOMS.has(room_id)
	_is_lab_room = LAB_ROOMS.has(room_id)
	_is_crypt_room = CRYPT_ROOMS.has(room_id)
	_is_blood_moon_room = BLOOD_MOON_ROOMS.has(room_id)
	_biome_silence = SILENCE_ROOMS.has(room_id)
	_blood_moon_wind_active = false
	if room_id != "P13":
		_funeral_silence_t = 0.0
	_temp_silence_timer = 0.0
	_echo_queue.clear()
	stop_moment_cue(0.25)
	stop_death_toll(0.35)
	var target_drone: StringName = &""
	var pitch: float = 1.0
	if _biome_silence:
		_amb_base_db = -18.0
		_amb_target_db = SILENCE_DB
	else:
		if LAKE_ROOMS.has(room_id):
			target_drone = &"biome_lake_ambience"
			pitch = 1.0
			_amb_base_db = -18.5
		elif FOREST_ROOMS.has(room_id):
			target_drone = &"biome_forest_ambience"
			pitch = 1.0
			_amb_base_db = -18.5
		elif ICE_ROOMS.has(room_id):
			target_drone = &"biome_ice_ambience"
			pitch = 1.0
			_amb_base_db = -18.0
		elif _is_blood_moon_room:
			target_drone = &"civic_skull_drone"
			pitch = 0.78
			_amb_base_db = -18.0
			_blood_moon_wind_active = true
		elif _is_lab_room:
			target_drone = &"industrial_thought_loop"
			pitch = 1.0
			_amb_base_db = -19.0
		elif _is_civic_room or _is_crypt_room or room_id == "P13":
			target_drone = &"civic_skull_drone"
			pitch = 0.85 if _is_crypt_room else (0.92 if room_id == "P13" else 1.0)
			_amb_base_db = -21.0 if room_id == "P13" else -18.0
		else:
			_amb_base_db = -18.0
		if not target_drone.is_empty() and not _streams.has(target_drone):
			target_drone = &"civic_skull_drone"
		if target_drone.is_empty():
			_amb_target_db = SILENCE_DB
		else:
			_switch_drone(target_drone, pitch)
			_amb_target_db = _amb_base_db
	_drip_timer = _rng.randf_range(7.0, 15.0)
	_groan_timer = _rng.randf_range(18.0, 34.0)
	_bell_timer = _rng.randf_range(26.0, 38.0)
	_shoebill_echo_timer = _rng.randf_range(14.0, 24.0)
	_beep_timer = BEEP_CADENCE[_beep_idx % BEEP_CADENCE.size()]

func reset_audio_state() -> void:
	_echo_queue.clear()
	_temp_silence_timer = 0.0
	_dread_override = 0.0
	_raw_intensity = 0.0
	_smoothed_intensity = 0.0
	_intensity_tier = 0
	_tension_db = SILENCE_DB
	_bm_wind_db = SILENCE_DB
	_blood_moon_wind_active = false
	_funeral_silence_t = 0.0
	_duck_timer = 0.0
	_duck_current_db = 0.0
	_beep_idx = 0
	_heart_timer = 0.0
	_active_drone_key = &""
	_xdim_cue_counts.clear()
	_last_xdim_cue = &""
	stop_moment_cue(0.0)
	stop_death_toll(0.0)
	if _amb_duck_bus_idx >= 0:
		AudioServer.set_bus_volume_db(_amb_duck_bus_idx, 0.0)
	if _sync_stream != null:
		_sync_stream.set_sync_stream_volume(0, SILENCE_DB)
		_sync_stream.set_sync_stream_volume(1, SILENCE_DB)
	if _tension_player != null and _tension_player.playing:
		_tension_player.stop()
	enter_room("R1")

func play_sfx(key: StringName, volume_db: float = -4.0, pitch_jitter: float = 0.04, bus_name: StringName = BUS_SFX, pitch_base: float = 1.0) -> void:
	_fire_sfx_stream(_streams.get(key) as AudioStream, volume_db, maxf(0.25, pitch_base + _rng.randf_range(-pitch_jitter, pitch_jitter)), bus_name)

func play_sfx_at(key: StringName, world_pos: Vector2, volume_db: float = -4.0, pitch_jitter: float = 0.04, bus_name: StringName = BUS_SFX, pitch_base: float = 1.0) -> void:
	var stream: AudioStream = _streams.get(key) as AudioStream
	if stream == null or _spatial_sfx_pool.is_empty():
		return
	var p: AudioStreamPlayer2D = _spatial_sfx_pool[_spatial_sfx_cursor]
	_spatial_sfx_cursor = (_spatial_sfx_cursor + 1) % _spatial_sfx_pool.size()
	p.global_position = world_pos
	p.bus = _safe_bus(bus_name)
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = maxf(0.25, pitch_base + _rng.randf_range(-pitch_jitter, pitch_jitter))
	p.play()
	_has_played_any = true
	_spatial_sfx_count += 1
	_last_spatial_pos = world_pos

func _fire_sfx_stream(stream: AudioStream, volume_db: float, pitch: float, bus_name: StringName = BUS_SFX) -> void:
	if stream == null or _sfx_pool.is_empty():
		return
	var p: AudioStreamPlayer = _sfx_pool[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_pool.size()
	p.bus = _safe_bus(bus_name)
	_fire_player(p, stream, volume_db, maxf(0.25, pitch))

func play_psycho(key: StringName, volume_db: float = -10.0, pitch_scale: float = 1.0) -> void:
	_fire_player(_psycho_player, _streams.get(key) as AudioStream, volume_db, pitch_scale)

func play_xdim_cue(key: StringName, world_pos: Vector2 = Vector2.INF, volume_db: float = -6.0, pitch_base: float = 1.0) -> void:
	_last_xdim_cue = key
	_xdim_cue_counts[key] = int(_xdim_cue_counts.get(key, 0)) + 1
	if key == &"short_silence":
		play_psycho(key, volume_db, pitch_base)
	elif world_pos.is_finite():
		play_sfx_at(key, world_pos, volume_db, 0.05, BUS_SFX, pitch_base)
	else:
		play_sfx(key, volume_db, 0.05, BUS_SFX, pitch_base)

func play_moment_cue(key: StringName, volume_db: float = -2.0) -> bool:
	var stream: AudioStream = _streams.get(key) as AudioStream
	if stream == null or _moment_player == null:
		return false
	_moment_cur_db = volume_db
	_moment_fade_out = false
	_moment_active = true
	_active_moment_key = key
	_moment_player.bus = _safe_bus(BUS_MOMENTS)
	_fire_player(_moment_player, stream, volume_db, 1.0)
	return true

func stop_moment_cue(fade_sec: float = MOMENT_FADE_OUT_SEC) -> void:
	_moment_active = false
	if _moment_player == null:
		_moment_fade_out = false
		_active_moment_key = &""
		return
	if fade_sec <= 0.001 or not _moment_player.playing:
		if _moment_player.playing:
			_moment_player.stop()
		_moment_fade_out = false
		_active_moment_key = &""
		return
	_moment_fade_out = true
	_moment_fade_rate = maxf(absf(_moment_cur_db - SILENCE_DB) / fade_sec, 20.0)

func play_death_toll(volume_db: float = -1.0) -> bool:
	var stream: AudioStream = _streams.get(&"death_toll") as AudioStream
	if stream == null or _death_player == null:
		return false
	stop_moment_cue(0.20)
	_death_cur_db = volume_db
	_death_fade_out = false
	_death_player.bus = _safe_bus(BUS_SFX)
	_fire_player(_death_player, stream, volume_db, 1.0)
	_duck_timer = maxf(_duck_timer, 4.0)
	_death_toll_count += 1
	return true

func stop_death_toll(fade_sec: float = 0.35) -> void:
	if _death_player == null:
		_death_fade_out = false
		return
	if fade_sec <= 0.001 or not _death_player.playing:
		if _death_player.playing:
			_death_player.stop()
		_death_fade_out = false
		return
	_death_fade_out = true
	_death_fade_rate = maxf(absf(_death_cur_db - SILENCE_DB) / fade_sec, 20.0)

func play_voice(key: StringName, duck_ambience: bool = true, volume_db: float = -4.0) -> void:
	var stream: AudioStream = _streams.get(key) as AudioStream
	if stream == null or _voice_player == null:
		return
	_fire_player(_voice_player, stream, volume_db, _rng.randf_range(0.96, 1.04))
	if duck_ambience:
		_duck_timer = DUCK_DURATION

func play_voice_alt(prefix: String, duck_ambience: bool = true) -> void:
	_voice_toggle = (_voice_toggle + 1) % 2
	play_voice(StringName("%s_%02d" % [prefix, _voice_toggle + 1]), duck_ambience)

func play_footstep_surface(surface: StringName, speed_ratio: float = 1.0) -> void:
	var resolved: StringName = surface if SURFACE_STEMS.has(surface) else SURFACE_STONE
	var vol_db: float = get_footstep_db() + lerpf(-2.0, 1.0, clampf(speed_ratio, 0.0, 1.0))
	var rand_stream: AudioStreamRandomizer = _surface_randomizers.get(resolved) as AudioStreamRandomizer
	if rand_stream != null and rand_stream.streams_count > 0:
		_fire_sfx_stream(rand_stream, vol_db, 1.0, BUS_SFX)
	else:
		_step_toggle = (_step_toggle + 1) % 2
		play_sfx(&"step_stone_01" if _step_toggle == 0 else &"step_stone_02", vol_db, 0.06, BUS_SFX, 1.0)
	if ICY_FOOTSTEP_ROOMS.has(_current_room) and _streams.has(&"ice_crunch_step"):
		play_sfx(&"ice_crunch_step", vol_db - 4.0, 0.0, BUS_SFX, _rng.randf_range(0.94, 1.08))
	_footstep_count += 1
	_last_footstep_surface = resolved

func play_footstep(is_wet: bool) -> void:
	play_footstep_surface(SURFACE_WET if is_wet else resolve_room_surface())

func play_jump() -> void:
	play_sfx(&"jump_swish", JUMP_WHOOSH_DB, 0.05, BUS_SFX, 1.0)
	_jump_count += 1

func play_wall_kick() -> void:
	play_sfx(&"wall_kick_swish", WALL_KICK_DB, 0.05, BUS_SFX, 1.0)
	_jump_count += 1
	_wall_kick_count += 1

func play_parry_glint() -> void:
	play_sfx(&"parry_glint_cue", -6.0, 0.03)

func play_unparryable_warn() -> void:
	play_sfx(&"unparryable_warn_cue", -4.5, 0.03)

func play_parry_clang() -> void:
	play_sfx(&"parry_clang_impact", -2.5, 0.03)

func play_turn_whip() -> void:
	play_sfx(&"turn_whip", TURN_WHIP_DB, 0.06, BUS_SFX, 1.0)

func play_land(impact_vy: float, surface: StringName = SURFACE_STONE) -> void:
	var surf_pitch: float = 1.0
	match surface:
		SURFACE_TILE: surf_pitch = 1.04
		SURFACE_METAL: surf_pitch = 1.06
		SURFACE_WET: surf_pitch = 0.94
		SURFACE_ROT: surf_pitch = 0.88
	if impact_vy < 520.0:
		play_sfx(&"land_soft", LAND_SOFT_DB, 0.04, BUS_SFX, surf_pitch)
	else:
		var u: float = clampf((impact_vy - 520.0) / 480.0, 0.0, 1.0)
		play_sfx(&"land_heavy", LAND_HEAVY_DB + lerpf(-2.0, 2.5, u), 0.04, BUS_SFX, surf_pitch)

func play_eye_blink() -> void:
	if _eye_blink_cd > 0.0:
		return
	_eye_blink_cd = 1.4
	play_sfx(&"eye_wet_blink", -20.0, 0.08, BUS_SFX, 1.0)

func _on_hyperglitch_triggered(strength: float) -> void:
	if _hyperglitch_cd > 0.0 or strength <= 0.0:
		return
	_hyperglitch_cd = 0.45
	play_sfx(&"hyperglitch_tear", lerpf(-8.0, -2.0, clampf(strength, 0.0, 1.0)), 0.05, BUS_SFX, 1.0)
	_hyperglitch_sfx_count += 1

func _load_all_streams() -> void:
	for subdir in MANIFEST_BY_DIR.keys():
		for stem in MANIFEST_BY_DIR[subdir] as Array:
			var key := StringName(String(stem))
			var path: String = resolve_audio_path(String(subdir), String(stem) + ".wav")
			if not ResourceLoader.exists(path):
				continue
			var stream: AudioStream = load(path) as AudioStream
			if stream == null:
				continue
			if LOOP_KEYS.has(key) and stream is AudioStreamWAV:
				var wav: AudioStreamWAV = stream as AudioStreamWAV
				var bps: int = 2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1
				var ch: int = 2 if wav.stereo else 1
				wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
				wav.loop_begin = 0
				if wav.data.size() > 0:
					wav.loop_end = int(wav.data.size() / maxi(bps * ch, 1))
			_streams[key] = stream
	_surface_randomizers.clear()
	for surface_key in SURFACE_STEMS.keys():
		var sname: StringName = surface_key as StringName
		var rand_stream := AudioStreamRandomizer.new()
		rand_stream.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
		rand_stream.random_pitch = 1.06
		rand_stream.random_volume_offset_db = 1.5
		for stem in SURFACE_STEMS[sname] as Array:
			var s: AudioStream = _streams.get(StringName(String(stem))) as AudioStream
			if s != null:
				rand_stream.add_stream(-1, s, 1.0)
		_surface_randomizers[sname] = rand_stream

func _cache_bus_effects() -> void:
	_amb_bus_idx = AudioServer.get_bus_index(BUS_AMBIENCE)
	_amb_duck_bus_idx = AudioServer.get_bus_index(BUS_AMBIENCE_DUCK)
	if _amb_bus_idx < 0:
		return
	for i in range(AudioServer.get_bus_effect_count(_amb_bus_idx)):
		var eff: AudioEffect = AudioServer.get_bus_effect(_amb_bus_idx, i)
		if eff is AudioEffectLowPassFilter and _amb_lpf == null:
			_amb_lpf = eff as AudioEffectLowPassFilter
		elif eff is AudioEffectDistortion and _amb_dist == null:
			_amb_dist = eff as AudioEffectDistortion
			_amb_dist_idx = i

func _build_players() -> void:
	_amb_active = _make_player(&"AmbienceA", BUS_AMBIENCE, SILENCE_DB)
	_amb_fade = _make_player(&"AmbienceB", BUS_AMBIENCE, SILENCE_DB)
	_creepy_player = _make_player(&"CreepyAmbi", BUS_AMBIENCE, -12.0)
	_voice_player = _make_player(&"VoiceEVP", BUS_VOICES, -4.0)
	_heart_player = _make_player(&"HeartSubPlayer", BUS_HEARTSUB, -10.0)
	_beep_player = _make_player(&"ClinicalBeep", BUS_PSYCHO, -20.0)
	_psycho_player = _make_player(&"PsychoPlayer", BUS_PSYCHO, -10.0)
	_moment_player = _make_player(&"MomentPlayer", BUS_MOMENTS, -2.0)
	_death_player = _make_player(&"DeathTollPlayer", BUS_SFX, -1.0)
	for i in range(SFX_POOL_SIZE):
		_sfx_pool.append(_make_player(StringName("SfxPool_%d" % i), BUS_SFX, -4.0))
	_sync_stream = AudioStreamSynchronized.new()
	_sync_stream.stream_count = 2
	var tension_stream: AudioStream = _streams.get(&"tension_pulse_loop") as AudioStream
	if tension_stream != null:
		_sync_stream.set_sync_stream(0, tension_stream)
	_sync_stream.set_sync_stream_volume(0, SILENCE_DB)
	var bm_wind_stream: AudioStream = _streams.get(&"biome_bloodmoon_wind") as AudioStream
	if bm_wind_stream != null:
		_sync_stream.set_sync_stream(1, bm_wind_stream)
	_sync_stream.set_sync_stream_volume(1, SILENCE_DB)
	_tension_player = _make_player(&"TensionSyncPlayer", BUS_AMBIENCE, 0.0)
	_tension_player.stream = _sync_stream
	_spatial_sfx_pool.clear()
	for i in range(SPATIAL_SFX_POOL_SIZE):
		var p2d := AudioStreamPlayer2D.new()
		p2d.name = StringName("SpatialSfxPool_%d" % i)
		p2d.bus = _safe_bus(BUS_SFX)
		p2d.max_distance = 920.0
		p2d.attenuation = 1.6
		p2d.panning_strength = 1.15
		p2d.area_mask = 0
		add_child(p2d)
		_spatial_sfx_pool.append(p2d)
func _make_player(node_name: StringName, bus_name: StringName, vol_db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = node_name
	p.bus = _safe_bus(bus_name)
	p.volume_db = vol_db
	add_child(p)
	return p
func _fire_player(p: AudioStreamPlayer, stream: AudioStream, vol_db: float, pitch: float) -> void:
	if p == null or stream == null: return
	p.stream = stream; p.volume_db = vol_db; p.pitch_scale = pitch; p.play()
	_has_played_any = true
func _safe_bus(bus_name: StringName) -> StringName: return bus_name if AudioServer.get_bus_index(bus_name) >= 0 else &"Master"

func _switch_drone(key: StringName, pitch: float) -> void:
	var stream: AudioStream = _streams.get(key) as AudioStream
	if stream == null or _amb_active == null:
		return
	if _active_drone_key == key and _amb_active.playing:
		_amb_active.pitch_scale = pitch
		return
	var prev: AudioStreamPlayer = _amb_active
	_amb_active = _amb_fade
	_amb_fade = prev
	_fire_player(_amb_active, stream, SILENCE_DB, pitch)
	_amb_crossfade = 0.0
	_active_drone_key = key

func _update_moment_player(delta: float) -> void:
	if _moment_player == null:
		_moment_active = false
		_moment_fade_out = false
		_active_moment_key = &""
		return
	if _moment_fade_out:
		_moment_cur_db = move_toward(_moment_cur_db, SILENCE_DB, _moment_fade_rate * delta)
		_moment_player.volume_db = _moment_cur_db
		if _moment_cur_db <= -76.0 or not _moment_player.playing:
			if _moment_player.playing:
				_moment_player.stop()
			_moment_fade_out = false
			_active_moment_key = &""
	elif _moment_active and not _moment_player.playing:
		_moment_active = false
		_active_moment_key = &""

func _update_death_player(delta: float) -> void:
	if _death_player == null:
		_death_fade_out = false
		return
	if _death_fade_out:
		_death_cur_db = move_toward(_death_cur_db, SILENCE_DB, _death_fade_rate * delta)
		_death_player.volume_db = _death_cur_db
		if _death_cur_db <= -76.0 or not _death_player.playing:
			if _death_player.playing:
				_death_player.stop()
			_death_fade_out = false

func _update_ducking(delta: float) -> void:
	_update_moment_player(delta)
	_update_death_player(delta)
	var target_duck: float = 0.0
	if _moment_active:
		target_duck = MOMENT_DUCK_DB
	if _duck_timer > 0.0:
		target_duck = minf(target_duck, DUCK_DB)
	_duck_timer = maxf(0.0, _duck_timer - delta)
	_duck_current_db = move_toward(_duck_current_db, target_duck, (32.0 if target_duck < _duck_current_db else 10.0) * delta)
	var duck_idx: int = _amb_duck_bus_idx if _amb_duck_bus_idx >= 0 else _amb_bus_idx
	if duck_idx >= 0:
		AudioServer.set_bus_volume_db(duck_idx, _duck_current_db)

func _update_ambience_mix(delta: float) -> void:
	if _biome_silence or _temp_silence_timer > 0.0 or _is_chapter_complete():
		_amb_target_db = SILENCE_DB
	elif _current_room == "P13":
		_amb_target_db = SILENCE_DB if _funeral_silence_t >= 0.92 else lerpf(_amb_base_db, SILENCE_DB, _funeral_silence_t)
	else:
		_amb_target_db = _amb_base_db if not _active_drone_key.is_empty() else SILENCE_DB
	_amb_current_db = move_toward(_amb_current_db, _amb_target_db, (95.0 if _temp_silence_timer > 0.0 else 36.0) * delta)
	_amb_crossfade = minf(1.0, _amb_crossfade + delta * 1.4)
	if _amb_active != null:
		_amb_active.volume_db = lerpf(SILENCE_DB, _amb_current_db, _amb_crossfade)
	if _amb_fade != null and _amb_fade.playing:
		_amb_fade.volume_db = lerpf(_amb_current_db, SILENCE_DB, _amb_crossfade)
		if _amb_crossfade >= 1.0:
			_amb_fade.stop()

func _update_mental_strain(delta: float) -> void:
	var sanity: float = _get_sanity()
	_mental_strain = clampf(maxf(1.0 - sanity / 100.0, _dread_override), 0.0, 1.0)
	var target_lpf: float = 18000.0
	var target_dist: float = 0.0
	if _mental_strain >= 0.60 and not _is_chapter_complete():
		var u: float = clampf((_mental_strain - 0.60) / 0.40, 0.0, 1.0)
		target_lpf = lerpf(18000.0, 900.0, u)
		target_dist = lerpf(0.0, 0.42, u)
		_heart_timer -= delta
		if _heart_timer <= 0.0:
			_heart_timer = 60.0 / lerpf(58.0, 118.0, u)
			_fire_player(_heart_player, _streams.get(&"heartbeat_thud") as AudioStream, lerpf(-16.0, -5.0, u), 1.0)
			_heart_count += 1
	else:
		_heart_timer = 0.0
	_lpf_current_hz = move_toward(_lpf_current_hz, target_lpf, 16000.0 * delta)
	_dist_current_drive = move_toward(_dist_current_drive, target_dist, 0.8 * delta)
	if _amb_lpf != null:
		_amb_lpf.cutoff_hz = _lpf_current_hz
	if _amb_dist != null and _amb_bus_idx >= 0 and _amb_dist_idx >= 0 and _amb_dist_idx < AudioServer.get_bus_effect_count(_amb_bus_idx):
		_amb_dist.drive = _dist_current_drive
		AudioServer.set_bus_effect_enabled(_amb_bus_idx, _amb_dist_idx, _dist_current_drive > 0.005)

func _update_adaptive_intensity(delta: float) -> void:
	if _sync_stream == null or _tension_player == null:
		return
	var is_silent: bool = _biome_silence or _temp_silence_timer > 0.0 or _is_chapter_complete() or (_current_room == "P13" and _funeral_silence_t >= 0.92)
	var target_raw: float = 0.0 if is_silent else clampf(maxf(_raw_intensity, _mental_strain * 0.85), 0.0, 1.0)
	var alpha: float = 1.0 - exp(-2.8 * delta)
	_smoothed_intensity = lerpf(_smoothed_intensity, target_raw, alpha)
	if _intensity_tier == 0 and _smoothed_intensity > 0.58:
		_intensity_tier = 1
	elif _intensity_tier == 1:
		if _smoothed_intensity > 0.82:
			_intensity_tier = 2
		elif _smoothed_intensity < 0.36:
			_intensity_tier = 0
	elif _intensity_tier == 2 and _smoothed_intensity < 0.62:
		_intensity_tier = 1
	var target_tension_db: float = SILENCE_DB if (is_silent or _intensity_tier == 0) else (-26.0 if _intensity_tier == 1 else -17.5)
	var target_bm_wind_db: float = -21.0 if (_blood_moon_wind_active and not is_silent) else SILENCE_DB
	if is_silent:
		_tension_db = move_toward(_tension_db, SILENCE_DB, 140.0 * delta)
		_bm_wind_db = move_toward(_bm_wind_db, SILENCE_DB, 140.0 * delta)
	else:
		var falpha: float = 1.0 - exp(-3.5 * delta)
		_tension_db = lerpf(_tension_db, target_tension_db, falpha)
		_bm_wind_db = lerpf(_bm_wind_db, target_bm_wind_db, falpha)
		if absf(_tension_db - target_tension_db) < 0.05:
			_tension_db = target_tension_db
		if absf(_bm_wind_db - target_bm_wind_db) < 0.05:
			_bm_wind_db = target_bm_wind_db
	_sync_stream.set_sync_stream_volume(0, _tension_db)
	_sync_stream.set_sync_stream_volume(1, _bm_wind_db)
	var has_stream: bool = (_sync_stream.get_sync_stream(0) != null and _tension_db > -78.0) or (_sync_stream.get_sync_stream(1) != null and _bm_wind_db > -78.0)
	if not is_silent and has_stream and not _tension_player.playing:
		_tension_player.play()
		_has_played_any = true
	elif _tension_db <= -79.0 and _bm_wind_db <= -79.0 and _tension_player.playing:
		_tension_player.stop()

func _update_clinical_beep(delta: float) -> void:
	if _moment_active:
		return
	var sanity: float = _get_sanity()
	if _is_chapter_complete() or not ((_is_lab_room or sanity < 30.0) and not (_current_room == "P13" and _funeral_silence_t >= 0.92)):
		return
	_beep_timer -= delta
	if _beep_timer <= 0.0:
		_beep_timer = BEEP_CADENCE[_beep_idx % BEEP_CADENCE.size()] * (lerpf(0.72, 1.0, clampf(sanity / 30.0, 0.0, 1.0)) if sanity < 30.0 else 1.0)
		_beep_idx += 1
		var vol_db: float = lerpf(-22.5, -26.0, clampf(sanity / 30.0, 0.0, 1.0)) if sanity < 30.0 else -26.0
		_fire_player(_beep_player, _streams.get(&"uncomfortable_beep_pulse") as AudioStream, vol_db, _rng.randf_range(0.90, 1.04))
		_beep_count += 1

func _update_ambient_emitters(delta: float) -> void:
	if _moment_active or _biome_silence or _temp_silence_timer > 0.0 or _current_room == "P13" or _is_chapter_complete():
		return
	if _is_civic_room or _is_crypt_room:
		_drip_timer -= delta
		if _drip_timer <= 0.0:
			_drip_timer = _rng.randf_range(7.0, 15.0)
			_fire_player(_creepy_player, _streams.get(&"wet_drip_01" if _rng.randi() % 2 == 0 else &"wet_drip_02") as AudioStream, -17.5, _rng.randf_range(0.95, 1.05))
	if _is_civic_room or _is_lab_room:
		_groan_timer -= delta
		if _groan_timer <= 0.0:
			_groan_timer = _rng.randf_range(18.0, 34.0)
			_fire_player(_creepy_player, _streams.get(&"creepy_ambi_groan_01" if _rng.randi() % 2 == 0 else &"creepy_ambi_groan_02") as AudioStream, -16.5, _rng.randf_range(0.95, 1.05))
	if _current_room == "P5":
		_bell_timer -= delta
		if _bell_timer <= 0.0:
			_bell_timer = _rng.randf_range(26.0, 38.0)
			_fire_player(_creepy_player, _streams.get(&"cistern_bell") as AudioStream, -13.0, _rng.randf_range(0.95, 1.05))
	if _is_blood_moon_room:
		_shoebill_echo_timer -= delta
		if _shoebill_echo_timer <= 0.0:
			_shoebill_echo_timer = _rng.randf_range(14.0, 24.0)
			_fire_player(_creepy_player, _streams.get(&"shoebill_bill_clack") as AudioStream, -18.0, _rng.randf_range(0.86, 0.96))

func _update_echo_queue(delta: float) -> void:
	if _echo_queue.is_empty():
		return
	var remaining: Array[float] = []
	for t in _echo_queue:
		var next_t: float = t - delta
		if next_t <= 0.0:
			var echo_rand: AudioStreamRandomizer = _surface_randomizers.get(SURFACE_STONE) as AudioStreamRandomizer
			if echo_rand != null and echo_rand.streams_count > 0:
				_fire_sfx_stream(echo_rand, get_echo_footstep_db(), 0.92, BUS_SFX)
			else:
				play_sfx(&"step_stone_01" if (_echo_fired_count % 2) == 0 else &"step_stone_02", get_echo_footstep_db(), 0.02, BUS_SFX, 0.92)
			_echo_fired_count += 1
		else:
			remaining.append(next_t)
	_echo_queue = remaining

func _suppress_legacy_audio_controller() -> void:
	var ac: Node = get_node_or_null("/root/AudioController")
	if ac == null:
		return
	var legacy_idx: int = int(ac.get(&"_bus_index"))
	if legacy_idx > 0 and legacy_idx < AudioServer.bus_count:
		AudioServer.set_bus_mute(legacy_idx, true)
	for child in ac.get_children():
		if child is AudioStreamPlayer:
			var p: AudioStreamPlayer = child as AudioStreamPlayer
			if p.playing:
				p.stop()
			p.volume_db = SILENCE_DB

func _is_chapter_complete() -> bool:
	var gs: Node = get_node_or_null("/root/GameState")
	return bool(gs.get(&"chapter01_complete")) if gs != null else false

func _get_sanity() -> float:
	var gs: Node = get_node_or_null("/root/GameState")
	return float(gs.get(&"sanity")) if gs != null else 100.0
