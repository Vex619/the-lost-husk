class_name P13FuneralController
extends Node
## P13 Hollow Funeral Walk controller (100% delta-driven, zero coroutines).
## Drives creeping letterbox bars, dread_override ramp, dying lantern ember,
## delayed 5-FPS player shadow echo, predecessor proximity caption,
## 3-ending reveal plates, and stark Visual Bible 02 Chapter 01 End Card.

const FALSE_HORIZON_TEX: Texture2D = preload("res://assets/art/ch01/murals/false_horizon_shafts.png")
const SPECIMEN_PLATE_TEX: Texture2D = preload("res://assets/art/ch01/murals/ending_specimen_plate.png")
const WITNESS_PLATE_TEX: Texture2D = preload("res://assets/art/ch01/murals/ending_witness_plate.png")
const WATCHING_EYE_SCENE: PackedScene = preload("res://scenes/environment/watching_eye.tscn")

const ENDING_HORIZON: StringName = &"the_false_horizon"
const ENDING_SPECIMEN: StringName = &"the_new_specimen"
const ENDING_WITNESS: StringName = &"witness_of_the_cage"

const PREDECESSOR_CAPTION: String = "He made it past Containment. His lamp went out two steps from the door."
const END_TITLE: String = "CHAPTER 01: THE SUNKEN HUSK -- COMPLETE"
const END_SUBLINE: String = "There is no surface. Only higher floors of the same grave."

const SHADOW_LAG_DEFAULT_SEC: float = 0.45
const SHADOW_LAG_SPECIMEN_SEC: float = 0.22
const SHADOW_STEP_INTERVAL: float = 0.20 # 5.0 FPS
const REVEAL_HOLD_SEC: float = 1.20

@export var walk_start_x: float = 180.0
@export var predecessor_x: float = 1920.0
@export var fissure_x: float = 2240.0
@export var max_letterbox_px: float = 76.0

var _room: Node = null
var _player: Node2D = null
var _progress_t: float = 0.0
var _letterbox_px: float = 0.0
var _predecessor_shown: bool = false
var _predecessor_text: String = PREDECESSOR_CAPTION

var _ending_id: StringName = ENDING_HORIZON
var _shadow_lag_sec: float = SHADOW_LAG_DEFAULT_SEC
var _specimen_eyes_queued: bool = false

var _reveal_triggered: bool = false
var _reveal_elapsed: float = 0.0
var _end_card_shown: bool = false
var _end_card_alpha: float = 0.0
var _end_card_focused: bool = false
var _pending_specimen_eyes: Node2D = null

var _history: Array[Dictionary] = []
var _sim_time: float = 0.0
var _shadow_step_accum: float = 0.0
var _shadow_sprite: Sprite2D = null

var _horizon_layer: CanvasLayer = null
var _horizon_rect: TextureRect = null

var _letterbox_layer: CanvasLayer = null
var _top_bar: ColorRect = null
var _bottom_bar: ColorRect = null

var _end_layer: CanvasLayer = null
var _end_panel: ColorRect = null
var _end_title_lbl: Label = null
var _end_ending_lbl: Label = null
var _end_sub_lbl: Label = null
var _end_stats_lbl: Label = null
var _restart_btn: Button = null
var _return_title_btn: Button = null


func _ready() -> void:
	_room = get_parent()
	if _room != null:
		_player = _room.get_node_or_null("Player") as Node2D
		if _room.has_method(&"set_dread_override_immediate"):
			_room.call(&"set_dread_override_immediate", 0.25)
	_ending_id = GameState.resolve_ending_id()
	_build_shadow_echo()
	_build_ui_layers()
	_apply_ending_room_mutations(_ending_id)
	_update_progress(0.0)


