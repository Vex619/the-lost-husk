extends SceneTree
## Phase H verification suite: DialogueRunner & sandboxed evaluator, GameState moral reckoning,
## NPC/Terminal integration + PlayerFSM pause, reactive bunker shaders & clinical zero-flora purity,
## HallucinationDirector reactivity, and all 3 P13 endings (zero await/coroutines).

const EXPECTED_GRAPHS: Array[String] = [
	"scientist_rsci",
	"voss_p6",
	"quarantine_log_p21",
	"archive_terminal_r17",
]
const REACTIVE_ROOMS: Array[String] = ["R1", "R_SCI", "P5", "P6", "P11", "P21", "R17"]
const NO_FLORA_ROOMS: Array[String] = ["P11", "P20", "P21", "R12", "R17"]

var _done: bool = false


func _physics_process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var ok: bool = _run_all()
	quit(0 if ok else 1)
	return true


func _fail(msg: String) -> bool:
	printerr("FAIL: ", msg)
	return false


func _reset_gs(gs: Node) -> void:
	gs.set(&"_fade_phase", 0)
	gs.set(&"sanity", 100.0)
	gs.set(&"hearts", 5)
	gs.set(&"pebbles", 0)
	gs.set(&"pebble_box_collected", false)
	gs.set(&"death_count", 0)
	gs.set(&"last_consumed_form", &"")
	gs.set(&"consumed_guard_count", 0)
	gs.set(&"consumed_scientist_count", 0)
	gs.set(&"consumed_creature_count", 0)
	gs.set(&"shapeshift_count", 0)
	gs.set(&"dialogue_active", false)
	gs.set(&"ending_reached", &"")
	gs.set(&"has_boss_key", false)
	gs.set(&"r12_boss_dead", false)
	gs.set(&"rat_king_dead", false)
	gs.set(&"seal_cistern", false)
	gs.set(&"seal_prison", false)
	gs.set(&"seal_burrow", false)
	gs.set(&"chapter01_complete", false)
	gs.set(&"unlocked_poison_shard", false)
	gs.set(&"unlocked_greed_siphon", false)
	(gs.get(&"unlocked_abilities") as Array).clear()
	(gs.get(&"dialogue_choices") as Dictionary).clear()
	(gs.get(&"pickup_ids_taken") as Dictionary).clear()
	(gs.get(&"flags") as Dictionary).clear()
	gs.set(&"next_spawn", &"start")


func _run_all() -> bool:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		return _fail("GameState autoload missing")

	if not _test_dialogue_runner_and_security(gs):
		return false
	if not _test_moral_tiers_and_reset(gs):
		return false
	if not _test_npc_and_terminal_integration(gs):
		return false
	if not _test_reactive_bunker_and_purity(gs):
		return false
	if not _test_hallucination_reactivity(gs):
		return false
	if not _test_three_endings(gs):
		return false

	print("VERIFY_PHASE_H_OK: graphs=4 endings=3 shaders=2 reactive_rooms=7 clinical_pure=true")
	return true


