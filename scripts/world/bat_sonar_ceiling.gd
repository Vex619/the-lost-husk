class_name BatSonarCeiling
extends StaticBody2D
## Acoustic false ceiling slab revealed and phased open by Bat Form sonar.
## Strict GDScript 2.0 static typing, zero coroutines.

const TEX_SLAB_PATH: String = "res://assets/art/ch01/metroidvania/bat_sonar_ceiling_sheet.png"
const HFRAMES: int = 3
const RING_DELAY: float = 0.15
const COL_SLAB: Color = Color("#2D3035")
const COL_RIM: Color = Color("#7D857B")
const COL_DARK: Color = Color("#121316")
const COL_LIGHT: Color = Color("#38F5FF")

signal sonar_revealed
signal echo_pinged(echo_length: float, is_hollow: bool)

@export var slab_width: float = 160.0
@export var slab_height: float = 44.0
@export var reveal_radius: float = 340.0
@export var persistent_flag: StringName = &""
@export var stay_open_permanently: bool = true
@export var echo_length_sec: float = 0.45
@export var is_hollow_pocket: bool = true

var _collider: CollisionShape2D = null
var _sprite: Sprite2D = null
var _has_tex: bool = false
var _phased_open: bool = false
var _ringing: bool = false
var _ring_timer: float = 0.0
var _wave_phase: float = 0.0
var _echo_display_timer: float = 0.0
var _been_pinged: bool = false


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	collision_layer = 1
	collision_mask = 0
	add_to_group(&"hidden_path")
	add_to_group(&"sound_object")
	add_to_group(&"mv_bat_ceiling")
	_ensure_collider()
	_build_visual()

	var gs: Node = get_node_or_null("/root/GameState")
	if not persistent_flag.is_empty() and gs != null and gs.has_method(&"has_flag") and bool(gs.call(&"has_flag", persistent_flag)):
		_apply_open(false)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _echo_display_timer > 0.0:
		_echo_display_timer = maxf(0.0, _echo_display_timer - delta)
		queue_redraw()
	if _phased_open:
		return

	var player_node: Node2D = _find_room_player()
	var bat_nearby: bool = false
	if player_node != null and player_node.has_method(&"get_active_form"):
		if StringName(player_node.call(&"get_active_form")) == &"bat":
			if player_node.global_position.distance_to(global_position) <= reveal_radius:
				bat_nearby = true

	if bat_nearby:
		if not _ringing:
			_ringing = true
			_ring_timer = 0.0
			_wave_phase = 0.0
			if _sprite != null and _has_tex:
				_sprite.frame = 1
			queue_redraw()
		_ring_timer += delta
		_wave_phase += delta * 18.0
		queue_redraw()
		if _ring_timer >= RING_DELAY:
			ping_sonar()
	elif _ringing:
		_ringing = false
		_ring_timer = 0.0
		if _sprite != null and _has_tex:
			_sprite.frame = 0
		queue_redraw()


func ping_sonar() -> bool:
	_been_pinged = true
	_echo_display_timer = maxf(echo_length_sec, 0.25)
	if is_hollow_pocket:
		if _phased_open:
			return false
		_apply_open(true)
		echo_pinged.emit(echo_length_sec, true)
		return true
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx_at"):
		ad.call(&"play_sfx_at", &"mv_sonar_echo", global_position, -9.0, 0.03, &"SFX", 1.38)
	echo_pinged.emit(echo_length_sec, false)
	queue_redraw()
	return true


func get_echo_length_sec() -> float:
	return echo_length_sec


func is_hollow_acoustic_pocket() -> bool:
	return is_hollow_pocket


func has_been_pinged() -> bool:
	return _been_pinged


func is_phased_open() -> bool:
	return _phased_open


