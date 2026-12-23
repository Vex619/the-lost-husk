class_name NpcDialogue
extends Area2D
## Proximity-driven lore NPC dialogue cycler with flag branching and
## unreliable sanity-warped perception (< 40.0 sanity).

@export var entries: Array[DialogueEntry] = []
@export var branch_flag: StringName = &""
@export var alt_entries: Array[DialogueEntry] = []
@export var lines: PackedStringArray = PackedStringArray()
@export var alt_lines: PackedStringArray = PackedStringArray()
@export var meet_flag: StringName = &""
@export var label: Label = null
@export var seconds_per_line: float = 3.5
@export var low_sanity_threshold: float = 40.0
@export var dialogue_graph_id: String = ""
@export var interact_hint: String = "[E] SPEAK"
@export var morality_entries: Array[DialogueEntry] = []

var _player_inside: bool = false
var _line_index: int = 0
var _line_timer: float = 0.0
var _hint_label: Label = null


func _ready() -> void:
	monitoring = true
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	if label != null:
		label.text = ""
		label.z_index = maxi(label.z_index, 5)
	_ensure_hint_label()


func _process(delta: float) -> void:
	_update_hint_visibility()
	if GameState.dialogue_active:
		if label != null:
			label.text = ""
		return
	var count: int = _active_line_count()
	if not _player_inside or count <= 0:
		return
	_line_timer += delta
	if _line_timer >= seconds_per_line:
		_line_timer = 0.0
		_line_index = (_line_index + 1) % count
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null:
			ad.call(&"play_voice_alt", "evp_human", true)
	_refresh_label()


func is_player_in_range() -> bool:
	return _player_inside


func open_dialogue() -> bool:
	if dialogue_graph_id.is_empty():
		return false
	var parent_node: Node = get_parent()
	if parent_node != null and parent_node.has_method(&"open_dialogue_graph"):
		return bool(parent_node.call(&"open_dialogue_graph", dialogue_graph_id))
	return false


func get_current_line_text() -> String:
	var use_moral: bool = GameState.get_reckoning_tier() >= 1 and not morality_entries.is_empty()
	if use_moral:
		var m_entry: DialogueEntry = morality_entries[_line_index % morality_entries.size()]
		return m_entry.resolve_text(GameState.sanity, low_sanity_threshold) if m_entry != null else ""

	var use_alt: bool = not branch_flag.is_empty() and GameState.has_flag(branch_flag)
	if use_alt and not alt_entries.is_empty():
		var entry: DialogueEntry = alt_entries[_line_index % alt_entries.size()]
		return entry.resolve_text(GameState.sanity, low_sanity_threshold) if entry != null else ""
	if not use_alt and not entries.is_empty():
		var entry: DialogueEntry = entries[_line_index % entries.size()]
		return entry.resolve_text(GameState.sanity, low_sanity_threshold) if entry != null else ""

	var fallback: PackedStringArray = alt_lines if (use_alt and not alt_lines.is_empty()) else lines
	if fallback.is_empty():
		return ""
	return fallback[_line_index % fallback.size()]


func _active_line_count() -> int:
	if GameState.get_reckoning_tier() >= 1 and not morality_entries.is_empty():
		return morality_entries.size()
	var use_alt: bool = not branch_flag.is_empty() and GameState.has_flag(branch_flag)
	if use_alt and not alt_entries.is_empty():
		return alt_entries.size()
	if not use_alt and not entries.is_empty():
		return entries.size()
	var fallback: PackedStringArray = alt_lines if (use_alt and not alt_lines.is_empty()) else lines
	return fallback.size()


func _ensure_hint_label() -> void:
	if dialogue_graph_id.is_empty() or _hint_label != null:
		return
	_hint_label = Label.new()
	_hint_label.name = &"InteractHint"
	_hint_label.z_index = 6
	_hint_label.position = Vector2(-100.0, 12.0)
	_hint_label.custom_minimum_size = Vector2(200.0, 20.0)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_label.add_theme_font_size_override(&"font_size", 12)
	_hint_label.add_theme_color_override(&"font_color", Color(0.490, 0.522, 0.482, 0.92))
	_hint_label.add_theme_color_override(&"font_outline_color", Color(0.016, 0.012, 0.020, 0.95))
	_hint_label.add_theme_constant_override(&"outline_size", 3)
	_hint_label.text = interact_hint
	_hint_label.visible = false
	add_child(_hint_label)


func _update_hint_visibility() -> void:
	if _hint_label == null:
		return
	var st: Node = get_node_or_null("/root/SettingsManager")
	if st != null and st.has_method(&"get_action_glyph"):
		var g: String = String(st.call(&"get_action_glyph", &"consume"))
		if interact_hint.begins_with("[E] "):
			_hint_label.text = "[%s] %s" % [g, interact_hint.substr(4)]
		else:
			_hint_label.text = interact_hint
	_hint_label.visible = _player_inside and not dialogue_graph_id.is_empty() and not GameState.dialogue_active


func _refresh_label() -> void:
	if label == null:
		return
	label.text = get_current_line_text()


func _on_body_entered(body: Node2D) -> void:
	if not (body is PlayerFSM):
		return
	_player_inside = true
	_line_index = 0
	_line_timer = 0.0
	if not meet_flag.is_empty():
		GameState.set_flag(meet_flag, true)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_voice_alt", "evp_human", true)
	_refresh_label()


func _on_body_exited(body: Node2D) -> void:
	if not (body is PlayerFSM):
		return
	_player_inside = false
	if label != null:
		label.text = ""