func _test_dialogue_runner_and_security(gs: Node) -> bool:
	_reset_gs(gs)
	var runner: DialogueRunner = DialogueRunner.new()
	var ids: PackedStringArray = DialogueRunner.get_graph_ids()
	for gid in EXPECTED_GRAPHS:
		if not ids.has(gid):
			return _fail("Missing dialogue graph: " + gid)

	# Sandboxed evaluator must reject undeclared vars and unsupported chars cleanly
	var _bad1: Variant = runner.evaluate_expr("undeclared_xyz > 1", {"sanity": 50})
	if runner.get_last_eval_ok():
		return _fail("DialogueRunner accepted undeclared variable")
	var _bad2: Variant = runner.evaluate_expr("sanity; drop()", {"sanity": 50})
	if runner.get_last_eval_ok():
		return _fail("DialogueRunner accepted illegal token ';'")
	var good_val: Variant = runner.evaluate_expr("(human_corpses >= 2 and sanity < 40) or has_boss_key == true", {"human_corpses": 3, "sanity": 25, "has_boss_key": false})
	if not runner.get_last_eval_ok() or not bool(good_val):
		return _fail("DialogueRunner failed valid compound boolean expression")

	# Verify every localized string resolves with zero <MISSING:
	var graphs_raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/dialogue/ch01_graphs.json")) as Dictionary
	var g_map: Dictionary = graphs_raw["graphs"] as Dictionary
	for gid in EXPECTED_GRAPHS:
		var g: Dictionary = g_map[gid] as Dictionary
		var nodes: Dictionary = g["nodes"] as Dictionary
		for nid in nodes.keys():
			var node: Dictionary = nodes[nid] as Dictionary
			for kfield in ["speaker", "line"]:
				if node.has(kfield):
					var txt: String = runner.localize(String(node[kfield]))
					if txt.begins_with("<MISSING:") or txt.strip_edges().is_empty():
						return _fail("Missing/empty string for %s.%s.%s" % [gid, nid, kfield])
			if node.has("choices"):
				for c in node["choices"] as Array:
					var cd: Dictionary = c as Dictionary
					var ctxt: String = runner.localize(String(cd.get("text", "")))
					if ctxt.begins_with("<MISSING:") or ctxt.strip_edges().is_empty():
						return _fail("Missing/empty choice string in %s.%s" % [gid, nid])

	# Walk scientist_rsci and verify choice transition commits flag cleanly
	_reset_gs(gs)
	if not runner.start("scientist_rsci", gs):
		return _fail("Failed to start scientist_rsci")
	if not bool(gs.call(&"has_flag", &"scientist_met")):
		return _fail("scientist_rsci did not set scientist_met")
	var sci_choices: Array[Dictionary] = runner.get_visible_choices()
	var picked_hunger: bool = false
	for i in range(sci_choices.size()):
		if String(sci_choices[i].get("to", "")) == "sci_hunger":
			runner.choose(i)
			picked_hunger = true
			break
	if not picked_hunger or not bool(gs.call(&"has_flag", &"sci_confessed_hunger")):
		return _fail("scientist_rsci choice did not set sci_confessed_hunger")
	runner.advance()
	if runner.is_active():
		return _fail("scientist_rsci did not terminate after sci_hunger")

	# Walk voss_p6 with has_boss_key
	_reset_gs(gs)
	gs.set(&"has_boss_key", true)
	runner.start("voss_p6", gs)
	var v_choices: Array[Dictionary] = runner.get_visible_choices()
	if String(v_choices[0].get("to", "")) != "voss_has_key":
		return _fail("voss_p6 did not surface key branch first")
	runner.choose(0)
	runner.choose(0) # ask dome -> sets voss_confronted_dome
	if not bool(gs.call(&"has_flag", &"voss_confronted_dome")):
		return _fail("voss_p6 did not set voss_confronted_dome")

	# Walk quarantine_log_p21 -> copy schematic
	_reset_gs(gs)
	runner.start("quarantine_log_p21", gs)
	if not bool(gs.call(&"has_flag", &"p21_quarantine_log")):
		return _fail("quarantine_log_p21 did not set p21_quarantine_log")
	runner.advance()
	runner.advance()
	var l_choices: Array[Dictionary] = runner.get_visible_choices()
	var copied: bool = false
	for i in range(l_choices.size()):
		if String(l_choices[i].get("to", "")) == "log_copied":
			runner.choose(i)
			copied = true
			break
	if not copied or not bool(gs.call(&"has_flag", &"p21_copied_schematic")):
		return _fail("quarantine_log_p21 did not set p21_copied_schematic")

	# Walk archive_terminal_r17 clean (Witness) and high-assimilation (Rejected)
	_reset_gs(gs)
	runner.start("archive_terminal_r17", gs)
	var a_choices: Array[Dictionary] = runner.get_visible_choices()
	var read_fp: bool = false
	for i in range(a_choices.size()):
		if String(a_choices[i].get("to", "")) == "arch_floorplan":
			runner.choose(i)
			read_fp = true
			break
	if not read_fp:
		return _fail("archive_terminal_r17 clean run missing arch_floorplan")
	runner.advance()
	runner.choose(0) # Record witness log
	if not bool(gs.call(&"has_flag", &"true_ending_witnessed")):
		return _fail("archive_terminal_r17 did not set true_ending_witnessed")

	_reset_gs(gs)
	gs.set(&"consumed_guard_count", 4)
	runner.start("archive_terminal_r17", gs)
	var rej_choices: Array[Dictionary] = runner.get_visible_choices()
	if String(rej_choices[0].get("to", "")) != "arch_reject":
		return _fail("archive_terminal_r17 assimilated run did not show biometric rejection")
	runner.choose(0)
	if not bool(gs.call(&"has_flag", &"r17_rejected_specimen")):
		return _fail("archive_terminal_r17 did not set r17_rejected_specimen")
	return true


