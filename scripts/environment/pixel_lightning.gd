class_name PixelLightning
extends Node2D
## Pure-math, zero-asset, pixel-grid-locked procedural 2D lightning engine.
## Uses iterative midpoint-displacement, deterministic Lichtenberg forks, and
## integer Bresenham stepped-rect rasterization (ZERO draw_line, ZERO await).

const SILENCE_ROOMS: Array[StringName] = [&"R8", &"P9", &"P24", &"P27"]
const MAX_BRANCHES: int = 6
const MAX_ACTIVE_AMBIENT_BOLTS: int = 3
const MAX_BRESENHAM_STEPS: int = 1024
const JITTER_FPS: float = 12.0
const JITTER_INTERVAL: float = 1.0 / JITTER_FPS
const MAX_JITTER_REFRESHES: int = 3
const REDUCED_FLASH_ALPHA_CAP: float = 0.55
const REDUCED_FLASH_COOLDOWN_MULT: float = 1.6

static var _bolt_serial: int = 1


class _ActiveBolt extends RefCounted:
	var from_pos: Vector2 = Vector2.ZERO
	var to_pos: Vector2 = Vector2.ZERO
	var branches: Array[PackedVector2Array] = []
	var glow_col: Color = Color.WHITE
	var core_col: Color = Color.WHITE
	var elapsed: float = 0.0
	var duration: float = 0.34
	var pixel_step: float = 3.0
	var depth: int = 4
	var jitter_ratio: float = 0.24
	var fork_chance: float = 0.32
	var jitter_accum: float = 0.0
	var jitter_count: int = 0
	var restrike_time: float = -1.0
	var restrike_done: bool = false
	var alpha_mult: float = 1.0
	var flash_pos: Vector2 = Vector2.ZERO
	var flash_intensity: float = 0.72
	var flash_radius: float = 380.0
	var flash_col: Color = Color.WHITE
	var flash_decay: float = 7.5


class _OneShotBolt extends Node2D:
	var _from_pos: Vector2 = Vector2.ZERO
	var _to_pos: Vector2 = Vector2.ZERO
	var _glow_col: Color = Color.WHITE
	var _core_col: Color = Color.WHITE
	var _duration: float = 0.28
	var _elapsed: float = 0.0
	var _pixel_step: float = 3.0
	var _depth: int = 4
	var _jitter_accum: float = 0.0
	var _jitter_count: int = 0
	var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var _branches: Array[PackedVector2Array] = []
	var _game_state: Node = null

	func setup(
		from_pos: Vector2,
		to_pos: Vector2,
		glow_col: Color,
		core_col: Color,
		duration: float,
		pixel_step: float,
		z_ord: int,
		seed_val: int
	) -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		z_as_relative = false
		z_index = z_ord
		_from_pos = from_pos
		_to_pos = to_pos
		_glow_col = glow_col
		_core_col = core_col
		_duration = maxf(duration, 0.04)
		_pixel_step = maxf(pixel_step, 1.0)
		var span: float = from_pos.distance_to(to_pos)
		_depth = 3 if span < 220.0 else 4
		_rng.seed = seed_val
		_branches = PixelLightning.build_fractal_bolt(
			_from_pos, _to_pos, _rng, _depth, 0.24, 0.32, _pixel_step
		)
		queue_redraw()

	func _ready() -> void:
		_game_state = get_node_or_null("/root/GameState")

	func _process(delta: float) -> void:
		var dt: float = maxf(delta, 0.0)
		_elapsed += dt
		if _elapsed >= _duration:
			queue_free()
			return
		if _jitter_count < MAX_JITTER_REFRESHES:
			_jitter_accum += dt
			if _jitter_accum >= JITTER_INTERVAL:
				_jitter_accum -= JITTER_INTERVAL
				_jitter_count += 1
				_branches = PixelLightning.build_fractal_bolt(
					_from_pos, _to_pos, _rng, _depth, 0.24, 0.32, _pixel_step
				)
		queue_redraw()

	func _draw() -> void:
		var t: float = clampf(_elapsed / _duration, 0.0, 1.0)
		var alpha: float = exp(-5.2 * t)
		if _is_reduce_flashing():
			alpha = minf(alpha, REDUCED_FLASH_ALPHA_CAP)
		PixelLightning.draw_pixel_bolt(self, _branches, _core_col, _glow_col, alpha, _pixel_step)

	func _is_reduce_flashing() -> bool:
		if _game_state == null and is_inside_tree():
			_game_state = get_node_or_null("/root/GameState")
		if _game_state == null:
			return false
		return bool(_game_state.get(&"reduce_flashing"))


