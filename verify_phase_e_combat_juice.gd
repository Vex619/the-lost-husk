extends SceneTree
## Phase E headless verification suite:
## - All .gdshader files compile cleanly + combat_hit_flash.gdshader exposes 5 uniforms
## - All 17 Phase E VFX/stencil PNGs pass exact size, RGBA, binary alpha, <=16 opaque color QA
## - AudioDirector loads 65 streams incl. parry_glint_cue, unparryable_warn_cue, parry_clang_impact
## - Game-feel: overlapping hitstops unpause cleanly, real-time trauma decay, shake_strength=0,
##   reduce_flashing flash cap, squash-and-stretch returns to Vector2.ONE, combat input buffering
## - Souls readability & zero Polygon2D/Line2D VFX on pebbles, crate, dart, Shoebill projectiles/FX
## - GuardEnemy & HollowShoebillBoss parryable vs unparryable TelegraphGlint + StaggerHalo + no WingHitbox/StompEffect
## - Physics tuning: physics_interpolation=true + swept PebbleProjectile anti-tunnel vs 4px thin wall
## - Zero-text environmental signposting in R1.tscn, P1.tscn, P2.tscn (zero Hint* Labels, valid SignpostDecal)
## Strict GDScript 2.0 static typing, ZERO await/coroutines.

const VFX_DIR: String = "res://assets/art/ch01/vfx/"
const EXPECTED_VFX: Dictionary = {
	"melee_slash_sheet.png": Vector2i(512, 96),
	"pebble_sheet.png": Vector2i(128, 32),
	"pebble_crate_sheet.png": Vector2i(160, 64),
	"poison_dart_sheet.png": Vector2i(96, 24),
	"rubble_boulder_sheet.png": Vector2i(384, 96),
	"beak_shockwave_sheet.png": Vector2i(320, 64),
	"wing_sever_arc_sheet.png": Vector2i(960, 120),
	"eagle_shadow_sheet.png": Vector2i(768, 48),
	"debris_chips_sheet.png": Vector2i(96, 24),
	"sonic_ring_sheet.png": Vector2i(384, 96),
	"telegraph_glint_sheet.png": Vector2i(512, 64),
	"hit_sparks_sheet.png": Vector2i(768, 64),
	"stagger_halo_sheet.png": Vector2i(384, 40),
	"parry_ward_sheet.png": Vector2i(384, 96),
	"signpost_r1_move.png": Vector2i(192, 120),
	"signpost_p1_wallkick.png": Vector2i(192, 120),
	"signpost_p2_combat.png": Vector2i(192, 120),
}

const PEBBLE_SCRIPT: GDScript = preload("res://scripts/player/pebble_projectile.gd")
const PBOX_SCRIPT: GDScript = preload("res://scripts/world/pebble_supply_box.gd")

var _failed: int = 0
var _step: int = 0
var _tunnel_arena: Node2D = null
var _tunnel_pebble: Area2D = null
var _tunnel_wall_x: float = 500.0
var _tunnel_ticks: int = 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		printerr("FAIL: ", msg)
		_failed += 1


func _physics_process(_delta: float) -> bool:
	if _step == 0:
		_step = 1
		_run_sync_checks()
		if _failed > 0:
			printerr("VERIFY_PHASE_E_FAILED: failures=%d" % _failed)
			quit(1)
			return true
		_setup_tunnel_test()
		return false
	if _step == 1:
		_tunnel_ticks += 1
		if _tunnel_pebble == null or not is_instance_valid(_tunnel_pebble):
			_check(false, "Tunnel test pebble freed unexpectedly")
			_finish()
			return true
		var settled: bool = (int(_tunnel_pebble.get(&"state")) == 1)
		if settled or _tunnel_ticks >= 45:
			_check(settled, "Fast pebble (900 px/s) did not settle against 4px thin wall (state=%d, x=%.2f)" % [int(_tunnel_pebble.get(&"state")), _tunnel_pebble.global_position.x])
			_check(_tunnel_pebble.global_position.x <= _tunnel_wall_x, "Fast pebble tunnelled past 4px wall! x=%.2f > wall_x=%.2f" % [_tunnel_pebble.global_position.x, _tunnel_wall_x])
			_cleanup_tunnel_test()
			_finish()
			return true
	return false


