# Phase G Audio Acoustic QC Report

- **Generated:** 2026-12-23 08:25 UTC
- **Audit Script:** `tools/audit_phase_g_audio.py` (manifest source: `AudioDirector.MANIFEST_BY_DIR`)
- **Overall Gate Status:** **PASS**
- **Verification Scope:** Objective signal metrics only (`LUFS`, `dBTP`, `RMS`, `DC`, `mono_loss_db`, `phase_corr`, loop seam delta, STFT spectral locks). This report makes no subjective listening-quality claims; see the 6-Moment Headphone Listening Verification Checklist below for human ear review.

## 1. Executive Summary

| Metric | Value | Gate Threshold |
|---|---|---|
| Total Audited WAVs | **80** | == 80 (`pcm_s16le`, `44100 Hz`, `2 ch`, `>= 0.15 s`) |
| Real Licensed Recordings (Phase G) | **36** (32 CC0 1.0 + 4 CC-BY 3.0/4.0) | Openverse/Freesound + OpenGameArt.org (see `docs/AUDIO_CREDITS.md`) |
| Phase G Mastered Outputs | **40 upgraded + 15 new** (5 loops + 10 foley) | `tools/audio_staging/manifest.json` |
| Pre-Existing Unchanged WAVs | **25** (3 SHA-protected + 22 earlier-phase) | Preserved without re-encode |
| Clipped / Hot (`peak >= -1.0 dBTP`) | **0** | == 0 (`< -1.5 dBTP` on 5 new loops) |
| Silent / Below Floor (`RMS < -42.0 dBFS`) | **0** | == 0 |
| DC Offset Fail (`|DC| >= 0.005`) | **0** | == 0 |
| Mono Fold-Down Fail (`mono_loss_db >= 6.0 dB`) | **0** | == 0 |
| Phase Correlation Fail (`phase_corr < -0.05`) | **0** | == 0 |
| Seamless Loops Passing | **7/7** | `jump < 0.015`, `25 ms RMS diff < 2.5 dB` |
| New Phase G Loop LUFS Gate | **5/5** | `-22.0 +/- 2.0 LUFS`, `TP < -1.5 dBTP` |

## 2. 7-Loop Mastering Table

All 7 keys in `AudioDirector.LOOP_KEYS` (`LOOP_FORWARD`, `loop_begin = 0`, `loop_end = frame_count`). The 5 new Phase G loops enforce `-22.0 +/- 2.0 LUFS` and `< -1.5 dBTP`; the 2 legacy SHA-protected underground loops are reported informationally if outside `-22.0 +/- 2.5 LUFS`.

| File | Tier | Dur (s) | LUFS (I) | True Peak (dBTP) | RMS (dBFS) | DC | Mono Loss (dB) | Phase Corr | Seam Jump | Seam RMS Diff (dB) | Status |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `ambience/biome_bloodmoon_wind.wav` | Phase G (enforced) | 15.53 | -22.00 | -9.90 | -25.09 | 0.00000 | 1.31 | 0.479 | 0.0039 | 0.02 | OK |
| `ambience/biome_forest_ambience.wav` | Phase G (enforced) | 15.92 | -22.00 | -7.90 | -25.21 | 0.00002 | 1.09 | 0.557 | 0.0000 | 1.47 | OK |
| `ambience/biome_ice_ambience.wav` | Phase G (enforced) | 14.00 | -22.00 | -9.00 | -24.47 | 0.00000 | 2.74 | 0.064 | 0.0065 | 0.61 | OK |
| `ambience/biome_lake_ambience.wav` | Phase G (enforced) | 14.00 | -22.00 | -11.90 | -25.05 | 0.00010 | 0.25 | 0.890 | 0.0000 | 1.00 | OK |
| `ambience/tension_pulse_loop.wav` | Phase G (enforced) | 14.00 | -22.00 | -10.50 | -22.58 | 0.00000 | 0.00 | 1.000 | 0.0051 | 1.31 | OK |
| `ambience/civic_skull_drone.wav` | Legacy (info LUFS) | 12.00 | -16.40 * | -4.20 | -14.75 | 0.00001 | 0.88 | 0.673 | 0.0000 | 0.39 | OK |
| `ambience/industrial_thought_loop.wav` | Legacy (info LUFS) | 14.00 | -14.40 * | -3.90 | -15.25 | 0.00005 | 1.23 | 0.520 | 0.0000 | 0.49 | OK |

