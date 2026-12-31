extends Node
## Persistent game state autoload and delta-timed room fade transition driver.
##
## Strictly typed GDScript 2.0 with zero coroutines.

enum FadePhase {
	IDLE,
	FADE_OUT,
	FADE_IN,
}

signal sanity_rewarded(amount: float)
signal hearts_changed(current_hearts: int, max_hearts: int)
signal pebbles_changed(current_pebbles: int)
signal flag_changed(flag: StringName, value: bool)
signal combat_impact(world_pos: Vector2, ring_strength: float, ab_kick: float, flash_kick: float, shake_px: float, hitstop_sec: float)
signal hyperglitch_triggered(strength: float)
signal shapeshift_form_unlocked(form: StringName)
signal ability_unlocked(ability_id: StringName)
signal ability_selection_changed(ability_id: StringName)
signal corpse_progress_changed(corpse_type: StringName, count: int)
signal dialogue_state_changed(active: bool)
signal cinematic_state_changed(active: bool, moment_id: StringName)
signal reckoning_changed(assimilation_ratio: float, tier: int)
signal room_visited(room_id: StringName)
signal bestiary_updated(enemy_id: StringName)
signal x_dim_state_changed(active: bool)

const FADE_OUT_DURATION: float = 0.12
const FADE_IN_DURATION: float = 0.15
const MAX_HEARTS: int = 5
const STARTING_LIGHT: float = 80.0
const PEBBLE_BOX_DEFAULT: int = 8
const CORPSES_TO_UNLOCK_ABILITY: int = 3
const PHANTOM_PROB_CURVE: Array[float] = [0.20, 0.35, 0.50, 0.60, 0.70, 0.78, 0.85, 0.90, 0.93]
const PHANTOM_ENCOUNTER_COOLDOWN: float = 45.0

var hearts: int = MAX_HEARTS
var max_hearts: int = MAX_HEARTS
var sanity: float = STARTING_LIGHT
var max_sanity: float = 100.0
var pebbles: int = 0
var pebble_box_collected: bool = false:
	set(value):
		pebble_box_collected = value
		_sync_flag_entry(&"pebble_box_collected", value)
var last_safe_position: Vector2 = Vector2.INF
var flags: Dictionary[StringName, bool] = {}
var pickup_ids_taken: Dictionary = {}
var boss_key_shards: int = 0
var checkpoint_room: String = "res://scenes/rooms/ch01/R1.tscn"
var checkpoint_spawn: String = "start"
var next_spawn: StringName = &"start"
var current_room_id: StringName = &""
var is_resting: bool = false
var death_count: int = 0
var last_consumed_form: StringName = &""
var consumed_guard_count: int = 0
var consumed_scientist_count: int = 0
var consumed_creature_count: int = 0
var shapeshift_count: int = 0
var dialogue_choices: Dictionary[StringName, StringName] = {}
var dialogue_active: bool = false
var cinematic_active: bool = false
var death_overlay_active: bool = false
var active_cinematic_id: StringName = &""
var force_replay_cinematics: bool = false
var cinematics_suppressed: bool = false
var ending_reached: StringName = &"":
	set(value):
		ending_reached = value
		if not value.is_empty():
			var sm: Node = get_node_or_null("/root/SettingsManager")
			if sm != null and sm.has_method(&"record_ending_unlocked"):
				sm.call(&"record_ending_unlocked", String(value))
var visited_rooms: Dictionary[StringName, bool] = {}
var bestiary_seen: Dictionary[StringName, int] = {}
var bestiary_kills: Dictionary[StringName, int] = {}
var playtime_sec: float = 0.0
var active_save_slot: int = 0
var unlocked_abilities: Array[StringName] = []
var selected_ability: StringName = &""
var phantom_stage: int = 0
var phantom_cooldown_remaining: float = 0.0
var active_shapeshift_phantom: bool = false
var shake_strength: float = 1.0
var reduce_flashing: bool = false
var x_dim_active: bool = false
var x_dim_transition_count: int = 0
var x_dim_boss_dead: bool = false
var x_dim_portal_open: bool = false
var light_radius_px: float = 0.0

var p4_shortcut_open: bool = false:
	set(value):
		p4_shortcut_open = value
		_sync_flag_entry(&"p4_shortcut_open", value)

var p10_miniboss_dead: bool = false:
	set(value):
		var was_dead: bool = p10_miniboss_dead
		p10_miniboss_dead = value
		_sync_flag_entry(&"p10_miniboss_dead", value)
		if value and not was_dead:
			record_bestiary_kill(&"guard_enemy")
			_request_safe_autosave(&"milestone")