var _theme: StringName = &""
var _room_size: Vector2 = Vector2(1440.0, 800.0)
var _room_id: StringName = &""
var _atmo: Node = null
var _game_state: Node = null
var _audio_director: Node = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _enabled: bool = false
var _interval_min: float = 8.0
var _interval_max: float = 15.0
var _cooldown: float = 6.0
var _glow_col: Color = Color("#2C9B84")
var _core_col: Color = Color("#D8E4DE")
var _flash_intensity: float = 0.72
var _flash_radius: float = 380.0
var _flash_col: Color = Color("#4AD8CC")
var _flash_decay: float = 8.5
var _sfx_key: StringName = &""
var _sfx_db: float = -18.5
var _sfx_pitch: float = 1.0
var _active_bolts: Array[_ActiveBolt] = []


static func build_fractal_bolt(
	from_pos: Vector2,
	to_pos: Vector2,
	rng: RandomNumberGenerator,
	depth: int = 4,
	jitter_ratio: float = 0.24,
	fork_chance: float = 0.32,
	pixel_step: float = 3.0
) -> Array[PackedVector2Array]:
	var local_rng: RandomNumberGenerator = rng
	if local_rng == null:
		local_rng = RandomNumberGenerator.new()
		local_rng.seed = 9001

	var step: float = maxf(pixel_step, 1.0)
	var delta: Vector2 = to_pos - from_pos
	var span: float = delta.length()
	if span < 0.001:
		return [PackedVector2Array([from_pos, to_pos])]

	var clamped_depth: int = clampi(depth, 2, 5)
	var dir: Vector2 = delta / span
	var perp: Vector2 = Vector2(-dir.y, dir.x)
	var base_amp: float = span * clampf(jitter_ratio, 0.0, 0.65)

	var trunk: PackedVector2Array = PackedVector2Array([from_pos, to_pos])
	for level: int in range(clamped_depth):
		var level_amp: float = base_amp * pow(0.55, float(level))
		var prev_count: int = trunk.size()
		var next_pts: PackedVector2Array = PackedVector2Array()
		next_pts.resize(prev_count * 2 - 1)
		for i: int in range(prev_count - 1):
			var a: Vector2 = trunk[i]
			var b: Vector2 = trunk[i + 1]
			var mid: Vector2 = (a + b) * 0.5 + perp * (local_rng.randf_range(-1.0, 1.0) * level_amp)
			next_pts[i * 2] = a
			next_pts[i * 2 + 1] = mid
		next_pts[next_pts.size() - 1] = trunk[prev_count - 1]
		trunk = next_pts

	# Anchor exact endpoints; snap all interior vertices to pixel_step grid.
	var trunk_len: int = trunk.size()
	for idx: int in range(1, trunk_len - 1):
		trunk[idx] = _snap_vec(trunk[idx], step)

	var branches: Array[PackedVector2Array] = [trunk]
	var clamped_fork: float = clampf(fork_chance, 0.0, 1.0)
	if clamped_fork <= 0.001 or trunk_len < 3:
		return branches

	var seg_count: int = trunk_len - 1
	var stride: int = maxi(1, seg_count / 8)
	var idx: int = stride
	while idx < seg_count and branches.size() < MAX_BRANCHES:
		var progress: float = float(idx) / float(seg_count)
		if progress >= 0.12 and progress <= 0.84 and local_rng.randf() < clamped_fork:
			var origin: Vector2 = trunk[idx]
			var rem_span: float = maxf(span * (1.0 - progress), step * 4.0)
			var fork_len: float = rem_span * local_rng.randf_range(0.28, 0.52)
			var side: float = -1.0 if (local_rng.randi() & 1) == 0 else 1.0
			var angle_rad: float = deg_to_rad(local_rng.randf_range(25.0, 55.0)) * side
			var fork_dir: Vector2 = dir.rotated(angle_rad)
			var fork_end: Vector2 = _snap_vec(origin + fork_dir * fork_len, step)
			var sub_depth: int = local_rng.randi_range(1, 2)
			var fork_pts: PackedVector2Array = _build_sub_branch(
				origin, fork_end, fork_dir, fork_len, jitter_ratio, sub_depth, step, local_rng
			)
			branches.append(fork_pts)

			# Occasional secondary Lichtenberg twig if under branch budget.
			if branches.size() < MAX_BRANCHES and fork_pts.size() >= 3 and local_rng.randf() < clamped_fork * 0.4:
				var twig_origin: Vector2 = fork_pts[fork_pts.size() / 2]
				var twig_len: float = maxf(fork_len * local_rng.randf_range(0.32, 0.50), step * 3.0)
				var twig_side: float = -side
				var twig_dir: Vector2 = fork_dir.rotated(deg_to_rad(local_rng.randf_range(25.0, 48.0)) * twig_side)
				var twig_end: Vector2 = _snap_vec(twig_origin + twig_dir * twig_len, step)
				branches.append(_build_sub_branch(
					twig_origin, twig_end, twig_dir, twig_len, jitter_ratio, 1, step, local_rng
				))
		idx += stride

	return branches