func _process(delta: float) -> void:
	if _player == null and _room != null:
		_player = _room.get_node_or_null("Player") as Node2D
	if _player == null:
		return

	_sim_time += delta
	_record_player_sample()
	_update_shadow_echo(delta)

	if not _reveal_triggered:
		_update_progress(delta)
		if not _predecessor_shown and absf(_player.global_position.x - predecessor_x) <= 170.0:
			_predecessor_shown = true
			if _room != null and _room.has_method(&"show_sorrow_whisper"):
				_room.call(&"show_sorrow_whisper", _predecessor_text, 4.4)
		if _player.global_position.x >= fissure_x:
			_trigger_false_horizon_reveal()
	else:
		_reveal_elapsed += delta
		if _horizon_rect != null:
			_horizon_rect.modulate.a = clampf(_reveal_elapsed / 0.35, 0.0, 1.0)
		if _reveal_elapsed >= REVEAL_HOLD_SEC:
			if not _end_card_shown:
				_end_card_shown = true
				if _end_panel != null:
					_end_panel.visible = true
				if not _end_card_focused and _restart_btn != null and is_inside_tree():
					_end_card_focused = true
					_restart_btn.grab_focus()
			_end_card_alpha = clampf((_reveal_elapsed - REVEAL_HOLD_SEC) / 0.85, 0.0, 1.0)
			if _end_panel != null:
				_end_panel.visible = true
				_end_panel.modulate.a = _end_card_alpha


func _exit_tree() -> void:
	if _pending_specimen_eyes != null and is_instance_valid(_pending_specimen_eyes) and _pending_specimen_eyes.get_parent() == null and not _pending_specimen_eyes.is_inside_tree():
		_pending_specimen_eyes.free()
	_pending_specimen_eyes = null


func get_progress_t() -> float:
	return _progress_t


func get_letterbox_height() -> float:
	return _letterbox_px


func get_shadow_echo_position() -> Vector2:
	if _shadow_sprite == null:
		return Vector2.ZERO
	return _shadow_sprite.global_position


func is_reveal_triggered() -> bool:
	return _reveal_triggered


func is_end_card_visible() -> bool:
	return _end_card_shown


func get_ending_id() -> StringName:
	return _ending_id


func get_ending_title() -> String:
	return _end_ending_lbl.text if _end_ending_lbl != null else ""


func get_end_card_title() -> String:
	return _end_title_lbl.text if _end_title_lbl != null else ""


func get_end_card_subline() -> String:
	return _end_sub_lbl.text if _end_sub_lbl != null else ""


func get_active_plate_texture() -> Texture2D:
	return _horizon_rect.texture if _horizon_rect != null else null


func get_end_stats_text() -> String:
	return _end_stats_lbl.text if _end_stats_lbl != null else ""


func press_restart_button() -> void:
	_on_restart_pressed()


func _update_progress(_delta: float) -> void:
	var span: float = maxf(fissure_x - walk_start_x, 1.0)
	_progress_t = clampf((_player.global_position.x - walk_start_x) / span, 0.0, 1.0)
	_letterbox_px = max_letterbox_px * _progress_t
	if _top_bar != null:
		_top_bar.offset_bottom = _letterbox_px
	if _bottom_bar != null:
		_bottom_bar.offset_top = -_letterbox_px
	if _room != null and _room.has_method(&"set_dread_override"):
		_room.call(&"set_dread_override", lerpf(0.25, 0.88, _progress_t), 2.5)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"set_funeral_silence", _progress_t)
	_player.set(&"lantern_energy_scale", lerpf(0.85, 0.18, _progress_t))


