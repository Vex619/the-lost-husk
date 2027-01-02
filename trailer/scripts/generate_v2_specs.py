#!/usr/bin/env python3
"""Generate all 13 v2 Director's Cut take manifests, Camera2D rails, and deterministic replays."""

import json
import os

ROOT = os.path.expanduser("~/the-lost-husk/trailer")
TAKES_DIR = os.path.join(ROOT, "takes", "v2")
REPLAYS_DIR = os.path.join(ROOT, "replays", "v2")
CAMS_DIR = os.path.join(ROOT, "replays", "v2", "cams")

os.makedirs(TAKES_DIR, exist_ok=True)
os.makedirs(REPLAYS_DIR, exist_ok=True)
os.makedirs(CAMS_DIR, exist_ok=True)


def write_json(path: str, data: dict) -> None:
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2)
        fh.write("\n")


def make_replay(seed: int, total_frames: int, spans: list[tuple[int, int, str]]) -> dict:
    """Build deterministic InputReplayRecorder JSON from (start_frame, end_frame, action) spans."""
    events = []
    for start_f, end_f, action in spans:
        events.append({
            "frame": start_f,
            "type": "action",
            "action": action,
            "pressed": True,
            "strength": 1.0,
        })
        events.append({
            "frame": end_f,
            "type": "action",
            "action": action,
            "pressed": False,
            "strength": 0.0,
        })
    events.sort(key=lambda e: (e["frame"], 0 if not e["pressed"] else 1))
    return {
        "version": 1,
        "seed": seed,
        "fps": 60,
        "physics_tps": 60,
        "total_frames": total_frames,
        "events": events,
    }


DREAD_CLAMP_XDIM = {
    "darkness_alpha_max": 0.58,
    "x_dim_exterior_dark_max": 0.28,
    "dread_override_max": 0.24,
    "assimilation_vein_max": 0.0,
    "dither_strength_low_max": 0.20,
    "dither_strength_high_max": 0.10,
    "grain_strength_max": 0.006,
    "hide_xdim_checkpoint_anchor": True,
}

# Shared deterministic replay & camera rail for Signature Exact-Pose Snap-Cut Pair (t04a + t04b)
t04_replay_path = os.path.join(REPLAYS_DIR, "replay_t04_snapcut.json")
write_json(
    t04_replay_path,
    make_replay(
        seed=4242,
        total_frames=360,
        spans=[
            (8, 340, "move_right"),
            (88, 102, "jump"),
            (136, 144, "attack"),
            (204, 218, "jump"),
            (256, 264, "attack"),
            (305, 319, "jump"),
        ],
    ),
)

t04_cam_path = os.path.join(CAMS_DIR, "cam_t04_snapcut.json")
write_json(
    t04_cam_path,
    {
        "dimension": "2d",
        "default_easing": "ease_in_out",
        "clamp_to_room": True,
        "keyframes": [
            {
                "time": 0.0,
                "target_node": "Player",
                "target_offset": [75.0, -72.0],
                "target_weight": 1.0,
                "zoom": 1.38,
            },
            {
                "time": 6.0,
                "target_node": "Player",
                "target_offset": [85.0, -64.0],
                "target_weight": 1.0,
                "zoom": 1.62,
                "easing": [0.42, 0.0, 0.58, 1.0],
            },
        ],
    },
)

