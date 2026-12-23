class_name RoachCrawlVent
extends Node2D
## Narrow bulkhead crawl vent admitting Roach Form while blocking standing players.
## Origin (0, 0) is the center of the vent box; y = +vent_height * 0.5 rests on floor.
## Strict GDScript 2.0 static typing, zero coroutines.

const TEX_GRATE_PATH: String = "res://assets/art/ch01/metroidvania/roach_vent_grate.png"
const ROOF_THICKNESS: float = 20.0
const LIP_THICKNESS: float = 24.0
const BACK_WALL_THICKNESS: float = 20.0
const COL_VOID: Color = Color("#040305")
const COL_SLAT: Color = Color("#170A0F")
const COL_STEEL: Color = Color("#46454B")
const COL_RIM: Color = Color("#7D857B")
const COL_LIGHT: Color = Color("#38F5FF")

@export var vent_width: float = 180.0
@export var vent_height: float = 112.0
@export var crawl_clearance: float = 42.0
@export var open_left: bool = true
@export var open_right: bool = false
@export var vent_id: StringName = &""
@export var shortcut_flag: StringName = &""

var _solid_body: StaticBody2D = null
var _grate_sprite: Sprite2D = null
var _has_tex: bool = false
var _roach_active: bool = false
var _pulse_phase: float = 0.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_to_group(&"secret_crack")
	add_to_group(&"mv_roach_vent")
	_build_colliders()
	_build_visual()
	queue_redraw()


func _process(delta: float) -> void:
	var is_roach: bool = _is_room_player_roach()
	if is_roach:
		_roach_active = true
		_pulse_phase = fmod(_pulse_phase + delta * 3.4, TAU)
		queue_redraw()
	elif _roach_active:
		_roach_active = false
		queue_redraw()


func get_crawl_clearance() -> float:
	return crawl_clearance


func can_player_enter(player: Node) -> bool:
	if player == null or not player.has_method(&"get_active_form"):
		return false
	return StringName(player.call(&"get_active_form")) == &"roach"


func _build_colliders() -> void:
	var existing: Node = get_node_or_null("VentSolid")
	if existing is StaticBody2D:
		_solid_body = existing as StaticBody2D
		return
	_solid_body = StaticBody2D.new()
	_solid_body.name = &"VentSolid"
	_solid_body.collision_layer = 1
	_solid_body.collision_mask = 0
	add_child(_solid_body)

	var half_w: float = vent_width * 0.5
	var half_h: float = vent_height * 0.5

	# Top roof slab
	_add_box_shape(
		&"RoofShape",
		Vector2(0.0, -half_h + ROOF_THICKNESS * 0.5),
		Vector2(vent_width, ROOF_THICKNESS)
	)

	var lip_top: float = -half_h + ROOF_THICKNESS
	var lip_bottom: float = half_h - crawl_clearance
	var lip_h: float = maxf(lip_bottom - lip_top, 4.0)
	var lip_cy: float = lip_top + lip_h * 0.5

	# Left side: hanging bulkhead lip if open, full-height wall if closed
	if open_left:
		_add_box_shape(
			&"LeftLipShape",
			Vector2(-half_w + LIP_THICKNESS * 0.5, lip_cy),
			Vector2(LIP_THICKNESS, lip_h)
		)
	else:
		_add_box_shape(
			&"LeftWallShape",
			Vector2(-half_w + BACK_WALL_THICKNESS * 0.5, 0.0),
			Vector2(BACK_WALL_THICKNESS, vent_height)
		)

	# Right side: hanging bulkhead lip if open, full-height wall if closed
	if open_right:
		_add_box_shape(
			&"RightLipShape",
			Vector2(half_w - LIP_THICKNESS * 0.5, lip_cy),
			Vector2(LIP_THICKNESS, lip_h)
		)
	else:
		_add_box_shape(
			&"RightWallShape",
			Vector2(half_w - BACK_WALL_THICKNESS * 0.5, 0.0),
			Vector2(BACK_WALL_THICKNESS, vent_height)
		)


func _add_box_shape(shape_name: StringName, center: Vector2, sz: Vector2) -> void:
	if _solid_body == null:
		return
	var cs: CollisionShape2D = CollisionShape2D.new()
	cs.name = shape_name
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = sz
	cs.shape = rect
	cs.position = center
	_solid_body.add_child(cs)