var has_boss_key: bool = false:
	set(value):
		has_boss_key = value
		_sync_flag_entry(&"has_boss_key", value)

var r12_gate_open: bool = false:
	set(value):
		r12_gate_open = value
		_sync_flag_entry(&"r12_gate_open", value)

var r12_boss_dead: bool = false:
	set(value):
		var was_dead: bool = r12_boss_dead
		r12_boss_dead = value
		_sync_flag_entry(&"r12_boss_dead", value)
		if value and not was_dead:
			record_bestiary_kill(&"hollow_shoebill_boss")
			_request_safe_autosave(&"milestone")

var rat_king_dead: bool = false:
	set(value):
		var was_dead: bool = rat_king_dead
		rat_king_dead = value
		_sync_flag_entry(&"rat_king_dead", value)
		if value and not was_dead:
			record_bestiary_kill(&"rat_king_boss")
			_request_safe_autosave(&"milestone")

var unlocked_poison_shard: bool = false:
	set(value):
		unlocked_poison_shard = value
		_sync_flag_entry(&"unlocked_poison_shard", value)

var unlocked_greed_siphon: bool = false:
	set(value):
		unlocked_greed_siphon = value
		_sync_flag_entry(&"unlocked_greed_siphon", value)

var chapter01_complete: bool = false:
	set(value):
		chapter01_complete = value
		_sync_flag_entry(&"chapter01_complete", value)

var pickup_p4_taken: bool = false:
	set(value):
		pickup_p4_taken = value
		if value:
			pickup_ids_taken["p4_vial"] = true
		_sync_flag_entry(&"pickup_p4_taken", value)

var pickup_r8_taken: bool = false:
	set(value):
		pickup_r8_taken = value
		if value:
			pickup_ids_taken["r8_vial"] = true
		_sync_flag_entry(&"pickup_r8_taken", value)

var pickup_p11_taken: bool = false:
	set(value):
		pickup_p11_taken = value
		if value:
			pickup_ids_taken["p11_vial"] = true
		_sync_flag_entry(&"pickup_p11_taken", value)

var seal_cistern: bool = false:
	set(value):
		var was_set: bool = seal_cistern
		seal_cistern = value
		_sync_flag_entry(&"seal_cistern", value)
		if value and not was_set:
			record_bestiary_kill(&"sluice_matriarch_boss")
			_request_safe_autosave(&"milestone")

var seal_prison: bool = false:
	set(value):
		var was_set: bool = seal_prison
		seal_prison = value
		_sync_flag_entry(&"seal_prison", value)
		if value and not was_set:
			_request_safe_autosave(&"milestone")

var seal_burrow: bool = false:
	set(value):
		var was_set: bool = seal_burrow
		seal_burrow = value
		_sync_flag_entry(&"seal_burrow", value)
		if value and not was_set:
			record_bestiary_kill(&"rat_king_boss")
			_request_safe_autosave(&"milestone")

var _fade_phase: FadePhase = FadePhase.IDLE
var _fade_timer: float = 0.0
var _pending_scene: String = ""
var _fade_layer: CanvasLayer = null
var _fade_rect: ColorRect = null
var _suppress_milestone_autosave: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var all_args: PackedStringArray = OS.get_cmdline_args()
	all_args.append_array(OS.get_cmdline_user_args())
	for arg: String in all_args:
		if arg == "--trailer-moments" or arg == "--force-cinematics":
			force_replay_cinematics = true
	if not force_replay_cinematics:
		for arg: String in all_args:
			if arg.begins_with("--playtest="):
				cinematics_suppressed = true
				break
	_fade_layer = CanvasLayer.new()
	_fade_layer.name = &"FadeLayer"
	_fade_layer.layer = 100
	add_child(_fade_layer)

	_fade_rect = ColorRect.new()
	_fade_rect.name = &"FadeRect"
	_fade_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_layer.add_child(_fade_rect)


