class_name DeathOverlay
extends CanvasLayer
## Soulsborne / Sekiro-inspired solemn death quote overlay.
## Delta-timed, zero coroutines, strict GDScript 2.0 static typing.
## Displays only the famous death quote (never the speaker) over a smoked oxblood veil.

signal finished

enum Phase {
	IDLE,
	FADE_IN,
	HOLD,
	FADE_OUT,
}

const FADE_IN_SEC: float = 0.72
const HOLD_SEC: float = 3.00
const FADE_OUT_SEC: float = 0.52
const SKIP_UNLOCK_SEC: float = 1.15
const HINT_FADE_START_SEC: float = 1.55

const COL_VOID := Color("#040305")
const COL_RULE_CRIMSON := Color("#8F2B2E")
const COL_QUOTE_BONE := Color("#E6DDD6")
const COL_QUOTE_SHADOW := Color(0.08, 0.012, 0.020, 0.92)
const COL_HINT_BONE := Color("#7D857B")

var _phase: Phase = Phase.IDLE
var _phase_time: float = 0.0
var _total_elapsed: float = 0.0
var _current_quote: String = ""
var _fade_out_start_alpha: float = 1.0

var _root: Control = null
var _scrim: ColorRect = null
var _band_rect: TextureRect = null
var _top_rule: ColorRect = null
var _bot_rule: ColorRect = null
var _quote_wrap: Control = null
var _quote_lbl: Label = null
var _hint_lbl: Label = null
var _serif_font: Font = null


func _ready() -> void:
	layer = 18
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_ensure_ui()


func _exit_tree() -> void:
	_phase = Phase.IDLE


func is_active() -> bool:
	return _phase != Phase.IDLE


func get_phase() -> int:
	return int(_phase)


func get_elapsed() -> float:
	return _total_elapsed


func get_current_quote() -> String:
	return _current_quote


func get_displayed_text() -> String:
	return _quote_lbl.text if _quote_lbl != null else ""


func show_death_quote(quote_text: String) -> void:
	_ensure_ui()
	_current_quote = quote_text.strip_edges()
	_phase = Phase.FADE_IN
	_phase_time = 0.0
	_total_elapsed = 0.0
	_fade_out_start_alpha = 1.0

	if _quote_lbl != null:
		_quote_lbl.text = "“%s”" % _current_quote if not _current_quote.is_empty() else ""
		var qlen: int = _current_quote.length()
		var font_sz: int = 28 if qlen <= 55 else (25 if qlen <= 95 else 22)
		_quote_lbl.add_theme_font_size_override(&"font_size", font_sz)

	visible = true
	_sync_pivots()
	_apply_visuals(0.0, 0.0, 0.0, 0.0)


func hide_immediate() -> void:
	_phase = Phase.IDLE
	_phase_time = 0.0
	_total_elapsed = 0.0
	visible = false


func request_skip() -> bool:
	if _phase == Phase.IDLE or _phase == Phase.FADE_OUT:
		return false
	if _total_elapsed < SKIP_UNLOCK_SEC:
		return false
	_begin_fade_out()
	return true


