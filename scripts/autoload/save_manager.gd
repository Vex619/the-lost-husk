extends Node
## Atomic JSON save/load autoload with versioned migration and .bak recovery.
## Zero object serialization (plain JSON data only), zero coroutines.

signal save_notice(message: String, is_error: bool)

const SAVE_VERSION: int = 1
const MANUAL_SLOT_COUNT: int = 3
const AUTOSAVE_COOLDOWN_SEC: float = 20.0
const VALID_ROOM_PREFIX: String = "res://scenes/rooms/ch01/"

var allow_headless_autosave: bool = false
var deterministic_clock: bool = false

var _save_dir: String = "user://"
var _autosave_cooldown: float = 0.0
var _last_save_error: String = ""


func _process(delta: float) -> void:
	if _autosave_cooldown > 0.0:
		_autosave_cooldown = maxf(0.0, _autosave_cooldown - delta)


func set_save_dir_override(dir: String) -> void:
	if dir.is_empty():
		_save_dir = "user://"
		return
	_save_dir = dir if dir.ends_with("/") else (dir + "/")


func get_save_dir() -> String:
	return _save_dir


func get_slot_path(slot_idx: int) -> String:
	if slot_idx <= 0:
		return _save_dir + "autosave.json"
	return _save_dir + ("save_slot_%d.json" % clampi(slot_idx, 1, MANUAL_SLOT_COUNT))


func get_last_error() -> String:
	return _last_save_error


func save_atomic(path: String, data: Dictionary) -> Error:
	_ensure_parent_dir(path)
	var tmp_path: String = path + ".tmp"
	var bak_path: String = path + ".bak"
	var f: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		var open_err: Error = FileAccess.get_open_error()
		_last_save_error = "Failed to open temp save (%d)" % open_err
		save_notice.emit(_last_save_error, true)
		return open_err
	var text: String = JSON.stringify(data, "\t")
	if not f.store_string(text):
		f.close()
		_last_save_error = "Failed to write temp save data"
		save_notice.emit(_last_save_error, true)
		return ERR_FILE_CANT_WRITE
	f.close()

	var abs_path: String = ProjectSettings.globalize_path(path)
	var abs_tmp: String = ProjectSettings.globalize_path(tmp_path)
	var abs_bak: String = ProjectSettings.globalize_path(bak_path)
	if FileAccess.file_exists(path):
		var bak_err: Error = DirAccess.rename_absolute(abs_path, abs_bak)
		if bak_err != OK:
			# On filesystems where rename rejects existing destination, remove stale .bak first.
			if FileAccess.file_exists(bak_path):
				DirAccess.remove_absolute(abs_bak)
			bak_err = DirAccess.rename_absolute(abs_path, abs_bak)
			if bak_err != OK:
				_last_save_error = "Failed to rotate backup save (%d)" % bak_err
				save_notice.emit(_last_save_error, true)
				return bak_err
	var move_err: Error = DirAccess.rename_absolute(abs_tmp, abs_path)
	if move_err != OK:
		_last_save_error = "Failed to finalize save file (%d)" % move_err
		save_notice.emit(_last_save_error, true)
		return move_err
	_last_save_error = ""
	return OK


