# *The Lost Husk* — Trailer v2 Audio Master & QA Report

**Date:** 2027-01-01  
**Output Master:** `/var/tmp/tlh_trailer_v2/master_audio_48k.wav` (`48000 Hz`, stereo, `pcm_s16le`, `4,608,000` samples = `96.000000s` exact)  
**Score Source:** [score_v2.ts](file:///home/dharmishthantal/the-lost-husk/tools/trailer_v2/score_v2.ts) (`E minor`, `120.0 BPM`, `4/4`, `48 bars`, modeled `anidoodle` physical-model voices — zero downloads)  
**Mixer / Master:** [mix_audio_v2.py](file:///home/dharmishthantal/the-lost-husk/tools/trailer_v2/mix_audio_v2.py) (`4` buses, `154` cues, 2-pass `ffmpeg loudnorm` + `alimiter -1.5 dB`)  
**Verifier:** [verify_audio_v2.py](file:///home/dharmishthantal/the-lost-husk/tools/trailer_v2/verify_audio_v2.py)  
**Cue Manifest:** `/var/tmp/tlh_trailer_v2/audio_cues_v2.json`  
**Voiceover Policy:** Zero TTS narration / zero PA lines (per [director_blueprint.json](file:///home/dharmishthantal/the-lost-husk/tools/trailer_v2/director_blueprint.json)).  
**Scope Isolation:** Zero mutations outside `tools/trailer_v2/` and `/var/tmp/tlh_trailer_v2/`.

---

## 1. Final Verification Gates (`8 / 8 PASS`)

| Gate | Target | Measured | Verdict |
| :--- | :--- | :--- | :---: |
| `duration_within_16ms` | `96.000s ± 16 ms` | `96.000000s` (`+0.000 ms`, `4,608,000` samples) | **PASS** |
| `format_48k_stereo_pcm16` | `48 kHz / 2 ch / pcm_s16le` | `48000 Hz / 2 ch / pcm_s16le` | **PASS** |
| `lufs_in_target_range` | `-14.5` to `-13.5 LUFS` | **`-13.6 LUFS`** | **PASS** |
| `true_peak_le_minus_1_2` | `<= -1.2 dBTP` | **`-1.6 dBTP`** (`-1.576 dBFS` sample peak) | **PASS** |
| `lra_8_to_12` | `8.0` to `12.0 LU` | **`11.3 LU`** (`LRA low -22.9`, `LRA high -11.5 LUFS`) | **PASS** |
| `zero_clipped_samples` | `0` clipped / `0` NaN/Inf | `0` clipped / `0` non-finite | **PASS** |
| `mono_drop_lt_4db` | `< 4.0 dB` mono fold drop | **`0.33 dB`** (`L/R corr = 0.852`) | **PASS** |
| `xdim_drop_ge_18db_below_climax` | `>= 18.0 dB` dip | **`+23.56 dB`** (`Act IV Climax − Act III Drop`) | **PASS** |

---

## 2. Raw Tool Outputs

### `music.mjs check` (`score_v2.ts#trailerScoreV2`)
- `CHECK PASS` (exited `0`)
- `master gentle: -16.0 LUFS (target -16.0), true peak -1.01 dBTP`
- `guards: ghost PASS (0/23 windows formless) | reverb PASS (worst tail -19.6 dB vs dry) | masking PASS (melody clear in 85% of bars, worst -2.5 dB)`
- `novelty PASS` vs 17 shipped pieces (max similarity `0.301`, zero quoted melody fragments)
- `craft`: `melody 0.90 | harmony 0.75 | rhythm 0.96 | tension 1.00 | mood 0.83`
- Key / Mode architecture: **E Phrygian** (Act I & Act III Void) → **E Aeolian/Phrygian** pizzicato+spiccato drive (Act II) → **E Harmonic Minor** portal burst & Act IV double-time climax (distinct from v1's D minor).

### `ffprobe`
```
codec=pcm_s16le sample_rate=48000 channels=2 duration=96.000000s expected=96.000000s diff=+0.000ms
```

### `ffmpeg ebur128=peak=true`
```
Summary:
  Integrated loudness:
    I:         -13.6 LUFS
    Threshold: -24.2 LUFS
  Loudness range:
    LRA:        11.3 LU
    Threshold: -34.2 LUFS
    LRA low:   -22.9 LUFS
    LRA high:  -11.5 LUFS
  True peak:
    Peak:       -1.6 dBFS
```

### `ffmpeg astats` (Overall)
```
DC offset: -0.000021
Min level: -27329.000000
Max level: 27269.000000
Peak level dB: -1.576259
RMS level dB: -15.885740
RMS peak dB: -6.860233
Flat factor: 0.000000
Number of samples: 4608000
```

### `librosa` (`daw-master:audio-analyzer`)
```
tempo_est=119.7 BPM | beats=192 | onsets=217 (2.26/s)
centroid=1760.8 Hz | rolloff=3698.4 Hz | flatness=0.0182 | zcr=0.0309
harmonic_ratio=0.948 | percussive_ratio=0.052
```

### `ffmpeg loudnorm` Pass Logs
- Pass 1: `{"input_i": "-14.64", "input_tp": "-0.85", "input_lra": "14.90", "input_thresh": "-25.65", "output_i": "-12.11", "output_tp": "-1.60", "output_lra": "10.50", "output_thresh": "-22.71", "normalization_type": "dynamic", "target_offset": "-1.89"}`
- Pass 2: `{"input_i": "-14.64", "input_tp": "-0.85", "input_lra": "14.90", "input_thresh": "-25.65", "output_i": "-13.63", "output_tp": "-1.60", "output_lra": "11.10", "output_thresh": "-24.26", "normalization_type": "dynamic", "target_offset": "-0.37"}`
- *(Note: `loudnorm` applied gentle `dynamic` mode because premaster `input_lra` was `14.90 LU` vs target `11.0 LU`, preserving the full `+23.56 dB` Zero-Light Drop contrast and keeping Act IV Climax P2 as the undisputed peak section while delivering `LRA = 11.3 LU`.)*

---

## 3. Per-Section Dynamic Arc (Mastered WAV)

| Section | Window | RMS (dBFS) | Peak (dBFS) | Role in Arc |
| :--- | :---: | :---: | :---: | :--- |
| **Act I — Breath** | `0.00–18.00s` | `-16.96` | `-1.60` | Sparse bowed E Phrygian motif + glass harmonics |
| **Act II — Kinetic** | `18.00–42.00s` | `-14.66` | `-1.60` | `+2.30 dB` lift; pizzicato/spiccato + 4-biome build |
| **Act III — Zero-Light Drop** | `42.30–45.50s` | **`-35.87`** | `-13.13` | **`23.56 dB` dip below climax** (`short_silence` vacuum) |
| **Act III — Full Void** | `42.30–55.65s` | `-24.41` | `-3.22` | Sub-pressure + spatial X-Dim foley hunting |
| **Act III — Portal Surge** | `56.75–60.00s` | `-14.19` | `-1.60` | E Harmonic Minor explosion at `portal_frame=135` |
| **Act IV — Boss Run** | `60.00–75.95s` | `-14.31` | `-1.58` | Double-time percussion, choir, brass across 4 bosses |
| **Wing-Sever Notch** | `76.15–78.40s` | `-20.91` | `-5.08` | `8.60 dB` hushed drop after solitary sever crack |
| **Act IV — Climax P2** | `78.50–84.00s` | **`-12.31`** | `-2.80` | **Undisputed peak loudness** (brass `B5` climax) |
| **Title Slam (`THE LOST HUSK`)** | `84.00–91.00s` | `-18.24` | `-3.47` | Low brass + `cistern_bell` + `death_toll` decay |
| **Pre-Coda Black** | `91.00–91.48s` | **`-240.00`** | `-240.00` | Absolute digital black silence |
| **Dread Coda (`Grief Lantern`)** | `91.50–95.50s` | `-28.46` | `-3.07` | Whisper harmonic + false-beacon hum + `flatline_sag` |
| **Final Black** | `95.68–96.00s` | **`-240.00`** | `-240.00` | Hard zero-fade black cut |

---

## 4. Telemetry-Locked Sync Audit (Exact Rendered Phase 2 Frames)

| Event Anchor | Shot / Local Frame | Global Time | Placed Lead Cue(s) | Pre / Hit Peak | Delta |
| :--- | :---: | :---: | :--- | :---: | :---: |
| **P10 Cyan Parry** | `shot_11` `f=46` | `30.267s` | `parry_clang_impact` + `sub_parry_p10` | `-6.20 / -1.66 dBFS` | **`+4.54 dB`** |
| **Zero-Light Collapse** | `shot_17` `f=18` | `42.300s` | Hard score mute + `xdim/short_silence.wav` | `-3.00 / -18.14 dBFS` | **`-15.14 dB`** |
| **Portal Spawn** | `shot_21` `f=69` | `55.650s` | `hyperglitch_tear` + `shrine_vigil_chime` + riser | `-16.32 / -5.39 dBFS` | **`+10.92 dB`** |
| **Portal Escape** | `shot_21` `f=135` | `56.750s` | `door_fade_whoosh` + `sub_portal_burst` + E Harm. Min. | `-3.33 / -1.60 dBFS` | **`+1.73 dB`** |
| **Unlit Choir Cyan Parry** | `shot_24` `f=95` | `69.583s` | `parry_clang_impact` + `sub_parry_choir` | `-4.89 / -2.22 dBFS` | **`+2.67 dB`** |
| **Shoebill Cyan Parry** | `shot_25` `f=215` | `74.583s` | `parry_clang_impact` + `sub_parry_shoebill` | `-5.05 / -2.39 dBFS` | **`+2.66 dB`** |
| **Wing-Sever Hitstop** | `shot_26` `f=60` | `76.000s` | Hard score mute + `shoebill_wing_sever` + `moment_wing_sever` + sub-drop | `-4.47 / -2.65 dBFS` | **`+1.82 dB`** |

All 6 canonical X-Dimension stems are used at verified choreography frames: `short_silence.wav` (`42.300s`, `95.500s`), `dry_click.wav` (`43.600s`, `48.300s`, `95.300s`), `stone_scrape.wav` (`5.200s`, `50.900s`), `segment_rattle.wav` (`10.150s`, `11.600s`, `54.700s`, `68.200s`), `low_inhale.wav` (`42.850s`, `51.533s`), `death_rattle.wav` (`52.350s`).

---

## 5. 4-Bus Architecture Summary

1. **`score_bus`**: Original E-minor 48-bar score rendered from `score_v2.ts` via `anidoodle` (`modeled` voices), gated strictly dead at `42.300–44.300s` (Zero-Light drop), `76.000–78.470s` (Wing-Sever), `90.980–91.500s` (pre-coda black), and `94.300–96.000s` (coda blackout).
2. **`ambience_bus`**: Room & 4-biome atmospheres (`biome_lake`, `biome_forest`, `biome_ice`, `biome_bloodmoon`), `civic_skull_drone`, moment swells (`moment_awakening`, `moment_vista_hollow`, `moment_boss_matriarch`, `moment_boss_ratking`, `moment_boss_shoebill`, `moment_wing_sever`), and Grief Lantern false-beacon (`uncomfortable_beep_pulse`, `flatline_sag`).
3. **`diegetic_sfx_bus`**: Real game WAV stems from `assets/audio/ch01/` (resampled 44.1 → 48.0 kHz) with subtle deterministic pitch/gain variation on footsteps (`step_stone_01..04`) and exact lock to Phase 2 telemetry.
4. **`impact_riser_bus`**: Synthesized tension risers ending razor-clean before major cuts (`18.0s`, `42.3s`, `56.75s`, `76.0s`, `84.0s`), exponential sub-drops, cut thumps, and reverse bell swell (`59.37s`).

---

## 6. Honest Listening Note

All objective synthesis, mixing, loudness, true-peak, phase, spectral, and frame-lock metrics above are verified quantitatively. Per `anidoodle` and `mastering-engineer` guidelines, automated meters cannot replace a human ear for timbre and emotional nuance — audition `/var/tmp/tlh_trailer_v2/master_audio_48k.wav` on studio headphones and speakers before final public upload.
