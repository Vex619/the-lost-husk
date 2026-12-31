class_name GrandMoments
extends RefCounted
## Central catalog of choreographed in-engine grand vistas and boss reveals.
## Uses verified room dimensions and landmark coordinates (strict GDScript 2.0).


static func build_room_entry_moment(room: Node) -> Dictionary:
	if room == null:
		return {}
	var rid: StringName = StringName(room.get(&"room_id"))
	var gs: Node = room.get_node_or_null("/root/GameState")
	match rid:
		&"R1":
			if gs != null and not bool(gs.get(&"force_replay_cinematics")) and StringName(gs.get(&"next_spawn")) != &"start":
				return {}
			return {
				"id": &"r1_awakening",
				"duration": 3.6,
				"return_duration": 0.65,
				"audio_cue": &"moment_awakening",
				"kicker": "SECTOR FOUR // FACILITY 01",
				"title": "THE SUNKEN HUSK",
				"title_start": 0.85,
				"title_end": 2.85,
				"keyframes": [
					{"t": 0.0, "pos": Vector2(710.0, 440.0), "zoom": 1.06},
					{"t": 2.9, "pos": Vector2(720.0, 610.0), "zoom": 0.85, "ease": &"ease_in_out"},
				],
				"beats": [
					{
						"t": 1.35,
						"kind": &"lightning",
						"flash_pos": Vector2(720.0, 650.0),
						"intensity": 0.90,
						"radius": 460.0,
						"color": Color("#38F5FF"),
						"decay": 3.2,
					},
				],
			}
		&"P5":
			return {
				"id": &"p5_shaft_vista",
				"duration": 4.2,
				"return_duration": 0.70,
				"audio_cue": &"moment_vista_hollow",
				"kicker": "CORE SHAFT P5",
				"title": "THE CENTRAL DESCENT",
				"title_start": 0.95,
				"title_end": 3.30,
				"keyframes": [
					{"t": 0.0, "pos": Vector2(500.0, 940.0), "zoom": 0.85},
					{"t": 1.25, "pos": Vector2(800.0, 740.0), "zoom": 0.72, "ease": &"smoothstep"},
					{"t": 2.60, "pos": Vector2(800.0, 460.0), "zoom": 0.72, "ease": &"ease_in_out"},
					{"t": 3.50, "pos": Vector2(800.0, 940.0), "zoom": 0.80, "ease": &"smoothstep"},
				],
				"beats": [
					{"t": 1.20, "kind": &"sfx", "sfx": &"cistern_bell", "db": -12.0, "pitch_var": 0.02},
				],
			}
		&"P16":
			return {
				"id": &"p16_lake_vista",
				"duration": 3.6,
				"return_duration": 0.65,
				"audio_cue": &"moment_vista_hollow",
				"kicker": "WING I",
				"title": "THE BLACK LAKE",
				"title_start": 0.75,
				"title_end": 2.80,
				"keyframes": [
					{"t": 0.0, "pos": Vector2(1560.0, 460.0), "zoom": 0.78},
					{"t": 2.9, "pos": Vector2(1100.0, 440.0), "zoom": 0.74, "ease": &"ease_in_out"},
				],
				"beats": [
					{
						"t": 1.10,
						"kind": &"lightning",
						"flash_pos": Vector2(1160.0, 520.0),
						"intensity": 0.82,
						"radius": 580.0,
						"color": Color("#4DE0D6"),
						"decay": 3.0,
					},
				],
			}
		&"P25":
			return {
				"id": &"p25_bloodmoon_vista",
				"duration": 3.8,
				"return_duration": 0.65,
				"audio_cue": &"moment_vista_hollow",
				"kicker": "WING IV",
				"title": "THE BLOOD-MOON VAULT",
				"title_start": 0.85,
				"title_end": 2.95,
				"keyframes": [
					{"t": 0.0, "pos": Vector2(580.0, 460.0), "zoom": 0.84},
					{"t": 3.1, "pos": Vector2(1180.0, 380.0), "zoom": 0.74, "ease": &"ease_in_out"},
				],
				"beats": [
					{
						"t": 1.35,
						"kind": &"lightning",
						"flash_pos": Vector2(1140.0, 260.0),
						"intensity": 0.95,
						"radius": 640.0,
						"color": Color("#C9464E"),
						"decay": 2.8,
					},
					{"t": 1.35, "kind": &"shake", "amount": 0.28},
				],
			}
		&"R12":
			if gs != null and bool(gs.get(&"r12_boss_dead")):
				return {}
			if room.get_node_or_null("HollowShoebillBoss") == null:
				return {}
			return {
				"id": &"r12_shoebill_intro",
				"duration": 4.5,
				"return_duration": 0.70,
				"audio_cue": &"moment_boss_shoebill",
				"kicker": "CONTAINMENT ORDER 44",
				"title": "THE HOLLOW SHOEBILL",
				"title_start": 1.75,
				"title_end": 3.85,
				"keyframes": [
					{"t": 0.0, "pos": Vector2(520.0, 620.0), "zoom": 0.86},
					{"t": 1.35, "pos": Vector2(1300.0, 380.0), "zoom": 0.96, "ease": &"smoothstep"},
					{"t": 3.55, "pos": Vector2(1260.0, 410.0), "zoom": 0.84, "ease": &"ease_in_out"},
				],
				"beats": [
					{"t": 1.25, "kind": &"sfx", "sfx": &"shoebill_bill_clack", "db": -4.0, "pitch_var": 0.02},
					{"t": 1.75, "kind": &"sfx", "sfx": &"shoebill_sonic_scream", "db": -9.0, "pitch_var": 0.01},
					{"t": 1.75, "kind": &"shake", "amount": 0.55},
					{
						"t": 1.75,
						"kind": &"lightning",
						"flash_pos": Vector2(1320.0, 380.0),
						"intensity": 0.92,
						"radius": 580.0,
						"color": Color("#A63434"),
						"decay": 3.4,
					},
				],
			}
		&"R17":
			return {
				"id": &"r17_truth_hold",
				"duration": 3.8,
				"return_duration": 0.65,
				"audio_cue": &"moment_funeral_requiem",
				"kicker": "SECTOR FOUR ARCHIVE",
				"title": "THE PAINTED SKY",
				"title_start": 0.85,
				"title_end": 2.95,
				"keyframes": [
					{"t": 0.0, "pos": Vector2(680.0, 440.0), "zoom": 0.92},
					{"t": 3.1, "pos": Vector2(1040.0, 460.0), "zoom": 0.78, "ease": &"ease_in_out"},
				],
			}
		_:
			return {}


