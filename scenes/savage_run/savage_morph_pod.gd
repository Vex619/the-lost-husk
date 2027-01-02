class_name SavageMorphPod
extends Node2D
## Anti-softlock Consume-and-Wear specimen pod for Savage Run.
## Instances a real Chapter 01 morph creature (roach / bat / mole / rat) into the
## parent room, and automatically replenishes a fresh specimen if the previous
## one is consumed and the player's morph timer expires or gets overwritten.
##
## Strictly typed GDScript 2.0, zero coroutines.

const FORM_SCENES: Dictionary[StringName, String] = {
	&"roach": "res://scenes/enemies/roach.tscn",
	&"bat": "res://scenes/enemies/bat.tscn",
	&"mole": "res://scenes/enemies/mole.tscn",
	&"rat": "res://scenes/enemies/regular_rat.tscn",
}

const RESPAWN_DELAY_SEC: float = 2.5

@export var form_type: StringName = &"roach"
@export var spawn_offset: Vector2 = Vector2(0.0, 0.0)

var _spawned_creature: Node2D = null
var _respawn_timer: float = -1.0
var _pulse: float = 0.0
var _hint_lbl: Label = null


func _ready() -> void:
	z_index = -1
	add_to_group(&"savage_morph_pod")
	_build_hint()
	call_deferred(&"_spawn_specimen")


func _process(delta: float) -> void:
	_pulse = fmod(_pulse + delta * 3.5, TAU)
	queue_redraw()

	if _spawned_creature != null and is_instance_valid(_spawned_creature):
		_respawn_timer = -1.0
		return

	if _respawn_timer < 0.0:
		_respawn_timer = RESPAWN_DELAY_SEC
	else:
		_respawn_timer -= delta
		if _respawn_timer <= 0.0:
			_respawn_timer = -1.0
			_spawn_specimen()


func get_spawned_creature() -> Node2D:
	return _spawned_creature


func _spawn_specimen() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var scene_path: String = String(FORM_SCENES.get(form_type, ""))
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		return
	var packed: PackedScene = load(scene_path) as PackedScene
	if packed == null:
		return
	var inst: Node2D = packed.instantiate() as Node2D
	if inst == null:
		return
	inst.position = position + spawn_offset
	if inst.get(&"max_health") != null:
		inst.set(&"max_health", 25.0)
		inst.set(&"health", 25.0)
	room.add_child(inst)
	_spawned_creature = inst


func _build_hint() -> void:
	_hint_lbl = Label.new()
	_hint_lbl.name = &"PodLabel"
	_hint_lbl.text = "%s POD" % String(form_type).to_upper()
	_hint_lbl.position = Vector2(-56.0, -56.0)
	_hint_lbl.custom_minimum_size = Vector2(112.0, 18.0)
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.add_theme_font_size_override(&"font_size", 10)
	_hint_lbl.add_theme_color_override(&"font_color", Color("#39FF14"))
	_hint_lbl.add_theme_color_override(&"font_outline_color", Color("#030404"))
	_hint_lbl.add_theme_constant_override(&"outline_size", 3)
	add_child(_hint_lbl)


func _draw() -> void:
	var col_ring: Color = Color(0.224, 1.0, 0.078, 0.55 + 0.25 * sin(_pulse))
	var plinth := PackedVector2Array([
		Vector2(-24.0, 0.0),
		Vector2(-18.0, -14.0),
		Vector2(18.0, -14.0),
		Vector2(24.0, 0.0),
	])
	draw_colored_polygon(plinth, Color("#0C100E"))
	draw_polyline(PackedVector2Array([plinth[0], plinth[1], plinth[2], plinth[3]]), col_ring, 2.0)
	draw_circle(Vector2(0.0, -24.0), 8.0, Color(0.224, 1.0, 0.078, 0.22))
