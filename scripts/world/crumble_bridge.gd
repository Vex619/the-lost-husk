class_name CrumbleBridge
extends StaticBody2D
## Fragile stone/ice bridge that shakes, collapses, and respawns cleanly to prevent softlocks.
## Strict GDScript 2.0 static typing, zero coroutines.

enum BridgeState {
	INTACT,
	SHAKING,
	COLLAPSED,
}

const COMBAT_VFX_SCRIPT: Script = preload("res://scripts/systems/combat_vfx.gd")
const TEX_STONE_PATH: String = "res://assets/art/ch01/metroidvania/crumble_bridge_sheet.png"
const TEX_ICE_PATH: String = "res://assets/art/ch01/metroidvania/hazard_ice_shelf_sheet.png"
const HFRAMES: int = 3
const BASE_FRAME_WIDTH: float = 128.0
const COL_STONE: Color = Color("#46454B")
const COL_STONE_RIM: Color = Color("#7D857B")
const COL_ICE: Color = Color("#617E82")
const COL_ICE_RIM: Color = Color("#9CB8B2")
const COL_CRACK: Color = Color("#040305")

signal bridge_collapsed
signal bridge_restored

@export var bridge_width: float = 140.0
@export var bridge_height: float = 28.0
@export var collapse_delay: float = 0.42
@export var respawn_delay: float = 3.2
@export var use_ice_visual: bool = false
@export var load_steps_to_break: int = 1
@export var allow_mole_safe_cross: bool = false
@export var accept_enemy_weight: bool = false
@export var collapse_flag: StringName = &""

var _state: BridgeState = BridgeState.INTACT
var _timer: float = 0.0
var _shake_phase: float = 0.0
var _load_count: int = 0
var _collider: CollisionShape2D = null
var _trigger: Area2D = null
var _sprite: Sprite2D = null
var _has_tex: bool = false


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	collision_layer = 1
	collision_mask = 0
	add_to_group(&"mv_crumble_bridge")
	_ensure_collider()
	_build_trigger()
	_build_visual()
	queue_redraw()


func _physics_process(delta: float) -> void:
	match _state:
		BridgeState.INTACT:
			if _sprite != null:
				_sprite.position = Vector2.ZERO
		BridgeState.SHAKING:
			_timer += delta
			_shake_phase += delta * 48.0
			if _sprite != null:
				_sprite.position.x = roundf(sin(_shake_phase) * 2.0)
			if not _has_tex:
				queue_redraw()
			if _timer >= collapse_delay:
				_enter_collapsed()
		BridgeState.COLLAPSED:
			_timer += delta
			if _timer >= respawn_delay:
				_enter_intact()


func step_collapse_trigger() -> void:
	if _state != BridgeState.INTACT:
		return
	_state = BridgeState.SHAKING
	_timer = 0.0
	_shake_phase = 0.0
	if _sprite != null and _has_tex:
		_sprite.frame = 1
	queue_redraw()


func is_collapsed() -> bool:
	return _state == BridgeState.COLLAPSED


func get_bridge_state() -> int:
	return int(_state)


func get_load_count() -> int:
	return _load_count


func force_collapse() -> void:
	if _state != BridgeState.COLLAPSED:
		_enter_collapsed()


func _enter_collapsed() -> void:
	_state = BridgeState.COLLAPSED
	_timer = 0.0
	_load_count = 0
	if _collider != null:
		_collider.disabled = true
	if _sprite != null:
		_sprite.position = Vector2.ZERO
		if _has_tex:
			_sprite.frame = 2
	modulate.a = 0.25

	if not collapse_flag.is_empty():
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method(&"set_flag"):
			gs.call(&"set_flag", collapse_flag, true)

	var parent_node: Node = get_parent()
	if parent_node != null:
		var tint: Color = Color("#9CB8B2") if use_ice_visual else Color("#9A9484")
		COMBAT_VFX_SCRIPT.call(&"spawn_debris_burst", parent_node, global_position, 6, tint)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		if ad.has_method(&"play_sfx_at"):
			ad.call(&"play_sfx_at", &"mv_bridge_crumble", global_position, -6.0, 0.06)
		elif ad.has_method(&"play_sfx"):
			ad.call(&"play_sfx", &"land_heavy", -10.0, 0.06)
	bridge_collapsed.emit()
	queue_redraw()