*`*` = legacy loop outside `-22.0 +/- 2.5 LUFS` (informational only; protected unchanged). `(sp)` = sample peak fallback if `ebur128` returned no peak reading.*

## 3. Spectral Safety Gates

| File | Dur (s) | Centroid (Hz) | Hi Energy >3.2 kHz (%) | Peak Bin Share | In-Band Flatness (0.22–2.2 kHz) | Gate |
|---|---:|---:|---:|---:|---:|---|
| `psycho/uncomfortable_beep_pulse.wav` | 2.20 | 730 | 0.00% | 0.0522 | n/a | **PASS** (req: `pk < 0.08`, `hi <= 5.0%`, `cent < 1200 Hz`) |
| `foley/jump_swish.wav` | 0.31 | 1012 | 0.07% | 0.0582 | 0.336 | **PASS** (req: `0.18..0.35s`, `hi <= 8.0%`, `pk < 0.12`, `flat >= 0.12`, `cent < 1400 Hz`) |

## 4. Full 80-WAV QC Summary Table

Note on `LUFS (I)`: ITU-R BS.1770 integrated gating requires `>= 400 ms` of audio; shorter one-shots display `n/a (<0.4s)` when `ebur128` outputs `-70.0` / `-inf`, while True Peak (`ebur128` Peak) and sample RMS remain enforced on every file.

### `ambience/` (12 WAVs)

| File | Origin | Dur (s) | LUFS (I) | Peak (dBTP) | RMS (dBFS) | DC | Mono Loss (dB) | Phase Corr | Cent (Hz) | Status |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `ambience/civic_skull_drone.wav` | Protected | 12.00 | -16.40 | -4.20 | -14.75 | 0.00001 | 0.88 | 0.673 | 113 | OK |
| `ambience/industrial_thought_loop.wav` | Protected | 14.00 | -14.40 | -3.90 | -15.25 | 0.00005 | 1.23 | 0.520 | 234 | OK |
| `ambience/biome_lake_ambience.wav` | PG-New | 14.00 | -22.00 | -11.90 | -25.05 | 0.00010 | 0.25 | 0.890 | 1463 | OK |
| `ambience/biome_forest_ambience.wav` | PG-New | 15.92 | -22.00 | -7.90 | -25.21 | 0.00002 | 1.09 | 0.557 | 1646 | OK |
| `ambience/biome_ice_ambience.wav` | PG-New | 14.00 | -22.00 | -9.00 | -24.47 | 0.00000 | 2.74 | 0.064 | 799 | OK |
| `ambience/biome_bloodmoon_wind.wav` | PG-New | 15.53 | -22.00 | -9.90 | -25.09 | 0.00000 | 1.31 | 0.479 | 899 | OK |
| `ambience/tension_pulse_loop.wav` | PG-New | 14.00 | -22.00 | -10.50 | -22.58 | 0.00000 | 0.00 | 1.000 (DM) | 432 | OK |
| `ambience/creepy_ambi_groan_01.wav` | PG-Upg | 4.13 | -13.30 | -2.50 | -13.47 | 0.00002 | 0.00 | 1.000 (DM) | 333 | OK |
| `ambience/creepy_ambi_groan_02.wav` | PG-Upg | 4.67 | -13.50 | -2.50 | -15.87 | 0.00002 | 0.76 | 0.680 | 394 | OK |
| `ambience/cistern_bell.wav` | PG-Upg | 3.73 | -18.10 | -2.50 | -23.65 | 0.00002 | 0.00 | 1.000 (DM) | 802 | OK |
| `ambience/wet_drip_01.wav` | PG-Upg | 0.80 | -24.10 | -2.50 | -25.42 | 0.00002 | 0.39 | 0.830 | 3914 | OK |
| `ambience/wet_drip_02.wav` | PG-Upg | 0.85 | -30.40 | -2.50 | -31.67 | 0.00002 | 0.39 | 0.830 | 3723 | OK |