func load_save_file(path: String) -> Dictionary:
	var candidates: Array[String] = [path, path + ".bak"]
	var saw_any: bool = false
	var primary_failed: bool = false
	var last_err_code: String = "missing"
	var last_err_msg: String = "No save file found."

	for idx: int in range(candidates.size()):
		var cand: String = candidates[idx]
		if not FileAccess.file_exists(cand):
			continue
		saw_any = true
		var raw: String = FileAccess.get_file_as_string(cand)
		var parser := JSON.new()
		var parse_err: Error = parser.parse(raw)
		if parse_err != OK:
			if idx == 0:
				primary_failed = true
			last_err_code = "corrupt_json"
			last_err_msg = "Corrupt save (line %d: %s)." % [parser.get_error_line(), parser.get_error_message()]
			continue
		var parsed: Variant = parser.data
		if not (parsed is Dictionary):
			if idx == 0:
				primary_failed = true
			last_err_code = "invalid_root"
			last_err_msg = "Save file root is not a dictionary."
			continue

		var data: Dictionary = (parsed as Dictionary).duplicate(true)
		var ver: int = int(data.get("version", 0))
		if ver > SAVE_VERSION:
			return {
				"ok": false,
				"data": {},
				"used_backup": idx == 1,
				"error": "newer_version",
				"message": "Save file is from a newer build (v%d > v%d)." % [ver, SAVE_VERSION],
			}
		if ver < 0:
			if idx == 0:
				primary_failed = true
			last_err_code = "invalid_version"
			last_err_msg = "Invalid save version (%d)." % ver
			continue
		while ver < SAVE_VERSION:
			data = _migrate_step(data, ver)
			ver += 1
			data["version"] = ver

		var val_err: String = _validate_data(data)
		if not val_err.is_empty():
			if idx == 0:
				primary_failed = true
			last_err_code = "validation_failed"
			last_err_msg = val_err
			continue

		var used_bak: bool = (idx == 1 and primary_failed)
		if used_bak:
			save_notice.emit("Primary save damaged; restored backup.", false)
		return {
			"ok": true,
			"data": data,
			"used_backup": used_bak,
			"error": "",
			"message": "Backup restored." if used_bak else "Save loaded.",
		}

	if not saw_any:
		return {"ok": false, "data": {}, "used_backup": false, "error": "missing", "message": "Empty slot."}
	return {"ok": false, "data": {}, "used_backup": false, "error": last_err_code, "message": last_err_msg}


func save_slot(slot_idx: int) -> Error:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method(&"capture_state"):
		return ERR_UNCONFIGURED
	var clamped: int = clampi(slot_idx, 0, MANUAL_SLOT_COUNT)
	var payload: Dictionary = gs.call(&"capture_state") as Dictionary
	payload["version"] = SAVE_VERSION
	payload["saved_at_unix"] = (1700000000 + int(Engine.get_physics_frames())) if deterministic_clock else int(Time.get_unix_time_from_system())
	payload["slot"] = clamped
	var err: Error = save_atomic(get_slot_path(clamped), payload)
	if err == OK:
		if clamped > 0:
			save_notice.emit("Archive slot %d saved." % clamped, false)
	return err


func load_slot(slot_idx: int) -> Dictionary:
	var clamped: int = clampi(slot_idx, 0, MANUAL_SLOT_COUNT)
	var res: Dictionary = load_save_file(get_slot_path(clamped))
	if not bool(res.get("ok", false)):
		var msg: String = String(res.get("message", "Unable to load save."))
		save_notice.emit(msg, true)
		return res
	var data: Dictionary = res["data"] as Dictionary
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return {"ok": false, "data": {}, "used_backup": false, "error": "missing_gamestate", "message": "GameState missing."}
	gs.call(&"apply_state", data)
	gs.set(&"active_save_slot", clamped)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"reset_audio_state"):
		ad.call(&"reset_audio_state")
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method(&"clear_stack"):
		ui.call(&"clear_stack", false)
	get_tree().paused = false
	var target_room: String = String(data.get("checkpoint_room", "res://scenes/rooms/ch01/R1.tscn"))
	var target_spawn: StringName = StringName(String(data.get("checkpoint_spawn", "start")))
	gs.call(&"request_room_transition", target_room, target_spawn, true)
	return res


func delete_slot(slot_idx: int) -> Error:
	var clamped: int = clampi(slot_idx, 0, MANUAL_SLOT_COUNT)
	var base: String = get_slot_path(clamped)
	var last_err: Error = OK
	for p: String in [base, base + ".bak", base + ".tmp"]:
		if FileAccess.file_exists(p):
			var err: Error = DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
			if err != OK:
				last_err = err
	if last_err == OK:
		save_notice.emit("Save slot cleared.", false)
	else:
		save_notice.emit("Failed to delete save (%d)." % last_err, true)
	return last_err


