extends SceneTree
## Master Chapter 01 audio + full 16-room integration verification suite (Order #005B).
## Strict GDScript 2.0 static typing, zero coroutines.

const ALL_ROOMS: Array[String] = [
	"R1", "P1", "P2", "R_SCI",
	"P3", "P4", "P5", "P6",
	"R8", "P9", "P10", "P11",
	"R12", "P13", "P14", "R15",
]

var _failures: Array[String] = []


func _init() -> void:
	call_deferred(&"_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("FAIL: " + msg)


func _sfx_pool_has_stream(ad: Node, target: AudioStream) -> bool:
	if target == null:
		return false
	for child: Node in ad.get_children():
		if child is AudioStreamPlayer:
			var p: AudioStreamPlayer = child as AudioStreamPlayer
			if p.name.begins_with("SfxPool_") and p.stream == target:
				return true
	return false


func _run() -> void:
	var ad: Node = root.get_node_or_null("AudioDirector")
	var gs: Node = root.get_node_or_null("GameState")
	_check(ad != null, "AudioDirector autoload missing")
	_check(gs != null, "GameState autoload missing")
	if ad == null or gs == null:
		quit(1)
		return

	# 1. Verify all 80 mastered WAV streams loaded non-null (incl. jump/wall_kick/turn/land + 5x4 footsteps + Phase 4 Shoebill/ice + Phase E parry cues + Phase G biome/tension/mv)
	var loaded_count: int = int(ad.call(&"get_loaded_count"))
	_check(loaded_count >= 80, "Expected 80 loaded audio streams, got %d" % loaded_count)
	for foley_key: StringName in [&"jump_swish", &"wall_kick_swish", &"turn_whip", &"land_soft", &"land_heavy", &"shoebill_bill_clack", &"shoebill_sonic_scream", &"shoebill_wing_sever", &"shoebill_rubble_rip", &"ice_crunch_step", &"parry_glint_cue", &"unparryable_warn_cue", &"parry_clang_impact", &"biome_lake_ambience", &"biome_forest_ambience", &"biome_ice_ambience", &"tension_pulse_loop", &"mv_burrow_breach"]:
		_check(ad.call(&"get_stream", foley_key) != null, "Missing %s.wav stream" % String(foley_key))
	for stem_prefix: String in ["stone", "tile", "metal", "wet", "rot"]:
		for idx: int in range(1, 5):
			var step_key := StringName("step_%s_%02d" % [stem_prefix, idx])
			_check(ad.call(&"get_stream", step_key) != null, "Missing %s.wav stream" % String(step_key))

	# 1b. Verify boot-frame legacy AudioController suppression on frame 0
	var ac: Node = root.get_node_or_null("AudioController")
	if ac != null:
		var legacy_drone: AudioStreamPlayer = ac.get_node_or_null("DronePlayer") as AudioStreamPlayer
		_check(legacy_drone == null or not legacy_drone.playing, "Legacy AudioController DronePlayer still playing on frame 0")
		var legacy_bus_idx: int = int(ac.get(&"_bus_index"))
		_check(legacy_bus_idx <= 0 or AudioServer.is_bus_mute(legacy_bus_idx), "Legacy AudioController bus not muted on frame 0")

	# 1c. Verify Phase 1 movement foley, 5 surface randomizers, room mapping, and -22 dB / -29 dB calibration
	var jump_before: int = int(ad.call(&"get_jump_count"))
	var wk_before: int = int(ad.call(&"get_wall_kick_count"))
	ad.call(&"play_jump")
	_check(int(ad.call(&"get_jump_count")) == jump_before + 1, "AudioDirector.play_jump() did not increment jump count")
	ad.call(&"play_wall_kick")
	_check(int(ad.call(&"get_wall_kick_count")) == wk_before + 1, "AudioDirector.play_wall_kick() did not increment wall_kick count")
	_check(int(ad.call(&"get_jump_count")) == jump_before + 2, "AudioDirector.play_wall_kick() did not increment jump count")

	var expected_step_db: float = -22.0
	var actual_step_db: float = float(ad.call(&"get_footstep_db"))
	var actual_echo_db: float = float(ad.call(&"get_echo_footstep_db"))
	_check(absf(actual_step_db - expected_step_db) < 0.01, "Footstep dB %.3f != expected %.3f" % [actual_step_db, expected_step_db])
	_check(actual_step_db >= -24.0 and actual_step_db <= -21.0, "Footstep dB %.3f outside quiet mix bed (-24..-21 dB)" % actual_step_db)
	_check(absf(actual_echo_db - (actual_step_db - 7.0)) < 0.01, "P13 echo dB %.3f != -7 dB below base step %.3f" % [actual_echo_db, actual_step_db])
	_check(absf(actual_echo_db - (-29.0)) < 0.01, "P13 echo dB %.3f != -29.0 dB" % actual_echo_db)

	var surfaces: Array[StringName] = [&"stone", &"tile", &"metal_grate", &"wet_sludge", &"organic_rot"]
	for surf: StringName in surfaces:
		var rand_stream: AudioStreamRandomizer = ad.call(&"get_surface_randomizer", surf) as AudioStreamRandomizer
		_check(rand_stream != null, "Missing surface AudioStreamRandomizer for %s" % String(surf))
		if rand_stream != null:
			_check(rand_stream.streams_count == 4, "Surface randomizer %s expected 4 streams, got %d" % [String(surf), rand_stream.streams_count])

	var room_surface_expect: Dictionary[String, StringName] = {
		"R1": &"stone",
		"P11": &"tile",
		"P5": &"metal_grate",
		"R8": &"wet_sludge",
		"R15": &"organic_rot",
	}
	for room_id: String in room_surface_expect.keys():
		var mapped: StringName = StringName(ad.call(&"resolve_room_surface", room_id))
		var want: StringName = room_surface_expect[room_id]
		_check(mapped == want, "resolve_room_surface(%s) = %s, expected %s" % [room_id, String(mapped), String(want)])

	var step_before: int = int(ad.call(&"get_footstep_count"))
	ad.call(&"play_footstep_surface", &"metal_grate", 0.9)
	_check(int(ad.call(&"get_footstep_count")) == step_before + 1, "play_footstep_surface() did not increment footstep count")
	_check(StringName(ad.call(&"get_last_footstep_surface")) == &"metal_grate", "play_footstep_surface() did not record last surface metal_grate")

	ad.call(&"play_turn_whip")
	_check(_sfx_pool_has_stream(ad, ad.call(&"get_stream", &"turn_whip") as AudioStream), "play_turn_whip() did not dispatch turn_whip stream")
	ad.call(&"play_land", 300.0, &"tile")
	_check(_sfx_pool_has_stream(ad, ad.call(&"get_stream", &"land_soft") as AudioStream), "play_land(300) did not dispatch land_soft stream")
	ad.call(&"play_land", 700.0, &"organic_rot")
	_check(_sfx_pool_has_stream(ad, ad.call(&"get_stream", &"land_heavy") as AudioStream), "play_land(700) did not dispatch land_heavy stream")

	# 1d. Verify GearSwitch uses horrific hand-drawn chain Sprite2Ds with ZERO flat red-tape X polygons
	var gs_ps: PackedScene = load("res://scenes/world/gear_switch.tscn") as PackedScene
	_check(gs_ps != null, "Failed to load gear_switch.tscn")
	if gs_ps != null:
		var gear_inst: Node = gs_ps.instantiate()
		root.add_child(gear_inst)
		var sg: Node2D = gear_inst.get_node_or_null("SinewGroup") as Node2D
		var spr_locked: Sprite2D = gear_inst.get_node_or_null("SinewGroup/ChainsLocked") as Sprite2D
		var spr_broken: Sprite2D = gear_inst.get_node_or_null("ChainsBroken") as Sprite2D
		_check(sg != null and sg.visible, "GearSwitch SinewGroup missing or hidden before activation")
		_check(spr_locked != null and spr_locked.texture != null, "GearSwitch ChainsLocked texture missing")
		_check(spr_broken != null and spr_broken.texture != null and not spr_broken.visible, "GearSwitch ChainsBroken texture missing or visible before activation")
		var flat_poly_count: int = 0
		if sg != null:
			for c in sg.get_children():
				if c is Polygon2D:
					flat_poly_count += 1
		_check(flat_poly_count == 0, "GearSwitch SinewGroup still contains %d flat Polygon2D bars" % flat_poly_count)
		gear_inst.call(&"activate")
		_check(sg != null and not sg.visible and spr_broken != null and spr_broken.visible, "GearSwitch did not swap locked chains -> broken chains on activate")
		root.remove_child(gear_inst)
		gear_inst.free()

	# 2. Verify LOOP_FORWARD active on both looping drones
	for drone_key in [&"civic_skull_drone", &"industrial_thought_loop"]:
		var st: AudioStream = ad.call(&"get_stream", drone_key) as AudioStream
		_check(st != null, "Missing drone stream: %s" % String(drone_key))
		if st is AudioStreamWAV:
			var wav: AudioStreamWAV = st as AudioStreamWAV
			_check(wav.loop_mode == AudioStreamWAV.LOOP_FORWARD, "%s loop_mode not LOOP_FORWARD" % String(drone_key))
			_check(wav.loop_end > 0, "%s loop_end must be > 0" % String(drone_key))

	# 3. Verify 6-bus topology + Master Limiter
	var expected_buses: Array[StringName] = [&"Master", &"Ambience", &"SFX", &"Voices", &"HeartSub", &"Psycho"]
	for bname in expected_buses:
		_check(AudioServer.get_bus_index(bname) >= 0, "Missing audio bus: %s" % String(bname))
	var master_has_limiter: bool = false
	for i in range(AudioServer.get_bus_effect_count(0)):
		if AudioServer.get_bus_effect(0, i) is AudioEffectLimiter:
			master_has_limiter = true
	_check(master_has_limiter, "Master bus missing AudioEffectLimiter")

	# 4. Verify mental_strain DSP modulation under sanity < 40 AND dread_override = 0.7
	gs.set(&"sanity", 100.0)
	ad.call(&"set_dread_override", 0.0)
	ad.call(&"enter_room", "R1")
	for _i in range(40):
		ad.call(&"step_simulation", 0.05)
	_check(float(ad.call(&"get_ambience_lowpass_hz")) > 17500.0, "LPF should be ~18kHz at 100 sanity")
	_check(float(ad.call(&"get_ambience_distortion")) < 0.01, "Distortion should be 0.0 at 100 sanity")

	var hb_before_sanity: int = int(ad.call(&"get_heartbeat_count"))
	gs.set(&"sanity", 25.0)
	for _i in range(45):
		ad.call(&"step_simulation", 0.05)
	_check(float(ad.call(&"get_mental_strain")) >= 0.74, "mental_strain should reflect sanity=25")
	_check(float(ad.call(&"get_ambience_lowpass_hz")) < 12000.0, "LPF should drop under sanity < 40")
	_check(float(ad.call(&"get_ambience_distortion")) > 0.08, "Distortion should rise under sanity < 40")
	_check(int(ad.call(&"get_heartbeat_count")) > hb_before_sanity, "Heartbeat should pulse under sanity < 40")

	# Now reset sanity to 100 and drive via dread_override = 0.70
	gs.set(&"sanity", 100.0)
	ad.call(&"set_dread_override", 0.0)
	for _i in range(40):
		ad.call(&"step_simulation", 0.05)
	var hb_before_dread: int = int(ad.call(&"get_heartbeat_count"))
	ad.call(&"set_dread_override", 0.70)
	for _i in range(45):
		ad.call(&"step_simulation", 0.05)
	_check(float(ad.call(&"get_mental_strain")) >= 0.69, "mental_strain should reflect dread_override=0.7")
	_check(float(ad.call(&"get_ambience_lowpass_hz")) < 15000.0, "LPF should drop under dread_override=0.7")
	_check(float(ad.call(&"get_ambience_distortion")) > 0.05, "Distortion should rise under dread_override=0.7")
	_check(int(ad.call(&"get_heartbeat_count")) > hb_before_dread, "Heartbeat should pulse under dread_override=0.7")
	ad.call(&"set_dread_override", 0.0)

	# 5. Verify irregular off-grid uncomfortable_beep_pulse in clinical lab & globally < 30 sanity
	gs.set(&"sanity", 100.0)
	ad.call(&"enter_room", "P10")
	var beep_before_lab: int = int(ad.call(&"get_beep_count"))
	for _i in range(70):
		ad.call(&"step_simulation", 0.05)
	_check(int(ad.call(&"get_beep_count")) > beep_before_lab, "Clinical lab P10 did not fire uncomfortable_beep_pulse")

	ad.call(&"enter_room", "R1")
	gs.set(&"sanity", 20.0)
	var beep_before_low: int = int(ad.call(&"get_beep_count"))
	for _i in range(110):
		ad.call(&"step_simulation", 0.05)
	_check(int(ad.call(&"get_beep_count")) > beep_before_low, "Global sanity < 30 did not fire uncomfortable_beep_pulse in R1")
	gs.set(&"sanity", 100.0)

	# 6. Verify Playdead Silence-as-Floor (R8, P9, P27, P13 @ t=1.0, post-Watcher trigger_silence) + BLOOD_MOON_ROOMS (P25, P26)
	for sroom in ["R8", "P9", "P27"]:
		ad.call(&"enter_room", sroom)
		ad.call(&"step_simulation", 0.05)
		_check(float(ad.call(&"get_ambience_target_db")) <= -79.0, "Silence room %s did not mute Ambience" % sroom)

	for bm_room in ["P25", "P26"]:
		ad.call(&"enter_room", bm_room)
		ad.call(&"step_simulation", 0.05)
		_check(StringName(ad.call(&"resolve_room_surface", bm_room)) == &"stone", "BLOOD_MOON room %s surface expected stone" % bm_room)
		_check(float(ad.call(&"get_ambience_target_db")) >= -19.0 and float(ad.call(&"get_ambience_target_db")) <= -17.0, "BLOOD_MOON room %s ambience expected ~-18 dB, got %.2f" % [bm_room, float(ad.call(&"get_ambience_target_db"))])
		var amb_active: AudioStreamPlayer = ad.get(&"_amb_active") as AudioStreamPlayer
		_check(amb_active != null and absf(amb_active.pitch_scale - 0.78) < 0.01, "BLOOD_MOON room %s drone pitch expected 0.78" % bm_room)

	ad.call(&"enter_room", "P13")
	ad.call(&"set_funeral_silence", 1.0)
	ad.call(&"step_simulation", 0.05)
	_check(float(ad.call(&"get_ambience_target_db")) <= -79.0, "P13 at t=1.0 did not mute Ambience")

	ad.call(&"enter_room", "P2")
	ad.call(&"trigger_silence", 3.0)
	ad.call(&"step_simulation", 0.05)
	_check(float(ad.call(&"get_ambience_target_db")) <= -79.0, "Post-Watcher trigger_silence did not mute Ambience")

	# 7. Verify P13 0.45s-delayed echo footsteps via delta
	ad.call(&"enter_room", "P13")
	var echo_before: int = int(ad.call(&"get_echo_fired_count"))
	ad.call(&"queue_echo_footstep", 0.45)
	for _i in range(6):
		ad.call(&"step_simulation", 0.05) # 0.30s
	_check(int(ad.call(&"get_echo_fired_count")) == echo_before, "Echo footstep fired too early at 0.30s")
	for _i in range(5):
		ad.call(&"step_simulation", 0.05) # 0.55s total
	_check(int(ad.call(&"get_echo_fired_count")) == echo_before + 1, "Echo footstep did not fire by 0.55s")

	# 8. Verify EVP ducking drops Ambience -6 dB during evp_choir_weep
	ad.call(&"enter_room", "R12")
	ad.call(&"play_voice", &"evp_choir_weep_01", true)
	for _i in range(5):
		ad.call(&"step_simulation", 0.05)
	_check(bool(ad.call(&"is_ducking")), "AudioDirector should report ducking active")
	_check(float(ad.call(&"get_ambience_bus_db")) <= -5.5, "Ambience bus should duck to ~-6 dB during EVP")
	for _i in range(60):
		ad.call(&"step_simulation", 0.05) # 3.0s recovery
	_check(float(ad.call(&"get_ambience_bus_db")) > -0.5, "Ambience bus failed to recover from EVP ducking")

	# 9. Verify GameState.emit_hyperglitch() triggers hyperglitch_tear safely with cooldown
	for _i in range(12):
		ad.call(&"step_simulation", 0.05)
	var hg_before: int = int(ad.call(&"get_hyperglitch_sfx_count"))
	gs.call(&"emit_hyperglitch", 0.85)
	_check(int(ad.call(&"get_hyperglitch_sfx_count")) == hg_before + 1, "emit_hyperglitch did not trigger hyperglitch_tear")
	gs.call(&"emit_hyperglitch", 0.85)
	_check(int(ad.call(&"get_hyperglitch_sfx_count")) == hg_before + 1, "hyperglitch_tear cooldown failed to prevent spam")

	# 10. Verify cc0_overrides resolver fallback
	var resolved: String = String(ad.call(&"resolve_audio_path", "foley", "step_stone_01.wav"))
	_check(resolved == "res://assets/audio/ch01/foley/step_stone_01.wav", "cc0_overrides fallback failed: %s" % resolved)

	# 10b. Verify chapter01_complete settles to total silence & GameState.reset_run() resets AudioDirector cleanly
	ad.call(&"enter_room", "P13")
	ad.call(&"set_dread_override", 0.88)
	ad.call(&"queue_echo_footstep", 0.45)
	gs.set(&"chapter01_complete", true)
	var beeps_end: int = int(ad.call(&"get_beep_count"))
	var hb_end: int = int(ad.call(&"get_heartbeat_count"))
	for _i in range(40):
		ad.call(&"step_simulation", 0.05)
	_check(float(ad.call(&"get_ambience_target_db")) <= -79.0, "chapter01_complete did not settle Ambience to total silence")
	_check(int(ad.call(&"get_beep_count")) == beeps_end and int(ad.call(&"get_heartbeat_count")) == hb_end, "chapter01_complete still fired beeps or heartbeats")
	gs.call(&"reset_run")
	ad.call(&"step_simulation", 0.05)
	_check(float(ad.call(&"get_ambience_target_db")) >= -21.0 and float(ad.call(&"get_ambience_target_db")) <= -16.0, "reset_run() did not restore R1 civic ambience bed (-21..-16 dB), got %.2f" % float(ad.call(&"get_ambience_target_db")))
	_check(float(ad.call(&"get_mental_strain")) < 0.25, "reset_run() did not clear AudioDirector dread_override/mental_strain")

	# 11. Verify all 16 Chapter 01 rooms instantiate cleanly + 60-frame R1 smoke run
	gs.call(&"reset_run")
	for room_name in ALL_ROOMS:
		var path: String = "res://scenes/rooms/ch01/%s.tscn" % room_name
		var ps: PackedScene = load(path) as PackedScene
		_check(ps != null, "Failed to load room scene: %s" % path)
		if ps == null:
			continue
		var inst: Node = ps.instantiate()
		_check(inst != null, "Failed to instantiate room: %s" % room_name)
		root.add_child(inst)
		if room_name == "R1":
			for _f in range(60):
				ad.call(&"step_simulation", 1.0 / 60.0)
				if inst.has_method(&"_process"):
					inst.call(&"_process", 1.0 / 60.0)
		root.remove_child(inst)
		inst.free()

	if _failures.is_empty():
		print("PASS: verify_ch01_full (80 streams, 5x4 surface randomizers, -22 dB footsteps / -29 dB echo, jump/wall_kick/turn/land, gear chains, boot-frame silence, P27 silence, P25/P26 blood moon, End Card silence, reset_run -18 dB, 6 buses, 16 rooms + 60f R1 smoke)")
		quit(0)
	else:
		printerr("FAIL: verify_ch01_full (%d failures)" % _failures.size())
		quit(1)
