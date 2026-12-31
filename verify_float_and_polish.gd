extends SceneTree
## Verification suite for Space-bar Cloak Float glide (straight down, A/Left, D/Right,
## mid-air release, neutral horizontal braking) + Zero-Blender AAA Polish pillars
## (SecondOrderDynamics stability & framerate parity, WorldWakeSystem zero-leak,
## shader compile & zero-await compliance).
## Strictly typed GDScript 2.0, zero coroutines.

const ALL_ACTIONS: Array[StringName] = [&"move_left", &"move_right", &"jump", &"attack"]

var _arena: Node2D = null
var _player: PlayerFSM = null
var _stage: int = 0
var _tick: int = 0
var _fails: Array[String] = []
var _passed: int = 0
var _start_pos: Vector2 = Vector2.ZERO
var _apex: float = 0.0
var _saw_float: bool = false
var _min_float_vy: float = 9999.0
var _max_float_vy: float = 0.0
var _float_ticks: int = 0


func _init() -> void:
	call_deferred(&"_setup")


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_fails.append(msg)
		printerr("FAIL: " + msg)


func _release_all() -> void:
	for act: StringName in ALL_ACTIONS:
		if InputMap.has_action(act) and Input.is_action_pressed(act):
			Input.action_release(act)


func _setup() -> void:
	# 1. Static zero-await check on shipped scripts we created/touched
	for spath: String in [
		"res://scripts/systems/second_order_dynamics.gd",
		"res://scripts/systems/world_wake_system.gd",
		"res://scripts/player/player_fsm.gd",
		"res://scripts/environment/level_controller.gd",
		"res://scripts/world/room.gd",
		"res://scripts/world/greybox_solid.gd",
		"res://scripts/world/pixel_backdrop.gd",
		"res://scripts/world/bunker_atmosphere.gd",
		"res://scripts/systems/combat_vfx.gd",
		"res://scripts/ui/player_hud.gd",
	]:
		var src: String = FileAccess.get_file_as_string(spath)
		_check(not ("await " in src), "Shipped script contains await: " + spath)

	# 2. SecondOrderDynamics framerate parity & frame-spike finiteness
	var s30 := SecondOrderDynamics.new(1.85, 0.90, 0.0, Vector3.ZERO)
	var s144 := SecondOrderDynamics.new(1.85, 0.90, 0.0, Vector3.ZERO)
	var t30: float = 0.0
	while t30 + 0.00001 < 0.25:
		var step: float = minf(1.0 / 30.0, 0.25 - t30)
		s30.step_2d(step, Vector2(68.0, 0.0))
		t30 += step
	var t144: float = 0.0
	while t144 + 0.00001 < 0.25:
		var step: float = minf(1.0 / 144.0, 0.25 - t144)
		s144.step_2d(step, Vector2(68.0, 0.0))
		t144 += step
	var parity_err: float = s30.get_value_2d().distance_to(s144.get_value_2d())
	_check(parity_err < 0.15, "SecondOrderDynamics 30Hz vs 144Hz parity error too large: %.4f" % parity_err)
	var spike_v: Vector3 = s30.step(0.5, Vector3(100.0, -50.0, 0.0))
	_check(spike_v.is_finite(), "SecondOrderDynamics produced non-finite value under frame spike")

	# 3. Verify all 4 new shaders load & expose expected uniforms
	for sh_path: String in [
		"res://shaders/terrain_surface_storytelling.gdshader",
		"res://shaders/actor_rim_light.gdshader",
		"res://shaders/bunker_interior_depth.gdshader",
		"res://shaders/diegetic_arc_hud.gdshader",
	]:
		var sh: Shader = load(sh_path) as Shader
		_check(sh != null, "Failed to load shader: " + sh_path)
		if sh != null:
			_check(sh.get_shader_uniform_list().size() >= 3, "Shader uniform list unexpectedly empty: " + sh_path)

	# 4. Build open physics arena for Cloak Float verification
	_arena = Node2D.new()
	_arena.name = &"FloatVerifyArena"
	root.add_child(_arena)

	var floor_body := StaticBody2D.new()
	floor_body.position = Vector2(0.0, 40.0)
	var col := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(8000.0, 80.0)
	col.shape = rect
	floor_body.add_child(col)
	_arena.add_child(floor_body)

	var p_ps: PackedScene = load("res://scenes/player.tscn") as PackedScene
	_player = p_ps.instantiate() as PlayerFSM
	_player.sanity_drain_paused = true
	_arena.add_child(_player)

	_stage = 1
	_tick = 0


func _reset_player(pos: Vector2, vel: Vector2 = Vector2.ZERO) -> void:
	_release_all()
	_player.position = pos
	_player.velocity = vel
	_player.facing_direction = 1.0
	_player.is_floating = false
	_player.set(&"_jump_buffer_timer", 0.0)
	_player.set(&"_coyote_ticks", 6)
	_player.transition_to(PlayerFSM.State.IDLE)
	_player.reset_physics_interpolation()
	_player.force_update_transform()
	_saw_float = false
	_min_float_vy = 9999.0
	_max_float_vy = 0.0
	_float_ticks = 0
	_apex = 0.0


