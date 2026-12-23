class_name PerceptionSecret
extends Node2D
## Subtle world marker perceived while shapeshifted (roach cracks, bat sound
## objects, mole buried caches, rat food trails).
## Contains zero flora tags or textures for clinical-room safety (e.g., P11).
## Strict GDScript 2.0 static typing, zero coroutines.

const COL_SUBTLE_MARK: Color = Color("#170A0F")
const COL_RESONANCE_LIGHT: Color = Color("#38F5FF")
const COL_RESONANCE_BLOOD: Color = Color("#A63434")

@export var secret_kind: StringName = &"secret_crack"
@export var hint_label: String = ""

var _resonating: bool = false
var _pulse_phase: float = 0.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if secret_kind != &"":
		add_to_group(secret_kind)
	queue_redraw()


func _process(delta: float) -> void:
	var match_form: StringName = _get_matching_form(secret_kind)
	var should_resonate: bool = false
	if match_form != &"":
		var p: Node = _find_room_player()
		if p != null and p.has_method(&"get_active_form"):
			should_resonate = StringName(p.call(&"get_active_form")) == match_form
	if should_resonate:
		_resonating = true
		_pulse_phase = fmod(_pulse_phase + delta * 4.2, TAU)
		queue_redraw()
	elif _resonating:
		_resonating = false
		_pulse_phase = 0.0
		queue_redraw()


func _draw() -> void:
	var mark: Color = Color(COL_SUBTLE_MARK.r, COL_SUBTLE_MARK.g, COL_SUBTLE_MARK.b, 0.55)
	match secret_kind:
		&"secret_crack":
			draw_line(Vector2(-3.0, -4.0), Vector2(0.0, 0.0), mark, 1.0)
			draw_line(Vector2(0.0, 0.0), Vector2(2.0, 4.0), mark, 1.0)
		&"buried_secret":
			draw_rect(Rect2(Vector2(-3.0, -1.0), Vector2(6.0, 2.0)), mark)
		&"food_trail":
			draw_rect(Rect2(Vector2(-1.0, -1.0), Vector2(2.0, 2.0)), mark)
		_:
			pass

	if not _resonating:
		return

	var pulse: float = 0.5 + 0.5 * sin(_pulse_phase)
	var base_col: Color = COL_RESONANCE_BLOOD if secret_kind == &"food_trail" else COL_RESONANCE_LIGHT
	var sigil_col: Color = Color(base_col.r, base_col.g, base_col.b, lerpf(0.42, 0.94, pulse))
	var r: float = roundf(lerpf(10.0, 15.0, pulse))
	match secret_kind:
		&"secret_crack":
			var arm: float = 4.0
			draw_line(Vector2(-r, -r), Vector2(-r + arm, -r), sigil_col, 2.0)
			draw_line(Vector2(-r, -r), Vector2(-r, -r + arm), sigil_col, 2.0)
			draw_line(Vector2(r, -r), Vector2(r - arm, -r), sigil_col, 2.0)
			draw_line(Vector2(r, -r), Vector2(r, -r + arm), sigil_col, 2.0)
			draw_line(Vector2(-r, r), Vector2(-r + arm, r), sigil_col, 2.0)
			draw_line(Vector2(-r, r), Vector2(-r, r - arm), sigil_col, 2.0)
			draw_line(Vector2(r, r), Vector2(r - arm, r), sigil_col, 2.0)
			draw_line(Vector2(r, r), Vector2(r, r - arm), sigil_col, 2.0)
		&"buried_secret":
			var pts: PackedVector2Array = PackedVector2Array([
				Vector2(0.0, -r),
				Vector2(r, 0.0),
				Vector2(0.0, r),
				Vector2(-r, 0.0),
				Vector2(0.0, -r),
			])
			draw_polyline(pts, sigil_col, 2.0)
			draw_rect(Rect2(Vector2(-2.0, -2.0), Vector2(4.0, 4.0)), sigil_col)
		&"food_trail":
			draw_arc(Vector2.ZERO, r, 0.0, TAU, 12, sigil_col, 2.0)
			draw_rect(Rect2(Vector2(-2.0, -2.0), Vector2(4.0, 4.0)), sigil_col)
		&"sound_object":
			draw_arc(Vector2.ZERO, r, 0.0, TAU, 16, sigil_col, 2.0)
			draw_arc(Vector2.ZERO, maxf(r - 5.0, 3.0), 0.0, TAU, 12, sigil_col, 1.0)
		_:
			draw_rect(Rect2(Vector2(-2.0, -2.0), Vector2(4.0, 4.0)), sigil_col)


func get_hint_label() -> String:
	return hint_label


func _get_matching_form(kind: StringName) -> StringName:
	match kind:
		&"secret_crack":
			return &"roach"
		&"sound_object":
			return &"bat"
		&"buried_secret":
			return &"mole"
		&"food_trail":
			return &"rat"
		_:
			return &""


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
