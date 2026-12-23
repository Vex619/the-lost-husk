class_name PebbleSupplyBox
extends Area2D
## Guarded pebble supply crate (grants/tops up limited pebbles for Chaos Shoebill).
## Strict GDScript 2.0 static typing, zero coroutines, sprite-based crate art.

const CRATE_TEX_PATH: String = "res://assets/art/ch01/vfx/pebble_crate_sheet.png"
const CRATE_HFRAMES: int = 2

@export var pebble_grant: int = 8
@export var box_id: String = "p10_pebble_box"

var _player_inside: PlayerFSM = null
var _prompt: Label = null
var _crate_sprite: Sprite2D = null
var _has_tex: bool = false
var _is_empty: bool = false


func _ready() -> void:
	monitoring = true
	monitorable = true
	z_index = -1

	var shape_node := CollisionShape2D.new()
	shape_node.name = &"CollisionShape2D"
	var rect := RectangleShape2D.new()
	rect.size = Vector2(72.0, 56.0)
	shape_node.shape = rect
	shape_node.position = Vector2(0.0, -28.0)
	add_child(shape_node)

	_build_visuals()
	_refresh_visual()

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _process(_delta: float) -> void:
	if _player_inside != null and InputMap.has_action(&"consume") and Input.is_action_just_pressed(&"consume"):
		collect_now(_player_inside)


func collect_now(_player: PlayerFSM = null) -> int:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method(&"collect_pebble_box"):
		return 0
	var gained: int = int(gs.call(&"collect_pebble_box", pebble_grant))
	if gained > 0:
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null and ad.has_method(&"play_sfx"):
			ad.call(&"play_sfx", &"pickup_vial_clink", -6.0, 0.04)
		var room: Node = get_parent()
		if room != null and room.has_method(&"show_toast"):
			var total: int = int(gs.get(&"pebbles"))
			room.call(&"show_toast", "PEBBLES RECOVERED (%d) -- RIGHT CLICK TO THROW" % total, 3.8)
	_refresh_visual()
	return gained


func _on_body_entered(body: Node2D) -> void:
	if not (body is PlayerFSM):
		return
	_player_inside = body as PlayerFSM
	collect_now(_player_inside)


func _on_body_exited(body: Node2D) -> void:
	if body == _player_inside:
		_player_inside = null


func _build_visuals() -> void:
	_crate_sprite = Sprite2D.new()
	_crate_sprite.name = &"CrateSprite"
	_crate_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_crate_sprite.position = Vector2(0.0, -32.0)
	if ResourceLoader.exists(CRATE_TEX_PATH):
		var tex: Texture2D = load(CRATE_TEX_PATH) as Texture2D
		if tex != null:
			_crate_sprite.texture = tex
			_crate_sprite.hframes = CRATE_HFRAMES
			_crate_sprite.frame = 0
			_has_tex = true
	add_child(_crate_sprite)

	_prompt = Label.new()
	_prompt.name = &"Prompt"
	_prompt.offset_left = -70.0
	_prompt.offset_right = 70.0
	_prompt.offset_top = -76.0
	_prompt.offset_bottom = -52.0
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.add_theme_font_size_override(&"font_size", 12)
	_prompt.add_theme_color_override(&"font_color", Color("#7D857B"))
	_prompt.add_theme_color_override(&"font_outline_color", Color("#040305"))
	_prompt.add_theme_constant_override(&"outline_size", 3)
	_prompt.text = "PEBBLES"
	add_child(_prompt)


func _refresh_visual() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	var taken: bool = gs != null and bool(gs.get(&"pebble_box_collected")) and int(gs.get(&"pebbles")) >= pebble_grant
	_is_empty = taken
	if _crate_sprite != null and _has_tex:
		_crate_sprite.frame = 1 if taken else 0
	if _prompt != null:
		_prompt.text = "" if taken else "PEBBLES"
	queue_redraw()


func _draw() -> void:
	if _has_tex:
		return
	draw_rect(Rect2(Vector2(-30.0, -44.0), Vector2(60.0, 44.0)), Color("#040305"))
	draw_rect(Rect2(Vector2(-26.0, -40.0), Vector2(52.0, 36.0)), Color("#170A0F"))
	if not _is_empty:
		draw_rect(Rect2(Vector2(-14.0, -42.0), Vector2(8.0, 4.0)), Color("#7D857B"))
		draw_rect(Rect2(Vector2(6.0, -42.0), Vector2(8.0, 4.0)), Color("#7D857B"))
