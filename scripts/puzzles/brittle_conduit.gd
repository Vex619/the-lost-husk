class_name BrittleConduit
extends StaticBody2D
## Fracturable heavy support conduit broken by enemy charge (e.g. Briar Stalker
## scythe rush or Guard strike) or Mole tremor; explicitly rejects ordinary light
## melee/shard/pebble attacks with clear non-color failure feedback.
## Strictly typed GDScript 2.0, zero coroutines.

signal conduit_broken(source_kind: StringName)
signal impact_rejected(reason: StringName)

const COL_OUTLINE: Color = Color(0.03, 0.03, 0.04, 1.0)
const COL_PIPE: Color = Color(0.32, 0.34, 0.36, 1.0)
const COL_CRACK: Color = Color(0.86, 0.88, 0.84, 1.0)
const COL_FAIL: Color = Color(0.86, 0.34, 0.34, 1.0)

@export var conduit_size: Vector2 = Vector2(44.0, 128.0)
@export var broken_flag: StringName = &""
@export var accept_enemy_charge: bool = true
@export var accept_mole_tremor: bool = true
@export var tremor_radius_px: float = 160.0
@export var linked_cover_path: NodePath = NodePath("")
@export var cover_shift_offset: Vector2 = Vector2(0.0, -76.0)

var _broken: bool = false
var _last_failure_reason: StringName = &""
var _reject_timer: float = 0.0
var _collider: CollisionShape2D = null
var _sensor: Area2D = null
var _feedback_label: Label = null
var _cover_base_pos: Vector2 = Vector2.ZERO
var _cover_cached: bool = false


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	collision_layer = 1
	collision_mask = 0
	add_to_group(&"brittle_conduit")
	_ensure_collider()
	_build_sensor()
	_ensure_feedback_label()
	if not linked_cover_path.is_empty():
		var cov: Node2D = get_node_or_null(linked_cover_path) as Node2D
		if cov != null:
			_cover_base_pos = cov.position
			_cover_cached = true
	if not broken_flag.is_empty():
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method(&"has_flag") and bool(gs.call(&"has_flag", broken_flag)):
			_apply_broken(false, &"restored")
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _reject_timer > 0.0:
		_reject_timer = maxf(0.0, _reject_timer - delta)
		if _feedback_label != null:
			_feedback_label.visible = _reject_timer > 0.0
		queue_redraw()
	if _broken:
		if _cover_cached and not linked_cover_path.is_empty():
			var cov: Node2D = get_node_or_null(linked_cover_path) as Node2D
			if cov != null:
				cov.position = cov.position.move_toward(_cover_base_pos + cover_shift_offset, 240.0 * delta)
		return

	if accept_enemy_charge and _sensor != null:
		for body: Node2D in _sensor.get_overlapping_bodies():
			if body == null or not is_instance_valid(body):
				continue
			var scr: Script = body.get_script() as Script
			if scr == null:
				continue
			var sp: String = scr.resource_path
			if sp.ends_with("/briar_stalker.gd") and int(body.get(&"current_state")) == 2:
				apply_heavy_impact(&"enemy_charge", body.global_position)
				return
			if sp.ends_with("/guard_enemy.gd") and int(body.get(&"current_state")) == 3:
				apply_heavy_impact(&"enemy_charge", body.global_position)
				return

	if accept_mole_tremor:
		var p: Node = get_parent()
		if p != null:
			for ch: Node in p.get_children():
				if not (ch is Node2D):
					continue
				var n2 := ch as Node2D
				if global_position.distance_to(n2.global_position) > tremor_radius_px:
					continue
				var scr_m: Script = ch.get_script() as Script
				if scr_m != null and scr_m.resource_path.ends_with("/mole.gd"):
					apply_heavy_impact(&"mole_tremor", n2.global_position)
					return
				if ch.has_method(&"is_mole_burrowing") and bool(ch.call(&"is_mole_burrowing")):
					apply_heavy_impact(&"mole_tremor", n2.global_position)
					return


func is_broken() -> bool:
	return _broken


func get_last_failure_reason() -> StringName:
	return _last_failure_reason


func take_damage(_amount: float) -> void:
	receive_light_hit(&"light_attack")


func receive_light_hit(_source_kind: StringName) -> void:
	if _broken:
		return
	_last_failure_reason = &"insufficient_force"
	_reject_timer = 1.8
	if _feedback_label != null:
		_feedback_label.text = "TOO THICK — LURE CHARGE OR TREMOR"
		_feedback_label.visible = true
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx_at"):
		ad.call(&"play_sfx_at", &"step_metal_01", global_position, -7.0, 0.04, &"SFX", 0.78)
	impact_rejected.emit(&"insufficient_force")
	queue_redraw()


func apply_heavy_impact(source_kind: StringName, _impact_pos: Vector2 = Vector2.ZERO) -> bool:
	if _broken:
		return false
	if source_kind != &"enemy_charge" and source_kind != &"mole_tremor" and source_kind != &"boss_attack":
		receive_light_hit(source_kind)
		return false
	_apply_broken(true, source_kind)
	return true