func _apply_open(with_fx: bool) -> void:
	_phased_open = true
	_ringing = false
	_ring_timer = 0.0
	if _collider != null:
		_collider.disabled = true
	if _sprite != null and _has_tex:
		_sprite.frame = 2
	modulate.a = 0.28
	queue_redraw()

	if with_fx:
		if not persistent_flag.is_empty():
			var gs: Node = get_node_or_null("/root/GameState")
			if gs != null and gs.has_method(&"set_flag"):
				gs.call(&"set_flag", persistent_flag, true)
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null:
			if ad.has_method(&"play_sfx_at"):
				var pitch: float = 0.78 if echo_length_sec >= 1.0 else 1.05
				ad.call(&"play_sfx_at", &"mv_sonar_echo", global_position, -8.0, 0.04, &"SFX", pitch)
			elif ad.has_method(&"play_sfx"):
				ad.call(&"play_sfx", &"shrine_vigil_chime", -16.0, 0.04, &"SFX", 1.45)
		sonar_revealed.emit()


func _ensure_collider() -> void:
	var existing: Node = get_node_or_null("CollisionShape2D")
	if existing is CollisionShape2D:
		_collider = existing as CollisionShape2D
		return
	for child: Node in get_children():
		if child is CollisionShape2D:
			_collider = child as CollisionShape2D
			return
	_collider = CollisionShape2D.new()
	_collider.name = &"CollisionShape2D"
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(slab_width, slab_height)
	_collider.shape = rect
	add_child(_collider)


func _build_visual() -> void:
	_sprite = Sprite2D.new()
	_sprite.name = &"SlabSprite"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if ResourceLoader.exists(TEX_SLAB_PATH):
		var tex: Texture2D = load(TEX_SLAB_PATH) as Texture2D
		if tex != null:
			_sprite.texture = tex
			_sprite.hframes = HFRAMES
			_sprite.frame = 0
			var fw: float = maxf(float(tex.get_width()) / float(HFRAMES), 1.0)
			var fh: float = maxf(float(tex.get_height()), 1.0)
			_sprite.scale = Vector2(slab_width / fw, slab_height / fh)
			_has_tex = true
	_sprite.visible = _has_tex
	add_child(_sprite)


func _draw() -> void:
	var half_w: float = slab_width * 0.5
	var half_h: float = slab_height * 0.5
	if not _has_tex:
		var base_rect: Rect2 = Rect2(Vector2(-half_w, -half_h), Vector2(slab_width, slab_height))
		draw_rect(base_rect, COL_SLAB)
		draw_rect(Rect2(Vector2(-half_w, -half_h), Vector2(slab_width, 3.0)), COL_RIM)
		draw_rect(Rect2(Vector2(-half_w, half_h - 4.0), Vector2(slab_width, 4.0)), COL_DARK)
		var sx: float = -half_w + 18.0
		while sx < half_w - 14.0:
			draw_rect(Rect2(Vector2(roundf(sx), -half_h + 10.0), Vector2(6.0, slab_height - 20.0)), COL_DARK)
			sx += 24.0
	if _ringing:
		var pulse_a: float = 0.55 + 0.35 * sin(_wave_phase)
		var c: Color = Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, pulse_a)
		draw_rect(Rect2(Vector2(-half_w, half_h - 3.0), Vector2(slab_width, 3.0)), c)
		draw_arc(Vector2.ZERO, minf(slab_width, slab_height) * 0.45 + sin(_wave_phase) * 8.0, 0.0, TAU, 16, c, 2.0)
	elif _phased_open:
		var ghost: Color = Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, 0.35)
		draw_rect(Rect2(Vector2(-half_w, -half_h), Vector2(slab_width, 2.0)), ghost)
		draw_rect(Rect2(Vector2(-half_w, half_h - 2.0), Vector2(slab_width, 2.0)), ghost)
	if _echo_display_timer > 0.0:
		var frac: float = clampf(_echo_display_timer / maxf(echo_length_sec, 0.25), 0.0, 1.0)
		var ec := Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, 0.75 * frac)
		var rad_scale: float = 1.65 if is_hollow_pocket else 0.75
		draw_arc(Vector2.ZERO, (20.0 + (1.0 - frac) * 64.0) * rad_scale, 0.0, TAU, 20, ec, 2.0)


func _find_room_player() -> Node2D:
	var parent_node: Node = get_parent()
	if parent_node == null:
		return null
	var p: Node = parent_node.get_node_or_null("Player")
	if p is Node2D:
		return p as Node2D
	var p_val: Variant = parent_node.get(&"player")
	if p_val is Node2D:
		return p_val as Node2D
	return null
