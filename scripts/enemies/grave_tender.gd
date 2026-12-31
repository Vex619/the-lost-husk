class_name GraveTender
extends XDimensionCreature
## Corpse-scavenging competitor in X-Dimension (Compendium §3.2, P14).
## Bounded room-scoped ecology: locates unconsumed &"consumable_corpse" nodes
## within seek_range_px and drags them toward its nest anchor, competing with
## player corpse consumption. Releases cleanly if player consumes corpse first,
## takes damage/knockback/stagger, or dies.
## Strictly typed GDScript 2.0, zero coroutines.

enum TenderState {
	PATROL_IDLE,
	SEEK_CORPSE,
	DRAG_CORPSE,
	NEST_GUARD,
}

const GRAVITY_FALLBACK: float = 980.0
const LATCH_DIST_PX: float = 48.0
const DELIVER_DIST_PX: float = 34.0
const NEST_GUARD_SEC: float = 1.40
const NEST_COL: Color = Color(0.76, 0.84, 0.80, 0.86)
const NEST_OUTLINE_COL: Color = Color(0.05, 0.06, 0.06, 0.90)
const TETHER_COL: Color = Color(0.92, 0.96, 0.94, 0.90)

@export var nest_offset: Vector2 = Vector2(100.0, 0.0)
@export var seek_range_px: float = 520.0
@export var drag_speed: float = 82.0

var tender_state: TenderState = TenderState.PATROL_IDLE

var _nest_pos: Vector2 = Vector2.ZERO
var _dragged_corpse: Node2D = null
var _target_corpse: Node2D = null
var _corpses_delivered: int = 0
var _guard_timer: float = 0.0
var _patrol_dir: float = -1.0


func _init() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	creature_id = &"grave_tender"
	max_health = 80.0
	move_speed = 118.0
	light_reward = 16.0
	knockback_resistance = 0.35
	activation_cue = &"stone_scrape"
	passive_habit = PassiveHabit.FEED
	passive_step_fps = 4.0
	hostile_step_fps = 8.0


func _on_creature_ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	_nest_pos = global_position + nest_offset
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _on_became_hostile() -> void:
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _on_became_passive() -> void:
	_release_corpse()
	tender_state = TenderState.PATROL_IDLE
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _on_damaged(_amount: float, _from_blast: bool) -> void:
	if is_dragging_corpse():
		_release_corpse()
		tender_state = TenderState.PATROL_IDLE
		if _stepper != null:
			_stepper.set_locked_frame(5)


func _on_fatal_damage(from_xdim_blast: bool) -> void:
	_release_corpse()
	super._on_fatal_damage(from_xdim_blast)


func _physics_process(delta: float) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	_tick_common(delta)
	_apply_gravity(delta)
	_validate_dragged_corpse()

	if x_mode == XMode.STAGGERED:
		_release_corpse()
		velocity.x = move_toward(velocity.x, 0.0, 320.0 * delta)
		if _stepper != null:
			_stepper.set_locked_frame(5)
		move_and_slide()
		_enforce_safe_light_boundary(false)
	else:
		_step_ecology(delta)

	if _sprite != null and absf(velocity.x) > 4.0:
		# Sheet pincer faces left by default
		_facing_sign = 1.0 if velocity.x >= 0.0 else -1.0
		_sprite.flip_h = _facing_sign > 0.0
	queue_redraw()


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		var g: float = maxf(get_gravity().y, GRAVITY_FALLBACK)
		velocity.y = minf(velocity.y + g * delta, 900.0)
	elif velocity.y > 0.0:
		velocity.y = 0.0


func _validate_dragged_corpse() -> void:
	if _dragged_corpse == null:
		return
	if not is_instance_valid(_dragged_corpse) or not _dragged_corpse.is_in_group(&"consumable_corpse"):
		_dragged_corpse = null
		tender_state = TenderState.PATROL_IDLE
		return
	if x_mode == XMode.PASSIVE and _is_point_inside_safe_light(_dragged_corpse.global_position, 16.0):
		_release_corpse()
		tender_state = TenderState.PATROL_IDLE


func _release_corpse() -> void:
	_dragged_corpse = null
	_target_corpse = null


func _find_nearest_corpse() -> Node2D:
	if not is_inside_tree() or get_tree() == null:
		return null
	var room: Node = get_parent()
	var best: Node2D = null
	var best_d2: float = seek_range_px * seek_range_px
	for n: Node in get_tree().get_nodes_in_group(&"consumable_corpse"):
		if not (n is Node2D):
			continue
		if room != null and not room.is_ancestor_of(n):
			continue
		var c := n as Node2D
		if x_mode == XMode.PASSIVE and _is_point_inside_safe_light(c.global_position, 24.0):
			continue
		var d2: float = c.global_position.distance_squared_to(_home_pos)
		if d2 <= best_d2:
			best_d2 = d2
			best = c
	return best


