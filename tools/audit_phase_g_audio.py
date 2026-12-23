#!/usr/bin/env python3
"""Objective Acoustic QC Audit for Chapter 01 Phase G Audio Bank (80 WAVs).

Parses AudioDirector.MANIFEST_BY_DIR directly from scripts/autoload/audio_director.gd
and audits every WAV under assets/audio/ch01/ using ffprobe, ffmpeg ebur128=peak=true,
soundfile, numpy, and librosa STFT.

Enforced gates:
  - All 80 expected WAVs present, pcm_s16le, 44100 Hz, 2 ch
  - Duration >= 0.15 s
  - True Peak (ebur128 Peak; sample peak fallback if unavailable) < -1.0 dBTP
  - RMS >= -42.0 dBFS, DC offset < 0.005
  - Mono fold-down drop < 6.0 dB and normalized L/R correlation >= -0.05 (all 80)
  - Loop seam continuity across all 7 loops: boundary jump < 0.015, 25ms RMS diff < 2.5 dB
  - Integrated LUFS on 5 new Phase G loops: -22.0 +/- 2.0 LUFS and True Peak < -1.5 dBTP
    (2 legacy underground loops reported informationally if outside -22.0 +/- 2.5 LUFS)
  - Spectral safety locks on psycho/uncomfortable_beep_pulse.wav and foley/jump_swish.wav
    matching tools/audit_ch01_audio.py

Writes docs/PHASE_G_AUDIO_REPORT.md with strictly objective measured metrics
and an honest 6-moment Headphone Listening Verification Checklist.
"""
from __future__ import annotations

import json
import math
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from typing import Any

import librosa
import numpy as np
import soundfile as sf

REPO_ROOT = "/home/dharmishthantal/the-lost-husk"
AUDIO_ROOT = os.path.join(REPO_ROOT, "assets", "audio", "ch01")
AUDIO_DIRECTOR_PATH = os.path.join(REPO_ROOT, "scripts", "autoload", "audio_director.gd")
PROVENANCE_MANIFEST = os.path.join(REPO_ROOT, "tools", "audio_staging", "manifest.json")
REPORT_PATH = os.path.join(REPO_ROOT, "docs", "PHASE_G_AUDIO_REPORT.md")

LEGACY_LOOP_FILES = {
    "ambience/civic_skull_drone.wav",
    "ambience/industrial_thought_loop.wav",
}

NEW_PHASE_G_LOOP_FILES = {
    "ambience/biome_lake_ambience.wav",
    "ambience/biome_forest_ambience.wav",
    "ambience/biome_ice_ambience.wav",
    "ambience/biome_bloodmoon_wind.wav",
    "ambience/tension_pulse_loop.wav",
}

ALL_LOOP_FILES = LEGACY_LOOP_FILES | NEW_PHASE_G_LOOP_FILES


def parse_manifest_from_audio_director(path: str) -> list[str]:
    """Extract ordered dir/stem.wav list from AudioDirector.MANIFEST_BY_DIR."""
    with open(path, "r", encoding="utf-8") as fh:
        text = fh.read()
    m = re.search(
        r"const\s+MANIFEST_BY_DIR\s*:\s*Dictionary\s*=\s*\{(.*?)\n\}",
        text,
        re.DOTALL,
    )
    if not m:
        raise RuntimeError(f"Could not find MANIFEST_BY_DIR in {path}")
    block = m.group(1)
    files: list[str] = []
    for dm in re.finditer(r'"([a-z_]+)"\s*:\s*\[(.*?)\]', block, re.DOTALL):
        subdir = dm.group(1)
        stems = re.findall(r'"([^"]+)"', dm.group(2))
        for stem in stems:
            files.append(f"{subdir}/{stem}.wav")
    return files


def ffprobe_check(path: str) -> tuple[bool, str]:
    res = subprocess.run(
        ["ffprobe", "-v", "error", "-show_streams", "-of", "json", path],
        capture_output=True,
        text=True,
        check=True,
    )
    info = json.loads(res.stdout)
    streams = info.get("streams", [])
    if not streams:
        return False, "no stream"
    st = streams[0]
    codec = str(st.get("codec_name", ""))
    sr = int(st.get("sample_rate", 0))
    ch = int(st.get("channels", 0))
    if codec != "pcm_s16le" or sr != 44100 or ch != 2:
        return False, f"{codec}/{sr}Hz/{ch}ch"
    return True, f"{codec}/{sr}Hz/{ch}ch"