func _input(event: InputEvent) -> void:
	if _phase == Phase.IDLE or _phase == Phase.FADE_OUT:
		return
	if _total_elapsed < SKIP_UNLOCK_SEC:
		return
	var triggered: bool = (
		event.is_action_pressed(&"ui_accept")
		or event.is_action_pressed(&"jump")
		or event.is_action_pressed(&"attack")
		or event.is_action_pressed(&"consume")
	)
	if not triggered and event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			triggered = true
	if triggered:
		_begin_fade_out()
		if get_viewport() != null:
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _phase == Phase.IDLE:
		return
	var raw_delta: float = delta / maxf(Engine.time_scale, 0.0001)
	_phase_time += raw_delta
	_total_elapsed += raw_delta

	match _phase:
		Phase.FADE_IN:
			var u: float = clampf(_phase_time / FADE_IN_SEC, 0.0, 1.0)
			var scrim_t: float = _ease_out_cubic(u)
			var rule_t: float = _ease_out_cubic(clampf((_phase_time - 0.06) / (FADE_IN_SEC - 0.06), 0.0, 1.0))
			var quote_t: float = _ease_out_cubic(clampf((_phase_time - 0.16) / (FADE_IN_SEC - 0.16), 0.0, 1.0))
			_apply_visuals(scrim_t, rule_t, quote_t, 0.0)
			if _phase_time >= FADE_IN_SEC:
				_phase = Phase.HOLD
				_phase_time = 0.0
		Phase.HOLD:
			var hint_t: float = clampf((_total_elapsed - HINT_FADE_START_SEC) / 0.65, 0.0, 1.0)
			_apply_visuals(1.0, 1.0, 1.0, _smoothstep(hint_t))
			if _phase_time >= HOLD_SEC:
				_begin_fade_out()
		Phase.FADE_OUT:
			var u_out: float = clampf(_phase_time / FADE_OUT_SEC, 0.0, 1.0)
			var inv: float = 1.0 - _smoothstep(u_out)
			var fade_a: float = _fade_out_start_alpha * inv
			if _scrim != null:
				# Deepen scrim seamlessly to solid void black for respawn handoff.
				_scrim.color = Color(COL_VOID.r, COL_VOID.g, COL_VOID.b, lerpf(0.82, 1.0, _smoothstep(u_out)))
			if _band_rect != null:
				_band_rect.modulate.a = fade_a
			if _top_rule != null:
				_top_rule.modulate.a = fade_a * 0.85
			if _bot_rule != null:
				_bot_rule.modulate.a = fade_a * 0.85
			if _quote_wrap != null:
				_quote_wrap.modulate.a = fade_a
			if _hint_lbl != null:
				_hint_lbl.modulate.a = 0.0
			if _phase_time >= FADE_OUT_SEC:
				_phase = Phase.IDLE
				finished.emit()


func _begin_fade_out() -> void:
	if _phase == Phase.FADE_OUT or _phase == Phase.IDLE:
		return
	_fade_out_start_alpha = _quote_wrap.modulate.a if _quote_wrap != null else 1.0
	_phase = Phase.FADE_OUT
	_phase_time = 0.0


func _apply_visuals(scrim_t: float, rule_t: float, quote_t: float, hint_t: float) -> void:
	_sync_pivots()
	if _scrim != null:
		_scrim.color = Color(COL_VOID.r, COL_VOID.g, COL_VOID.b, 0.82 * scrim_t)
	if _band_rect != null:
		_band_rect.modulate.a = scrim_t
		_band_rect.scale = Vector2(1.0, lerpf(0.76, 1.0, scrim_t))
	if _top_rule != null:
		_top_rule.modulate.a = 0.85 * rule_t
		_top_rule.scale = Vector2(maxf(0.001, rule_t), 1.0)
	if _bot_rule != null:
		_bot_rule.modulate.a = 0.85 * rule_t
		_bot_rule.scale = Vector2(maxf(0.001, rule_t), 1.0)
	if _quote_wrap != null:
		_quote_wrap.modulate.a = quote_t
		var reduced: bool = _is_reduced_flashing()
		var s: float = 1.0 if reduced else lerpf(1.045, 1.0, quote_t)
		_quote_wrap.scale = Vector2(s, s)
	if _hint_lbl != null:
		_hint_lbl.modulate.a = 0.52 * hint_t


func _sync_pivots() -> void:
	if _band_rect != null:
		_band_rect.pivot_offset = _band_rect.size * 0.5
	if _top_rule != null:
		_top_rule.pivot_offset = _top_rule.size * 0.5
	if _bot_rule != null:
		_bot_rule.pivot_offset = _bot_rule.size * 0.5
	if _quote_wrap != null:
		_quote_wrap.pivot_offset = _quote_wrap.size * 0.5


func _is_reduced_flashing() -> bool:
	var gs: Node = get_node_or_null("/root/GameState")
	return gs != null and bool(gs.get(&"reduce_flashing"))


func _ease_out_cubic(u: float) -> float:
	var c: float = clampf(u, 0.0, 1.0)
	var inv: float = 1.0 - c
	return 1.0 - inv * inv * inv


