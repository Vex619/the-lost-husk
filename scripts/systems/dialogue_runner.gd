class_name DialogueRunner
extends RefCounted
## Sandboxed data-driven dialogue graph runner (zero eval, zero coroutines).
## Loads res://data/dialogue/ch01_graphs.json and res://data/dialogue/strings_en.json.

const GRAPHS_PATH: String = "res://data/dialogue/ch01_graphs.json"
const STRINGS_PATH: String = "res://data/dialogue/strings_en.json"

static var _cached_graphs: Dictionary = {}
static var _cached_strings: Dictionary = {}
static var _cache_loaded: bool = false

var _active: bool = false
var _graph_id: String = ""
var _graph: Dictionary = {}
var _current_node_id: String = ""
var _current_node: Dictionary = {}
var _vars: Dictionary = {}
var _visible_choices: Array[Dictionary] = []
var _last_eval_ok: bool = true
var _last_eval_error: String = ""
var _bound_gs: Node = null


static func ensure_loaded() -> void:
	if _cache_loaded:
		return
	_cache_loaded = true
	if FileAccess.file_exists(GRAPHS_PATH):
		var raw_g: String = FileAccess.get_file_as_string(GRAPHS_PATH)
		var parsed_g: Variant = JSON.parse_string(raw_g)
		if parsed_g is Dictionary:
			var g_dict: Dictionary = parsed_g as Dictionary
			var inner: Variant = g_dict.get("graphs", {})
			if inner is Dictionary:
				_cached_graphs = inner as Dictionary
	if FileAccess.file_exists(STRINGS_PATH):
		var raw_s: String = FileAccess.get_file_as_string(STRINGS_PATH)
		var parsed_s: Variant = JSON.parse_string(raw_s)
		if parsed_s is Dictionary:
			_cached_strings = parsed_s as Dictionary


static func localize_static(key: String) -> String:
	ensure_loaded()
	if _cached_strings.has(key):
		return String(_cached_strings[key])
	return "<MISSING:%s>" % key


static func get_graph_ids() -> PackedStringArray:
	ensure_loaded()
	var ids: PackedStringArray = PackedStringArray()
	for k in _cached_graphs.keys():
		ids.append(String(k))
	return ids


func localize(key: String) -> String:
	return DialogueRunner.localize_static(key)


func start(graph_id: String, gs: Node = null) -> bool:
	ensure_loaded()
	if not _cached_graphs.has(graph_id):
		push_error("DialogueRunner: unknown graph_id '%s'" % graph_id)
		return false
	_graph_id = graph_id
	_graph = (_cached_graphs[graph_id] as Dictionary).duplicate(true)
	_bound_gs = gs
	_vars.clear()
	var defaults: Variant = _graph.get("vars", {})
	if defaults is Dictionary:
		for k in (defaults as Dictionary).keys():
			_vars[String(k)] = (defaults as Dictionary)[k]
	if _bound_gs != null:
		sync_from_game_state(_bound_gs)
	var start_id: String = String(_graph.get("start", ""))
	if start_id.is_empty():
		return false
	_active = true
	return _goto(start_id)


func is_active() -> bool:
	return _active


func get_graph_id() -> String:
	return _graph_id


func get_current_node_id() -> String:
	return _current_node_id


func get_current_speaker() -> String:
	var key: String = String(_current_node.get("speaker", ""))
	if key.is_empty():
		return ""
	return localize(key)


func get_current_line() -> String:
	var key: String = String(_current_node.get("line", ""))
	if key.is_empty():
		return ""
	return localize(key)


func get_visible_choices() -> Array[Dictionary]:
	return _visible_choices


func has_next() -> bool:
	return _active and _current_node.has("next") and not String(_current_node.get("next", "")).is_empty()


func advance() -> bool:
	if not has_next():
		close()
		return false
	return _goto(String(_current_node["next"]))


func choose(index: int) -> bool:
	if not _active or index < 0 or index >= _visible_choices.size():
		return false
	var choice: Dictionary = _visible_choices[index]
	var sets: Variant = choice.get("set", {})
	if sets is Dictionary:
		_apply_set(sets as Dictionary)
	var target: String = String(choice.get("to", ""))
	return _goto(target)


func close() -> void:
	_active = false
	_visible_choices.clear()
	_current_node_id = ""
	_current_node = {}


func get_var(var_name: String, default_val: Variant = null) -> Variant:
	if _vars.has(var_name):
		return _vars[var_name]
	return default_val


