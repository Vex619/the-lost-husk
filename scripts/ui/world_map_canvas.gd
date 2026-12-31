class_name WorldMapCanvas
extends Control
## Custom-drawn 30-room Metroidvania schematic map reading res://data/codex/world_map.json.
## Fog-of-war, real open/locked door ticks, pulsing current room, P5 shrine, boss/seal markers,
## cache pips, mouse click and keyboard/gamepad directional room cursor. Zero coroutines.

signal room_selected(room_data: Dictionary)

const MAP_PATH: String = "res://data/codex/world_map.json"

var _canvas_size: Vector2 = Vector2(1000.0, 620.0)
var _rooms: Dictionary = {}
var _edges: Array = []
var _reveal_all: bool = false
var _selected_id: String = "R1"
var _pulse_time: float = 0.0
var _view_scale: float = 1.0
var _view_offset: Vector2 = Vector2.ZERO


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_load_map()
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		var cur: String = String(gs.get(&"current_room_id"))
		if _rooms.has(cur):
			_selected_id = cur
	call_deferred(&"_emit_selected")


func _process(delta: float) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and bool(gs.get(&"reduce_flashing")):
		return
	_pulse_time += delta
	if _pulse_time >= 0.25:
		_pulse_time = 0.0
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			grab_focus()
			var picked: String = _hit_test(mb.position)
			if not picked.is_empty():
				if picked != _selected_id:
					OssuaryTheme.play_ui_tick(self, false)
				_selected_id = picked
				_emit_selected()
				queue_redraw()
				accept_event()
			return
	var dir: Vector2 = Vector2.ZERO
	if event.is_action_pressed(&"move_left") or event.is_action_pressed(&"ui_left"):
		dir = Vector2.LEFT
	elif event.is_action_pressed(&"move_right") or event.is_action_pressed(&"ui_right"):
		dir = Vector2.RIGHT
	elif event.is_action_pressed(&"move_up") or event.is_action_pressed(&"ui_up"):
		dir = Vector2.UP
	elif event.is_action_pressed(&"move_down") or event.is_action_pressed(&"ui_down"):
		dir = Vector2.DOWN
	if dir != Vector2.ZERO:
		var next_id: String = _find_neighbor(dir)
		if not next_id.is_empty():
			_selected_id = next_id
			_emit_selected()
			OssuaryTheme.play_ui_tick(self, false)
			queue_redraw()
		accept_event()


func set_reveal_all(enabled: bool) -> void:
	_reveal_all = enabled
	queue_redraw()


func get_room_count() -> int:
	return _rooms.size()


func get_visited_count() -> int:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return 0
	var vr: Dictionary = gs.get(&"visited_rooms") as Dictionary
	var cnt: int = 0
	for rid: String in _rooms.keys():
		if bool(vr.get(StringName(rid), false)) or bool(vr.get(rid, false)):
			cnt += 1
	return cnt


func get_selected_room() -> Dictionary:
	if _rooms.has(_selected_id):
		return _rooms[_selected_id] as Dictionary
	return {}


func is_room_visited(rid: String) -> bool:
	if _reveal_all:
		return true
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null:
		return rid == "R1"
	var vr: Dictionary = gs.get(&"visited_rooms") as Dictionary
	return bool(vr.get(StringName(rid), false)) or bool(vr.get(rid, false))


func is_room_adjacent_to_visited(rid: String) -> bool:
	for e_var: Variant in _edges:
		if not (e_var is Dictionary):
			continue
		var e: Dictionary = e_var as Dictionary
		var a: String = String(e.get("from", ""))
		var b: String = String(e.get("to", ""))
		if a == rid and is_room_visited(b):
			return true
		if b == rid and is_room_visited(a):
			return true
	return false


func _load_map() -> void:
	if not FileAccess.file_exists(MAP_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAP_PATH))
	if not (parsed is Dictionary):
		return
	var d: Dictionary = parsed as Dictionary
	var cs: Variant = d.get("canvas_size", [1000, 620])
	if cs is Array and (cs as Array).size() >= 2:
		_canvas_size = Vector2(float((cs as Array)[0]), float((cs as Array)[1]))
	if d.get("rooms") is Dictionary:
		_rooms = d["rooms"] as Dictionary
	if d.get("edges") is Array:
		_edges = d["edges"] as Array


