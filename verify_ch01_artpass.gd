extends SceneTree

var _done: bool = false


func _process(_delta: float) -> bool:
	if _done:
		return false
	_done = true
	var ok: bool = _run_artpass_checks()
	quit(0 if ok else 1)
	return true


func _run_artpass_checks() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		printerr("FAIL: GameState autoload missing")
		return false

	# 1. All assets/art/ch01/ textures load non-null
	var textures: Array[String] = [
		"res://assets/art/ch01/murals/lab_portrait_hollow.png",
		"res://assets/art/ch01/murals/lab_dissection_plate.png",
		"res://assets/art/ch01/murals/lab_specimen_portrait.png",
		"res://assets/art/ch01/murals/civic_fresco_weeping.png",
		"res://assets/art/ch01/flora/ink_cap_boil.png",
		"res://assets/art/ch01/flora/spine_fern_boil.png",
		"res://assets/art/ch01/flora/molar_pitcher_boil.png",
		"res://assets/art/ch01/flora/spore_bladder_boil.png",
		"res://assets/art/ch01/eyes/eye_sclera.png",
		"res://assets/art/ch01/eyes/eye_pupil.png",
		"res://assets/art/ch01/eyes/eye_lids_sheet.png",
		"res://assets/art/ch01/lab/specimen_jar_boil.png",
		"res://assets/art/ch01/lab/surgical_hooks_boil.png",
		"res://assets/art/ch01/lab/containment_plaque.png",
	]
	for tpath in textures:
		var tex: Texture2D = load(tpath) as Texture2D
		if tex == null:
			printerr("FAIL: texture failed to load: ", tpath)
			return false

	# 2. WatchingEye tracking, delta-time blinking, and proximity snap-shut
	gs.set("sanity", 100.0)
	var rig := Node2D.new()
	root.add_child(rig)
	var dummy_player := Node2D.new()
	dummy_player.name = &"Player"
	dummy_player.position = Vector2(260.0, 40.0)
	rig.add_child(dummy_player)

	var eye: Node2D = (load("res://scenes/environment/watching_eye.tscn") as PackedScene).instantiate() as Node2D
	eye.position = Vector2(0.0, 0.0)
	rig.add_child(eye)

	for _i in range(10):
		eye.call("_process", 0.05)
	var off_right: Vector2 = eye.call("get_pupil_offset")
	if off_right.x <= 4.0:
		printerr("FAIL: WatchingEye did not track player right, offset=", off_right)
		rig.free()
		return false

	dummy_player.position = Vector2(-260.0, 40.0)
	for _i in range(20):
		eye.call("_process", 0.05)
	var off_left: Vector2 = eye.call("get_pupil_offset")
	if off_left.x >= -4.0:
		printerr("FAIL: WatchingEye did not track player left, offset=", off_left)
		rig.free()
		return false

	# Verify asynchronous blink occurs over delta time (< 10s)
	var blinked: bool = false
	for _i in range(200):
		eye.call("_process", 0.05)
		if int(eye.call("get_lid_frame")) >= 1:
			blinked = true
			break
	if not blinked:
		printerr("FAIL: WatchingEye never blinked over 10s delta stepping")
		rig.free()
		return false

	# Verify proximity (< 110px) snaps shut tightly
	dummy_player.position = Vector2(40.0, 40.0)
	eye.call("_process", 0.05)
	if not bool(eye.call("is_shut")) or int(eye.call("get_lid_frame")) != 2:
		printerr("FAIL: WatchingEye did not snap shut on proximity")
		rig.free()
		return false
	# Regression: staying inside flinch_radius holds silently shut (no 2.2s re-flinch audio loop)
	for tick in range(120):
		eye.call("_process", 0.05)
		if not bool(eye.call("is_shut")) or int(eye.call("get_lid_frame")) != 2:
			printerr("FAIL: WatchingEye did not stay silently shut while player crowded it at tick=", tick)
			rig.free()
			return false
		if tick == 60 and float(eye.get(&"_shut_timer")) > 0.0:
			printerr("FAIL: WatchingEye re-triggered flinch timer while player stayed inside flinch_radius")
			rig.free()
			return false
	dummy_player.position = Vector2(260.0, 40.0)
	for _i in range(10):
		eye.call("_process", 0.05)
	if bool(eye.call("is_shut")):
		printerr("FAIL: WatchingEye did not reopen after player exited flinch_radius")
		rig.free()
		return false
	rig.free()

	# 3. Verify all 11 built rooms instantiate cleanly, z_index stays < 0 for all art/eyes,
	#    and clinical labs (R_SCI, P9, P11) have ZERO wild flora + >=1 painting + >=1 WatchingEye
	var all_11: Array[String] = [
		"res://scenes/rooms/ch01/R1.tscn",
		"res://scenes/rooms/ch01/P1.tscn",
		"res://scenes/rooms/ch01/P2.tscn",
		"res://scenes/rooms/ch01/R_SCI.tscn",
		"res://scenes/rooms/ch01/P3.tscn",
		"res://scenes/rooms/ch01/P4.tscn",
		"res://scenes/rooms/ch01/P5.tscn",
		"res://scenes/rooms/ch01/P6.tscn",
		"res://scenes/rooms/ch01/R8.tscn",
		"res://scenes/rooms/ch01/P9.tscn",
		"res://scenes/rooms/ch01/P11.tscn",
	]
	var clinical: Dictionary = {
		"res://scenes/rooms/ch01/R_SCI.tscn": true,
		"res://scenes/rooms/ch01/P9.tscn": true,
		"res://scenes/rooms/ch01/P11.tscn": true,
	}
	var flora_rot_kinds: Dictionary = {0: true, 1: true, 2: true, 4: true, 5: true, 6: true}

	for rpath in all_11:
		gs.set("_fade_phase", 0)
		gs.set("sanity", 100.0)
		var room: Node = (load(rpath) as PackedScene).instantiate()
		root.add_child(room)

		var counts: Dictionary = {"paintings": 0, "eyes": 0, "wild_flora": 0, "bad_z": 0}
		_audit_subtree(room, 0, counts, flora_rot_kinds)

		if int(counts["bad_z"]) > 0:
			printerr("FAIL: art/eye z_index >= 0 (actor/UI occlusion risk) in ", rpath)
			room.free()
			return false
		if int(counts["eyes"]) < 1:
			printerr("FAIL: expected >=1 WatchingEye in ", rpath)
			room.free()
			return false
		if clinical.has(rpath):
			if int(counts["wild_flora"]) > 0:
				printerr("FAIL: clinical lab biome purity violated (wild flora found) in ", rpath)
				room.free()
				return false
			if int(counts["paintings"]) < 1:
				printerr("FAIL: clinical lab missing framed disturbing painting in ", rpath)
				room.free()
				return false
		room.free()

	print("VERIFY_ARTPASS_OK: textures=%d rooms=11 eye_track_blink_flinch=true lab_biome_purity=true z_layer_clean=true" % textures.size())
	return true


