class_name SavageRunHUD
extends CanvasLayer
## Minimal diegetic monochrome + toxic-green (#39FF14) HUD for Savage Run.
## Displays 2-hit health pips, speedrun clock (MM:SS.mmm), sector indicator (01/05-05/05),
## death counter, 1-hit remaining edge danger vignette, crisp 0.45s death flash,
## and HUSK SURVIVED end-of-run split/rank card.
##
## Strictly typed GDScript 2.0, zero coroutines.

signal restart_requested
signal menu_requested

const COL_TOXIC_GREEN := Color("#39FF14")
const COL_TOXIC_DIM := Color(0.224, 1.0, 0.078, 0.32)
const COL_MONO_WHITE := Color("#E6ECE8")
const COL_MONO_BONE := Color("#8A948E")
const COL_MONO_DARK := Color("#080A09")
const COL_VOID := Color("#030404")
const COL_DANGER_RED := Color("#D92B2B")
const COL_OXBLOOD := Color("#4A1116")

var _hits: int = 2
var _max_hits: int = 2
var _clock_sec: float = 0.0
var _deaths: int = 0
var _sector_idx: int = 1
var _sector_total: int = 5
var _sector_tag: String = "SECTOR 01 // SUNKEN BUNKER"
var _light_val: float = 100.0
var _light_max: float = 100.0
var _xdim_active: bool = false
var _stored_form: StringName = &""
var _active_form: StringName = &""
var _form_time: float = 0.0
var _form_cd: float = 0.0
var _pebbles: int = 6
var _consume_type: StringName = &""
var _restart_hold_ratio: float = 0.0
var _shatter_timer: float = 0.0
var _pulse_phase: float = 0.0

var _root: Control = null
var _danger_vignette: DangerVignetteDraw = null
var _pips_draw: HealthPipsDraw = null
var _hit_status_lbl: Label = null
var _light_lbl: Label = null
var _form_lbl: Label = null
var _sector_lbl: Label = null
var _sector_count_lbl: Label = null
var _clock_lbl: Label = null
var _death_lbl: Label = null
var _restart_lbl: Label = null
var _death_flash_panel: Control = null
var _death_quote_lbl: Label = null
var _end_card_panel: Control = null
var _end_rank_lbl: Label = null
var _end_time_lbl: Label = null
var _end_deaths_lbl: Label = null
var _end_splits_lbl: Label = null
var _end_retry_btn: Button = null
var _end_menu_btn: Button = null