static func draw_pixel_bolt(
	canvas: CanvasItem,
	branches: Array[PackedVector2Array],
	core_col: Color,
	glow_col: Color,
	alpha: float,
	pixel_step: float = 3.0
) -> void:
	if canvas == null or branches.is_empty():
		return
	var clamped_alpha: float = clampf(alpha, 0.0, 1.0)
	if clamped_alpha <= 0.005:
		return

	var step: float = maxf(pixel_step, 1.0)
	var aura_col := Color(glow_col.r, glow_col.g, glow_col.b, clampf(glow_col.a * clamped_alpha * 0.22, 0.0, 1.0))
	var mantle_col := Color(glow_col.r, glow_col.g, glow_col.b, clampf(glow_col.a * clamped_alpha * 0.62, 0.0, 1.0))
	var razor_col := Color(core_col.r, core_col.g, core_col.b, clampf(core_col.a * clamped_alpha * 0.96, 0.0, 1.0))

	# Pass (a): Outer Bayer-dithered aura (3 * pixel_step wide, checker-skipped every 2nd cell)
	var cell_counter: int = 0
	for b_idx: int in range(branches.size()):
		var pts: PackedVector2Array = branches[b_idx]
		var n: int = pts.size()
		for s: int in range(n - 1):
			var p0: Vector2 = pts[s]
			var p1: Vector2 = pts[s + 1]
			cell_counter = _draw_bresenham_aura(
				canvas,
				int(roundf(p0.x / step)),
				int(roundf(p0.y / step)),
				int(roundf(p1.x / step)),
				int(roundf(p1.y / step)),
				step,
				aura_col,
				cell_counter
			)

	# Pass (b): Plasma mantle (2 * pixel_step on main trunk, 1 * pixel_step on forks)
	for b_idx: int in range(branches.size()):
		var pts: PackedVector2Array = branches[b_idx]
		var n: int = pts.size()
		var thickness_cells: int = 2 if b_idx == 0 else 1
		for s: int in range(n - 1):
			var p0: Vector2 = pts[s]
			var p1: Vector2 = pts[s + 1]
			_draw_bresenham_runs(
				canvas,
				int(roundf(p0.x / step)),
				int(roundf(p0.y / step)),
				int(roundf(p1.x / step)),
				int(roundf(p1.y / step)),
				step,
				thickness_cells,
				mantle_col
			)

	# Pass (c): Hot razor core (1 * pixel_step on main trunk)
	var main_pts: PackedVector2Array = branches[0]
	var main_n: int = main_pts.size()
	for s: int in range(main_n - 1):
		var p0: Vector2 = main_pts[s]
		var p1: Vector2 = main_pts[s + 1]
		_draw_bresenham_runs(
			canvas,
			int(roundf(p0.x / step)),
			int(roundf(p0.y / step)),
			int(roundf(p1.x / step)),
			int(roundf(p1.y / step)),
			step,
			1,
			razor_col
		)


