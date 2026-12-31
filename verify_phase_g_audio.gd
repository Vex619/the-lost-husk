extends SceneTree
## Phase G reactive 8-bus audio, biome routing, hysteresis, spatial 2D pool, and docs verification.
## Strict GDScript 2.0 static typing, ZERO await / coroutines.

const NEW_LOOP_KEYS: Array[StringName] = [
	&"biome_lake_ambience",
	&"biome_forest_ambience",
	&"biome_ice_ambience",
	&"biome_bloodmoon_wind",
	&"tension_pulse_loop",
]

const NEW_FOLEY_KEYS: Array[StringName] = [
	&"mv_burrow_breach",
	&"mv_sonar_echo",
	&"mv_bridge_crumble",
	&"mv_updraft_gust",
	&"mv_shapeshift_morph",
	&"mv_cache_unlock",
	&"mv_hazard_undertow",
	&"mv_hazard_spore",
	&"mv_hazard_frost",
	&"mv_hazard_eclipse",
]

const ALL_LOOP_KEYS: Array[StringName] = [
	&"civic_skull_drone",
	&"industrial_thought_loop",
	&"biome_lake_ambience",
	&"biome_forest_ambience",
	&"biome_ice_ambience",
	&"biome_bloodmoon_wind",
	&"tension_pulse_loop",
]

const REQUIRED_BUSES: Array[StringName] = [
	&"Master",
	&"Ambience",
	&"SFX",
	&"Voices",
	&"HeartSub",
	&"Psycho",
	&"AmbienceDuck",
	&"UI",
]

const MOLE_SEAM_SCRIPT: Script = preload("res://scripts/world/mole_burrow_seam.gd")
const BAT_CEILING_SCRIPT: Script = preload("res://scripts/world/bat_sonar_ceiling.gd")
const CRUMBLE_BRIDGE_SCRIPT: Script = preload("res://scripts/world/crumble_bridge.gd")
const HIDDEN_CACHE_SCRIPT: Script = preload("res://scripts/world/hidden_cache.gd")
const BIOME_HAZARD_SCRIPT: Script = preload("res://scripts/world/biome_hazard.gd")
const PLAYER_SCENE: PackedScene = preload("res://scenes/player.tscn")

var _failures: Array[String] = []


class StubMolePlayer:
	extends Node2D

	func get_active_form() -> StringName:
		return &"mole"


class StubCachePlayer:
	extends Node2D

	func restore_sanity(_amount: float) -> void:
		pass

	func restore_hearts(_amount: int) -> void:
		pass