static func boss_matriarch(boss: Node2D) -> Dictionary:
	var bp: Vector2 = boss.global_position if boss != null else Vector2(780.0, 719.0)
	return {
		"id": &"r16_matriarch_intro",
		"duration": 3.8,
		"return_duration": 0.60,
		"audio_cue": &"moment_boss_matriarch",
		"kicker": "SEAL I GUARDIAN",
		"title": "SLUICE BARNACLE MATRIARCH",
		"title_start": 1.75,
		"title_end": 3.25,
		"keyframes": [
			{"t": 0.0, "pos": Vector2(bp.x + 360.0, 520.0), "zoom": 0.85},
			{"t": 1.65, "pos": Vector2(bp.x, 560.0), "zoom": 0.96, "ease": &"smoothstep"},
			{"t": 3.05, "pos": Vector2(bp.x + 140.0, 530.0), "zoom": 0.82, "ease": &"ease_in_out"},
		],
		"beats": [
			{"t": 0.15, "kind": &"sfx", "sfx": &"bulkhead_slam", "db": -5.0, "pitch_var": 0.02},
			{"t": 1.75, "kind": &"shake", "amount": 0.48},
			{
				"t": 1.75,
				"kind": &"lightning",
				"flash_pos": bp + Vector2(0.0, -120.0),
				"intensity": 0.86,
				"radius": 520.0,
				"color": Color("#4DE0D6"),
				"decay": 3.2,
			},
		],
	}


static func boss_ratking(boss: Node2D) -> Dictionary:
	var bp: Vector2 = boss.global_position if boss != null else Vector2(1240.0, 679.0)
	return {
		"id": &"r15_ratking_intro",
		"duration": 3.8,
		"return_duration": 0.60,
		"audio_cue": &"moment_boss_ratking",
		"suppress_distortion": true,
		"kicker": "BURROW OF GREED",
		"title": "THE RAT KING",
		"title_start": 1.95,
		"title_end": 3.25,
		"keyframes": [
			{"t": 0.0, "pos": Vector2(bp.x - 440.0, 520.0), "zoom": 0.85},
			{"t": 1.85, "pos": Vector2(bp.x, 540.0), "zoom": 0.96, "ease": &"smoothstep"},
			{"t": 3.05, "pos": Vector2(bp.x - 180.0, 520.0), "zoom": 0.82, "ease": &"ease_in_out"},
		],
		"beats": [
			{"t": 0.15, "kind": &"sfx", "sfx": &"bulkhead_slam", "db": -5.0, "pitch_var": 0.02},
			{"t": 2.00, "kind": &"shake", "amount": 0.48},
			{
				"t": 2.00,
				"kind": &"flash",
				"pos": bp + Vector2(0.0, -80.0),
				"ring": 0.020,
				"aberration": 0.004,
				"flash": 0.12,
				"shake_px": 0.0,
			},
		],
	}


static func shoebill_wing_sever(boss: Node2D) -> Dictionary:
	var bp: Vector2 = boss.global_position if boss != null else Vector2(1320.0, 420.0)
	return {
		"id": &"r12_wing_sever",
		"duration": 3.0,
		"return_duration": 0.55,
		"audio_cue": &"moment_wing_sever",
		"exempt_actors": [boss] if boss != null else [],
		"kicker": "PHASE II",
		"title": "BROKEN WING",
		"title_start": 1.35,
		"title_end": 2.55,
		"keyframes": [
			{"t": 0.0, "pos": Vector2(bp.x, minf(bp.y, 440.0)), "zoom": 1.08},
			{"t": 1.15, "pos": Vector2(bp.x, 650.0), "zoom": 0.94, "ease": &"ease_out"},
			{"t": 2.30, "pos": Vector2(bp.x, 630.0), "zoom": 0.84, "ease": &"ease_in_out"},
		],
		"beats": [
			{"t": 0.05, "kind": &"shake", "amount": 0.65},
			{"t": 1.15, "kind": &"shake", "amount": 0.55},
		],
	}


static func p13_funeral_hold(_room: Node) -> Dictionary:
	return {
		"id": &"p13_funeral_hold",
		"duration": 3.6,
		"return_duration": 0.65,
		"letterbox_ratio": 0.0,
		"audio_cue": &"moment_funeral_requiem",
		"kicker": "EXIT CORRIDOR P13",
		"title": "THE PREDECESSOR",
		"title_start": 0.85,
		"title_end": 2.80,
		"keyframes": [
			{"t": 0.0, "pos": Vector2(1840.0, 560.0), "zoom": 0.86},
			{"t": 2.60, "pos": Vector2(2020.0, 520.0), "zoom": 0.78, "ease": &"ease_in_out"},
		],
	}
