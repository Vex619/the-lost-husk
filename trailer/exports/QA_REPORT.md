# The Lost Husk — Chapter 01 v2 Director's Cut Trailer QA Report

- **Audit Date:** 2027-01-01
- **Source Rushes:** `~/the-lost-husk/trailer/renders/v2_batch/` (13 / 13 Order #028 HUD-free `1920x1080` `60/1 fps` captures, all 13/13 verified `PASS` by `verify_take.sh` prior to edit)
- **Edit Manifest (Single Source of Truth):** `~/the-lost-husk/trailer/v2_edit/edit_manifest.json`
- **Audio Stems Policy:** Strictly `sfx.wav` + `ambience.wav` ONLY (`forbidden_full_wav_used = false`, zero v1 synth lead bleed)
- **Final Verdict:** **PASS — All Technical, Loudness, Sync, and Visual QA Gates Passed (0 Blockers)**

---

## 1. Final Master Deliverables & `ffprobe` Verification

| Deliverable | File Path | Size | Resolution & Codec | Frame Rate & Count | Runtime | Audio Stream | Streaming |
| :--- | :--- | :---: | :--- | :--- | :---: | :--- | :---: |
| **Steam / Master 1080p60** | `~/the-lost-husk/trailer/exports/the_lost_husk_v2_directors_cut_1080p60.mp4` | `159.20 MiB` | `1920x1080`, H.264 `High@L4.2` CRF 15, `yuv420p`, `bt709` (`21.96 Mbps`) | `60/1` CFR (`avg 60/1`), `3,600` frames | `60.0000s` | AAC-LC stereo `48,000 Hz`, `287.1 kbps` (320k target) | `+faststart` (`moov < mdat`) |
| **YouTube 4K60 Master** | `~/the-lost-husk/trailer/exports/the_lost_husk_v2_directors_cut_4k60.mp4` | `634.05 MiB` | `3840x2160` (Lanczos crisp upscale), H.264 `High@L5.2` CRF 15, `yuv420p`, `bt709` (`88.35 Mbps`) | `60/1` CFR (`avg 60/1`), `3,600` frames | `60.0000s` | AAC-LC stereo `48,000 Hz`, `287.1 kbps` (320k target) | `+faststart` (`moov < mdat`) |

### Frame Continuity & Freeze Audit
- **`freezedetect=n=-55dB:d=0.6` on `1080p60`:** `0` dropped/frozen frames across active picture (`00:00.00 - 00:58.97`). The sole static hold `>= 0.6s` is `freeze_start: 58.966667s` (the intentional dead-black outro metallic reverb tail `00:58.967 - 01:00.000`).

---

## 2. Audio Loudness, Silence Vacuum & `librosa` SFX Hygiene Audit

| Metric | Target Gate | PCM Master (`master_audio_48k.wav`) | Encoded `1080p60` MP4 | Encoded `4K60` MP4 | Status |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Integrated Loudness (`ebur128`)** | `-14.0 +/- 0.5 LUFS` | `-14.0 LUFS` | **`-14.0 LUFS`** | **`-14.0 LUFS`** | **PASS** |
| **True Peak (`ebur128=peak=true`)** | `<= -1.0 dBTP` | `-1.4 dBTP` | **`-1.2 dBTP`** | **`-1.2 dBTP`** | **PASS** |
| **Loudness Range (LRA)** | Broadcast cohesive | `5.2 LU` | `5.2 LU` | `5.2 LU` | **PASS** |
| **Volume Detect (`mean / max`)** | Zero clipping (`< 0.0 dB`) | — | `-13.9 / -1.3 dB` | `-13.9 / -1.3 dB` | **PASS** |
| **Silence Vacuum (`00:49.55 - 00:50.10`)** | `< -45.0 dBFS` | `-180.0 dBFS` | **`-91.0 dBFS` mean / `-91.0 dBFS` max** | **`-91.0 dBFS` mean / `-91.0 dBFS` max** | **PASS** |
| **Sidechain Music Ducking** | `-3.0` to `-5.0 dB` | `-4.20 dB` peak reduction | Verified | Verified | **PASS** |
| **Splice Micro-Crossfades** | `8 - 15 ms` | `12.0 ms` equal-power cosine | Verified (zero clicks) | Verified (zero clicks) | **PASS** |
| **BGM-Free Stems (`full.wav` blocked)** | Zero `full.wav` access | `forbidden_full_wav_used: false` | Verified | Verified | **PASS** |

### Surgical `librosa` SFX Hygiene Findings (`audio_mix_report.json`)
- Analyzed all 13 takes' `sfx.wav` stems via `librosa` (`onset_detect`, `rms`, `spectral_flatness`, `spectral_centroid`, `yin` pitch tracking).
- Surgically detected and dynamically notched (`-11 dB` primary + `-7 dB` 2nd harmonic, cosine-blended) **6 narrowband upward tonal "whoop" pitch sweeps**:
  - `t03b_morph_form_2`: 5 upward sonar/bounce sweeps (`0.67-0.88s`, `1.29-1.50s`, `1.69-1.90s`, `2.18-2.39s`, `2.72-2.93s`) + `-6.5 dB` boxy resonance tame at `445 Hz`.
  - `t04b_snap_xdim`: 1 upward sweep (`3.35-3.56s`, `144 -> 651 Hz`).
- Act 4 Title Slam (`00:50.10`) uses a strictly downward-swept, phase-coherent `62 Hz -> 34.6 Hz` clean obsidian sub-bass drop + dark D-minor bowed cello/brass chord (strictly zero stray comedic or upward "whoop" SFX).

---

## 3. Visual QA Inspection Summary (`exports/qa/`)

Every generated QA asset in `~/the-lost-husk/trailer/exports/qa/` was visually inspected at full resolution:

| QA Artifact | Timeline Frame / Time | Visual Inspection Result |
| :--- | :---: | :--- |
| `storyboard_1fps_contact_sheet.png` | `00:00` – `00:59` (60 frames, 1 fps) | **PASS** — Zero HUD leaks across all 60 seconds, clean accelerating Act 3 visual pacing, crisp Light/X-Dimension tonal balance, zero stray black/glitch frames outside intentional silence vacuum and outro. |
| `01_title_card_1_light_is_safety.png` | `f=365` (`00:06.08s`) | **PASS** — Refined uppercase Palatino serif (`LIGHT IS SAFETY.`), subtle glowing verdigris/cyan halo ring, cyan/crimson thin horizontal split line, drifting dust motes over obsidian `#040305`. |
| `02_title_card_2_consume_wear.png` | `f=815` (`00:13.58s`) | **PASS** — Crisp stacked couplet (`CONSUME THE FALLEN.` / `WEAR THEIR SHAPE.`) separated by cyan/crimson split accent line inside muted crimson ossuary ring. |
| `03_title_card_3_light_dies_wakes.png` | `f=1415` (`00:23.58s`) | **PASS** — High-contrast two-beat tension reveal (`WHEN THE LIGHT DIES...` / `...IT WAKES.`) with subtle crimson underglow on beat 2. |
| `04a_snapcut_before_light_f1559.png` & `04b_snapcut_after_xdim_f1560.png` (`04_snapcut_before_after_compare.png`) | `f=1559 -> f=1560` (`00:25.983s -> 00:26.000s`) | **PASS** — Pixel-locked exact-pose mid-air blade slash continuity across Light -> Monochrome X-Dimension snap-cut; crisp pixel art edges preserved with zero blur or crushed shadows. |
| `05_bird_boss_climax_frame.png` & `05b_bird_boss_burst_clash.png` | `f=2270` (`00:37.83s`) & `f=2595` (`00:43.25s`) | **PASS** — Monumental Hollow Shoebill crimson sonic scream shockwave and crimson burst explosion beneath the Watching Eyes gallery; zero HUD. |
| `06_endcard_the_lost_husk_steam.png` | `f=3180` (`00:53.00s`) | **PASS** — Studio lockup: `THE LOST HUSK` in uppercase serif framed by glowing cyan/crimson eclipse ring + thin cyan/crimson horizontal split accent; bottom CTA `COMING SOON     [Pure-White Vector SVG Steam Icon] WISHLIST NOW ON STEAM` features razor-sharp 4x-supersampled pure-white SVG Steam icon optically aligned to cap-height, generous studio horizontal gap, zero badge box, zero wrapping. |
| `07_post_title_stinger_peak.png` | `f=3535` (`00:58.92s`) | **PASS** — Terrifying peak monochrome X-Dimension Phantom ambush close-up under the VaultEye arch immediately prior to hard cut to black. |

---

## 4. Exact Frame-Accurate Director's Cut Timeline Breakdown (`60.000s` / `3,600` frames @ `60/1 fps`)

| # | Act | Segment ID | Source | Source Frames | Timeline In – Out | Duration | Notes |
|---:|:---|:---|:---|---:|---:|---:|:---|
| 01 | Act 1 - Hook | `seg_01_cold_open_eye` | `t01_cold_open_eye` | `0..300` | `00:00.000 - 00:05.000` | `5.000s` | Watching Eye altar volumetric shaft push-in + obsidian sub-drone & bowed cello |
| 02 | Act 1 - Card 1 | `seg_02_card1_light_is_safety` | `card1_light_is_safety` | `0..135` | `00:05.000 - 00:07.250` | `2.250s` | `"LIGHT IS SAFETY."` on cold metallic chime; `0.40s` audio L-cut pre-lap from `t02` at `00:06.85` |
| 03 | Act 1.5 - Stealth | `seg_03_stealth_hide_stalk` | `t02_hide_stalk` | `12..297` | `00:07.250 - 00:12.000` | `4.750s` | Warden Guard stalking & parry glint; isolated footsteps over sparse stealth pulse |
| 04 | Act 2 - Card 2 | `seg_04_card2_consume_wear` | `card2_consume_wear` | `0..150` | `00:12.000 - 00:14.500` | `2.500s` | `"CONSUME THE FALLEN."` / `"WEAR THEIR SHAPE."` (L2 at `+0.90s`); `0.35s` L-cut pre-lap into Rat morph |
| 05 | Act 2 - Morph 1 | `seg_05_morph_rat` | `t03a_morph_form_1` | `24..168` | `00:14.500 - 00:16.900` | `2.400s` | Rat corpse consume + morph + high-speed vault |
| 06 | Act 2 - Morph 2 | `seg_06_morph_bat` | `t03b_morph_form_2` | `36..180` | `00:16.900 - 00:19.300` | `2.400s` | Bat corpse consume + morph + expanding cyan sonar flight |
| 07 | Act 2 - Morph 3 | `seg_07_morph_mole` | `t03c_morph_form_3` | `36..183` | `00:19.300 - 00:21.750` | `2.450s` | Mole corpse consume + morph + underground burrow & breach |
| 08 | Act 2.5 - Card 3 | `seg_08_card3_light_dies` | `card3_light_dies` | `0..165` | `00:21.750 - 00:24.500` | `2.750s` | `"WHEN THE LIGHT DIES..."` beat `"...IT WAKES."` (slams at `00:22.90` on bowed-metal horror sting) |
| 09 | Act 2.5 - Snap 1L | `seg_09_snap_light_1` | `t04a_snap_light` | `54..144` | `00:24.500 - 00:26.000` | `1.500s` | Light stride into mid-air blade slash apex (`f=144`) |
| 10 | Act 2.5 - Snap 1X | `seg_10_snap_xdim_1` | `t04b_snap_xdim` | `144..204` | `00:26.000 - 00:27.000` | `1.000s` | **EXACT-POSE SNAP #1 (`f=144`)** Light -> Monochrome X-Dimension on heavy heartbeat impact |
| 11 | Act 2.5 - Snap 2L | `seg_11_snap_light_2` | `t04a_snap_light` | `204..249` | `00:27.000 - 00:27.750` | `0.750s` | **EXACT-POSE SNAP #2 (`f=204`)** X-Dimension -> Light |
| 12 | Act 2.5 - Snap 2X | `seg_12_snap_xdim_2` | `t04b_snap_xdim` | `249..294` | `00:27.750 - 00:28.500` | `0.750s` | **EXACT-POSE SNAP #3 (`f=249`)** Light -> X-Dimension as NullHound snaps aggro |
| 13 | Act 2.5 - Snap 3L | `seg_13_snap_light_3` | `t04a_snap_light` | `294..315` | `00:28.500 - 00:28.850` | `0.350s` | **EXACT-POSE SNAP #4 (`f=294`)** Brief desperate Light flicker |
| 14 | Act 2.5 - Snap 3X | `seg_14_snap_xdim_3` | `t04b_snap_xdim` | `315..354` | `00:28.850 - 00:29.500` | `0.650s` | **EXACT-POSE SNAP #5 (`f=315`)** Plunge into Monochrome X-Dimension |
| 15 | Act 2.5 - Hunt | `seg_15_xdim_stalker` | `t05_xdim_stalker` | `20..290` | `00:29.500 - 00:34.000` | `4.500s` | Monochrome X-Dimension NullHound chase & corner dread |
| 16–31 | Act 3 - Climax | `seg_16` – `seg_31` (16 cuts) | `t06a`, `t06b`, `t07`, `t05`, `t02`, `t04b` | exact peaks | `00:34.000 - 00:49.550` | `15.550s` | Accelerating montage (`1.80s -> 1.60s -> 1.40s -> 1.30s -> 1.10s -> 0.90s -> 0.80s -> 0.70s -> 0.65s -> 0.60s -> 0.55s -> 0.50s -> 0.45s -> 0.30s`) driving exponential horror riser (`42.0s -> 49.55s`) across crimson lasers, beast cleaves, and 3 Hollow Shoebill boss clashes |
| 32 | Act 3.5 - Vacuum | `seg_32_silence_vacuum` | obsidian black | `0..33` | `00:49.550 - 00:50.100` | `0.550s` | **Dead cut-to-black silence vacuum (`-91.0 dBFS`)** |
| 33 | Act 4 - End-Card | `seg_33_card4_title_steam` | `card4_title_steam_endcard` | `0..354` | `00:50.100 - 00:56.000` | `5.900s` | Clean massive sub-bass drop + `THE LOST HUSK` eclipse lockup + `COMING SOON     [Steam SVG] WISHLIST NOW ON STEAM` |
| 34 | Act 5 - Pre-lap | `seg_34_stinger_prelap` | obsidian black | `0..18` | `00:56.000 - 00:56.300` | `0.300s` | `0.30s` cold horror screech/chime rising from black |
| 35 | Act 5 - Stinger 1 | `seg_35_stinger_ambush_1` | `t08_stinger_capture` | `62..158` | `00:56.300 - 00:57.900` | `1.600s` | Monochrome X-Dimension Phantom emerges & lunges |
| 36 | Act 5 - Flash | `seg_36_stinger_subliminal_quote` | `t09_death_quote_hold` | `100..104` | `00:57.900 - 00:57.967` | `0.067s` | 4-frame subliminal oxblood death quote flicker |
| 37 | Act 5 - Peak | `seg_37_stinger_ambush_peak` | `t08_stinger_capture` | `162..222` | `00:57.967 - 00:58.967` | `1.000s` | Crash-zoom Phantom ambush peaking at `f=222` |
| 38 | Act 5 - Outro | `seg_38_outro_black_tail` | obsidian black | `0..62` | `00:58.967 - 01:00.000` | `1.033s` | Abrupt smash-cut to dead black with lingering metallic bell reverb tail |

---

## 5. Fast Micro-Timing Re-Render Workflow
To adjust any clip in/out frame, snap-cut switch, ducking level, or title card typography:
1. Edit `~/the-lost-husk/trailer/v2_edit/edit_manifest.json`.
2. Re-run `~/the-lost-husk/trailer/v2_edit/assemble_v2_trailer.sh` (pass `--skip-titles` when only tweaking audio/cuts, or `--skip-audio` when only tweaking title cards).
