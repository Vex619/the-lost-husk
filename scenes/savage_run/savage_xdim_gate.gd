class_name SavageXDimGate
extends StaticBody2D
## Forced Light -> X-Dimension phase-shift gate for Savage Run.
## Solid while Light > 0 (x_dim_active == false); phases open cleanly when
## GameState.x_dim_active == true. Includes a Phase Rift Conduit child trigger
## that drains player Light to 0 when touched or struck so the shift is always accessible.
##
## Strictly typed GDScript 2.0, zero coroutines.

const COL_MONOLITH := Color("#0B0E11")
const COL_LOCKED_RIM := Color("#A63434")
const COL_XDIM_RIM := Color("#39FF14")

@export var gate_size: Vector2 = Vector2(44.0, 220.0)
@export var conduit_offset: Vector2 = Vector2(-150.0, 48.0)

var _collider: CollisionShape2D = null
var _conduit_area: Area2D = null
var _hint_lbl: Label = null
var _phase_open: bool = false
var _pulse: float = 0.0


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	add_to_group(&"savage_xdim_gate")
	_ensure_collider()
	_build_conduit()
	_build_hint()
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_signal(&"x_dim_state_changed"):
		if not gs.is_connected(&"x_dim_state_changed", _on_xdim_changed):
			gs.connect(&"x_dim_state_changed", _on_xdim_changed)
	_sync_gate_state()


func _exit_tree() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_signal(&"x_dim_state_changed") and gs.is_connected(&"x_dim_state_changed", _on_xdim_changed):
		gs.disconnect(&"x_dim_state_changed", _on_xdim_changed)


func _process(delta: float) -> void:
	_pulse = fmod(_pulse + delta * 5.0, TAU)
	queue_redraw()


func is_phased_open() -> bool:
	return _phase_open


func trigger_phase_shift(player: PlayerFSM) -> void:
	if player == null or player.current_state == PlayerFSM.State.DEATH:
		return
	if player.sanity > 0.0:
		player.set_sanity(0.0)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"set_x_dim_active"):
		gs.call(&"set_x_dim_active", true)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", &"hyperglitch_tear", -5.0, 0.03)
	_sync_gate_state()


func _on_xdim_changed(_active: bool) -> void:
	_sync_gate_state()


func _sync_gate_state() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	_phase_open = gs != null and bool(gs.get(&"x_dim_active"))
	if _collider != null:
		_collider.set_deferred(&"disabled", _phase_open)
	if _hint_lbl != null:
		_hint_lbl.text = "X-DIM PHASED // PASS" if _phase_open else "TOUCH RIFT -> X-DIM TO OPEN"
		_hint_lbl.add_theme_color_override(&"font_color", COL_XDIM_RIM if _phase_open else Color("#E6ECE8"))
	queue_redraw()


func _ensure_collider() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D:
			_collider = child as CollisionShape2D
			return
	_collider = CollisionShape2D.new()
	_collider.name = &"GateCollider"
	var rect := RectangleShape2D.new()
	rect.size = gate_size
	_collider.shape = rect
	add_child(_collider)


func _build_conduit() -> void:
	_conduit_area = Area2D.new()
	_conduit_area.name = &"PhaseRiftConduit"
	_conduit_area.position = conduit_offset
	_conduit_area.monitoring = true
	_conduit_area.monitorable = true
	var cs := CollisionShape2D.new()
	var circ := CircleShape2D.new()
	circ.radius = 34.0
	cs.shape = circ
	_conduit_area.add_child(cs)
	_conduit_area.body_entered.connect(_on_conduit_body_entered)
	_conduit_area.area_entered.connect(_on_conduit_area_entered)
	add_child(_conduit_area)


func _build_hint() -> void:
	_hint_lbl = Label.new()
	_hint_lbl.name = &"PhaseHint"
	_hint_lbl.position = Vector2(conduit_offset.x - 130.0, conduit_offset.y - 68.0)
	_hint_lbl.custom_minimum_size = Vector2(260.0, 20.0)
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.add_theme_font_size_override(&"font_size", 11)
	_hint_lbl.add_theme_color_override(&"font_outline_color", Color("#030404"))
	_hint_lbl.add_theme_constant_override(&"outline_size", 3)
	add_child(_hint_lbl)


func _on_conduit_body_entered(body: Node2D) -> void:
	if body is PlayerFSM:
		trigger_phase_shift(body as PlayerFSM)


func _on_conduit_area_entered(area: Area2D) -> void:
	if area is MeleeSlash:
		var slash: MeleeSlash = area as MeleeSlash
		if slash.source_player != null:
			trigger_phase_shift(slash.source_player)


func _draw() -> void:
	var hw: float = gate_size.x * 0.5
	var hh: float = gate_size.y * 0.5
	var pts := PackedVector2Array([
		Vector2(-hw, -hh),
		Vector2(hw, -hh + 10.0),
		Vector2(hw, hh),
		Vector2(-hw, hh - 8.0),
	])
	if _phase_open:
		draw_colored_polygon(pts, Color(0.08, 0.12, 0.09, 0.16))
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(COL_XDIM_RIM.r, COL_XDIM_RIM.g, COL_XDIM_RIM.b, 0.55), 2.0)
	else:
		draw_colored_polygon(pts, COL_MONOLITH)
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), COL_LOCKED_RIM, 2.5)
		for y_off: float in [-hh * 0.55, 0.0, hh * 0.55]:
			draw_line(Vector2(-hw + 4.0, y_off), Vector2(hw - 4.0, y_off), COL_LOCKED_RIM, 2.0)

	# Draw Phase Rift Conduit crystal
	var c_col: Color = COL_XDIM_RIM if _phase_open else Color("#E6ECE8")
	var r: float = 20.0 + 4.0 * sin(_pulse)
	draw_circle(conduit_offset, r + 8.0, Color(c_col.r, c_col.g, c_col.b, 0.14))
	var diamond := PackedVector2Array([
		conduit_offset + Vector2(0.0, -r),
		conduit_offset + Vector2(r * 0.72, 0.0),
		conduit_offset + Vector2(0.0, r),
		conduit_offset + Vector2(-r * 0.72, 0.0),
	])
	draw_colored_polygon(diamond, Color(0.04, 0.05, 0.05, 0.94))
	draw_polyline(PackedVector2Array([diamond[0], diamond[1], diamond[2], diamond[3], diamond[0]]), c_col, 2.5)
	draw_circle(conduit_offset, 5.0, c_col)