func _test_moral_tiers_and_reset(gs: Node) -> bool:
	_reset_gs(gs)
	if int(gs.call(&"get_reckoning_tier")) != 0:
		return _fail("Clean state tier != 0")
	if not is_equal_approx(float(gs.call(&"get_assimilation_ratio")), 0.0):
		return _fail("Clean state assimilation != 0.0")

	gs.call(&"record_consumed_corpse", &"roach")
	gs.call(&"record_consumed_corpse", &"guard")
	gs.call(&"record_consumed_corpse", &"guard")
	gs.call(&"record_shapeshift", &"roach")
	if int(gs.call(&"get_reckoning_tier")) != 1:
		return _fail("Expected tier 1 after 2 guards + 1 roach, got=%s" % str(gs.call(&"get_reckoning_tier")))
	if int(gs.get(&"consumed_creature_count")) != 1 or int(gs.get(&"shapeshift_count")) != 1:
		return _fail("Creature/shapeshift counters did not increment")

	gs.call(&"record_consumed_corpse", &"guard")
	gs.call(&"record_consumed_corpse", &"scientist")
	if int(gs.call(&"get_reckoning_tier")) != 2:
		return _fail("Expected tier 2 after 4 human corpses, got=%s" % str(gs.call(&"get_reckoning_tier")))

	gs.call(&"record_dialogue_choice", &"sci_stance", &"hunger")
	gs.set(&"ending_reached", &"the_new_specimen")
	gs.set(&"dialogue_active", true)
	gs.call(&"reset_run")
	if int(gs.get(&"consumed_creature_count")) != 0 or int(gs.get(&"shapeshift_count")) != 0:
		return _fail("reset_run did not clear consumed_creature_count/shapeshift_count")
	if (gs.get(&"dialogue_choices") as Dictionary).size() != 0 or bool(gs.get(&"dialogue_active")):
		return _fail("reset_run did not clear dialogue_choices/dialogue_active")
	if StringName(gs.get(&"ending_reached")) != &"":
		return _fail("reset_run did not clear ending_reached")
	return true


