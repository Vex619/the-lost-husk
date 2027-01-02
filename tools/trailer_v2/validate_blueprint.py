#!/usr/bin/env python3
"""Strict verification gate for tools/trailer_v2/director_blueprint.json.

Verifies:
  1. 60 FPS exact frame math, total duration (90-100s), and 24-28 shot count.
  2. Zero overlapping or gapped frames/timestamps across all shots & acts.
  3. Every referenced room .tscn, spawn marker, and audio .wav stem exists on disk.
  4. Every audio cue timestamp aligns with shot.start_sec + local_frame / fps.
  5. Complete schema & feature coverage (X-Dim passive/hostile, light trails,
     4 forms, 4 biomes, 4 bosses, cyan parry, wing-sever, portal escape, coda).
"""

from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BLUEPRINT_PATH = ROOT / "tools" / "trailer_v2" / "director_blueprint.json"


def fail(errors: list[str], msg: str) -> None:
    errors.append(msg)


def main() -> int:
    errors: list[str] = []
    if not BLUEPRINT_PATH.is_file():
        print(f"FAIL: missing {BLUEPRINT_PATH}")
        return 1

    with BLUEPRINT_PATH.open("r", encoding="utf-8") as fh:
        bp = json.load(fh)

    fps = int(bp.get("fps", 0))
    total_frames = int(bp.get("total_frames", 0))
    total_sec = float(bp.get("total_duration_sec", 0.0))
    shots = bp.get("shots", [])

    if fps != 60:
        fail(errors, f"fps must be 60, got {fps}")
    if not (24 <= len(shots) <= 28):
        fail(errors, f"shot count must be 24..28, got {len(shots)}")
    if abs(total_frames / max(fps, 1) - total_sec) > 1e-6:
        fail(errors, f"total_frames/fps ({total_frames / fps}) != total_duration_sec ({total_sec})")
    if not (90.0 <= total_sec <= 100.0):
        fail(errors, f"total_duration_sec {total_sec} outside 90..100s")

    # Tempo map checks
    tmap = bp.get("tempo_map", {})
    bpm = float(tmap.get("base_bpm", 0.0))
    fpb = int(tmap.get("frames_per_bar", 0))
    if bpm <= 0 or fpb != int(round((60.0 / bpm) * 4.0 * fps)):
        fail(errors, f"frames_per_bar {fpb} inconsistent with BPM {bpm} at {fps} fps")

    # Shot-by-shot contiguity, schema, room/spawn, and audio checks
    seen_ids: set[str] = set()
    cursor_frame = 0
    sum_keep = 0
    act_frames: dict[int, int] = {1: 0, 2: 0, 3: 0, 4: 0}
    audio_stems_checked: set[str] = set()
    room_scenes_checked: set[str] = set()
    total_cues = 0

    req_gs_keys = {"light", "xdim", "hearts", "form", "abilities", "pebbles", "flags"}
    req_shot_keys = {
        "id", "act", "room", "spawn", "pos", "game_state", "keep_frames",
        "hud_mode", "choreography", "cut_in_motion_vector",
        "cut_out_motion_vector", "audio_cues",
    }

    for idx, s in enumerate(shots, start=1):
        sid = s.get("id", f"<missing_id_{idx}>")
        if sid in seen_ids:
            fail(errors, f"duplicate shot id: {sid}")
        seen_ids.add(sid)

        missing = req_shot_keys - set(s.keys())
        if missing:
            fail(errors, f"{sid}: missing keys {sorted(missing)}")

        gs = s.get("game_state", {})
        missing_gs = req_gs_keys - set(gs.keys())
        if missing_gs:
            fail(errors, f"{sid}: missing game_state keys {sorted(missing_gs)}")

        hud_mode = s.get("hud_mode")
        if hud_mode not in ("hidden", "diegetic_visible"):
            fail(errors, f"{sid}: invalid hud_mode '{hud_mode}'")

        sf = int(s["start_frame"])
        ef = int(s["end_frame"])
        kf = int(s["keep_frames"])
        ss = float(s["start_sec"])
        es = float(s["end_sec"])
        ds = float(s["duration_sec"])

        if sf != cursor_frame:
            fail(errors, f"{sid}: start_frame {sf} != expected {cursor_frame} (gap or overlap)")
        if ef - sf != kf or kf <= 0:
            fail(errors, f"{sid}: end_frame-start_frame ({ef - sf}) != keep_frames ({kf})")
        if abs(sf / fps - ss) > 1e-4 or abs(ef / fps - es) > 1e-4 or abs(kf / fps - ds) > 1e-4:
            fail(errors, f"{sid}: sec timing mismatch ({ss}..{es}, dur={ds}) vs frames ({sf}..{ef})")
        cursor_frame = ef
        sum_keep += kf

        act_num = int(s["act"])
        if act_num not in act_frames:
            fail(errors, f"{sid}: invalid act {act_num}")
        else:
            act_frames[act_num] += kf

        # Room + spawn existence
        if s.get("kind") == "room":
            room_code = s.get("room")
            room_scene = s.get("room_scene") or f"scenes/rooms/ch01/{room_code}.tscn"
            room_path = ROOT / room_scene
            if not room_path.is_file():
                fail(errors, f"{sid}: missing room scene {room_scene}")
            else:
                room_scenes_checked.add(room_scene)
                txt = room_path.read_text(encoding="utf-8")
                spawn_name = s.get("spawn")
                if not spawn_name or f'name="{spawn_name}"' not in txt:
                    fail(errors, f"{sid}: spawn '{spawn_name}' not found in {room_scene}")
            pos = s.get("pos")
            if not (isinstance(pos, list) and len(pos) == 2):
                fail(errors, f"{sid}: room shot must define 2-element pos")

        # Audio cue existence & timestamp alignment
        cues = s.get("audio_cues", [])
        if not cues:
            fail(errors, f"{sid}: must have at least one audio cue anchor")
        for c in cues:
            total_cues += 1
            stem = c.get("stem", "")
            stem_path = ROOT / stem
            if not stem_path.is_file() or stem_path.stat().st_size == 0:
                fail(errors, f"{sid}: missing or empty audio stem {stem}")
            else:
                audio_stems_checked.add(stem)
            lf = int(c.get("local_frame", -1))
            gsec = float(c.get("global_sec", -1.0))
            expected_gsec = ss + (lf / fps)
            if lf < 0 or lf >= kf:
                fail(errors, f"{sid}: audio cue local_frame {lf} outside 0..{kf - 1}")
            if abs(gsec - expected_gsec) > 0.002:
                fail(errors, f"{sid}: audio cue global_sec {gsec:.3f} != expected {expected_gsec:.3f}")
            if not (0.0 <= gsec <= total_sec):
                fail(errors, f"{sid}: audio cue global_sec {gsec} outside 0..{total_sec}")

    if sum_keep != total_frames:
        fail(errors, f"sum(keep_frames)={sum_keep} != total_frames={total_frames}")
    if cursor_frame != total_frames:
        fail(errors, f"final cursor_frame={cursor_frame} != total_frames={total_frames}")

    # Verify acts match tempo_map.acts
    for a in tmap.get("acts", []):
        anum = int(a["act"])
        expected_dur = int(a["duration_frames"])
        if act_frames.get(anum, -1) != expected_dur:
            fail(errors, f"Act {anum} shot sum {act_frames.get(anum)} != tempo_map {expected_dur}")

    # Verify feature coverage manifest references real shot IDs + mandatory pillars
    cov = bp.get("feature_coverage_manifest", {})
    by_id = {s["id"]: s for s in shots}

    def check_ids(label: str, id_list: list[str]) -> None:
        if not id_list:
            fail(errors, f"coverage '{label}' is empty")
        for sid in id_list:
            if sid not in by_id:
                fail(errors, f"coverage '{label}' references unknown shot '{sid}'")

    for key in [
        "xdim_passive_monochrome",
        "xdim_zero_light_collapse",
        "xdim_light_trails",
        "xdim_ecology_counterplay",
        "xdim_portal_escape",
        "cyan_parry",
        "wing_sever_hitstop",
        "dread_coda",
    ]:
        check_ids(key, cov.get(key, []))

    for group_name, req_subkeys in [
        ("forms", ["roach", "bat", "mole", "rat"]),
        ("biomes", ["black_lake", "rot_forest", "black_ice_rift", "blood_moon"]),
        ("bosses", ["sluice_matriarch", "rat_king", "unlit_choir", "hollow_shoebill"]),
    ]:
        sub = cov.get(group_name, {})
        for rk in req_subkeys:
            check_ids(f"{group_name}.{rk}", sub.get(rk, []))

    # Deep semantic assertions on key beats
    if not any(
        s["hud_mode"] == "diegetic_visible" and s["game_state"]["xdim"] == 1
        for s in shots
    ):
        fail(errors, "missing Zero-Light collapse shot with hud_mode='diegetic_visible' and xdim=1")

    all_stems = {c["stem"] for s in shots for c in s.get("audio_cues", [])}
    for req_stem in [
        "assets/audio/ch01/xdim/short_silence.wav",
        "assets/audio/ch01/xdim/dry_click.wav",
        "assets/audio/ch01/xdim/death_rattle.wav",
        "assets/audio/ch01/foley/parry_clang_impact.wav",
        "assets/audio/ch01/foley/shoebill_wing_sever.wav",
    ]:
        if req_stem not in all_stems:
            fail(errors, f"required canonical cue stem not used in blueprint: {req_stem}")

    if bp.get("voiceover_policy", {}).get("max_pa_lines", 99) > 1:
        fail(errors, "voiceover_policy violates Silksong-tier rule (max 1 PA line or 0)")

    if errors:
        print(f"BLUEPRINT_VALIDATION_FAIL ({len(errors)} errors):")
        for e in errors:
            print(f"  - {e}")
        return 1

    print(
        "BLUEPRINT_VALIDATION_PASS "
        f"shots={len(shots)} total_frames={sum_keep} duration={sum_keep / fps:.3f}s "
        f"fps={fps} acts={act_frames} "
        f"verified_rooms={len(room_scenes_checked)} "
        f"verified_audio_stems={len(audio_stems_checked)} "
        f"audio_cues={total_cues} overlaps=0 gaps=0"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