func _apply_broken(with_fx: bool, source_kind: StringName) -> void:
	_broken = true
	collision_layer = 0
	if _collider != null:
		_collider.set_deferred(&"disabled", true)
		_collider.disabled = true
	if _sensor != null:
		_sensor.set_deferred(&"monitoring", false)
	if not broken_flag.is_empty():
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method(&"set_flag"):
			gs.call(&"set_flag", broken_flag, true)
	if with_fx:
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null and ad.has_method(&"play_sfx_at"):
			ad.call(&"play_sfx_at", &"mv_burrow_breach", global_position, -4.0, 0.05)
		conduit_broken.emit(source_kind)
	queue_redraw()


func _on_sensor_area_entered(area: Area2D) -> void:
	if _broken:
		return
	var scr: Script = area.get_script() as Script
	if scr == null:
		return
	var sp: String = scr.resource_path
	if sp.ends_with("/melee_slash.gd") or sp.ends_with("/shard_projectile.gd") or sp.ends_with("/pebble_projectile.gd"):
		receive_light_hit(&"light_attack")


func _ensure_collider() -> void:
	for ch: Node in get_children():
		if ch is CollisionShape2D:
			_collider = ch as CollisionShape2D
			return
	_collider = CollisionShape2D.new()
	_collider.name = &"CollisionShape2D"
	var rect := RectangleShape2D.new()
	rect.size = conduit_size
	_collider.shape = rect
	add_child(_collider)


func _build_sensor() -> void:
	_sensor = Area2D.new()
	_sensor.name = &"ImpactSensor"
	_sensor.monitoring = true
	_sensor.collision_layer = 0
	_sensor.collision_mask = 1
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = conduit_size + Vector2(36.0, 20.0)
	cs.shape = rect
	_sensor.add_child(cs)
	_sensor.area_entered.connect(_on_sensor_area_entered)
	add_child(_sensor)


func _ensure_feedback_label() -> void:
	_feedback_label = Label.new()
	_feedback_label.name = &"FeedbackLabel"
	_feedback_label.position = Vector2(-140.0, -conduit_size.y * 0.5 - 32.0)
	_feedback_label.custom_minimum_size = Vector2(280.0, 20.0)
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feedback_label.add_theme_font_size_override(&"font_size", 11)
	_feedback_label.add_theme_color_override(&"font_color", Color(0.95, 0.86, 0.82, 0.96))
	_feedback_label.add_theme_color_override(&"font_outline_color", COL_OUTLINE)
	_feedback_label.add_theme_constant_override(&"outline_size", 3)
	_feedback_label.visible = false
	add_child(_feedback_label)


func _draw() -> void:
	var hw: float = conduit_size.x * 0.5
	var hh: float = conduit_size.y * 0.5
	if _broken:
		# Severed top/bottom jagged pipe stubs
		draw_rect(Rect2(Vector2(-hw, -hh), Vector2(conduit_size.x, 18.0)), COL_PIPE)
		draw_rect(Rect2(Vector2(-hw, hh - 18.0), Vector2(conduit_size.x, 18.0)), COL_PIPE)
		draw_line(Vector2(-hw, -hh + 18.0), Vector2(-6.0, -hh + 28.0), COL_CRACK, 2.0)
		draw_line(Vector2(-6.0, -hh + 28.0), Vector2(hw, -hh + 18.0), COL_CRACK, 2.0)
		draw_line(Vector2(-hw, hh - 18.0), Vector2(4.0, hh - 28.0), COL_CRACK, 2.0)
		draw_line(Vector2(4.0, hh - 28.0), Vector2(hw, hh - 18.0), COL_CRACK, 2.0)
		return

	var shake_x: float = (sin(_reject_timer * 55.0) * 3.0) if _reject_timer > 0.0 else 0.0
	var r := Rect2(Vector2(-hw + shake_x, -hh), conduit_size)
	draw_rect(r.grow(1.0), COL_OUTLINE)
	draw_rect(r, COL_PIPE)
	# Fracture zigzag & horizontal charge-impact chevrons (non-color break tell)
	var pts := PackedVector2Array([
		Vector2(-hw + 4.0 + shake_x, -26.0),
		Vector2(6.0 + shake_x, -12.0),
		Vector2(-10.0 + shake_x, 4.0),
		Vector2(10.0 + shake_x, 22.0),
		Vector2(-4.0 + shake_x, 38.0),
	])
	draw_polyline(pts, COL_CRACK, 2.5)
	draw_line(Vector2(-hw - 10.0, 0.0), Vector2(-hw - 2.0, -6.0), COL_CRACK, 2.0)
	draw_line(Vector2(-hw - 10.0, 0.0), Vector2(-hw - 2.0, 6.0), COL_CRACK, 2.0)
	if _reject_timer > 0.0:
		draw_line(Vector2(-10.0, -10.0), Vector2(10.0, 10.0), COL_FAIL, 3.0)
		draw_line(Vector2(-10.0, 10.0), Vector2(10.0, -10.0), COL_FAIL, 3.0)
