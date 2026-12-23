class_name MoleBurrowSeam
extends StaticBody2D
## Fracturable earth/masonry seam breached by Mole Form burrowing.
## Strict GDScript 2.0 static typing, zero coroutines.

const COMBAT_VFX_SCRIPT: Script = preload("res://scripts/systems/combat_vfx.gd")
const TEX_SEAM_PATH: String = "res://assets/art/ch01/metroidvania/mole_burrow_seam_sheet.png"
const HFRAMES: int = 3
const COL_EARTH: Color = Color("#342A24")
const COL_CRACK: Color = Color("#040305")
const COL_RIM: Color = Color("#7D857B")
const COL_LIGHT: Color = Color("#38F5FF")

signal seam_breached

@export var seam_width: float = 140.0
@export var seam_height: float = 44.0
@export var seam_id: StringName = &""
@export var persistent_flag: StringName = &""

var _collider: CollisionShape2D = null
var _sensor: Area2D = null
var _sprite: Sprite2D = null
var _has_tex: bool = false
var _breached: bool = false
var _mole_near: bool = false
var _overlapping_players: Array[Node2D] = []


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	collision_layer = 1
	collision_mask = 0
	add_to_group(&"buried_secret")
	add_to_group(&"mv_mole_seam")
	_ensure_collider()
	_build_sensor()
	_build_visual()

	var gs: Node = get_node_or_null("/root/GameState")
	if not persistent_flag.is_empty() and gs != null and gs.has_method(&"has_flag") and bool(gs.call(&"has_flag", persistent_flag)):
		_apply_breach(false)
	queue_redraw()


func _physics_process(_delta: float) -> void:
	if _breached:
		return

	var candidate: Node2D = _find_active_mole_candidate()
	var near_now: bool = candidate != null
	if near_now != _mole_near:
		_mole_near = near_now
		if _sprite != null and _has_tex:
			_sprite.frame = 1 if _mole_near else 0
		queue_redraw()

	if candidate == null:
		return

	var down_held: bool = InputMap.has_action(&"move_down") and Input.is_action_pressed(&"move_down")
	if _is_player_burrowing(candidate) or down_held:
		try_breach_by_player(candidate)


func try_breach_by_player(player: Node) -> bool:
	if _breached or player == null or not player.has_method(&"get_active_form"):
		return false
	if StringName(player.call(&"get_active_form")) != &"mole":
		return false
	_apply_breach(true)
	return true


func is_breached() -> bool:
	return _breached


func _apply_breach(with_fx: bool) -> void:
	_breached = true
	_mole_near = false
	if _collider != null:
		_collider.disabled = true
	if _sensor != null:
		_sensor.set_deferred(&"monitoring", false)
	if _sprite != null and _has_tex:
		_sprite.frame = 2
	queue_redraw()

	if with_fx:
		var parent_node: Node = get_parent()
		if parent_node != null:
			COMBAT_VFX_SCRIPT.call(&"spawn_hit_sparks", parent_node, global_position, &"concrete", Vector2.UP, 1.0)
			COMBAT_VFX_SCRIPT.call(&"spawn_debris_burst", parent_node, global_position, 6, Color("#9A9484"))
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null:
			if ad.has_method(&"play_sfx_at"):
				ad.call(&"play_sfx_at", &"mv_burrow_breach", global_position, -4.0, 0.06)
			elif ad.has_method(&"play_sfx"):
				ad.call(&"play_sfx", &"land_heavy", -6.0, 0.06)
		if not persistent_flag.is_empty():
			var gs: Node = get_node_or_null("/root/GameState")
			if gs != null and gs.has_method(&"set_flag"):
				gs.call(&"set_flag", persistent_flag, true)
		seam_breached.emit()


func _ensure_collider() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D:
			_collider = child as CollisionShape2D
			return
	_collider = CollisionShape2D.new()
	_collider.name = &"CollisionShape2D"
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(seam_width, seam_height)
	_collider.shape = rect
	add_child(_collider)


