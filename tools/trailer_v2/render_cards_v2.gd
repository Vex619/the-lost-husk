extends SceneTree
## Native 4K60 (3840x2160) kinetic title card renderer for The Lost Husk Trailer v2.
## Strict GDScript 2.0 static typing. Zero coroutines/await.
##
## Invoked via:
##   godot --path <proj_4k> --rendering-driver vulkan --fixed-fps 60 --disable-vsync \
##     --audio-driver Dummy --write-movie /var/tmp/tlh_trailer_v2/<shot_id>.avi \
##     --script res://tools/trailer_v2/render_cards_v2.gd -- \
##     --clip=<shot_id> [--status="COMING SOON"]

const BLUEPRINT_PATH: String = "res://tools/trailer_v2/director_blueprint.json"
const SHADER_PATH: String = "res://tools/trailer_v2/trailer_sdf_card_v2.gdshader"
const DISPLAY_FONT_PATH: String = "/usr/share/fonts/google-noto/NotoSerif-SemiCondensedBold.ttf"
const DISPLAY_REGULAR_PATH: String = "/usr/share/fonts/google-noto/NotoSerif-SemiCondensedMedium.ttf"
const MONO_FONT_PATH: String = "/home/dharmishthantal/.local/share/fonts/JetBrainsMonoNerd/JetBrainsMonoNerdFontMono-Regular.ttf"
const MONO_BOLD_PATH: String = "/home/dharmishthantal/.local/share/fonts/JetBrainsMonoNerd/JetBrainsMonoNerdFontMono-Bold.ttf"
const VIEW_SIZE: Vector2 = Vector2(1280.0, 720.0)
const RENDER_SIZE: Vector2 = Vector2(3840.0, 2160.0)

const COL_ABYSS: Color = Color("#040305")
const COL_BONE_WHITE: Color = Color("#D8E4DE")
const COL_FOG: Color = Color("#8D9E91")
const COL_CYAN: Color = Color("#38F5FF")
const COL_RUST: Color = Color("#A63434")
const COL_VERDIGRIS: Color = Color("#32423B")

var _clip_name: String = ""
var _status_text: String = "COMING SOON"
var _shot: Dictionary = {}
var _keep_frames: int = 120
var _warmup_frames: int = 12
var _card_mode: int = 1
var _frame: int = 0
var _initialized: bool = false

var _display_bold: FontFile = null
var _display_med: FontFile = null
var _mono_reg: FontFile = null
var _mono_bold: FontFile = null

var _layer: CanvasLayer = null
var _frame_root: Control = null
var _bg_rect: ColorRect = null
var _bg_mat: ShaderMaterial = null
var _fade_rect: ColorRect = null

var _line_a: Label = null
var _line_b: Label = null
var _tag_main: Label = null
var _tag_sub: Label = null
var _rule_l: ColorRect = null
var _rule_r: ColorRect = null
var _rule_center: ColorRect = null


func _init() -> void:
	seed(77702)
	_parse_args()
	_load_shot()
	root.size = Vector2i(int(RENDER_SIZE.x), int(RENDER_SIZE.y))


func _parse_args() -> void:
	var args := PackedStringArray()
	args.append_array(OS.get_cmdline_args())
	args.append_array(OS.get_cmdline_user_args())
	for raw: String in args:
		if raw.begins_with("--clip="):
			_clip_name = raw.substr("--clip=".length()).strip_edges()
		elif raw.begins_with("--status="):
			_status_text = raw.substr("--status=".length()).strip_edges()
	var env_status: String = OS.get_environment("TRAILER_STATUS").strip_edges()
	if not env_status.is_empty():
		_status_text = env_status


func _load_shot() -> void:
	if _clip_name.is_empty():
		push_error("Missing --clip=<shot_id>")
		quit(2)
		return
	var f: FileAccess = FileAccess.open(BLUEPRINT_PATH, FileAccess.READ)
	if f == null:
		push_error("Cannot open blueprint: %s" % BLUEPRINT_PATH)
		quit(2)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		push_error("Invalid blueprint JSON")
		quit(2)
		return
	var bp: Dictionary = parsed as Dictionary
	_warmup_frames = int(bp.get("warmup_frames", 12))
	var shots_v: Variant = bp.get("shots", [])
	if shots_v is Array:
		for s_var: Variant in shots_v as Array:
			if s_var is Dictionary:
				var sd: Dictionary = s_var as Dictionary
				if String(sd.get("id", "")) == _clip_name:
					_shot = sd
					break
	if _shot.is_empty() or String(_shot.get("kind", "")) != "card":
		push_error("Card shot not found in blueprint: %s" % _clip_name)
		quit(2)
		return
	_keep_frames = int(_shot.get("keep_frames", 120))
	_card_mode = int(_shot.get("card_mode", 1))


