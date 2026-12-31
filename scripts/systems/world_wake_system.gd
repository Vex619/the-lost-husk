class_name WorldWakeSystem
extends Node2D
## Room-scoped reactive atmosphere & grounding driver (zero-Blender Pillars 2A & 2B):
## - Uploads 6 compact vec4 shader globals once per frame (<0.02 ms CPU, zero buffer bloat)
##   driving procedural terrain lighting, flora cantilever parting, fog wake eddies, and
##   2D interior-depth parallax across every material in the room.
## - Evaluates Analytical Floor Contact AO (capped at 6 nearest actors, raycasted onto
##   walkable geometry below) so the wanderer and enemies stay visually grounded even
##   while jumping or Cloak-Floating.
## - Tracks up to 4 decaying floor/water wake ripples for wet-floor reflection shaders.
## Strictly typed GDScript 2.0, zero coroutines, zero ObjectDB leaks.

const MAX_CONTACT_ACTORS: int = 6
const MAX_WAKE_RIPPLES: int = 4
const MAX_AO_RAY_DIST: float = 340.0
const RIPPLE_TTL: float = 1.15
const ENEMY_SCAN_INTERVAL: float = 0.25
const DEFAULT_LANTERN_COLOR: Color = Color(0.22, 0.96, 1.0, 1.0)

var _room: Node = null
var _player: PlayerFSM = null
var _atmo: Node = null
var _room_size: Vector2 = Vector2(1440.0, 800.0)
var _wet_strength: float = 0.0
var _wet_floor_y: float = -1.0

var _cached_enemies: Array[Node2D] = []
var _enemy_scan_timer: float = 0.0
var _contact_shadows: Array[Dictionary] = []

var _ripple_pos: PackedVector2Array = PackedVector2Array()
var _ripple_age: PackedFloat32Array = PackedFloat32Array()
var _ripple_strength: PackedFloat32Array = PackedFloat32Array()
var _ripple_cursor: int = 0
var _last_float_ripple_t: float = 0.0
var _last_step_pos: Vector2 = Vector2.INF
var _was_on_floor: bool = true


func _init() -> void:
	_ripple_pos.resize(MAX_WAKE_RIPPLES)
	_ripple_age.resize(MAX_WAKE_RIPPLES)
	_ripple_strength.resize(MAX_WAKE_RIPPLES)
	for i: int in range(MAX_WAKE_RIPPLES):
		_ripple_pos[i] = Vector2.ZERO
		_ripple_age[i] = RIPPLE_TTL + 1.0
		_ripple_strength[i] = 0.0


func _ready() -> void:
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_to_group(&"world_wake_system")


func setup(p_room: Node, p_player: PlayerFSM, p_room_size: Vector2) -> void:
	_room = p_room
	_player = p_player
	_room_size = Vector2(maxf(p_room_size.x, 320.0), maxf(p_room_size.y, 240.0))
	if _room != null:
		_atmo = _room.get_node_or_null("BunkerAtmosphere")
		if _atmo != null:
			_wet_floor_y = float(_atmo.get(&"wet_floor_world_y"))
			_wet_strength = clampf(float(_atmo.get(&"wet_strength")), 0.0, 1.0)
	_scan_room_enemies()
	_upload_shader_globals()


static func get_for_node(node: Node) -> WorldWakeSystem:
	var cur: Node = node
	while cur != null:
		var ch: Node = cur.get_node_or_null("WorldWakeSystem")
		if ch is WorldWakeSystem:
			return ch as WorldWakeSystem
		cur = cur.get_parent()
	if node != null and node.is_inside_tree() and node.get_tree() != null:
		return node.get_tree().get_first_node_in_group(&"world_wake_system") as WorldWakeSystem
	return null


func emit_wake_ripple(world_pos: Vector2, strength: float = 0.75) -> void:
	if not world_pos.is_finite():
		return
	var idx: int = _ripple_cursor
	_ripple_cursor = (_ripple_cursor + 1) % MAX_WAKE_RIPPLES
	_ripple_pos[idx] = world_pos
	_ripple_age[idx] = 0.0
	_ripple_strength[idx] = clampf(strength, 0.0, 1.2)


