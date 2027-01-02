class_name SavageSectorRoom
extends BunkerRoom
## Sector room controller for Savage Run (extends BunkerRoom non-destructively).
## Enforces 2-hit HP, hides campaign PlayerHUD in favor of SavageRunHUD,
## applies per-instance enemy/boss Savage tuning strictly inside scenes/savage_run/,
## and routes Hit-2 death through SavageRunManager's 0.45s instant sector respawn.
##
## Strictly typed GDScript 2.0, zero coroutines.

@export var sector_index: int = 1
@export var sector_tag: String = "SECTOR 01 // SUNKEN BUNKER"
@export var kill_floor_y: float = 0.0

var _savage_mgr: SavageRunManager = null
var _savage_death_sent: bool = false


func _ready() -> void:
	super._ready()
	if _player_hud != null:
		_player_hud.visible = false
	if _title_label != null:
		_title_label.anchor_top = 0.115
		_title_label.anchor_bottom = 0.185
	if _toast_label != null:
		_toast_label.anchor_top = 0.165
		_toast_label.anchor_bottom = 0.245
	if _phantom_director != null:
		_phantom_director.set_process(false)
		_phantom_director.set_physics_process(false)

	_apply_savage_instance_tuning()
	_savage_mgr = SavageRunManager.ensure_for_sector(get_tree(), sector_index, player, self)

	# Crisp sector-entry glitch punch for Sector 5 Bird Boss reveal
	if sector_index == 5:
		trigger_hyperglitch(0.75, true)
		add_camera_trauma(0.32)
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null and ad.has_method(&"play_psycho"):
			ad.call(&"play_psycho", &"shoebill_sonic_scream", -10.0)


func _physics_process(_delta: float) -> void:
	if kill_floor_y > 0.0 and player != null and is_instance_valid(player):
		if player.current_state != PlayerFSM.State.DEATH and player.global_position.y > kill_floor_y:
			player.take_heart_damage(1, Vector2.INF, 0.0, false)
			if player.current_state != PlayerFSM.State.DEATH and player.get_hearts() > 0:
				var safe_p: Vector2 = player.get_last_safe_position()
				if safe_p.is_finite():
					player.global_position = safe_p
					player.velocity = Vector2.ZERO
					player.reset_physics_interpolation()


func _on_player_died() -> void:
	if _savage_death_sent or _death_in_progress:
		return
	_savage_death_sent = true
	_death_in_progress = true
	var ui: Node = get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method(&"clear_stack"):
		ui.call(&"clear_stack", false)
	trigger_hyperglitch(0.75 if GameState.reduce_flashing else 1.0, true)
	add_camera_trauma(0.55 if GameState.reduce_flashing else 0.85)
	if _savage_mgr != null and is_instance_valid(_savage_mgr):
		_savage_mgr.notify_player_died()
	else:
		_savage_mgr = SavageRunManager.ensure_for_sector(get_tree(), sector_index, player, self)
		if _savage_mgr != null:
			_savage_mgr.notify_player_died()


func _apply_savage_instance_tuning() -> void:
	for child: Node in get_children():
		if child is RatKingBoss:
			var rk: RatKingBoss = child as RatKingBoss
			rk.max_health = 125.0
			rk.health = 125.0
			rk.stalk_speed = 195.0
			rk.roll_telegraph_time = 0.34
			rk.roll_speed = 560.0
			rk.roll_duration = 0.62
			rk.whip_duration = 0.38
			rk.eruption_duration = 0.72
			rk.recover_time = 0.45
			rk.aggro_range = 1050.0
		elif child is HollowShoebillBoss:
			var sb: HollowShoebillBoss = child as HollowShoebillBoss
			sb.max_health_p1 = 140.0
			sb.max_health = 140.0
			sb.health = 140.0
			sb.max_health_p2 = 150.0
			sb.hover_speed = 265.0
			sb.ground_speed = 180.0
			sb.aggro_range = 1400.0
		elif child is BunkerBrute:
			var bb: BunkerBrute = child as BunkerBrute
			bb.max_health = 85.0
			bb.health = 85.0
			bb.telegraph_duration = 0.42
			bb.charge_speed = 460.0
			bb.recover_duration = 0.55
		elif child is GuardEnemy:
			var ge: GuardEnemy = child as GuardEnemy
			ge.max_health = 75.0
			ge.health = 75.0
			ge.move_speed = 190.0
			ge.recover_duration = 0.55
		elif child is BriarStalker:
			var bs: BriarStalker = child as BriarStalker
			bs.max_health = 45.0
			bs.health = 45.0
			bs.rush_speed = 350.0
			bs.recover_duration = 0.70
		elif child is ScientistEnemy:
			var se: ScientistEnemy = child as ScientistEnemy
			se.max_health = 70.0
			se.health = 70.0