func _test_npc_and_terminal_integration(gs: Node) -> bool:
	_reset_gs(gs)
	var rsci: Node = (load("res://scenes/rooms/ch01/R_SCI.tscn") as PackedScene).instantiate()
	root.add_child(rsci)
	var sci: Node = rsci.get_node("Scientist")
	var player: CharacterBody2D = rsci.get_node("Player") as CharacterBody2D
	sci.call(&"_on_body_entered", player)
	var t0_line: String = String(sci.call(&"get_current_line_text"))
	if "remember how to breathe" not in t0_line and "scrape the walls" not in t0_line:
		rsci.free()
		return _fail("R_SCI tier-0 line regressed: " + t0_line)

	# Morality swap at tier >= 1
	gs.set(&"consumed_guard_count", 2)
	var t1_line: String = String(sci.call(&"get_current_line_text"))
	if "smell like guard uniform" not in t1_line:
		rsci.free()
		return _fail("R_SCI did not switch to morality_entries at tier 1: " + t1_line)

	# Opening DialogueBox sets dialogue_active=true and freezes PlayerFSM horizontal velocity
	var opened: bool = bool(sci.call(&"open_dialogue"))
	if not opened or not bool(gs.get(&"dialogue_active")):
		rsci.free()
		return _fail("Scientist.open_dialogue did not open DialogueBox / set dialogue_active")
	player.velocity = Vector2(240.0, 0.0)
	player.call(&"_physics_process", 0.016)
	if absf(player.velocity.x) > 0.01:
		rsci.free()
		return _fail("PlayerFSM did not freeze velocity.x while dialogue_active")
	var dbox: Node = rsci.call(&"get_dialogue_box") as Node
	dbox.call(&"close_dialogue")
	if bool(gs.get(&"dialogue_active")):
		rsci.free()
		return _fail("Closing DialogueBox did not clear dialogue_active")
	rsci.free()

	# P6 Voss tier 0 vs tier 1
	_reset_gs(gs)
	var p6: Node = (load("res://scenes/rooms/ch01/P6.tscn") as PackedScene).instantiate()
	root.add_child(p6)
	var voss: Node = p6.get_node("TechnicianVoss")
	var p6_player: Node = p6.get_node("Player")
	voss.call(&"_on_body_entered", p6_player)
	if "cistern lift died" not in String(voss.call(&"get_current_line_text")):
		p6.free()
		return _fail("P6 Voss tier-0 line regressed")
	gs.set(&"consumed_guard_count", 2)
	if "closer together" not in String(voss.call(&"get_current_line_text")):
		p6.free()
		return _fail("P6 Voss did not switch to morality_entries at tier 1")
	p6.free()

	# P21 LogTerminal & R17 ArchiveTerminal graph IDs wired
	_reset_gs(gs)
	var p21: Node = (load("res://scenes/rooms/ch01/P21.tscn") as PackedScene).instantiate()
	root.add_child(p21)
	if String(p21.get_node("LogTerminal").get(&"dialogue_graph_id")) != "quarantine_log_p21":
		p21.free()
		return _fail("P21 LogTerminal missing dialogue_graph_id")
	p21.free()

	var r17: Node = (load("res://scenes/rooms/ch01/R17.tscn") as PackedScene).instantiate()
	root.add_child(r17)
	if String(r17.get_node("ArchiveTerminal").get(&"dialogue_graph_id")) != "archive_terminal_r17":
		r17.free()
		return _fail("R17 ArchiveTerminal missing dialogue_graph_id")
	r17.free()
	return true


func _test_reactive_bunker_and_purity(gs: Node) -> bool:
	# Shaders expose uniforms & compile cleanly
	var sd: Shader = load("res://shaders/sanity_darkness.gdshader") as Shader
	var bmw: Shader = load("res://shaders/bunker_memory_wall.gdshader") as Shader
	if sd == null or bmw == null:
		return _fail("Missing sanity_darkness.gdshader or bunker_memory_wall.gdshader")
	var umap: Dictionary = {}
	for u in sd.get_shader_uniform_list():
		umap[String(u["name"])] = true
	if not umap.has("assimilation_vein") or not umap.has("witness_clarity"):
		return _fail("sanity_darkness.gdshader missing assimilation_vein or witness_clarity")
	bmw.get_shader_uniform_list()

	# Clean state P5 vignette must NOT leak
	_reset_gs(gs)
	var p5_clean: Node = (load("res://scenes/rooms/ch01/P5.tscn") as PackedScene).instantiate()
	root.add_child(p5_clean)
	var clean_rad: float = float(((p5_clean.get_node("SanityOverlay/DarknessVignette") as ColorRect).material as ShaderMaterial).get_shader_parameter(&"max_radius"))
	var has_clean_plate: bool = p5_clean.get_node_or_null("ReactiveMemoryPlate") != null
	p5_clean.free()
	if absf(clean_rad - 0.72) > 0.01 or has_clean_plate:
		return _fail("Clean P5 leaked vignette (%f) or ReactiveMemoryPlate (%s)" % [clean_rad, str(has_clean_plate)])

	# All 7 reactive rooms mount ReactiveMemoryPlate at stage 3 + tier 2 + witness
	_reset_gs(gs)
	gs.set(&"seal_cistern", true)
	gs.set(&"seal_prison", true)
	gs.set(&"seal_burrow", true)
	gs.set(&"consumed_guard_count", 4)
	gs.call(&"set_flag", &"true_ending_witnessed", true)
	for rname in REACTIVE_ROOMS:
		var rm: Node = (load("res://scenes/rooms/ch01/%s.tscn" % rname) as PackedScene).instantiate()
		root.add_child(rm)
		if rm.get_node_or_null("ReactiveMemoryPlate") == null:
			rm.free()
			return _fail("Missing ReactiveMemoryPlate in reactive room " + rname)
		if rname in NO_FLORA_ROOMS and not _check_zero_flora(rm, rname):
			rm.free()
			return false
		rm.free()

	# Also check R12 and P20 clinical purity
	for extra_clean in ["R12", "P20"]:
		var rm2: Node = (load("res://scenes/rooms/ch01/%s.tscn" % extra_clean) as PackedScene).instantiate()
		root.add_child(rm2)
		var pure: bool = _check_zero_flora(rm2, extra_clean)
		rm2.free()
		if not pure:
			return false
	return true