func _init() -> void:
	call_deferred(&"_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("FAIL: " + msg)


func _step(ad: Node, steps: int, dt: float) -> void:
	for _i: int in range(steps):
		ad.call(&"step_simulation", dt)


func _sfx_pool_has_stream(ad: Node, target: AudioStream) -> bool:
	if target == null:
		return false
	for child: Node in ad.get_children():
		if child is AudioStreamPlayer:
			var p: AudioStreamPlayer = child as AudioStreamPlayer
			if p.name.begins_with("SfxPool_") and p.stream == target:
				return true
	return false


func _spatial_pool_has_stream(ad: Node, target: AudioStream) -> bool:
	if target == null:
		return false
	var pool: Array = ad.call(&"get_spatial_pool") as Array
	for item: Variant in pool:
		if item is AudioStreamPlayer2D:
			var p2d: AudioStreamPlayer2D = item as AudioStreamPlayer2D
			if p2d.stream == target:
				return true
	return false


func _read_text(path: String) -> String:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var txt: String = f.get_as_text()
	f.close()
	return txt


func _run() -> void:
	var ad: Node = root.get_node_or_null("AudioDirector")
	var gs: Node = root.get_node_or_null("GameState")
	_check(ad != null, "AudioDirector autoload missing")
	_check(gs != null, "GameState autoload missing")
	if ad == null or gs == null:
		quit(1)
		return

	_verify_streams_and_loops(ad)
	_verify_buses_sliders_and_ducking(ad, gs)
	_verify_biome_routing(ad, gs)
	_verify_sync_intensity_and_hysteresis(ad, gs)
	_verify_spatial_pool_and_triggers(ad, gs)
	_verify_docs()

	# Clean reset after verification
	gs.set(&"chapter01_complete", false)
	gs.set(&"sanity", 100.0)
	ad.call(&"set_bus_volume_slider", &"Ambience", 1.0)
	ad.call(&"reset_audio_state")

	if _failures.is_empty():
		print("VERIFY_PHASE_G_OK: streams=80 new=15 loops=7/7 buses=8 ducking=non_clobbering biomes=OK hysteresis=OK spatial_pool=8 triggers=6/6 docs=OK")
		quit(0)
	else:
		printerr("VERIFY_PHASE_G_FAILED (%d failures)" % _failures.size())
		quit(1)


func _verify_streams_and_loops(ad: Node) -> void:
	var loaded: int = int(ad.call(&"get_loaded_count"))
	_check(loaded >= 80, "Expected 80 loaded streams, got %d" % loaded)

	for key: StringName in NEW_LOOP_KEYS:
		_check(ad.call(&"get_stream", key) != null, "Missing new loop stream: %s" % String(key))
	for key: StringName in NEW_FOLEY_KEYS:
		_check(ad.call(&"get_stream", key) != null, "Missing new foley stream: %s" % String(key))

	for loop_key: StringName in ALL_LOOP_KEYS:
		var st: AudioStream = ad.call(&"get_stream", loop_key) as AudioStream
		_check(st != null, "Loop stream null: %s" % String(loop_key))
		if st is AudioStreamWAV:
			var wav: AudioStreamWAV = st as AudioStreamWAV
			_check(wav.loop_mode == AudioStreamWAV.LOOP_FORWARD, "%s loop_mode != LOOP_FORWARD" % String(loop_key))
			_check(wav.loop_end > 0, "%s loop_end <= 0" % String(loop_key))
		else:
			_check(false, "%s is not AudioStreamWAV" % String(loop_key))


func _verify_buses_sliders_and_ducking(ad: Node, gs: Node) -> void:
	for bname: StringName in REQUIRED_BUSES:
		_check(AudioServer.get_bus_index(bname) >= 0, "Missing bus: %s" % String(bname))

	var amb_idx: int = AudioServer.get_bus_index(&"Ambience")
	var duck_idx: int = AudioServer.get_bus_index(&"AmbienceDuck")
	_check(amb_idx >= 0 and AudioServer.get_bus_send(amb_idx) == &"AmbienceDuck", "Ambience send != AmbienceDuck")
	_check(duck_idx >= 0 and AudioServer.get_bus_send(duck_idx) == &"Master", "AmbienceDuck send != Master")

	# Squared slider math
	ad.call(&"set_bus_volume_slider", &"Ambience", 0.5)
	var expected_db_half: float = linear_to_db(0.25)
	_check(absf(float(ad.call(&"get_bus_volume_slider", &"Ambience")) - 0.5) < 0.001, "Ambience slider getter != 0.5")
	_check(not AudioServer.is_bus_mute(amb_idx), "Ambience muted at slider=0.5")
	_check(absf(AudioServer.get_bus_volume_linear(amb_idx) - 0.25) < 0.002, "Ambience linear gain at 0.5 != 0.25")
	_check(absf(AudioServer.get_bus_volume_db(amb_idx) - expected_db_half) < 0.05, "Ambience dB at 0.5 != %.2f (got %.2f)" % [expected_db_half, AudioServer.get_bus_volume_db(amb_idx)])

	# Zero mutes cleanly without stuck -inf
	ad.call(&"set_bus_volume_slider", &"Ambience", 0.0)
	_check(AudioServer.is_bus_mute(amb_idx), "Ambience not muted at slider=0.0")
	_check(is_finite(AudioServer.get_bus_volume_db(amb_idx)), "Ambience dB became non-finite at slider=0.0")

	# Restore to 0.5 and prove EVP ducking does not overwrite user Ambience slider
	ad.call(&"set_bus_volume_slider", &"Ambience", 0.5)
	_check(not AudioServer.is_bus_mute(amb_idx), "Ambience stayed muted after restoring 0.0 -> 0.5")
	_check(absf(AudioServer.get_bus_volume_db(amb_idx) - expected_db_half) < 0.05, "Ambience dB not restored cleanly after 0.0 -> 0.5")

	gs.set(&"sanity", 100.0)
	ad.call(&"enter_room", "R12")
	ad.call(&"play_voice", &"evp_choir_weep_01", true)
	_step(ad, 5, 0.05)
	_check(bool(ad.call(&"is_ducking")), "EVP did not activate ducking")
	_check(AudioServer.get_bus_volume_db(duck_idx) <= -5.5, "AmbienceDuck did not duck to <= -5.5 dB (got %.2f)" % AudioServer.get_bus_volume_db(duck_idx))
	_check(absf(float(ad.call(&"get_bus_volume_slider", &"Ambience")) - 0.5) < 0.001, "EVP ducking overwrote Ambience slider value")
	_check(absf(AudioServer.get_bus_volume_db(amb_idx) - expected_db_half) < 0.05, "EVP ducking overwrote Ambience bus dB during duck (got %.2f)" % AudioServer.get_bus_volume_db(amb_idx))

	_step(ad, 60, 0.05) # 3.0s recovery
	_check(AudioServer.get_bus_volume_db(duck_idx) > -0.5, "AmbienceDuck failed to recover after EVP (got %.2f)" % AudioServer.get_bus_volume_db(duck_idx))
	_check(absf(AudioServer.get_bus_volume_db(amb_idx) - expected_db_half) < 0.05, "EVP recovery overwrote Ambience bus dB (got %.2f)" % AudioServer.get_bus_volume_db(amb_idx))

	# Slider = 1.0 -> 0.0 dB
	ad.call(&"set_bus_volume_slider", &"Ambience", 1.0)
	_check(not AudioServer.is_bus_mute(amb_idx), "Ambience muted at slider=1.0")
	_check(absf(AudioServer.get_bus_volume_db(amb_idx)) < 0.02, "Ambience dB at slider=1.0 != 0.0 (got %.2f)" % AudioServer.get_bus_volume_db(amb_idx))


func _verify_biome_routing(ad: Node, gs: Node) -> void:
	gs.set(&"chapter01_complete", false)
	gs.set(&"sanity", 100.0)
	ad.call(&"set_dread_override", 0.0)
	ad.call(&"set_combat_intensity", 0.0)

	var biome_expect: Dictionary[String, StringName] = {
		"P16": &"biome_lake_ambience",
		"P19": &"biome_forest_ambience",
		"P22": &"biome_ice_ambience",
	}
	for room_id: String in biome_expect.keys():
		var want_key: StringName = biome_expect[room_id]
		ad.call(&"enter_room", room_id)
		_step(ad, 5, 0.05)
		var got_key: StringName = StringName(ad.get(&"_active_drone_key"))
		_check(got_key == want_key, "Room %s active drone %s != %s" % [room_id, String(got_key), String(want_key)])
		_check(float(ad.call(&"get_ambience_target_db")) > -30.0, "Room %s ambience unexpectedly silent" % room_id)

	# Blood Moon room P25: civic_skull_drone @ pitch 0.78, -18.0 dB + biome_bloodmoon_wind on sync stream 1
	ad.call(&"enter_room", "P25")
	_step(ad, 40, 0.05)
	var bm_key: StringName = StringName(ad.get(&"_active_drone_key"))
	var amb_active: AudioStreamPlayer = ad.get(&"_amb_active") as AudioStreamPlayer
	var sync_st: AudioStreamSynchronized = ad.call(&"get_tension_sync_stream") as AudioStreamSynchronized
	_check(bm_key == &"civic_skull_drone", "P25 active drone expected civic_skull_drone, got %s" % String(bm_key))
	_check(amb_active != null and absf(amb_active.pitch_scale - 0.78) < 0.01, "P25 drone pitch expected 0.78")
	_check(absf(float(ad.call(&"get_ambience_target_db")) - (-18.0)) < 0.05, "P25 ambience target expected -18.0 dB")
	_check(sync_st != null and sync_st.get_sync_stream(1) == ad.call(&"get_stream", &"biome_bloodmoon_wind"), "Sync stream 1 != biome_bloodmoon_wind")
	_check(float(ad.call(&"get_blood_moon_wind_db")) > -23.0 and float(ad.call(&"get_blood_moon_wind_db")) < -19.0, "P25 biome_bloodmoon_wind did not reach ~-21 dB (got %.2f)" % float(ad.call(&"get_blood_moon_wind_db")))
	if sync_st != null:
		_check(sync_st.get_sync_stream_volume(1) > -23.0 and sync_st.get_sync_stream_volume(1) < -19.0, "Sync stream 1 volume != ~-21 dB in P25")

	# Silence rooms
	for sroom: String in ["R8", "P9", "P24", "P27"]:
		ad.call(&"enter_room", sroom)
		_step(ad, 30, 0.05)
		_check(float(ad.call(&"get_ambience_target_db")) <= -79.0, "Silence room %s did not mute ambience target" % sroom)


func _verify_sync_intensity_and_hysteresis(ad: Node, gs: Node) -> void:
	gs.set(&"chapter01_complete", false)
	gs.set(&"sanity", 100.0)

	var sync_st: AudioStreamSynchronized = ad.call(&"get_tension_sync_stream") as AudioStreamSynchronized
	_check(sync_st != null, "AudioStreamSynchronized missing")
	if sync_st != null:
		_check(sync_st.stream_count == 2, "AudioStreamSynchronized stream_count != 2")
		_check(sync_st.get_sync_stream(0) == ad.call(&"get_stream", &"tension_pulse_loop"), "Sync stream 0 != tension_pulse_loop")
		_check(sync_st.get_sync_stream(1) == ad.call(&"get_stream", &"biome_bloodmoon_wind"), "Sync stream 1 != biome_bloodmoon_wind")

	# Rate-independent smoothing parity: 0.5 s at dt=1/30 vs dt=1/144
	ad.call(&"reset_audio_state")
	ad.call(&"enter_room", "R1")
	ad.call(&"set_combat_intensity", 0.85)
	_step(ad, 15, 1.0 / 30.0)
	var s30: float = float(ad.call(&"get_smoothed_intensity"))

	ad.call(&"reset_audio_state")
	ad.call(&"enter_room", "R1")
	ad.call(&"set_combat_intensity", 0.85)
	_step(ad, 72, 1.0 / 144.0)
	var s144: float = float(ad.call(&"get_smoothed_intensity"))
	_check(absf(s30 - s144) < 0.02, "Rate-independent smoothing drift %.5f >= 0.02 (30Hz=%.4f, 144Hz=%.4f)" % [absf(s30 - s144), s30, s144])

	# Full hysteresis cycle:
	# 0 -> 1 (>0.58), hold 1 (@0.45), 1 -> 0 (<0.36), 0 -> 1 (>0.58), 1 -> 2 (>0.82), hold 2 (@0.72), 2 -> 1 (<0.62)
	ad.call(&"reset_audio_state")
	ad.call(&"enter_room", "R1")
	_check(int(ad.call(&"get_intensity_tier")) == 0, "Initial intensity tier != 0")

	ad.call(&"set_combat_intensity", 0.70)
	_step(ad, 80, 0.05)
	_check(float(ad.call(&"get_smoothed_intensity")) > 0.58, "Smoothed intensity failed to exceed 0.58")
	_check(int(ad.call(&"get_intensity_tier")) == 1, "Failed hysteresis rise 0 -> 1 above 0.58")

	ad.call(&"set_combat_intensity", 0.45)
	_step(ad, 100, 0.05)
	_check(absf(float(ad.call(&"get_smoothed_intensity")) - 0.45) < 0.01, "Smoothed intensity failed to settle at 0.45")
	_check(int(ad.call(&"get_intensity_tier")) == 1, "Failed hysteresis hold tier 1 at 0.45")

	ad.call(&"set_combat_intensity", 0.30)
	_step(ad, 100, 0.05)
	_check(float(ad.call(&"get_smoothed_intensity")) < 0.36, "Smoothed intensity failed to fall below 0.36")
	_check(int(ad.call(&"get_intensity_tier")) == 0, "Failed hysteresis drop 1 -> 0 below 0.36")

	ad.call(&"set_combat_intensity", 0.70)
	_step(ad, 80, 0.05)
	_check(int(ad.call(&"get_intensity_tier")) == 1, "Failed re-entry 0 -> 1")

	ad.call(&"set_combat_intensity", 0.92)
	_step(ad, 100, 0.05)
	_check(float(ad.call(&"get_smoothed_intensity")) > 0.82, "Smoothed intensity failed to exceed 0.82")
	_check(int(ad.call(&"get_intensity_tier")) == 2, "Failed hysteresis rise 1 -> 2 above 0.82")

	ad.call(&"set_combat_intensity", 0.72)
	_step(ad, 100, 0.05)
	_check(absf(float(ad.call(&"get_smoothed_intensity")) - 0.72) < 0.01, "Smoothed intensity failed to settle at 0.72")
	_check(int(ad.call(&"get_intensity_tier")) == 2, "Failed hysteresis hold tier 2 at 0.72")

	ad.call(&"set_combat_intensity", 0.50)
	_step(ad, 100, 0.05)
	_check(float(ad.call(&"get_smoothed_intensity")) < 0.62, "Smoothed intensity failed to fall below 0.62")
	_check(int(ad.call(&"get_intensity_tier")) == 1, "Failed hysteresis drop 2 -> 1 below 0.62")

	# Silence rooms P24 and P27 force tension layer to SILENCE_DB
	for sroom: String in ["P24", "P27"]:
		ad.call(&"enter_room", sroom)
		ad.call(&"set_combat_intensity", 0.95)
		_step(ad, 40, 0.05)
		_check(float(ad.call(&"get_tension_layer_db")) <= -79.0, "Silence room %s did not mute tension layer (got %.2f)" % [sroom, float(ad.call(&"get_tension_layer_db"))])

	# chapter01_complete = true forces tension layer (and wind) to SILENCE_DB
	ad.call(&"enter_room", "P25")
	ad.call(&"set_combat_intensity", 0.95)
	_step(ad, 40, 0.05)
	_check(float(ad.call(&"get_tension_layer_db")) > -30.0, "P25 high intensity did not raise tension layer before chapter complete")
	gs.set(&"chapter01_complete", true)
	_step(ad, 40, 0.05)
	_check(float(ad.call(&"get_tension_layer_db")) <= -79.0, "chapter01_complete did not mute tension layer")
	_check(float(ad.call(&"get_blood_moon_wind_db")) <= -79.0, "chapter01_complete did not mute Blood Moon wind")
	gs.set(&"chapter01_complete", false)


func _verify_spatial_pool_and_triggers(ad: Node, gs: Node) -> void:
	var pool: Array = ad.call(&"get_spatial_pool") as Array
	_check(pool.size() == 8, "Spatial SFX pool expected 8 voices, got %d" % pool.size())
	for item: Variant in pool:
		_check(item is AudioStreamPlayer2D, "Spatial pool entry is not AudioStreamPlayer2D")
		if item is AudioStreamPlayer2D:
			var p2d: AudioStreamPlayer2D = item as AudioStreamPlayer2D
			_check(p2d.bus == &"SFX", "Spatial pool voice %s bus != SFX" % p2d.name)
			_check(p2d.area_mask == 0, "Spatial pool voice %s area_mask != 0" % p2d.name)

	# Direct play_sfx_at sanity check
	var c0: int = int(ad.call(&"get_spatial_sfx_count"))
	var direct_pos: Vector2 = Vector2(123.0, 456.0)
	ad.call(&"play_sfx_at", &"mv_updraft_gust", direct_pos, -8.0)
	_check(int(ad.call(&"get_spatial_sfx_count")) == c0 + 1, "play_sfx_at did not increment spatial count")
	_check((ad.call(&"get_last_spatial_position") as Vector2).is_equal_approx(direct_pos), "play_sfx_at did not record last position")

	var host: Node2D = Node2D.new()
	host.name = &"PhaseGTriggerHost"
	root.add_child(host)

	# 1. MoleBurrowSeam -> mv_burrow_breach
	var seam: Node2D = MOLE_SEAM_SCRIPT.new() as Node2D
	seam.position = Vector2(210.0, 320.0)
	host.add_child(seam)
	var mole_stub: StubMolePlayer = StubMolePlayer.new()
	host.add_child(mole_stub)
	var c_seam: int = int(ad.call(&"get_spatial_sfx_count"))
	_check(bool(seam.call(&"try_breach_by_player", mole_stub)), "MoleBurrowSeam failed to breach for mole stub")
	_check(int(ad.call(&"get_spatial_sfx_count")) == c_seam + 1, "MoleBurrowSeam did not trigger spatial SFX")
	_check((ad.call(&"get_last_spatial_position") as Vector2).is_equal_approx(seam.global_position), "MoleBurrowSeam spatial pos mismatch")
	_check(_spatial_pool_has_stream(ad, ad.call(&"get_stream", &"mv_burrow_breach") as AudioStream), "Spatial pool missing mv_burrow_breach stream")

	# 2. BatSonarCeiling -> mv_sonar_echo
	var ceiling: Node2D = BAT_CEILING_SCRIPT.new() as Node2D
	ceiling.position = Vector2(410.0, 120.0)
	host.add_child(ceiling)
	var c_bat: int = int(ad.call(&"get_spatial_sfx_count"))
	_check(bool(ceiling.call(&"ping_sonar")), "BatSonarCeiling ping_sonar failed")
	_check(int(ad.call(&"get_spatial_sfx_count")) == c_bat + 1, "BatSonarCeiling did not trigger spatial SFX")
	_check((ad.call(&"get_last_spatial_position") as Vector2).is_equal_approx(ceiling.global_position), "BatSonarCeiling spatial pos mismatch")
	_check(_spatial_pool_has_stream(ad, ad.call(&"get_stream", &"mv_sonar_echo") as AudioStream), "Spatial pool missing mv_sonar_echo stream")

	# 3. CrumbleBridge -> mv_bridge_crumble
	var bridge: Node2D = CRUMBLE_BRIDGE_SCRIPT.new() as Node2D
	bridge.position = Vector2(610.0, 380.0)
	host.add_child(bridge)
	var c_bridge: int = int(ad.call(&"get_spatial_sfx_count"))
	bridge.call(&"step_collapse_trigger")
	bridge.call(&"_physics_process", 0.50)
	_check(bool(bridge.call(&"is_collapsed")), "CrumbleBridge did not collapse after 0.50s")
	_check(int(ad.call(&"get_spatial_sfx_count")) == c_bridge + 1, "CrumbleBridge did not trigger spatial SFX")
	_check((ad.call(&"get_last_spatial_position") as Vector2).is_equal_approx(bridge.global_position), "CrumbleBridge spatial pos mismatch")
	_check(_spatial_pool_has_stream(ad, ad.call(&"get_stream", &"mv_bridge_crumble") as AudioStream), "Spatial pool missing mv_bridge_crumble stream")

	# 4. HiddenCache -> mv_cache_unlock
	var cache: Node2D = HIDDEN_CACHE_SCRIPT.new() as Node2D
	cache.position = Vector2(810.0, 290.0)
	host.add_child(cache)
	var cache_stub: StubCachePlayer = StubCachePlayer.new()
	host.add_child(cache_stub)
	var c_cache: int = int(ad.call(&"get_spatial_sfx_count"))
	_check(bool(cache.call(&"collect_now", cache_stub)), "HiddenCache collect_now failed")
	_check(int(ad.call(&"get_spatial_sfx_count")) == c_cache + 1, "HiddenCache did not trigger spatial SFX")
	_check((ad.call(&"get_last_spatial_position") as Vector2).is_equal_approx(cache.global_position), "HiddenCache spatial pos mismatch")
	_check(_spatial_pool_has_stream(ad, ad.call(&"get_stream", &"mv_cache_unlock") as AudioStream), "Spatial pool missing mv_cache_unlock stream")

	# 5. BiomeHazard (with player near) -> mv_hazard_undertow
	var player_marker: Node2D = Node2D.new()
	player_marker.name = &"Player"
	player_marker.position = Vector2(1000.0, 420.0)
	host.add_child(player_marker)
	var hazard: Node2D = BIOME_HAZARD_SCRIPT.new() as Node2D
	hazard.position = Vector2(1040.0, 420.0)
	hazard.set(&"hazard_kind", 0) # HazardKind.UNDERTOW_CURRENT
	hazard.set(&"cycle_period", 3.4)
	hazard.set(&"active_window", 1.35)
	host.add_child(hazard)
	var c_haz: int = int(ad.call(&"get_spatial_sfx_count"))
	hazard.call(&"force_phase_time", 2.75)
	hazard.call(&"_physics_process", 0.05)
	_check(bool(hazard.call(&"is_hazard_active")), "BiomeHazard not active at forced phase time")
	_check(int(ad.call(&"get_spatial_sfx_count")) == c_haz + 1, "BiomeHazard did not trigger spatial SFX with player near")
	_check((ad.call(&"get_last_spatial_position") as Vector2).is_equal_approx(hazard.global_position), "BiomeHazard spatial pos mismatch")
	_check(_spatial_pool_has_stream(ad, ad.call(&"get_stream", &"mv_hazard_undertow") as AudioStream), "Spatial pool missing mv_hazard_undertow stream")

	# 6. ShapeshiftController -> mv_shapeshift_morph
	var prev_form: Variant = gs.get(&"last_consumed_form")
	var player_inst: Node = PLAYER_SCENE.instantiate()
	host.add_child(player_inst)
	gs.set(&"last_consumed_form", &"roach")
	player_inst.set(&"sanity", 100.0)
	var sc: Node = player_inst.call(&"get_shapeshift_controller") as Node
	_check(sc != null, "Player ShapeshiftController missing")
	if sc != null:
		_check(bool(sc.call(&"try_toggle_shapeshift")), "ShapeshiftController failed to morph into roach")
		_check(_sfx_pool_has_stream(ad, ad.call(&"get_stream", &"mv_shapeshift_morph") as AudioStream), "ShapeshiftController did not dispatch mv_shapeshift_morph")
		sc.call(&"revert_to_normal", false)
	gs.set(&"last_consumed_form", prev_form)

	root.remove_child(host)
	host.free()


func _verify_docs() -> void:
	var credits: String = _read_text("res://docs/AUDIO_CREDITS.md")
	_check(credits.length() > 200, "docs/AUDIO_CREDITS.md missing or empty")
	_check(credits.contains("CC0"), "docs/AUDIO_CREDITS.md missing CC0 entries")
	_check(credits.contains("CC-BY"), "docs/AUDIO_CREDITS.md missing CC-BY entries")

	var report: String = _read_text("res://docs/PHASE_G_AUDIO_REPORT.md")
	_check(report.length() > 400, "docs/PHASE_G_AUDIO_REPORT.md missing or empty")
	_check(report.contains("CC0"), "docs/PHASE_G_AUDIO_REPORT.md missing CC0 summary")
	_check(report.contains("CC-BY"), "docs/PHASE_G_AUDIO_REPORT.md missing CC-BY summary")
	_check(report.contains("Headphone Listening Verification Checklist"), "docs/PHASE_G_AUDIO_REPORT.md missing listening checklist")
	_check(report.contains("LUFS"), "docs/PHASE_G_AUDIO_REPORT.md missing LUFS table")