### `foley/` (55 WAVs)

| File | Origin | Dur (s) | LUFS (I) | Peak (dBTP) | RMS (dBFS) | DC | Mono Loss (dB) | Phase Corr | Cent (Hz) | Status |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `foley/step_stone_01.wav` | PG-Upg | 0.35 | n/a (<0.4s) | -2.50 | -23.65 | 0.00002 | 0.00 | 1.000 (DM) | 5085 | OK |
| `foley/step_stone_02.wav` | PG-Upg | 0.42 | -24.60 | -2.50 | -27.81 | 0.00002 | 0.00 | 1.000 (DM) | 4671 | OK |
| `foley/step_stone_03.wav` | PG-Upg | 0.21 | n/a (<0.4s) | -2.50 | -20.95 | 0.00002 | 0.00 | 1.000 (DM) | 3842 | OK |
| `foley/step_stone_04.wav` | PG-Upg | 0.22 | n/a (<0.4s) | -2.50 | -27.27 | 0.00002 | 0.00 | 1.000 (DM) | 4518 | OK |
| `foley/step_tile_01.wav` | PG-Upg | 0.21 | n/a (<0.4s) | -2.50 | -23.33 | 0.00002 | 0.00 | 1.000 (DM) | 1583 | OK |
| `foley/step_tile_02.wav` | PG-Upg | 0.26 | n/a (<0.4s) | -2.50 | -22.80 | 0.00002 | 0.00 | 1.000 (DM) | 1557 | OK |
| `foley/step_tile_03.wav` | PG-Upg | 0.33 | n/a (<0.4s) | -2.50 | -23.86 | 0.00002 | 0.00 | 1.000 (DM) | 2765 | OK |
| `foley/step_tile_04.wav` | PG-Upg | 0.24 | n/a (<0.4s) | -2.50 | -22.67 | 0.00002 | 0.00 | 1.000 (DM) | 2414 | OK |
| `foley/step_metal_01.wav` | PG-Upg | 0.29 | n/a (<0.4s) | -2.50 | -29.05 | 0.00001 | 0.00 | 1.000 | 2515 | OK |
| `foley/step_metal_02.wav` | PG-Upg | 0.27 | n/a (<0.4s) | -2.50 | -27.35 | 0.00001 | 0.00 | 1.000 | 3549 | OK |
| `foley/step_metal_03.wav` | PG-Upg | 0.27 | n/a (<0.4s) | -2.50 | -27.64 | 0.00002 | 0.00 | 1.000 | 2770 | OK |
| `foley/step_metal_04.wav` | PG-Upg | 0.26 | n/a (<0.4s) | -2.50 | -28.54 | 0.00002 | 0.00 | 1.000 | 2232 | OK |
| `foley/step_wet_01.wav` | PG-Upg | 0.25 | n/a (<0.4s) | -2.50 | -23.76 | 0.00002 | 0.00 | 1.000 (DM) | 4858 | OK |
| `foley/step_wet_02.wav` | PG-Upg | 0.36 | n/a (<0.4s) | -2.50 | -22.29 | 0.00002 | 0.00 | 1.000 (DM) | 4910 | OK |
| `foley/step_wet_03.wav` | PG-Upg | 0.34 | n/a (<0.4s) | -2.50 | -24.17 | 0.00002 | 0.00 | 1.000 (DM) | 4518 | OK |
| `foley/step_wet_04.wav` | PG-Upg | 0.25 | n/a (<0.4s) | -2.50 | -24.95 | 0.00002 | 0.00 | 1.000 (DM) | 2690 | OK |
| `foley/step_rot_01.wav` | PG-Upg | 0.19 | n/a (<0.4s) | -2.50 | -24.49 | 0.00002 | 0.32 | 0.860 | 2050 | OK |
| `foley/step_rot_02.wav` | PG-Upg | 0.22 | n/a (<0.4s) | -2.50 | -29.49 | 0.00002 | 0.00 | 1.000 (DM) | 3188 | OK |
| `foley/step_rot_03.wav` | PG-Upg | 0.42 | -23.90 | -2.50 | -27.74 | 0.00002 | 0.00 | 1.000 (DM) | 2023 | OK |
| `foley/step_rot_04.wav` | PG-Upg | 0.38 | n/a (<0.4s) | -2.50 | -26.17 | 0.00002 | 0.03 | 0.987 | 2902 | OK |
| `foley/land_soft.wav` | PG-Upg | 0.33 | n/a (<0.4s) | -2.50 | -18.31 | 0.00002 | 0.00 | 1.000 (DM) | 1194 | OK |
| `foley/land_heavy.wav` | PG-Upg | 0.50 | -20.20 | -2.50 | -26.06 | 0.00002 | 0.00 | 1.000 (DM) | 4581 | OK |
| `foley/jump_swish.wav` | PG-Upg | 0.31 | n/a (<0.4s) | -2.50 | -24.91 | 0.00002 | 0.46 | 0.820 | 1012 | OK |
| `foley/wall_kick_swish.wav` | PG-Upg | 0.23 | n/a (<0.4s) | -2.50 | -17.31 | 0.00002 | 0.00 | 0.999 | 898 | OK |
| `foley/turn_whip.wav` | PG-Upg | 0.23 | n/a (<0.4s) | -2.50 | -18.53 | 0.00001 | 0.01 | 0.998 | 2402 | OK |
| `foley/eye_wet_blink.wav` | Legacy | 0.36 | n/a (<0.4s) | -3.10 | -21.24 | 0.00000 | 0.68 | 0.712 | 574 | OK |
| `foley/shard_fire.wav` | Legacy | 0.48 | -9.60 | -2.50 | -16.15 | 0.00005 | 0.33 | 0.854 | 6378 | OK |
| `foley/shard_poison_fire.wav` | Legacy | 0.65 | -7.10 | -1.20 | -13.37 | 0.00015 | 0.66 | 0.717 | 5389 | OK |
| `foley/melee_slash.wav` | PG-Upg | 0.62 | -17.10 | -2.50 | -24.87 | 0.00002 | 0.24 | 0.892 | 7831 | OK |
| `foley/flesh_impact.wav` | PG-Upg | 0.23 | n/a (<0.4s) | -2.50 | -23.71 | 0.00002 | 0.04 | 0.982 | 1889 | OK |
| `foley/bayer_dissolve.wav` | Legacy | 0.95 | -8.60 | -1.40 | -13.41 | 0.00067 | 1.96 | 0.274 | 2107 | OK |
| `foley/gear_tendon_snap.wav` | Legacy | 1.35 | -11.30 | -2.50 | -16.40 | 0.00000 | 0.46 | 0.798 | 3230 | OK |
| `foley/shrine_vigil_chime.wav` | Legacy | 3.80 | -9.10 | -1.50 | -11.55 | 0.00000 | 1.95 | 0.277 | 430 | OK |
| `foley/pickup_vial_clink.wav` | PG-Upg | 0.31 | n/a (<0.4s) | -2.50 | -21.01 | 0.00002 | 0.00 | 1.000 (DM) | 2964 | OK |
| `foley/bulkhead_slam.wav` | PG-Upg | 0.89 | -21.60 | -2.50 | -24.45 | 0.00002 | 0.00 | 1.000 (DM) | 3257 | OK |
| `foley/door_fade_whoosh.wav` | PG-Upg | 1.35 | -14.30 | -2.50 | -17.86 | 0.00002 | 1.49 | 0.420 | 2231 | OK |
| `foley/hyperglitch_tear.wav` | Legacy | 0.24 | n/a (<0.4s) | -3.60 | -7.40 | 0.00243 | 0.01 | 0.993 | 843 | OK |
| `foley/false_horizon_shudder.wav` | Legacy | 4.50 | -13.40 | -2.30 | -11.07 | 0.00000 | 1.12 | 0.545 | 323 | OK |
| `foley/shoebill_bill_clack.wav` | Legacy | 0.78 | -16.70 | -2.00 | -20.60 | 0.00002 | 0.01 | 0.995 | 1015 | OK |
| `foley/shoebill_wing_sever.wav` | PG-Upg | 1.20 | -22.30 | -2.50 | -23.62 | 0.00002 | 0.00 | 1.000 (DM) | 1397 | OK |
| `foley/shoebill_rubble_rip.wav` | PG-Upg | 0.52 | -26.50 | -2.50 | -30.12 | 0.00002 | 0.00 | 1.000 (DM) | 5547 | OK |
| `foley/ice_crunch_step.wav` | PG-Upg | 0.42 | -19.30 | -2.40 | -21.64 | 0.00002 | 0.49 | 0.809 | 2921 | OK |
| `foley/parry_glint_cue.wav` | Legacy | 0.24 | n/a (<0.4s) | -5.40 | -18.23 | 0.00002 | 0.56 | 0.759 | 5305 | OK |
| `foley/unparryable_warn_cue.wav` | Legacy | 0.32 | n/a (<0.4s) | -5.30 | -14.82 | 0.00002 | 0.17 | 0.924 | 552 | OK |
| `foley/parry_clang_impact.wav` | PG-Upg | 0.80 | -17.20 | -2.50 | -23.72 | 0.00002 | 0.00 | 1.000 | 6957 | OK |
| `foley/mv_burrow_breach.wav` | PG-New | 1.45 | -14.10 | -2.50 | -17.13 | 0.00002 | 0.00 | 1.000 (DM) | 1682 | OK |
| `foley/mv_sonar_echo.wav` | PG-New | 1.90 | -17.60 | -2.50 | -19.86 | 0.00002 | 0.21 | 0.908 | 472 | OK |
| `foley/mv_bridge_crumble.wav` | PG-New | 0.79 | -22.50 | -2.50 | -30.47 | 0.00002 | 0.00 | 1.000 (DM) | 2403 | OK |
| `foley/mv_updraft_gust.wav` | PG-New | 1.35 | -12.20 | -2.50 | -15.04 | 0.00002 | 0.89 | 0.633 | 574 | OK |
| `foley/mv_shapeshift_morph.wav` | PG-New | 0.55 | -19.50 | -2.50 | -24.95 | 0.00002 | 0.00 | 1.000 | 2841 | OK |
| `foley/mv_cache_unlock.wav` | PG-New | 0.50 | -24.20 | -2.50 | -30.92 | 0.00002 | 0.00 | 1.000 (DM) | 5001 | OK |
| `foley/mv_hazard_undertow.wav` | PG-New | 1.45 | -16.00 | -2.50 | -18.90 | 0.00002 | 0.00 | 1.000 (DM) | 1539 | OK |
| `foley/mv_hazard_spore.wav` | PG-New | 0.85 | -15.80 | -2.50 | -21.17 | 0.00002 | 0.93 | 0.640 | 4503 | OK |
| `foley/mv_hazard_frost.wav` | PG-New | 1.13 | -16.70 | -2.50 | -23.28 | 0.00002 | 0.00 | 1.000 (DM) | 6565 | OK |
| `foley/mv_hazard_eclipse.wav` | PG-New | 1.50 | -14.10 | -2.50 | -16.91 | 0.00002 | 0.00 | 1.000 (DM) | 1004 | OK |