TAKES = [
    # 1. Cold-open Hook: Watching Eye Altar (R1)
    {
        "take_id": "t01_cold_open_eye",
        "slot_alias": "v2_01_hook_watching_eye",
        "act": "Act 1 Cold-Open Hook",
        "scene": "res://scenes/rooms/ch01/R1.tscn",
        "duration_sec": 5.0,
        "frames": 300,
        "seed": 1001,
        "dimension": "light",
        "x_dim_instant": False,
        "action_apex_sec": 2.8,
        "description": "Watching Eye altar room (R1): slow cubic Camera2D push-in (1.35x -> 1.95x) on giant CivicFresco eye + volumetric light shaft as protagonist steps into the cyan beam and light flickers.",
        "cam_spec": {
            "dimension": "2d",
            "default_easing": "ease_in_out",
            "clamp_to_room": True,
            "keyframes": [
                {"time": 0.0, "position": [690.0, 560.0], "zoom": 1.35},
                {"time": 5.0, "position": [706.0, 520.0], "zoom": 1.95, "easing": [0.35, 0.0, 0.25, 1.0]},
            ],
        },
        "replay_spans": [
            (18, 44, "move_right"),
        ],
        "setup": {
            "player_spawn": [585.0, 719.0],
            "player_facing": 1.0,
            "player_sanity": 82.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "set_node_prop", "node": "HandDrawnArt/SignpostDecal", "prop": "visible", "value": False},
            ],
        },
        "timed_events": [
            {"frame": 75, "kind": "inject_flash_light", "pos": [720.0, 520.0], "intensity": 0.95, "radius": 440.0, "color": [0.28, 0.96, 1.0, 1.0], "decay": 3.4},
            {"frame": 145, "kind": "play_sfx", "key": "eye_wet_blink", "volume_db": -10.0},
            {"frame": 168, "kind": "inject_flash_light", "pos": [710.0, 440.0], "intensity": 1.15, "radius": 460.0, "color": [0.36, 0.98, 1.0, 1.0], "decay": 3.0},
            {"frame": 235, "kind": "inject_flash_light", "pos": [700.0, 420.0], "intensity": 0.85, "radius": 420.0, "color": [0.24, 0.92, 0.96, 1.0], "decay": 3.6},
        ],
    },
    # 2. Stealth Tension: Bunker Threat Stalking Past Shadowed Protagonist (P10 - active lab ambience)
    {
        "take_id": "t02_hide_stalk",
        "slot_alias": "v2_02_stealth_stalker_hide",
        "act": "Act 1 Tension",
        "scene": "res://scenes/rooms/ch01/P10.tscn",
        "duration_sec": 5.0,
        "frames": 300,
        "seed": 1002,
        "dimension": "light",
        "x_dim_instant": False,
        "keep_player_alive": True,
        "action_apex_sec": 2.6,
        "description": "Stealth tension corridor (P10): tight 1.45x->1.58x lateral Camera2D slide with subtle breathing drift as protagonist retreats into shadow while Warden Guard stalks into frame.",
        "cam_spec": {
            "dimension": "2d",
            "default_easing": "smoothstep",
            "clamp_to_room": True,
            "drift_amp": [4.0, 2.5],
            "drift_freq": [0.45, 0.65],
            "keyframes": [
                {"time": 0.0, "position": [1135.0, 610.0], "zoom": 1.45},
                {"time": 5.0, "position": [1085.0, 600.0], "zoom": 1.58},
            ],
        },
        "replay_spans": [
            (12, 32, "move_left"),
            (165, 182, "move_left"),
        ],
        "setup": {
            "player_spawn": [1035.0, 719.0],
            "player_facing": 1.0,
            "player_sanity": 52.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "disable_node", "node": "RoachLab"},
                {"kind": "disable_node", "node": "BatLab"},
                {"kind": "disable_node", "node": "ScientistLab"},
                {"kind": "disable_node", "node": "SeamEater0"},
                {"kind": "disable_node", "node": "PoisonZone"},
                {"kind": "disable_node", "node": "WardenResonantPlate"},
                {"kind": "disable_node", "node": "PebbleSupplyBox"},
                {"kind": "set_node_pos", "node": "GuardMiniBoss", "pos": [1345.0, 719.0]},
                {"kind": "set_node_prop", "node": "GuardMiniBoss", "prop": "aggro_range", "value": 920.0},
            ],
        },
        "timed_events": [
            {"frame": 70, "kind": "play_sfx", "key": "step_tile_01", "volume_db": -12.0},
            {"frame": 115, "kind": "play_sfx", "key": "step_tile_02", "volume_db": -10.0},
            {"frame": 160, "kind": "play_sfx", "key": "step_tile_03", "volume_db": -9.0},
            {"frame": 190, "kind": "play_psycho", "key": "heartbeat_thud", "volume_db": -9.0, "pitch": 0.92},
        ],
    },
    # 3A. Consume & Wear — Form 1: Rat High-Speed Sprinter & Leaper (P14)
    {
        "take_id": "t03a_morph_form_1",
        "slot_alias": "v2_03_morph_showcase_a",
        "act": "Act 2 Consume & Wear",
        "scene": "res://scenes/rooms/ch01/P14.tscn",
        "duration_sec": 4.0,
        "frames": 240,
        "seed": 1003,
        "dimension": "light",
        "x_dim_instant": False,
        "keep_player_alive": True,
        "action_apex_sec": 1.65,
        "description": "Tight 1.62x->1.80x framing on consuming fallen Rat corpse in P14 Crypt and morphing into Rat Form, exploding into high-speed quadruped sprint and agile vault leaps.",
        "cam_spec": {
            "dimension": "2d",
            "default_easing": "ease_in_out",
            "clamp_to_room": True,
            "keyframes": [
                {"time": 0.0, "target_node": "Player", "target_offset": [45.0, -38.0], "target_weight": 1.0, "zoom": 1.62},
                {"time": 4.0, "target_node": "Player", "target_offset": [55.0, -34.0], "target_weight": 1.0, "zoom": 1.80},
            ],
        },
        "replay_spans": [
            (6, 18, "move_right"),
            (58, 228, "move_right"),
            (92, 108, "jump"),
            (156, 172, "jump"),
            (196, 204, "attack"),
        ],
        "setup": {
            "player_spawn": [780.0, 559.0],
            "player_facing": 1.0,
            "player_sanity": 90.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "disable_node", "node": "ToP5"},
                {"kind": "disable_node", "node": "ToP22"},
                {"kind": "disable_node", "node": "PoisonTrench0"},
                {"kind": "disable_node", "node": "PoisonTrench1"},
                {"kind": "disable_node", "node": "SpikeBuster0"},
                {"kind": "disable_node", "node": "ApexRat0"},
                {"kind": "disable_node", "node": "Rat1"},
                {"kind": "disable_node", "node": "Rat2"},
                {"kind": "disable_node", "node": "WickLeech0"},
                {"kind": "disable_node", "node": "GraveTender0"},
                {"kind": "prepare_corpse", "node": "Rat0", "pos": [835.0, 559.0]},
            ],
        },
        "timed_events": [
            {"frame": 26, "kind": "consume_corpse"},
            {"frame": 48, "kind": "shapeshift", "form": "rat"},
            {"frame": 50, "kind": "inject_flash_light", "pos": [835.0, 520.0], "intensity": 1.0, "radius": 340.0, "color": [0.22, 0.96, 1.0, 1.0], "decay": 5.0},
        ],
    },
    # 3B. Consume & Wear — Form 2: Bat Flight + Sonar Pulse (P5, puzzle bells hidden)
    {
        "take_id": "t03b_morph_form_2",
        "slot_alias": "v2_04_morph_showcase_b",
        "act": "Act 2 Consume & Wear",
        "scene": "res://scenes/rooms/ch01/P5.tscn",
        "duration_sec": 4.0,
        "frames": 240,
        "seed": 1004,
        "dimension": "light",
        "x_dim_instant": False,
        "keep_player_alive": True,
        "action_apex_sec": 1.7,
        "description": "Tight 1.58x->1.76x tracking on consuming fallen Bat corpse and morphing into Bat Form, launching into 360-degree flight with expanding cyan sonar rings in P5 shaft.",
        "cam_spec": {
            "dimension": "2d",
            "default_easing": "ease_in_out",
            "clamp_to_room": True,
            "keyframes": [
                {"time": 0.0, "target_node": "Player", "target_offset": [20.0, -48.0], "target_weight": 1.0, "zoom": 1.58},
                {"time": 4.0, "target_node": "Player", "target_offset": [10.0, -34.0], "target_weight": 1.0, "zoom": 1.76},
            ],
        },
        "replay_spans": [
            (6, 20, "move_right"),
            (68, 160, "move_up"),
            (68, 145, "move_right"),
            (150, 232, "move_left"),
            (165, 225, "move_up"),
        ],
        "setup": {
            "player_spawn": [680.0, 959.0],
            "player_facing": 1.0,
            "player_sanity": 92.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "disable_node", "node": "BelfryBell1"},
                {"kind": "disable_node", "node": "BelfryBell2"},
                {"kind": "disable_node", "node": "BelfryBell3"},
                {"kind": "disable_node", "node": "RoachUpper"},
                {"kind": "disable_node", "node": "RoachMid"},
                {"kind": "disable_node", "node": "BatUpper"},
                {"kind": "prepare_corpse", "node": "BatMid", "pos": [735.0, 959.0]},
            ],
        },
        "timed_events": [
            {"frame": 28, "kind": "consume_corpse"},
            {"frame": 50, "kind": "shapeshift", "form": "bat"},
            {"frame": 52, "kind": "inject_flash_light", "pos": [735.0, 910.0], "intensity": 1.0, "radius": 380.0, "color": [0.22, 0.96, 1.0, 1.0], "decay": 4.8},
            {"frame": 110, "kind": "play_sfx", "key": "mv_sonar_echo", "volume_db": -6.0},
            {"frame": 175, "kind": "play_sfx", "key": "mv_sonar_echo", "volume_db": -7.0},
        ],
    },
    # 3C. Consume & Wear — Form 3: Mole Subterranean Burrow & Breach (P11)
    {
        "take_id": "t03c_morph_form_3",
        "slot_alias": "v2_05_morph_showcase_c",
        "act": "Act 2 Consume & Wear",
        "scene": "res://scenes/rooms/ch01/P11.tscn",
        "duration_sec": 4.0,
        "frames": 240,
        "seed": 1005,
        "dimension": "light",
        "x_dim_instant": False,
        "keep_player_alive": True,
        "action_apex_sec": 1.8,
        "description": "Tight 1.60x->1.78x tracking on consuming fallen Mole corpse and morphing into Mole Form, burrowing cleanly beneath the bunker floor slab and surging back out.",
        "cam_spec": {
            "dimension": "2d",
            "default_easing": "ease_in_out",
            "clamp_to_room": True,
            "keyframes": [
                {"time": 0.0, "target_node": "Player", "target_offset": [26.0, -40.0], "target_weight": 1.0, "zoom": 1.60},
                {"time": 4.0, "target_node": "Player", "target_offset": [30.0, -26.0], "target_weight": 1.0, "zoom": 1.78},
            ],
        },
        "replay_spans": [
            (6, 20, "move_right"),
            (72, 138, "move_down"),
            (72, 228, "move_right"),
            (142, 210, "move_up"),
            (212, 220, "attack"),
        ],
        "setup": {
            "player_spawn": [1310.0, 719.0],
            "player_facing": 1.0,
            "player_sanity": 92.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "disable_node", "node": "Mole0"},
                {"kind": "disable_node", "node": "Mole2"},
                {"kind": "prepare_corpse", "node": "Mole1", "pos": [1365.0, 719.0]},
            ],
        },
        "timed_events": [
            {"frame": 28, "kind": "consume_corpse"},
            {"frame": 50, "kind": "shapeshift", "form": "mole"},
            {"frame": 52, "kind": "inject_flash_light", "pos": [1365.0, 690.0], "intensity": 0.95, "radius": 340.0, "color": [0.22, 0.96, 1.0, 1.0], "decay": 5.0},
            {"frame": 82, "kind": "play_sfx", "key": "mv_burrow_breach", "volume_db": -6.0},
            {"frame": 168, "kind": "play_sfx", "key": "mv_burrow_breach", "volume_db": -5.0},
        ],
    },
    # 4A. SIGNATURE EXACT-POSE DIMENSION SNAP-CUT — LIGHT (P11)
    {
        "take_id": "t04a_snap_light",
        "slot_alias": "v2_06a_snapcut_light",
        "act": "Act 2.5 Signature Double Take - Light",
        "scene": "res://scenes/rooms/ch01/P11.tscn",
        "duration_sec": 6.0,
        "frames": 360,
        "seed": 4242,
        "dimension": "light",
        "x_dim_instant": False,
        "keep_player_alive": True,
        "action_apex_sec": 2.4,
        "shared_replay": t04_replay_path,
        "shared_cam_spec": t04_cam_path,
        "description": "Exact-pose Light-dimension mirror of t04b_snap_xdim: identical room (P11), rng_seed=4242, shared replay, and 1.38x->1.62x Camera2D rail for frame-accurate mid-stride snap-cuts.",
        "setup": {
            "player_spawn": [640.0, 719.0],
            "player_facing": 1.0,
            "player_sanity": 86.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "set_node_pos", "node": "NullHound0", "pos": [1560.0, 719.0]},
            ],
        },
        "timed_events": [],
    },
    # 4B. SIGNATURE EXACT-POSE DIMENSION SNAP-CUT — X-DIMENSION (P11)
    {
        "take_id": "t04b_snap_xdim",
        "slot_alias": "v2_06b_snapcut_xdim",
        "act": "Act 2.5 Signature Double Take - X-Dimension",
        "scene": "res://scenes/rooms/ch01/P11.tscn",
        "duration_sec": 6.0,
        "frames": 360,
        "seed": 4242,
        "dimension": "x",
        "x_dim_instant": True,
        "keep_player_alive": True,
        "action_apex_sec": 2.4,
        "shared_replay": t04_replay_path,
        "shared_cam_spec": t04_cam_path,
        "dread_clamp": DREAD_CLAMP_XDIM,
        "description": "Exact-pose X-Dimension mirror of t04a_snap_light: identical room (P11), rng_seed=4242, shared replay, and 1.38x->1.62x Camera2D rail in crisp clamped monochrome X-Dimension.",
        "setup": {
            "player_spawn": [640.0, 719.0],
            "player_facing": 1.0,
            "player_sanity": 0.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "set_node_pos", "node": "NullHound0", "pos": [1560.0, 719.0]},
            ],
        },
        "timed_events": [],
    },
    # 5. X-Dimension Monochrome Stalker Hunt (P11)
    {
        "take_id": "t05_xdim_stalker",
        "slot_alias": "v2_07_xdim_monochrome_hunt",
        "act": "Act 2.5 Dread Escalation",
        "scene": "res://scenes/rooms/ch01/P11.tscn",
        "duration_sec": 5.0,
        "frames": 300,
        "seed": 1007,
        "dimension": "x",
        "x_dim_instant": True,
        "keep_player_alive": True,
        "action_apex_sec": 2.6,
        "dread_clamp": DREAD_CLAMP_XDIM,
        "description": "High-dread monochrome X-Dimension encounter with hostile NullHound predator lunging at player, framed at 1.50x->1.64x with subtle handheld drift and H.264-safe dread clamp.",
        "cam_spec": {
            "dimension": "2d",
            "default_easing": "smoothstep",
            "clamp_to_room": True,
            "drift_amp": [6.5, 4.0],
            "drift_freq": [0.65, 0.95],
            "keyframes": [
                {"time": 0.0, "target_node": "Player", "target_offset": [70.0, -56.0], "target_weight": 1.0, "zoom": 1.50},
                {"time": 5.0, "target_node": "Player", "target_offset": [45.0, -52.0], "target_weight": 1.0, "zoom": 1.64},
            ],
        },
        "replay_spans": [
            (8, 55, "move_right"),
            (62, 70, "attack"),
            (80, 145, "move_left"),
            (118, 134, "jump"),
            (155, 225, "move_right"),
            (182, 190, "attack"),
            (235, 290, "move_left"),
            (250, 266, "jump"),
        ],
        "setup": {
            "player_spawn": [1260.0, 719.0],
            "player_facing": 1.0,
            "player_sanity": 0.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "set_node_pos", "node": "NullHound0", "pos": [1520.0, 719.0]},
            ],
        },
        "timed_events": [
            {"frame": 45, "kind": "play_sfx", "key": "dry_click", "volume_db": -6.0},
            {"frame": 160, "kind": "play_psycho", "key": "bowed_metal_sting", "volume_db": -10.0, "pitch": 0.85},
        ],
    },
    # 6A. Hazard Escalation — Red Crimson Laser Pillars Gauntlet (P25)
    {
        "take_id": "t06a_hazard_lasers",
        "slot_alias": "v2_08_hazard_laser_pillars",
        "act": "Act 3 Escalation Montage",
        "scene": "res://scenes/rooms/ch01/P25.tscn",
        "duration_sec": 4.5,
        "frames": 270,
        "seed": 1008,
        "dimension": "light",
        "x_dim_instant": False,
        "keep_player_alive": True,
        "action_apex_sec": 2.3,
        "description": "Blood-Moon Vault (P25) crimson EclipseWard laser pillar gauntlet: sweeping 1.35x->1.55x lateral tracking as protagonist sprints and leaps across crumbling spans between firing red laser columns.",
        "cam_spec": {
            "dimension": "2d",
            "default_easing": "ease_in_out",
            "clamp_to_room": True,
            "keyframes": [
                {"time": 0.0, "target_node": "Player", "target_offset": [95.0, -76.0], "target_weight": 1.0, "zoom": 1.35},
                {"time": 4.5, "target_node": "Player", "target_offset": [85.0, -68.0], "target_weight": 1.0, "zoom": 1.55},
            ],
        },
        "replay_spans": [
            (6, 260, "move_right"),
            (58, 76, "jump"),
            (132, 150, "jump"),
            (196, 214, "jump"),
        ],
        "setup": {
            "player_spawn": [500.0, 540.0],
            "player_facing": 1.0,
            "player_sanity": 82.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "call_node", "node": "EclipseWardW", "method": "force_phase_time", "args": [2.2]},
                {"kind": "call_node", "node": "EclipseWardMid", "method": "force_phase_time", "args": [2.1]},
                {"kind": "call_node", "node": "EclipseWardE", "method": "force_phase_time", "args": [1.8]},
            ],
        },
        "timed_events": [
            {"frame": 15, "kind": "call_node", "node": "EclipseWardW", "method": "force_phase_time", "args": [2.4]},
            {"frame": 95, "kind": "call_node", "node": "EclipseWardMid", "method": "force_phase_time", "args": [2.9]},
            {"frame": 165, "kind": "call_node", "node": "EclipseWardE", "method": "force_phase_time", "args": [2.4]},
            {"frame": 170, "kind": "inject_flash_light", "pos": [1460.0, 460.0], "intensity": 0.90, "radius": 520.0, "color": [0.85, 0.22, 0.26, 1.0], "decay": 3.5},
        ],
    },
    # 6B. Hazard Escalation — Chomping Beast & Spiky Roller Threat (P14)
    {
        "take_id": "t06b_hazard_beasts",
        "slot_alias": "v2_09_hazard_beast_roller",
        "act": "Act 3 Escalation Montage",
        "scene": "res://scenes/rooms/ch01/P14.tscn",
        "duration_sec": 4.5,
        "frames": 270,
        "seed": 1009,
        "dimension": "light",
        "x_dim_instant": False,
        "keep_player_alive": True,
        "action_apex_sec": 2.2,
        "description": "High-energy beast & spiky hazard evasion in P14 (CannibalApexRat lunge + SpikeBuster + PoisonTrench + WatchingEyes) with dynamic 1.40x->1.60x tracking.",
        "cam_spec": {
            "dimension": "2d",
            "default_easing": "ease_in_out",
            "clamp_to_room": True,
            "keyframes": [
                {"time": 0.0, "target_node": "Player", "target_offset": [85.0, -56.0], "target_weight": 1.0, "zoom": 1.40},
                {"time": 4.5, "target_node": "Player", "target_offset": [75.0, -52.0], "target_weight": 1.0, "zoom": 1.60},
            ],
        },
        "replay_spans": [
            (6, 128, "move_right"),
            (52, 70, "jump"),
            (110, 118, "attack"),
            (132, 185, "move_left"),
            (146, 162, "jump"),
            (190, 260, "move_right"),
            (218, 226, "attack"),
        ],
        "setup": {
            "player_spawn": [540.0, 559.0],
            "player_facing": 1.0,
            "player_sanity": 78.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "set_node_pos", "node": "SpikeBuster0", "pos": [820.0, 559.0]},
                {"kind": "set_node_pos", "node": "ApexRat0", "pos": [1040.0, 559.0]},
                {"kind": "set_node_prop", "node": "ApexRat0", "prop": "aggro_range", "value": 720.0},
            ],
        },
        "timed_events": [
            {"frame": 88, "kind": "inject_flash_light", "pos": [960.0, 500.0], "intensity": 0.85, "radius": 380.0, "color": [0.32, 0.96, 0.88, 1.0], "decay": 4.5},
        ],
    },
    # 7. Bird Boss Climax: Hollow Shoebill Glitch Reveal + Active Aerial Clash (R12)
    {
        "take_id": "t07_boss_reveal_clash",
        "slot_alias": "v2_10_bird_boss_climax",
        "act": "Act 3 Climax",
        "scene": "res://scenes/rooms/ch01/R12.tscn",
        "duration_sec": 8.0,
        "frames": 480,
        "seed": 1010,
        "dimension": "light",
        "x_dim_instant": False,
        "keep_player_alive": True,
        "action_apex_sec": 3.5,
        "description": "Bird Boss arena (R12 Hollow Shoebill): immediate Frame-0 reveal + hyperglitch + continuous in-frame sonic scream, eagle dive, and wing-swing combat clash with monumental 1.48x->1.12x Camera2D pullback.",
        "cam_spec": {
            "dimension": "2d",
            "default_easing": "ease_in_out",
            "clamp_to_room": True,
            "keyframes": [
                {"time": 0.0, "position": [1025.0, 600.0], "zoom": 1.48},
                {"time": 2.4, "position": [1015.0, 595.0], "zoom": 1.32},
                {"time": 5.6, "position": [1005.0, 585.0], "zoom": 1.16},
                {"time": 8.0, "position": [1000.0, 580.0], "zoom": 1.12},
            ],
        },
        "replay_spans": [
            (8, 72, "move_right"),
            (54, 68, "jump"),
            (64, 72, "attack"),
            (102, 152, "move_left"),
            (132, 148, "jump"),
            (172, 224, "move_right"),
            (204, 218, "parry"),
            (232, 240, "attack"),
            (268, 326, "move_left"),
            (294, 310, "jump"),
            (316, 324, "attack"),
            (346, 418, "move_right"),
            (384, 400, "jump"),
            (408, 416, "attack"),
        ],
        "setup": {
            "player_spawn": [865.0, 799.0],
            "player_facing": 1.0,
            "player_sanity": 85.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "set_node_pos", "node": "HollowShoebillBoss", "pos": [1115.0, 520.0]},
            ],
        },
        "timed_events": [
            {"frame": 10, "kind": "trigger_hyperglitch", "strength": 0.78},
            {"frame": 12, "kind": "call_node", "node": "HollowShoebillBoss", "method": "trigger_sonic_scream_now"},
            {"frame": 14, "kind": "inject_flash_light", "pos": [1115.0, 520.0], "intensity": 1.15, "radius": 580.0, "color": [0.85, 0.22, 0.24, 1.0], "decay": 3.0},
            {"frame": 96, "kind": "call_node", "node": "HollowShoebillBoss", "method": "trigger_eagle_dive_now"},
            {"frame": 188, "kind": "call_node", "node": "HollowShoebillBoss", "method": "trigger_wing_swing_now"},
            {"frame": 280, "kind": "call_node", "node": "HollowShoebillBoss", "method": "trigger_sonic_scream_now"},
            {"frame": 282, "kind": "inject_flash_light", "pos": [1020.0, 520.0], "intensity": 1.10, "radius": 580.0, "color": [0.88, 0.22, 0.24, 1.0], "decay": 3.0},
            {"frame": 362, "kind": "call_node", "node": "HollowShoebillBoss", "method": "trigger_eagle_dive_now"},
            {"frame": 438, "kind": "call_node", "node": "HollowShoebillBoss", "method": "trigger_wing_swing_now"},
        ],
    },
    # 8. Post-Title Horror Stinger: Monochrome X-Dimension Ambush / Lunge Crash Push-In (R17)
    {
        "take_id": "t08_stinger_capture",
        "slot_alias": "v2_11_post_title_stinger",
        "act": "Post-Title Stinger (00:57-01:00)",
        "scene": "res://scenes/rooms/ch01/R17.tscn",
        "duration_sec": 5.0,
        "frames": 300,
        "seed": 1011,
        "dimension": "x",
        "x_dim_instant": True,
        "keep_player_alive": True,
        "action_apex_sec": 3.55,
        "dread_clamp": {
            "darkness_alpha_max": 0.54,
            "x_dim_exterior_dark_max": 0.24,
            "dread_override_max": 0.20,
            "assimilation_vein_max": 0.0,
            "dither_strength_low_max": 0.16,
            "dither_strength_high_max": 0.08,
            "grain_strength_max": 0.006,
            "hide_xdim_checkpoint_anchor": True,
        },
        "description": "Post-title monochrome X-Dimension ambush stinger in R17 under 3 unblinking VaultEyes: Phantom stalks in and lunges into an aggressive crash push-in (1.55x -> 2.15x) culminating in peak-terror flash climax.",
        "cam_spec": {
            "dimension": "2d",
            "default_easing": "ease_in",
            "clamp_to_room": True,
            "drift_amp": [5.0, 3.0],
            "drift_freq": [0.85, 1.2],
            "keyframes": [
                {"time": 0.0, "target_node": "Player", "target_offset": [40.0, -70.0], "target_weight": 1.0, "zoom": 1.55},
                {"time": 3.4, "target_node": "Player", "target_offset": [20.0, -64.0], "target_weight": 1.0, "zoom": 1.78, "easing": "smoothstep"},
                {"time": 5.0, "target_node": "Player", "target_offset": [10.0, -56.0], "target_weight": 1.0, "zoom": 2.15, "easing": "ease_in"},
            ],
        },
        "replay_spans": [
            (20, 95, "move_right"),
            (175, 200, "move_left"),
        ],
        "setup": {
            "player_spawn": [720.0, 719.0],
            "player_facing": 1.0,
            "player_sanity": 0.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "spawn_phantom", "name": "StingerPhantom", "pos": [1060.0, 620.0], "sonar_revealed": True},
            ],
        },
        "timed_events": [
            {"frame": 110, "kind": "play_psycho", "key": "phantom_step", "volume_db": -6.0, "pitch": 0.88},
            {"frame": 195, "kind": "play_psycho", "key": "phantom_sob", "volume_db": -5.0, "pitch": 0.90},
            {"frame": 234, "kind": "set_node_pos", "node": "StingerPhantom", "pos": [870.0, 675.0]},
            {"frame": 236, "kind": "call_node", "node": "StingerPhantom", "method": "trigger_attack_flash_now"},
            {"frame": 248, "kind": "set_node_pos", "node": "StingerPhantom", "pos": [845.0, 675.0]},
            {"frame": 250, "kind": "call_node", "node": "StingerPhantom", "method": "trigger_attack_flash_now"},
            {"frame": 252, "kind": "trigger_hyperglitch", "strength": 0.85},
            {"frame": 252, "kind": "inject_flash_light", "pos": [845.0, 650.0], "intensity": 1.25, "radius": 420.0, "color": [0.92, 0.96, 0.95, 1.0], "decay": 3.0},
            {"frame": 254, "kind": "play_psycho", "key": "bowed_metal_sting", "volume_db": -3.0, "pitch": 0.78},
            {"frame": 264, "kind": "call_node", "node": "StingerPhantom", "method": "trigger_attack_flash_now"},
            {"frame": 276, "kind": "trigger_hyperglitch", "strength": 0.92},
            {"frame": 278, "kind": "call_node", "node": "StingerPhantom", "method": "trigger_attack_flash_now"},
            {"frame": 288, "kind": "inject_flash_light", "pos": [835.0, 650.0], "intensity": 1.35, "radius": 440.0, "color": [0.95, 0.98, 0.97, 1.0], "decay": 2.4},
            {"frame": 292, "kind": "call_node", "node": "StingerPhantom", "method": "trigger_attack_flash_now"},
            {"frame": 296, "kind": "call_node", "node": "StingerPhantom", "method": "trigger_attack_flash_now"},
        ],
    },
    # 9. Diegetic Unattributed Death Quote Hold (R1 + DeathOverlay)
    {
        "take_id": "t09_death_quote_hold",
        "slot_alias": "v2_12_death_quote_hold",
        "act": "Atmospheric Death Quote Card",
        "scene": "res://scenes/rooms/ch01/R1.tscn",
        "duration_sec": 4.0,
        "frames": 240,
        "seed": 1012,
        "dimension": "light",
        "x_dim_instant": False,
        "hud_keep_patterns": ["DeathOverlay"],
        "action_apex_sec": 1.5,
        "description": "Diegetic unattributed death quote hold over smoked oxblood veil + dark bunker backdrop with DeathOverlay preserved and RoomHudLayer / RiseHintLabel hidden, accompanied by death_toll sting.",
        "cam_spec": {
            "dimension": "2d",
            "default_easing": "smoothstep",
            "clamp_to_room": True,
            "keyframes": [
                {"time": 0.0, "position": [720.0, 560.0], "zoom": 1.35},
                {"time": 4.0, "position": [720.0, 530.0], "zoom": 1.48},
            ],
        },
        "replay_spans": [],
        "setup": {
            "player_spawn": [720.0, 719.0],
            "player_facing": 1.0,
            "player_sanity": 18.0,
            "player_hearts": 5,
            "sanity_drain_paused": True,
            "actions": [
                {"kind": "set_node_prop", "node": "HandDrawnArt/SignpostDecal", "prop": "visible", "value": False},
            ],
        },
        "timed_events": [
            {
                "frame": 6,
                "kind": "trigger_death_quote",
                "quote": "Men fear death, as children fear to go in the dark.",
                "volume_db": -2.0,
            },
        ],
    },
]