static func spawn_arc(
	parent: Node,
	from_pos: Vector2,
	to_pos: Vector2,
	glow_col: Color,
	core_col: Color,
	duration: float = 0.28,
	pixel_step: float = 3.0,
	z_ord: int = 7
) -> Node2D:
	if parent == null:
		return null
	_bolt_serial += 1
	var seed_val: int = _bolt_serial * 7919 + int(roundf(from_pos.x * 13.0 + to_pos.y * 31.0))
	var bolt := _OneShotBolt.new()
	bolt.name = StringName("LightningArc_%d" % _bolt_serial)
	parent.add_child(bolt)
	bolt.setup(from_pos, to_pos, glow_col, core_col, duration, pixel_step, z_ord, seed_val)
	return bolt


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_game_state = get_node_or_null("/root/GameState")
	_audio_director = get_node_or_null("/root/AudioDirector")
	set_process(_enabled)
	if _enabled and _is_reduce_flashing():
		_cooldown *= REDUCED_FLASH_COOLDOWN_MULT


func setup_biome(theme: StringName, p_room_size: Vector2, p_room_id: StringName, p_atmo: Node) -> void:
	_theme = theme
	_room_size = Vector2(maxf(p_room_size.x, 320.0), maxf(p_room_size.y, 240.0))
	_room_id = p_room_id
	_atmo = p_atmo
	_active_bolts.clear()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_as_relative = false

	var seed_base: int = hash(String(p_room_id) + "|" + String(theme))
	_rng.seed = seed_base if seed_base != 0 else 44113

	_enabled = false
	_sfx_key = &""
	if p_room_id == &"R8":
		z_index = -2
		set_process(false)
		queue_redraw()
		return

	match theme:
		&"blood_moon_sky":
			_enabled = true
			z_index = -8
			_glow_col = Color("#C93636")
			_core_col = Color("#E8D8D2")
			_interval_min = 5.5
			_interval_max = 11.0
			_flash_intensity = 0.95
			_flash_radius = 640.0
			_flash_col = Color("#D85A5E")
			_flash_decay = 5.5
			_sfx_key = &"bulkhead_slam"
			_sfx_db = -16.5
			_sfx_pitch = 0.42
		&"oxblood_lab":
			_enabled = true
			z_index = -2
			_glow_col = Color("#38F5FF")
			_core_col = Color("#D8E4DE")
			_interval_min = 6.5
			_interval_max = 13.5
			_flash_intensity = 0.72
			_flash_radius = 380.0
			_flash_col = Color("#4AD8CC")
			_flash_decay = 8.5
			_sfx_key = &"gear_tendon_snap"
			_sfx_db = -18.5
			_sfx_pitch = 1.85
		&"oxblood_prison":
			_enabled = true
			z_index = -2
			_glow_col = Color("#2C9B84")
			_core_col = Color("#D8E4DE")
			_interval_min = 6.5
			_interval_max = 13.5
			_flash_intensity = 0.72
			_flash_radius = 380.0
			_flash_col = Color("#4AD8CC")
			_flash_decay = 8.5
			_sfx_key = &"gear_tendon_snap"
			_sfx_db = -18.5
			_sfx_pitch = 1.85
		&"ice_glacier":
			_enabled = true
			z_index = -2
			_glow_col = Color("#6CC8E8")
			_core_col = Color("#E4F4FA")
			_interval_min = 8.0
			_interval_max = 15.0
			_flash_intensity = 0.68
			_flash_radius = 400.0
			_flash_col = Color("#8CE0F8")
			_flash_decay = 7.5
			_sfx_key = &"ice_crunch_step"
			_sfx_db = -19.0
			_sfx_pitch = 1.65
		&"oxblood_cistern":
			_enabled = true
			z_index = -2
			_glow_col = Color("#2C9B84")
			_core_col = Color("#B8D4CC")
			_interval_min = 11.0
			_interval_max = 19.0
			_flash_intensity = 0.55
			_flash_radius = 320.0
			_flash_col = Color("#4AD8CC")
			_flash_decay = 8.5
			_sfx_key = &"gear_tendon_snap"
			_sfx_db = -21.0
			_sfx_pitch = 1.95
		_:
			_enabled = false
			z_index = -2

	if _enabled:
		_cooldown = _rng.randf_range(_interval_min * 0.55, _interval_max * 0.85)
		if _is_reduce_flashing():
			_cooldown *= REDUCED_FLASH_COOLDOWN_MULT
	set_process(_enabled)
	queue_redraw()