### `psycho/` (7 WAVs)

| File | Origin | Dur (s) | LUFS (I) | Peak (dBTP) | RMS (dBFS) | DC | Mono Loss (dB) | Phase Corr | Cent (Hz) | Status |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `psycho/uncomfortable_beep_pulse.wav` | Protected | 2.20 | -18.50 | -5.70 | -21.62 | 0.00000 | 2.64 | 0.089 | 730 | OK |
| `psycho/flatline_sag.wav` | Legacy | 3.20 | -18.30 | -2.80 | -19.94 | 0.00000 | 0.86 | 0.642 | 527 | OK |
| `psycho/bowed_metal_sting.wav` | Legacy | 3.40 | -9.40 | -1.50 | -13.40 | 0.00000 | 1.52 | 0.408 | 1834 | OK |
| `psycho/heartbeat_thud.wav` | PG-Upg | 1.40 | -18.30 | -2.50 | -18.60 | 0.00002 | 0.00 | 1.000 (DM) | 294 | OK |
| `psycho/phantom_sob.wav` | Legacy | 2.90 | -11.80 | -2.20 | -15.46 | 0.00000 | 0.88 | 0.637 | 1163 | OK |
| `psycho/phantom_step.wav` | Legacy | 1.55 | -15.60 | -1.50 | -16.34 | 0.00004 | 0.93 | 0.631 | 965 | OK |
| `psycho/shoebill_sonic_scream.wav` | Legacy | 1.90 | -10.80 | -6.00 | -14.32 | 0.00002 | 0.36 | 0.840 | 1370 | OK |

