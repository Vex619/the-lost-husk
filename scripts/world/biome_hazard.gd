class_name BiomeHazard
extends Area2D
## Deterministic cyclic biome hazard (undertow, spore geyser, brittle ice, eclipse beam).
## Strict GDScript 2.0 static typing, zero coroutines.

enum HazardKind {
	UNDERTOW_CURRENT,
	SPORE_GEYSER,
	BRITTLE_ICE,
	ECLIPSE_BEAM,
}

const SHEET_SPECS: Dictionary[HazardKind, Dictionary] = {
	HazardKind.UNDERTOW_CURRENT: {
		"path": "res://assets/art/ch01/metroidvania/hazard_undertow_jet_sheet.png",
		"hframes": 4,
		"active_start": 1,
		"tele_frame": 0,
	},
	HazardKind.SPORE_GEYSER: {
		"path": "res://assets/art/ch01/metroidvania/hazard_spore_geyser_sheet.png",
		"hframes": 5,
		"active_start": 2,
		"tele_frame": 1,
	},
	HazardKind.BRITTLE_ICE: {
		"path": "res://assets/art/ch01/metroidvania/hazard_ice_shelf_sheet.png",
		"hframes": 3,
		"active_start": 1,
		"tele_frame": 0,
	},
	HazardKind.ECLIPSE_BEAM: {
		"path": "res://assets/art/ch01/metroidvania/hazard_eclipse_ward_sheet.png",
		"hframes": 4,
		"active_start": 2,
		"tele_frame": 1,
	},
}

const DEFAULT_HFRAMES: int = 3
const ACTIVE_ANIM_FPS: float = 8.0
const SPORE_TICK_INTERVAL: float = 0.9
const ECLIPSE_TRAUMA_INTERVAL: float = 0.45

const COL_CYAN: Color = Color("#38F5FF")
const COL_AIR_SOFT: Color = Color("#9CB8B2")
const COL_SPORE: Color = Color("#3AD186")
const COL_VERDIGRIS: Color = Color("#32423B")
const COL_CRIMSON: Color = Color("#A63434")
const COL_OXBLOOD: Color = Color("#692125")
const COL_BONE: Color = Color("#D8E4DE")

@export var hazard_kind: HazardKind = HazardKind.UNDERTOW_CURRENT
@export var hazard_size: Vector2 = Vector2(180.0, 96.0)
@export var cycle_period: float = 3.4
@export var active_window: float = 1.35
@export var telegraph_window: float = 0.55
@export var phase_offset: float = 0.0
@export var push_vector: Vector2 = Vector2(-280.0, 0.0)
@export var light_drain_rate: float = 14.0

var _phase_time: float = 0.0
var _valve_paused: bool = false
var _base_push_vector: Vector2 = Vector2.ZERO
var _spore_cd: float = 0.0
var _eclipse_trauma_cd: float = 0.0
var _sfx_cd: float = 0.0
var _was_active: bool = false
var _sprite: Sprite2D = null
var _has_tex: bool = false
var _hframes: int = DEFAULT_HFRAMES
var _overlapping_players: Array[Node2D] = []


func _ready() -> void:
	_base_push_vector = push_vector
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	monitoring = true
	collision_layer = 0
	collision_mask = 1
	add_to_group(&"mv_biome_hazard")
	_ensure_collider()
	_build_visual()
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_sync_sprite_frame()
	queue_redraw()


func _physics_process(delta: float) -> void:
	_phase_time += delta
	_spore_cd = maxf(0.0, _spore_cd - delta)
	_eclipse_trauma_cd = maxf(0.0, _eclipse_trauma_cd - delta)
	_sfx_cd = maxf(0.0, _sfx_cd - delta)
	_sync_sprite_frame()
	queue_redraw()

	var active: bool = is_hazard_active()
	if not active:
		_was_active = false
		return

	if not _was_active or _sfx_cd <= 0.0:
		_try_play_active_audio()
	_was_active = true

	var idx: int = _overlapping_players.size() - 1
	while idx >= 0:
		var body: Node2D = _overlapping_players[idx]
		if not is_instance_valid(body):
			_overlapping_players.remove_at(idx)
			idx -= 1
			continue
		if body is PlayerFSM:
			var p: PlayerFSM = body as PlayerFSM
			if p.current_state != PlayerFSM.State.DEATH:
				_apply_hazard_effect(p, delta)
		idx -= 1


