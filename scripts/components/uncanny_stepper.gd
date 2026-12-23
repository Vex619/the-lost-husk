class_name UncannyStepper
extends Node
## Reusable 7-FPS rotoscoped visual stepper, 65ms hit-feedback, and Bayer dissolve driver.
## Smooth 60-FPS physics stays on the parent CharacterBody2D while visual frames/jitter
## quantize strictly on step_fps intervals (zero coroutines).

signal dissolve_finished

const DISSOLVE_SHADER: Shader = preload("res://shaders/bayer_dissolve.gdshader")
const COMBAT_SHADER_PATH: String = "res://shaders/combat_hit_flash.gdshader"

@export var target_sprite: Sprite2D = null
@export var step_fps: float = 7.0
@export var jitter_px: float = 1.5
@export var dissolve_duration: float = 0.55
@export var hit_flash_duration: float = 0.065

var base_modulate: Color = Color(1.0, 1.0, 1.0, 1.0)

var _base_sprite_pos: Vector2 = Vector2.ZERO
var _has_base_pos: bool = false
var _cycle: PackedInt32Array = PackedInt32Array([0])
var _cycle_idx: int = 0
var _locked_frame: int = -1
var _step_accum: float = 0.0
var _step_count: int = 0

var _hit_timer: float = 0.0
var _hit_flash_val: float = 0.0
var _hit_flash_color: Color = Color(1.0, 0.92, 0.88, 1.0)
var _rim_color: Color = Color(1.0, 1.0, 1.0, 1.0)
var _rim_strength: float = 0.0
var _stagger_active: bool = false
var _combat_shader: Shader = null
var _combat_shader_checked: bool = false
var _combat_mat: ShaderMaterial = null

var _dissolving: bool = false
var _dissolve_elapsed: float = 0.0
var _dissolve_progress: float = 0.0
var _dissolve_mat: ShaderMaterial = null
var _free_parent_on_finish: bool = true


func _ready() -> void:
	_resolve_sprite()


func _process(delta: float) -> void:
	if target_sprite == null:
		_resolve_sprite()
		if target_sprite == null:
			return

	if _dissolving:
		_dissolve_elapsed += delta
		_dissolve_progress = clampf(_dissolve_elapsed / maxf(dissolve_duration, 0.05), 0.0, 1.0)
		if _dissolve_mat != null:
			_dissolve_mat.set_shader_parameter(&"progress", _dissolve_progress)
		if _dissolve_progress >= 1.0:
			_dissolving = false
			dissolve_finished.emit()
			if _free_parent_on_finish and get_parent() != null:
				get_parent().queue_free()
		return

	if _hit_timer > 0.0:
		_hit_timer = maxf(0.0, _hit_timer - delta)
		_hit_flash_val = clampf(_hit_timer / maxf(hit_flash_duration, 0.001), 0.0, 1.0)
		if _hit_timer == 0.0:
			target_sprite.modulate = base_modulate
			target_sprite.position = _base_sprite_pos
			_hit_flash_val = 0.0
			_sync_combat_shader()
		else:
			_sync_combat_shader()
			# Freeze frame stepping during brief 65ms hit-stop flash
			return

	var interval: float = get_step_interval()
	_step_accum += delta
	if _step_accum < interval:
		return

	while _step_accum >= interval:
		_step_accum -= interval
		_step_count += 1
		if _locked_frame >= 0:
			target_sprite.frame = _locked_frame
		elif _cycle.size() > 0:
			_cycle_idx = (_cycle_idx + 1) % _cycle.size()
			target_sprite.frame = _cycle[_cycle_idx]

	if jitter_px > 0.0:
		var jx: float = roundf(sin(float(_step_count) * 12.9898) * jitter_px)
		var jy: float = roundf(cos(float(_step_count) * 78.233) * jitter_px * 0.6)
		target_sprite.position = _base_sprite_pos + Vector2(jx, jy)


func set_cycle(frames: PackedInt32Array) -> void:
	if frames.is_empty():
		return
	var same: bool = _locked_frame < 0 and frames.size() == _cycle.size()
	if same:
		for i in range(frames.size()):
			if frames[i] != _cycle[i]:
				same = false
				break
	if same:
		return
	_locked_frame = -1
	_cycle = frames
	_cycle_idx = 0
	_resolve_sprite()
	if target_sprite != null:
		target_sprite.frame = _cycle[0]


func set_locked_frame(frame_idx: int) -> void:
	_locked_frame = frame_idx
	_resolve_sprite()
	if target_sprite != null:
		target_sprite.frame = frame_idx