func _step_ecology(delta: float) -> void:
	match tender_state:
		TenderState.PATROL_IDLE:
			_target_corpse = _find_nearest_corpse()
			if _target_corpse != null:
				tender_state = TenderState.SEEK_CORPSE
			else:
				if global_position.x >= _home_pos.x + 80.0:
					_patrol_dir = -1.0
				elif global_position.x <= _home_pos.x - 80.0:
					_patrol_dir = 1.0
				velocity.x = move_toward(velocity.x, _patrol_dir * move_speed * 0.45, 260.0 * delta)
				if _stepper != null:
					_stepper.set_cycle(PackedInt32Array([0, 1]))
		TenderState.SEEK_CORPSE:
			if _target_corpse == null or not is_instance_valid(_target_corpse) or not _target_corpse.is_in_group(&"consumable_corpse"):
				_target_corpse = _find_nearest_corpse()
				if _target_corpse == null:
					tender_state = TenderState.PATROL_IDLE
					return
			var dx: float = _target_corpse.global_position.x - global_position.x
			if absf(dx) <= LATCH_DIST_PX:
				_dragged_corpse = _target_corpse
				tender_state = TenderState.DRAG_CORPSE
				_play_xdim_cue(&"stone_scrape", -10.0, 0.88)
				if _stepper != null:
					_stepper.set_cycle(PackedInt32Array([2, 3]))
			else:
				var dir_x: float = 1.0 if dx >= 0.0 else -1.0
				velocity.x = move_toward(velocity.x, dir_x * move_speed, 320.0 * delta)
				if _stepper != null:
					_stepper.set_cycle(PackedInt32Array([0, 1]))
		TenderState.DRAG_CORPSE:
			if _dragged_corpse == null:
				tender_state = TenderState.PATROL_IDLE
				return
			var to_nest_x: float = _nest_pos.x - global_position.x
			if absf(to_nest_x) <= DELIVER_DIST_PX:
				_deliver_corpse()
			else:
				var dir_x: float = 1.0 if to_nest_x >= 0.0 else -1.0
				velocity.x = move_toward(velocity.x, dir_x * drag_speed, 300.0 * delta)
				_dragged_corpse.global_position.x = move_toward(_dragged_corpse.global_position.x, global_position.x - dir_x * 28.0, drag_speed * 1.45 * delta)
				if _stepper != null:
					_stepper.set_cycle(PackedInt32Array([2, 3]))
		TenderState.NEST_GUARD:
			_guard_timer = maxf(0.0, _guard_timer - delta)
			velocity.x = move_toward(velocity.x, 0.0, 320.0 * delta)
			if _stepper != null:
				_stepper.set_locked_frame(4)
			if _guard_timer <= 0.0:
				tender_state = TenderState.PATROL_IDLE

	move_and_slide()
	_enforce_safe_light_boundary(false)
	if x_mode == XMode.HOSTILE:
		_check_player_contact(44.0)


func _deliver_corpse() -> void:
	var c: Node2D = _dragged_corpse
	_dragged_corpse = null
	_target_corpse = null
	_corpses_delivered += 1
	_guard_timer = NEST_GUARD_SEC
	tender_state = TenderState.NEST_GUARD
	_play_xdim_cue(&"stone_scrape", -7.0, 0.72)
	if c != null and is_instance_valid(c):
		if c.is_in_group(&"consumable_corpse"):
			c.remove_from_group(&"consumable_corpse")
		if c.has_method(&"consume_corpse"):
			c.call(&"consume_corpse")
		else:
			c.visible = false


func _draw() -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	var nest_l: Vector2 = _nest_pos - global_position
	var rib_tri := PackedVector2Array([
		nest_l + Vector2(-24.0, 2.0),
		nest_l + Vector2(0.0, -14.0),
		nest_l + Vector2(24.0, 2.0),
	])
	draw_colored_polygon(rib_tri, NEST_OUTLINE_COL)
	draw_line(nest_l + Vector2(-18.0, 0.0), nest_l + Vector2(-6.0, -12.0), NEST_COL, 2.0)
	draw_line(nest_l + Vector2(18.0, 0.0), nest_l + Vector2(6.0, -12.0), NEST_COL, 2.0)

	if _dragged_corpse != null and is_instance_valid(_dragged_corpse):
		var c_l: Vector2 = _dragged_corpse.global_position - global_position
		draw_line(Vector2(0.0, -18.0), c_l + Vector2(0.0, -8.0), NEST_OUTLINE_COL, 4.0)
		draw_line(Vector2(0.0, -18.0), c_l + Vector2(0.0, -8.0), TETHER_COL, 1.8)


func is_dragging_corpse() -> bool:
	return _dragged_corpse != null and is_instance_valid(_dragged_corpse) and _dragged_corpse.is_in_group(&"consumable_corpse")


func get_dragged_corpse() -> Node2D:
	return _dragged_corpse if is_dragging_corpse() else null


func get_corpses_delivered() -> int:
	return _corpses_delivered


func get_nest_world_pos() -> Vector2:
	return _nest_pos
