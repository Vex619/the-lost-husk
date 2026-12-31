class_name MeleeSlash
extends Area2D
## Pure melee polearm slash arc (forward, up, or airborne down-pogo).
##
## Driven strictly by delta timers with zero coroutines.

const SLASH_VFX_PATH: String = "res://assets/art/ch01/vfx/melee_slash_sheet.png"
const FALLBACK_SLASH_PATH: String = "res://assets/player/slash_arc.png"
const COMBAT_VFX_SCRIPT: Script = preload("res://scripts/systems/combat_vfx.gd")
const VFX_FRAME_COUNT: int = 4
const FALLBACK_FRAME_COUNT: int = 3

static var _swing_parity: int = 0

@export var lifetime: float = 0.22
@export var damage: float = 35.0
@export var knockback_speed: float = 420.0

var slash_dir: Vector2 = Vector2.RIGHT
var source_player: PlayerFSM = null

var _elapsed: float = 0.0
var _hit_ids: Array[int] = []
var _pogo_triggered: bool = false
var _hitstop_fired_this_swing: bool = false
var _frame_count: int = VFX_FRAME_COUNT
var _sprite: Sprite2D = null


func _ready() -> void:
	monitoring = true
	monitorable = true
	collision_mask = 1 | 4

	var tex: Texture2D = null
	if ResourceLoader.exists(SLASH_VFX_PATH):
		tex = load(SLASH_VFX_PATH) as Texture2D
		_frame_count = VFX_FRAME_COUNT
	if tex == null and ResourceLoader.exists(FALLBACK_SLASH_PATH):
		tex = load(FALLBACK_SLASH_PATH) as Texture2D
		_frame_count = FALLBACK_FRAME_COUNT

	_sprite = Sprite2D.new()
	_sprite.name = &"SlashVisual"
	_sprite.texture = tex
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.hframes = maxi(_frame_count, 1)
	_sprite.frame = 0
	_sprite.flip_v = (_swing_parity % 2) == 1
	_swing_parity += 1
	_sprite.scale = Vector2(1.0, 1.0) if _frame_count == VFX_FRAME_COUNT else Vector2(1.15, 1.15)
	add_child(_sprite)

	var collider := CollisionShape2D.new()
	collider.name = &"HitShape"
	var rect := RectangleShape2D.new()
	rect.size = Vector2(88.0, 74.0)
	collider.shape = rect
	add_child(collider)

	rotation = slash_dir.angle()
	body_entered.connect(_on_body_entered)
	area_entered.connect(_on_area_entered)
	var ltm: LightTrailManager = LightTrailManager.get_for_node(self)
	if ltm != null:
		var dir: Vector2 = slash_dir.normalized() if slash_dir.length_squared() > 0.0001 else Vector2.RIGHT
		var perp := Vector2(-dir.y, dir.x)
		var seg_a: Vector2 = global_position - perp * 42.0 - dir * 18.0
		var seg_b: Vector2 = global_position + perp * 42.0 + dir * 28.0
		ltm.register_trail(seg_a, seg_b, 92.0, 0.42, 0.95, &"melee")
		ltm.emit_sound_event(global_position, 0.72, &"melee_swing")


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if _sprite != null:
		var ratio: float = clampf(_elapsed / maxf(lifetime, 0.01), 0.0, 0.999)
		_sprite.frame = mini(int(ratio * float(_frame_count)), _frame_count - 1)

	for body in get_overlapping_bodies():
		if body is Node2D:
			_handle_body_hit(body as Node2D)
	for area in get_overlapping_areas():
		_handle_area_hit(area)

	if _elapsed >= lifetime:
		queue_free()


func _on_body_entered(body: Node2D) -> void:
	_handle_body_hit(body)


func _on_area_entered(area: Area2D) -> void:
	_handle_area_hit(area)


func _handle_body_hit(body: Node2D) -> void:
	if body == source_player or body == null:
		return
	var oid: int = body.get_instance_id()
	if _hit_ids.has(oid):
		return
	if not body.has_method(&"take_damage"):
		return

	_hit_ids.append(oid)
	body.call(&"take_damage", damage)

	if body.has_method(&"apply_knockback"):
		body.call(&"apply_knockback", slash_dir * knockback_speed)
	elif body is CharacterBody2D:
		var enemy_body: CharacterBody2D = body as CharacterBody2D
		enemy_body.velocity.x += slash_dir.x * knockback_speed
		enemy_body.velocity.y = minf(enemy_body.velocity.y, -120.0)

	var room_node: Node = source_player.get_parent() if source_player != null and source_player.get_parent() != null else get_parent()
	if room_node != null:
		COMBAT_VFX_SCRIPT.spawn_hit_sparks(room_node, body.global_position + Vector2(0.0, -28.0), &"ichor", slash_dir, 1.0)
	if source_player != null:
		source_player.apply_melee_recoil(slash_dir)

	var hs: float = 0.042 if not _hitstop_fired_this_swing else 0.0
	_hitstop_fired_this_swing = true
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"emit_combat_impact"):
		gs.call(&"emit_combat_impact", body.global_position + Vector2(0.0, -24.0), 0.018, 0.010, 0.10, 5.0, hs)
	var ac: Node = get_node_or_null("/root/AudioController")
	if ac != null:
		ac.call(&"play_melee_hit")
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", &"flesh_impact", -8.0, 0.06)
	var ltm: LightTrailManager = LightTrailManager.get_for_node(self)
	if ltm != null:
		ltm.register_point_trail(body.global_position + Vector2(0.0, -24.0), 74.0, 0.30, 0.88, &"melee_hit")
		ltm.emit_sound_event(body.global_position, 0.95, &"melee_impact")

	_try_pogo()


func _handle_area_hit(area: Area2D) -> void:
	if area == null or area == self:
		return
	var oid: int = area.get_instance_id()
	if _hit_ids.has(oid):
		return
	if area.has_method(&"activate"):
		_hit_ids.append(oid)
		area.call(&"activate")
		var ac: Node = get_node_or_null("/root/AudioController")
		if ac != null:
			ac.call(&"play_melee_hit")
		_try_pogo()


func _try_pogo() -> void:
	if _pogo_triggered or source_player == null:
		return
	if slash_dir.y > 0.5 and not source_player.is_on_floor():
		_pogo_triggered = true
		source_player.apply_pogo_bounce()
