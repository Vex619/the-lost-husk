class_name DoorTrigger
extends Area2D
## Carved gothic stone archway / misty shaft threshold with scene-entry cooldown.
## Zero debug rectangles: renders pixel-art archways on side exits and ethereal
## mist wisps on vertical shaft transitions.

const ARCH_OPEN_TEX: Texture2D = preload("res://assets/props/door_arch.png")
const ARCH_LOCKED_TEX: Texture2D = preload("res://assets/props/door_arch_locked.png")

@export_file("*.tscn") var target_scene: String = ""
@export var target_spawn: StringName = &"start"
@export var locked_flag: StringName = &""
@export var entry_cooldown: float = 0.35
@export var locked_message: String = ""

var temporarily_locked: bool = false
var _cooldown_timer: float = 0.0
var _needs_fresh_entry: bool = false
var _status_label: Label = null
var _arch_sprite: Sprite2D = null
var _portal_light: PointLight2D = null
var _locked_barrier_shape: CollisionShape2D = null
var _is_vertical_shaft: bool = false


func _ready() -> void:
	_cooldown_timer = maxf(entry_cooldown, 0.0)
	monitoring = true
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	if not GameState.flag_changed.is_connected(_on_flag_changed):
		GameState.flag_changed.connect(_on_flag_changed)

	_build_visual()

	if not locked_message.is_empty():
		_status_label = Label.new()
		_status_label.name = &"LockedLabel"
		_status_label.position = Vector2(-180.0, -104.0)
		_status_label.size = Vector2(360.0, 32.0)
		_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_status_label.add_theme_color_override(&"font_color", Color(0.88, 0.36, 0.36, 1.0))
		add_child(_status_label)


func _process(delta: float) -> void:
	if _cooldown_timer > 0.0:
		_cooldown_timer = maxf(0.0, _cooldown_timer - delta)


func set_temporarily_locked(locked: bool) -> void:
	if temporarily_locked == locked:
		return
	temporarily_locked = locked
	_refresh_visual()


func _build_visual() -> void:
	var shape_node := get_node_or_null("CollisionShape2D") as CollisionShape2D
	var sz := Vector2(60.0, 160.0)
	if shape_node != null and shape_node.shape is RectangleShape2D:
		sz = (shape_node.shape as RectangleShape2D).size

	_is_vertical_shaft = sz.x > sz.y

	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1.0, 1.0, 1.0, 0.72), Color(1.0, 1.0, 1.0, 0.0)])
	var ltex := GradientTexture2D.new()
	ltex.gradient = grad
	ltex.width = 96
	ltex.height = 96
	ltex.fill = GradientTexture2D.FILL_RADIAL
	ltex.fill_from = Vector2(0.5, 0.5)
	ltex.fill_to = Vector2(0.5, 0.0)

	_portal_light = PointLight2D.new()
	_portal_light.name = &"ThresholdLight"
	_portal_light.texture = ltex
	_portal_light.texture_scale = 2.0
	add_child(_portal_light)

	if not _is_vertical_shaft:
		_arch_sprite = Sprite2D.new()
		_arch_sprite.name = &"ArchVisual"
		_arch_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_arch_sprite.scale = Vector2(1.15, 1.15)
		_arch_sprite.z_index = -1
		add_child(_arch_sprite)
	else:
		# Subtle rising mist particles marking open vertical shaft exits
		var mist := CPUParticles2D.new()
		mist.name = &"ShaftMist"
		mist.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		mist.emission_rect_extents = Vector2(sz.x * 0.42, 10.0)
		mist.amount = 14
		mist.lifetime = 2.2
		mist.gravity = Vector2(0.0, -24.0)
		mist.scale_amount_min = 2.0
		mist.scale_amount_max = 4.0
		mist.color = Color(0.28, 0.94, 1.0, 0.45)
		add_child(mist)

	var barrier := StaticBody2D.new()
	barrier.name = &"LockedBarrier"
	_locked_barrier_shape = CollisionShape2D.new()
	_locked_barrier_shape.name = &"Shape"
	var brect := RectangleShape2D.new()
	if not _is_vertical_shaft:
		brect.size = Vector2(maxf(sz.x - 20.0, 16.0), sz.y)
		_locked_barrier_shape.position = Vector2(-10.0 if position.x < 120.0 else 10.0, 0.0)
	else:
		brect.size = Vector2(sz.x, maxf(sz.y - 16.0, 12.0))
		_locked_barrier_shape.position = Vector2.ZERO
	_locked_barrier_shape.shape = brect
	barrier.add_child(_locked_barrier_shape)
	add_child(barrier)

	_refresh_visual()
	if _locked_barrier_shape != null:
		_locked_barrier_shape.disabled = _is_unlocked()


func _refresh_visual() -> void:
	var unlocked: bool = _is_unlocked()
	if _arch_sprite != null:
		_arch_sprite.texture = ARCH_OPEN_TEX if unlocked else ARCH_LOCKED_TEX
	if _portal_light != null:
		_portal_light.color = Color(0.227, 1.0, 0.612, 1.0) if unlocked else Color(0.561, 0.141, 0.141, 1.0)
		_portal_light.energy = 0.72 if unlocked else 0.45
	if _locked_barrier_shape != null:
		_locked_barrier_shape.set_deferred(&"disabled", unlocked)


func _is_unlocked() -> bool:
	if temporarily_locked:
		return false
	return locked_flag.is_empty() or GameState.has_flag(locked_flag)


func _on_flag_changed(_flag: StringName, _value: bool) -> void:
	_refresh_visual()


func _on_body_entered(body: Node2D) -> void:
	if not (body is PlayerFSM):
		return
	if _cooldown_timer > 0.0:
		_needs_fresh_entry = true
		return
	if _needs_fresh_entry:
		return
	if not _is_unlocked():
		if _status_label != null and not locked_message.is_empty():
			_status_label.text = locked_message
		return
	if target_scene.is_empty() or GameState.is_transitioning():
		return
	GameState.request_room_transition(target_scene, target_spawn)


func _on_body_exited(body: Node2D) -> void:
	if not (body is PlayerFSM):
		return
	_needs_fresh_entry = false
	if _status_label != null:
		_status_label.text = ""