func _build_sensor() -> void:
	var existing: Node = get_node_or_null("SeamSensor")
	if existing is Area2D:
		_sensor = existing as Area2D
		return
	_sensor = Area2D.new()
	_sensor.name = &"SeamSensor"
	_sensor.monitoring = true
	_sensor.collision_layer = 0
	_sensor.collision_mask = 1
	var cs: CollisionShape2D = CollisionShape2D.new()
	cs.name = &"SensorShape"
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(seam_width + 36.0, seam_height + 44.0)
	cs.shape = rect
	_sensor.add_child(cs)
	_sensor.body_entered.connect(_on_sensor_body_entered)
	_sensor.body_exited.connect(_on_sensor_body_exited)
	add_child(_sensor)


func _build_visual() -> void:
	_sprite = Sprite2D.new()
	_sprite.name = &"SeamSprite"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if ResourceLoader.exists(TEX_SEAM_PATH):
		var tex: Texture2D = load(TEX_SEAM_PATH) as Texture2D
		if tex != null:
			_sprite.texture = tex
			_sprite.hframes = HFRAMES
			_sprite.frame = 0
			var fw: float = maxf(float(tex.get_width()) / float(HFRAMES), 1.0)
			var fh: float = maxf(float(tex.get_height()), 1.0)
			_sprite.scale = Vector2(seam_width / fw, seam_height / fh)
			_has_tex = true
	_sprite.visible = _has_tex
	add_child(_sprite)


func _draw() -> void:
	var half_w: float = seam_width * 0.5
	var half_h: float = seam_height * 0.5
	if not _has_tex:
		if _breached:
			draw_rect(Rect2(Vector2(-half_w, -half_h), Vector2(16.0, seam_height)), COL_EARTH)
			draw_rect(Rect2(Vector2(half_w - 16.0, -half_h), Vector2(16.0, seam_height)), COL_EARTH)
		else:
			draw_rect(Rect2(Vector2(-half_w, -half_h), Vector2(seam_width, seam_height)), COL_EARTH)
			draw_rect(Rect2(Vector2(-half_w, -half_h), Vector2(seam_width, 3.0)), COL_RIM)
			# Jagged fracture line
			draw_line(Vector2(-half_w * 0.55, -half_h + 4.0), Vector2(-6.0, 2.0), COL_CRACK, 2.0)
			draw_line(Vector2(-6.0, 2.0), Vector2(half_w * 0.45, half_h - 4.0), COL_CRACK, 2.0)
			if _mole_near:
				draw_rect(Rect2(Vector2(-half_w, -half_h), Vector2(seam_width, 2.0)), Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, 0.72))
	elif _mole_near and not _breached:
		draw_rect(Rect2(Vector2(-half_w, -half_h), Vector2(seam_width, 2.0)), Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, 0.65))


func _find_active_mole_candidate() -> Node2D:
	var idx: int = _overlapping_players.size() - 1
	while idx >= 0:
		var body: Node2D = _overlapping_players[idx]
		if not is_instance_valid(body):
			_overlapping_players.remove_at(idx)
			idx -= 1
			continue
		if _is_player_mole(body):
			return body
		idx -= 1

	var rp: Node2D = _find_room_player()
	if rp != null and _is_player_mole(rp):
		var dx: float = absf(rp.global_position.x - global_position.x)
		var dy: float = absf(rp.global_position.y - global_position.y)
		if dx <= seam_width * 0.65 and dy <= 56.0:
			return rp
	return null


func _is_player_mole(node: Node) -> bool:
	if node == null or not node.has_method(&"get_active_form"):
		return false
	return StringName(node.call(&"get_active_form")) == &"mole"


func _is_player_burrowing(node: Node) -> bool:
	if node == null:
		return false
	if node.has_method(&"is_mole_burrowing") and bool(node.call(&"is_mole_burrowing")):
		return true
	if node.has_method(&"get_shapeshift_controller"):
		var sc: Node = node.call(&"get_shapeshift_controller") as Node
		if sc != null and sc.has_method(&"is_mole_burrowing"):
			return bool(sc.call(&"is_mole_burrowing"))
	return false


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


func _on_sensor_body_entered(body: Node2D) -> void:
	if body is PlayerFSM or body.has_method(&"get_active_form"):
		if not _overlapping_players.has(body):
			_overlapping_players.append(body)


func _on_sensor_body_exited(body: Node2D) -> void:
	_overlapping_players.erase(body)