func _update_transform() -> void:
	var pad: float = 28.0
	var avail: Vector2 = Vector2(maxf(size.x - pad * 2.0, 10.0), maxf(size.y - pad * 2.0, 10.0))
	if _rooms.is_empty():
		_view_scale = minf(avail.x / maxf(_canvas_size.x, 1.0), avail.y / maxf(_canvas_size.y, 1.0))
		_view_offset = (size - _canvas_size * _view_scale) * 0.5
		return
	var min_x: float = 1e9
	var min_y: float = 1e9
	var max_x: float = -1e9
	var max_y: float = -1e9
	for rid: String in _rooms.keys():
		var r: Dictionary = _rooms[rid] as Dictionary
		var rx: float = float(r.get("x", 0.0))
		var ry: float = float(r.get("y", 0.0))
		var rw: float = float(r.get("w", 40.0))
		var rh: float = float(r.get("h", 28.0))
		min_x = minf(min_x, rx)
		min_y = minf(min_y, ry)
		max_x = maxf(max_x, rx + rw)
		max_y = maxf(max_y, ry + rh)
	min_y -= 26.0
	max_y += 28.0
	var bbox_w: float = maxf(max_x - min_x, 1.0)
	var bbox_h: float = maxf(max_y - min_y, 1.0)
	_view_scale = minf(avail.x / bbox_w, avail.y / bbox_h)
	var center_in := Vector2(min_x + bbox_w * 0.5, min_y + bbox_h * 0.5)
	_view_offset = size * 0.5 - center_in * _view_scale


func _map_pt(x: float, y: float) -> Vector2:
	return Vector2(x, y) * _view_scale + _view_offset


func _has_visited_zone(zone: String) -> bool:
	if _reveal_all:
		return true
	for rid: String in _rooms.keys():
		var r: Dictionary = _rooms[rid] as Dictionary
		if String(r.get("zone", "hub")) == zone and is_room_visited(rid):
			return true
	return false


func _get_edge_points(a_id: String, b_id: String) -> PackedVector2Array:
	var key_fwd: String = a_id + "->" + b_id
	var key_rev: String = b_id + "->" + a_id
	var raw: Array[Vector2] = []
	if key_fwd == "P11->P13" or key_rev == "P11->P13":
		raw = [Vector2(520.0, 214.0), Vector2(520.0, 270.0), Vector2(710.0, 270.0), Vector2(710.0, 324.0), Vector2(801.0, 324.0)]
	elif key_fwd == "R16->P5" or key_rev == "R16->P5":
		raw = [Vector2(155.0, 187.0), Vector2(155.0, 266.0), Vector2(456.0, 266.0), Vector2(456.0, 306.0), Vector2(502.0, 306.0)]
	elif key_fwd == "R15->P5" or key_rev == "R15->P5":
		raw = [Vector2(501.0, 501.0), Vector2(442.0, 501.0), Vector2(442.0, 350.0), Vector2(484.0, 350.0), Vector2(484.0, 306.0)]
	elif key_fwd == "P4->R1" or key_rev == "P4->R1":
		raw = [Vector2(275.0, 357.0), Vector2(138.0, 357.0), Vector2(138.0, 307.0)]
	elif key_fwd == "P6->R8" or key_rev == "P6->R8":
		raw = [Vector2(582.0, 305.0), Vector2(582.0, 276.0), Vector2(417.0, 276.0), Vector2(417.0, 239.0)]
	else:
		var ca: Vector2 = _room_rect_px(_rooms[a_id] as Dictionary).get_center()
		var cb: Vector2 = _room_rect_px(_rooms[b_id] as Dictionary).get_center()
		return PackedVector2Array([ca, cb])
	var pts := PackedVector2Array()
	for p: Vector2 in raw:
		pts.append(_map_pt(p.x, p.y))
	return pts


func _longest_segment_mid(pts: PackedVector2Array) -> Vector2:
	if pts.size() < 2:
		return Vector2.ZERO
	var best_len: float = -1.0
	var best_mid: Vector2 = (pts[0] + pts[1]) * 0.5
	for i: int in range(pts.size() - 1):
		var seg_len: float = pts[i].distance_to(pts[i + 1])
		if seg_len > best_len:
			best_len = seg_len
			best_mid = (pts[i] + pts[i + 1]) * 0.5
	return best_mid


func _room_rect_px(r: Dictionary) -> Rect2:
	var pos := Vector2(float(r.get("x", 0.0)), float(r.get("y", 0.0))) * _view_scale + _view_offset
	var sz := Vector2(float(r.get("w", 40.0)), float(r.get("h", 28.0))) * _view_scale
	return Rect2(pos, sz)