func _load_font(path: String) -> FontFile:
	if not FileAccess.file_exists(path):
		push_warning("Font missing: %s" % path)
		return null
	var f := FontFile.new()
	if f.load_dynamic_font(path) == OK:
		f.hinting = TextServer.HINTING_NORMAL
		f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		return f
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return null
	var fb := FontFile.new()
	fb.data = bytes
	fb.hinting = TextServer.HINTING_NORMAL
	fb.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	fb.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return fb


func _make_variation(base: FontFile, tracking: int) -> FontVariation:
	var fv := FontVariation.new()
	fv.base_font = base
	fv.spacing_glyph = tracking
	return fv


func _make_label(
	text_val: String,
	font_res: Font,
	font_size: int,
	color_val: Color,
	pos: Vector2,
	sz: Vector2,
	outline_sz: int = 0
) -> Label:
	var lbl := Label.new()
	lbl.text = text_val
	lbl.position = pos
	lbl.size = sz
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if font_res != null:
		lbl.add_theme_font_override(&"font", font_res)
	lbl.add_theme_font_size_override(&"font_size", font_size)
	lbl.add_theme_color_override(&"font_color", color_val)
	lbl.add_theme_color_override(&"font_shadow_color", Color(0.016, 0.012, 0.020, 0.85))
	lbl.add_theme_constant_override(&"shadow_offset_x", 0)
	lbl.add_theme_constant_override(&"shadow_offset_y", 6)
	lbl.add_theme_constant_override(&"shadow_outline_size", 10)
	if outline_sz > 0:
		lbl.add_theme_color_override(&"font_outline_color", Color(0.016, 0.012, 0.020, 0.72))
		lbl.add_theme_constant_override(&"outline_size", outline_sz)
	return lbl