func _finish() -> void:
	if _failed > 0:
		printerr("VERIFY_PHASE_E_FAILED: failures=%d" % _failed)
		quit(1)
	else:
		print("VERIFY_PHASE_E_OK: shaders_compiled=true vfx_17_qa=true audio_65=true hitstop_trauma_a11y=true squash_buffer=true zero_poly_vfx=true telegraphs_halos=true physics_interp_no_tunnel=true signposts_3=true")
		quit(0)


func _run_sync_checks() -> void:
	_test_shaders()
	_test_vfx_png_qa()
	_test_audio_65()
	_test_game_feel_and_buffers()
	_test_zero_poly_and_telegraphs()
	_test_signposts_and_physics_setting()


func _find_files(dir_path: String, ext: String) -> PackedStringArray:
	var out := PackedStringArray()
	for fname in DirAccess.get_files_at(dir_path):
		if fname.get_extension() == ext:
			out.append(dir_path.path_join(fname))
	for sub in DirAccess.get_directories_at(dir_path):
		if not sub.begins_with("."):
			out.append_array(_find_files(dir_path.path_join(sub), ext))
	return out


func _test_shaders() -> void:
	var shaders: PackedStringArray = _find_files("res://shaders", "gdshader")
	_check(shaders.size() >= 5, "Expected >=5 .gdshader files, got %d" % shaders.size())
	for spath in shaders:
		var sh: Shader = load(spath) as Shader
		_check(sh != null, "Failed to load shader: %s" % spath)
		if sh != null:
			var uniforms: Array = sh.get_shader_uniform_list()
			if spath.ends_with("combat_hit_flash.gdshader"):
				var names: Dictionary = {}
				for u in uniforms:
					names[String(u["name"])] = true
				for req: String in ["hit_flash", "flash_color", "rim_color", "rim_strength", "stagger_desat"]:
					_check(names.has(req), "combat_hit_flash.gdshader missing uniform: %s" % req)


func _test_vfx_png_qa() -> void:
	for fname: String in EXPECTED_VFX.keys():
		var expect_sz: Vector2i = EXPECTED_VFX[fname] as Vector2i
		var rpath: String = VFX_DIR + fname
		_check(ResourceLoader.exists(rpath), "Missing imported resource: %s" % rpath)
		var img: Image = Image.load_from_file(ProjectSettings.globalize_path(rpath))
		_check(img != null and not img.is_empty(), "Failed to load PNG: %s" % rpath)
		if img == null or img.is_empty():
			continue
		_check(img.get_size() == expect_sz, "PNG %s size mismatch: got %s expected %s" % [fname, str(img.get_size()), str(expect_sz)])
		var opaque_colors: Dictionary = {}
		var alpha_zero: int = 0
		var alpha_full: int = 0
		var bad_alpha: bool = false
		for y in range(img.get_height()):
			for x in range(img.get_width()):
				var c: Color = img.get_pixel(x, y)
				var a8: int = roundi(c.a * 255.0)
				if a8 == 0:
					alpha_zero += 1
				elif a8 == 255:
					alpha_full += 1
					var key: int = (roundi(c.r * 255.0) << 16) | (roundi(c.g * 255.0) << 8) | roundi(c.b * 255.0)
					opaque_colors[key] = true
				else:
					bad_alpha = true
		_check(not bad_alpha, "PNG %s has non-binary alpha pixel" % fname)
		_check(alpha_zero > 0 and alpha_full > 0, "PNG %s must have both transparent and opaque pixels" % fname)
		_check(opaque_colors.size() <= 16, "PNG %s exceeds 16 opaque colors: %d" % [fname, opaque_colors.size()])