class HealthPipsDraw extends Control:
	var hits: int = 2
	var max_hits: int = 2
	var light_ratio: float = 1.0
	var xdim_active: bool = false
	var shatter_t: float = 0.0
	var pulse_t: float = 0.0

	func _draw() -> void:
		# Two bold crisp geometric pips (26x22 px)
		var pip_w: float = 28.0
		var pip_h: float = 20.0
		var gap: float = 10.0
		var danger: bool = hits == 1
		var pulse: float = 0.5 + 0.5 * sin(pulse_t * 9.0)

		for i: int in range(max_hits):
			var x0: float = float(i) * (pip_w + gap)
			var rect := Rect2(Vector2(x0, 0.0), Vector2(pip_w, pip_h))
			var intact: bool = i < hits

			draw_rect(Rect2(rect.position - Vector2(2.0, 2.0), rect.size + Vector2(4.0, 4.0)), COL_VOID)
			if intact:
				var border_col: Color = COL_DANGER_RED if (danger and pulse > 0.45) else COL_TOXIC_GREEN
				var fill_col: Color = COL_MONO_WHITE if danger else COL_TOXIC_GREEN
				draw_rect(Rect2(rect.position - Vector2(1.0, 1.0), rect.size + Vector2(2.0, 2.0)), border_col)
				draw_rect(rect, fill_col)
				draw_rect(Rect2(rect.position + Vector2(3.0, 3.0), Vector2(pip_w - 6.0, 4.0)), Color(1.0, 1.0, 1.0, 0.45))
			else:
				# Shattered pip silhouette with crimson fracture diagonal
				var jitter: Vector2 = Vector2(sin(shatter_t * 70.0) * 2.0, cos(shatter_t * 60.0) * 2.0) if shatter_t > 0.0 else Vector2.ZERO
				var srect := Rect2(rect.position + jitter, rect.size)
				draw_rect(Rect2(srect.position - Vector2(1.0, 1.0), srect.size + Vector2(2.0, 2.0)), COL_DANGER_RED)
				draw_rect(srect, Color(0.08, 0.02, 0.03, 0.90))
				draw_line(srect.position + Vector2(3.0, 3.0), srect.position + srect.size - Vector2(3.0, 3.0), COL_DANGER_RED, 2.0)
				draw_line(srect.position + Vector2(srect.size.x - 3.0, 3.0), srect.position + Vector2(3.0, srect.size.y - 3.0), COL_DANGER_RED, 2.0)

		# Slim Light / X-Dim bar underneath (y = 28)
		var bar_pos := Vector2(0.0, 28.0)
		var bar_size := Vector2(180.0, 7.0)
		draw_rect(Rect2(bar_pos - Vector2(1.0, 1.0), bar_size + Vector2(2.0, 2.0)), COL_VOID)
		draw_rect(Rect2(bar_pos, bar_size), COL_MONO_DARK)
		if xdim_active:
			draw_rect(Rect2(bar_pos - Vector2(1.0, 1.0), bar_size + Vector2(2.0, 2.0)), COL_MONO_BONE)
			for n: int in range(1, 4):
				var nx: float = roundf(bar_size.x * float(n) * 0.25)
				draw_rect(Rect2(Vector2(nx, bar_pos.y + 1.0), Vector2(2.0, bar_size.y - 2.0)), COL_MONO_WHITE)
		else:
			var fill_w: float = roundf(bar_size.x * clampf(light_ratio, 0.0, 1.0))
			var lcol: Color = COL_DANGER_RED if light_ratio <= 0.22 else (COL_MONO_WHITE if light_ratio <= 0.55 else COL_TOXIC_GREEN)
			if fill_w > 0.0:
				draw_rect(Rect2(bar_pos, Vector2(fill_w, bar_size.y)), lcol)


class DangerVignetteDraw extends Control:
	var active: bool = false
	var pulse_t: float = 0.0
	var shatter_t: float = 0.0

	func _draw() -> void:
		if not active and shatter_t <= 0.0:
			return
		var vp: Vector2 = size
		if vp.x <= 4.0 or vp.y <= 4.0:
			return
		var p: float = 0.5 + 0.5 * sin(pulse_t * 7.5)
		var base_a: float = lerpf(0.28, 0.58, p) if active else 0.0
		var flash_a: float = clampf(shatter_t * 1.4, 0.0, 0.65)
		var edge_a: float = clampf(maxf(base_a, flash_a), 0.0, 0.72)

		var band: float = 34.0
		var red_edge := Color(COL_DANGER_RED.r, COL_DANGER_RED.g, COL_DANGER_RED.b, edge_a)
		var dark_edge := Color(0.05, 0.01, 0.02, edge_a * 0.75)

		# Outer dark frame + inner pulsing crimson warning frame
		draw_rect(Rect2(Vector2(0.0, 0.0), Vector2(vp.x, band)), dark_edge)
		draw_rect(Rect2(Vector2(0.0, vp.y - band), Vector2(vp.x, band)), dark_edge)
		draw_rect(Rect2(Vector2(0.0, band), Vector2(band, vp.y - band * 2.0)), dark_edge)
		draw_rect(Rect2(Vector2(vp.x - band, band), Vector2(band, vp.y - band * 2.0)), dark_edge)

		draw_rect(Rect2(Vector2(0.0, 0.0), Vector2(vp.x, 5.0)), red_edge)
		draw_rect(Rect2(Vector2(0.0, vp.y - 5.0), Vector2(vp.x, 5.0)), red_edge)
		draw_rect(Rect2(Vector2(0.0, 0.0), Vector2(5.0, vp.y)), red_edge)
		draw_rect(Rect2(Vector2(vp.x - 5.0, 0.0), Vector2(5.0, vp.y)), red_edge)

		# Corner tactical brackets
		var arm: float = 42.0
		var ins: float = 12.0
		draw_line(Vector2(ins, ins), Vector2(ins + arm, ins), red_edge, 2.5)
		draw_line(Vector2(ins, ins), Vector2(ins, ins + arm), red_edge, 2.5)
		draw_line(Vector2(vp.x - ins, ins), Vector2(vp.x - ins - arm, ins), red_edge, 2.5)
		draw_line(Vector2(vp.x - ins, ins), Vector2(vp.x - ins, ins + arm), red_edge, 2.5)
		draw_line(Vector2(ins, vp.y - ins), Vector2(ins + arm, vp.y - ins), red_edge, 2.5)
		draw_line(Vector2(ins, vp.y - ins), Vector2(ins, vp.y - ins - arm), red_edge, 2.5)
		draw_line(Vector2(vp.x - ins, vp.y - ins), Vector2(vp.x - ins - arm, vp.y - ins), red_edge, 2.5)
		draw_line(Vector2(vp.x - ins, vp.y - ins), Vector2(vp.x - ins, vp.y - ins - arm), red_edge, 2.5)