func _smoothstep(u: float) -> float:
	var c: float = clampf(u, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


func _build_serif_font() -> Font:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Noto Serif SemiCondensed", "Noto Serif", "Georgia", "DejaVu Serif", "serif"])
	sf.font_weight = 600
	sf.allow_system_fallback = true
	return sf


func _ensure_ui() -> void:
	if _root != null:
		return
	_serif_font = _build_serif_font()

	_root = Control.new()
	_root.name = &"DeathOverlayRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_root)

	_scrim = ColorRect.new()
	_scrim.name = &"VoidScrim"
	_scrim.color = Color(COL_VOID.r, COL_VOID.g, COL_VOID.b, 0.0)
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_scrim)

	# Smoked oxblood-to-void horizontal center veil (Sekiro / Dark Souls band feel)
	var band_grad := Gradient.new()
	band_grad.offsets = PackedFloat32Array([0.0, 0.22, 0.50, 0.78, 1.0])
	band_grad.colors = PackedColorArray([
		Color(0.035, 0.008, 0.014, 0.0),
		Color(0.068, 0.016, 0.024, 0.88),
		Color(0.048, 0.010, 0.018, 0.94),
		Color(0.068, 0.016, 0.024, 0.88),
		Color(0.035, 0.008, 0.014, 0.0),
	])
	var band_tex := GradientTexture2D.new()
	band_tex.gradient = band_grad
	band_tex.width = 8
	band_tex.height = 128
	band_tex.fill_from = Vector2(0.5, 0.0)
	band_tex.fill_to = Vector2(0.5, 1.0)

	_band_rect = TextureRect.new()
	_band_rect.name = &"DeathVeilBand"
	_band_rect.texture = band_tex
	_band_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_band_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_band_rect.anchor_left = 0.0
	_band_rect.anchor_right = 1.0
	_band_rect.anchor_top = 0.29
	_band_rect.anchor_bottom = 0.71
	_band_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_band_rect)

	# Hairline crimson-oxblood framing rules sweeping outward from center
	_top_rule = ColorRect.new()
	_top_rule.name = &"TopCrimsonRule"
	_top_rule.color = COL_RULE_CRIMSON
	_top_rule.anchor_left = 0.14
	_top_rule.anchor_right = 0.86
	_top_rule.anchor_top = 0.36
	_top_rule.anchor_bottom = 0.36
	_top_rule.offset_top = 0.0
	_top_rule.offset_bottom = 2.0
	_top_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_top_rule)

	_bot_rule = ColorRect.new()
	_bot_rule.name = &"BottomCrimsonRule"
	_bot_rule.color = COL_RULE_CRIMSON
	_bot_rule.anchor_left = 0.14
	_bot_rule.anchor_right = 0.86
	_bot_rule.anchor_top = 0.64
	_bot_rule.anchor_bottom = 0.64
	_bot_rule.offset_top = -2.0
	_bot_rule.offset_bottom = 0.0
	_bot_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_bot_rule)

	_quote_wrap = Control.new()
	_quote_wrap.name = &"QuoteWrap"
	_quote_wrap.anchor_left = 0.15
	_quote_wrap.anchor_right = 0.85
	_quote_wrap.anchor_top = 0.37
	_quote_wrap.anchor_bottom = 0.63
	_quote_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_quote_wrap)

	_quote_lbl = Label.new()
	_quote_lbl.name = &"DeathQuoteLabel"
	_quote_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_quote_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_quote_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_quote_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quote_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_quote_lbl.add_theme_font_override(&"font", _serif_font)
	_quote_lbl.add_theme_font_size_override(&"font_size", 26)
	_quote_lbl.add_theme_color_override(&"font_color", COL_QUOTE_BONE)
	_quote_lbl.add_theme_color_override(&"font_outline_color", COL_VOID)
	_quote_lbl.add_theme_color_override(&"font_shadow_color", COL_QUOTE_SHADOW)
	_quote_lbl.add_theme_constant_override(&"outline_size", 5)
	_quote_lbl.add_theme_constant_override(&"shadow_offset_x", 0)
	_quote_lbl.add_theme_constant_override(&"shadow_offset_y", 2)
	_quote_lbl.add_theme_constant_override(&"line_spacing", 8)
	_quote_wrap.add_child(_quote_lbl)

	_hint_lbl = Label.new()
	_hint_lbl.name = &"RiseHintLabel"
	_hint_lbl.text = "PRESS TO RISE"
	_hint_lbl.anchor_left = 0.25
	_hint_lbl.anchor_right = 0.75
	_hint_lbl.anchor_top = 0.74
	_hint_lbl.anchor_bottom = 0.80
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_lbl.add_theme_font_override(&"font", _serif_font)
	_hint_lbl.add_theme_font_size_override(&"font_size", 13)
	_hint_lbl.add_theme_color_override(&"font_color", COL_HINT_BONE)
	_hint_lbl.add_theme_color_override(&"font_outline_color", COL_VOID)
	_hint_lbl.add_theme_constant_override(&"outline_size", 3)
	_hint_lbl.modulate.a = 0.0
	_root.add_child(_hint_lbl)
