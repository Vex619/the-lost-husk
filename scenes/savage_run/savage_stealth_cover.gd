class_name SavageStealthCover
extends Area2D
## Sculpted gothic bunker cover alcove for Savage Run stealth-cover dodging.
## Standing or crouching inside masks the player from overhead laser sweeps
## and dampens Light Stalker detection, surfacing a crisp STEALTH cue.
##
## Strictly typed GDScript 2.0, zero coroutines.

const COL_STONE := Color("#080B0C")
const COL_RIM := Color("#32423B")
const COL_STEALTH_GLOW := Color("#39FF14")

@export var cover_size: Vector2 = Vector2(96.0, 96.0)

var _player_inside: PlayerFSM = null
var _pulse: float = 0.0
var _label: Label = null


func _ready() -> void:
	monitoring = true
	monitorable = false
	z_index = 1
	add_to_group(&"savage_stealth_cover")
	_ensure_collider()
	_build_label()
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	queue_redraw()


func _exit_tree() -> void:
	if _player_inside != null and is_instance_valid(_player_inside):
		_set_player_hidden(_player_inside, false)


func _physics_process(delta: float) -> void:
	_pulse = fmod(_pulse + delta * 4.0, TAU)
	if _player_inside != null and is_instance_valid(_player_inside):
		_set_player_hidden(_player_inside, true)
		queue_redraw()


func _set_player_hidden(p: PlayerFSM, hidden: bool) -> void:
	p.set_meta(&"savage_stealth_hidden", hidden)
	if p.animated_sprite != null:
		p.animated_sprite.modulate.a = 0.56 if hidden else 1.0
	if _label != null:
		_label.visible = hidden


func _ensure_collider() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D:
			return
	var cs := CollisionShape2D.new()
	cs.name = &"CoverShape"
	var rect := RectangleShape2D.new()
	rect.size = cover_size
	cs.shape = rect
	add_child(cs)


func _build_label() -> void:
	_label = Label.new()
	_label.name = &"StealthLabel"
	_label.text = "HIDDEN"
	_label.position = Vector2(-50.0, -cover_size.y * 0.5 - 24.0)
	_label.custom_minimum_size = Vector2(100.0, 18.0)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override(&"font_size", 11)
	_label.add_theme_color_override(&"font_color", COL_STEALTH_GLOW)
	_label.add_theme_color_override(&"font_outline_color", Color("#030404"))
	_label.add_theme_constant_override(&"outline_size", 3)
	_label.visible = false
	add_child(_label)


func _draw() -> void:
	var hw: float = cover_size.x * 0.5
	var hh: float = cover_size.y * 0.5
	# Chiseled gothic pillar silhouette (non-rectangular notched arch)
	var poly := PackedVector2Array([
		Vector2(-hw, hh),
		Vector2(-hw + 4.0, -hh + 14.0),
		Vector2(-hw + 16.0, -hh),
		Vector2(hw - 16.0, -hh),
		Vector2(hw - 4.0, -hh + 14.0),
		Vector2(hw, hh),
	])
	draw_colored_polygon(poly, Color(COL_STONE.r, COL_STONE.g, COL_STONE.b, 0.88))
	var rim_col: Color = COL_STEALTH_GLOW if _player_inside != null else COL_RIM
	var rim_a: float = (0.55 + 0.25 * sin(_pulse)) if _player_inside != null else 0.72
	draw_polyline(PackedVector2Array([poly[0], poly[1], poly[2], poly[3], poly[4], poly[5]]), Color(rim_col.r, rim_col.g, rim_col.b, rim_a), 2.0)


func _on_body_entered(body: Node2D) -> void:
	if body is PlayerFSM:
		_player_inside = body as PlayerFSM
		_set_player_hidden(_player_inside, true)
		queue_redraw()


func _on_body_exited(body: Node2D) -> void:
	if body == _player_inside:
		_set_player_hidden(_player_inside, false)
		_player_inside = null
		queue_redraw()