func get_slot_summary(slot_idx: int) -> Dictionary:
	var clamped: int = clampi(slot_idx, 0, MANUAL_SLOT_COUNT)
	var path: String = get_slot_path(clamped)
	var exists: bool = FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")
	if not exists:
		return {
			"slot": clamped,
			"exists": false,
			"valid": false,
			"room_id": "",
			"seals": 0,
			"deaths": 0,
			"tier": 0,
			"playtime_sec": 0.0,
			"saved_at_unix": 0,
			"error": "missing",
			"used_backup": false,
			"message": "Empty slot.",
		}
	var res: Dictionary = load_save_file(path)
	if not bool(res.get("ok", false)):
		return {
			"slot": clamped,
			"exists": true,
			"valid": false,
			"room_id": "?",
			"seals": 0,
			"deaths": 0,
			"tier": 0,
			"playtime_sec": 0.0,
			"saved_at_unix": 0,
			"error": String(res.get("error", "corrupt")),
			"used_backup": false,
			"message": String(res.get("message", "Corrupt save.")),
		}
	var d: Dictionary = res["data"] as Dictionary
	var flags_d: Dictionary = d.get("flags", {}) as Dictionary if d.get("flags") is Dictionary else {}
	var seals: int = int(bool(flags_d.get("seal_cistern", false))) + int(bool(flags_d.get("seal_prison", false))) + int(bool(flags_d.get("seal_burrow", false)))
	var human_corpses: int = int(d.get("consumed_guard_count", 0)) + int(d.get("consumed_scientist_count", 0))
	var creatures: int = int(d.get("consumed_creature_count", 0))
	var shifts: int = int(d.get("shapeshift_count", 0))
	var score: float = float(human_corpses) * 0.16 + minf(float(creatures) * 0.04, 0.20) + minf(float(shifts) * 0.02, 0.14)
	if bool(flags_d.get("sci_confessed_hunger", false)):
		score += 0.10
	if bool(flags_d.get("voss_embraced_shift", false)):
		score += 0.10
	if bool(flags_d.get("p21_purged_record", false)):
		score += 0.12
	if bool(flags_d.get("sci_swore_restraint", false)):
		score -= 0.06
	if bool(flags_d.get("voss_confronted_dome", false)):
		score -= 0.05
	if bool(flags_d.get("p21_copied_schematic", false)):
		score -= 0.06
	var ratio: float = clampf(score, 0.0, 1.0)
	var abilities_a: Array = d.get("unlocked_abilities", []) as Array if d.get("unlocked_abilities") is Array else []
	var both_ab: bool = abilities_a.has("static_pulse") and abilities_a.has("volatile_rupture")
	var tier: int = 2 if (ratio >= 0.65 or human_corpses >= 4 or both_ab) else (1 if (ratio >= 0.25 or human_corpses >= 2) else 0)
	var rid: String = String(d.get("current_room_id", ""))
	if rid.is_empty():
		rid = String(d.get("checkpoint_room", "")).get_file().get_basename()
	return {
		"slot": clamped,
		"exists": true,
		"valid": true,
		"room_id": rid,
		"seals": seals,
		"deaths": int(d.get("death_count", 0)),
		"tier": tier,
		"playtime_sec": float(d.get("playtime_sec", 0.0)),
		"saved_at_unix": int(d.get("saved_at_unix", 0)),
		"error": "",
		"used_backup": bool(res.get("used_backup", false)),
		"message": String(res.get("message", "")),
	}


func get_latest_valid_slot() -> int:
	var best_slot: int = -1
	var best_ts: int = -1
	for idx: int in range(MANUAL_SLOT_COUNT + 1):
		var s: Dictionary = get_slot_summary(idx)
		if not bool(s.get("valid", false)):
			continue
		var ts: int = int(s.get("saved_at_unix", 0))
		if best_slot < 0 or ts >= best_ts:
			best_slot = idx
			best_ts = ts
	return best_slot


func has_any_save() -> bool:
	return get_latest_valid_slot() >= 0


func request_safe_autosave(reason: StringName) -> bool:
	if DisplayServer.get_name() == "headless" and not allow_headless_autosave:
		return false
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return false
	if bool(gs.call(&"is_transitioning")) or bool(gs.get(&"dialogue_active")) or int(gs.get(&"hearts")) <= 0:
		return false
	var cur_scene: Node = get_tree().current_scene
	if cur_scene != null and cur_scene.has_method(&"is_boss_health_visible") and bool(cur_scene.call(&"is_boss_health_visible")):
		return false
	var bypass_cooldown: bool = (reason == &"checkpoint" or reason == &"milestone")
	if not bypass_cooldown and _autosave_cooldown > 0.0:
		return false
	_autosave_cooldown = AUTOSAVE_COOLDOWN_SEC
	return save_slot(0) == OK