func _apply_ending_room_mutations(eid: StringName) -> void:
	var tally_lbl: Label = _room.get_node_or_null("HandDrawnArt/WallTally2") as Label if _room != null else null
	var fissure_light: PointLight2D = _room.get_node_or_null("HandDrawnArt/FissureLight") as PointLight2D if _room != null else null
	var pale_fissure: Polygon2D = _room.get_node_or_null("HandDrawnArt/PaleFissure") as Polygon2D if _room != null else null

	match eid:
		ENDING_SPECIMEN:
			_shadow_lag_sec = SHADOW_LAG_SPECIMEN_SEC
			_predecessor_text = _loc_or("END_SPECIMEN_PREDECESSOR", "He tried to stay whole. You ate the uniforms and kept walking.")
			if tally_lbl != null:
				tally_lbl.text = "11  12  13  777"
			if fissure_light != null:
				fissure_light.color = Color(0.651, 0.204, 0.204, 1.0)
			if pale_fissure != null:
				pale_fissure.color = Color(0.290, 0.125, 0.161, 0.62)
			if _shadow_sprite != null:
				_shadow_sprite.modulate = Color(0.290, 0.100, 0.130, 0.52)
			if _horizon_rect != null:
				_horizon_rect.texture = SPECIMEN_PLATE_TEX
			if _end_ending_lbl != null:
				_end_ending_lbl.text = _loc_or("END_SPECIMEN_LABEL", "ENDING II: THE NEW SPECIMEN")
				_end_ending_lbl.add_theme_color_override(&"font_color", Color(0.651, 0.204, 0.204, 1.0))
			if _end_sub_lbl != null:
				_end_sub_lbl.text = _loc_or("END_SPECIMEN_SUBLINE", "Containment did not lose a creature. It grew a quieter one.")
			_spawn_specimen_eyes()
		ENDING_WITNESS:
			_shadow_lag_sec = SHADOW_LAG_DEFAULT_SEC
			_predecessor_text = _loc_or("END_WITNESS_PREDECESSOR", "He thought the draft led outside. You read the floor plan before stepping through.")
			if tally_lbl != null:
				tally_lbl.text = "01..13  RECORDED"
			if fissure_light != null:
				fissure_light.color = Color(0.196, 0.259, 0.231, 1.0)
			if pale_fissure != null:
				pale_fissure.color = Color(0.196, 0.259, 0.231, 0.58)
			if _shadow_sprite != null:
				_shadow_sprite.modulate = Color(0.133, 0.220, 0.200, 0.36)
			if _horizon_rect != null:
				_horizon_rect.texture = WITNESS_PLATE_TEX
			if _end_ending_lbl != null:
				_end_ending_lbl.text = _loc_or("END_WITNESS_LABEL", "ENDING III: THE WITNESS OF THE CAGE")
				_end_ending_lbl.add_theme_color_override(&"font_color", Color(0.490, 0.620, 0.560, 1.0))
			if _end_sub_lbl != null:
				_end_sub_lbl.text = _loc_or("END_WITNESS_SUBLINE", "You extinguished the lamp on purpose. Floor 02 will not find you by its glare.")
		_:
			_shadow_lag_sec = SHADOW_LAG_DEFAULT_SEC
			_predecessor_text = _loc_or("END_HORIZON_PREDECESSOR", PREDECESSOR_CAPTION)
			if tally_lbl != null:
				tally_lbl.text = "11  12  13  --"
			if fissure_light != null:
				fissure_light.color = Color(0.72, 0.76, 0.74, 1.0)
			if pale_fissure != null:
				pale_fissure.color = Color(0.58, 0.62, 0.60, 0.56)
			if _shadow_sprite != null:
				_shadow_sprite.modulate = Color(0.05, 0.07, 0.07, 0.32)
			if _horizon_rect != null:
				_horizon_rect.texture = FALSE_HORIZON_TEX
			if _end_ending_lbl != null:
				_end_ending_lbl.text = _loc_or("END_HORIZON_LABEL", "ENDING I: THE FALSE HORIZON")
				_end_ending_lbl.add_theme_color_override(&"font_color", Color(0.84, 0.88, 0.85, 1.0))
			if _end_sub_lbl != null:
				_end_sub_lbl.text = _loc_or("END_HORIZON_SUBLINE", END_SUBLINE)


func _spawn_specimen_eyes() -> void:
	if _room == null or _specimen_eyes_queued or _room.get_node_or_null("EndSpecimenEyes") != null:
		return
	_specimen_eyes_queued = true
	var holder := Node2D.new()
	holder.name = &"EndSpecimenEyes"
	holder.z_index = -4
	var positions: Array[Vector2] = [
		Vector2(620.0, 320.0),
		Vector2(1260.0, 310.0),
		Vector2(1860.0, 330.0),
	]
	for i in range(positions.size()):
		var eye: Node2D = WATCHING_EYE_SCENE.instantiate() as Node2D
		if eye == null:
			continue
		eye.name = StringName("SpecimenEye_%d" % i)
		eye.position = positions[i]
		eye.scale = Vector2(0.26, 0.26)
		eye.set(&"eye_seed", 1370 + i)
		eye.set(&"unblinking", true)
		holder.add_child(eye)
	_pending_specimen_eyes = holder
	_room.add_child.call_deferred(holder)