func set_valve_paused(paused: bool) -> void:
	_valve_paused = paused
	queue_redraw()


func is_valve_paused() -> bool:
	return _valve_paused


func set_push_reversed(reversed: bool) -> void:
	push_vector = -_base_push_vector if reversed else _base_push_vector
	queue_redraw()


func is_hazard_active() -> bool:
	if _valve_paused:
		return false
	var period: float = maxf(cycle_period, 0.1)
	var t: float = fposmod(_phase_time + phase_offset, period)
	var active_start: float = maxf(period - active_window, 0.0)
	return t >= active_start


func is_telegraphing() -> bool:
	if _valve_paused:
		return false
	var period: float = maxf(cycle_period, 0.1)
	var t: float = fposmod(_phase_time + phase_offset, period)
	var active_start: float = maxf(period - active_window, 0.0)
	var tele_start: float = maxf(active_start - telegraph_window, 0.0)
	return t >= tele_start and t < active_start


func force_phase_time(t: float) -> void:
	_phase_time = t
	_sync_sprite_frame()
	queue_redraw()


func _try_play_active_audio() -> void:
	var parent_node: Node = get_parent()
	if parent_node == null:
		return
	var p: Node2D = parent_node.get_node_or_null("Player") as Node2D
	if p == null or global_position.distance_to(p.global_position) > 780.0:
		return
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad == null or not ad.has_method(&"play_sfx_at"):
		return
	var sfx_key: StringName = &""
	var vol_db: float = -10.0
	match hazard_kind:
		HazardKind.UNDERTOW_CURRENT:
			sfx_key = &"mv_hazard_undertow"
			vol_db = -11.0
		HazardKind.SPORE_GEYSER:
			sfx_key = &"mv_hazard_spore"
			vol_db = -10.0
		HazardKind.BRITTLE_ICE:
			sfx_key = &"mv_hazard_frost"
			vol_db = -10.0
		HazardKind.ECLIPSE_BEAM:
			sfx_key = &"mv_hazard_eclipse"
			vol_db = -9.5
	if not sfx_key.is_empty():
		_sfx_cd = 1.4
		ad.call(&"play_sfx_at", sfx_key, global_position, vol_db, 0.06)


func _apply_hazard_effect(player: PlayerFSM, delta: float) -> void:
	match hazard_kind:
		HazardKind.UNDERTOW_CURRENT:
			player.velocity.x = move_toward(player.velocity.x, push_vector.x, absf(push_vector.x) * 4.5 * delta)
		HazardKind.SPORE_GEYSER:
			if _spore_cd <= 0.0:
				player.apply_poison_hit(2.2)
				player.apply_snare(0.9, 0.50)
				_spore_cd = SPORE_TICK_INTERVAL
		HazardKind.BRITTLE_ICE:
			player.set_sanity(player.sanity - light_drain_rate * delta)
			player.apply_snare(0.85, 0.55)
		HazardKind.ECLIPSE_BEAM:
			player.set_sanity(player.sanity - light_drain_rate * delta)
			if _eclipse_trauma_cd <= 0.0:
				var parent_node: Node = get_parent()
				if parent_node != null and parent_node.has_method(&"add_camera_trauma"):
					parent_node.call(&"add_camera_trauma", 0.12)
				_eclipse_trauma_cd = ECLIPSE_TRAUMA_INTERVAL


func _ensure_collider() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D:
			return
	var cs: CollisionShape2D = CollisionShape2D.new()
	cs.name = &"CollisionShape2D"
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = hazard_size
	cs.shape = rect
	add_child(cs)