func _process(delta: float) -> void:
	if not current_room_id.is_empty() and not get_tree().paused and not chapter01_complete and not dialogue_active and not cinematic_active:
		playtime_sec += delta
	if _fade_phase == FadePhase.IDLE:
		return

	_fade_timer += delta
	if _fade_phase == FadePhase.FADE_OUT:
		var t_out: float = clampf(_fade_timer / FADE_OUT_DURATION, 0.0, 1.0)
		_set_fade_alpha(t_out)
		if _fade_timer >= FADE_OUT_DURATION:
			_fade_timer = 0.0
			_fade_phase = FadePhase.FADE_IN
			var target: String = _pending_scene
			_pending_scene = ""
			if not target.is_empty():
				get_tree().change_scene_to_file(target)
	elif _fade_phase == FadePhase.FADE_IN:
		var t_in: float = clampf(_fade_timer / FADE_IN_DURATION, 0.0, 1.0)
		_set_fade_alpha(1.0 - t_in)
		if _fade_timer >= FADE_IN_DURATION:
			_set_fade_alpha(0.0)
			_fade_timer = 0.0
			_fade_phase = FadePhase.IDLE


func request_room_transition(scene_path: String, spawn_id: StringName, force: bool = false) -> void:
	if (not force and _fade_phase == FadePhase.FADE_OUT) or scene_path.is_empty():
		return
	set_cinematic_active(false)
	next_spawn = spawn_id
	_pending_scene = scene_path
	_fade_timer = 0.0
	_fade_phase = FadePhase.FADE_OUT


func is_transitioning() -> bool:
	return _fade_phase == FadePhase.FADE_OUT


func set_flag(flag: StringName, value: bool = true) -> void:
	match flag:
		&"p4_shortcut_open":
			p4_shortcut_open = value
		&"p10_miniboss_dead":
			p10_miniboss_dead = value
		&"has_boss_key":
			has_boss_key = value
		&"r12_gate_open":
			r12_gate_open = value
		&"r12_boss_dead":
			r12_boss_dead = value
		&"rat_king_dead":
			rat_king_dead = value
		&"unlocked_poison_shard":
			unlocked_poison_shard = value
		&"unlocked_greed_siphon":
			unlocked_greed_siphon = value
		&"chapter01_complete":
			chapter01_complete = value
		&"pickup_p4_taken":
			pickup_p4_taken = value
		&"pickup_r8_taken":
			pickup_r8_taken = value
		&"pickup_p11_taken":
			pickup_p11_taken = value
		&"seal_cistern":
			seal_cistern = value
		&"seal_prison":
			seal_prison = value
		&"seal_burrow":
			seal_burrow = value
		&"pebble_box_collected":
			pebble_box_collected = value
		_:
			_sync_flag_entry(flag, value)


func has_flag(flag: StringName) -> bool:
	return flags.get(flag, false)


func get_seal_count() -> int:
	return int(seal_cistern) + int(seal_prison) + int(seal_burrow)


func has_all_seals() -> bool:
	return seal_cistern and seal_prison and seal_burrow


func mark_pickup_taken(pickup_id: String) -> void:
	if pickup_id.is_empty():
		return
	pickup_ids_taken[pickup_id] = true
	match pickup_id:
		"p4_vial":
			pickup_p4_taken = true
		"r8_vial":
			pickup_r8_taken = true
		"p11_vial":
			pickup_p11_taken = true
		_:
			pass


func is_pickup_taken(pickup_id: String) -> bool:
	if pickup_id.is_empty():
		return false
	return bool(pickup_ids_taken.get(pickup_id, false))


func set_checkpoint(room_path: String, spawn_id: String) -> void:
	checkpoint_room = room_path
	checkpoint_spawn = spawn_id


func set_hearts(value: int) -> void:
	var clamped: int = clampi(value, 0, max_hearts)
	if clamped == hearts:
		return
	hearts = clamped
	hearts_changed.emit(hearts, max_hearts)


func restore_full_vitals() -> void:
	hearts = max_hearts
	x_dim_portal_open = false
	if x_dim_active:
		set_x_dim_active(false)
	sanity = max_sanity
	hearts_changed.emit(hearts, max_hearts)
	sanity_rewarded.emit(max_sanity)


func add_pebbles(amount: int) -> void:
	if amount <= 0:
		return
	pebbles += amount
	pebbles_changed.emit(pebbles)


func set_pebbles(amount: int) -> void:
	var clamped: int = maxi(0, amount)
	if clamped == pebbles:
		return
	pebbles = clamped
	pebbles_changed.emit(pebbles)


func consume_pebble() -> bool:
	if pebbles <= 0:
		return false
	pebbles -= 1
	pebbles_changed.emit(pebbles)
	return true


func collect_pebble_box(min_count: int = PEBBLE_BOX_DEFAULT) -> int:
	pebble_box_collected = true
	if pebbles >= min_count:
		return 0
	var granted: int = min_count - pebbles
	pebbles = min_count
	pebbles_changed.emit(pebbles)
	return granted


