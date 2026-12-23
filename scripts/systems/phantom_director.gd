class_name PhantomDirector
extends Node
## Manages shapeshift-triggered and haunted-zone PhantomEnemy encounters.
## Ticks GameState Phantom cooldown and ensures at most one active shapeshift-spawned
## Phantom exists per room. Strictly typed GDScript 2.0 with zero coroutines.

const PHANTOM_SCENE: PackedScene = preload("res://scenes/enemies/phantom.tscn")
const SPAWN_OFFSET_PX: float = 300.0
const MIN_X_MARGIN: float = 100.0
const MAX_X_MARGIN: float = 100.0
const MIN_Y_MARGIN: float = 140.0
const MAX_Y_MARGIN: float = 120.0

@export var is_haunted_zone: bool = false
@export var haunted_natural_phantom: bool = false
@export var haunted_warning_text: String = "Something unseen breathes behind the walls..."
@export var room_size: Vector2 = Vector2(1600.0, 800.0)

var _active_phantom: Node2D = null
var _natural_spawned: bool = false


func _physics_process(delta: float) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"tick_phantom_cooldown"):
		gs.call(&"tick_phantom_cooldown", delta)


func on_player_shapeshifted(player_pos: Vector2, forced_roll: float = -1.0) -> Node2D:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method(&"roll_phantom_spawn"):
		return null
	var rolled: bool = bool(gs.call(&"roll_phantom_spawn", forced_roll))
	if not rolled:
		return null
	if _find_living_phantom(true) != null:
		return null
	return _spawn_phantom(player_pos, true)


func ensure_pursuing_phantom(player_pos: Vector2) -> Node2D:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and bool(gs.get(&"active_shapeshift_phantom")):
		var existing_shift: Node2D = _find_living_phantom(true)
		if existing_shift != null:
			_active_phantom = existing_shift
			return existing_shift
		return _spawn_phantom(player_pos, true)

	if haunted_natural_phantom and not _natural_spawned:
		_natural_spawned = true
		var existing_any: Node2D = get_active_phantom()
		if existing_any != null:
			return existing_any
		return _spawn_phantom(player_pos, false)

	return get_active_phantom()


func get_active_phantom() -> Node2D:
	if _is_living_phantom(_active_phantom):
		return _active_phantom
	var found: Node2D = _find_living_phantom(false)
	_active_phantom = found
	return found


func _spawn_phantom(player_pos: Vector2, shapeshift_spawned: bool) -> Node2D:
	var parent_node: Node = get_parent()
	if parent_node == null:
		return null
	var phantom: Node2D = PHANTOM_SCENE.instantiate() as Node2D
	if phantom == null:
		return null

	var max_x: float = maxf(MIN_X_MARGIN, room_size.x - MAX_X_MARGIN)
	var max_y: float = maxf(MIN_Y_MARGIN, room_size.y - MAX_Y_MARGIN)
	var side: float = 1.0 if (player_pos.x + SPAWN_OFFSET_PX) <= max_x else -1.0
	var spawn_x: float = clampf(player_pos.x + side * SPAWN_OFFSET_PX, MIN_X_MARGIN, max_x)
	var spawn_y: float = clampf(player_pos.y, MIN_Y_MARGIN, max_y)
	var spawn_pos := Vector2(spawn_x, spawn_y)

	phantom.name = &"PhantomHunter" if shapeshift_spawned else &"PhantomHaunt"
	phantom.set(&"is_shapeshift_spawned", shapeshift_spawned)
	phantom.position = spawn_pos
	parent_node.add_child(phantom)
	if phantom.is_inside_tree():
		phantom.global_position = spawn_pos
	_active_phantom = phantom
	return phantom


func _find_living_phantom(shapeshift_only: bool) -> Node2D:
	if _is_living_phantom(_active_phantom):
		if not shapeshift_only or bool(_active_phantom.get(&"is_shapeshift_spawned")):
			return _active_phantom
	var parent_node: Node = get_parent()
	if parent_node == null:
		return null
	for child: Node in parent_node.get_children():
		var candidate: Node2D = child as Node2D
		if not _is_living_phantom(candidate):
			continue
		if not candidate.is_in_group(&"phantom_hunter"):
			continue
		if shapeshift_only and not bool(candidate.get(&"is_shapeshift_spawned")):
			continue
		return candidate
	return null


func _is_living_phantom(node: Node2D) -> bool:
	if node == null or not is_instance_valid(node) or node.is_queued_for_deletion():
		return false
	if node.has_method(&"is_dead") and bool(node.call(&"is_dead")):
		return false
	return true