func get_last_eval_ok() -> bool:
	return _last_eval_ok


func get_last_eval_error() -> String:
	return _last_eval_error


func sync_from_game_state(gs: Node) -> void:
	if gs == null:
		return
	var map_values: Dictionary = {
		"sanity": float(gs.get(&"sanity")),
		"human_corpses": int(gs.call(&"get_human_corpses_consumed")) if gs.has_method(&"get_human_corpses_consumed") else (int(gs.get(&"consumed_guard_count")) + int(gs.get(&"consumed_scientist_count"))),
		"creature_corpses": int(gs.get(&"consumed_creature_count")),
		"shapeshift_count": int(gs.get(&"shapeshift_count")),
		"seals": int(gs.call(&"get_seal_count")) if gs.has_method(&"get_seal_count") else 0,
		"deaths": int(gs.get(&"death_count")),
		"caches": int(gs.call(&"get_hidden_cache_count")) if gs.has_method(&"get_hidden_cache_count") else 0,
		"assimilation_pct": int(roundf(float(gs.call(&"get_assimilation_ratio")) * 100.0)) if gs.has_method(&"get_assimilation_ratio") else 0,
		"has_boss_key": bool(gs.get(&"has_boss_key")),
		"rat_king_dead": bool(gs.get(&"rat_king_dead")),
	}
	for k in map_values.keys():
		if _vars.has(k):
			_vars[k] = map_values[k]
	var flag_keys: Array[String] = [
		"scientist_met", "voss_met", "p21_quarantine_log",
		"sci_confessed_hunger", "sci_swore_restraint", "sci_asked_origin",
		"voss_confronted_dome", "voss_embraced_shift", "voss_kept_silence",
		"p21_purged_record", "p21_copied_schematic",
		"r17_rejected_specimen", "true_ending_witnessed",
	]
	if gs.has_method(&"has_flag"):
		for fk in flag_keys:
			if _vars.has(fk):
				_vars[fk] = bool(gs.call(&"has_flag", StringName(fk)))


func commit_to_game_state(gs: Node, updates: Dictionary) -> void:
	if gs == null or updates.is_empty():
		return
	var choice_flag_map: Dictionary = {
		"sci_confessed_hunger": [&"sci_stance", &"hunger"],
		"sci_swore_restraint": [&"sci_stance", &"restraint"],
		"sci_asked_origin": [&"sci_stance", &"origin"],
		"voss_confronted_dome": [&"voss_stance", &"dome"],
		"voss_embraced_shift": [&"voss_stance", &"shift"],
		"voss_kept_silence": [&"voss_stance", &"silence"],
		"p21_purged_record": [&"p21_record", &"purged"],
		"p21_copied_schematic": [&"p21_record", &"copied"],
		"true_ending_witnessed": [&"archive_note", &"witness"],
	}
	for k in updates.keys():
		var val: Variant = updates[k]
		if typeof(val) == TYPE_BOOL:
			if gs.has_method(&"set_flag"):
				gs.call(&"set_flag", StringName(String(k)), bool(val))
			if bool(val) and choice_flag_map.has(String(k)) and gs.has_method(&"record_dialogue_choice"):
				var pair: Array = choice_flag_map[String(k)] as Array
				gs.call(&"record_dialogue_choice", pair[0] as StringName, pair[1] as StringName)
			elif String(k) == "true_ending_witnessed" and not bool(val) and gs.has_method(&"record_dialogue_choice"):
				gs.call(&"record_dialogue_choice", &"archive_note", &"blind")


func evaluate_expr(expr: String, vars: Dictionary) -> Variant:
	_last_eval_ok = true
	_last_eval_error = ""
	var trimmed: String = expr.strip_edges()
	if trimmed.is_empty():
		return true
	var tokens: Array[Dictionary] = _tokenize(trimmed)
	if not _last_eval_ok:
		return false
	var parser_state: Dictionary = {"tokens": tokens, "pos": 0}
	var result: Variant = _parse_or(parser_state, vars)
	if _last_eval_ok and int(parser_state["pos"]) < tokens.size():
		_fail_eval("unexpected trailing token '%s'" % String(tokens[int(parser_state["pos"])]["val"]))
		return false
	return result