func rest_at_checkpoint(room_path: String, spawn_id: String) -> void:
	set_checkpoint(room_path, spawn_id)
	is_resting = true
	restore_full_vitals()
	_request_safe_autosave(&"checkpoint")


func set_x_dim_active(active: bool) -> void:
	if x_dim_active == active:
		return
	x_dim_active = active
	if x_dim_active:
		x_dim_transition_count += 1
		light_radius_px = 0.0
	x_dim_state_changed.emit(x_dim_active)


func exit_x_dim_to_normal() -> void:
	x_dim_portal_open = false
	if x_dim_active:
		set_x_dim_active(false)
	sanity = max_sanity
	sanity_rewarded.emit(max_sanity)


func refill_sanity() -> void:
	if x_dim_active:
		return
	sanity = max_sanity
	sanity_rewarded.emit(max_sanity)


func get_kill_sanity_reward(base_reward: float = 20.0) -> float:
	if base_reward <= 0.0:
		return 0.0
	if unlocked_greed_siphon and is_equal_approx(base_reward, 20.0):
		return 30.0
	return base_reward


func notify_enemy_killed(sanity_reward: float = 20.0, enemy_id: StringName = &"") -> void:
	if not enemy_id.is_empty():
		record_bestiary_kill(enemy_id)
	if x_dim_active:
		return
	var effective: float = get_kill_sanity_reward(sanity_reward)
	sanity = clampf(sanity + effective, 0.0, max_sanity)
	sanity_rewarded.emit(effective)


func mark_room_visited(rid: StringName) -> void:
	if rid.is_empty():
		return
	if visited_rooms.get(rid, false):
		return
	visited_rooms[rid] = true
	room_visited.emit(rid)


func record_bestiary_seen(enemy_id: StringName) -> void:
	if enemy_id.is_empty():
		return
	bestiary_seen[enemy_id] = int(bestiary_seen.get(enemy_id, 0)) + 1
	bestiary_updated.emit(enemy_id)


func record_bestiary_kill(enemy_id: StringName) -> void:
	if enemy_id.is_empty():
		return
	if int(bestiary_seen.get(enemy_id, 0)) < 1:
		bestiary_seen[enemy_id] = 1
	bestiary_kills[enemy_id] = int(bestiary_kills.get(enemy_id, 0)) + 1
	bestiary_updated.emit(enemy_id)


func capture_state() -> Dictionary:
	var plain_flags: Dictionary = {}
	for k: StringName in flags.keys():
		plain_flags[String(k)] = bool(flags[k])
	var plain_pickups: Dictionary = {}
	for pk: Variant in pickup_ids_taken.keys():
		plain_pickups[String(pk)] = bool(pickup_ids_taken[pk])
	var plain_choices: Dictionary = {}
	for ck: StringName in dialogue_choices.keys():
		plain_choices[String(ck)] = String(dialogue_choices[ck])
	var plain_visited: Dictionary = {}
	for vk: StringName in visited_rooms.keys():
		if bool(visited_rooms[vk]):
			plain_visited[String(vk)] = true
	var plain_seen: Dictionary = {}
	for sk: StringName in bestiary_seen.keys():
		plain_seen[String(sk)] = int(bestiary_seen[sk])
	var plain_kills: Dictionary = {}
	for kk: StringName in bestiary_kills.keys():
		plain_kills[String(kk)] = int(bestiary_kills[kk])
	var plain_abilities: Array[String] = []
	for ab: StringName in unlocked_abilities:
		plain_abilities.append(String(ab))
	return {
		"hearts": hearts,
		"max_hearts": max_hearts,
		"sanity": sanity,
		"max_sanity": max_sanity,
		"pebbles": pebbles,
		"pebble_box_collected": pebble_box_collected,
		"boss_key_shards": boss_key_shards,
		"checkpoint_room": checkpoint_room,
		"checkpoint_spawn": checkpoint_spawn,
		"current_room_id": String(current_room_id),
		"death_count": death_count,
		"last_consumed_form": String(last_consumed_form),
		"consumed_guard_count": consumed_guard_count,
		"consumed_scientist_count": consumed_scientist_count,
		"consumed_creature_count": consumed_creature_count,
		"shapeshift_count": shapeshift_count,
		"ending_reached": String(ending_reached),
		"unlocked_abilities": plain_abilities,
		"selected_ability": String(selected_ability),
		"phantom_stage": phantom_stage,
		"phantom_cooldown_remaining": phantom_cooldown_remaining,
		"pickup_ids_taken": plain_pickups,
		"dialogue_choices": plain_choices,
		"visited_rooms": plain_visited,
		"bestiary_seen": plain_seen,
		"bestiary_kills": plain_kills,
		"playtime_sec": playtime_sec,
		"x_dim_active": x_dim_active,
		"x_dim_transition_count": x_dim_transition_count,
		"x_dim_boss_dead": x_dim_boss_dead,
		"x_dim_portal_open": x_dim_portal_open,
		"flags": plain_flags,
	}