func _trigger_false_horizon_reveal() -> void:
	_reveal_triggered = true
	_reveal_elapsed = 0.0
	_ending_id = GameState.resolve_ending_id()
	GameState.ending_reached = _ending_id
	_apply_ending_room_mutations(_ending_id)

	_player.set(&"sanity_drain_paused", true)
	GameState.chapter01_complete = true
	GameState.emit_hyperglitch(0.75)

	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"set_funeral_silence", 1.0)
		match _ending_id:
			ENDING_SPECIMEN:
				ad.call(&"play_sfx", &"shoebill_bill_clack", -5.0, 0.04)
				ad.call(&"play_sfx", &"false_horizon_shudder", -4.0, 0.0)
			ENDING_WITNESS:
				ad.call(&"play_sfx", &"shrine_vigil_chime", -9.0, 0.0)
			_:
				ad.call(&"play_sfx", &"false_horizon_shudder", -4.0, 0.0)

	if _room != null:
		if _room.has_method(&"set_dread_override"):
			_room.call(&"set_dread_override", 0.30, 1.8)
		if _room.has_method(&"_set_vignette_max_radius"):
			_room.call(&"_set_vignette_max_radius", 1.15)
		var hud_layer: CanvasLayer = _room.get_node_or_null("RoomHudLayer") as CanvasLayer
		if hud_layer != null:
			hud_layer.visible = false
		if _ending_id == ENDING_WITNESS and _room.has_method(&"set_witness_clarity_override"):
			_room.call(&"set_witness_clarity_override", 0.45)
	if _horizon_rect != null:
		_horizon_rect.visible = true
		_horizon_rect.modulate.a = 0.0
	if _end_stats_lbl != null:
		var rat_status: String = "CONSUMED" if GameState.rat_king_dead else "UNFOUND"
		var corpses: int = GameState.get_human_corpses_consumed()
		var seals: int = GameState.get_seal_count()
		var caches: int = GameState.get_hidden_cache_count()
		_end_stats_lbl.text = "DEATHS: %d  |  CORPSES: %d  |  SEALS: %d/3  |  CACHES: %d  |  RAT KING: %s" % [
			GameState.death_count, corpses, seals, caches, rat_status
		]


func _record_player_sample() -> void:
	var anim_spr: AnimatedSprite2D = _player.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	var frame_tex: Texture2D = null
	var flip_h: bool = false
	var spr_pos: Vector2 = Vector2(0.0, -40.0)
	var spr_scale: Vector2 = Vector2.ONE
	if anim_spr != null:
		flip_h = anim_spr.flip_h
		spr_pos = anim_spr.position
		spr_scale = anim_spr.scale
		if anim_spr.sprite_frames != null and anim_spr.sprite_frames.has_animation(anim_spr.animation):
			frame_tex = anim_spr.sprite_frames.get_frame_texture(anim_spr.animation, anim_spr.frame)

	_history.append({
		"t": _sim_time,
		"pos": _player.global_position,
		"tex": frame_tex,
		"flip": flip_h,
		"off": spr_pos,
		"scale": spr_scale,
	})
	while _history.size() > 120 and float(_history[0]["t"]) < _sim_time - 1.5:
		_history.remove_at(0)


func _update_shadow_echo(delta: float) -> void:
	if _shadow_sprite == null or _history.is_empty():
		return
	_shadow_step_accum += delta
	if _shadow_step_accum < SHADOW_STEP_INTERVAL:
		return
	_shadow_step_accum = fmod(_shadow_step_accum, SHADOW_STEP_INTERVAL)

	var target_t: float = _sim_time - _shadow_lag_sec
	var chosen: Dictionary = _history[0]
	for sample in _history:
		if float(sample["t"]) <= target_t:
			chosen = sample
		else:
			break

	var pos: Vector2 = chosen["pos"] as Vector2
	var off: Vector2 = chosen["off"] as Vector2
	_shadow_sprite.global_position = pos + off
	_shadow_sprite.scale = chosen["scale"] as Vector2
	_shadow_sprite.flip_h = bool(chosen["flip"])
	var tex: Texture2D = chosen["tex"] as Texture2D
	if tex != null:
		_shadow_sprite.texture = tex


func _build_shadow_echo() -> void:
	if _room == null or _player == null:
		return
	_shadow_sprite = Sprite2D.new()
	_shadow_sprite.name = &"DelayedShadowEcho"
	_shadow_sprite.z_index = -1
	_shadow_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_shadow_sprite.modulate = Color(0.05, 0.07, 0.07, 0.32)
	_shadow_sprite.global_position = _player.global_position + Vector2(-18.0, -40.0)
	add_child(_shadow_sprite)