index = []
for t in TAKES:
    tid = t["take_id"]
    # Camera spec
    if "shared_cam_spec" in t:
        cam_path = t["shared_cam_spec"]
    else:
        cam_path = os.path.join(CAMS_DIR, f"cam_{tid}.json")
        write_json(cam_path, t["cam_spec"])

    # Replay spec
    if "shared_replay" in t:
        replay_path = t["shared_replay"]
    elif t.get("replay_spans"):
        replay_path = os.path.join(REPLAYS_DIR, f"replay_{tid}.json")
        write_json(replay_path, make_replay(t["seed"], t["frames"], t["replay_spans"]))
    else:
        replay_path = ""

    manifest = {
        "take_id": tid,
        "slot_alias": t["slot_alias"],
        "act": t["act"],
        "description": t["description"],
        "scene": t["scene"],
        "duration_sec": t["duration_sec"],
        "fps": 60,
        "frames": t["frames"],
        "resolution": "1920x1080",
        "crf": 14,
        "seed": t["seed"],
        "dimension": t["dimension"],
        "x_dim_instant": t["x_dim_instant"],
        "suppress_cinematics": True,
        "keep_player_alive": t.get("keep_player_alive", False),
        "cam_mode": "dolly",
        "cam_spec": cam_path,
        "replay": replay_path,
        "action_apex_sec": t["action_apex_sec"],
        "hud_keep_patterns": t.get("hud_keep_patterns", []),
        "dread_clamp": t.get("dread_clamp", {}),
        "setup": t["setup"],
        "timed_events": t["timed_events"],
    }
    take_json_path = os.path.join(TAKES_DIR, f"{tid}.json")
    write_json(take_json_path, manifest)
    index.append({"take_id": tid, "slot_alias": t["slot_alias"], "spec_path": take_json_path})

write_json(os.path.join(TAKES_DIR, "_index.json"), {"count": len(index), "takes": index})
print(f"[generate_v2_specs] Wrote {len(index)} take manifests to {TAKES_DIR}")