func apply_state(data: Dictionary) -> void:
	max_hearts = maxi(1, int(data.get("max_hearts", MAX_HEARTS)))
	hearts = clampi(int(data.get("hearts", max_hearts)), 1, max_hearts)
	max_sanity = maxf(1.0, float(data.get("max_sanity", 100.0)))
	sanity = clampf(float(data.get("sanity", STARTING_LIGHT)), 0.0, max_sanity)
	pebbles = maxi(0, int(data.get("pebbles", 0)))
	boss_key_shards = maxi(0, int(data.get("boss_key_shards", 0)))
	checkpoint_room = String(data.get("checkpoint_room", "res://scenes/rooms/ch01/R1.tscn"))
	checkpoint_spawn = String(data.get("checkpoint_spawn", "start"))
	current_room_id = StringName(String(data.get("current_room_id", "")))
	last_safe_position = Vector2.INF
	is_resting = false
	dialogue_active = false
	set_cinematic_active(false)
	active_shapeshift_phantom = false
	death_count = maxi(0, int(data.get("death_count", 0)))
	last_consumed_form = StringName(String(data.get("last_consumed_form", "")))
	consumed_guard_count = maxi(0, int(data.get("consumed_guard_count", 0)))
	consumed_scientist_count = maxi(0, int(data.get("consumed_scientist_count", 0)))
	consumed_creature_count = maxi(0, int(data.get("consumed_creature_count", 0)))
	shapeshift_count = maxi(0, int(data.get("shapeshift_count", 0)))
	ending_reached = StringName(String(data.get("ending_reached", "")))
	phantom_stage = clampi(int(data.get("phantom_stage", 0)), 0, PHANTOM_PROB_CURVE.size() - 1)
	phantom_cooldown_remaining = maxf(0.0, float(data.get("phantom_cooldown_remaining", 0.0)))
	playtime_sec = maxf(0.0, float(data.get("playtime_sec", 0.0)))
	x_dim_transition_count = maxi(0, int(data.get("x_dim_transition_count", 0)))
	x_dim_boss_dead = bool(data.get("x_dim_boss_dead", false))
	x_dim_portal_open = bool(data.get("x_dim_portal_open", false))
	x_dim_active = bool(data.get("x_dim_active", false))
	if x_dim_active:
		sanity = 0.0
		light_radius_px = 0.0

	unlocked_abilities.clear()
	var raw_ab: Variant = data.get("unlocked_abilities", [])
	if raw_ab is Array:
		for item: Variant in (raw_ab as Array):
			var ab_name := StringName(String(item))
			if not ab_name.is_empty() and not unlocked_abilities.has(ab_name):
				unlocked_abilities.append(ab_name)
	selected_ability = StringName(String(data.get("selected_ability", "")))
	if not selected_ability.is_empty() and not unlocked_abilities.has(selected_ability):
		selected_ability = unlocked_abilities[0] if not unlocked_abilities.is_empty() else &""

	pickup_ids_taken.clear()
	var raw_pickups: Variant = data.get("pickup_ids_taken", {})
	if raw_pickups is Dictionary:
		for pk: Variant in (raw_pickups as Dictionary).keys():
			if bool((raw_pickups as Dictionary)[pk]):
				pickup_ids_taken[String(pk)] = true

	dialogue_choices.clear()
	var raw_choices: Variant = data.get("dialogue_choices", {})
	if raw_choices is Dictionary:
		for ck: Variant in (raw_choices as Dictionary).keys():
			dialogue_choices[StringName(String(ck))] = StringName(String((raw_choices as Dictionary)[ck]))

	visited_rooms.clear()
	var raw_visited: Variant = data.get("visited_rooms", {})
	if raw_visited is Dictionary:
		for vk: Variant in (raw_visited as Dictionary).keys():
			if bool((raw_visited as Dictionary)[vk]):
				visited_rooms[StringName(String(vk))] = true

	bestiary_seen.clear()
	var raw_seen: Variant = data.get("bestiary_seen", {})
	if raw_seen is Dictionary:
		for sk: Variant in (raw_seen as Dictionary).keys():
			bestiary_seen[StringName(String(sk))] = maxi(0, int((raw_seen as Dictionary)[sk]))

	bestiary_kills.clear()
	var raw_kills: Variant = data.get("bestiary_kills", {})
	if raw_kills is Dictionary:
		for kk: Variant in (raw_kills as Dictionary).keys():
			bestiary_kills[StringName(String(kk))] = maxi(0, int((raw_kills as Dictionary)[kk]))

	# Reset all synced flags first, then apply saved flags cleanly via set_flag().
	flags.clear()
	var sm_node: Node = get_node_or_null("/root/SaveManager")
	var prev_allow: bool = false
	if sm_node != null:
		prev_allow = bool(sm_node.get(&"allow_headless_autosave"))
		sm_node.set(&"allow_headless_autosave", false)
	var saved_auto_guard: bool = _suppress_milestone_autosave
	_suppress_milestone_autosave = true
	p4_shortcut_open = false
	p10_miniboss_dead = false
	has_boss_key = false
	r12_gate_open = false
	r12_boss_dead = false
	rat_king_dead = false
	unlocked_poison_shard = false
	unlocked_greed_siphon = false
	chapter01_complete = false
	pickup_p4_taken = false
	pickup_r8_taken = false
	pickup_p11_taken = false
	seal_cistern = false
	seal_prison = false
	seal_burrow = false
	pebble_box_collected = bool(data.get("pebble_box_collected", false))

	var raw_flags: Variant = data.get("flags", {})
	if raw_flags is Dictionary:
		for fk: Variant in (raw_flags as Dictionary).keys():
			set_flag(StringName(String(fk)), bool((raw_flags as Dictionary)[fk]))
	for flat_key: String in ["p4_shortcut_open", "p10_miniboss_dead", "has_boss_key", "r12_gate_open", "r12_boss_dead", "rat_king_dead", "unlocked_poison_shard", "unlocked_greed_siphon", "chapter01_complete", "pickup_p4_taken", "pickup_r8_taken", "pickup_p11_taken", "seal_cistern", "seal_prison", "seal_burrow", "pebble_box_collected"]:
		if data.has(flat_key) and bool(data[flat_key]):
			set_flag(StringName(flat_key), true)
	_suppress_milestone_autosave = saved_auto_guard
	if sm_node != null:
		sm_node.set(&"allow_headless_autosave", prev_allow)

	hearts_changed.emit(hearts, max_hearts)
	pebbles_changed.emit(pebbles)
	reckoning_changed.emit(get_assimilation_ratio(), get_reckoning_tier())
	x_dim_state_changed.emit(x_dim_active)


