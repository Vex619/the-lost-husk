extends SceneTree

var _done: bool = false


func _process(_delta: float) -> bool:
	if _done:
		return false
	_done = true
	var ok: bool = _run_checks()
	quit(0 if ok else 1)
	return true


func _run_checks() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		printerr("FAIL: GameState autoload missing")
		return false

	# 1. GameState 3-Seal progression + reset_run()
	gs.set("seal_cistern", false)
	gs.set("seal_prison", false)
	gs.set("seal_burrow", false)
	if int(gs.call("get_seal_count")) != 0 or bool(gs.call("has_all_seals")):
		printerr("FAIL: initial seal state expected 0/false")
		return false
	gs.set("seal_cistern", true)
	if int(gs.call("get_seal_count")) != 1 or bool(gs.call("has_all_seals")):
		printerr("FAIL: seal_cistern did not yield 1/false")
		return false
	gs.set("seal_prison", true)
	if int(gs.call("get_seal_count")) != 2 or bool(gs.call("has_all_seals")):
		printerr("FAIL: seal_prison did not yield 2/false")
		return false
	gs.set("seal_burrow", true)
	if int(gs.call("get_seal_count")) != 3 or not bool(gs.call("has_all_seals")):
		printerr("FAIL: seal_burrow did not yield 3/true")
		return false

	gs.call("reset_run")
	if int(gs.call("get_seal_count")) != 0 or bool(gs.call("has_all_seals")):
		printerr("FAIL: reset_run() did not clear seals back to 0/false")
		return false
	# Prevent reset_run's queued scene transition from interfering with P11 checks
	gs.set("_fade_phase", 0)
	gs.set("_fade_timer", 0.0)
	gs.set("_pending_scene", "")
	gs.call("_set_fade_alpha", 0.0)

	# 2. P11.tscn raw text check (no legacy humanoid portrait references)
	var raw_p11: String = FileAccess.get_file_as_string("res://scenes/rooms/ch01/P11.tscn")
	if raw_p11.is_empty():
		printerr("FAIL: could not read P11.tscn raw text")
		return false
	var forbidden: Array[String] = [
		"lab_portrait_hollow",
		"lab_dissection_plate",
		"lab_specimen_portrait",
	]
	for bad in forbidden:
		if bad in raw_p11:
			printerr("FAIL: legacy humanoid portrait found in P11.tscn: ", bad)
			return false

	# Instantiate P11
	var p11_scene: PackedScene = load("res://scenes/rooms/ch01/P11.tscn") as PackedScene
	if p11_scene == null:
		printerr("FAIL: failed to load P11.tscn")
		return false
	var room: Node = p11_scene.instantiate()
	root.add_child(room)

	# Structure checks
	var backdrop: Node = room.get_node_or_null("PixelBackdrop")
	if backdrop == null:
		printerr("FAIL: PixelBackdrop missing")
		room.free()
		return false
	if StringName(backdrop.get("theme")) != &"oxblood_prison":
		printerr("FAIL: PixelBackdrop.theme != &'oxblood_prison', got=", backdrop.get("theme"))
		room.free()
		return false
	if backdrop.get("tiled_bg_texture") == null:
		printerr("FAIL: PixelBackdrop.tiled_bg_texture is null")
		room.free()
		return false
	var lintel: Node = backdrop.get_node_or_null("OxbloodForegroundLintel")
	if lintel == null or int((lintel as CanvasItem).z_index) != 6:
		printerr("FAIL: OxbloodForegroundLintel missing or z_index != 6")
		room.free()
		return false

	var solids: Node = room.get_node_or_null("Solids")
	if solids == null or StringName(solids.get("palette_preset")) != &"oxblood":
		printerr("FAIL: Solids.palette_preset != &'oxblood'")
		room.free()
		return false

	var atmo: Node = room.get_node_or_null("BunkerAtmosphere")
	if atmo == null or int(atmo.get("fog_bayer_mode")) != 2 or not is_equal_approx(float(atmo.get("fog_pixel_size")), 4.0):
		printerr("FAIL: BunkerAtmosphere fog_bayer_mode != 2 or fog_pixel_size != 4.0")
		room.free()
		return false

	# Every HandDrawnProp ArtSprite uses TEXTURE_FILTER_NEAREST
	var linear_sprites: Array[String] = []
	var prop_count: int = _check_nearest_props(room, linear_sprites)
	if prop_count <= 0 or not linear_sprites.is_empty():
		printerr("FAIL: HandDrawnProp ArtSprite filter check failed, count=", prop_count, " non_nearest=", linear_sprites)
		room.free()
		return false

	# 3. GillSacAnomaly retract-on-watch
	var player: Node2D = room.get_node_or_null("Player") as Node2D
	var gill_sac: Node2D = room.get_node_or_null("GillSacAnomaly") as Node2D
	if player == null or gill_sac == null:
		printerr("FAIL: Player or GillSacAnomaly missing")
		room.free()
		return false
	player.global_position = gill_sac.global_position + Vector2(500.0, 0.0)
	gill_sac.call("_process", 0.1)
	if bool(gill_sac.call("is_retracted")):
		printerr("FAIL: GillSacAnomaly retracted while player is 500px away")
		room.free()
		return false
	player.global_position = gill_sac.global_position + Vector2(180.0, 0.0)
	gill_sac.call("_process", 0.1)
	if not bool(gill_sac.call("is_retracted")):
		printerr("FAIL: GillSacAnomaly did not retract within 240px")
		room.free()
		return false

	# 4. CaveArachnidAnomaly rare dart
	var arachnid: Node2D = room.get_node_or_null("CaveArachnidAnomaly") as Node2D
	if arachnid == null:
		printerr("FAIL: CaveArachnidAnomaly missing")
		room.free()
		return false
	if bool(arachnid.call("is_darting")):
		printerr("FAIL: CaveArachnidAnomaly started darting immediately")
		room.free()
		return false
	arachnid.call("trigger_dart_now")
	if not bool(arachnid.call("is_darting")):
		printerr("FAIL: CaveArachnidAnomaly did not activate on trigger_dart_now()")
		room.free()
		return false
	for _i in range(40):
		arachnid.call("_process", 0.05)
	if bool(arachnid.call("is_darting")) or arachnid.visible:
		printerr("FAIL: CaveArachnidAnomaly did not finish hidden after dart_distance")
		room.free()
		return false

	# 5. Room camera zoom creep
	player.global_position = Vector2(1800.0, 719.0)
	for _i in range(40):
		room.call("_process", 0.1)
	var zoom_ratio: float = float(room.call("get_camera_zoom_ratio"))
	if zoom_ratio <= 1.03 or zoom_ratio > 1.12:
		printerr("FAIL: Room zoom creep ratio out of (1.03, 1.12], got=", zoom_ratio)
		room.free()
		return false

	# 6. DarknessVignette max_radius tightened below 0.72
	var dark_rect: ColorRect = room.get_node_or_null("SanityOverlay/DarknessVignette") as ColorRect
	if dark_rect == null:
		printerr("FAIL: SanityOverlay/DarknessVignette missing")
		room.free()
		return false
	var dark_mat: ShaderMaterial = dark_rect.material as ShaderMaterial
	if dark_mat == null:
		printerr("FAIL: DarknessVignette ShaderMaterial missing")
		room.free()
		return false
	var max_rad: float = float(dark_mat.get_shader_parameter(&"max_radius"))
	if max_rad >= 0.72 or max_rad <= 0.0:
		printerr("FAIL: DarknessVignette max_radius not tightened below 0.72, got=", max_rad)
		room.free()
		return false

	room.free()
	print("PASS: verify_phase2_p11 (seals=0->3->reset, oxblood_p11=true, lintel_z6=true, nearest_props=%d, gill_sac_retract=true, arachnid_dart=true, zoom_ratio=%.4f, vignette_max_radius=%.4f)" % [prop_count, zoom_ratio, max_rad])
	return true


func _check_nearest_props(node: Node, linear_out: Array[String]) -> int:
	var count: int = 0
	var scr: Script = node.get_script() as Script
	if scr != null and scr.get_global_name() == &"HandDrawnProp":
		count += 1
		var art: Sprite2D = node.get_node_or_null("ArtSprite") as Sprite2D
		if art == null or art.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
			linear_out.append(String(node.name))
	for child in node.get_children():
		count += _check_nearest_props(child, linear_out)
	return count
