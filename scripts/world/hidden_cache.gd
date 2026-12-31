class_name HiddenCache
extends Area2D
## Persisted secret reliquary cache granting Light, sling pebbles, and Hearts.
## Strict GDScript 2.0 static typing, zero coroutines.

const TEX_CACHE_PATH: String = "res://assets/art/ch01/metroidvania/hidden_cache_sheet.png"
const HFRAMES: int = 4
const ANIM_FPS: float = 4.0
const COL_LIGHT: Color = Color("#38F5FF")
const COL_STEEL: Color = Color("#46454B")
const COL_RIM: Color = Color("#7D857B")
const COL_DARK: Color = Color("#121316")

signal cache_collected

@export var cache_id: String = ""
@export var cache_flag: StringName = &""
@export var sanity_reward: float = 35.0
@export var pebble_reward: int = 4
@export var heart_reward: int = 1
@export var whisper_text: String = "A sealed ration of cold light and sling-stones."
@export var required_flag: StringName = &""
@export var form_hint: StringName = &""
@export var require_x_dim_active: bool = false
@export var require_normal_form: bool = false

var _sprite: Sprite2D = null
var _light: PointLight2D = null
var _has_tex: bool = false
var _collected: bool = false
var _anim_time: float = 0.0
var _xdim_connected: bool = false


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	collision_layer = 0
	collision_mask = 1
	add_to_group(&"hidden_cache")
	add_to_group(&"mv_hidden_cache")
	_ensure_collider()
	_build_visual()
	body_entered.connect(_on_body_entered)

	var gs: Node = get_node_or_null("/root/GameState")
	if _is_persisted_collected(gs):
		_apply_collected_visual()
		visible = true
		monitoring = false
		queue_redraw()
		return

	if not required_flag.is_empty() and gs != null and gs.has_signal(&"flag_changed"):
		var cb: Callable = Callable(self, &"_on_flag_changed")
		if not gs.is_connected(&"flag_changed", cb):
			gs.connect(&"flag_changed", cb)
	if require_x_dim_active and gs != null and gs.has_signal(&"x_dim_state_changed"):
		var xcb: Callable = Callable(self, &"_on_x_dim_state_changed")
		if not gs.is_connected(&"x_dim_state_changed", xcb):
			gs.connect(&"x_dim_state_changed", xcb)
			_xdim_connected = true
	_sync_availability()


func _exit_tree() -> void:
	if _xdim_connected:
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_signal(&"x_dim_state_changed"):
			var xcb: Callable = Callable(self, &"_on_x_dim_state_changed")
			if gs.is_connected(&"x_dim_state_changed", xcb):
				gs.disconnect(&"x_dim_state_changed", xcb)
		_xdim_connected = false


func is_accessible_now() -> bool:
	if _collected:
		return false
	var gs: Node = get_node_or_null("/root/GameState")
	if not required_flag.is_empty() and (gs == null or not gs.has_method(&"has_flag") or not bool(gs.call(&"has_flag", required_flag))):
		return false
	if require_x_dim_active and (gs == null or not bool(gs.get(&"x_dim_active"))):
		return false
	return true


func _sync_availability() -> void:
	if _collected:
		return
	var ok: bool = is_accessible_now()
	visible = ok
	monitoring = ok
	queue_redraw()


func _process(delta: float) -> void:
	if _collected or not visible:
		return
	_anim_time += delta
	if _sprite != null and _has_tex:
		_sprite.frame = int(floorf(_anim_time * ANIM_FPS)) % 3
	if _light != null:
		_light.energy = 0.56 + 0.18 * sin(_anim_time * 3.2)


func is_collected() -> bool:
	return _collected