func _build_visual() -> void:
	_sprite = Sprite2D.new()
	_sprite.name = &"HazardSprite"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var spec: Dictionary = SHEET_SPECS.get(hazard_kind, {})
	var tex_path: String = String(spec.get("path", ""))
	var spec_frames: int = int(spec.get("hframes", DEFAULT_HFRAMES))
	if not tex_path.is_empty() and ResourceLoader.exists(tex_path):
		var tex: Texture2D = load(tex_path) as Texture2D
		if tex != null:
			_sprite.texture = tex
			_hframes = maxi(spec_frames, 1)
			_sprite.hframes = _hframes
			var fw: float = maxf(float(tex.get_width()) / float(_hframes), 1.0)
			var fh: float = maxf(float(tex.get_height()), 1.0)
			if hazard_kind == HazardKind.UNDERTOW_CURRENT:
				_sprite.scale = Vector2(minf(hazard_size.x / fw, 2.0), minf(hazard_size.y / fh, 1.35))
				_sprite.flip_h = push_vector.x < 0.0
				_sprite.position = Vector2(0.0, 10.0)
			elif hazard_kind == HazardKind.SPORE_GEYSER:
				var sc_sp: float = minf(hazard_size.x / fw, (hazard_size.y * 1.25) / fh)
				_sprite.scale = Vector2(sc_sp, sc_sp)
				_sprite.position = Vector2(0.0, hazard_size.y * 0.5 - fh * sc_sp * 0.5)
			elif hazard_kind == HazardKind.BRITTLE_ICE:
				var sc_ix: float = clampf(hazard_size.x / fw, 0.8, 1.25)
				_sprite.scale = Vector2(sc_ix, 0.9)
				_sprite.position = Vector2(0.0, hazard_size.y * 0.5 - 22.0)
			elif hazard_kind == HazardKind.ECLIPSE_BEAM:
				var sc_e: float = minf(hazard_size.y / fh, 1.35)
				_sprite.scale = Vector2(sc_e, sc_e)
				_sprite.position = Vector2(0.0, hazard_size.y * 0.5 - fh * sc_e * 0.5)
			else:
				_sprite.scale = Vector2(hazard_size.x / fw, hazard_size.y / fh)
			_has_tex = true
	_sprite.visible = _has_tex
	add_child(_sprite)


func _sync_sprite_frame() -> void:
	if _sprite == null or not _has_tex:
		return
	var spec: Dictionary = SHEET_SPECS.get(hazard_kind, {})
	var active_start: int = int(spec.get("active_start", 2))
	var tele_frame: int = int(spec.get("tele_frame", 1))
	var frame_idx: int = 0
	if is_hazard_active():
		var active_count: int = maxi(_hframes - active_start, 1)
		frame_idx = mini(active_start + (int(floorf(_phase_time * ACTIVE_ANIM_FPS)) % active_count), _hframes - 1)
	elif is_telegraphing():
		frame_idx = clampi(tele_frame, 0, _hframes - 1)
	_sprite.frame = frame_idx