func _goto(node_id: String) -> bool:
	var nodes: Dictionary = _graph.get("nodes", {}) as Dictionary
	if not nodes.has(node_id):
		push_error("DialogueRunner: missing target node '%s' in '%s'" % [node_id, _graph_id])
		close()
		return false
	_current_node_id = node_id
	_current_node = nodes[node_id] as Dictionary
	var sets: Variant = _current_node.get("set", {})
	if sets is Dictionary:
		_apply_set(sets as Dictionary)
	if bool(_current_node.get("end", false)):
		close()
		return true
	_visible_choices.clear()
	if _current_node.has("choices"):
		var raw_choices: Array = _current_node["choices"] as Array
		for c_var in raw_choices:
			if not (c_var is Dictionary):
				continue
			var c_dict: Dictionary = c_var as Dictionary
			var cond: String = String(c_dict.get("if", ""))
			if cond.is_empty() or bool(evaluate_expr(cond, _vars)):
				_visible_choices.append(c_dict)
	return true


func _apply_set(sets: Dictionary) -> void:
	if sets.is_empty():
		return
	var updates: Dictionary = {}
	for k in sets.keys():
		var ks: String = String(k)
		if not _vars.has(ks):
			push_error("DialogueRunner: attempted to set undeclared variable '%s'" % ks)
			continue
		var raw_v: Variant = sets[k]
		if typeof(raw_v) == TYPE_STRING:
			var ev: Variant = evaluate_expr(String(raw_v), _vars)
			if _last_eval_ok:
				updates[ks] = ev
		else:
			updates[ks] = raw_v
	for k in updates.keys():
		_vars[k] = updates[k]
	if _bound_gs != null:
		commit_to_game_state(_bound_gs, updates)


func _fail_eval(msg: String) -> void:
	if _last_eval_ok:
		_last_eval_ok = false
		_last_eval_error = msg
		push_error("DialogueRunner eval error: %s" % msg)