func _zone_fill(zone: String) -> Color:
	match zone:
		"lake": return Color("#172C2F")
		"forest": return Color("#232C1C")
		"ice": return Color("#26353A")
		"bloodmoon": return Color("#371921")
		_: return Color("#22302B")


func _zone_rim(zone: String) -> Color:
	match zone:
		"lake": return Color("#2F8F96")
		"forest": return OssuaryTheme.COL_ZONE_FOREST
		"ice": return OssuaryTheme.COL_ZONE_ICE
		"bloodmoon": return OssuaryTheme.COL_ZONE_BLOODMOON
		_: return OssuaryTheme.COL_ZONE_HUB


func _draw() -> void:
	_update_transform()
	draw_rect(Rect2(Vector2.ZERO, size), OssuaryTheme.COL_VOID)

	# 0. Subtle architectural blueprint grid
	var grid_col := Color("#0C0A0E")
	var gx: float = 32.0
	while gx < size.x:
		draw_line(Vector2(gx, 0.0), Vector2(gx, size.y), grid_col, 1.0)
		gx += 32.0
	var gy: float = 32.0
	while gy < size.y:
		draw_line(Vector2(0.0, gy), Vector2(size.x, gy), grid_col, 1.0)
		gy += 32.0

	draw_rect(Rect2(Vector2.ZERO, size), Color("#4E665D") if has_focus() else OssuaryTheme.COL_RIM, false, 2.0)

	var gs: Node = get_node_or_null("/root/GameState")
	var cur_id: String = String(gs.get(&"current_room_id")) if gs != null else ""

	# 1. Routed edges between visible rooms
	for e_var: Variant in _edges:
		if not (e_var is Dictionary):
			continue
		var e: Dictionary = e_var as Dictionary
		var a_id: String = String(e.get("from", ""))
		var b_id: String = String(e.get("to", ""))
		if not _rooms.has(a_id) or not _rooms.has(b_id):
			continue
		var a_vis: bool = is_room_visited(a_id)
		var b_vis: bool = is_room_visited(b_id)
		if not a_vis and not b_vis:
			continue
		var pts: PackedVector2Array = _get_edge_points(a_id, b_id)
		var lock_f: String = String(e.get("locked_flag", ""))
		var is_locked: bool = (not lock_f.is_empty()) and (gs == null or not bool(gs.call(&"has_flag", StringName(lock_f))))
		draw_polyline(pts, OssuaryTheme.COL_WARN if is_locked else OssuaryTheme.COL_STONE_RIM, 2.0)
		if is_locked:
			var mid: Vector2 = _longest_segment_mid(pts)
			draw_rect(Rect2(mid - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), OssuaryTheme.COL_WARN)

	# 2. Rooms
	var fnt: Font = get_theme_default_font()
	for rid: String in _rooms.keys():
		var r: Dictionary = _rooms[rid] as Dictionary
		var vis: bool = is_room_visited(rid)
		var adj: bool = (not vis) and is_room_adjacent_to_visited(rid)
		if not vis and not adj:
			continue
		var rect: Rect2 = _room_rect_px(r)
		var is_sel: bool = (rid == _selected_id)
		if vis:
			var zone_s: String = String(r.get("zone", "hub"))
			draw_rect(rect, _zone_fill(zone_s), true)
			draw_rect(rect, OssuaryTheme.COL_CYAN if is_sel else _zone_rim(zone_s), false, 3.0 if is_sel else 1.5)
			if fnt != null:
				draw_string(fnt, rect.position + Vector2(2.0, rect.size.y * 0.5 + 4.0), rid, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 4.0, clampi(int(roundf(10.0 * _view_scale)), 9, 13), OssuaryTheme.COL_BODY)
			if bool(r.get("is_checkpoint", false)):
				var cp: Vector2 = Vector2(rect.position.x + 7.0, rect.position.y + 7.0)
				draw_line(cp + Vector2(-3.0, 0.0), cp + Vector2(3.0, 0.0), OssuaryTheme.COL_CYAN, 2.0)
				draw_line(cp + Vector2(0.0, -3.0), cp + Vector2(0.0, 3.0), OssuaryTheme.COL_CYAN, 2.0)
			var boss_id: String = String(r.get("boss_id", ""))
			if not boss_id.is_empty():
				var seal_f: String = String(r.get("seal_flag", ""))
				var cleared: bool = gs != null and not seal_f.is_empty() and bool(gs.call(&"has_flag", StringName(seal_f)))
				var tri_c: Vector2 = Vector2(rect.end.x - 8.0, rect.position.y + 8.0)
				var pts_tri := PackedVector2Array([tri_c + Vector2(0.0, -4.0), tri_c + Vector2(4.0, 4.0), tri_c + Vector2(-4.0, 4.0)])
				draw_colored_polygon(pts_tri, OssuaryTheme.COL_STONE_RIM if cleared else OssuaryTheme.COL_WARN)
			var cache_id: String = String(r.get("cache_id", ""))
			if not cache_id.is_empty():
				var taken: bool = gs != null and bool(gs.call(&"is_pickup_taken", cache_id))
				if not taken:
					draw_rect(Rect2(Vector2(rect.end.x - 7.0, rect.end.y - 7.0), Vector2(4.0, 4.0)), OssuaryTheme.COL_CYAN)
			if rid == cur_id:
				var d: Vector2 = rect.get_center() + Vector2(0.0, -rect.size.y * 0.5 - 5.0)
				var reduced_fl: bool = gs != null and bool(gs.get(&"reduce_flashing"))
				var pulse: float = 4.5 if reduced_fl else (5.0 if (int((Engine.get_physics_frames() * 1000 / 60) / 350) % 2 == 0) else 4.0)
				var diamond := PackedVector2Array([d + Vector2(0.0, -pulse), d + Vector2(pulse, 0.0), d + Vector2(0.0, pulse), d + Vector2(-pulse, 0.0)])
				draw_colored_polygon(diamond, OssuaryTheme.COL_CYAN)
		else:
			draw_rect(rect, Color(0.04, 0.04, 0.05, 0.7), true)
			draw_rect(rect, OssuaryTheme.COL_CYAN if is_sel else OssuaryTheme.COL_PLUM, false, 1.0)
			if fnt != null:
				draw_string(fnt, rect.position + Vector2(2.0, rect.size.y * 0.5 + 4.0), "?", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 4.0, 11, OssuaryTheme.COL_BONE)

	# 3. WCAG AA wing sector labels (shown when any room in that wing is discovered or reveal_all)
	if fnt != null:
		var wing_headers: Array[Array] = [
			["lake", "WING I : BLACK LAKE", Vector2(122.0, 148.0), Color("#6AC7CC")],
			["forest", "WING II : ROT-FOREST & PRISON", Vector2(552.0, 134.0), Color("#A3B084")],
			["hub", "CORE HUB", Vector2(110.0, 392.0), Color("#9CA69B")],
			["ice", "WING III : BLACK-ICE RIFT", Vector2(468.0, 540.0), Color("#8EC4C0")],
			["bloodmoon", "WING IV : BLOOD-MOON & R12", Vector2(720.0, 208.0), Color("#DF7B7B")],
		]
		for wh: Array in wing_headers:
			if not _has_visited_zone(String(wh[0])):
				continue
			var col: Color = wh[3] as Color
			draw_string(fnt, _map_pt((wh[2] as Vector2).x, (wh[2] as Vector2).y), String(wh[1]), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, col)


func _hit_test(pos: Vector2) -> String:
	for rid: String in _rooms.keys():
		if not is_room_visited(rid) and not is_room_adjacent_to_visited(rid):
			continue
		if _room_rect_px(_rooms[rid] as Dictionary).has_point(pos):
			return rid
	return ""


func _find_neighbor(dir: Vector2) -> String:
	if not _rooms.has(_selected_id):
		return ""
	var origin: Vector2 = _room_rect_px(_rooms[_selected_id] as Dictionary).get_center()
	var best_id: String = ""
	var best_score: float = 1e9
	for rid: String in _rooms.keys():
		if rid == _selected_id:
			continue
		if not is_room_visited(rid) and not is_room_adjacent_to_visited(rid):
			continue
		var delta_v: Vector2 = _room_rect_px(_rooms[rid] as Dictionary).get_center() - origin
		var proj: float = delta_v.dot(dir)
		if proj <= 8.0:
			continue
		var perp: float = absf(delta_v.cross(dir))
		var score: float = proj + perp * 1.8
		if score < best_score:
			best_score = score
			best_id = rid
	return best_id


func _emit_selected() -> void:
	if _rooms.has(_selected_id):
		room_selected.emit(_rooms[_selected_id] as Dictionary)