func return_to_title() -> void:
	get_tree().paused = false
	set_dialogue_active(false)
	set_cinematic_active(false)
	death_overlay_active = false
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method(&"clear_stack"):
		ui.call(&"clear_stack", false)
	current_room_id = &""
	request_room_transition("res://scenes/ui/title_screen.tscn", &"start", true)


func emit_combat_impact(
	world_pos: Vector2,
	ring_strength: float,
	ab_kick: float,
	flash_kick: float,
	shake_px: float,
	hitstop_sec: float = 0.0
) -> void:
	combat_impact.emit(world_pos, ring_strength, ab_kick, flash_kick, shake_px, hitstop_sec)


func emit_hyperglitch(strength: float) -> void:
	hyperglitch_triggered.emit(clampf(strength, 0.0, 1.0))


func record_player_death() -> void:
	death_count += 1


func record_consumed_corpse(corpse_type: StringName) -> Dictionary:
	if corpse_type in [&"roach", &"bat", &"mole", &"rat"]:
		consumed_creature_count += 1
		last_consumed_form = corpse_type
		shapeshift_form_unlocked.emit(corpse_type)
		reckoning_changed.emit(get_assimilation_ratio(), get_reckoning_tier())
		return {"kind": &"form", "id": corpse_type}
	if corpse_type == &"guard":
		consumed_guard_count += 1
		corpse_progress_changed.emit(&"guard", consumed_guard_count)
		if consumed_guard_count >= CORPSES_TO_UNLOCK_ABILITY and not has_ability(&"static_pulse"):
			unlocked_abilities.append(&"static_pulse")
			if selected_ability.is_empty():
				selected_ability = &"static_pulse"
			ability_unlocked.emit(&"static_pulse")
		reckoning_changed.emit(get_assimilation_ratio(), get_reckoning_tier())
		return {
			"kind": &"ability",
			"id": &"static_pulse",
			"count": consumed_guard_count,
			"unlocked": has_ability(&"static_pulse"),
		}
	if corpse_type == &"scientist":
		consumed_scientist_count += 1
		corpse_progress_changed.emit(&"scientist", consumed_scientist_count)
		if consumed_scientist_count >= CORPSES_TO_UNLOCK_ABILITY and not has_ability(&"volatile_rupture"):
			unlocked_abilities.append(&"volatile_rupture")
			if selected_ability.is_empty():
				selected_ability = &"volatile_rupture"
			ability_unlocked.emit(&"volatile_rupture")
		reckoning_changed.emit(get_assimilation_ratio(), get_reckoning_tier())
		return {
			"kind": &"ability",
			"id": &"volatile_rupture",
			"count": consumed_scientist_count,
			"unlocked": has_ability(&"volatile_rupture"),
		}
	return {}


