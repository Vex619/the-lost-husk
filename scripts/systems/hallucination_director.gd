class_name HallucinationDirector
extends Node
## Sanity-driven psychological dread director (strictly active when sanity < 40.0).
## Cycles 3 photosensitivity-safe events on a 14s-22s delta cooldown (zero coroutines):
##   1) 1-Bit Periphery Flash (alpha strictly capped <= 0.24, 0.14s hold + 0.35s fade)
##   2) Phantom Mirage (translucent 7-FPS non-damaging HuskCrawler, 0 sanity)
##   3) Low-Sanity Whisper Drift (bottom-edge monospace whisper, z_index >= 6, 2.4s fade)

enum EventType {
	NONE,
	PERIPHERY_FLASH,
	PHANTOM_MIRAGE,
	WHISPER_DRIFT,
}

const STING_TEX: Texture2D = preload("res://assets/art/ch01/enemies/hallucination_stings.png")
const CRAWLER_SCENE: PackedScene = preload("res://scenes/enemies/husk_crawler.tscn")

const SANITY_THRESHOLD: float = 40.0
const MAX_FLASH_ALPHA: float = 0.24
const FLASH_HOLD_SEC: float = 0.14
const FLASH_FADE_SEC: float = 0.35
const WHISPER_DURATION_SEC: float = 2.4

const WHISPERS: Array[String] = [
	"your shadow stepped late.",
	"check behind the pillar.",
	"something is wearing your lungs.",
]

@export var min_cooldown: float = 14.0
@export var max_cooldown: float = 22.0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _cooldown_timer: float = 14.0
var _next_event_idx: int = 0
var _whisper_idx: int = 0
var _sting_frame_idx: int = 0
var _event_count: int = 0
var _last_event: EventType = EventType.NONE

var _flash_timer: float = 0.0
var _flash_alpha: float = 0.0
var _max_flash_alpha_observed: float = 0.0

var _whisper_timer: float = 0.0
var _active_phantom: Node2D = null

var _layer: CanvasLayer = null
var _sting_sprite: Sprite2D = null
var _whisper_label: Label = null


func _ready() -> void:
	_rng.seed = 9031 + int(absi(get_path().hash()))
	_cooldown_timer = _pick_cooldown()
	_build_overlay()


func _process(delta: float) -> void:
	var sanity_val: float = _get_sanity()

	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta)
		_update_flash_visual()

	if _whisper_timer > 0.0:
		_whisper_timer = maxf(0.0, _whisper_timer - delta)
		_update_whisper_visual()

	if sanity_val >= SANITY_THRESHOLD:
		# Stay completely silent when sanity >= 40.0
		_cooldown_timer = maxf(_cooldown_timer, min_cooldown)
		return

	_cooldown_timer -= delta
	if _cooldown_timer <= 0.0:
		_trigger_next_event()
		_cooldown_timer = _pick_cooldown()


func get_event_count() -> int:
	return _event_count


func get_last_event_type() -> EventType:
	return _last_event


func get_cooldown_remaining() -> float:
	return _cooldown_timer


func get_flash_alpha() -> float:
	return _flash_alpha


func get_max_flash_alpha_observed() -> float:
	return _max_flash_alpha_observed


func get_whisper_text() -> String:
	if _whisper_label == null:
		return ""
	return _whisper_label.text


func get_active_phantom() -> Node2D:
	if _active_phantom != null and is_instance_valid(_active_phantom):
		return _active_phantom
	return null


func _trigger_next_event() -> void:
	var ev: int = _next_event_idx % 3
	_next_event_idx += 1
	_event_count += 1
	match ev:
		0:
			_trigger_periphery_flash()
		1:
			_trigger_phantom_mirage()
		_:
			_trigger_whisper_drift()


func _trigger_periphery_flash() -> void:
	_last_event = EventType.PERIPHERY_FLASH
	_flash_timer = FLASH_HOLD_SEC + FLASH_FADE_SEC
	if _sting_sprite != null:
		_sting_sprite.frame = _sting_frame_idx % 2
		_sting_frame_idx += 1
		var vp: Vector2 = get_viewport().get_visible_rect().size
		if vp.x <= 0.0 or vp.y <= 0.0:
			vp = Vector2(1280.0, 720.0)
		var on_right: bool = (_sting_frame_idx % 2) == 1
		_sting_sprite.position = Vector2(vp.x * (0.86 if on_right else 0.14), vp.y * 0.44)
		_sting_sprite.visible = true
	_update_flash_visual()
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_psycho", &"phantom_sob", -11.0)


func _trigger_phantom_mirage() -> void:
	_last_event = EventType.PHANTOM_MIRAGE
	if _active_phantom != null and is_instance_valid(_active_phantom):
		return
	var room: Node = get_parent()
	if room == null:
		return
	var player: Node2D = room.get_node_or_null("Player") as Node2D
	if player == null:
		return
	var mirage: Node2D = CRAWLER_SCENE.instantiate() as Node2D
	if mirage == null:
		return
	var side: float = 1.0 if (_event_count % 2) == 0 else -1.0
	mirage.name = &"PhantomMirage"
	mirage.position = player.global_position + Vector2(side * 290.0, 0.0)
	mirage.set(&"is_phantom", true)
	mirage.set(&"sanity_reward", 0.0)
	room.add_child(mirage)
	_active_phantom = mirage
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_psycho", &"phantom_step", -10.0)