func _ready() -> void:
	layer = 16
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_refresh_labels()


func _process(delta: float) -> void:
	var raw_dt: float = clampf(delta / maxf(Engine.time_scale, 0.0001), 0.0, 0.05)
	_pulse_phase = fmod(_pulse_phase + raw_dt, 3600.0)
	if _shatter_timer > 0.0:
		_shatter_timer = maxf(0.0, _shatter_timer - raw_dt)
	if _pips_draw != null:
		_pips_draw.pulse_t = _pulse_phase
		_pips_draw.shatter_t = _shatter_timer
		if _hits == 1 or _shatter_timer > 0.0:
			_pips_draw.queue_redraw()
	if _danger_vignette != null:
		_danger_vignette.pulse_t = _pulse_phase
		_danger_vignette.shatter_t = _shatter_timer
		_danger_vignette.active = (_hits == 1)
		if _hits == 1 or _shatter_timer > 0.0:
			_danger_vignette.queue_redraw()


func set_hits(hits: int, max_hits: int) -> void:
	_hits = maxi(0, hits)
	_max_hits = maxi(1, max_hits)
	if _hits >= _max_hits:
		_shatter_timer = 0.0
	if _pips_draw != null:
		_pips_draw.hits = _hits
		_pips_draw.max_hits = _max_hits
		_pips_draw.shatter_t = _shatter_timer
		_pips_draw.queue_redraw()
	if _danger_vignette != null:
		_danger_vignette.active = (_hits == 1)
		_danger_vignette.shatter_t = _shatter_timer
		_danger_vignette.queue_redraw()
	_refresh_labels()


func trigger_hit_shatter() -> void:
	_shatter_timer = 0.42
	if _pips_draw != null:
		_pips_draw.shatter_t = _shatter_timer
		_pips_draw.queue_redraw()
	if _danger_vignette != null:
		_danger_vignette.shatter_t = _shatter_timer
		_danger_vignette.queue_redraw()


func set_clock(seconds: float) -> void:
	_clock_sec = maxf(0.0, seconds)
	if _clock_lbl != null:
		_clock_lbl.text = SavageRunManager.format_time_ms(_clock_sec)


func set_deaths(count: int) -> void:
	_deaths = maxi(0, count)
	if _death_lbl != null:
		_death_lbl.text = "DEATHS: %d" % _deaths


func set_sector(idx: int, total: int, tag: String) -> void:
	_sector_idx = idx
	_sector_total = total
	_sector_tag = tag
	if _sector_lbl != null:
		_sector_lbl.text = _sector_tag
	if _sector_count_lbl != null:
		_sector_count_lbl.text = "%02d/%02d" % [_sector_idx, _sector_total]


func set_light_state(cur_light: float, max_light: float, xdim: bool) -> void:
	_light_val = maxf(0.0, cur_light)
	_light_max = maxf(1.0, max_light)
	_xdim_active = xdim
	if _pips_draw != null:
		_pips_draw.light_ratio = _light_val / _light_max
		_pips_draw.xdim_active = _xdim_active
		_pips_draw.queue_redraw()
	_refresh_labels()


func set_combat_telemetry(stored_form: StringName, active_form: StringName, form_time: float, form_cd: float, pebbles: int, consume_type: StringName) -> void:
	_stored_form = stored_form
	_active_form = active_form
	_form_time = form_time
	_form_cd = form_cd
	_pebbles = pebbles
	_consume_type = consume_type
	_refresh_labels()


