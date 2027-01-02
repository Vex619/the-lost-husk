class_name SavageExtractionGate
extends Area2D
## Sector 5 post-Bird Boss extraction slam beacon.
## Remains dormant while HollowShoebillBoss is alive; ignites in #39FF14 toxic-green
## on boss defeat and completes Savage Run immediately on contact.
##
## Strictly typed GDScript 2.0, zero coroutines.

const COL_TOXIC := Color("#39FF14")
const COL_LOCKED := Color("#7D857B")

@export var required_boss_flag: StringName = &"r12_boss_dead"

var _active: bool = false
var _triggered: bool = false
var _pulse: float = 0.0
var _label: Label = null


func _ready() -> void:
	monitoring = true
	monitorable = false
	z_index = 3
	add_to_group(&"savage_extraction_gate")
	_ensure_collider()
	_build_label()
	body_entered.connect(_on_body_entered)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_signal(&"flag_changed"):
		if not gs.is_connected(&"flag_changed", _on_flag_changed):
			gs.connect(&"flag_changed", _on_flag_changed)
	_sync_state()


func _exit_tree() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_signal(&"flag_changed") and gs.is_connected(&"flag_changed", _on_flag_changed):
		gs.disconnect(&"flag_changed", _on_flag_changed)


func _physics_process(delta: float) -> void:
	_pulse = fmod(_pulse + delta * 6.0, TAU)
	if not _active:
		_sync_state()
	elif not _triggered:
		for body: Node2D in get_overlapping_bodies():
			if body is PlayerFSM:
				_trigger_extraction()
				return
	queue_redraw()


func _on_flag_changed(flag: StringName, _val: bool) -> void:
	if flag == required_boss_flag:
		_sync_state()


func _sync_state() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	var unlocked: bool = required_boss_flag.is_empty() or (gs != null and bool(gs.call(&"has_flag", required_boss_flag)))
	_active = unlocked
	if _label != null:
		_label.text = "EXTRACT // SLAM IN" if _active else "SEALED — DEFEAT SHOEBILL"
		_label.add_theme_color_override(&"font_color", COL_TOXIC if _active else COL_LOCKED)


func _on_body_entered(body: Node2D) -> void:
	if _active and not _triggered and body is PlayerFSM:
		_trigger_extraction()


func _trigger_extraction() -> void:
	if _triggered:
		return
	_triggered = true
	var mgr: SavageRunManager = SavageRunManager.get_existing(get_tree())
	if mgr != null:
		mgr.complete_run()


func _ensure_collider() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D:
			return
	var cs := CollisionShape2D.new()
	cs.name = &"ExtractShape"
	var rect := RectangleShape2D.new()
	rect.size = Vector2(72.0, 150.0)
	cs.shape = rect
	add_child(cs)


func _build_label() -> void:
	_label = Label.new()
	_label.name = &"ExtractLabel"
	_label.position = Vector2(-120.0, -110.0)
	_label.custom_minimum_size = Vector2(240.0, 22.0)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override(&"font_size", 12)
	_label.add_theme_color_override(&"font_outline_color", Color("#030404"))
	_label.add_theme_constant_override(&"outline_size", 3)
	add_child(_label)


func _draw() -> void:
	var c: Color = COL_TOXIC if _active else COL_LOCKED
	var a: float = (0.55 + 0.35 * sin(_pulse)) if _active else 0.25
	if _active:
		draw_rect(Rect2(Vector2(-24.0, -280.0), Vector2(48.0, 355.0)), Color(c.r, c.g, c.b, 0.14))
		draw_rect(Rect2(Vector2(-6.0, -280.0), Vector2(12.0, 355.0)), Color(c.r, c.g, c.b, 0.52 * a))
	var frame := PackedVector2Array([
		Vector2(-32.0, 75.0),
		Vector2(-26.0, -75.0),
		Vector2(26.0, -75.0),
		Vector2(32.0, 75.0),
	])
	draw_polyline(frame, Color(c.r, c.g, c.b, a), 3.0)