func _test_audio_65() -> void:
	var ad: Node = root.get_node_or_null("AudioDirector")
	_check(ad != null, "AudioDirector autoload missing")
	if ad == null:
		return
	var count: int = int(ad.call(&"get_loaded_count"))
	_check(count >= 65, "Expected >= 65 AudioDirector streams, got %d" % count)
	for key: StringName in [&"parry_glint_cue", &"unparryable_warn_cue", &"parry_clang_impact"]:
		_check(ad.call(&"get_stream", key) != null, "Missing audio stream: %s" % String(key))
	for m: StringName in [&"play_parry_glint", &"play_unparryable_warn", &"play_parry_clang"]:
		_check(ad.has_method(m), "AudioDirector missing method: %s" % String(m))


func _test_game_feel_and_buffers() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	_check(gs != null, "GameState missing")
	if gs == null:
		return
	gs.set(&"shake_strength", 0.75)
	gs.set(&"reduce_flashing", true)
	gs.call(&"reset_run")
	gs.set(&"_fade_phase", 0)
	_check(is_equal_approx(float(gs.get(&"shake_strength")), 0.75), "reset_run() overwrote shake_strength")
	_check(bool(gs.get(&"reduce_flashing")), "reset_run() overwrote reduce_flashing")
	gs.set(&"shake_strength", 1.0)
	gs.set(&"reduce_flashing", false)

	var r1: Node = (load("res://scenes/rooms/ch01/R1.tscn") as PackedScene).instantiate()
	root.add_child(r1)
	var player: CharacterBody2D = r1.get_node("Player") as CharacterBody2D
	var cam: Camera2D = player.get_node("Camera2D") as Camera2D
	player.set(&"sanity_drain_paused", true)
	player.call(&"set_sanity", 100.0)

	# Reduce flashing caps flash <= 0.10
	gs.set(&"reduce_flashing", true)
	r1.call(&"trigger_impact", player.global_position, 0.02, 0.01, 0.85, 10.0, 0.0)
	_check(float(r1.get(&"_flash")) <= 0.101, "reduce_flashing did not cap _flash <= 0.10 (got %.3f)" % float(r1.get(&"_flash")))
	gs.set(&"reduce_flashing", false)

	# Overlapping hitstops 30ms apart -> unpause cleanly & trauma decays to 0
	r1.call(&"trigger_impact", player.global_position, 0.02, 0.01, 0.2, 14.0, 0.06, Vector2.RIGHT)
	r1.call(&"_process", 0.03)
	_check(paused, "Hitstop should remain paused at 30ms into 60ms stop")
	r1.call(&"trigger_impact", player.global_position, 0.02, 0.01, 0.2, 12.0, 0.06, Vector2.LEFT)
	r1.call(&"_process", 0.04)
	_check(paused, "Second overlapping hitstop should extend pause past first stop")
	r1.call(&"_process", 0.04)
	_check(not paused, "Overlapping hitstop did not unpause after expiry")
	for _i in range(40):
		r1.call(&"_process", 0.05)
	_check(is_equal_approx(float(r1.call(&"get_trauma")), 0.0), "Trauma did not decay to 0 (got %.4f)" % float(r1.call(&"get_trauma")))
	_check(cam.offset == Vector2.ZERO, "Camera2D.offset did not snap back to ZERO (got %s)" % str(cam.offset))

	# shake_strength = 0 guarantees Camera2D.offset == ZERO even under max trauma
	gs.set(&"shake_strength", 0.0)
	r1.call(&"add_trauma", 1.0, Vector2.RIGHT)
	r1.call(&"_process", 0.016)
	_check(cam.offset == Vector2.ZERO, "shake_strength=0 still moved Camera2D.offset: %s" % str(cam.offset))
	gs.set(&"shake_strength", 1.0)

	# Squash-and-stretch pops & restores exact Vector2.ONE (animated_sprite.scale == 1.45, 1.45)
	var spr: AnimatedSprite2D = player.get_node("AnimatedSprite2D") as AnimatedSprite2D
	player.call(&"on_parry_success", player.global_position + Vector2(60.0, 0.0))
	var sq_pop: Vector2 = player.call(&"get_visual_squash_scale") as Vector2
	_check(sq_pop != Vector2.ONE, "Parry did not trigger squash-and-stretch pop")
	_check(paused, "Parry success did not emit hitstop")
	for _i in range(5):
		r1.call(&"_process", 0.05)
	paused = false
	for _i in range(40):
		player.call(&"_physics_process", 0.05)
	_check((player.call(&"get_visual_squash_scale") as Vector2) == Vector2.ONE, "Squash scale did not snap back to Vector2.ONE")
	_check(spr.scale.is_equal_approx(Vector2(1.45, 1.45)), "AnimatedSprite2D.scale drifted from 1.45: %s" % str(spr.scale))

	# Combat input buffering: buffered attack pressed with 0.06s remaining cooldown fires on expiry
	var fired_attacks: Array[Vector2] = []
	player.connect(&"melee_attack_triggered", func(d: Vector2) -> void: fired_attacks.append(d))
	player.set(&"_attack_cooldown_timer", 0.06)
	player.set(&"_attack_buffer_timer", 0.12)
	player.set(&"current_state", 0)
	player.call(&"_physics_process", 0.05) # cd -> 0.01, buffer -> 0.07
	player.call(&"_physics_process", 0.02) # cd -> 0.00, buffer -> 0.05 -> fires!
	_check(fired_attacks.size() == 1, "Buffered attack did not fire when cooldown expired (count=%d)" % fired_attacks.size())

	root.remove_child(r1)
	r1.free()


