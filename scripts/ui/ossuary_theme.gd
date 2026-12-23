class_name OssuaryTheme
extends RefCounted
## Centralized Visual Bible 02 ("Sadistic Oxblood & Corpse-Fog") UI theme builder.
## Strict GDScript 2.0 static typing, zero coroutines, zero static Resource caching.

const COL_VOID := Color("#040305")
const COL_SHADOW := Color("#0C0609")
const COL_OXBLOOD := Color("#170A0F")
const COL_MAROON := Color("#261118")
const COL_RIM := Color("#371921")
const COL_SEEP := Color("#4A2029")
const COL_PLUM := Color("#241A24")
const COL_BONE := Color("#7D857B")
const COL_BODY := Color("#D6DED8")
const COL_FOG_DEEP := Color("#0D1412")
const COL_FOG_MID := Color("#16211E")
const COL_FOG_LIGHT := Color("#22302B")
const COL_STONE_RIM := Color("#32423B")
const COL_CHITIN := Color("#4D4730")
const COL_CYAN := Color("#38F5FF")
const COL_WARN := Color("#A63434")

const COL_ZONE_HUB := Color("#7D857B")
const COL_ZONE_LAKE := Color("#38F5FF")
const COL_ZONE_FOREST := Color("#4D4730")
const COL_ZONE_ICE := Color("#6BA8A4")
const COL_ZONE_BLOODMOON := Color("#A63434")


static func make_frame_style(
	bg: Color,
	border: Color,
	border_w: int = 2,
	pad_x: int = 16,
	pad_y: int = 12
) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.border_width_left = border_w
	box.border_width_top = border_w
	box.border_width_right = border_w
	box.border_width_bottom = border_w
	box.corner_radius_top_left = 0
	box.corner_radius_top_right = 0
	box.corner_radius_bottom_right = 0
	box.corner_radius_bottom_left = 0
	box.content_margin_left = float(pad_x)
	box.content_margin_right = float(pad_x)
	box.content_margin_top = float(pad_y)
	box.content_margin_bottom = float(pad_y)
	box.anti_aliasing = false
	return box