func trigger_strike_now() -> bool:
	if not _enabled:
		return false
	if _active_bolts.size() >= MAX_ACTIVE_AMBIENT_BOLTS:
		_active_bolts.remove_at(0)

	var bolt: _ActiveBolt = _create_biome_bolt()
	_active_bolts.append(bolt)
	_emit_fog_flash(bolt.flash_pos, bolt.flash_intensity, bolt.flash_radius, bolt.flash_col, bolt.flash_decay)
	_play_biome_sfx()
	_reset_cooldown()
	queue_redraw()
	return true


func get_active_bolt_count() -> int:
	return _active_bolts.size()


func _process(delta: float) -> void:
	if not _enabled:
		return
	var dt: float = maxf(delta, 0.0)
	_cooldown -= dt
	if _cooldown <= 0.0:
		trigger_strike_now()

	if _active_bolts.is_empty():
		return

	var reduce_flash: bool = _is_reduce_flashing()
	var idx: int = _active_bolts.size() - 1
	while idx >= 0:
		var b: _ActiveBolt = _active_bolts[idx]
		b.elapsed += dt
		if b.elapsed >= b.duration:
			_active_bolts.remove_at(idx)
			idx -= 1
			continue

		if not reduce_flash and b.restrike_time > 0.0 and not b.restrike_done and b.elapsed >= b.restrike_time:
			b.restrike_done = true
			b.branches = build_fractal_bolt(
				b.from_pos, b.to_pos, _rng, b.depth, b.jitter_ratio, b.fork_chance, b.pixel_step
			)
			_emit_fog_flash(
				b.flash_pos,
				b.flash_intensity * 0.65,
				b.flash_radius * 0.9,
				b.flash_col,
				b.flash_decay * 1.15
			)
		elif b.jitter_count < MAX_JITTER_REFRESHES:
			b.jitter_accum += dt
			if b.jitter_accum >= JITTER_INTERVAL:
				b.jitter_accum -= JITTER_INTERVAL
				b.jitter_count += 1
				b.branches = build_fractal_bolt(
					b.from_pos, b.to_pos, _rng, b.depth, b.jitter_ratio, b.fork_chance, b.pixel_step
				)
		idx -= 1

	queue_redraw()


func _draw() -> void:
	if _active_bolts.is_empty():
		return
	var reduce_flash: bool = _is_reduce_flashing()
	for b: _ActiveBolt in _active_bolts:
		var alpha: float = _evaluate_bolt_alpha(b, reduce_flash)
		draw_pixel_bolt(self, b.branches, b.core_col, b.glow_col, alpha, b.pixel_step)


func _evaluate_bolt_alpha(b: _ActiveBolt, reduce_flash: bool) -> float:
	var alpha: float = 0.0
	if not reduce_flash and b.restrike_time > 0.0 and b.restrike_time < b.duration:
		if b.elapsed < b.restrike_time:
			var t1: float = clampf(b.elapsed / b.restrike_time, 0.0, 1.0)
			alpha = exp(-3.6 * t1) * b.alpha_mult
		else:
			var tail_dur: float = maxf(b.duration - b.restrike_time, 0.04)
			var t2: float = clampf((b.elapsed - b.restrike_time) / tail_dur, 0.0, 1.0)
			alpha = 0.84 * exp(-5.2 * t2) * b.alpha_mult
	else:
		var t: float = clampf(b.elapsed / maxf(b.duration, 0.04), 0.0, 1.0)
		alpha = exp(-4.8 * t) * b.alpha_mult

	if reduce_flash:
		alpha = minf(alpha, REDUCED_FLASH_ALPHA_CAP)
	return clampf(alpha, 0.0, 1.0)