func fill_ripple_uniforms(canvas_xform: Transform2D, viewport_size: Vector2, mat: ShaderMaterial) -> void:
	if mat == null or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var inv_w: float = 1.0 / viewport_size.x
	var inv_h: float = 1.0 / viewport_size.y
	const NAMES: Array[StringName] = [&"wake_ripple0", &"wake_ripple1", &"wake_ripple2", &"wake_ripple3"]
	for i: int in range(MAX_WAKE_RIPPLES):
		var age: float = _ripple_age[i]
		var str_val: float = _ripple_strength[i]
		if age >= RIPPLE_TTL or str_val <= 0.001:
			mat.set_shader_parameter(NAMES[i], Vector4(0.5, 0.5, 1.0, 0.0))
			continue
		var sp: Vector2 = canvas_xform * _ripple_pos[i]
		var phase: float = clampf(age / RIPPLE_TTL, 0.0, 1.0)
		var eff_s: float = str_val * (1.0 - phase) * (1.0 - phase)
		mat.set_shader_parameter(NAMES[i], Vector4(sp.x * inv_w, sp.y * inv_h, phase, eff_s))


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	for i: int in range(MAX_WAKE_RIPPLES):
		if _ripple_age[i] < RIPPLE_TTL:
			_ripple_age[i] += dt

	_enemy_scan_timer -= dt
	if _enemy_scan_timer <= 0.0:
		_enemy_scan_timer = ENEMY_SCAN_INTERVAL
		_scan_room_enemies()

	_update_player_ripples(dt)
	_upload_shader_globals()
	_rebuild_contact_ao()
	queue_redraw()