### `voices/` (6 WAVs)

| File | Origin | Dur (s) | LUFS (I) | Peak (dBTP) | RMS (dBFS) | DC | Mono Loss (dB) | Phase Corr | Cent (Hz) | Status |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `voices/evp_human_01.wav` | Legacy | 1.35 | -9.60 | -1.50 | -13.04 | 0.00001 | 0.39 | 0.829 | 1162 | OK |
| `voices/evp_human_02.wav` | Legacy | 1.35 | -9.60 | -1.40 | -12.97 | 0.00002 | 0.40 | 0.824 | 1186 | OK |
| `voices/evp_choir_weep_01.wav` | Legacy | 2.35 | -9.80 | -1.50 | -13.06 | 0.00000 | 1.09 | 0.555 | 990 | OK |
| `voices/evp_choir_weep_02.wav` | Legacy | 2.55 | -9.90 | -1.50 | -13.03 | 0.00000 | 1.10 | 0.554 | 1038 | OK |
| `voices/evp_rat_chitter.wav` | Legacy | 1.45 | -9.80 | -1.40 | -13.67 | 0.00001 | 0.16 | 0.930 | 1530 | OK |
| `voices/evp_whisper_breath.wav` | Legacy | 1.65 | -9.00 | -1.40 | -15.17 | 0.00000 | 1.29 | 0.486 | 2597 | OK |