func _check_zero_flora(room: Node, rname: String) -> bool:
	var flora_rot_kinds: Dictionary = {0: true, 1: true, 2: true, 4: true, 5: true, 6: true}
	var stack: Array[Node] = [room]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for ch in cur.get_children():
			stack.append(ch)
		var scr: Script = cur.get_script() as Script
		if scr == null:
			continue
		var gname: StringName = scr.get_global_name()
		if gname == &"HandDrawnProp":
			var tag: StringName = cur.get(&"biome_tag")
			var tex: Texture2D = cur.get(&"texture") as Texture2D
			var tp: String = tex.resource_path if tex != null else ""
			if tag == &"flora" or "/flora/" in tp:
				return _fail("Wild flora found in clinical room %s: %s" % [rname, String(cur.name)])
		elif gname == &"RotProp":
			if flora_rot_kinds.has(int(cur.get(&"kind"))):
				return _fail("Wild RotProp flora found in clinical room %s: %s" % [rname, String(cur.name)])
	return true


func _test_hallucination_reactivity(gs: Node) -> bool:
	_reset_gs(gs)
	var r1: Node = (load("res://scenes/rooms/ch01/R1.tscn") as PackedScene).instantiate()
	root.add_child(r1)
	var hd: Node = r1.call(&"get_hallucination_director") as Node
	if hd == null:
		r1.free()
		return _fail("Missing HallucinationDirector in R1")
	gs.set(&"sanity", 25.0)
	hd.call(&"_trigger_whisper_drift")
	var base_w: String = String(hd.call(&"get_whisper_text"))
	if base_w != "your shadow stepped late.":
		r1.free()
		return _fail("Tier-0 whisper regressed: " + base_w)

	gs.set(&"consumed_guard_count", 4)
	hd.call(&"_trigger_whisper_drift")
	var t2_w: String = String(hd.call(&"get_whisper_text"))
	if "lantern" not in t2_w and "glass slits" not in t2_w:
		r1.free()
		return _fail("Tier-2 whisper did not switch to reactive text: " + t2_w)

	gs.set(&"consumed_guard_count", 0)
	gs.call(&"set_flag", &"true_ending_witnessed", true)
	hd.call(&"_trigger_whisper_drift")
	var wit_w: String = String(hd.call(&"get_whisper_text"))
	if "floor 02" not in wit_w and "lamp down" not in wit_w:
		r1.free()
		return _fail("Witness whisper did not switch to reactive text: " + wit_w)

	if float(hd.call(&"get_max_flash_alpha_observed")) > 0.2401:
		r1.free()
		return _fail("Flash alpha exceeded 0.24 cap")
	r1.free()
	return true