func _create_biome_bolt() -> _ActiveBolt:
	var b := _ActiveBolt.new()
	b.glow_col = _glow_col
	b.core_col = _core_col
	b.flash_intensity = _flash_intensity
	b.flash_radius = _flash_radius
	b.flash_col = _flash_col
	b.flash_decay = _flash_decay
	b.pixel_step = 3.0

	var margin_x: float = minf(120.0, _room_size.x * 0.15)
	var min_x: float = margin_x
	var max_x: float = maxf(min_x + 40.0, _room_size.x - margin_x)
	var focus_x: float = _get_viewport_focus_x()
	var span_lo: float = clampf(focus_x - 380.0, min_x, maxf(min_x, max_x - 160.0))
	var span_hi: float = clampf(focus_x + 380.0, minf(max_x, min_x + 160.0), max_x)
	if span_hi < span_lo:
		span_lo = min_x
		span_hi = max_x

	var reduce_flash: bool = _is_reduce_flashing()

	match _theme:
		&"blood_moon_sky":
			var start_x: float = _rng.randf_range(span_lo, span_hi)
			var start_y: float = _rng.randf_range(40.0, 120.0)
			var end_x: float = clampf(start_x + _rng.randf_range(-170.0, 170.0), min_x, max_x)
			var end_y: float = clampf(_rng.randf_range(380.0, 540.0), start_y + 120.0, maxf(start_y + 140.0, _room_size.y - 120.0))
			b.from_pos = Vector2(start_x, start_y)
			b.to_pos = Vector2(end_x, end_y)
			b.depth = 4
			b.jitter_ratio = 0.24
			b.fork_chance = 0.40
			b.duration = _rng.randf_range(0.36, 0.46)
			b.alpha_mult = 0.96
			b.flash_pos = (b.from_pos + b.to_pos) * 0.5
			if not reduce_flash and _rng.randf() < 0.55:
				b.restrike_time = _rng.randf_range(0.10, 0.14)
		&"ice_glacier":
			var span_len: float = _rng.randf_range(130.0, 260.0)
			var max_y: float = minf(260.0, maxf(140.0, _room_size.y - 140.0))
			var start_x: float = _rng.randf_range(span_lo, span_hi)
			var dir_sign: float = -1.0 if (_rng.randi() & 1) == 0 else 1.0
			var end_x: float = start_x + span_len * dir_sign
			if end_x < min_x or end_x > max_x:
				end_x = clampf(start_x - span_len * dir_sign, min_x, max_x)
			var start_y: float = _rng.randf_range(110.0, max_y)
			var end_y: float = clampf(start_y + _rng.randf_range(-44.0, 44.0), 110.0, max_y)
			b.from_pos = Vector2(start_x, start_y)
			b.to_pos = Vector2(end_x, end_y)
			b.depth = 3
			b.jitter_ratio = 0.21
			b.fork_chance = 0.34
			b.duration = _rng.randf_range(0.26, 0.34)
			b.alpha_mult = 0.90
			b.flash_pos = (b.from_pos + b.to_pos) * 0.5
			if not reduce_flash and _rng.randf() < 0.28:
				b.restrike_time = _rng.randf_range(0.09, 0.12)
		&"oxblood_cistern":
			var span_len: float = _rng.randf_range(100.0, 200.0)
			var max_y: float = minf(210.0, maxf(130.0, _room_size.y - 140.0))
			var start_x: float = _rng.randf_range(span_lo, span_hi)
			var dir_sign: float = -1.0 if (_rng.randi() & 1) == 0 else 1.0
			var end_x: float = start_x + span_len * dir_sign
			if end_x < min_x or end_x > max_x:
				end_x = clampf(start_x - span_len * dir_sign, min_x, max_x)
			var start_y: float = _rng.randf_range(95.0, max_y)
			var end_y: float = clampf(start_y + _rng.randf_range(-34.0, 34.0), 95.0, max_y)
			b.from_pos = Vector2(start_x, start_y)
			b.to_pos = Vector2(end_x, end_y)
			b.depth = 3
			b.jitter_ratio = 0.22
			b.fork_chance = 0.24
			b.duration = _rng.randf_range(0.20, 0.28)
			b.alpha_mult = 0.78
			b.flash_pos = (b.from_pos + b.to_pos) * 0.5
		_:
			# oxblood_lab & oxblood_prison ceiling ballast / containment-rail arcs
			var span_len: float = _rng.randf_range(140.0, 280.0)
			var max_y: float = minf(210.0, maxf(130.0, _room_size.y - 140.0))
			var start_x: float = _rng.randf_range(span_lo, span_hi)
			var dir_sign: float = -1.0 if (_rng.randi() & 1) == 0 else 1.0
			var end_x: float = start_x + span_len * dir_sign
			if end_x < min_x or end_x > max_x:
				end_x = clampf(start_x - span_len * dir_sign, min_x, max_x)
			var start_y: float = _rng.randf_range(95.0, max_y)
			var end_y: float = clampf(start_y + _rng.randf_range(-40.0, 40.0), 95.0, max_y)
			b.from_pos = Vector2(start_x, start_y)
			b.to_pos = Vector2(end_x, end_y)
			b.depth = 3
			b.jitter_ratio = 0.23
			b.fork_chance = 0.30
			b.duration = _rng.randf_range(0.24, 0.34)
			b.alpha_mult = 0.92
			b.flash_pos = (b.from_pos + b.to_pos) * 0.5
			if not reduce_flash and _rng.randf() < 0.32:
				b.restrike_time = _rng.randf_range(0.09, 0.12)

	b.branches = build_fractal_bolt(
		b.from_pos, b.to_pos, _rng, b.depth, b.jitter_ratio, b.fork_chance, b.pixel_step
	)
	return b