func _tokenize(src: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var i: int = 0
	var n: int = src.length()
	while i < n:
		var ch: String = src[i]
		if ch == " " or ch == "\t" or ch == "\n" or ch == "\r":
			i += 1
			continue
		if i + 1 < n:
			var two: String = src.substr(i, 2)
			if two in ["==", "!=", "<=", ">="]:
				out.append({"type": "op", "val": two})
				i += 2
				continue
		if ch in ["(", ")", "+", "-", "*", "/", "%", "<", ">"]:
			out.append({"type": "sym" if ch in ["(", ")"] else "op", "val": ch})
			i += 1
			continue
		if ch == "'":
			i += 1
			var s_start: int = i
			while i < n and src[i] != "'":
				i += 1
			if i >= n:
				_fail_eval("unterminated string literal")
				return []
			out.append({"type": "str", "val": src.substr(s_start, i - s_start)})
			i += 1
			continue
		if ch >= "0" and ch <= "9":
			var num_start: int = i
			var has_dot: bool = false
			while i < n and ((src[i] >= "0" and src[i] <= "9") or (src[i] == "." and not has_dot)):
				if src[i] == ".":
					has_dot = true
				i += 1
			var raw_num: String = src.substr(num_start, i - num_start)
			out.append({"type": "num", "val": float(raw_num) if has_dot else int(raw_num)})
			continue
		if _is_ident_start(ch):
			var id_start: int = i
			while i < n and _is_ident_char(src[i]):
				i += 1
			var word: String = src.substr(id_start, i - id_start)
			if word == "true" or word == "True":
				out.append({"type": "bool", "val": true})
			elif word == "false" or word == "False":
				out.append({"type": "bool", "val": false})
			elif word in ["and", "or", "not"]:
				out.append({"type": "kw", "val": word})
			else:
				out.append({"type": "id", "val": word})
			continue
		_fail_eval("unsupported character '%s'" % ch)
		return []
	return out


func _is_ident_start(ch: String) -> bool:
	return (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or ch == "_"


func _is_ident_char(ch: String) -> bool:
	return _is_ident_start(ch) or (ch >= "0" and ch <= "9")


func _peek(state: Dictionary) -> Dictionary:
	var tokens: Array = state["tokens"] as Array
	var pos: int = int(state["pos"])
	if pos < tokens.size():
		return tokens[pos] as Dictionary
	return {}


func _consume(state: Dictionary) -> Dictionary:
	var tok: Dictionary = _peek(state)
	state["pos"] = int(state["pos"]) + 1
	return tok


func _parse_or(state: Dictionary, vars: Dictionary) -> Variant:
	var left: Variant = _parse_and(state, vars)
	while _last_eval_ok:
		var tok: Dictionary = _peek(state)
		if String(tok.get("type", "")) == "kw" and String(tok.get("val", "")) == "or":
			_consume(state)
			var right: Variant = _parse_and(state, vars)
			left = bool(left) or bool(right)
		else:
			break
	return left


func _parse_and(state: Dictionary, vars: Dictionary) -> Variant:
	var left: Variant = _parse_not(state, vars)
	while _last_eval_ok:
		var tok: Dictionary = _peek(state)
		if String(tok.get("type", "")) == "kw" and String(tok.get("val", "")) == "and":
			_consume(state)
			var right: Variant = _parse_not(state, vars)
			left = bool(left) and bool(right)
		else:
			break
	return left


func _parse_not(state: Dictionary, vars: Dictionary) -> Variant:
	var tok: Dictionary = _peek(state)
	if String(tok.get("type", "")) == "kw" and String(tok.get("val", "")) == "not":
		_consume(state)
		return not bool(_parse_not(state, vars))
	return _parse_compare(state, vars)


func _parse_compare(state: Dictionary, vars: Dictionary) -> Variant:
	var left: Variant = _parse_add(state, vars)
	var tok: Dictionary = _peek(state)
	if String(tok.get("type", "")) == "op" and String(tok.get("val", "")) in ["==", "!=", "<", "<=", ">", ">="]:
		var op_s: String = String(_consume(state)["val"])
		var right: Variant = _parse_add(state, vars)
		match op_s:
			"==":
				return left == right
			"!=":
				return left != right
			"<":
				return float(left) < float(right)
			"<=":
				return float(left) <= float(right)
			">":
				return float(left) > float(right)
			">=":
				return float(left) >= float(right)
	return left


func _parse_add(state: Dictionary, vars: Dictionary) -> Variant:
	var left: Variant = _parse_mul(state, vars)
	while _last_eval_ok:
		var tok: Dictionary = _peek(state)
		if String(tok.get("type", "")) == "op" and String(tok.get("val", "")) in ["+", "-"]:
			var op_s: String = String(_consume(state)["val"])
			var right: Variant = _parse_mul(state, vars)
			left = (float(left) + float(right)) if op_s == "+" else (float(left) - float(right))
		else:
			break
	return left


func _parse_mul(state: Dictionary, vars: Dictionary) -> Variant:
	var left: Variant = _parse_unary(state, vars)
	while _last_eval_ok:
		var tok: Dictionary = _peek(state)
		if String(tok.get("type", "")) == "op" and String(tok.get("val", "")) in ["*", "/", "%"]:
			var op_s: String = String(_consume(state)["val"])
			var right: Variant = _parse_unary(state, vars)
			if op_s == "*":
				left = float(left) * float(right)
			elif op_s == "/":
				if is_zero_approx(float(right)):
					_fail_eval("division by zero")
					return 0.0
				left = float(left) / float(right)
			else:
				if int(right) == 0:
					_fail_eval("modulo by zero")
					return 0
				left = int(left) % int(right)
		else:
			break
	return left


func _parse_unary(state: Dictionary, vars: Dictionary) -> Variant:
	var tok: Dictionary = _peek(state)
	if String(tok.get("type", "")) == "op" and String(tok.get("val", "")) == "-":
		_consume(state)
		return -float(_parse_unary(state, vars))
	return _parse_primary(state, vars)


func _parse_primary(state: Dictionary, vars: Dictionary) -> Variant:
	var tok: Dictionary = _peek(state)
	if tok.is_empty():
		_fail_eval("unexpected end of expression")
		return false
	var ttype: String = String(tok.get("type", ""))
	if ttype in ["num", "bool", "str"]:
		_consume(state)
		return tok["val"]
	if ttype == "id":
		_consume(state)
		var name_s: String = String(tok["val"])
		if not vars.has(name_s):
			_fail_eval("undeclared variable '%s'" % name_s)
			return false
		return vars[name_s]
	if ttype == "sym" and String(tok.get("val", "")) == "(":
		_consume(state)
		var inner: Variant = _parse_or(state, vars)
		var close_tok: Dictionary = _peek(state)
		if String(close_tok.get("type", "")) != "sym" or String(close_tok.get("val", "")) != ")":
			_fail_eval("missing closing parenthesis")
			return false
		_consume(state)
		return inner
	_fail_eval("unexpected token '%s'" % String(tok.get("val", "")))
	return false