func _test_three_endings(gs: Node) -> bool:
	var seen_titles: Dictionary = {}
	var seen_sublines: Dictionary = {}
	var seen_tex: Dictionary = {}

	var cases: Array[Dictionary] = [
		{
			"name": "horizon",
			"expect_id": &"the_false_horizon",
			"expect_tally": "11  12  13  --",
			"expect_whisper_sub": "His lamp went out",
		},
		{
			"name": "specimen_overrides_witness",
			"expect_id": &"the_new_specimen",
			"expect_tally": "11  12  13  777",
			"expect_whisper_sub": "ate the uniforms",
		},
		{
			"name": "witness",
			"expect_id": &"witness_of_the_cage",
			"expect_tally": "01..13  RECORDED",
			"expect_whisper_sub": "read the floor plan",
		},
	]

	for c in cases:
		_reset_gs(gs)
		gs.set(&"next_spawn", &"from_r12")
		var cname: String = String(c["name"])
		if cname == "horizon":
			gs.set(&"r12_boss_dead", true)
			gs.set(&"death_count", 2)
		elif cname == "specimen_overrides_witness":
			gs.set(&"r12_boss_dead", true)
			gs.set(&"consumed_guard_count", 3)
			gs.set(&"consumed_scientist_count", 1)
			gs.call(&"set_flag", &"true_ending_witnessed", true)
			gs.call(&"set_flag", &"p21_quarantine_log", true)
			gs.set(&"death_count", 4)
		else:
			gs.set(&"r12_boss_dead", true)
			gs.call(&"set_flag", &"true_ending_witnessed", true)
			gs.call(&"set_flag", &"p21_quarantine_log", true)
			gs.set(&"death_count", 1)
		var p13: Node = (load("res://scenes/rooms/ch01/P13.tscn") as PackedScene).instantiate()
		root.add_child(p13)
		var ctrl: Node = p13.get_node("P13FuneralController")
		var player: Node2D = p13.get_node("Player") as Node2D
		if StringName(ctrl.call(&"get_ending_id")) != (c["expect_id"] as StringName):
			p13.free()
			return _fail("Ending case %s resolved wrong id=%s" % [String(c["name"]), str(ctrl.call(&"get_ending_id"))])
		var tally_txt: String = (p13.get_node("HandDrawnArt/WallTally2") as Label).text
		if tally_txt != String(c["expect_tally"]):
			p13.free()
			return _fail("Ending %s WallTally2 mismatch: %s" % [String(c["name"]), tally_txt])

		for step_i in range(1, 21):
			player.global_position = Vector2(180.0 + float(step_i) * 90.0, 719.0)
			ctrl.call(&"_process", 0.10)
			p13.call(&"_process", 0.10)
		var shadow_pos: Vector2 = ctrl.call(&"get_shadow_echo_position")
		if shadow_pos.x >= player.global_position.x - 10.0:
			p13.free()
			return _fail("Ending %s shadow echo stopped lagging behind player" % String(c["name"]))
		var last_w: String = String(p13.call(&"get_last_whisper_text"))
		if String(c["expect_whisper_sub"]) not in last_w:
			p13.free()
			return _fail("Ending %s predecessor whisper mismatch: %s" % [String(c["name"]), last_w])

		player.global_position = Vector2(2260.0, 719.0)
		ctrl.call(&"_process", 0.05)
		for _i in range(30):
			ctrl.call(&"_process", 0.05)
		if not bool(ctrl.call(&"is_end_card_visible")):
			p13.free()
			return _fail("Ending %s End Card failed to appear" % String(c["name"]))
		if String(ctrl.call(&"get_end_card_title")) != "CHAPTER 01: THE SUNKEN HUSK -- COMPLETE":
			p13.free()
			return _fail("Ending %s chapter header mismatch" % String(c["name"]))

		var etitle: String = String(ctrl.call(&"get_ending_title"))
		var esub: String = String(ctrl.call(&"get_end_card_subline"))
		var etex: Texture2D = ctrl.call(&"get_active_plate_texture") as Texture2D
		if etex == null:
			p13.free()
			return _fail("Ending %s reveal plate texture null" % String(c["name"]))
		seen_titles[etitle] = true
		seen_sublines[esub] = true
		seen_tex[etex.resource_path] = true

		ctrl.call(&"press_restart_button")
		if bool(gs.get(&"chapter01_complete")) or StringName(gs.get(&"ending_reached")) != &"":
			p13.free()
			return _fail("Ending %s restart button did not clear completion/ending_reached" % String(c["name"]))
		p13.free()

	if seen_titles.size() != 3 or seen_sublines.size() != 3 or seen_tex.size() != 3:
		return _fail("Expected 3 distinct ending titles/sublines/plates, got=%d/%d/%d" % [seen_titles.size(), seen_sublines.size(), seen_tex.size()])
	return true