## 5. Headphone Listening Verification Checklist (6 Moments)

Objective signal audits confirm headroom, format, phase, loop seam continuity, and spectral caps, but **cannot replace human playback evaluation**. Listen on closed-back or neutral headphones at nominal master volume (`1.0`) and verify each moment below in-game:

1. [ ] **Moment 1 — `R1` / `P2` Stone Footsteps + Cloak Whoosh + `RoachCrawlVent` (`RoachDuctVault`)**
   - **Room & Triggers:** Start in `R1` (stone surface), move into `P2`, jump and wall-kick, enter `RoachDuctVault` (`roach_crawl_vent.gd`).
   - **Assets Exercised:** `civic_skull_drone`, `step_stone_01..04` (`AudioStreamRandomizer`, `-22.0 dB`), `jump_swish` (`-17.5 dB`), `wall_kick_swish` (`-16.5 dB`), `turn_whip` (`-24.5 dB`), `land_soft` / `land_heavy`, `mv_shapeshift_morph`.
   - **What to Check by Ear:** Confirm stone footsteps sit cleanly beneath `civic_skull_drone` without harsh transient fatigue, `jump_swish` reads as broadband cloth air with no whistle/beep, and switching to Roach form triggers `mv_shapeshift_morph` clearly without masking footsteps.

2. [ ] **Moment 2 — `P11` Tile Steps + `MoleBurrowSeam` (`SubFloorSeam`) Breach + EVP Ducking**
   - **Room & Triggers:** Enter `P11` (clinical lab, tile surface), breach `SubFloorSeam` (`mole_burrow_seam.gd`) in Mole form, and trigger an EVP voice line (`evp_choir_weep_01` / `evp_human_01`) while moving.
   - **Assets Exercised:** `industrial_thought_loop`, `uncomfortable_beep_pulse` (irregular clinical cadence), `step_tile_01..04` (CC-BY DWOBoyle), `mv_burrow_breach` (spatial 2D on `SFX`), `evp_choir_weep_01` (`Voices` bus -> `AmbienceDuck` `-6.0 dB`).
   - **What to Check by Ear:** Confirm tile steps have distinct hard-floor attack vs `R1` stone, `SubFloorSeam` pans spatially from the breach position, EVP lines pull `AmbienceDuck` down smoothly and recover over ~`1.8 s`, and the user's `Ambience` slider position remains unchanged.