func _has_poly_or_line(node: Node) -> bool:
	if node is Polygon2D or node is Line2D:
		return true
	for ch in node.get_children():
		if _has_poly_or_line(ch):
			return true
	return false


func _test_zero_poly_and_telegraphs() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	gs.set(&"r12_boss_dead", false)
	gs.set(&"p10_miniboss_dead", false)
	gs.set(&"next_spawn", &"from_p9")

	# PebbleProjectile & PebbleSupplyBox zero Polygon2D
	var tmp := Node2D.new()
	root.add_child(tmp)
	var peb: Area2D = PEBBLE_SCRIPT.new() as Area2D
	tmp.add_child(peb)
	_check(not _has_poly_or_line(peb), "PebbleProjectile still contains Polygon2D/Line2D")
	var pbox: Area2D = PBOX_SCRIPT.new() as Area2D
	tmp.add_child(pbox)
	_check(not _has_poly_or_line(pbox), "PebbleSupplyBox still contains Polygon2D/Line2D")
	root.remove_child(tmp)
	tmp.free()

	# GuardEnemy TELEGRAPH glint + STUNNED StaggerHalo
	var p10: Node = (load("res://scenes/rooms/ch01/P10.tscn") as PackedScene).instantiate()
	root.add_child(p10)
	var guard: Node2D = null
	for ch in p10.get_children():
		var scr: Script = ch.get_script() as Script
		if scr != null and scr.get_global_name() == &"GuardEnemy":
			guard = ch as Node2D
			break
	_check(guard != null, "P10 missing GuardEnemy")
	if guard != null:
		guard.call(&"transition_to", 2) # State.TELEGRAPH
		var gg: Node = guard.get_node_or_null("TelegraphGlint")
		_check(gg != null and bool(gg.get_meta(&"parryable", false)) == true, "GuardEnemy.TELEGRAPH missing parryable TelegraphGlint")
		guard.call(&"apply_stun", 1.2)
		_check(guard.get_node_or_null("StaggerHalo") != null, "GuardEnemy.STUNNED missing StaggerHalo")
		guard.call(&"transition_to", 1) # State.CHASE
		var halo_after: Node = guard.get_node_or_null("StaggerHalo")
		_check(halo_after == null or halo_after.is_queued_for_deletion(), "GuardEnemy did not clear StaggerHalo on leaving STUNNED")
	root.remove_child(p10)
	p10.free()

	# ScientistEnemy dart uses Sprite2D, zero Polygon2D
	var rsci: Node = (load("res://scenes/rooms/ch01/R_SCI.tscn") as PackedScene).instantiate()
	root.add_child(rsci)
	var sci: Node2D = null
	for ch in rsci.get_children():
		var scr: Script = ch.get_script() as Script
		if scr != null and scr.get_global_name() == &"ScientistEnemy":
			sci = ch as Node2D
			break
	if sci != null:
		sci.call(&"_spawn_needle_dart")
		var dart: Node = rsci.get_node_or_null("PoisonNeedleDart")
		_check(dart != null and not _has_poly_or_line(dart), "ScientistEnemy PoisonNeedleDart still contains Polygon2D/Line2D")
	root.remove_child(rsci)
	rsci.free()

	# HollowShoebillBoss telegraphs, StaggerHalo, Sprite2D VFX, ZERO WingHitbox/StompEffect
	var r12: Node = (load("res://scenes/rooms/ch01/R12.tscn") as PackedScene).instantiate()
	root.add_child(r12)
	var boss: Node2D = r12.get_node_or_null("HollowShoebillBoss") as Node2D
	_check(boss != null, "R12 missing HollowShoebillBoss")
	if boss != null:
		_check(boss.get_node_or_null("WingHitbox") == null and boss.get_node_or_null("StompEffect") == null, "HollowShoebillBoss must NOT have WingHitbox/StompEffect")
		# Parryable: WING_WINDUP (4)
		boss.call(&"transition_to", 4)
		var g_ww: Node = boss.get_node_or_null("TelegraphGlint")
		_check(g_ww != null and bool(g_ww.get_meta(&"parryable", false)) == true, "Shoebill WING_WINDUP missing parryable TelegraphGlint")
		# Parryable: WING_SWEEP (22)
		boss.call(&"transition_to", 22)
		var g_ws: Node = boss.get_node_or_null("TelegraphGlint")
		_check(g_ws != null and bool(g_ws.get_meta(&"parryable", false)) == true, "Shoebill WING_SWEEP missing parryable TelegraphGlint")
		# Parryable: interrupted AIR_DESCENT (7)
		boss.set(&"_aerial_interrupted", true)
		boss.call(&"transition_to", 7)
		var g_ai: Node = boss.get_node_or_null("TelegraphGlint")
		_check(g_ai != null and bool(g_ai.get_meta(&"parryable", false)) == true, "Shoebill interrupted AIR_DESCENT missing parryable TelegraphGlint")
		# Unparryable: un-interrupted AIR_DESCENT (7)
		boss.set(&"_aerial_interrupted", false)
		boss.call(&"transition_to", 3) # CHASING to allow re-entry
		boss.call(&"transition_to", 7)
		var g_au: Node = boss.get_node_or_null("TelegraphGlint")
		_check(g_au != null and bool(g_au.get_meta(&"parryable", true)) == false, "Shoebill uninterrupted AIR_DESCENT missing unparryable TelegraphGlint")
		# Unparryable: BEAK_WINDUP (19)
		boss.call(&"transition_to", 19)
		var g_bw: Node = boss.get_node_or_null("TelegraphGlint")
		_check(g_bw != null and bool(g_bw.get_meta(&"parryable", true)) == false, "Shoebill BEAK_WINDUP missing unparryable TelegraphGlint")
		# Unparryable: RUBBLE_RIP (23)
		boss.call(&"transition_to", 23)
		var g_rr: Node = boss.get_node_or_null("TelegraphGlint")
		_check(g_rr != null and bool(g_rr.get_meta(&"parryable", true)) == false, "Shoebill RUBBLE_RIP missing unparryable TelegraphGlint")
		var rprev: Node = r12.get_node_or_null("RubblePreview")
		_check(rprev is Sprite2D and not _has_poly_or_line(rprev), "RubblePreview is not Sprite2D")
		# StaggerHalo
		boss.call(&"_enter_stagger", 3.0)
		_check(boss.get_node_or_null("StaggerHalo") != null, "Shoebill STAGGERED missing StaggerHalo")
		boss.set(&"_stagger_locked", false)
		boss.call(&"transition_to", 3)
		var sh_after: Node = boss.get_node_or_null("StaggerHalo")
		_check(sh_after == null or sh_after.is_queued_for_deletion(), "Shoebill did not clear StaggerHalo on leaving STAGGERED")
		# Spawn VFX nodes and confirm zero Polygon2D/Line2D
		boss.call(&"_spawn_sonic_ring")
		boss.call(&"_spawn_ground_waves")
		boss.call(&"_spawn_eagle_shadow")
		boss.call(&"_spawn_slash_arc")
		boss.call(&"trigger_rubble_throw_now")
		for vname: String in ["SonicScreamRing", "BeakShockwave", "EagleTargetShadow", "WingSeverSlashArc", "RubbleBoulder"]:
			var vn: Node = r12.get_node_or_null(vname)
			_check(vn != null and vn is Sprite2D and not _has_poly_or_line(vn), "Shoebill VFX %s missing or not pure Sprite2D" % vname)
	root.remove_child(r12)
	r12.free()