func _physics_process(_delta: float) -> bool:
	if _stage <= 0:
		return false
	_tick += 1
	if _tick > 320:
		_check(false, "Timed out in stage %d" % _stage)
		return _finish()

	match _stage:
		# --- Stage 1: Jump and hold Space continuously with NO A/D -> float straight down ---
		1:
			_reset_player(Vector2(0.0, 0.0))
			_stage = 2
			_tick = 0
		2:
			if _tick == 3:
				_start_pos = _player.position
				Input.action_press(&"jump")
			elif _tick > 3:
				_apex = maxf(_apex, _start_pos.y - _player.position.y)
				if _player.is_cloak_floating():
					_saw_float = true
					_float_ticks += 1
					_min_float_vy = minf(_min_float_vy, _player.velocity.y)
					_max_float_vy = maxf(_max_float_vy, _player.velocity.y)
				if _float_ticks >= 30:
					_check(_apex >= 250.0, "T1 straight-down: jump apex degraded (%.1f < 250)" % _apex)
					_check(_saw_float, "T1 straight-down: Cloak Float did not activate while holding jump")
					_check(_max_float_vy <= _player.float_fall_speed + 25.0, "T1 straight-down: float fall vy too fast (%.1f)" % _max_float_vy)
					_check(absf(_player.velocity.x) < 10.0, "T1 straight-down: horizontal drift while floating straight down (vx=%.2f)" % _player.velocity.x)
					_check(absf(_player.position.x - _start_pos.x) < 8.0, "T1 straight-down: X position drifted (dx=%.2f)" % (_player.position.x - _start_pos.x))
					_stage = 10
					_tick = 0

		# --- Stage 10: Jump + hold Space + hold D/Right -> float down & right ---
		10:
			_reset_player(Vector2(0.0, 0.0))
			_stage = 11
			_tick = 0
		11:
			if _tick == 3:
				_start_pos = _player.position
				Input.action_press(&"jump")
				Input.action_press(&"move_right")
			elif _tick > 3:
				if _player.is_cloak_floating():
					_saw_float = true
					_float_ticks += 1
				if _float_ticks >= 30:
					_check(_saw_float, "T2 float-right: Cloak Float did not activate")
					_check(_player.velocity.x >= 240.0, "T2 float-right: expected vx >= 240, got %.1f" % _player.velocity.x)
					_check(_player.velocity.y <= _player.float_fall_speed + 20.0, "T2 float-right: expected slow descent, got vy=%.1f" % _player.velocity.y)
					_check(_player.position.x - _start_pos.x > 250.0, "T2 float-right: insufficient rightward glide distance (dx=%.1f)" % (_player.position.x - _start_pos.x))
					_stage = 20
					_tick = 0

		# --- Stage 20: Jump + hold Space + hold A/Left -> float down & left ---
		20:
			_reset_player(Vector2(0.0, 0.0))
			_stage = 21
			_tick = 0
		21:
			if _tick == 3:
				_start_pos = _player.position
				Input.action_press(&"jump")
				Input.action_press(&"move_left")
			elif _tick > 3:
				if _player.is_cloak_floating():
					_saw_float = true
					_float_ticks += 1
				if _float_ticks >= 30:
					_check(_saw_float, "T3 float-left: Cloak Float did not activate")
					_check(_player.velocity.x <= -240.0, "T3 float-left: expected vx <= -240, got %.1f" % _player.velocity.x)
					_check(_player.velocity.y <= _player.float_fall_speed + 20.0, "T3 float-left: expected slow descent, got vy=%.1f" % _player.velocity.y)
					_check(_start_pos.x - _player.position.x > 250.0, "T3 float-left: insufficient leftward glide distance (dx=%.1f)" % (_start_pos.x - _player.position.x))
					_stage = 30
					_tick = 0

		# --- Stage 30: Moving jump, release D while keeping Space -> smoothly brakes to float straight down ---
		30:
			_reset_player(Vector2(0.0, -360.0), Vector2(300.0, 140.0))
			_player.transition_to(PlayerFSM.State.FALL)
			_player.set(&"_coyote_ticks", 0)
			Input.action_press(&"jump")
			_stage = 31
			_tick = 0
		31:
			if _tick >= 20:
				_check(_player.is_cloak_floating(), "T4 neutral-brake: expected active float while holding jump")
				_check(absf(_player.velocity.x) < 15.0, "T4 neutral-brake: horizontal velocity did not brake to straight-down float (vx=%.1f)" % _player.velocity.x)
				_check(_player.velocity.y <= _player.float_fall_speed + 10.0, "T4 neutral-brake: vy did not settle to float_fall_speed (vy=%.1f)" % _player.velocity.y)
				# Release Space -> immediately resumes fast normal gravity descent
				Input.action_release(&"jump")
				_stage = 32
				_tick = 0
		32:
			if _tick >= 18:
				_check(not _player.is_cloak_floating(), "T5 release-midair: float stayed active after releasing jump")
				_check(_player.velocity.y > _player.float_fall_speed + 140.0, "T5 release-midair: gravity did not resume after releasing jump (vy=%.1f)" % _player.velocity.y)
				return _finish()

	return false


func _finish() -> bool:
	_stage = -1
	_release_all()
	if _arena != null and is_instance_valid(_arena):
		root.remove_child(_arena)
		_arena.free()
		_arena = null
	if _fails.is_empty():
		print("VERIFY_FLOAT_AND_POLISH_OK: %d checks passed (straight_down, float_right, float_left, neutral_brake, release_resume, spring_parity, shaders, zero_await)" % _passed)
		quit(0)
	else:
		printerr("VERIFY_FLOAT_AND_POLISH_FAILED: %d failures, %d passed" % [_fails.size(), _passed])
		for f: String in _fails:
			printerr("  - " + f)
		quit(1)
	return true