func _build_visual() -> void:
	_grate_sprite = Sprite2D.new()
	_grate_sprite.name = &"GrateSprite"
	_grate_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_grate_sprite.z_index = 1
	if ResourceLoader.exists(TEX_GRATE_PATH):
		var tex: Texture2D = load(TEX_GRATE_PATH) as Texture2D
		if tex != null:
			_grate_sprite.texture = tex
			var tw: float = maxf(float(tex.get_width()), 1.0)
			var th: float = maxf(float(tex.get_height()), 1.0)
			_grate_sprite.scale = Vector2(vent_width / tw, vent_height / th)
			_has_tex = true
	_grate_sprite.visible = _has_tex
	add_child(_grate_sprite)


func _draw() -> void:
	var half_w: float = vent_width * 0.5
	var half_h: float = vent_height * 0.5
	var body_rect: Rect2 = Rect2(Vector2(-half_w, -half_h), Vector2(vent_width, vent_height))

	# Recessed dark interior always rendered behind grate sprite
	draw_rect(body_rect, COL_VOID)
	var slat_y: float = -half_h + ROOF_THICKNESS + 4.0
	var max_slat_y: float = half_h - crawl_clearance - 2.0
	while slat_y < max_slat_y:
		draw_rect(Rect2(Vector2(-half_w + 4.0, roundf(slat_y)), Vector2(vent_width - 8.0, 3.0)), COL_SLAT)
		slat_y += 10.0

	if not _has_tex:
		# Crisp pixel-retro bulkhead fallback when texture is not yet imported
		draw_rect(Rect2(Vector2(-half_w, -half_h), Vector2(vent_width, ROOF_THICKNESS)), COL_STEEL)
		draw_rect(Rect2(Vector2(-half_w, -half_h), Vector2(vent_width, 3.0)), COL_RIM)
		var lip_top: float = -half_h + ROOF_THICKNESS
		var lip_bottom: float = half_h - crawl_clearance
		var lip_h: float = maxf(lip_bottom - lip_top, 4.0)
		if open_left:
			draw_rect(Rect2(Vector2(-half_w, lip_top), Vector2(LIP_THICKNESS, lip_h)), COL_STEEL)
			draw_rect(Rect2(Vector2(-half_w, lip_bottom - 3.0), Vector2(LIP_THICKNESS, 3.0)), COL_RIM)
		else:
			draw_rect(Rect2(Vector2(-half_w, -half_h), Vector2(BACK_WALL_THICKNESS, vent_height)), COL_STEEL)
		if open_right:
			draw_rect(Rect2(Vector2(half_w - LIP_THICKNESS, lip_top), Vector2(LIP_THICKNESS, lip_h)), COL_STEEL)
			draw_rect(Rect2(Vector2(half_w - LIP_THICKNESS, lip_bottom - 3.0), Vector2(LIP_THICKNESS, 3.0)), COL_RIM)
		else:
			draw_rect(Rect2(Vector2(half_w - BACK_WALL_THICKNESS, -half_h), Vector2(BACK_WALL_THICKNESS, vent_height)), COL_STEEL)
		# Vertical grate bars over opening
		var bx: float = -half_w + 30.0
		while bx < half_w - 28.0:
			draw_rect(Rect2(Vector2(roundf(bx), lip_top), Vector2(3.0, lip_h)), COL_SLAT)
			bx += 18.0

	# Crawl gap resonance accent when Roach Form is active
	if _roach_active:
		var pulse_a: float = 0.45 + 0.35 * sin(_pulse_phase)
		var glow: Color = Color(COL_LIGHT.r, COL_LIGHT.g, COL_LIGHT.b, pulse_a)
		var gap_top: float = half_h - crawl_clearance
		if open_left:
			draw_rect(Rect2(Vector2(-half_w, gap_top), Vector2(4.0, crawl_clearance)), glow)
			draw_rect(Rect2(Vector2(-half_w, gap_top - 2.0), Vector2(LIP_THICKNESS, 2.0)), glow)
		if open_right:
			draw_rect(Rect2(Vector2(half_w - 4.0, gap_top), Vector2(4.0, crawl_clearance)), glow)
			draw_rect(Rect2(Vector2(half_w - LIP_THICKNESS, gap_top - 2.0), Vector2(LIP_THICKNESS, 2.0)), glow)


func _is_room_player_roach() -> bool:
	var p: Node = _find_room_player()
	return can_player_enter(p)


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