static func _make_focus_style(bg: Color, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var box := make_frame_style(bg, COL_CYAN, 2, pad_x, pad_y)
	box.border_width_left = 4
	return box


static func _make_bar_style(bg: Color, border: Color, pad_x: int = 4, pad_y: int = 4) -> StyleBoxFlat:
	return make_frame_style(bg, border, 1, pad_x, pad_y)


static func _make_slider_grabber(fill: Color, border: Color, notch: Color) -> ImageTexture:
	var img := Image.create(10, 20, false, Image.FORMAT_RGBA8)
	img.fill(fill)
	for x: int in range(10):
		img.set_pixel(x, 0, border)
		img.set_pixel(x, 19, border)
	for y: int in range(20):
		img.set_pixel(0, y, border)
		img.set_pixel(9, y, border)
	for y: int in range(4, 16):
		img.set_pixel(4, y, notch)
		img.set_pixel(5, y, notch)
	return ImageTexture.create_from_image(img)


static func style_tab_button(btn: Button, is_active: bool) -> void:
	if btn == null:
		return
	if is_active:
		var act_normal := make_frame_style(COL_FOG_MID, COL_CYAN, 0, 16, 10)
		act_normal.border_width_bottom = 3
		var act_hover := make_frame_style(COL_FOG_LIGHT, COL_CYAN, 0, 16, 10)
		act_hover.border_width_bottom = 3
		var act_focus := make_frame_style(COL_FOG_LIGHT, COL_CYAN, 2, 16, 10)
		act_focus.border_width_bottom = 4
		btn.add_theme_stylebox_override(&"normal", act_normal)
		btn.add_theme_stylebox_override(&"hover", act_hover)
		btn.add_theme_stylebox_override(&"pressed", act_hover)
		btn.add_theme_stylebox_override(&"focus", act_focus)
		btn.add_theme_color_override(&"font_color", COL_CYAN)
		btn.add_theme_color_override(&"font_hover_color", COL_CYAN)
		btn.add_theme_color_override(&"font_focus_color", COL_CYAN)
	else:
		btn.add_theme_stylebox_override(&"normal", make_frame_style(COL_OXBLOOD, COL_RIM, 2, 16, 10))
		btn.add_theme_stylebox_override(&"hover", make_frame_style(COL_MAROON, COL_SEEP, 2, 16, 10))
		btn.add_theme_stylebox_override(&"pressed", make_frame_style(COL_FOG_DEEP, COL_STONE_RIM, 2, 16, 10))
		btn.add_theme_stylebox_override(&"focus", _make_focus_style(COL_MAROON, 16, 10))
		btn.add_theme_color_override(&"font_color", COL_BONE)
		btn.add_theme_color_override(&"font_hover_color", COL_BODY)
		btn.add_theme_color_override(&"font_focus_color", COL_CYAN)


static func play_ui_tick(ctx: Node, is_confirm: bool = false) -> void:
	if ctx == null or not ctx.is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	var ad: Node = ctx.get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx"):
		if is_confirm:
			ad.call(&"play_sfx", &"pickup_vial_clink", -18.0, 0.02, &"UI", 0.92)
		else:
			ad.call(&"play_sfx", &"pickup_vial_clink", -24.0, 0.03, &"UI", 1.28)


static func wire_button_feedback(btn: Button, use_chevron: bool = true) -> void:
	if btn == null or btn.has_meta(&"_feedback_wired"):
		return
	btn.set_meta(&"_feedback_wired", true)
	btn.set_meta(&"_base_text", btn.text)
	btn.set_meta(&"_use_chevron", use_chevron)
	btn.focus_entered.connect(func() -> void:
		if bool(btn.get_meta(&"_use_chevron", false)):
			btn.text = "> " + String(btn.get_meta(&"_base_text", btn.text))
		play_ui_tick(btn, false)
	)
	btn.focus_exited.connect(func() -> void:
		if bool(btn.get_meta(&"_use_chevron", false)):
			btn.text = String(btn.get_meta(&"_base_text", btn.text))
	)
	btn.pressed.connect(func() -> void:
		play_ui_tick(btn, true)
	)


static func update_button_base_text(btn: Button, new_text: String) -> void:
	if btn == null:
		return
	btn.set_meta(&"_base_text", new_text)
	var use_chev: bool = bool(btn.get_meta(&"_use_chevron", false))
	btn.text = ("> " + new_text) if (use_chev and btn.has_focus()) else new_text


static func format_playtime(seconds: float) -> String:
	var total_sec: int = maxi(0, int(floorf(seconds)))
	var hours: int = total_sec / 3600
	var minutes: int = (total_sec % 3600) / 60
	var secs: int = total_sec % 60
	if hours > 0:
		return "%02d:%02d:%02d" % [hours, minutes, secs]
	return "%02d:%02d" % [minutes, secs]


static func build_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 15

	# PanelContainer
	theme.set_stylebox(&"panel", &"PanelContainer", make_frame_style(COL_SHADOW, COL_RIM, 2, 16, 12))

	# Label
	theme.set_color(&"font_color", &"Label", COL_BODY)
	theme.set_color(&"font_shadow_color", &"Label", COL_VOID)
	theme.set_color(&"font_outline_color", &"Label", COL_VOID)
	theme.set_constant(&"shadow_offset_x", &"Label", 1)
	theme.set_constant(&"shadow_offset_y", &"Label", 1)
	theme.set_constant(&"outline_size", &"Label", 2)

	# Button
	var btn_normal := make_frame_style(COL_OXBLOOD, COL_RIM, 2, 14, 9)
	var btn_hover := make_frame_style(COL_MAROON, COL_SEEP, 2, 14, 9)
	var btn_focus := _make_focus_style(COL_FOG_MID, 14, 9)
	var btn_pressed := make_frame_style(COL_FOG_DEEP, COL_CYAN, 2, 14, 9)
	var btn_disabled := make_frame_style(COL_VOID, COL_PLUM, 2, 14, 9)

	theme.set_stylebox(&"normal", &"Button", btn_normal)
	theme.set_stylebox(&"hover", &"Button", btn_hover)
	theme.set_stylebox(&"focus", &"Button", btn_focus)
	theme.set_stylebox(&"pressed", &"Button", btn_pressed)
	theme.set_stylebox(&"disabled", &"Button", btn_disabled)
	theme.set_color(&"font_color", &"Button", COL_BODY)
	theme.set_color(&"font_hover_color", &"Button", COL_BODY)
	theme.set_color(&"font_focus_color", &"Button", COL_CYAN)
	theme.set_color(&"font_pressed_color", &"Button", COL_CYAN)
	theme.set_color(&"font_disabled_color", &"Button", COL_BONE)
	theme.set_color(&"font_outline_color", &"Button", COL_VOID)
	theme.set_constant(&"outline_size", &"Button", 2)

	# CheckButton
	theme.set_stylebox(&"normal", &"CheckButton", make_frame_style(COL_OXBLOOD, COL_RIM, 2, 12, 8))
	theme.set_stylebox(&"hover", &"CheckButton", make_frame_style(COL_MAROON, COL_SEEP, 2, 12, 8))
	theme.set_stylebox(&"focus", &"CheckButton", _make_focus_style(COL_FOG_MID, 12, 8))
	theme.set_stylebox(&"pressed", &"CheckButton", make_frame_style(COL_FOG_MID, COL_CYAN, 2, 12, 8))
	theme.set_stylebox(&"disabled", &"CheckButton", make_frame_style(COL_VOID, COL_PLUM, 2, 12, 8))
	theme.set_color(&"font_color", &"CheckButton", COL_BODY)
	theme.set_color(&"font_hover_color", &"CheckButton", COL_BODY)
	theme.set_color(&"font_focus_color", &"CheckButton", COL_CYAN)
	theme.set_color(&"font_pressed_color", &"CheckButton", COL_CYAN)
	theme.set_color(&"font_disabled_color", &"CheckButton", COL_BONE)

	# HSlider (0px sharp rectangular pixel grabbers, high-contrast track fill)
	var slider_track := make_frame_style(COL_VOID, COL_RIM, 2, 0, 5)
	var slider_fill := make_frame_style(COL_STONE_RIM, COL_BONE, 1, 0, 4)
	var slider_focus_fill := make_frame_style(Color("#1C484D"), COL_CYAN, 1, 0, 4)
	theme.set_stylebox(&"slider", &"HSlider", slider_track)
	theme.set_stylebox(&"grabber_area", &"HSlider", slider_fill)
	theme.set_stylebox(&"grabber_area_highlight", &"HSlider", slider_focus_fill)
	theme.set_icon(&"grabber", &"HSlider", _make_slider_grabber(COL_MAROON, COL_BONE, COL_BODY))
	theme.set_icon(&"grabber_highlight", &"HSlider", _make_slider_grabber(COL_FOG_MID, COL_CYAN, COL_CYAN))
	theme.set_icon(&"grabber_disabled", &"HSlider", _make_slider_grabber(COL_VOID, COL_PLUM, COL_RIM))
	theme.set_constant(&"center_grabber", &"HSlider", 0)
	theme.set_constant(&"grabber_offset", &"HSlider", 0)

	# ScrollContainer & ScrollBars
	theme.set_stylebox(&"panel", &"ScrollContainer", make_frame_style(COL_VOID, COL_RIM, 2, 6, 6))
	var sb_track := _make_bar_style(COL_VOID, COL_PLUM, 3, 3)
	var sb_grabber := _make_bar_style(COL_RIM, COL_SEEP, 3, 3)
	var sb_hover := _make_bar_style(COL_STONE_RIM, COL_CYAN, 3, 3)
	var sb_pressed := _make_bar_style(COL_FOG_LIGHT, COL_CYAN, 3, 3)
	for bar_type in [&"VScrollBar", &"HScrollBar"]:
		theme.set_stylebox(&"scroll", bar_type, sb_track)
		theme.set_stylebox(&"scroll_focus", bar_type, sb_track)
		theme.set_stylebox(&"grabber", bar_type, sb_grabber)
		theme.set_stylebox(&"grabber_highlight", bar_type, sb_hover)
		theme.set_stylebox(&"grabber_pressed", bar_type, sb_pressed)

	# TabBar
	theme.set_stylebox(&"tab_unselected", &"TabBar", make_frame_style(COL_OXBLOOD, COL_RIM, 2, 14, 8))
	theme.set_stylebox(&"tab_hovered", &"TabBar", make_frame_style(COL_MAROON, COL_SEEP, 2, 14, 8))
	theme.set_stylebox(&"tab_selected", &"TabBar", _make_focus_style(COL_FOG_MID, 14, 8))
	theme.set_stylebox(&"tab_focus", &"TabBar", _make_focus_style(COL_FOG_MID, 14, 8))
	theme.set_stylebox(&"tab_disabled", &"TabBar", make_frame_style(COL_VOID, COL_PLUM, 2, 14, 8))
	theme.set_color(&"font_unselected_color", &"TabBar", COL_BONE)
	theme.set_color(&"font_hovered_color", &"TabBar", COL_BODY)
	theme.set_color(&"font_selected_color", &"TabBar", COL_CYAN)
	theme.set_color(&"font_disabled_color", &"TabBar", COL_PLUM)
	theme.set_constant(&"h_separation", &"TabBar", 6)

	# HSeparator
	var sep_box := StyleBoxFlat.new()
	sep_box.bg_color = COL_RIM
	sep_box.content_margin_top = 1.0
	sep_box.content_margin_bottom = 1.0
	theme.set_stylebox(&"separator", &"HSeparator", sep_box)
	theme.set_constant(&"separation", &"HSeparator", 8)

	return theme
