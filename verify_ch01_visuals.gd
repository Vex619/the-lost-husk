extends SceneTree

var _phase: int = 0
var _ticks: int = 0
var _ground: StaticBody2D = null
var _m_player: CharacterBody2D = null
var _start_pos: Vector2 = Vector2.ZERO
var _apex: float = 0.0
var _airborne: bool = false
var _measured_apex: float = 0.0
var _measured_reach: float = 0.0


func _initialize() -> void:
	_ground = StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = WorldBoundaryShape2D.new()
	_ground.add_child(shape)
	root.add_child(_ground)

	var packed: PackedScene = load("res://scenes/player.tscn") as PackedScene
	_m_player = packed.instantiate() as CharacterBody2D
	_m_player.position = Vector2(0.0, -64.0)
	root.add_child(_m_player)


func _physics_process(_delta: float) -> bool:
	if _phase < 3:
		_ticks += 1
		if _phase == 0 and _ticks >= 30:
			_phase = 1
			_ticks = 0
			Input.action_press(&"move_right")
		elif _phase == 1 and _ticks >= 30:
			_phase = 2
			_ticks = 0
			_start_pos = _m_player.position
			Input.action_press(&"jump")
		elif _phase == 2:
			_apex = maxf(_apex, _start_pos.y - _m_player.position.y)
			if not _m_player.is_on_floor():
				_airborne = true
			elif _airborne:
				Input.action_release(&"jump")
				Input.action_release(&"move_right")
				_measured_apex = _apex
				_measured_reach = _m_player.position.x - _start_pos.x
				_m_player.free()
				_ground.free()
				_phase = 3
		return false

	if _phase == 3:
		_phase = 4
		var ok: bool = _run_visual_checks()
		quit(0 if ok else 1)
		return true
	return false