func _reset_cooldown() -> void:
	var wait_sec: float = _rng.randf_range(_interval_min, _interval_max)
	if _is_reduce_flashing():
		wait_sec *= REDUCED_FLASH_COOLDOWN_MULT
	_cooldown = wait_sec


func _emit_fog_flash(pos: Vector2, intensity: float, radius_px: float, col: Color, decay_rate: float) -> void:
	if _atmo != null and is_instance_valid(_atmo) and _atmo.has_method(&"inject_flash_light"):
		_atmo.call(&"inject_flash_light", pos, intensity, radius_px, col, decay_rate)


func _play_biome_sfx() -> void:
	if _sfx_key.is_empty() or SILENCE_ROOMS.has(_room_id):
		return
	var ad: Node = _get_audio_director()
	if ad != null and ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", _sfx_key, _sfx_db, 0.08, &"SFX", _sfx_pitch)


func _get_viewport_focus_x() -> float:
	if is_inside_tree():
		var vp: Viewport = get_viewport()
		if vp != null:
			var cam: Camera2D = vp.get_camera_2d()
			if cam != null and is_instance_valid(cam):
				return cam.get_screen_center_position().x
	if _atmo != null and is_instance_valid(_atmo):
		var room_parent: Node = _atmo.get_parent()
		if room_parent != null:
			var player_node: Node2D = room_parent.get_node_or_null("Player") as Node2D
			if player_node != null and is_instance_valid(player_node):
				return player_node.global_position.x
	return _room_size.x * 0.5


func _is_reduce_flashing() -> bool:
	if _game_state == null and is_inside_tree():
		_game_state = get_node_or_null("/root/GameState")
	if _game_state == null:
		return false
	return bool(_game_state.get(&"reduce_flashing"))


func _get_audio_director() -> Node:
	if _audio_director == null and is_inside_tree():
		_audio_director = get_node_or_null("/root/AudioDirector")
	return _audio_director


static func _snap_vec(v: Vector2, step: float) -> Vector2:
	return Vector2(roundf(v.x / step) * step, roundf(v.y / step) * step)