func _test_signposts_and_physics_setting() -> void:
	var interp: bool = bool(ProjectSettings.get_setting("physics/common/physics_interpolation", false))
	_check(interp, "physics/common/physics_interpolation is not enabled in project.godot")
	for rpath: String in ["res://scenes/rooms/ch01/R1.tscn", "res://scenes/rooms/ch01/P1.tscn", "res://scenes/rooms/ch01/P2.tscn"]:
		var rm: Node = (load(rpath) as PackedScene).instantiate()
		root.add_child(rm)
		for ch in rm.get_children():
			if ch is Label and String(ch.name).begins_with("Hint"):
				_check(false, "Room %s still contains floating Hint label: %s" % [rpath, String(ch.name)])
		var decal: Node = rm.get_node_or_null("HandDrawnArt/SignpostDecal")
		_check(decal != null, "Room %s missing HandDrawnArt/SignpostDecal" % rpath)
		if decal != null:
			_check(decal.get(&"texture") != null, "SignpostDecal in %s has null texture" % rpath)
		root.remove_child(rm)
		rm.free()


func _setup_tunnel_test() -> void:
	_tunnel_arena = Node2D.new()
	_tunnel_arena.name = &"TunnelTestArena"
	root.add_child(_tunnel_arena)
	var wall := StaticBody2D.new()
	wall.collision_layer = 1
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(4.0, 400.0)
	cs.shape = rect
	wall.add_child(cs)
	wall.position = Vector2(_tunnel_wall_x, 0.0)
	_tunnel_arena.add_child(wall)

	_tunnel_pebble = PEBBLE_SCRIPT.new() as Area2D
	_tunnel_pebble.set(&"gravity_accel", 0.0)
	_tunnel_arena.add_child(_tunnel_pebble)
	_tunnel_pebble.call(&"launch_outgoing", Vector2(220.0, 0.0), Vector2.RIGHT, 900.0, 15.0)
	_tunnel_ticks = 0


func _cleanup_tunnel_test() -> void:
	if _tunnel_arena != null and is_instance_valid(_tunnel_arena):
		root.remove_child(_tunnel_arena)
		_tunnel_arena.free()
	_tunnel_arena = null
	_tunnel_pebble = null