3. [ ] **Moment 3 — `P16` Submerged Cistern Ambience + `UndertowJetW` Spatial Surge**
   - **Room & Triggers:** Transition into `P16` (Lake biome) and stand beside `UndertowJetW` (`biome_hazard.gd`, `UNDERTOW_CURRENT`) through telegraph and active phases.
   - **Assets Exercised:** `biome_lake_ambience` (`-18.5 dB`, `14 s+` crossfaded loop), `step_wet_01..04`, `mv_hazard_undertow` (spatial 2D `-11.0 dB` on `SFX`).
   - **What to Check by Ear:** Listen across at least one full loop cycle (~`15 s`) for any audible splice click, pumping, or tonal reset in `biome_lake_ambience`, and verify `UndertowJetW` stereo-pans and attenuates naturally as you cross left-to-right.

4. [ ] **Moment 4 — `P19` Fungal Canopy Ambience + `SporeGeyserW` + `CrumbleBridge` (`CanopyGapSpan`)**
   - **Room & Triggers:** Enter `P19` (Forest biome), pass `SporeGeyserW` (`SPORE_GEYSER`) during eruption, and step onto `CanopyGapSpan` (`crumble_bridge.gd`) through shake -> collapse -> respawn.
   - **Assets Exercised:** `biome_forest_ambience` (`-18.5 dB`), `step_metal_01..04` (grate surface in `P19`), `mv_hazard_spore` (spatial `-10.0 dB`), `mv_bridge_crumble` (spatial `-6.0 dB`).
   - **What to Check by Ear:** Confirm `biome_forest_ambience` crossfades cleanly out of `biome_lake_ambience` with no mid-range clash, `SporeGeyserW` hisses cleanly beneath the metal footsteps, and `CanopyGapSpan` collapse impulse decays cleanly into the `SFX` bus reverb without Master limiter pumping.

5. [ ] **Moment 5 — `P22` Glacial Ossuary + Layered `ice_crunch_step` + `P24` Silence Floor**
   - **Room & Triggers:** Walk across `P22` (Ice biome, `ICY_FOOTSTEP_ROOMS`), then step into `P24` (Playdead silence-as-floor room).
   - **Assets Exercised:** `biome_ice_ambience` (`-18.0 dB`), `step_rot_01..04` + layered `ice_crunch_step` (`-4.0 dB` offset relative to step), `SILENCE_DB` (`-80.0 dB`) bed in `P24`.
   - **What to Check by Ear:** Confirm `step_rot_*` + `ice_crunch_step` blend without double-flam artifacts or brittle high-end sibilance, and verify entering `P24` drops all ambient beds and tension layers to true silence (no background hiss, hum, or tail clipping).

6. [ ] **Moment 6 — `P25` Blood Moon Drone + `biome_bloodmoon_wind` + `tension_pulse_loop` Combat Escalation + `EclipseWardW`**
   - **Room & Triggers:** Enter `P25` (Blood Moon surface), provoke enemies / lower sanity to drive `AudioDirector` intensity across tiers `0 -> 1 -> 2` and back down, and trigger `EclipseWardW` (`ECLIPSE_BEAM`).
   - **Assets Exercised:** `civic_skull_drone` pitched to `0.78` (`-18.0 dB`), `biome_bloodmoon_wind` (`AudioStreamSynchronized` stream 1 at `-21.0 dB`), `tension_pulse_loop` (stream 0, `-26.0 dB` tier 1 / `-17.5 dB` tier 2), `mv_hazard_eclipse` (spatial `-9.5 dB`), `heartbeat_thud` (`HeartSub` `< 240 Hz` LPF).
   - **What to Check by Ear:** Verify the pitched-down drone, howling wind, and escalating `tension_pulse_loop` remain phase-coherent and free of mud or Master limiter distortion when `EclipseWardW` and combat hits fire simultaneously, and confirm `tension_pulse_loop` fades out smoothly after combat drops.