func _draw() -> void:
	var half_w: float = hazard_size.x * 0.5
	var half_h: float = hazard_size.y * 0.5
	var active: bool = is_hazard_active()
	var tele: bool = is_telegraphing()
	var pulse: float = 0.5 + 0.5 * sin(_phase_time * (22.0 if active else 12.0))

	match hazard_kind:
		HazardKind.UNDERTOW_CURRENT:
			if active or tele:
				var dir_sign: float = -1.0 if push_vector.x < 0.0 else 1.0
				var rows: int = 5 if active else 3
				for i: int in range(rows):
					var ry: float = roundf(lerpf(-half_h + 26.0, half_h - 14.0, float(i) / float(maxi(rows - 1, 1))))
					var speed: float = 210.0 if active else 90.0
					var travel: float = fposmod(_phase_time * speed + float(i) * 47.0, maxf(hazard_size.x - 16.0, 32.0))
					var sx: float = (half_w - travel) if dir_sign < 0.0 else (-half_w + travel)
					var len_px: float = (36.0 + float(i % 2) * 14.0) if active else 16.0
					var start_x: float = clampf(sx - (len_px if dir_sign < 0.0 else 0.0), -half_w + 6.0, half_w - 6.0)
					var end_x: float = clampf(sx + (0.0 if dir_sign < 0.0 else len_px), -half_w + 6.0, half_w - 6.0)
					if end_x > start_x:
						var sc: Color = COL_CYAN if (active and i % 2 == 0) else COL_AIR_SOFT
						sc.a = lerpf(0.45, 0.78, pulse) if active else 0.30
						draw_rect(Rect2(Vector2(roundf(start_x), ry), Vector2(roundf(end_x - start_x), 2.0)), sc)
						draw_rect(Rect2(Vector2(roundf(start_x + 4.0), ry - 1.0), Vector2(maxf(roundf((end_x - start_x) * 0.45), 2.0), 1.0)), Color(COL_BONE.r, COL_BONE.g, COL_BONE.b, sc.a * 0.5))
		HazardKind.SPORE_GEYSER:
			if active or tele:
				var count: int = 10 if active else 4
				for i: int in range(count):
					var px: float = roundf(lerpf(-half_w * 0.55, half_w * 0.55, float(i) / float(maxi(count - 1, 1))))
					var drift: float = roundf(sin(_phase_time * 3.0 + float(i) * 1.3) * 8.0)
					var rise: float = fposmod(_phase_time * (115.0 if active else 44.0) + float(i) * 31.0, maxf(hazard_size.y * 1.35, 28.0))
					var py: float = roundf(half_h - rise)
					var sz: float = 5.0 if (active and i % 2 == 0) else 3.0
					var pc: Color = COL_SPORE if (i % 3 != 0) else COL_AIR_SOFT
					pc.a = clampf((1.0 - rise / maxf(hazard_size.y * 1.35, 1.0)) * (0.82 if active else 0.42), 0.14, 0.82)
					draw_rect(Rect2(Vector2(px + drift, py), Vector2(sz, sz)), pc)
		HazardKind.BRITTLE_ICE:
			if active or tele:
				var rim_c: Color = Color(COL_CYAN.r, COL_CYAN.g, COL_CYAN.b, lerpf(0.32, 0.72, pulse) if active else 0.28)
				var pale_c: Color = Color(COL_BONE.r, COL_BONE.g, COL_BONE.b, lerpf(0.28, 0.56, pulse) if active else 0.20)
				draw_rect(Rect2(Vector2(-half_w + 8.0, half_h - 4.0), Vector2(hazard_size.x - 16.0, 2.0)), rim_c)
				var flakes: int = 12 if active else 5
				for i: int in range(flakes):
					var fx: float = roundf(lerpf(-half_w + 14.0, half_w - 14.0, float(i) / float(maxi(flakes - 1, 1))) + sin(_phase_time * 4.2 + float(i) * 1.7) * 6.0)
					var fy: float = roundf(-half_h + fposmod(_phase_time * (52.0 if active else 24.0) + float(i) * 29.0, maxf(hazard_size.y, 16.0)))
					draw_rect(Rect2(Vector2(fx, fy), Vector2(3.0 if i % 2 == 0 else 2.0, 3.0 if i % 2 == 0 else 2.0)), rim_c if i % 2 == 0 else pale_c)
		HazardKind.ECLIPSE_BEAM:
			var beam_top: float = -half_h - 240.0
			var beam_h: float = hazard_size.y + 240.0
			if active:
				var outer_w: float = maxf(roundf(hazard_size.x * 0.42), 28.0)
				var core_w: float = maxf(roundf(hazard_size.x * 0.16), 12.0)
				var outer_a: float = lerpf(0.14, 0.26, pulse)
				var mid_a: float = lerpf(0.28, 0.46, pulse)
				draw_rect(Rect2(Vector2(-outer_w * 0.5, beam_top), Vector2(outer_w, beam_h)), Color(COL_CRIMSON.r, COL_CRIMSON.g, COL_CRIMSON.b, outer_a))
				draw_rect(Rect2(Vector2(-core_w * 0.5, beam_top), Vector2(core_w, beam_h)), Color(COL_CRIMSON.r, COL_CRIMSON.g, COL_CRIMSON.b, mid_a))
				draw_rect(Rect2(Vector2(-2.0, beam_top), Vector2(4.0, beam_h)), Color(COL_BONE.r, COL_BONE.g, COL_BONE.b, lerpf(0.45, 0.82, pulse)))
			elif tele:
				var warn_a: float = lerpf(0.16, 0.46, pulse)
				var warn_c: Color = Color(COL_OXBLOOD.r, COL_OXBLOOD.g, COL_OXBLOOD.b, warn_a)
				draw_rect(Rect2(Vector2(-2.0, beam_top), Vector2(4.0, beam_h)), warn_c)
				draw_rect(Rect2(Vector2(-10.0, half_h - 2.0), Vector2(20.0, 2.0)), Color(COL_CRIMSON.r, COL_CRIMSON.g, COL_CRIMSON.b, warn_a))


func _on_body_entered(body: Node2D) -> void:
	if body is PlayerFSM and not _overlapping_players.has(body):
		_overlapping_players.append(body)


func _on_body_exited(body: Node2D) -> void:
	_overlapping_players.erase(body)
