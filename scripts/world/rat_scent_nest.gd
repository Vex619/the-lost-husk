class_name RatScentNest
extends Area2D
## Vermin scent nest whose spoor curve leads Rat Form to hidden caches.
## Strict GDScript 2.0 static typing, zero coroutines.

const TEX_NEST_PATH: String = "res://assets/art/ch01/metroidvania/rat_scent_nest_sheet.png"
const HFRAMES: int = 4
const ANIM_FPS: float = 6.0
const DOT_COUNT: int = 14
const COL_OXBLOOD_DIM: Color = Color("#4A1418")
const COL_CRIMSON: Color = Color("#A63434")
const COL_LIGHT: Color = Color("#38F5FF")
const COL_NEST_BODY: Color = Color("#2C2420")
const COL_NEST_BONE: Color = Color("#7D857B")

signal trail_discovered

@export var nest_id: StringName = &""
@export var target_cache_offset: Vector2 = Vector2(360.0, -80.0)
@export var unlock_flag: StringName = &""
@export var whisper_text: String = "The vermin trail curls toward hidden marrow..."

var _sprite: Sprite2D = null
var _has_tex: bool = false
var _discovered: bool = false
var _rat_highlighted: bool = false
var _anim_time: float = 0.0
var _overlapping_players: Array[Node2D] = []


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	monitoring = true
	collision_layer = 0
	collision_mask = 1
	add_to_group(&"food_trail")
	add_to_group(&"hidden_cache")
	add_to_group(&"mv_rat_nest")
	_ensure_collider()
	_build_visual()
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	if not unlock_flag.is_empty():
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method(&"has_flag") and bool(gs.call(&"has_flag", unlock_flag)):
			_discovered = true
	queue_redraw()


func _process(delta: float) -> void:
	_anim_time += delta
	if _sprite != null and _has_tex:
		_sprite.frame = int(floorf(_anim_time * ANIM_FPS)) % HFRAMES
	var room_p: Node = _find_room_player()
	var rat_active: bool = _is_player_rat(room_p)
	if rat_active != _rat_highlighted:
		_rat_highlighted = rat_active
		queue_redraw()
	elif _discovered or _rat_highlighted:
		queue_redraw()


func _physics_process(_delta: float) -> void:
	if _discovered:
		return
	var idx: int = _overlapping_players.size() - 1
	while idx >= 0:
		var body: Node2D = _overlapping_players[idx]
		if not is_instance_valid(body):
			_overlapping_players.remove_at(idx)
			idx -= 1
			continue
		if _is_player_rat(body):
			discover_now(body)
			return
		idx -= 1


func discover_now(player: Node) -> bool:
	if _discovered:
		return false
	if player != null and player.has_method(&"get_active_form") and StringName(player.call(&"get_active_form")) != &"rat":
		return false
	_discovered = true
	if not unlock_flag.is_empty():
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method(&"set_flag"):
			gs.call(&"set_flag", unlock_flag, true)
	var parent_node: Node = get_parent()
	if parent_node != null and parent_node.has_method(&"show_sorrow_whisper"):
		parent_node.call(&"show_sorrow_whisper", whisper_text)
	trail_discovered.emit()
	queue_redraw()
	return true


func is_discovered() -> bool:
	return _discovered


func _ensure_collider() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D:
			return
	var cs: CollisionShape2D = CollisionShape2D.new()
	cs.name = &"CollisionShape2D"
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(96.0, 72.0)
	cs.shape = rect
	add_child(cs)


func _build_visual() -> void:
	_sprite = Sprite2D.new()
	_sprite.name = &"NestSprite"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if ResourceLoader.exists(TEX_NEST_PATH):
		var tex: Texture2D = load(TEX_NEST_PATH) as Texture2D
		if tex != null:
			_sprite.texture = tex
			_sprite.hframes = HFRAMES
			_sprite.frame = 0
			_has_tex = true
	_sprite.visible = _has_tex
	add_child(_sprite)


func _draw() -> void:
	if not _has_tex:
		draw_rect(Rect2(Vector2(-24.0, -6.0), Vector2(48.0, 14.0)), COL_NEST_BODY)
		draw_rect(Rect2(Vector2(-16.0, -12.0), Vector2(32.0, 8.0)), COL_NEST_BODY)
		draw_rect(Rect2(Vector2(-8.0, -10.0), Vector2(4.0, 4.0)), COL_NEST_BONE)
		draw_rect(Rect2(Vector2(6.0, -6.0), Vector2(6.0, 2.0)), COL_NEST_BONE)

	# Smooth quadratic spoor breadcrumb curve from nest to target_cache_offset
	var lit: bool = _discovered or _rat_highlighted
	var ctrl: Vector2 = target_cache_offset * 0.5 + Vector2(0.0, -clampf(absf(target_cache_offset.x) * 0.14, 24.0, 72.0))
	for i: int in range(1, DOT_COUNT + 1):
		var t: float = float(i) / float(DOT_COUNT)
		var inv: float = 1.0 - t
		var pt: Vector2 = inv * inv * Vector2.ZERO + 2.0 * inv * t * ctrl + t * t * target_cache_offset
		var rp: Vector2 = Vector2(roundf(pt.x), roundf(pt.y))
		if lit:
			var wave: float = 0.5 + 0.5 * sin(_anim_time * 5.2 - float(i) * 0.55)
			var is_cyan: bool = (i % 3 == 0)
			var base_c: Color = COL_LIGHT if is_cyan else COL_CRIMSON
			base_c.a = lerpf(0.42, 0.96, wave)
			var sz: float = 4.0 if wave > 0.65 else 3.0
			draw_rect(Rect2(rp - Vector2(sz * 0.5, sz * 0.5), Vector2(sz, sz)), base_c)
		else:
			var dim_c: Color = Color(COL_OXBLOOD_DIM.r, COL_OXBLOOD_DIM.g, COL_OXBLOOD_DIM.b, 0.34)
			draw_rect(Rect2(rp - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), dim_c)


func _is_player_rat(node: Node) -> bool:
	if node == null or not node.has_method(&"get_active_form"):
		return false
	return StringName(node.call(&"get_active_form")) == &"rat"


func _find_room_player() -> Node:
	var parent_node: Node = get_parent()
	if parent_node == null:
		return null
	var p: Node = parent_node.get_node_or_null("Player")
	if p != null:
		return p
	var p_val: Variant = parent_node.get(&"player")
	if p_val is Node:
		return p_val as Node
	return null


func _on_body_entered(body: Node2D) -> void:
	if body is PlayerFSM or body.has_method(&"get_active_form"):
		if not _overlapping_players.has(body):
			_overlapping_players.append(body)


func _on_body_exited(body: Node2D) -> void:
	_overlapping_players.erase(body)
