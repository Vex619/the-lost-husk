class_name ShardProjectile
extends Area2D
## Toxic-green shard projectile fired during the player's ATTACK state.
## Applies +35% damage and enhanced #3AFF9C toxic streak when GameState.unlocked_poison_shard is true.
## Uses explicit delta lifetime tracking and zero coroutines.

const POISON_SHARD_MULTIPLIER: float = 1.35

@export var speed: float = 720.0
@export var lifetime: float = 1.2
@export var direction: float = 1.0
@export var damage: float = 10.0

var source_body: Node2D = null
var is_poison_upgraded: bool = false
var _elapsed: float = 0.0
var _prev_trail_pos: Vector2 = Vector2.ZERO
var _trail_emit_cd: float = 0.0


func _ready() -> void:
	collision_mask = 1 | 4
	is_poison_upgraded = _has_poison_shard_upgrade()

	if get_node_or_null("Visual") == null:
		var visual := Polygon2D.new()
		visual.name = &"Visual"
		visual.color = Color(0.227, 1.0, 0.612, 1.0)
		visual.polygon = PackedVector2Array([
			Vector2(-16.0, -4.0),
			Vector2(4.0, -6.0),
			Vector2(18.0, 0.0),
			Vector2(4.0, 6.0),
			Vector2(-16.0, 4.0),
			Vector2(-10.0, 0.0),
		])
		visual.scale.x = 1.0 if direction >= 0.0 else -1.0
		add_child(visual)

		var core := Polygon2D.new()
		core.name = &"Core"
		core.color = Color(0.85, 1.0, 0.93, 1.0)
		core.polygon = PackedVector2Array([
			Vector2(-8.0, -2.0),
			Vector2(3.0, -3.0),
			Vector2(13.0, 0.0),
			Vector2(3.0, 3.0),
			Vector2(-8.0, 2.0),
		])
		visual.add_child(core)

		if is_poison_upgraded:
			var streak := Polygon2D.new()
			streak.name = &"PoisonStreak"
			streak.color = Color(0.227, 1.0, 0.612, 0.72)
			streak.polygon = PackedVector2Array([
				Vector2(-46.0, -2.5),
				Vector2(-12.0, -5.5),
				Vector2(-12.0, 5.5),
				Vector2(-46.0, 2.5),
			])
			visual.add_child(streak)

	if get_node_or_null("CollisionShape2D") == null:
		var collider := CollisionShape2D.new()
		collider.name = &"CollisionShape2D"
		var rect := RectangleShape2D.new()
		rect.size = Vector2(30.0, 10.0)
		collider.shape = rect
		add_child(collider)

	body_entered.connect(_on_body_entered)
	_prev_trail_pos = global_position
	var ltm: LightTrailManager = LightTrailManager.get_for_node(self)
	if ltm != null:
		var rad: float = 76.0 if is_poison_upgraded else 64.0
		ltm.register_trail(global_position, global_position + Vector2(direction * 30.0, 0.0), rad, 0.48, 0.92, &"shard")
		ltm.emit_sound_event(global_position, 0.80, &"shard_fire")
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"shard_poison_fire" if is_poison_upgraded else &"shard_fire", -6.0, 0.05)


func _physics_process(delta: float) -> void:
	position.x += direction * speed * delta
	_trail_emit_cd -= delta
	if _trail_emit_cd <= 0.0:
		_trail_emit_cd = 0.045
		var ltm: LightTrailManager = LightTrailManager.get_for_node(self)
		if ltm != null:
			var rad: float = 68.0 if is_poison_upgraded else 56.0
			ltm.register_trail(_prev_trail_pos, global_position, rad, 0.46, 0.86, &"shard")
		_prev_trail_pos = global_position
	_elapsed += delta
	if _elapsed >= lifetime:
		queue_free()


func get_effective_damage() -> float:
	if _has_poison_shard_upgrade():
		return damage * POISON_SHARD_MULTIPLIER
	return damage


func _has_poison_shard_upgrade() -> bool:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		return bool(gs.get(&"unlocked_poison_shard"))
	return false


func _on_body_entered(body: Node2D) -> void:
	if body == source_body:
		return
	if body.has_method(&"take_damage"):
		body.call(&"take_damage", get_effective_damage())
		GameState.emit_combat_impact(global_position, 0.014, 0.008, 0.08, 4.0, 0.0)
		AudioController.play_shard_hit()
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null:
			ad.call(&"play_sfx", &"flesh_impact", -6.0, 0.06)
	var ltm: LightTrailManager = LightTrailManager.get_for_node(self)
	if ltm != null:
		ltm.register_trail(_prev_trail_pos, global_position, 76.0, 0.40, 0.94, &"shard_impact")
		ltm.emit_sound_event(global_position, 0.90, &"shard_impact")
	queue_free()