func record_shapeshift(_form: StringName) -> void:
	shapeshift_count += 1
	reckoning_changed.emit(get_assimilation_ratio(), get_reckoning_tier())


func set_dialogue_active(active: bool) -> void:
	if dialogue_active == active:
		return
	dialogue_active = active
	dialogue_state_changed.emit(dialogue_active)


func set_cinematic_active(active: bool, moment_id: StringName = &"") -> void:
	var next_id: StringName = moment_id if active else &""
	if cinematic_active == active and active_cinematic_id == next_id:
		return
	cinematic_active = active
	active_cinematic_id = next_id
	cinematic_state_changed.emit(cinematic_active, active_cinematic_id)


func is_cinematic_seen(moment_id: StringName) -> bool:
	if moment_id.is_empty() or force_replay_cinematics:
		return false
	return has_flag(StringName("cine_seen_" + String(moment_id)))


func mark_cinematic_seen(moment_id: StringName) -> void:
	if moment_id.is_empty():
		return
	set_flag(StringName("cine_seen_" + String(moment_id)), true)


func record_dialogue_choice(choice_key: StringName, choice_val: StringName) -> void:
	if choice_key.is_empty() or choice_val.is_empty():
		return
	dialogue_choices[choice_key] = choice_val
	_sync_flag_entry(StringName("choice_" + String(choice_key) + "_" + String(choice_val)), true)
	reckoning_changed.emit(get_assimilation_ratio(), get_reckoning_tier())


func get_human_corpses_consumed() -> int:
	return consumed_guard_count + consumed_scientist_count


func get_hidden_cache_count() -> int:
	var count: int = 0
	for k in pickup_ids_taken.keys():
		if String(k).begins_with("cache_") and bool(pickup_ids_taken[k]):
			count += 1
	return count


func get_assimilation_ratio() -> float:
	var score: float = float(get_human_corpses_consumed()) * 0.16
	score += minf(float(consumed_creature_count) * 0.04, 0.20)
	score += minf(float(shapeshift_count) * 0.02, 0.14)
	if has_flag(&"sci_confessed_hunger"):
		score += 0.10
	if has_flag(&"voss_embraced_shift"):
		score += 0.10
	if has_flag(&"p21_purged_record"):
		score += 0.12
	if has_flag(&"sci_swore_restraint"):
		score -= 0.06
	if has_flag(&"voss_confronted_dome"):
		score -= 0.05
	if has_flag(&"p21_copied_schematic"):
		score -= 0.06
	return clampf(score, 0.0, 1.0)


func get_reckoning_tier() -> int:
	var r: float = get_assimilation_ratio()
	if r >= 0.65 or get_human_corpses_consumed() >= 4 or (has_ability(&"static_pulse") and has_ability(&"volatile_rupture")):
		return 2
	if r >= 0.25 or get_human_corpses_consumed() >= 2:
		return 1
	return 0


func resolve_ending_id() -> StringName:
	if get_reckoning_tier() >= 2:
		return &"the_new_specimen"
	if has_flag(&"true_ending_witnessed") and (has_flag(&"p21_quarantine_log") or get_human_corpses_consumed() < 3 or get_hidden_cache_count() >= 2):
		return &"witness_of_the_cage"
	return &"the_false_horizon"


func has_ability(ability_id: StringName) -> bool:
	return unlocked_abilities.has(ability_id)