func trigger_hit_feedback(trauma_amount: float = 6.0, hit_tint: Color = Color(1.45, 0.55, 0.55, 1.0)) -> void:
	_resolve_sprite()
	_hit_timer = hit_flash_duration
	_hit_flash_val = 1.0
	_hit_flash_color = Color(
		clampf(hit_tint.r, 0.0, 1.0),
		clampf(lerpf(hit_tint.g, 1.0, 0.55), 0.0, 1.0),
		clampf(lerpf(hit_tint.b, 1.0, 0.55), 0.0, 1.0),
		1.0
	)
	if target_sprite != null:
		target_sprite.modulate = hit_tint
		target_sprite.position = _base_sprite_pos + Vector2(2.0, -1.0)
	_sync_combat_shader()
	if trauma_amount > 0.0:
		_punch_room_trauma(trauma_amount)


func set_telegraph_rim(col: Color, strength: float) -> void:
	_rim_color = col
	_rim_strength = maxf(0.0, strength)
	if not _dissolving:
		_sync_combat_shader()


func set_stagger_visual(active: bool) -> void:
	_stagger_active = active
	if not _dissolving:
		_sync_combat_shader()


func clear_combat_shader() -> void:
	var had_hit: bool = _hit_timer > 0.0
	_hit_timer = 0.0
	_hit_flash_val = 0.0
	_rim_strength = 0.0
	_stagger_active = false
	_resolve_sprite()
	if _dissolving or _dissolve_mat != null:
		return
	if target_sprite != null:
		if _combat_mat != null and target_sprite.material == _combat_mat:
			target_sprite.material = null
		if had_hit:
			target_sprite.modulate = base_modulate
			target_sprite.position = _base_sprite_pos


func start_dissolve(free_parent_on_finish: bool = true) -> void:
	if _dissolving:
		return
	_resolve_sprite()
	_hit_timer = 0.0
	_hit_flash_val = 0.0
	_rim_strength = 0.0
	_stagger_active = false
	_dissolving = true
	_dissolve_elapsed = 0.0
	_dissolve_progress = 0.0
	_free_parent_on_finish = free_parent_on_finish
	if target_sprite != null:
		target_sprite.modulate = base_modulate
		target_sprite.position = _base_sprite_pos
		_dissolve_mat = ShaderMaterial.new()
		_dissolve_mat.shader = DISSOLVE_SHADER
		_dissolve_mat.set_shader_parameter(&"progress", 0.0)
		_dissolve_mat.set_shader_parameter(&"edge_width", 0.14)
		_dissolve_mat.set_shader_parameter(&"burn_color", Color(0.106, 0.478, 0.294, 1.0))
		_dissolve_mat.set_shader_parameter(&"hot_color", Color(0.227, 1.0, 0.612, 1.0))
		target_sprite.material = _dissolve_mat


func is_dissolving() -> bool:
	return _dissolving


func get_dissolve_progress() -> float:
	return _dissolve_progress


func get_step_count() -> int:
	return _step_count


func get_step_interval() -> float:
	return 1.0 / maxf(step_fps, 1.0)


func _resolve_sprite() -> void:
	if target_sprite == null and get_parent() != null:
		target_sprite = get_parent().get_node_or_null("Sprite2D") as Sprite2D
	if target_sprite != null and not _has_base_pos:
		_base_sprite_pos = target_sprite.position
		base_modulate = target_sprite.modulate
		_has_base_pos = true


func _ensure_combat_mat() -> ShaderMaterial:
	if not _combat_shader_checked:
		_combat_shader_checked = true
		if ResourceLoader.exists(COMBAT_SHADER_PATH):
			_combat_shader = load(COMBAT_SHADER_PATH) as Shader
	if _combat_shader == null:
		return null
	if _combat_mat == null:
		_combat_mat = ShaderMaterial.new()
		_combat_mat.shader = _combat_shader
	return _combat_mat


func _sync_combat_shader() -> void:
	if _dissolving or _dissolve_mat != null:
		return
	_resolve_sprite()
	if target_sprite == null:
		return
	var active: bool = _hit_timer > 0.0 or _hit_flash_val > 0.005 or _rim_strength > 0.005 or _stagger_active
	if not active:
		if _combat_mat != null and target_sprite.material == _combat_mat:
			target_sprite.material = null
		return
	var mat: ShaderMaterial = _ensure_combat_mat()
	if mat == null:
		return
	mat.set_shader_parameter(&"hit_flash", _hit_flash_val)
	mat.set_shader_parameter(&"flash_color", _hit_flash_color)
	mat.set_shader_parameter(&"rim_color", _rim_color)
	mat.set_shader_parameter(&"rim_strength", _rim_strength)
	mat.set_shader_parameter(&"stagger_desat", 0.72 if _stagger_active else 0.0)
	if target_sprite.material != mat:
		target_sprite.material = mat


func _punch_room_trauma(amount: float) -> void:
	var cur: Node = get_parent()
	while cur != null:
		if cur.has_method(&"add_camera_trauma"):
			cur.call(&"add_camera_trauma", amount)
			return
		cur = cur.get_parent()