func set_restart_hold(ratio: float) -> void:
	_restart_hold_ratio = clampf(ratio, 0.0, 1.0)
	if _restart_lbl != null:
		_restart_lbl.visible = _restart_hold_ratio > 0.08
		if _restart_lbl.visible:
			_restart_lbl.text = "RESTARTING... %d%%" % int(roundf(_restart_hold_ratio * 100.0))


func show_death_flash(quote: String) -> void:
	if _death_flash_panel == null:
		return
	if _death_quote_lbl != null:
		_death_quote_lbl.text = "“%s”" % quote.strip_edges()
	_death_flash_panel.visible = true


func hide_death_flash() -> void:
	if _death_flash_panel != null:
		_death_flash_panel.visible = false


func show_end_card(clear_sec: float, deaths: int, rank: String, splits: Array[float], sectors: Array[Dictionary]) -> void:
	if _end_card_panel == null:
		return
	if _end_rank_lbl != null:
		_end_rank_lbl.text = "RANK // %s" % rank
		var rcol: Color = COL_TOXIC_GREEN if rank == "SAVAGE" else (COL_MONO_WHITE if rank == "SURVIVOR" else COL_MONO_BONE)
		_end_rank_lbl.add_theme_color_override(&"font_color", rcol)
	if _end_time_lbl != null:
		_end_time_lbl.text = "CLEAR TIME   %s" % SavageRunManager.format_time_ms(clear_sec)
	if _end_deaths_lbl != null:
		_end_deaths_lbl.text = "DEATHS       %d" % deaths
	if _end_splits_lbl != null:
		var lines: PackedStringArray = []
		for i: int in range(mini(splits.size(), sectors.size())):
			var s_tag: String = String(sectors[i]["tag"])
			lines.append("%s  —  %s" % [s_tag, SavageRunManager.format_time_ms(splits[i])])
		_end_splits_lbl.text = "\n".join(lines)
	_end_card_panel.visible = true
	if _end_retry_btn != null:
		_end_retry_btn.grab_focus()


func hide_end_card() -> void:
	if _end_card_panel != null:
		_end_card_panel.visible = false


func is_danger_vignette_active() -> bool:
	return _danger_vignette != null and _danger_vignette.active


func is_end_card_visible() -> bool:
	return _end_card_panel != null and _end_card_panel.visible


func _refresh_labels() -> void:
	if _hit_status_lbl != null:
		if _hits == 1:
			_hit_status_lbl.text = "1 HIT // FATAL"
			_hit_status_lbl.add_theme_color_override(&"font_color", COL_DANGER_RED)
		elif _hits == 0:
			_hit_status_lbl.text = "HUSK BROKEN"
			_hit_status_lbl.add_theme_color_override(&"font_color", COL_DANGER_RED)
		else:
			_hit_status_lbl.text = "2 / 2 HITS"
			_hit_status_lbl.add_theme_color_override(&"font_color", COL_TOXIC_GREEN)

	if _light_lbl != null:
		if _xdim_active:
			_light_lbl.text = "X-DIM // 0 LIGHT  |  PEBBLES %d" % _pebbles
			_light_lbl.add_theme_color_override(&"font_color", COL_MONO_WHITE)
		else:
			_light_lbl.text = "LIGHT %d  |  PEBBLES %d" % [int(roundf(_light_val)), _pebbles]
			_light_lbl.add_theme_color_override(&"font_color", COL_MONO_BONE)

	if _form_lbl != null:
		if not _consume_type.is_empty():
			_form_lbl.visible = true
			_form_lbl.text = "[E] CONSUME %s" % String(_consume_type).to_upper()
			_form_lbl.add_theme_color_override(&"font_color", COL_TOXIC_GREEN)
		elif not _active_form.is_empty() and _form_time > 0.0:
			_form_lbl.visible = true
			_form_lbl.text = "%s %.1fs [R]" % [String(_active_form).to_upper(), _form_time]
			_form_lbl.add_theme_color_override(&"font_color", COL_TOXIC_GREEN)
		elif _form_cd > 0.0:
			_form_lbl.visible = true
			_form_lbl.text = "MORPH CD %.1fs" % _form_cd
			_form_lbl.add_theme_color_override(&"font_color", COL_MONO_BONE)
		elif not _stored_form.is_empty():
			_form_lbl.visible = true
			_form_lbl.text = "FORM: %s [R]" % String(_stored_form).to_upper()
			_form_lbl.add_theme_color_override(&"font_color", COL_MONO_WHITE)
		else:
			_form_lbl.visible = false
			_form_lbl.text = ""