func _run_visual_checks() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		printerr("FAIL: GameState autoload missing")
		return false

	# 1. Verify all 3 horror shaders compile and expose expected uniforms
	var expected_uniforms: Dictionary = {
		"res://shaders/sanity_darkness.gdshader": [
			"sanity", "player_screen_pos", "camera_offset_px",
			"dither_strength_high", "dither_strength_low",
			"fisheye_min", "fisheye_max", "tear_strength", "inner_corona_color",
		],
		"res://shaders/rot_sway.gdshader": [
			"sway_amp", "sway_speed", "breath_amp", "phase_offset",
		],
		"res://shaders/bayer_dissolve.gdshader": [
			"progress", "edge_width", "burn_color", "hot_color",
		],
	}
	for spath in expected_uniforms.keys():
		var sh: Shader = load(String(spath)) as Shader
		if sh == null:
			printerr("FAIL: shader failed to load: ", spath)
			return false
		var found: Dictionary = {}
		for u in sh.get_shader_uniform_list():
			found[String(u["name"])] = true
		var req_list: Array = expected_uniforms[spath]
		for req in req_list:
			if not found.has(String(req)):
				printerr("FAIL: shader ", spath, " missing uniform ", req)
				return false

	# 2. Verify RotProp instantiates all 8 PropKind enum variants cleanly
	var rot_script: GDScript = load("res://scripts/environment/rot_prop.gd") as GDScript
	if rot_script == null:
		printerr("FAIL: could not load rot_prop.gd")
		return false
	for kind_idx in range(8):
		var prop: Node2D = rot_script.new() as Node2D
		prop.set("kind", kind_idx)
		prop.set("prop_seed", 42 + kind_idx)
		root.add_child(prop)
		var poly_count: int = 0
		var has_sway_mat: bool = false
		for child in prop.get_children():
			if child is Polygon2D:
				poly_count += 1
				var sm: ShaderMaterial = (child as Polygon2D).material as ShaderMaterial
				if sm != null and sm.shader != null and sm.shader.resource_path == "res://shaders/rot_sway.gdshader":
					has_sway_mat = true
		if poly_count <= 0 or not has_sway_mat:
			printerr("FAIL: RotProp kind=", kind_idx, " polys=", poly_count, " sway=", has_sway_mat)
			prop.free()
			return false
		prop.free()

	# 3. Verify ambient particle scenes instantiate cleanly
	for fx_path in ["res://scenes/effects/spore_ash.tscn", "res://scenes/effects/viscous_drip.tscn"]:
		var fx_packed: PackedScene = load(fx_path) as PackedScene
		if fx_packed == null:
			printerr("FAIL: failed to load ", fx_path)
			return false
		var fx_inst: Node = fx_packed.instantiate()
		if not (fx_inst is GPUParticles2D):
			printerr("FAIL: expected GPUParticles2D root in ", fx_path)
			fx_inst.free()
			return false
		fx_inst.free()

	# 4. Verify DoorTrigger entry_cooldown (0.35s) + fresh body entry guard
	gs.set("_fade_phase", 0)
	gs.set("sanity", 100.0)
	gs.set("next_spawn", &"start")
	var r1: Node = (load("res://scenes/rooms/ch01/R1.tscn") as PackedScene).instantiate()
	root.add_child(r1)
	var player: Node = r1.get_node("Player")
	var door: Node = r1.get_node("ToP1")
	door.call("_on_body_entered", player)
	if bool(gs.call("is_transitioning")):
		printerr("FAIL: DoorTrigger fired during entry_cooldown")
		r1.free()
		return false
	door.call("_process", 0.4)
	# Must still require fresh entry after overlapping during cooldown
	door.call("_on_body_entered", player)
	if bool(gs.call("is_transitioning")):
		printerr("FAIL: DoorTrigger fired without fresh body exit/re-entry")
		r1.free()
		return false
	door.call("_on_body_exited", player)
	door.call("_on_body_entered", player)
	if not bool(gs.call("is_transitioning")):
		printerr("FAIL: DoorTrigger failed on fresh re-entry after cooldown")
		r1.free()
		return false
	r1.free()

	# 5. Verify real PlayerFSM jump reach clears every gap in R1..R_SCI at <= 78%
	if _measured_apex < 250.0 or _measured_reach < 480.0:
		printerr("FAIL: jump metrics too small apex=", _measured_apex, " reach=", _measured_reach)
		return false
	var max_step_y: float = _measured_apex * 0.78
	var max_gap_x: float = _measured_reach * 0.78
	var tut_rooms: Array[String] = [
		"res://scenes/rooms/ch01/R1.tscn",
		"res://scenes/rooms/ch01/P1.tscn",
		"res://scenes/rooms/ch01/P2.tscn",
		"res://scenes/rooms/ch01/R_SCI.tscn",
	]
	gs.set("_fade_phase", 0)
	for rpath in tut_rooms:
		var rm: Node = (load(rpath) as PackedScene).instantiate()
		root.add_child(rm)
		if rm.get_node_or_null("RotProps") == null:
			printerr("FAIL: missing RotProps in ", rpath)
			rm.free()
			return false
		if not _check_room_gaps(rm, rpath, max_step_y, max_gap_x):
			rm.free()
			return false
		if rpath.ends_with("R_SCI.tscn"):
			var sci: Node = rm.get_node_or_null("Scientist")
			if sci == null:
				printerr("FAIL: R_SCI missing Scientist")
				rm.free()
				return false
			var lines_arr: PackedStringArray = sci.get("lines")
			if lines_arr.size() != 3 or "remember how to breathe" not in lines_arr[0]:
				printerr("FAIL: R_SCI Scientist lines not updated")
				rm.free()
				return false
		rm.free()

	print("VERIFY_VISUALS_OK: shaders=3 rot_prop_variants=8 fx=2 door_guard=true jump_78pct_ok=true apex=%.1f reach=%.1f" % [_measured_apex, _measured_reach])
	return true


func _check_room_gaps(room: Node, spath: String, max_step_y: float, max_gap_x: float) -> bool:
	var solids: Node = room.get_node_or_null("Solids")
	if solids == null:
		printerr("FAIL: room missing Solids: ", spath)
		return false
	var platforms: Array[Rect2] = []
	for child in solids.get_children():
		if not (child is CollisionShape2D):
			continue
		var cs: CollisionShape2D = child as CollisionShape2D
		if not (cs.shape is RectangleShape2D):
			continue
		var sz: Vector2 = (cs.shape as RectangleShape2D).size
		if sz.x > sz.y and cs.position.y > 100.0:
			platforms.append(Rect2(cs.position - sz * 0.5, sz))
	if platforms.size() <= 1:
		return true
	platforms.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.y > b.position.y)
	for i in range(1, platforms.size()):
		var upper: Rect2 = platforms[i]
		var reachable: bool = false
		for j in range(i):
			var lower: Rect2 = platforms[j]
			var dy: float = lower.position.y - upper.position.y
			if dy > max_step_y:
				continue
			var dx: float = 0.0
			if upper.end.x < lower.position.x:
				dx = lower.position.x - upper.end.x
			elif lower.end.x < upper.position.x:
				dx = upper.position.x - lower.end.x
			if dx <= max_gap_x:
				reachable = true
				break
		if not reachable:
			printerr("FAIL: gap exceeds 78% reach in ", spath, " rect=", upper)
			return false
	return true