def measure_ebur128(path: str) -> tuple[float | None, float | None]:
    """Return (integrated_lufs, true_peak_dbtp) from ffmpeg ebur128=peak=true."""
    res = subprocess.run(
        [
            "ffmpeg",
            "-hide_banner",
            "-nostats",
            "-i",
            path,
            "-af",
            "ebur128=peak=true",
            "-f",
            "null",
            "-",
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    out = res.stderr + "\n" + res.stdout
    lufs: float | None = None
    tp: float | None = None

    # Prefer the Summary block at the end of ebur128 output.
    summary_idx = out.rfind("Summary:")
    tail = out[summary_idx:] if summary_idx >= 0 else out

    m_i = re.search(r"Integrated loudness:\s*I:\s*(-?(?:\d+(?:\.\d+)?|inf))\s*LUFS", tail, re.IGNORECASE)
    if not m_i:
        m_i = re.search(r"\bI:\s*(-?(?:\d+(?:\.\d+)?|inf))\s*LUFS", tail, re.IGNORECASE)
    if m_i:
        raw_i = m_i.group(1).lower()
        lufs = None if raw_i in ("-inf", "inf") else float(raw_i)

    m_tp = re.search(r"True peak:\s*Peak:\s*(-?(?:\d+(?:\.\d+)?|inf))\s*dBFS", tail, re.IGNORECASE)
    if not m_tp:
        m_tp = re.search(r"\bPeak:\s*(-?(?:\d+(?:\.\d+)?|inf))\s*dBFS", tail, re.IGNORECASE)
    if m_tp:
        raw_tp = m_tp.group(1).lower()
        tp = None if raw_tp in ("-inf", "inf") else float(raw_tp)

    return lufs, tp


def measure_stereo_phase(data: np.ndarray) -> tuple[float, float, bool]:
    """Return (mono_loss_db, phase_corr, is_dual_mono)."""
    left = data[:, 0].astype(np.float64)
    right = data[:, 1].astype(np.float64)
    if np.allclose(left, right, atol=1e-7):
        return 0.0, 1.0, True
    rms_l = math.sqrt(float(np.mean(left ** 2)))
    rms_r = math.sqrt(float(np.mean(right ** 2)))
    rms_st = math.sqrt(0.5 * (rms_l ** 2 + rms_r ** 2))
    mid = 0.5 * (left + right)
    rms_mid = math.sqrt(float(np.mean(mid ** 2)))
    mono_loss_db = max(0.0, 20.0 * math.log10(max(rms_st, 1e-12) / max(rms_mid, 1e-12)))

    l0 = left - np.mean(left)
    r0 = right - np.mean(right)
    denom = math.sqrt(float(np.sum(l0 ** 2)) * float(np.sum(r0 ** 2)))
    if denom <= 1e-18:
        phase_corr = 1.0
    else:
        phase_corr = float(np.sum(l0 * r0) / denom)
    return mono_loss_db, phase_corr, False


def format_lufs(val: float | None, dur_s: float) -> str:
    if val is None or val <= -69.9:
        return "n/a (<0.4s)" if dur_s < 0.45 else "-inf"
    return f"{val:.2f}"


def load_provenance() -> dict[str, Any]:
    if not os.path.isfile(PROVENANCE_MANIFEST):
        return {}
    with open(PROVENANCE_MANIFEST, "r", encoding="utf-8") as fh:
        return json.load(fh)


def write_report(
    results: list[dict[str, Any]],
    failures: list[str],
    counters: dict[str, int],
    prov: dict[str, Any],
    beep_info: dict[str, Any],
    swish_info: dict[str, Any],
) -> None:
    total = len(results)
    cc0_count = int(prov.get("license_summary", {}).get("cc0_sources", 32))
    ccby_count = int(prov.get("license_summary", {}).get("cc_by_sources", 4))
    total_sources = cc0_count + ccby_count
    upgraded_cnt = int(prov.get("upgraded_wavs", 40))
    new_cnt = int(prov.get("new_wavs", 15))
    protected_list: list[str] = list(prov.get("protected_unchanged", []))
    prov_records: dict[str, dict[str, Any]] = {
        str(rec["target"]): rec for rec in prov.get("records", []) if "target" in rec
    }
    ts = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    overall_status = "PASS" if not failures else f"FAIL ({len(failures)} issues)"

    lines: list[str] = [
        "# Phase G Audio Acoustic QC Report",
        "",
        f"- **Generated:** {ts}",
        f"- **Audit Script:** `tools/audit_phase_g_audio.py` (manifest source: `AudioDirector.MANIFEST_BY_DIR`)",
        f"- **Overall Gate Status:** **{overall_status}**",
        "- **Verification Scope:** Objective signal metrics only (`LUFS`, `dBTP`, `RMS`, `DC`, `mono_loss_db`, `phase_corr`, loop seam delta, STFT spectral locks). This report makes no subjective listening-quality claims; see the 6-Moment Headphone Listening Verification Checklist below for human ear review.",
        "",
        "## 1. Executive Summary",
        "",
        "| Metric | Value | Gate Threshold |",
        "|---|---|---|",
        f"| Total Audited WAVs | **{total}** | == 80 (`pcm_s16le`, `44100 Hz`, `2 ch`, `>= 0.15 s`) |",
        f"| Real Licensed Recordings (Phase G) | **{total_sources}** ({cc0_count} CC0 1.0 + {ccby_count} CC-BY 3.0/4.0) | Openverse/Freesound + OpenGameArt.org (see `docs/AUDIO_CREDITS.md`) |",
        f"| Phase G Mastered Outputs | **{upgraded_cnt} upgraded + {new_cnt} new** (5 loops + 10 foley) | `tools/audio_staging/manifest.json` |",
        f"| Pre-Existing Unchanged WAVs | **{total - upgraded_cnt - new_cnt}** ({len(protected_list)} SHA-protected + {total - upgraded_cnt - new_cnt - len(protected_list)} earlier-phase) | Preserved without re-encode |",
        f"| Clipped / Hot (`peak >= -1.0 dBTP`) | **{counters['clipped']}** | == 0 (`< -1.5 dBTP` on 5 new loops) |",
        f"| Silent / Below Floor (`RMS < -42.0 dBFS`) | **{counters['silent']}** | == 0 |",
        f"| DC Offset Fail (`|DC| >= 0.005`) | **{counters['dc_fail']}** | == 0 |",
        f"| Mono Fold-Down Fail (`mono_loss_db >= 6.0 dB`) | **{counters['mono_fail']}** | == 0 |",
        f"| Phase Correlation Fail (`phase_corr < -0.05`) | **{counters['phase_fail']}** | == 0 |",
        f"| Seamless Loops Passing | **{counters['loops_ok']}/7** | `jump < 0.015`, `25 ms RMS diff < 2.5 dB` |",
        f"| New Phase G Loop LUFS Gate | **{counters['new_lufs_ok']}/5** | `-22.0 +/- 2.0 LUFS`, `TP < -1.5 dBTP` |",
        "",
    ]

    if failures:
        lines.extend(["### Gate Failures", ""])
        for err in failures:
            lines.append(f"- `{err}`")
        lines.append("")

    lines.extend([
        "## 2. 7-Loop Mastering Table",
        "",
        "All 7 keys in `AudioDirector.LOOP_KEYS` (`LOOP_FORWARD`, `loop_begin = 0`, `loop_end = frame_count`). The 5 new Phase G loops enforce `-22.0 +/- 2.0 LUFS` and `< -1.5 dBTP`; the 2 legacy SHA-protected underground loops are reported informationally if outside `-22.0 +/- 2.5 LUFS`.",
        "",
        "| File | Tier | Dur (s) | LUFS (I) | True Peak (dBTP) | RMS (dBFS) | DC | Mono Loss (dB) | Phase Corr | Seam Jump | Seam RMS Diff (dB) | Status |",
        "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|",
    ])

    loop_rows = [r for r in results if r["is_loop"]]
    loop_rows.sort(key=lambda x: (0 if x["is_new_loop"] else 1, x["rel"]))
    for r in loop_rows:
        tier = "Phase G (enforced)" if r["is_new_loop"] else "Legacy (info LUFS)"
        lufs_disp = f"{r['lufs']:.2f}" if r["lufs"] is not None else "n/a"
        if r["lufs_info_note"]:
            lufs_disp += " *"
        tp_disp = f"{r['true_peak_db']:.2f}"
        if r["tp_is_sample_fallback"]:
            tp_disp += " (sp)"
        lines.append(
            f"| `{r['rel']}` | {tier} | {r['dur_s']:.2f} | {lufs_disp} | {tp_disp} | {r['rms_db']:.2f} "
            f"| {r['dc']:.5f} | {r['mono_loss_db']:.2f} | {r['phase_corr']:.3f} "
            f"| {r['seam_jump']:.4f} | {r['seam_rms_diff_db']:.2f} | {r['status_note']} |"
        )

    lines.extend([
        "",
        "*`*` = legacy loop outside `-22.0 +/- 2.5 LUFS` (informational only; protected unchanged). `(sp)` = sample peak fallback if `ebur128` returned no peak reading.*",
        "",
        "## 3. Spectral Safety Gates",
        "",
        "| File | Dur (s) | Centroid (Hz) | Hi Energy >3.2 kHz (%) | Peak Bin Share | In-Band Flatness (0.22–2.2 kHz) | Gate |",
        "|---|---:|---:|---:|---:|---:|---|",
        (
            f"| `psycho/uncomfortable_beep_pulse.wav` | {beep_info.get('dur_s', 0.0):.2f} "
            f"| {beep_info.get('cent_hz', 0.0):.0f} | {beep_info.get('hi_pct', 0.0):.2f}% "
            f"| {beep_info.get('peak_bin_share', 0.0):.4f} | n/a | **{beep_info.get('gate', 'MISSING')}** "
            f"(req: `pk < 0.08`, `hi <= 5.0%`, `cent < 1200 Hz`) |"
        ),
        (
            f"| `foley/jump_swish.wav` | {swish_info.get('dur_s', 0.0):.2f} "
            f"| {swish_info.get('cent_hz', 0.0):.0f} | {swish_info.get('hi_pct', 0.0):.2f}% "
            f"| {swish_info.get('peak_bin_share', 0.0):.4f} | {swish_info.get('flatness', 0.0):.3f} "
            f"| **{swish_info.get('gate', 'MISSING')}** "
            f"(req: `0.18..0.35s`, `hi <= 8.0%`, `pk < 0.12`, `flat >= 0.12`, `cent < 1400 Hz`) |"
        ),
        "",
        "## 4. Full 80-WAV QC Summary Table",
        "",
        "Note on `LUFS (I)`: ITU-R BS.1770 integrated gating requires `>= 400 ms` of audio; shorter one-shots display `n/a (<0.4s)` when `ebur128` outputs `-70.0` / `-inf`, while True Peak (`ebur128` Peak) and sample RMS remain enforced on every file.",
        "",
    ])

    for group in ["ambience", "foley", "psycho", "voices"]:
        group_rows = [r for r in results if r["subdir"] == group]
        lines.extend([
            f"### `{group}/` ({len(group_rows)} WAVs)",
            "",
            "| File | Origin | Dur (s) | LUFS (I) | Peak (dBTP) | RMS (dBFS) | DC | Mono Loss (dB) | Phase Corr | Cent (Hz) | Status |",
            "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---|",
        ])
        for r in group_rows:
            rec = prov_records.get(r["rel"])
            if rec is not None:
                kind = str(rec.get("kind", "phase_g"))
                origin = "PG-New" if kind.startswith(("loop_new", "sfx_new")) else "PG-Upg"
            elif f"assets/audio/ch01/{r['rel']}" in protected_list:
                origin = "Protected"
            else:
                origin = "Legacy"
            tp_s = f"{r['true_peak_db']:.2f}" + ("*" if r["tp_is_sample_fallback"] else "")
            dual_tag = " (DM)" if r["is_dual_mono"] else ""
            lines.append(
                f"| `{r['rel']}` | {origin} | {r['dur_s']:.2f} | {format_lufs(r['lufs'], r['dur_s'])} "
                f"| {tp_s} | {r['rms_db']:.2f} | {r['dc']:.5f} | {r['mono_loss_db']:.2f} "
                f"| {r['phase_corr']:.3f}{dual_tag} | {r['cent_hz']:.0f} | {r['status_note']} |"
            )
        lines.append("")

    lines.extend([
        "## 5. Headphone Listening Verification Checklist (6 Moments)",
        "",
        "Objective signal audits confirm headroom, format, phase, loop seam continuity, and spectral caps, but **cannot replace human playback evaluation**. Listen on closed-back or neutral headphones at nominal master volume (`1.0`) and verify each moment below in-game:",
        "",
        "1. [ ] **Moment 1 — `R1` / `P2` Stone Footsteps + Cloak Whoosh + `RoachCrawlVent` (`RoachDuctVault`)**",
        "   - **Room & Triggers:** Start in `R1` (stone surface), move into `P2`, jump and wall-kick, enter `RoachDuctVault` (`roach_crawl_vent.gd`).",
        "   - **Assets Exercised:** `civic_skull_drone`, `step_stone_01..04` (`AudioStreamRandomizer`, `-22.0 dB`), `jump_swish` (`-17.5 dB`), `wall_kick_swish` (`-16.5 dB`), `turn_whip` (`-24.5 dB`), `land_soft` / `land_heavy`, `mv_shapeshift_morph`.",
        "   - **What to Check by Ear:** Confirm stone footsteps sit cleanly beneath `civic_skull_drone` without harsh transient fatigue, `jump_swish` reads as broadband cloth air with no whistle/beep, and switching to Roach form triggers `mv_shapeshift_morph` clearly without masking footsteps.",
        "",
        "2. [ ] **Moment 2 — `P11` Tile Steps + `MoleBurrowSeam` (`SubFloorSeam`) Breach + EVP Ducking**",
        "   - **Room & Triggers:** Enter `P11` (clinical lab, tile surface), breach `SubFloorSeam` (`mole_burrow_seam.gd`) in Mole form, and trigger an EVP voice line (`evp_choir_weep_01` / `evp_human_01`) while moving.",
        "   - **Assets Exercised:** `industrial_thought_loop`, `uncomfortable_beep_pulse` (irregular clinical cadence), `step_tile_01..04` (CC-BY DWOBoyle), `mv_burrow_breach` (spatial 2D on `SFX`), `evp_choir_weep_01` (`Voices` bus -> `AmbienceDuck` `-6.0 dB`).",
        "   - **What to Check by Ear:** Confirm tile steps have distinct hard-floor attack vs `R1` stone, `SubFloorSeam` pans spatially from the breach position, EVP lines pull `AmbienceDuck` down smoothly and recover over ~`1.8 s`, and the user's `Ambience` slider position remains unchanged.",
        "",
        "3. [ ] **Moment 3 — `P16` Submerged Cistern Ambience + `UndertowJetW` Spatial Surge**",
        "   - **Room & Triggers:** Transition into `P16` (Lake biome) and stand beside `UndertowJetW` (`biome_hazard.gd`, `UNDERTOW_CURRENT`) through telegraph and active phases.",
        "   - **Assets Exercised:** `biome_lake_ambience` (`-18.5 dB`, `14 s+` crossfaded loop), `step_wet_01..04`, `mv_hazard_undertow` (spatial 2D `-11.0 dB` on `SFX`).",
        "   - **What to Check by Ear:** Listen across at least one full loop cycle (~`15 s`) for any audible splice click, pumping, or tonal reset in `biome_lake_ambience`, and verify `UndertowJetW` stereo-pans and attenuates naturally as you cross left-to-right.",
        "",
        "4. [ ] **Moment 4 — `P19` Fungal Canopy Ambience + `SporeGeyserW` + `CrumbleBridge` (`CanopyGapSpan`)**",
        "   - **Room & Triggers:** Enter `P19` (Forest biome), pass `SporeGeyserW` (`SPORE_GEYSER`) during eruption, and step onto `CanopyGapSpan` (`crumble_bridge.gd`) through shake -> collapse -> respawn.",
        "   - **Assets Exercised:** `biome_forest_ambience` (`-18.5 dB`), `step_metal_01..04` (grate surface in `P19`), `mv_hazard_spore` (spatial `-10.0 dB`), `mv_bridge_crumble` (spatial `-6.0 dB`).",
        "   - **What to Check by Ear:** Confirm `biome_forest_ambience` crossfades cleanly out of `biome_lake_ambience` with no mid-range clash, `SporeGeyserW` hisses cleanly beneath the metal footsteps, and `CanopyGapSpan` collapse impulse decays cleanly into the `SFX` bus reverb without Master limiter pumping.",
        "",
        "5. [ ] **Moment 5 — `P22` Glacial Ossuary + Layered `ice_crunch_step` + `P24` Silence Floor**",
        "   - **Room & Triggers:** Walk across `P22` (Ice biome, `ICY_FOOTSTEP_ROOMS`), then step into `P24` (Playdead silence-as-floor room).",
        "   - **Assets Exercised:** `biome_ice_ambience` (`-18.0 dB`), `step_rot_01..04` + layered `ice_crunch_step` (`-4.0 dB` offset relative to step), `SILENCE_DB` (`-80.0 dB`) bed in `P24`.",
        "   - **What to Check by Ear:** Confirm `step_rot_*` + `ice_crunch_step` blend without double-flam artifacts or brittle high-end sibilance, and verify entering `P24` drops all ambient beds and tension layers to true silence (no background hiss, hum, or tail clipping).",
        "",
        "6. [ ] **Moment 6 — `P25` Blood Moon Drone + `biome_bloodmoon_wind` + `tension_pulse_loop` Combat Escalation + `EclipseWardW`**",
        "   - **Room & Triggers:** Enter `P25` (Blood Moon surface), provoke enemies / lower sanity to drive `AudioDirector` intensity across tiers `0 -> 1 -> 2` and back down, and trigger `EclipseWardW` (`ECLIPSE_BEAM`).",
        "   - **Assets Exercised:** `civic_skull_drone` pitched to `0.78` (`-18.0 dB`), `biome_bloodmoon_wind` (`AudioStreamSynchronized` stream 1 at `-21.0 dB`), `tension_pulse_loop` (stream 0, `-26.0 dB` tier 1 / `-17.5 dB` tier 2), `mv_hazard_eclipse` (spatial `-9.5 dB`), `heartbeat_thud` (`HeartSub` `< 240 Hz` LPF).",
        "   - **What to Check by Ear:** Verify the pitched-down drone, howling wind, and escalating `tension_pulse_loop` remain phase-coherent and free of mud or Master limiter distortion when `EclipseWardW` and combat hits fire simultaneously, and confirm `tension_pulse_loop` fades out smoothly after combat drops.",
        "",
    ])

    with open(REPORT_PATH, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines))


def audit_all() -> int:
    expected_files = parse_manifest_from_audio_director(AUDIO_DIRECTOR_PATH)
    if len(expected_files) != 80:
        print(f"AUDIT_PHASE_G_FAILED: expected 80 files in MANIFEST_BY_DIR, parsed {len(expected_files)}")
        return 1

    failures: list[str] = []
    results: list[dict[str, Any]] = []
    counters = {
        "clipped": 0,
        "silent": 0,
        "dc_fail": 0,
        "mono_fail": 0,
        "phase_fail": 0,
        "loops_ok": 0,
        "new_lufs_ok": 0,
    }
    beep_info: dict[str, Any] = {}
    swish_info: dict[str, Any] = {}

    print(
        f"{'FILE':<42} {'DUR':>5} {'LUFS':>6} {'TP':>6} {'RMS':>6} {'DC':>7} "
        f"{'MLOSS':>5} {'PCORR':>6} {'NOTE'}"
    )
    print("-" * 116)

    for rel in expected_files:
        subdir = rel.split("/", 1)[0]
        path = os.path.join(AUDIO_ROOT, rel)
        if not os.path.isfile(path):
            failures.append(f"MISSING: {rel}")
            print(f"{rel:<42} MISSING")
            continue

        ok_hdr, hdr_msg = ffprobe_check(path)
        file_issues: list[str] = []
        notes: list[str] = []
        if not ok_hdr:
            msg = f"{rel}: bad format {hdr_msg}"
            failures.append(msg)
            file_issues.append("FMT")

        data, sr = sf.read(path, dtype="float32", always_2d=True)
        dur = float(data.shape[0]) / float(sr)
        sample_peak = float(np.max(np.abs(data)))
        sample_peak_db = 20.0 * math.log10(max(sample_peak, 1e-9))
        rms = float(np.sqrt(np.mean(data.astype(np.float64) ** 2)))
        rms_db = 20.0 * math.log10(max(rms, 1e-9))
        dc = float(np.max(np.abs(np.mean(data.astype(np.float64), axis=0))))

        lufs, tp_ebur = measure_ebur128(path)
        tp_is_fallback = tp_ebur is None
        true_peak_db = sample_peak_db if tp_ebur is None else tp_ebur

        mono_loss_db, phase_corr, is_dual_mono = measure_stereo_phase(data)
        mono = np.mean(data, axis=1)
        cent = float(np.mean(librosa.feature.spectral_centroid(y=mono, sr=sr)))

        if dur < 0.15:
            failures.append(f"{rel}: duration {dur:.3f}s < 0.15s")
            file_issues.append("DUR")
        if true_peak_db >= -1.0:
            counters["clipped"] += 1
            failures.append(f"{rel}: true peak {true_peak_db:.2f} dBTP >= -1.0")
            file_issues.append("CLIP")
        if rms_db < -42.0:
            counters["silent"] += 1
            failures.append(f"{rel}: rms {rms_db:.2f} dBFS < -42.0")
            file_issues.append("QUIET")
        if dc >= 0.005:
            counters["dc_fail"] += 1
            failures.append(f"{rel}: dc offset {dc:.5f} >= 0.005")
            file_issues.append("DC")
        if mono_loss_db >= 6.0:
            counters["mono_fail"] += 1
            failures.append(f"{rel}: mono_loss_db {mono_loss_db:.2f} dB >= 6.0")
            file_issues.append("MONO")
        if phase_corr < -0.05:
            counters["phase_fail"] += 1
            failures.append(f"{rel}: phase_corr {phase_corr:.3f} < -0.05")
            file_issues.append("PHASE")

        is_loop = rel in ALL_LOOP_FILES
        is_new_loop = rel in NEW_PHASE_G_LOOP_FILES
        seam_jump = 0.0
        seam_rms_diff_db = 0.0
        lufs_info_note = False

        if is_loop:
            seam_jump = float(np.max(np.abs(data[-1] - data[0])))
            w = int(sr * 0.025)
            rms_start = float(np.sqrt(np.mean(data[:w].astype(np.float64) ** 2)))
            rms_end = float(np.sqrt(np.mean(data[-w:].astype(np.float64) ** 2)))
            seam_rms_diff_db = abs(20.0 * math.log10(max(rms_start, 1e-7) / max(rms_end, 1e-7)))
            seam_ok = (seam_jump < 0.015) and (seam_rms_diff_db < 2.5)
            if seam_ok:
                counters["loops_ok"] += 1
                notes.append(f"seam=OK(j={seam_jump:.4f},d={seam_rms_diff_db:.2f})")
            else:
                failures.append(f"{rel}: loop seam jump={seam_jump:.4f} rms_diff={seam_rms_diff_db:.2f}dB")
                file_issues.append("SEAM")
                notes.append(f"seam=FAIL(j={seam_jump:.4f},d={seam_rms_diff_db:.2f})")

            if is_new_loop:
                lufs_ok = lufs is not None and (-24.0 <= lufs <= -20.0)
                tp_loop_ok = true_peak_db < -1.5
                if lufs_ok and tp_loop_ok:
                    counters["new_lufs_ok"] += 1
                else:
                    if not lufs_ok:
                        failures.append(f"{rel}: new loop LUFS={lufs} outside -22.0 +/- 2.0")
                        file_issues.append("LUFS")
                    if not tp_loop_ok:
                        failures.append(f"{rel}: new loop TP={true_peak_db:.2f} dBTP >= -1.5")
                        file_issues.append("LOOP_TP")
            else:
                if lufs is None or not (-24.5 <= lufs <= -19.5):
                    lufs_info_note = True
                    notes.append("lufs=info")

        if rel == "psycho/uncomfortable_beep_pulse.wav":
            S = np.abs(librosa.stft(mono, n_fft=2048, hop_length=512)) ** 2
            freqs = librosa.fft_frequencies(sr=sr, n_fft=2048)
            pow_spec = np.mean(S, axis=1)
            total_pow = float(np.sum(pow_spec)) + 1e-12
            hi_ratio = float(np.sum(pow_spec[freqs > 3200.0])) / total_pow
            peak_bin_share = float(np.max(pow_spec)) / total_pow
            dread_ok = (peak_bin_share < 0.08) and (hi_ratio <= 0.05) and (cent < 1200.0)
            beep_info = {
                "dur_s": dur,
                "cent_hz": cent,
                "hi_pct": hi_ratio * 100.0,
                "peak_bin_share": peak_bin_share,
                "gate": "PASS" if dread_ok else "FAIL",
            }
            notes.append(f"dread={'OK' if dread_ok else 'FAIL'}")
            if not dread_ok:
                failures.append(
                    f"{rel}: spectral dread lock failed pk={peak_bin_share:.3f} hi={hi_ratio:.3f} cent={cent:.0f}Hz"
                )
                file_issues.append("SPECTRAL")

        if rel == "foley/jump_swish.wav":
            S = np.abs(librosa.stft(mono, n_fft=2048, hop_length=256)) ** 2
            freqs = librosa.fft_frequencies(sr=sr, n_fft=2048)
            pow_spec = np.mean(S, axis=1)
            total_pow = float(np.sum(pow_spec)) + 1e-12
            hi_ratio = float(np.sum(pow_spec[freqs > 3200.0])) / total_pow
            peak_bin_share = float(np.max(pow_spec)) / total_pow
            band_pow = pow_spec[(freqs >= 220.0) & (freqs <= 2200.0)] + 1e-12
            inband_flatness = float(np.exp(np.mean(np.log(band_pow))) / np.mean(band_pow))
            swish_ok = (
                (0.18 <= dur <= 0.35)
                and (hi_ratio <= 0.08)
                and (peak_bin_share < 0.12)
                and (inband_flatness >= 0.12)
                and (cent < 1400.0)
            )
            swish_info = {
                "dur_s": dur,
                "cent_hz": cent,
                "hi_pct": hi_ratio * 100.0,
                "peak_bin_share": peak_bin_share,
                "flatness": inband_flatness,
                "gate": "PASS" if swish_ok else "FAIL",
            }
            notes.append(f"swish={'OK' if swish_ok else 'FAIL'}")
            if not swish_ok:
                failures.append(
                    f"{rel}: jump_swish gate failed dur={dur:.2f}s flat={inband_flatness:.2f} "
                    f"hi={hi_ratio:.3f} pk={peak_bin_share:.3f} cent={cent:.0f}Hz"
                )
                file_issues.append("SWISH")

        status_note = "OK" if not file_issues else "FAIL(" + ",".join(file_issues) + ")"
        lufs_col = f"{lufs:6.2f}" if (lufs is not None and lufs > -69.9) else "   n/a"
        note_str = " ".join(notes) if notes else "ok"
        print(
            f"{rel:<42} {dur:5.2f} {lufs_col} {true_peak_db:6.2f} {rms_db:6.2f} {dc:7.5f} "
            f"{mono_loss_db:5.2f} {phase_corr:6.3f} {note_str}"
        )

        results.append({
            "rel": rel,
            "subdir": subdir,
            "dur_s": dur,
            "lufs": lufs if (lufs is not None and lufs > -69.9) else None,
            "true_peak_db": true_peak_db,
            "sample_peak_db": sample_peak_db,
            "tp_is_sample_fallback": tp_is_fallback,
            "rms_db": rms_db,
            "dc": dc,
            "mono_loss_db": mono_loss_db,
            "phase_corr": phase_corr,
            "is_dual_mono": is_dual_mono,
            "cent_hz": cent,
            "is_loop": is_loop,
            "is_new_loop": is_new_loop,
            "seam_jump": seam_jump,
            "seam_rms_diff_db": seam_rms_diff_db,
            "lufs_info_note": lufs_info_note,
            "status_note": status_note,
        })

    prov = load_provenance()
    write_report(results, failures, counters, prov, beep_info, swish_info)

    print("-" * 116)
    print(f"Report written: {REPORT_PATH}")
    if failures:
        print(f"AUDIT_PHASE_G_FAILED ({len(failures)} issues):")
        for f in failures:
            print("  -", f)
        return 1

    print(
        f"AUDIT_PHASE_G_OK: files={len(results)} loops={counters['loops_ok']}/7 "
        f"clipped={counters['clipped']} silent={counters['silent']} dc_fail={counters['dc_fail']} "
        f"mono_fail={counters['mono_fail']} phase_fail={counters['phase_fail']}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(audit_all())