func _update_player_ripples(dt: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var on_floor: bool = _player.is_on_floor()
	var near_wet: bool = _wet_strength > 0.05 and _wet_floor_y > 0.0 and absf(_player.global_position.y - _wet_floor_y) < 180.0

	# Emit landing shock ripple on floor contact
	if on_floor and not _was_on_floor:
		emit_wake_ripple(_player.global_position, 1.0 if near_wet else 0.65)
	_was_on_floor = on_floor

	# Emit subtle stride ripples while running on wet stone
	if on_floor and absf(_player.velocity.x) > 90.0:
		if not _last_step_pos.is_finite() or _player.global_position.distance_squared_to(_last_step_pos) >= 3025.0:
			_last_step_pos = _player.global_position
			if near_wet:
				emit_wake_ripple(_player.global_position, 0.55)
	elif not on_floor:
		_last_step_pos = Vector2.INF

	# Emit gentle downward cloak-draft ripples while Cloak-Floating near wet floor
	if _player.has_method(&"is_cloak_floating") and bool(_player.call(&"is_cloak_floating")):
		_last_float_ripple_t -= dt
		if _last_float_ripple_t <= 0.0 and near_wet:
			_last_float_ripple_t = 0.24
			emit_wake_ripple(Vector2(_player.global_position.x, _wet_floor_y), 0.48)
	else:
		_last_float_ripple_t = 0.0


func _upload_shader_globals() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	var xdim_active: bool = gs != null and bool(gs.get(&"x_dim_active"))
	var xdim_blend: float = 1.0 if xdim_active else 0.0

	var lantern_pos: Vector2 = Vector2(_room_size.x * 0.5, _room_size.y * 0.5)
	var lantern_rad: float = 280.0
	var lantern_energy: float = 0.0
	var lantern_col: Color = DEFAULT_LANTERN_COLOR
	var wake_x: float = -9999.0
	var wake_y: float = -9999.0
	var wake_vx: float = 0.0
	var float_str: float = 0.0

	if _player != null and is_instance_valid(_player):
		wake_x = _player.global_position.x
		wake_y = _player.global_position.y
		wake_vx = clampf(_player.velocity.x / maxf(_player.move_speed, 1.0), -1.5, 1.5)
		if _player.has_method(&"get_float_blend"):
			float_str = clampf(float(_player.call(&"get_float_blend")), 0.0, 1.0)
		var lgt: PointLight2D = _player.lantern_light
		if lgt != null and is_instance_valid(lgt):
			lantern_pos = lgt.global_position
			lantern_col = lgt.color
			lantern_energy = maxf(0.0, lgt.energy) if (lgt.visible and lgt.enabled and not xdim_active) else 0.0
		else:
			lantern_pos = _player.global_position + Vector2(-24.0 * _player.facing_direction, -44.0)
			lantern_energy = 0.0 if xdim_active else 0.85
		var s_ratio: float = _player.get_sanity_ratio()
		lantern_rad = lerpf(165.0, 320.0, s_ratio)

	var flash_pos: Vector2 = Vector2.ZERO
	var flash_rad: float = 420.0
	var flash_int: float = 0.0
	var flash_col: Color = Color(0.85, 0.94, 0.92, 1.0)
	if _atmo != null and is_instance_valid(_atmo):
		if _atmo.has_method(&"get_active_flash_intensity"):
			flash_int = float(_atmo.call(&"get_active_flash_intensity"))
		if flash_int > 0.001 and _atmo.has_method(&"get_active_flash_world_pos"):
			flash_pos = _atmo.call(&"get_active_flash_world_pos") as Vector2
			var fcol_v: Variant = _atmo.get(&"_flash_color")
			if fcol_v is Color:
				flash_col = fcol_v as Color
			var frad_v: Variant = _atmo.get(&"_flash_radius_px")
			if frad_v is float:
				flash_rad = maxf(float(frad_v), 32.0)

	var cam_center: Vector2 = _room_size * 0.5
	if is_inside_tree() and get_viewport() != null:
		var cam: Camera2D = get_viewport().get_camera_2d()
		if cam != null and is_instance_valid(cam):
			cam_center = cam.get_screen_center_position()

	RenderingServer.global_shader_parameter_set(
		&"husk_lantern_world",
		Vector4(lantern_pos.x, lantern_pos.y, lantern_rad, lantern_energy)
	)
	RenderingServer.global_shader_parameter_set(
		&"husk_lantern_color",
		Vector4(lantern_col.r, lantern_col.g, lantern_col.b, xdim_blend)
	)
	RenderingServer.global_shader_parameter_set(
		&"husk_player_wake",
		Vector4(wake_x, wake_y, wake_vx, float_str)
	)
	RenderingServer.global_shader_parameter_set(
		&"husk_flash_world",
		Vector4(flash_pos.x, flash_pos.y, flash_rad, flash_int)
	)
	RenderingServer.global_shader_parameter_set(
		&"husk_flash_color",
		Vector4(flash_col.r, flash_col.g, flash_col.b, _wet_strength)
	)
	RenderingServer.global_shader_parameter_set(
		&"husk_camera_world",
		Vector4(cam_center.x, cam_center.y, _room_size.x, _room_size.y)
	)


func _scan_room_enemies() -> void:
	_cached_enemies.clear()
	if _room == null or not is_instance_valid(_room):
		return
	for ch: Node in _room.get_children():
		if ch == _player or not (ch is Node2D):
			continue
		if not ch.has_method(&"take_damage"):
			continue
		if ch.has_method(&"is_dead") and bool(ch.call(&"is_dead")):
			continue
		if ch.has_method(&"is_dissolving") and bool(ch.call(&"is_dissolving")):
			continue
		_cached_enemies.append(ch as Node2D)


func _rebuild_contact_ao() -> void:
	_contact_shadows.clear()
	if not is_inside_tree():
		return
	var world: World2D = get_world_2d()
	if world == null or world.direct_space_state == null:
		return
	var space: PhysicsDirectSpaceState2D = world.direct_space_state
	var ref_pos: Vector2 = _player.global_position if (_player != null and is_instance_valid(_player)) else (_room_size * 0.5)

	# 1. Always ground the player first (Analytical Capsule Contact AO projected onto floor below)
	if _player != null and is_instance_valid(_player) and _player.current_state != PlayerFSM.State.DEATH:
		var base_rx: float = 17.0 if _player.is_transformed() else 26.0
		var is_flt: bool = _player.has_method(&"is_cloak_floating") and bool(_player.call(&"is_cloak_floating"))
		if is_flt:
			base_rx = 32.0
		var p_ao: Dictionary = _sample_ground_ao(space, _player.global_position, base_rx, _player.get_rid())
		if not p_ao.is_empty():
			p_ao["is_player"] = true
			p_ao["floating"] = is_flt
			_contact_shadows.append(p_ao)

	# 2. Sort remaining living enemies by distance and cap total AO actors at MAX_CONTACT_ACTORS (6)
	var nearest: Array[Dictionary] = []
	for en: Node2D in _cached_enemies:
		if not is_instance_valid(en) or not en.visible:
			continue
		if en.has_method(&"is_dead") and bool(en.call(&"is_dead")):
			continue
		if en.has_method(&"is_underground") and bool(en.call(&"is_underground")):
			continue
		var d2: float = en.global_position.distance_squared_to(ref_pos)
		if d2 > 900.0 * 900.0:
			continue
		nearest.append({"node": en, "d2": d2})

	nearest.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d2"]) < float(b["d2"]))
	var limit: int = mini(nearest.size(), MAX_CONTACT_ACTORS - _contact_shadows.size())
	for i: int in range(limit):
		var en: Node2D = nearest[i]["node"] as Node2D
		var excl_rid: RID = (en as CollisionObject2D).get_rid() if en is CollisionObject2D else RID()
		var rx: float = 38.0 if String(en.name).contains("Boss") else 24.0
		var e_ao: Dictionary = _sample_ground_ao(space, en.global_position, rx, excl_rid)
		if not e_ao.is_empty():
			e_ao["is_player"] = false
			e_ao["floating"] = false
			_contact_shadows.append(e_ao)


func _sample_ground_ao(space: PhysicsDirectSpaceState2D, actor_pos: Vector2, base_rx: float, excl_rid: RID) -> Dictionary:
	var from_p: Vector2 = actor_pos + Vector2(0.0, -14.0)
	var to_p: Vector2 = actor_pos + Vector2(0.0, MAX_AO_RAY_DIST)
	var excl: Array[RID] = []
	if excl_rid.is_valid():
		excl.append(excl_rid)
	var q := PhysicsRayQueryParameters2D.create(from_p, to_p, 1, excl)
	q.collide_with_bodies = true
	q.collide_with_areas = false
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return {}
	var ground_p: Vector2 = hit["position"] as Vector2
	var height_above: float = maxf(0.0, ground_p.y - actor_pos.y)
	# Smooth analytical solid-angle falloff: dense & crisp on contact, expands & softens with altitude
	var h_norm: float = clampf(height_above / MAX_AO_RAY_DIST, 0.0, 1.0)
	var strength: float = (1.0 - h_norm) * (1.0 - h_norm) * 0.72
	if strength < 0.03:
		return {}
	var radius_x: float = base_rx * lerpf(1.0, 1.48, h_norm)
	var radius_y: float = lerpf(4.5, 8.5, h_norm)
	return {
		"pos": ground_p,
		"rx": radius_x,
		"ry": radius_y,
		"strength": strength,
		"height": height_above,
	}


func _draw() -> void:
	# Pixel-snapped multi-ring Analytical Contact AO (3 nested stepped ovals, zero blur passes)
	for entry: Dictionary in _contact_shadows:
		var pos: Vector2 = (entry["pos"] as Vector2) - global_position
		var rx: float = float(entry["rx"])
		var ry: float = float(entry["ry"])
		var strength: float = float(entry["strength"])
		var cx: float = roundf(pos.x)
		var cy: float = roundf(pos.y) + 1.0

		# Outer penumbra band
		_draw_pixel_oval(cx, cy, rx, ry, Color(0.012, 0.008, 0.016, strength * 0.36))
		# Mid contact shadow
		_draw_pixel_oval(cx, cy, rx * 0.72, ry * 0.72, Color(0.012, 0.008, 0.016, strength * 0.56))
		# Core foot contact occlusion
		_draw_pixel_oval(cx, cy, rx * 0.42, maxf(ry * 0.45, 2.0), Color(0.008, 0.005, 0.012, strength * 0.74))

		# Subtle cyan-verdigris cloak-float air-ring shimmer projected on floor below when floating
		if bool(entry["floating"]):
			var h: float = float(entry["height"])
			var ring_a: float = clampf((1.0 - h / MAX_AO_RAY_DIST) * 0.28, 0.04, 0.28)
			var ring_r: float = roundf(rx * 1.18)
			draw_rect(Rect2(Vector2(cx - ring_r, cy - 1.0), Vector2(ring_r * 2.0, 2.0)), Color(0.22, 0.96, 1.0, ring_a))


func _draw_pixel_oval(cx: float, cy: float, rx: float, ry: float, col: Color) -> void:
	var half_h: int = maxi(1, int(roundf(ry * 0.5)))
	for row: int in range(-half_h, half_h + 1):
		var yn: float = float(row) / float(maxi(half_h + 1, 1))
		var span: float = roundf(rx * sqrt(maxf(0.0, 1.0 - yn * yn)))
		if span >= 1.0:
			draw_rect(Rect2(Vector2(cx - span, cy + float(row) * 2.0 - 1.0), Vector2(span * 2.0, 2.0)), col)
