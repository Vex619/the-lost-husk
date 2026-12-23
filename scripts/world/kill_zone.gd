class_name KillZone
extends Area2D
## Debounced hazard pit: removes 1 Heart and returns PlayerFSM to last_safe_position.
## Strict GDScript 2.0 static typing, zero coroutines.

@export var heart_damage: int = 1
@export var trigger_cooldown: float = 0.65

var _cooldown_timer: float = 0.0


func _ready() -> void:
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	if _cooldown_timer > 0.0:
		_cooldown_timer = maxf(0.0, _cooldown_timer - delta)
	if _cooldown_timer <= 0.0:
		for body in get_overlapping_bodies():
			if body is PlayerFSM:
				_trigger_on_player(body as PlayerFSM)
				return


func _on_body_entered(body: Node2D) -> void:
	if body is PlayerFSM:
		_trigger_on_player(body as PlayerFSM)


func _trigger_on_player(player: PlayerFSM) -> void:
	if _cooldown_timer > 0.0 or player == null or player.current_state == PlayerFSM.State.DEATH:
		return
	_cooldown_timer = trigger_cooldown
	player.take_heart_damage(heart_damage, Vector2.INF, 0.0, false)
	if player.current_state != PlayerFSM.State.DEATH and player.get_hearts() > 0:
		var safe_pos: Vector2 = player.get_last_safe_position()
		if safe_pos.is_finite():
			player.global_position = safe_pos
		player.velocity = Vector2.ZERO
		player.reset_physics_interpolation()
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method(&"emit_hyperglitch"):
			gs.call(&"emit_hyperglitch", 0.45)