func _migrate_step(d: Dictionary, from_ver: int) -> Dictionary:
	var out: Dictionary = d.duplicate(true)
	if from_ver == 0:
		out["version"] = 1
		if not out.has("saved_at_unix"):
			out["saved_at_unix"] = 0
		if not out.has("slot"):
			out["slot"] = 0
		if not out.has("boss_key_shards"):
			out["boss_key_shards"] = 0
		if not out.has("current_room_id"):
			out["current_room_id"] = String(out.get("checkpoint_room", "")).get_file().get_basename()
		if not out.has("last_consumed_form"):
			out["last_consumed_form"] = ""
		if not out.has("consumed_guard_count"):
			out["consumed_guard_count"] = 0
		if not out.has("consumed_scientist_count"):
			out["consumed_scientist_count"] = 0
		if not out.has("consumed_creature_count"):
			out["consumed_creature_count"] = 0
		if not out.has("shapeshift_count"):
			out["shapeshift_count"] = 0
		if not out.has("ending_reached"):
			out["ending_reached"] = ""
		if not out.has("unlocked_abilities"):
			out["unlocked_abilities"] = []
		if not out.has("selected_ability"):
			out["selected_ability"] = ""
		if not out.has("phantom_stage"):
			out["phantom_stage"] = 0
		if not out.has("phantom_cooldown_remaining"):
			out["phantom_cooldown_remaining"] = 0.0
		if not out.has("dialogue_choices"):
			out["dialogue_choices"] = {}
		if not out.has("visited_rooms"):
			var vr: Dictionary = {}
			var cur_rid: String = String(out.get("current_room_id", ""))
			if not cur_rid.is_empty():
				vr[cur_rid] = true
			out["visited_rooms"] = vr
		if not out.has("bestiary_seen"):
			out["bestiary_seen"] = {}
		if not out.has("bestiary_kills"):
			out["bestiary_kills"] = {}
		if not out.has("playtime_sec"):
			out["playtime_sec"] = 0.0
		if not out.has("x_dim_active"):
			out["x_dim_active"] = false
		if not out.has("x_dim_transition_count"):
			out["x_dim_transition_count"] = 0
		if not out.has("x_dim_boss_dead"):
			out["x_dim_boss_dead"] = false
		if not out.has("x_dim_portal_open"):
			out["x_dim_portal_open"] = false
		if not out.has("flags") or not (out["flags"] is Dictionary):
			out["flags"] = {}
		var fl: Dictionary = out["flags"] as Dictionary
		for flat_k: String in ["pebble_box_collected", "p4_shortcut_open", "p10_miniboss_dead", "has_boss_key", "r12_gate_open", "r12_boss_dead", "rat_king_dead", "unlocked_poison_shard", "unlocked_greed_siphon", "chapter01_complete", "pickup_p4_taken", "pickup_r8_taken", "pickup_p11_taken", "seal_cistern", "seal_prison", "seal_burrow"]:
			if out.has(flat_k) and bool(out[flat_k]):
				fl[flat_k] = true
	return out


func _validate_data(d: Dictionary) -> String:
	for req: String in ["hearts", "max_hearts", "sanity", "checkpoint_room", "flags"]:
		if not d.has(req):
			return "Missing required save key: %s" % req
	var mh: int = int(d["max_hearts"])
	var h: int = int(d["hearts"])
	var san: float = float(d["sanity"])
	if mh < 1 or mh > 20 or h < 0 or h > mh:
		return "Save heart values out of range (%d/%d)." % [h, mh]
	if is_nan(san) or san < 0.0 or san > 200.0:
		return "Save light value out of range."
	var room_path: String = String(d["checkpoint_room"])
	if not room_path.begins_with(VALID_ROOM_PREFIX) or not room_path.ends_with(".tscn"):
		return "Save checkpoint room path invalid."
	if not (d["flags"] is Dictionary):
		return "Save flags must be a dictionary."
	d["version"] = int(d.get("version", SAVE_VERSION))
	d["hearts"] = h
	d["max_hearts"] = mh
	d["pebbles"] = maxi(0, int(d.get("pebbles", 0)))
	d["death_count"] = maxi(0, int(d.get("death_count", 0)))
	return ""


func _ensure_parent_dir(file_path: String) -> void:
	var dir_path: String = file_path.get_base_dir()
	if dir_path.is_empty():
		return
	var abs_dir: String = ProjectSettings.globalize_path(dir_path)
	if not DirAccess.dir_exists_absolute(abs_dir):
		DirAccess.make_dir_recursive_absolute(abs_dir)