func _build_ui() -> void:
	_display_bold = _load_font(DISPLAY_FONT_PATH)
	_display_med = _load_font(DISPLAY_REGULAR_PATH)
	_mono_reg = _load_font(MONO_FONT_PATH)
	_mono_bold = _load_font(MONO_BOLD_PATH)

	_layer = CanvasLayer.new()
	_layer.layer = 100
	root.add_child(_layer)

	# Full-screen pure 4K background & vector typography directly in 3840x2160 coordinates
	root.content_scale_size = Vector2i(int(RENDER_SIZE.x), int(RENDER_SIZE.y))
	print("CARD_V2_VIEWPORT root_size=%s vis=%s content_scale=%s" % [
		str(root.size), str(root.get_visible_rect().size), str(root.content_scale_size)
	])
	_frame_root = Control.new()
	_frame_root.position = Vector2.ZERO
	_frame_root.size = RENDER_SIZE
	_frame_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_frame_root)

	_bg_rect = ColorRect.new()
	_bg_rect.position = Vector2.ZERO
	_bg_rect.size = RENDER_SIZE
	_bg_rect.color = COL_ABYSS
	var shader_res: Shader = load(SHADER_PATH) as Shader
	if shader_res != null:
		_bg_mat = ShaderMaterial.new()
		_bg_mat.shader = shader_res
		_bg_mat.set_shader_parameter(&"card_mode", _card_mode)
		_bg_mat.set_shader_parameter(&"pixel_size", 3.0)
		_bg_mat.set_shader_parameter(&"quality_steps", 44)
		_bg_mat.set_shader_parameter(&"seed_val", 777.0 + float(_card_mode) * 19.0)
		_bg_rect.material = _bg_mat
	_frame_root.add_child(_bg_rect)

	var serif_wide: Font = _make_variation(_display_bold, 18) if _display_bold != null else null
	var serif_hero: Font = _make_variation(_display_bold, 28) if _display_bold != null else null
	var serif_tight: Font = _make_variation(_display_med if _display_med != null else _display_bold, 14) if _display_bold != null else null
	var mono_tracked: Font = _make_variation(_mono_reg, 12) if _mono_reg != null else null
	var mono_cta: Font = _make_variation(_mono_bold if _mono_bold != null else _mono_reg, 14) if _mono_reg != null else null

	# Shared split hairline rules (anchored center Y depending on card mode)
	_rule_l = ColorRect.new()
	_rule_l.color = COL_CYAN
	_rule_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_root.add_child(_rule_l)

	_rule_r = ColorRect.new()
	_rule_r.color = COL_RUST
	_rule_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_root.add_child(_rule_r)

	_rule_center = ColorRect.new()
	_rule_center.color = COL_BONE_WHITE
	_rule_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_root.add_child(_rule_center)

	if _card_mode == 1:
		# shot_04_card_light_is_safety (120f): LIGHT IS SAFETY.
		_line_a = _make_label("LIGHT IS SAFETY.", serif_wide, 124, COL_BONE_WHITE, Vector2(0.0, 960.0), Vector2(3840.0, 220.0), 4)
		_frame_root.add_child(_line_a)
		_rule_l.position = Vector2(1420.0, 1188.0)
		_rule_l.size = Vector2(500.0, 4.0)
		_rule_r.position = Vector2(1920.0, 1188.0)
		_rule_r.size = Vector2(500.0, 4.0)
		_rule_r.color = COL_CYAN
		_rule_center.visible = false
	elif _card_mode == 2:
		# shot_08_card_consume_wear (90f = 1.50s): Stacked couplet so BOTH lines hold >= 1.40s cleanly!
		_line_a = _make_label("CONSUME THE FALLEN.", serif_wide, 108, COL_BONE_WHITE, Vector2(0.0, 825.0), Vector2(3840.0, 200.0), 4)
		_line_b = _make_label("WEAR THEIR SHAPE.", serif_wide, 134, COL_BONE_WHITE, Vector2(0.0, 1095.0), Vector2(3840.0, 220.0), 5)
		_frame_root.add_child(_line_a)
		_frame_root.add_child(_line_b)
		_rule_l.position = Vector2(1320.0, 1066.0)
		_rule_l.size = Vector2(600.0, 4.0)
		_rule_l.color = COL_VERDIGRIS
		_rule_r.position = Vector2(1920.0, 1066.0)
		_rule_r.size = Vector2(600.0, 4.0)
		_rule_r.color = COL_RUST
		_rule_center.visible = false
	elif _card_mode == 3:
		# shot_18_card_when_light_dies (120f = 2.00s): Two-beat stacked reveal:
		# Line 1 holds full 2.00s (f0..119), Line 2 slams in at f=36 and holds 1.40s (f36..119)!
		_line_a = _make_label("WHEN THE LIGHT DIES...", serif_tight, 90, COL_BONE_WHITE, Vector2(0.0, 815.0), Vector2(3840.0, 180.0), 2)
		_line_b = _make_label("IT WAKES.", serif_hero, 186, COL_BONE_WHITE, Vector2(0.0, 1055.0), Vector2(3840.0, 260.0), 6)
		_frame_root.add_child(_line_a)
		_frame_root.add_child(_line_b)
		_rule_l.visible = false
		_rule_r.visible = false
		_rule_center.position = Vector2(1520.0, 1030.0)
		_rule_center.size = Vector2(800.0, 5.0)
		_rule_center.color = COL_RUST
	elif _card_mode == 4:
		# shot_27_title_slam (450f): THE LOST HUSK + split rust/cyan rule + WISHLIST / PLAY CHAPTER 01 + STATUS
		_line_a = _make_label("THE LOST HUSK", serif_hero, 232, COL_BONE_WHITE, Vector2(0.0, 770.0), Vector2(3840.0, 340.0), 8)
		_line_a.pivot_offset = Vector2(1920.0, 170.0)
		_frame_root.add_child(_line_a)

		_rule_l.position = Vector2(1120.0, 1148.0)
		_rule_l.size = Vector2(800.0, 5.0)
		_rule_l.color = COL_CYAN
		_rule_r.position = Vector2(1920.0, 1148.0)
		_rule_r.size = Vector2(800.0, 5.0)
		_rule_r.color = COL_RUST
		_rule_center.visible = false

		_tag_main = _make_label("WISHLIST  /  PLAY CHAPTER 01", mono_cta, 50, COL_BONE_WHITE, Vector2(0.0, 1218.0), Vector2(3840.0, 88.0), 2)
		_tag_sub = _make_label("%s  ·  LINUX & WINDOWS" % _status_text.to_upper(), mono_tracked, 42, Color("#B8C8C0"), Vector2(0.0, 1316.0), Vector2(3840.0, 74.0), 2)
		_frame_root.add_child(_tag_main)
		_frame_root.add_child(_tag_sub)

	_fade_rect = ColorRect.new()
	_fade_rect.position = Vector2.ZERO
	_fade_rect.size = RENDER_SIZE
	_fade_rect.color = Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, 0.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_fade_rect)