func collect_now(player: Node) -> bool:
	if _collected or player == null:
		return false
	var gs: Node = get_node_or_null("/root/GameState")
	if require_x_dim_active and (gs == null or not bool(gs.get(&"x_dim_active"))):
		return false
	if require_normal_form and player.has_method(&"is_transformed") and bool(player.call(&"is_transformed")):
		var p_norm: Node = get_parent()
		if p_norm != null and p_norm.has_method(&"show_sorrow_whisper"):
			p_norm.call(&"show_sorrow_whisper", "Resume human form to unlatch the niche.")
		return false
	_collected = true

	if gs != null:
		if not cache_id.is_empty() and gs.has_method(&"mark_pickup_taken"):
			gs.call(&"mark_pickup_taken", cache_id)
		if not cache_flag.is_empty() and gs.has_method(&"set_flag"):
			gs.call(&"set_flag", cache_flag, true)
		if pebble_reward > 0:
			if gs.has_method(&"add_pebbles"):
				gs.call(&"add_pebbles", pebble_reward)
			gs.set(&"pebble_box_collected", true)

	if not require_x_dim_active and sanity_reward > 0.0 and player.has_method(&"restore_sanity"):
		player.call(&"restore_sanity", sanity_reward)
	if heart_reward > 0 and player.has_method(&"restore_hearts"):
		player.call(&"restore_hearts", heart_reward)

	var parent_node: Node = get_parent()
	if parent_node != null and parent_node.has_method(&"show_sorrow_whisper"):
		parent_node.call(&"show_sorrow_whisper", whisper_text)

	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		if ad.has_method(&"play_sfx_at"):
			ad.call(&"play_sfx_at", &"mv_cache_unlock", global_position, -4.5, 0.04)
		elif ad.has_method(&"play_sfx"):
			ad.call(&"play_sfx", &"pickup_vial_clink", -5.0, 0.04)

	_apply_collected_visual()
	set_deferred(&"monitoring", false)
	queue_redraw()
	cache_collected.emit()
	return true


func _is_persisted_collected(gs: Node) -> bool:
	if gs == null:
		return false
	if not cache_id.is_empty() and gs.has_method(&"is_pickup_taken") and bool(gs.call(&"is_pickup_taken", cache_id)):
		return true
	if not cache_flag.is_empty() and gs.has_method(&"has_flag") and bool(gs.call(&"has_flag", cache_flag)):
		return true
	return false


func _apply_collected_visual() -> void:
	_collected = true
	if _sprite != null and _has_tex:
		_sprite.frame = 3
	if _light != null:
		_light.energy = 0.0
		_light.enabled = false
		_light.visible = false


func _ensure_collider() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D:
			return
	var cs: CollisionShape2D = CollisionShape2D.new()
	cs.name = &"CollisionShape2D"
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(56.0, 56.0)
	cs.shape = rect
	add_child(cs)


func _build_visual() -> void:
	_sprite = Sprite2D.new()
	_sprite.name = &"CacheSprite"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if ResourceLoader.exists(TEX_CACHE_PATH):
		var tex: Texture2D = load(TEX_CACHE_PATH) as Texture2D
		if tex != null:
			_sprite.texture = tex
			_sprite.hframes = HFRAMES
			_sprite.frame = 0
			_has_tex = true
	_sprite.visible = _has_tex
	add_child(_sprite)

	var grad: Gradient = Gradient.new()
	grad.colors = PackedColorArray([Color(1.0, 1.0, 1.0, 0.72), Color(1.0, 1.0, 1.0, 0.0)])
	var ltex: GradientTexture2D = GradientTexture2D.new()
	ltex.gradient = grad
	ltex.width = 96
	ltex.height = 96
	ltex.fill = GradientTexture2D.FILL_RADIAL
	ltex.fill_from = Vector2(0.5, 0.5)
	ltex.fill_to = Vector2(0.5, 0.0)

	_light = PointLight2D.new()
	_light.name = &"CacheLight"
	_light.color = COL_LIGHT
	_light.energy = 0.62
	_light.texture = ltex
	_light.texture_scale = 2.0
	add_child(_light)


func _draw() -> void:
	if _has_tex:
		return
	# Crisp pixel casket fallback
	draw_rect(Rect2(Vector2(-18.0, -10.0), Vector2(36.0, 22.0)), COL_STEEL)
	draw_rect(Rect2(Vector2(-14.0, -6.0), Vector2(28.0, 14.0)), COL_DARK)
	if not _collected:
		draw_rect(Rect2(Vector2(-18.0, -14.0), Vector2(36.0, 6.0)), COL_RIM)
		draw_rect(Rect2(Vector2(-4.0, -10.0), Vector2(8.0, 6.0)), COL_LIGHT)
	else:
		draw_rect(Rect2(Vector2(-18.0, -20.0), Vector2(36.0, 5.0)), COL_RIM)


func _on_flag_changed(flag: StringName, _value: bool) -> void:
	if flag == required_flag and not _collected:
		_sync_availability()


func _on_x_dim_state_changed(_active: bool) -> void:
	if require_x_dim_active and not _collected:
		_sync_availability()


func _on_body_entered(body: Node2D) -> void:
	if body is PlayerFSM and not _collected:
		collect_now(body)
