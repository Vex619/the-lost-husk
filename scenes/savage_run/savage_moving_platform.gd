class_name SavageMovingPlatform
extends AnimatableBody2D
## Industrial moving shuttle rig for Savage Run Sector 4.
## Uses sync_to_physics = true and sculpted pixel-steel rendering (zero flat boxes).
##
## Strictly typed GDScript 2.0, zero coroutines.

const COL_STEEL_DARK := Color("#0B0E11")
const COL_STEEL_MID := Color("#1D2429")
const COL_RIM := Color("#7D857B")
const COL_ACCENT := Color("#39FF14")

@export var platform_size: Vector2 = Vector2(180.0, 28.0)
@export var move_offset: Vector2 = Vector2(260.0, 0.0)
@export var cycle_speed: float = 1.25
@export var phase_offset: float = 0.0

var _origin: Vector2 = Vector2.ZERO
var _elapsed: float = 0.0
var _collider: CollisionShape2D = null


func _ready() -> void:
	sync_to_physics = true
	collision_layer = 1
	collision_mask = 0
	_origin = position
	_ensure_collider()
	queue_redraw()


func _physics_process(delta: float) -> void:
	_elapsed += delta * cycle_speed
	var t: float = 0.5 - 0.5 * cos(_elapsed + phase_offset)
	position = _origin + move_offset * t
	queue_redraw()


func _ensure_collider() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D:
			_collider = child as CollisionShape2D
			return
	_collider = CollisionShape2D.new()
	_collider.name = &"PlatformShape"
	var rect := RectangleShape2D.new()
	rect.size = platform_size
	_collider.shape = rect
	add_child(_collider)


func _draw() -> void:
	var hw: float = platform_size.x * 0.5
	var hh: float = platform_size.y * 0.5
	# Chiseled industrial shuttle silhouette with beveled underside
	var body := PackedVector2Array([
		Vector2(-hw, -hh),
		Vector2(hw, -hh),
		Vector2(hw - 10.0, hh),
		Vector2(-hw + 10.0, hh),
	])
	draw_colored_polygon(body, COL_STEEL_DARK)
	draw_rect(Rect2(Vector2(-hw + 4.0, -hh + 2.0), Vector2(platform_size.x - 8.0, 5.0)), COL_STEEL_MID)
	draw_line(Vector2(-hw, -hh), Vector2(hw, -hh), COL_RIM, 2.0)
	draw_polyline(PackedVector2Array([body[1], body[2], body[3], body[0]]), Color("#2A343B"), 2.0)
	# Rivets + toxic-green status beacon in center
	var step_x: float = 36.0
	var rx: float = -hw + 22.0
	while rx < hw - 18.0:
		draw_rect(Rect2(Vector2(rx, -2.0), Vector2(4.0, 4.0)), COL_RIM)
		rx += step_x
	draw_rect(Rect2(Vector2(-8.0, -3.0), Vector2(16.0, 4.0)), COL_ACCENT)