func _ease_out_cubic(u: float) -> float:
	var c: float = clampf(u, 0.0, 1.0)
	var inv: float = 1.0 - c
	return 1.0 - inv * inv * inv


func _update_card(kept_f: int) -> void:
	var kf: int = clampi(kept_f, 0, maxi(1, _keep_frames - 1))
	var p: float = float(kf) / float(maxi(1, _keep_frames - 1))
	if _bg_mat != null:
		_bg_mat.set_shader_parameter(&"progress", p)

	var fade_a: float = 0.0
	if _card_mode == 1:
		# LIGHT IS SAFETY. (0..119 = 2.00s): crisp ease-in by f=8 -> holds 1.87s -> HARD CUT into shot_05!
		var in_u: float = _ease_out_cubic(float(kf) / 10.0)
		var alpha: float = clampf(in_u, 0.0, 1.0)
		var rule_w: float = 520.0 * _ease_out_cubic(float(kf) / 16.0)
		_line_a.modulate.a = alpha
		_line_a.position.y = lerpf(982.0, 960.0, in_u)
		_rule_l.position.x = 1920.0 - rule_w
		_rule_l.size.x = rule_w
		_rule_r.position.x = 1920.0
		_rule_r.size.x = rule_w
		_rule_l.modulate.a = alpha * 0.88
		_rule_r.modulate.a = alpha * 0.88
		if _bg_mat != null:
			_bg_mat.set_shader_parameter(&"flash_amount", 0.0)

	elif _card_mode == 2:
		# CONSUME THE FALLEN. (f0..89 = 1.50s) + WEAR THEIR SHAPE. (f6..89 = 1.40s) -> beat-45 tendon accent -> HARD CUT!
		_line_a.visible = true
		_line_b.visible = kf >= 6
		var in_a: float = _ease_out_cubic(float(kf) / 6.0)
		_line_a.pivot_offset = Vector2(1920.0, 100.0)
		_line_a.scale = Vector2.ONE * lerpf(1.035, 1.0, in_a)
		_line_a.modulate = Color(0.84, 0.88, 0.86, 1.0) if kf >= 45 else Color(1.0, 1.0, 1.0, 1.0)
		if kf >= 6:
			var in_b: float = _ease_out_cubic(float(kf - 6) / 6.0)
			var pulse_45: float = exp(-pow(float(kf - 45) / 3.5, 2.0)) * 0.03 if kf >= 45 else 0.0
			_line_b.pivot_offset = Vector2(1920.0, 110.0)
			_line_b.scale = Vector2.ONE * (lerpf(1.04, 1.0, in_b) + pulse_45)
			_line_b.modulate.a = clampf(float(kf - 6) / 4.0, 0.0, 1.0)
		var rw: float = 680.0 * _ease_out_cubic(float(kf) / 10.0)
		_rule_l.position.x = 1920.0 - rw
		_rule_l.size.x = rw
		_rule_r.position.x = 1920.0
		_rule_r.size.x = rw
		_rule_l.color = COL_RUST if kf >= 45 else COL_VERDIGRIS
		_rule_r.color = COL_CYAN if kf >= 45 else COL_RUST
		_rule_l.modulate.a = 0.92
		_rule_r.modulate.a = 0.92
		if _bg_mat != null:
			var kick: float = exp(-pow(float(kf - 45) / 3.0, 2.0))
			_bg_mat.set_shader_parameter(&"flash_amount", kick * 0.65)

	elif _card_mode == 3:
		# WHEN THE LIGHT DIES... (f0..119 = 2.00s) -> IT WAKES. slams in at f=36 (f36..119 = 1.40s) -> HARD CUT!
		var wake: bool = kf >= 36
		_line_a.visible = true
		_line_b.visible = wake
		var in_a3: float = _ease_out_cubic(float(kf) / 8.0)
		_line_a.modulate = Color(0.68, 0.74, 0.70, in_a3) if wake else Color(1.0, 1.0, 1.0, in_a3)
		if not wake:
			_rule_center.visible = false
		else:
			var wf: int = kf - 36
			var w_slam: float = _ease_out_cubic(float(wf) / 5.0)
			_line_b.pivot_offset = Vector2(1920.0, 130.0)
			_line_b.scale = Vector2.ONE * lerpf(1.055, 1.0, w_slam)
			_line_b.modulate.a = 1.0
			var jit: float = (sin(float(wf) * 43.0) * 14.0) if wf < 4 else 0.0
			_line_b.position.x = jit
			_rule_center.visible = true
			var cw: float = 480.0 * _ease_out_cubic(float(wf) / 8.0)
			_rule_center.position.x = 1920.0 - cw
			_rule_center.size.x = cw * 2.0
			_rule_center.modulate.a = 0.94

	elif _card_mode == 4:
		# THE LOST HUSK (450f):
		# f0..23: twin steel slashes + emblem ignite; f24: title slam lock (exact death_toll.wav @ 84.400s!)
		# f130..175: footer CTA reveal; f390..420: fade to pure black; f420..449: 0.5s dead black breath.
		var slam_in: float = clampf(float(kf - 8) / 16.0, 0.0, 1.0)
		var ease_slam: float = _ease_out_cubic(slam_in)
		var out_vis: float = 1.0 - clampf(float(kf - 390) / 30.0, 0.0, 1.0)

		_line_a.visible = kf >= 8
		_line_a.scale = Vector2.ONE * lerpf(1.08, 1.0, ease_slam)
		_line_a.modulate.a = clampf(float(kf - 8) / 8.0, 0.0, 1.0) * out_vis

		# Subtle 3f horizontal micro-jitter right at f=24 title lock impact
		var t_jit: float = 0.0
		if kf >= 24 and kf < 28:
			t_jit = sin(float(kf) * 51.0) * (1.0 - float(kf - 24) / 4.0) * 10.0
		_line_a.position.x = t_jit

		var rule_u: float = _ease_out_cubic(float(kf - 16) / 22.0)
		var half_w: float = 820.0 * rule_u
		_rule_l.position.x = 1920.0 - half_w
		_rule_l.size.x = half_w
		_rule_r.position.x = 1920.0
		_rule_r.size.x = half_w
		_rule_l.modulate.a = rule_u * out_vis
		_rule_r.modulate.a = rule_u * out_vis

		var tag_a: float = _ease_out_cubic(float(kf - 135) / 28.0) * out_vis
		var sub_a: float = _ease_out_cubic(float(kf - 160) / 28.0) * out_vis
		_tag_main.modulate.a = tag_a
		_tag_sub.modulate.a = sub_a

		if _bg_mat != null:
			var f_slash: float = exp(-pow(float(kf - 3) / 3.5, 2.0)) * 0.90
			var f_lock: float = exp(-pow(float(kf - 24) / 4.0, 2.0)) * 0.72
			_bg_mat.set_shader_parameter(&"flash_amount", clampf(f_slash + f_lock, 0.0, 1.0))

		if kf >= 390:
			fade_a = clampf(float(kf - 390) / 30.0, 0.0, 1.0)

	_fade_rect.color = Color(COL_ABYSS.r, COL_ABYSS.g, COL_ABYSS.b, fade_a)


func _process(_delta: float) -> bool:
	_frame += 1
	if not _initialized:
		_initialized = true
		_build_ui()
		_update_card(0)
		return false

	var kept_f: int = _frame - _warmup_frames
	_update_card(kept_f)

	if _frame >= _warmup_frames + _keep_frames:
		print("CARD_V2_OK clip=%s frames=%d keep=%d mode=%d status=%s" % [
			_clip_name, _frame, _keep_frames, _card_mode, _status_text
		])
		quit(0)
		return true
	return false