func _build_ui() -> void:
	_root = Control.new()
	_root.name = &"SavageHUDRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_danger_vignette = DangerVignetteDraw.new()
	_danger_vignette.name = &"DangerVignette"
	_danger_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_danger_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_danger_vignette)

	# Top-Left Panel (2-hit pips + Light + Form)
	var tl_box := PanelContainer.new()
	tl_box.name = &"TopLeftTelemetry"
	tl_box.position = Vector2(24.0, 18.0)
	tl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl_box.add_theme_stylebox_override(&"panel", _make_hud_box(COL_MONO_DARK, Color(0.224, 1.0, 0.078, 0.45), 1, 12, 10))
	_root.add_child(tl_box)

	var tl_col := VBoxContainer.new()
	tl_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl_col.add_theme_constant_override(&"separation", 4)
	tl_box.add_child(tl_col)

	var pip_row := HBoxContainer.new()
	pip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pip_row.add_theme_constant_override(&"separation", 12)
	tl_col.add_child(pip_row)

	_pips_draw = HealthPipsDraw.new()
	_pips_draw.name = &"HealthPipsDraw"
	_pips_draw.custom_minimum_size = Vector2(182.0, 38.0)
	_pips_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pip_row.add_child(_pips_draw)

	_hit_status_lbl = _make_label(&"HitStatusLabel", "2 / 2 HITS", 13, COL_TOXIC_GREEN)
	pip_row.add_child(_hit_status_lbl)

	_light_lbl = _make_label(&"LightStatusLabel", "LIGHT 100  |  PEBBLES 6", 12, COL_MONO_BONE)
	tl_col.add_child(_light_lbl)

	_form_lbl = _make_label(&"FormStatusLabel", "", 12, COL_TOXIC_GREEN)
	_form_lbl.visible = false
	tl_col.add_child(_form_lbl)

	# Top-Center Sector Tag Pill
	var tc_wrap := CenterContainer.new()
	tc_wrap.name = &"TopCenterSectorWrap"
	tc_wrap.anchor_left = 0.25
	tc_wrap.anchor_right = 0.75
	tc_wrap.anchor_top = 0.0
	tc_wrap.anchor_bottom = 0.0
	tc_wrap.offset_top = 18.0
	tc_wrap.offset_bottom = 66.0
	tc_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(tc_wrap)

	var tc_box := PanelContainer.new()
	tc_box.name = &"SectorTagPanel"
	tc_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tc_box.add_theme_stylebox_override(&"panel", _make_hud_box(COL_MONO_DARK, COL_MONO_BONE, 1, 16, 6))
	tc_wrap.add_child(tc_box)

	var tc_row := HBoxContainer.new()
	tc_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tc_row.add_theme_constant_override(&"separation", 12)
	tc_box.add_child(tc_row)

	_sector_count_lbl = _make_label(&"SectorCountLabel", "01/05", 13, COL_TOXIC_GREEN)
	tc_row.add_child(_sector_count_lbl)

	_sector_lbl = _make_label(&"SectorTagLabel", _sector_tag, 13, COL_MONO_WHITE)
	tc_row.add_child(_sector_lbl)

	# Top-Right Speedrun Clock & Death Counter
	var tr_box := PanelContainer.new()
	tr_box.name = &"TopRightClock"
	tr_box.anchor_left = 1.0
	tr_box.anchor_right = 1.0
	tr_box.anchor_top = 0.0
	tr_box.anchor_bottom = 0.0
	tr_box.offset_left = -252.0
	tr_box.offset_right = -24.0
	tr_box.offset_top = 18.0
	tr_box.offset_bottom = 96.0
	tr_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr_box.add_theme_stylebox_override(&"panel", _make_hud_box(COL_MONO_DARK, Color(0.224, 1.0, 0.078, 0.45), 1, 14, 8))
	_root.add_child(tr_box)

	var tr_col := VBoxContainer.new()
	tr_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr_col.add_theme_constant_override(&"separation", 2)
	tr_box.add_child(tr_col)

	_clock_lbl = _make_label(&"SpeedrunClockLabel", "00:00.000", 24, COL_TOXIC_GREEN)
	_clock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tr_col.add_child(_clock_lbl)

	var sub_row := HBoxContainer.new()
	sub_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_row.alignment = BoxContainer.ALIGNMENT_END
	sub_row.add_theme_constant_override(&"separation", 14)
	tr_col.add_child(sub_row)

	_restart_lbl = _make_label(&"RestartHoldLabel", "", 11, COL_TOXIC_GREEN)
	_restart_lbl.visible = false
	sub_row.add_child(_restart_lbl)

	_death_lbl = _make_label(&"DeathCounterLabel", "DEATHS: 0", 12, COL_MONO_WHITE)
	_death_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sub_row.add_child(_death_lbl)

	# Crisp 0.45s Death Flash Card
	_death_flash_panel = Control.new()
	_death_flash_panel.name = &"DeathFlashOverlay"
	_death_flash_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death_flash_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_flash_panel.visible = false
	_root.add_child(_death_flash_panel)

	var df_scrim := ColorRect.new()
	df_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	df_scrim.color = Color(0.03, 0.008, 0.012, 0.78)
	df_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_flash_panel.add_child(df_scrim)

	var df_band := ColorRect.new()
	df_band.anchor_left = 0.0
	df_band.anchor_right = 1.0
	df_band.anchor_top = 0.37
	df_band.anchor_bottom = 0.63
	df_band.color = Color(0.06, 0.015, 0.02, 0.94)
	df_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_flash_panel.add_child(df_band)

	var df_rule_top := ColorRect.new()
	df_rule_top.anchor_left = 0.14
	df_rule_top.anchor_right = 0.86
	df_rule_top.anchor_top = 0.37
	df_rule_top.anchor_bottom = 0.37
	df_rule_top.offset_bottom = 2.0
	df_rule_top.color = COL_DANGER_RED
	df_rule_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_flash_panel.add_child(df_rule_top)

	var df_rule_bot := ColorRect.new()
	df_rule_bot.anchor_left = 0.14
	df_rule_bot.anchor_right = 0.86
	df_rule_bot.anchor_top = 0.63
	df_rule_bot.anchor_bottom = 0.63
	df_rule_bot.offset_top = -2.0
	df_rule_bot.color = COL_DANGER_RED
	df_rule_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_flash_panel.add_child(df_rule_bot)

	_death_quote_lbl = _make_label(&"SavageDeathQuoteLabel", "", 22, COL_MONO_WHITE)
	_death_quote_lbl.anchor_left = 0.16
	_death_quote_lbl.anchor_right = 0.84
	_death_quote_lbl.anchor_top = 0.39
	_death_quote_lbl.anchor_bottom = 0.57
	_death_quote_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_quote_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_death_quote_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_death_flash_panel.add_child(_death_quote_lbl)

	var df_skip := _make_label(&"SavageDeathSkipLabel", "[JUMP / ENTER] INSTANT RETRY", 11, COL_MONO_BONE)
	df_skip.anchor_left = 0.25
	df_skip.anchor_right = 0.75
	df_skip.anchor_top = 0.57
	df_skip.anchor_bottom = 0.62
	df_skip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_flash_panel.add_child(df_skip)

	# End-of-Run Summary Card (HUSK SURVIVED)
	_end_card_panel = Control.new()
	_end_card_panel.name = &"EndOfRunCard"
	_end_card_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_card_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_end_card_panel.visible = false
	_root.add_child(_end_card_panel)

	var ec_scrim := ColorRect.new()
	ec_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ec_scrim.color = Color(0.015, 0.02, 0.018, 0.86)
	_end_card_panel.add_child(ec_scrim)

	var ec_center := CenterContainer.new()
	ec_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_card_panel.add_child(ec_center)

	var ec_frame := PanelContainer.new()
	ec_frame.name = &"SummaryPanel"
	ec_frame.custom_minimum_size = Vector2(560.0, 0.0)
	ec_frame.add_theme_stylebox_override(&"panel", _make_hud_box(Color(0.03, 0.04, 0.035, 0.98), COL_TOXIC_GREEN, 2, 28, 24))
	ec_center.add_child(ec_frame)

	var ec_col := VBoxContainer.new()
	ec_col.add_theme_constant_override(&"separation", 10)
	ec_frame.add_child(ec_col)

	var ec_kicker := _make_label(&"EndKicker", "SAVAGE RUN // EXTRACTION COMPLETE", 12, COL_MONO_BONE)
	ec_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ec_col.add_child(ec_kicker)

	var ec_hdr := _make_label(&"EndHeader", "HUSK SURVIVED", 34, COL_TOXIC_GREEN)
	ec_hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ec_col.add_child(ec_hdr)

	var ec_rule := ColorRect.new()
	ec_rule.custom_minimum_size = Vector2(0.0, 2.0)
	ec_rule.color = COL_TOXIC_GREEN
	ec_col.add_child(ec_rule)

	_end_rank_lbl = _make_label(&"EndRankLabel", "RANK // SAVAGE", 20, COL_TOXIC_GREEN)
	_end_rank_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ec_col.add_child(_end_rank_lbl)

	_end_time_lbl = _make_label(&"EndTimeLabel", "CLEAR TIME   00:00.000", 18, COL_MONO_WHITE)
	_end_time_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ec_col.add_child(_end_time_lbl)

	_end_deaths_lbl = _make_label(&"EndDeathsLabel", "DEATHS       0", 16, COL_MONO_WHITE)
	_end_deaths_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ec_col.add_child(_end_deaths_lbl)

	var split_sep := ColorRect.new()
	split_sep.custom_minimum_size = Vector2(0.0, 1.0)
	split_sep.color = Color(0.54, 0.58, 0.56, 0.4)
	ec_col.add_child(split_sep)

	_end_splits_lbl = _make_label(&"EndSplitsLabel", "", 13, COL_MONO_BONE)
	_end_splits_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ec_col.add_child(_end_splits_lbl)

	var rank_hint := _make_label(&"RankThresholds", "<= 05:00 SAVAGE   |   <= 10:00 SURVIVOR   |   > 10:00 HUSK", 11, COL_MONO_BONE)
	rank_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ec_col.add_child(rank_hint)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override(&"separation", 16)
	ec_col.add_child(btn_row)

	_end_retry_btn = _make_action_button(&"RetryButton", "[R] RUN AGAIN")
	_end_retry_btn.pressed.connect(func() -> void: restart_requested.emit())
	btn_row.add_child(_end_retry_btn)

	_end_menu_btn = _make_action_button(&"MenuButton", "[ESC] MENU")
	_end_menu_btn.pressed.connect(func() -> void: menu_requested.emit())
	btn_row.add_child(_end_menu_btn)