func _build_ui_layers() -> void:
	# Reveal panorama sits on layer 9 (strictly BEHIND SanityOverlay layer 10 vignette)
	_horizon_layer = CanvasLayer.new()
	_horizon_layer.name = &"FalseHorizonLayer"
	_horizon_layer.layer = 9
	add_child(_horizon_layer)

	_horizon_rect = TextureRect.new()
	_horizon_rect.name = &"FalseHorizonRect"
	_horizon_rect.texture = FALSE_HORIZON_TEX
	_horizon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_horizon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_horizon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_horizon_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_horizon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_horizon_rect.visible = false
	_horizon_layer.add_child(_horizon_rect)

	# Creeping black letterbox bars on layer 13
	_letterbox_layer = CanvasLayer.new()
	_letterbox_layer.name = &"FuneralLetterboxLayer"
	_letterbox_layer.layer = 13
	add_child(_letterbox_layer)

	_top_bar = ColorRect.new()
	_top_bar.name = &"TopLetterbox"
	_top_bar.color = Color(0.0, 0.0, 0.0, 1.0)
	_top_bar.anchor_left = 0.0
	_top_bar.anchor_right = 1.0
	_top_bar.anchor_top = 0.0
	_top_bar.anchor_bottom = 0.0
	_top_bar.offset_bottom = 0.0
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_letterbox_layer.add_child(_top_bar)

	_bottom_bar = ColorRect.new()
	_bottom_bar.name = &"BottomLetterbox"
	_bottom_bar.color = Color(0.0, 0.0, 0.0, 1.0)
	_bottom_bar.anchor_left = 0.0
	_bottom_bar.anchor_right = 1.0
	_bottom_bar.anchor_top = 1.0
	_bottom_bar.anchor_bottom = 1.0
	_bottom_bar.offset_top = 0.0
	_bottom_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_letterbox_layer.add_child(_bottom_bar)

	# Stark framed Chapter 01 End Card on layer 14
	_end_layer = CanvasLayer.new()
	_end_layer.name = &"ChapterEndCardLayer"
	_end_layer.layer = 14
	add_child(_end_layer)

	_end_panel = ColorRect.new()
	_end_panel.name = &"EndCardPanel"
	_end_panel.color = Color(0.016, 0.012, 0.020, 0.34)
	_end_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_panel.visible = false
	_end_layer.add_child(_end_panel)

	var frame_outer := ColorRect.new()
	frame_outer.name = &"EndCardFrameOuter"
	frame_outer.color = Color(0.216, 0.098, 0.129, 0.96) # #371921
	frame_outer.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	frame_outer.offset_left = -410.0
	frame_outer.offset_right = 410.0
	frame_outer.offset_top = -132.0
	frame_outer.offset_bottom = 132.0
	_end_panel.add_child(frame_outer)

	var frame_inner := ColorRect.new()
	frame_inner.name = &"EndCardFrameInner"
	frame_inner.color = Color(0.016, 0.012, 0.020, 0.82) # #040305 translucent so plate breathes through
	frame_inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame_inner.offset_left = 2.0
	frame_inner.offset_right = -2.0
	frame_inner.offset_top = 2.0
	frame_inner.offset_bottom = -2.0
	frame_outer.add_child(frame_inner)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override(&"margin_left", 40)
	margin.add_theme_constant_override(&"margin_right", 40)
	margin.add_theme_constant_override(&"margin_top", 28)
	margin.add_theme_constant_override(&"margin_bottom", 26)
	frame_inner.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override(&"separation", 14)
	margin.add_child(vbox)

	_end_title_lbl = Label.new()
	_end_title_lbl.name = &"ChapterTitleLabel"
	_end_title_lbl.text = END_TITLE
	_end_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_title_lbl.add_theme_font_size_override(&"font_size", 14)
	_end_title_lbl.add_theme_color_override(&"font_color", Color(0.490, 0.522, 0.482, 0.96)) # #7D857B
	vbox.add_child(_end_title_lbl)

	var top_rule := ColorRect.new()
	top_rule.color = Color(0.216, 0.098, 0.129, 0.90)
	top_rule.custom_minimum_size = Vector2(0.0, 2.0)
	vbox.add_child(top_rule)

	_end_ending_lbl = Label.new()
	_end_ending_lbl.name = &"EndingVerdictLabel"
	_end_ending_lbl.text = _loc_or("END_HORIZON_LABEL", "ENDING I: THE FALSE HORIZON")
	_end_ending_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_ending_lbl.add_theme_font_size_override(&"font_size", 26)
	_end_ending_lbl.add_theme_color_override(&"font_color", Color(0.84, 0.88, 0.85, 1.0))
	vbox.add_child(_end_ending_lbl)

	_end_sub_lbl = Label.new()
	_end_sub_lbl.name = &"EndingSublineLabel"
	_end_sub_lbl.text = END_SUBLINE
	_end_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_end_sub_lbl.add_theme_font_size_override(&"font_size", 16)
	_end_sub_lbl.add_theme_color_override(&"font_color", Color(0.68, 0.72, 0.70, 0.96))
	vbox.add_child(_end_sub_lbl)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0.0, 4.0)
	vbox.add_child(spacer)

	_end_stats_lbl = Label.new()
	_end_stats_lbl.name = &"RunLedgerLabel"
	_end_stats_lbl.text = "DEATHS: 0  |  CORPSES: 0  |  SEALS: 0/3  |  CACHES: 0  |  RAT KING: UNFOUND"
	_end_stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_stats_lbl.add_theme_font_size_override(&"font_size", 13)
	_end_stats_lbl.add_theme_color_override(&"font_color", Color(0.490, 0.620, 0.560, 0.92))
	vbox.add_child(_end_stats_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.name = &"EndCardButtonRow"
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override(&"separation", 18)
	vbox.add_child(btn_row)

	var sb_norm := StyleBoxFlat.new()
	sb_norm.bg_color = Color(0.086, 0.129, 0.118, 0.96) # #16211E
	sb_norm.border_color = Color(0.196, 0.259, 0.231, 1.0) # #32423B
	sb_norm.set_border_width_all(2)
	var sb_hov := StyleBoxFlat.new()
	sb_hov.bg_color = Color(0.133, 0.188, 0.169, 1.0) # #22302B
	sb_hov.border_color = Color(0.220, 0.961, 1.0, 1.0) # #38F5FF
	sb_hov.set_border_width_all(2)

	_restart_btn = Button.new()
	_restart_btn.name = &"RestartChapterButton"
	_restart_btn.text = "RESTART CHAPTER"
	_restart_btn.custom_minimum_size = Vector2(236.0, 42.0)
	_restart_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_restart_btn.focus_mode = Control.FOCUS_ALL
	_restart_btn.add_theme_stylebox_override(&"normal", sb_norm)
	_restart_btn.add_theme_stylebox_override(&"hover", sb_hov)
	_restart_btn.add_theme_stylebox_override(&"focus", sb_hov)
	_restart_btn.add_theme_stylebox_override(&"pressed", sb_hov)
	_restart_btn.add_theme_color_override(&"font_color", Color(0.84, 0.88, 0.85, 1.0))
	_restart_btn.add_theme_font_size_override(&"font_size", 14)
	_restart_btn.pressed.connect(_on_restart_pressed)
	btn_row.add_child(_restart_btn)

	_return_title_btn = Button.new()
	_return_title_btn.name = &"ReturnToTitleButton"
	_return_title_btn.text = "RETURN TO TITLE"
	_return_title_btn.custom_minimum_size = Vector2(236.0, 42.0)
	_return_title_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_return_title_btn.focus_mode = Control.FOCUS_ALL
	_return_title_btn.add_theme_stylebox_override(&"normal", sb_norm)
	_return_title_btn.add_theme_stylebox_override(&"hover", sb_hov)
	_return_title_btn.add_theme_stylebox_override(&"focus", sb_hov)
	_return_title_btn.add_theme_stylebox_override(&"pressed", sb_hov)
	_return_title_btn.add_theme_color_override(&"font_color", Color(0.84, 0.88, 0.85, 1.0))
	_return_title_btn.add_theme_font_size_override(&"font_size", 14)
	_return_title_btn.pressed.connect(_on_return_to_title_pressed)
	btn_row.add_child(_return_title_btn)

	_restart_btn.focus_neighbor_left = NodePath("../ReturnToTitleButton")
	_restart_btn.focus_neighbor_right = NodePath("../ReturnToTitleButton")
	_return_title_btn.focus_neighbor_left = NodePath("../RestartChapterButton")
	_return_title_btn.focus_neighbor_right = NodePath("../RestartChapterButton")


func _loc_or(key: String, fallback: String) -> String:
	var txt: String = DialogueRunner.localize_static(key)
	if txt.begins_with("<MISSING:"):
		return fallback
	return txt


func _on_restart_pressed() -> void:
	GameState.reset_run()


func _on_return_to_title_pressed() -> void:
	GameState.return_to_title()