func select_ability(ability_id: StringName) -> bool:
	if not has_ability(ability_id):
		return false
	selected_ability = ability_id
	ability_selection_changed.emit(selected_ability)
	return true


func get_phantom_spawn_probability() -> float:
	return PHANTOM_PROB_CURVE[mini(phantom_stage, PHANTOM_PROB_CURVE.size() - 1)]


func tick_phantom_cooldown(delta: float) -> void:
	phantom_cooldown_remaining = maxf(0.0, phantom_cooldown_remaining - delta)


func roll_phantom_spawn(forced_roll: float = -1.0) -> bool:
	if phantom_cooldown_remaining > 0.0 or active_shapeshift_phantom:
		return false
	var roll: float = randf() if forced_roll < 0.0 else forced_roll
	if roll < get_phantom_spawn_probability():
		active_shapeshift_phantom = true
		phantom_cooldown_remaining = PHANTOM_ENCOUNTER_COOLDOWN
		phantom_stage = mini(phantom_stage + 1, PHANTOM_PROB_CURVE.size() - 1)
		return true
	return false


func notify_phantom_killed(was_shapeshift_spawned: bool) -> void:
	if was_shapeshift_spawned:
		active_shapeshift_phantom = false


func reset_for_respawn() -> void:
	hearts = max_hearts
	x_dim_portal_open = false
	set_x_dim_active(false)
	sanity = max_sanity
	if pebble_box_collected and pebbles < PEBBLE_BOX_DEFAULT:
		set_pebbles(PEBBLE_BOX_DEFAULT)
	is_resting = false
	active_shapeshift_phantom = false
	set_cinematic_active(false)
	death_overlay_active = false
	hearts_changed.emit(hearts, max_hearts)
	request_room_transition(checkpoint_room, StringName(checkpoint_spawn))


func reset_run() -> void:
	hearts = MAX_HEARTS
	x_dim_portal_open = false
	x_dim_boss_dead = false
	light_radius_px = 0.0
	set_x_dim_active(false)
	x_dim_transition_count = 0
	sanity = STARTING_LIGHT
	pebbles = 0
	pebble_box_collected = false
	last_safe_position = Vector2.INF
	is_resting = false
	death_count = 0
	last_consumed_form = &""
	consumed_guard_count = 0
	consumed_scientist_count = 0
	consumed_creature_count = 0
	shapeshift_count = 0
	dialogue_choices.clear()
	dialogue_active = false
	set_cinematic_active(false)
	death_overlay_active = false
	ending_reached = &""
	unlocked_abilities.clear()
	selected_ability = &""
	phantom_stage = 0
	phantom_cooldown_remaining = 0.0
	active_shapeshift_phantom = false
	boss_key_shards = 0
	var _prev_guard: bool = _suppress_milestone_autosave
	_suppress_milestone_autosave = true
	p4_shortcut_open = false
	p10_miniboss_dead = false
	has_boss_key = false
	r12_gate_open = false
	r12_boss_dead = false
	rat_king_dead = false
	unlocked_poison_shard = false
	unlocked_greed_siphon = false
	chapter01_complete = false
	pickup_p4_taken = false
	pickup_r8_taken = false
	pickup_p11_taken = false
	seal_cistern = false
	seal_prison = false
	seal_burrow = false
	_suppress_milestone_autosave = _prev_guard
	visited_rooms.clear()
	bestiary_seen.clear()
	bestiary_kills.clear()
	playtime_sec = 0.0
	current_room_id = &""
	pickup_ids_taken.clear()
	flags.clear()
	checkpoint_room = "res://scenes/rooms/ch01/R1.tscn"
	checkpoint_spawn = "start"
	hearts_changed.emit(hearts, max_hearts)
	pebbles_changed.emit(pebbles)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"reset_audio_state"):
		ad.call(&"reset_audio_state")
	request_room_transition(checkpoint_room, &"start")


func _request_safe_autosave(reason: StringName) -> void:
	if _suppress_milestone_autosave:
		return
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method(&"request_safe_autosave"):
		sm.call(&"request_safe_autosave", reason)


func _sync_flag_entry(flag: StringName, value: bool) -> void:
	var prev: bool = flags.get(flag, false)
	if prev == value:
		return
	flags[flag] = value
	flag_changed.emit(flag, value)


func _set_fade_alpha(alpha: float) -> void:
	if _fade_rect != null:
		_fade_rect.color = Color(0.0, 0.0, 0.0, clampf(alpha, 0.0, 1.0))
