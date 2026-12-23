class_name GearSwitch
extends Area2D
## Jagged stone-and-bronze gear wheel choked in #8F2424 sinew.
## Struck by ShardProjectile / MeleeSlash (or player interact), snaps 45 deg,
## severs sinew visual, and lights #3AFF9C core.

signal activated

const STEP_ANGLE_RAD: float = PI * 0.25

@export var switch_flag: StringName = &""
@export var required_flag: StringName = &""
@export var require_all_seals: bool = false
@export var group_flag_list: PackedStringArray = PackedStringArray()
@export var unlock_flag: StringName = &""
@export var trigger_by_shard: bool = true
@export var trigger_by_player: bool = false
@export var locked_prompt: String = ""
@export var unlocked_prompt: String = ""
@export var dialogue_graph_id: String = ""
@export var interact_hint: String = "[E] READ RECORD"

var is_active: bool = false
var _target_rotation: float = 0.0
var _player_inside: bool = false
var _hint_label: Label = null

@onready var _wheel: Node2D = get_node_or_null("Wheel") as Node2D
@onready var _core_poly: Polygon2D = get_node_or_null("Wheel/Core") as Polygon2D
@onready var _sinew_group: Node2D = get_node_or_null("SinewGroup") as Node2D
@onready var _chains_broken: Sprite2D = get_node_or_null("ChainsBroken") as Sprite2D
@onready var _glow_light: PointLight2D = get_node_or_null("GlowLight") as PointLight2D
@onready var _prompt: Label = get_node_or_null("Prompt") as Label


func _ready() -> void:
	monitoring = true
	area_entered.connect(_on_area_entered)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	if not switch_flag.is_empty() and GameState.has_flag(switch_flag):
		is_active = true
		_target_rotation = STEP_ANGLE_RAD
		if _wheel != null:
			_wheel.rotation = _target_rotation
	_refresh_visual()
	if _prompt != null:
		_prompt.z_index = maxi(_prompt.z_index, 5)
		_prompt.text = unlocked_prompt if is_active else ""
	_ensure_hint_label()


func _process(delta: float) -> void:
	if _wheel != null and not is_equal_approx(_wheel.rotation, _target_rotation):
		_wheel.rotation = move_toward(_wheel.rotation, _target_rotation, delta * 9.0)
	if _hint_label != null:
		var st: Node = get_node_or_null("/root/SettingsManager")
		if st != null and st.has_method(&"get_action_glyph") and interact_hint.begins_with("[E] "):
			_hint_label.text = "[%s] %s" % [String(st.call(&"get_action_glyph", &"consume")), interact_hint.substr(4)]
		_hint_label.visible = _player_inside and not dialogue_graph_id.is_empty() and not GameState.dialogue_active


func is_player_in_range() -> bool:
	return _player_inside


func open_dialogue() -> bool:
	if dialogue_graph_id.is_empty():
		return false
	var parent_node: Node = get_parent()
	if parent_node != null and parent_node.has_method(&"open_dialogue_graph"):
		return bool(parent_node.call(&"open_dialogue_graph", dialogue_graph_id))
	return false


func activate() -> void:
	if require_all_seals and not GameState.has_all_seals():
		if _prompt != null and not locked_prompt.is_empty():
			_prompt.text = locked_prompt
		return

	if not required_flag.is_empty() and not GameState.has_flag(required_flag):
		if _prompt != null and not locked_prompt.is_empty():
			_prompt.text = locked_prompt
		return

	if is_active:
		return

	is_active = true
	_target_rotation = STEP_ANGLE_RAD
	if _wheel != null:
		_wheel.rotation = _target_rotation
	if not switch_flag.is_empty():
		GameState.set_flag(switch_flag, true)

	if not unlock_flag.is_empty():
		var all_done: bool = true
		for flag_str in group_flag_list:
			if not GameState.has_flag(StringName(flag_str)):
				all_done = false
				break
		if all_done:
			GameState.set_flag(unlock_flag, true)
			var ad_slam: Node = get_node_or_null("/root/AudioDirector")
			if ad_slam != null:
				ad_slam.call(&"play_sfx", &"bulkhead_slam", -5.0, 0.03)

	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"gear_tendon_snap", -4.0, 0.04)
	_refresh_visual()
	if _prompt != null and not unlocked_prompt.is_empty():
		_prompt.text = unlocked_prompt
	activated.emit()


func _refresh_visual() -> void:
	if _sinew_group != null:
		_sinew_group.visible = not is_active
	if _chains_broken != null:
		_chains_broken.visible = is_active
	if _core_poly != null:
		_core_poly.color = Color(0.227, 1.0, 0.612, 1.0) if is_active else Color(0.106, 0.478, 0.294, 0.55)
	if _glow_light != null:
		_glow_light.enabled = is_active


func _on_area_entered(area: Area2D) -> void:
	if trigger_by_shard and (area is ShardProjectile or area is MeleeSlash):
		activate()


func _on_body_entered(body: Node2D) -> void:
	if body is PlayerFSM:
		_player_inside = true
	if trigger_by_player and body is PlayerFSM:
		activate()


func _on_body_exited(body: Node2D) -> void:
	if body is PlayerFSM:
		_player_inside = false
		if _prompt != null and not is_active:
			_prompt.text = ""


func _ensure_hint_label() -> void:
	if dialogue_graph_id.is_empty() or _hint_label != null:
		return
	_hint_label = Label.new()
	_hint_label.name = &"InteractHint"
	_hint_label.z_index = 6
	_hint_label.position = Vector2(-110.0, -108.0)
	_hint_label.custom_minimum_size = Vector2(220.0, 20.0)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_label.add_theme_font_size_override(&"font_size", 12)
	_hint_label.add_theme_color_override(&"font_color", Color(0.490, 0.522, 0.482, 0.92))
	_hint_label.add_theme_color_override(&"font_outline_color", Color(0.016, 0.012, 0.020, 0.95))
	_hint_label.add_theme_constant_override(&"outline_size", 3)
	_hint_label.text = interact_hint
	_hint_label.visible = false
	add_child(_hint_label)