func _trigger_whisper_drift() -> void:
	_last_event = EventType.WHISPER_DRIFT
	_whisper_timer = WHISPER_DURATION_SEC
	if _whisper_label != null:
		_whisper_label.text = _pick_reactive_whisper()
		_whisper_idx += 1
		_whisper_label.visible = true
	_update_whisper_visual()
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_voice", &"evp_whisper_breath", false, -6.0)


func _pick_reactive_whisper() -> String:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		var tier: int = int(gs.call(&"get_reckoning_tier")) if gs.has_method(&"get_reckoning_tier") else 0
		var witness: bool = bool(gs.call(&"has_flag", &"true_ending_witnessed")) if gs.has_method(&"has_flag") else false
		var pool_keys: Array[String] = []
		if tier >= 2:
			pool_keys = ["WHISPER_RECKON_T2_0", "WHISPER_RECKON_T2_1"]
		elif witness:
			pool_keys = ["WHISPER_WITNESS_0", "WHISPER_WITNESS_1"]
		elif tier >= 1:
			pool_keys = ["WHISPER_RECKON_T1_0", "WHISPER_RECKON_T1_1"]
		if not pool_keys.is_empty():
			var key: String = pool_keys[_whisper_idx % pool_keys.size()]
			var localized: String = DialogueRunner.localize_static(key)
			if not localized.begins_with("<MISSING:"):
				return localized
	return WHISPERS[_whisper_idx % WHISPERS.size()]


func _update_flash_visual() -> void:
	if _flash_timer <= 0.0:
		_flash_alpha = 0.0
		if _sting_sprite != null:
			_sting_sprite.visible = false
			_sting_sprite.modulate.a = 0.0
		return
	var elapsed: float = (FLASH_HOLD_SEC + FLASH_FADE_SEC) - _flash_timer
	if elapsed <= FLASH_HOLD_SEC:
		_flash_alpha = MAX_FLASH_ALPHA
	else:
		var fade_t: float = clampf((elapsed - FLASH_HOLD_SEC) / maxf(FLASH_FADE_SEC, 0.01), 0.0, 1.0)
		_flash_alpha = MAX_FLASH_ALPHA * (1.0 - fade_t)
	_flash_alpha = clampf(_flash_alpha, 0.0, MAX_FLASH_ALPHA)
	_max_flash_alpha_observed = maxf(_max_flash_alpha_observed, _flash_alpha)
	if _sting_sprite != null:
		_sting_sprite.modulate = Color(1.0, 1.0, 1.0, _flash_alpha)


func _update_whisper_visual() -> void:
	if _whisper_label == null:
		return
	if _whisper_timer <= 0.0:
		_whisper_label.visible = false
		_whisper_label.modulate.a = 0.0
		return
	var elapsed: float = WHISPER_DURATION_SEC - _whisper_timer
	var alpha: float = 0.72
	if elapsed < 0.35:
		alpha *= elapsed / 0.35
	elif _whisper_timer < 0.75:
		alpha *= _whisper_timer / 0.75
	_whisper_label.modulate = Color(0.76, 0.84, 0.80, clampf(alpha, 0.0, 0.78))


func _build_overlay() -> void:
	_layer = CanvasLayer.new()
	_layer.name = &"HallucinationLayer"
	_layer.layer = 11
	add_child(_layer)

	_sting_sprite = Sprite2D.new()
	_sting_sprite.name = &"PeripherySting"
	_sting_sprite.texture = STING_TEX
	_sting_sprite.hframes = 2
	_sting_sprite.frame = 0
	_sting_sprite.z_index = 6
	_sting_sprite.visible = false
	_sting_sprite.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_layer.add_child(_sting_sprite)

	_whisper_label = Label.new()
	_whisper_label.name = &"WhisperLabel"
	_whisper_label.z_index = 8
	_whisper_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_whisper_label.anchor_left = 0.1
	_whisper_label.anchor_right = 0.9
	_whisper_label.anchor_top = 0.88
	_whisper_label.anchor_bottom = 0.96
	_whisper_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_whisper_label.add_theme_font_size_override(&"font_size", 16)
	_whisper_label.add_theme_color_override(&"font_color", Color(0.76, 0.84, 0.80, 1.0))
	_whisper_label.add_theme_color_override(&"font_outline_color", Color(0.02, 0.03, 0.03, 0.95))
	_whisper_label.add_theme_constant_override(&"outline_size", 4)
	_whisper_label.visible = false
	_layer.add_child(_whisper_label)


func _pick_cooldown() -> float:
	return _rng.randf_range(min_cooldown, max_cooldown)


func _get_sanity() -> float:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		return float(gs.get(&"sanity"))
	return 100.0