static func _build_sub_branch(
	origin: Vector2,
	end_pos: Vector2,
	dir: Vector2,
	length: float,
	jitter_ratio: float,
	sub_depth: int,
	step: float,
	rng: RandomNumberGenerator
) -> PackedVector2Array:
	var perp: Vector2 = Vector2(-dir.y, dir.x)
	var base_amp: float = length * clampf(jitter_ratio, 0.08, 0.45) * 0.72
	var pts: PackedVector2Array = PackedVector2Array([origin, end_pos])
	for lvl: int in range(clampi(sub_depth, 1, 2)):
		var level_amp: float = base_amp * pow(0.55, float(lvl))
		var prev_n: int = pts.size()
		var next_pts: PackedVector2Array = PackedVector2Array()
		next_pts.resize(prev_n * 2 - 1)
		for i: int in range(prev_n - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			next_pts[i * 2] = a
			next_pts[i * 2 + 1] = (a + b) * 0.5 + perp * (rng.randf_range(-1.0, 1.0) * level_amp)
		next_pts[next_pts.size() - 1] = pts[prev_n - 1]
		pts = next_pts
	for i: int in range(1, pts.size() - 1):
		pts[i] = _snap_vec(pts[i], step)
	return pts


static func _draw_bresenham_aura(
	canvas: CanvasItem,
	x0: int,
	y0: int,
	x1: int,
	y1: int,
	step: float,
	col: Color,
	cell_counter: int
) -> int:
	var dx: int = absi(x1 - x0)
	var dy: int = absi(y1 - y0)
	var sx: int = 1 if x0 < x1 else -1
	var sy: int = 1 if y0 < y1 else -1
	var err: int = dx - dy
	var cx: int = x0
	var cy: int = y0
	var horizontal_major: bool = dx >= dy
	var band: float = step * 3.0
	var steps: int = 0

	while steps < MAX_BRESENHAM_STEPS:
		if (cell_counter & 1) == 0:
			if horizontal_major:
				canvas.draw_rect(Rect2(float(cx) * step, float(cy - 1) * step, step, band), col)
			else:
				canvas.draw_rect(Rect2(float(cx - 1) * step, float(cy) * step, band, step), col)
		cell_counter += 1
		if cx == x1 and cy == y1:
			break
		var e2: int = err * 2
		if e2 > -dy:
			err -= dy
			cx += sx
		if e2 < dx:
			err += dx
			cy += sy
		steps += 1
	return cell_counter


static func _draw_bresenham_runs(
	canvas: CanvasItem,
	x0: int,
	y0: int,
	x1: int,
	y1: int,
	step: float,
	thickness_cells: int,
	col: Color
) -> void:
	var dx: int = absi(x1 - x0)
	var dy: int = absi(y1 - y0)
	var sx: int = 1 if x0 < x1 else -1
	var sy: int = 1 if y0 < y1 else -1
	var err: int = dx - dy
	var cx: int = x0
	var cy: int = y0
	var thick_px: float = step * float(thickness_cells)
	var pad: float = floorf(step * 0.5) if thickness_cells == 2 else 0.0
	var steps: int = 0

	if dx >= dy:
		var run_y: int = cy
		var run_min_x: int = cx
		var run_max_x: int = cx
		while steps < MAX_BRESENHAM_STEPS:
			if cx == x1 and cy == y1:
				break
			var e2: int = err * 2
			if e2 > -dy:
				err -= dy
				cx += sx
			if e2 < dx:
				err += dx
				cy += sy
			if cy == run_y:
				run_min_x = mini(run_min_x, cx)
				run_max_x = maxi(run_max_x, cx)
			else:
				canvas.draw_rect(
					Rect2(
						float(run_min_x) * step,
						float(run_y) * step - pad,
						float(run_max_x - run_min_x + 1) * step,
						thick_px
					),
					col
				)
				run_y = cy
				run_min_x = cx
				run_max_x = cx
			steps += 1
		canvas.draw_rect(
			Rect2(
				float(run_min_x) * step,
				float(run_y) * step - pad,
				float(run_max_x - run_min_x + 1) * step,
				thick_px
			),
			col
		)
	else:
		var run_x: int = cx
		var run_min_y: int = cy
		var run_max_y: int = cy
		while steps < MAX_BRESENHAM_STEPS:
			if cx == x1 and cy == y1:
				break
			var e2: int = err * 2
			if e2 > -dy:
				err -= dy
				cx += sx
			if e2 < dx:
				err += dx
				cy += sy
			if cx == run_x:
				run_min_y = mini(run_min_y, cy)
				run_max_y = maxi(run_max_y, cy)
			else:
				canvas.draw_rect(
					Rect2(
						float(run_x) * step - pad,
						float(run_min_y) * step,
						thick_px,
						float(run_max_y - run_min_y + 1) * step
					),
					col
				)
				run_x = cx
				run_min_y = cy
				run_max_y = cy
			steps += 1
		canvas.draw_rect(
			Rect2(
				float(run_x) * step - pad,
				float(run_min_y) * step,
				thick_px,
				float(run_max_y - run_min_y + 1) * step
			),
			col
		)
