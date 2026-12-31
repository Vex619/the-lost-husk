class_name PuzzleWeightProp
extends CharacterBody2D
## Reusable counterweight prop: either a loose pushable steel/bone crate
## (anti-softlock backup) or a resting consumable corpse (resource vs. weight trade-off).
## Strictly typed GDScript 2.0, zero coroutines.

signal corpse_prop_consumed(ctype: StringName)

const COL_OUTLINE: Color = Color(0.03, 0.03, 0.04, 1.0)
const COL_CRATE: Color = Color(0.32, 0.34, 0.36, 1.0)
const COL_CRATE_RIM: Color = Color(0.66, 0.70, 0.67, 1.0)
const COL_CORPSE: Color = Color(0.56, 0.60, 0.57, 1.0)
const COL_CORPSE_DARK: Color = Color(0.24, 0.20, 0.20, 1.0)

@export var prop_size: Vector2 = Vector2(48.0, 34.0)
@export var weight_units: float = 1.0
@export var pushable: bool = true
@export var is_consumable_corpse: bool = false
@export var corpse_type: StringName = &"roach"
@export var track_half_span: float = 280.0
@export var push_speed: float = 150.0

var _home_pos: Vector2 = Vector2.ZERO
var _consumed: bool = false
var _collider: CollisionShape2D = null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	collision_layer = 1
	collision_mask = 1
	add_to_group(&"puzzle_weight")
	if is_consumable_corpse:
		add_to_group(&"consumable_corpse")
	_home_pos = global_position
	_ensure_collider()
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _consumed:
		return
	if not is_on_floor():
		velocity.y = minf(velocity.y + get_gravity().y * delta, 900.0)
	else:
		velocity.y = 0.0
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	if pushable:
		_handle_player_push(delta)
	move_and_slide()
	if pushable:
		global_position.x = clampf(global_position.x, _home_pos.x - track_half_span, _home_pos.x + track_half_span)


func is_corpse() -> bool:
	return is_consumable_corpse and not _consumed


func consume_corpse() -> StringName:
	if not is_consumable_corpse or _consumed:
		return &""
	_consumed = true
	if is_in_group(&"consumable_corpse"):
		remove_from_group(&"consumable_corpse")
	if is_in_group(&"puzzle_weight"):
		remove_from_group(&"puzzle_weight")
	if _collider != null:
		_collider.set_deferred(&"disabled", true)
		_collider.disabled = true
	collision_layer = 0
	visible = false
	corpse_prop_consumed.emit(corpse_type)
	return corpse_type


func get_weight_units() -> float:
	if _consumed:
		return 0.0
	return weight_units


func push_horizontal(dx: float) -> void:
	if not pushable or _consumed:
		return
	global_position.x = clampf(global_position.x + dx, _home_pos.x - track_half_span, _home_pos.x + track_half_span)
	queue_redraw()


func _handle_player_push(delta: float) -> void:
	var pl: Node2D = _find_player()
	if pl == null or not is_instance_valid(pl):
		return
	var dy: float = absf(pl.global_position.y - global_position.y)
	if dy > prop_size.y + 20.0:
		return
	var dx: float = global_position.x - pl.global_position.x
	var touch_dist: float = prop_size.x * 0.5 + 28.0
	if absf(dx) > touch_dist or absf(dx) < 8.0:
		return
	var pv: Variant = pl.get(&"velocity")
	if pv is Vector2:
		var pvel: Vector2 = pv as Vector2
		if absf(pvel.x) > 35.0 and pvel.x * dx > 0.0:
			push_horizontal(signf(dx) * push_speed * delta)


func _ensure_collider() -> void:
	for ch: Node in get_children():
		if ch is CollisionShape2D:
			_collider = ch as CollisionShape2D
			return
	_collider = CollisionShape2D.new()
	_collider.name = &"CollisionShape2D"
	var rect := RectangleShape2D.new()
	rect.size = prop_size
	_collider.shape = rect
	_collider.position = Vector2(0.0, -prop_size.y * 0.5)
	add_child(_collider)


func _find_player() -> Node2D:
	var p: Node = get_parent()
	if p != null:
		var cand: Node2D = p.get_node_or_null("Player") as Node2D
		if cand != null:
			return cand
	if is_inside_tree() and get_tree() != null:
		return get_tree().get_first_node_in_group(&"player") as Node2D
	return null


func _draw() -> void:
	if _consumed:
		return
	var hw: float = prop_size.x * 0.5
	var h: float = prop_size.y
	if is_consumable_corpse:
		# Curled pale husk silhouette with rib lines (distinct from boxy crate)
		draw_rect(Rect2(Vector2(-hw + 3.0, -h * 0.62), Vector2(prop_size.x - 6.0, h * 0.62)).grow(1.0), COL_OUTLINE)
		draw_rect(Rect2(Vector2(-hw + 3.0, -h * 0.62), Vector2(prop_size.x - 6.0, h * 0.62)), COL_CORPSE_DARK)
		draw_rect(Rect2(Vector2(-hw + 7.0, -h * 0.72), Vector2(prop_size.x - 14.0, h * 0.42)), COL_CORPSE)
		for i: int in range(3):
			var rx: float = -10.0 + float(i) * 9.0
			draw_line(Vector2(rx, -h * 0.68), Vector2(rx + 2.0, -h * 0.28), COL_OUTLINE, 2.0)
	else:
		# Bolted steel-and-bone counterweight crate with weight-bar notches
		var r := Rect2(Vector2(-hw, -h), prop_size)
		draw_rect(r.grow(1.0), COL_OUTLINE)
		draw_rect(r, COL_CRATE)
		draw_rect(Rect2(Vector2(-hw + 2.0, -h + 2.0), Vector2(prop_size.x - 4.0, 5.0)), COL_CRATE_RIM)
		draw_rect(Rect2(Vector2(-hw + 4.0, -h + 10.0), Vector2(prop_size.x - 8.0, h - 14.0)), COL_OUTLINE)
		draw_line(Vector2(-hw + 6.0, -h + 12.0), Vector2(hw - 6.0, -6.0), COL_CRATE_RIM, 2.0)
		draw_line(Vector2(hw - 6.0, -h + 12.0), Vector2(-hw + 6.0, -6.0), COL_CRATE_RIM, 2.0)
		draw_rect(Rect2(Vector2(-6.0, -h - 4.0), Vector2(12.0, 4.0)), COL_CRATE_RIM)