func _make_label(lbl_name: StringName, text_val: String, font_sz: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.name = lbl_name
	lbl.text = text_val
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override(&"font_size", font_sz)
	lbl.add_theme_color_override(&"font_color", col)
	lbl.add_theme_color_override(&"font_outline_color", COL_VOID)
	lbl.add_theme_constant_override(&"outline_size", 3)
	return lbl


func _make_action_button(btn_name: StringName, text_val: String) -> Button:
	var btn := Button.new()
	btn.name = btn_name
	btn.text = text_val
	btn.custom_minimum_size = Vector2(210.0, 42.0)
	btn.focus_mode = Control.FOCUS_ALL
	btn.add_theme_font_size_override(&"font_size", 15)
	btn.add_theme_stylebox_override(&"normal", _make_hud_box(COL_MONO_DARK, COL_MONO_BONE, 1, 14, 8))
	btn.add_theme_stylebox_override(&"hover", _make_hud_box(Color(0.08, 0.14, 0.09, 0.95), COL_TOXIC_GREEN, 2, 14, 8))
	btn.add_theme_stylebox_override(&"focus", _make_hud_box(Color(0.08, 0.14, 0.09, 0.95), COL_TOXIC_GREEN, 2, 14, 8))
	btn.add_theme_color_override(&"font_color", COL_MONO_WHITE)
	btn.add_theme_color_override(&"font_focus_color", COL_TOXIC_GREEN)
	btn.add_theme_color_override(&"font_hover_color", COL_TOXIC_GREEN)
	return btn


func _make_hud_box(bg: Color, border: Color, bw: int, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(bg.r, bg.g, bg.b, 0.88 if bg.a > 0.95 else bg.a)
	box.border_color = border
	box.border_width_left = bw
	box.border_width_top = bw
	box.border_width_right = bw
	box.border_width_bottom = bw
	box.content_margin_left = float(pad_x)
	box.content_margin_right = float(pad_x)
	box.content_margin_top = float(pad_y)
	box.content_margin_bottom = float(pad_y)
	box.anti_aliasing = false
	return box