func _enter_intact() -> void:
	_state = BridgeState.INTACT
	_timer = 0.0
	_load_count = 0
	if _collider != null:
		_collider.disabled = false
	if _sprite != null:
		_sprite.position = Vector2.ZERO
		if _has_tex:
			_sprite.frame = 0
	modulate.a = 1.0
	bridge_restored.emit()
	queue_redraw()


func _ensure_collider() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D:
			_collider = child as CollisionShape2D
			return
	_collider = CollisionShape2D.new()
	_collider.name = &"CollisionShape2D"
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(bridge_width, bridge_height)
	_collider.shape = rect
	add_child(_collider)


func _build_trigger() -> void:
	var existing: Node = get_node_or_null("StepTrigger")
	if existing is Area2D:
		_trigger = existing as Area2D
		return
	_trigger = Area2D.new()
	_trigger.name = &"StepTrigger"
	_trigger.position = Vector2(0.0, -bridge_height * 0.5 - 6.0)
	_trigger.monitoring = true
	_trigger.collision_layer = 0
	_trigger.collision_mask = 1
	var cs: CollisionShape2D = CollisionShape2D.new()
	cs.name = &"TriggerShape"
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(maxf(bridge_width - 8.0, 16.0), 14.0)
	cs.shape = rect
	_trigger.add_child(cs)
	_trigger.body_entered.connect(_on_trigger_body_entered)
	add_child(_trigger)


func _build_visual() -> void:
	_sprite = Sprite2D.new()
	_sprite.name = &"BridgeSprite"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var tex_path: String = TEX_ICE_PATH if use_ice_visual else TEX_STONE_PATH
	if ResourceLoader.exists(tex_path):
		var tex: Texture2D = load(tex_path) as Texture2D
		if tex != null:
			_sprite.texture = tex
			_sprite.hframes = HFRAMES
			_sprite.frame = 0
			var fw: float = maxf(float(tex.get_width()) / float(HFRAMES), 1.0)
			var scale_x: float = bridge_width / (BASE_FRAME_WIDTH if is_equal_approx(fw, BASE_FRAME_WIDTH) else fw)
			_sprite.scale = Vector2(scale_x, 1.0)
			_has_tex = true
	_sprite.visible = _has_tex
	add_child(_sprite)


func _draw() -> void:
	if _has_tex:
		return
	var half_w: float = bridge_width * 0.5
	var half_h: float = bridge_height * 0.5
	var shake_x: float = roundf(sin(_shake_phase) * 2.0) if _state == BridgeState.SHAKING else 0.0
	var fill_col: Color = COL_ICE if use_ice_visual else COL_STONE
	var rim_col: Color = COL_ICE_RIM if use_ice_visual else COL_STONE_RIM
	draw_rect(Rect2(Vector2(-half_w + shake_x, -half_h), Vector2(bridge_width, bridge_height)), fill_col)
	draw_rect(Rect2(Vector2(-half_w + shake_x, -half_h), Vector2(bridge_width, 3.0)), rim_col)
	if _state == BridgeState.SHAKING:
		draw_line(Vector2(-12.0 + shake_x, -half_h), Vector2(4.0 + shake_x, half_h), COL_CRACK, 2.0)
		draw_line(Vector2(20.0 + shake_x, -half_h), Vector2(10.0 + shake_x, half_h), COL_CRACK, 2.0)


func _on_trigger_body_entered(body: Node2D) -> void:
	if _state != BridgeState.INTACT or body == null:
		return
	var valid_body: bool = body is PlayerFSM
	if not valid_body and accept_enemy_weight and body is CharacterBody2D:
		var scr: Script = body.get_script() as Script
		if scr != null and scr.resource_path.begins_with("res://scripts/enemies/"):
			valid_body = true
	if not valid_body:
		return
	if allow_mole_safe_cross and body.has_method(&"get_active_form") and StringName(body.call(&"get_active_form")) == &"mole":
		return
	_load_count += 1
	if _load_count >= maxi(load_steps_to_break, 1):
		step_collapse_trigger()
	else:
		if _sprite != null and _has_tex:
			_sprite.frame = 1
		queue_redraw()