func _audit_subtree(node: Node, parent_z: int, counts: Dictionary, flora_rot_kinds: Dictionary) -> void:
	var eff_z: int = parent_z
	if node is CanvasItem:
		var ci: CanvasItem = node as CanvasItem
		eff_z = (parent_z + ci.z_index) if ci.z_as_relative else ci.z_index

	var scr: Script = node.get_script() as Script
	if scr != null:
		var gname: StringName = scr.get_global_name()
		if gname == &"WatchingEye":
			counts["eyes"] = int(counts["eyes"]) + 1
			if eff_z >= 0:
				counts["bad_z"] = int(counts["bad_z"]) + 1
		elif gname == &"HandDrawnProp":
			if eff_z >= 0:
				counts["bad_z"] = int(counts["bad_z"]) + 1
			var btag: StringName = node.get("biome_tag")
			var tex: Texture2D = node.get("texture") as Texture2D
			var tpath: String = tex.resource_path if tex != null else ""
			if btag == &"clinical_painting":
				counts["paintings"] = int(counts["paintings"]) + 1
			if btag == &"botanical" or "/flora/" in tpath:
				counts["wild_flora"] = int(counts["wild_flora"]) + 1
		elif gname == &"RotProp":
			var k: int = int(node.get("kind"))
			if flora_rot_kinds.has(k):
				counts["wild_flora"] = int(counts["wild_flora"]) + 1

	for child in node.get_children():
		_audit_subtree(child, eff_z, counts, flora_rot_kinds)
