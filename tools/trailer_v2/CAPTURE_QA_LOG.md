# *The Lost Husk* — Trailer v2 4K60 Gameplay Capture QA Log

**Date:** 2027-01-01  
**Pipeline:** Godot `4.7.1.stable` (Forward+ Vulkan, Intel RPL-P) `--write-movie` via symlinked `override.cfg` (`3840×2160 @ 60 FPS`, nearest-neighbor `3×` integer upscale from `1280×720`, `libx264 -crf 10 -pix_fmt yuv420p`, raw AVIs deleted immediately).  
**Blueprint:** [director_blueprint.json](file:///home/dharmishthantal/the-lost-husk/tools/trailer_v2/director_blueprint.json)  
**Outputs:** `/var/tmp/tlh_trailer_v2/clips/*.mkv`, `/var/tmp/tlh_trailer_v2/telemetry/*.json`, `/var/tmp/tlh_trailer_v2/qa_strips/*.png`  
**Scope Isolation:** Zero mutations outside `tools/trailer_v2/` (`git status -s`: `?? tools/trailer_v2/`).

---

## Summary Verification Metrics

- **Gameplay Clips Captured & Inspected:** `24 / 24 PASS` (`4` SDF cards — `shot_04`, `shot_08`, `shot_18`, `shot_27` — total `780f = 13.000s`, rendered in the card/assembly phase)
- **Total Gameplay Frames:** `4,980 frames` (`83.000s` exact @ `60/1` fps; `4,980 + 780 = 5,760f = 96.000s` full trailer parity)
- **Intermediate Storage:** `3.69 GiB` across `24` `.mkv` files (`0` stray `.avi` files; `13G` free on `/var/tmp`)
- **Player Deaths:** `0` across all `24` final captures
- **Script / Parse Gate:** `/usr/bin/godot --headless --path . --check-only --quit` exited `0`; `capture_clips.sh` enforces zero `SCRIPT ERROR:` lines and exact `ffprobe` (`3840x2160`, `60/1`, `nb_read_packets == keep_frames`)
- **Root-Cause Fixes Applied During QA:**
  1. **Desktop input leak isolation:** Early Vulkan `--write-movie` smoke runs picked up live Wayland `W+D` keystrokes (`j=true u=true r=true`), sending `shot_02`/`shot_03`/`shot_05` airborne. Fixed in `record_clip_v2.gd` by calling `InputMap.action_erase_events(act_name)` for all actions in `_isolate_environment()` (synthetic `InputEventAction` events still match by action name).
  2. **Typed-array ternary bug:** Replaced untyped ternary `_set_actions(...)` expressions with explicit `if/else` blocks so zero `SCRIPT ERROR:` lines occurred.
  3. **QA strip label escaping:** Added `expansion=none` to `ffmpeg drawtext` in `make_qa_strip.py` so `%` labels (`0%`, `25%`, `50%`, `75%`, `95%`) render cleanly.
  4. **World & HUD clutter suppression:** Added `_hide_world_feedback_labels()` to hide `"WRONG BELL ORDER"`, `"WEEPING SHRINE"`, `"HEARTS & LIGHT"`, `"NEEDS SONAR"`, `"TOO THICK"`, and `ToastLabel` on `hud_mode="hidden"` shots, and hid `AbilityLabel` (`[UNBOUND] STATIC PULSE` caused by erasing physical bindings) on `hud_mode="diegetic_visible"` shots while preserving Hearts, Light/`X-DIM 0`/`PORTAL` eclipse sigil, and Pebbles.

---

## Per-Clip QA Table (24 / 24 PASS)

| # | Shot ID | Room | Frames | Size | HUD | `min_hp` | Deaths | Telemetry Anchors (local `kept_f`) | Re-shoots | Verdict |
| :-: | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- | :---: | :---: |
| 1 | `shot_01_cold_wake` | `R1` | `270f` | `172.7M` | `hidden` | `5` | `0` | `end_pos=(1259, 501)` | 1 | **PASS** |
| 2 | `shot_02_lantern_boundary` | `P2` | `270f` | `196.0M` | `hidden` | `5` | `0` | `L=54.0→54.0`, `end_pos=(2101, 720)` | 2 | **PASS** |
| 3 | `shot_03_passive_choir_preview` | `P5` | `270f` | `189.0M` | `hidden` | `5` | `0` | `L=68.0→68.0`, `end_pos=(777, 470)` | 1 | **PASS** |
| 5 | `shot_05_corpse_consume_hook` | `P2` | `150f` | `108.2M` | `hidden` | `5` | `0` | `hitstop=[7]` | 1 | **PASS** |
| 6 | `shot_06_roach_360_crawl` | `P2` | `150f` | `115.3M` | `hidden` | `5` | `0` | `idle=0`, `end_pos=(1077, 652)` | 0 | **PASS** |
| 7 | `shot_07_bat_sonar_cavern` | `P5` | `150f` | `127.2M` | `hidden` | `5` | `0` | `idle=0`, `end_pos=(813, 522)` | 1 | **PASS** |
| 9 | `shot_09_mole_seam_burst` | `P11` | `150f` | `116.5M` | `hidden` | `5` | `0` | `idle=0`, `end_pos=(1269, 720)` | 1 | **PASS** |
| 10 | `shot_10_rat_predator_sprint` | `P14` | `150f` | `115.0M` | `hidden` | `4` | `0` | `idle=0`, `640→1682` | 1 | **PASS** |
| 11 | `shot_11_p10_cyan_parry_plate` | `P10` | `180f` | `130.6M` | `hidden` | `5` | `0` | `parry=[46]` (cyan), `hitstop=[46, 127]` | 0 | **PASS** |
| 12 | `shot_12_biome_black_lake` | `P16` | `120f` | `98.9M` | `hidden` | `5` | `0` | `idle=0`, `end_pos=(1255, 442)` | 0 | **PASS** |
| 13 | `shot_13_biome_rot_forest` | `P19` | `90f` | `73.4M` | `hidden` | `4` | `0` | `hitstop=[23, 61]`, `idle=0` | 0 | **PASS** |
| 14 | `shot_14_biome_black_ice` | `P22` | `90f` | `71.6M` | `hidden` | `5` | `0` | `idle=0`, `end_pos=(1036, 560)` | 0 | **PASS** |
| 15 | `shot_15_p23_sonar_shaft` | `P23` | `120f` | `93.9M` | `hidden` | `5` | `0` | `idle=0`, `end_pos=(896, 614)` | 0 | **PASS** |
| 16 | `shot_16_biome_blood_moon` | `P25` | `150f` | `125.6M` | `hidden` | `4` | `0` | `L=22.0→3.0`, `xdim_flip=144` (pre-collapse choke) | 1 | **PASS** |
| 17 | `shot_17_zero_light_collapse` | `P11` | `210f` | `158.7M` | `diegetic_visible` | `5` | `0` | `L=1.5→0.0`, `xdim_flip=18` | 1 | **PASS** |
| 19 | `shot_19_null_hound_pebble_decoy` | `P11` | `180f` | `131.2M` | `hidden` | `5` | `0` | `hitstop=[129]`, `idle=0` | 0 | **PASS** |
| 20 | `shot_20_wick_leech_spike_chain` | `P14` | `240f` | `180.4M` | `hidden` | `3` | `0` | `hitstop=[1, 53, 111]`, `end_pos=(1399, 361)` | 1 | **PASS** |
| 21 | `shot_21_unlit_choir_portal_escape` | `P25` | `330f` | `239.5M` | `diegetic_visible` | `5` | `0` | `portal_spawn=69`, `portal=135`, `xdim_exit=135`, `L=0.0→95.9` | 1 | **PASS** |
| 22 | `shot_22_boss_matriarch_tide` | `R16` | `240f` | `183.5M` | `hidden` | `3` | `0` | `hitstop=[48, 137, 234]`, `idle=0` | 0 | **PASS** |
| 23 | `shot_23_boss_ratking_rupture` | `R15` | `240f` | `181.4M` | `hidden` | `4` | `0` | `hitstop=[134]`, `idle=0` | 0 | **PASS** |
| 24 | `shot_24_boss_choir_cyan_parry` | `P25` | `180f` | `128.2M` | `hidden` | `5` | `0` | `parry=[95]` (cyan), `hitstop=[95, 147]` | 1 | **PASS** |
| 25 | `shot_25_shoebill_p1_parry` | `R12` | `240f` | `218.8M` | `hidden` | `3` | `0` | `parry=[215]` (cyan), `hitstop=[215]` | 0 | **PASS** |
| 26 | `shot_26_shoebill_sever_p2` | `R12` | `540f` | `449.8M` | `hidden` | `3` | `0` | `wing_sever=60`, `hitstop=[49, 98, 395, 420, 505]` | 1 | **PASS** |
| 28 | `shot_28_dread_coda_grief_lantern` | `P6` | `270f` | `170.6M` | `hidden` | `3` | `0` | `end_pos=(1277, 720)`, hard black `f>=240` | 0 | **PASS** |

---

## Visual Inspection Notes (from `read_file` on every `/var/tmp/tlh_trailer_v2/qa_strips/<clip>.png`)

- **Act I (`shot_01`, `shot_02`, `shot_03`, `shot_05`):**
  - `shot_01_cold_wake`: Re-shot starting at `(460, 719)` with `move_speed=215` after initial capture bumped the right locked door (`f=134–202`). Final strip shows clean exponential bloom from pure black, stride past the weeping fresco arches, and rising vault jump in front of the right stained-glass arch (`f=256`).
  - `shot_02_lantern_boundary`: Fixed typed-array ternary bug and moved `Roach1`/`Mole0` out of the rear lane so `min_hearts=5`. Final strip crisply reads warm illuminated safe zone vs. monochrome outer corridor with `SeamEater0` halted at the rim and forward staff probe at `f=256`.
  - `shot_03_passive_choir_preview`: Fixed player stepping off `Step1A` (which previously triggered Belfry bell text). Final strip keeps Subject 777 inside the safe Light halo firing luminous pebbles into passive `SegmentChoirPreview` on the right (`L=68→68`, zero bell clutter).
  - `shot_05_corpse_consume_hook`: Re-shot with `InputMap` isolation and pinned `Roach0` (`knockback_resistance=1.0`). Crisp `f=7` hitstop slash, corpse consume, and `f=142` glowing-eyed Roach morph moving into `RoachDuctVault`.
- **Act II (`shot_06`, `shot_07`, `shot_09`–`shot_16`):**
  - `shot_06_roach_360_crawl`: Clean vertical wall climb and upside-down ceiling crawl across `RoachDuctVault` (`idle=0`, `min_hearts=5`).
  - `shot_07_bat_sonar_cavern`: Re-shot after adding `_hide_world_feedback_labels()`. Removes `"WEEPING SHRINE"` and `"WRONG BELL ORDER — RESET"` clutter while retaining Bat flight and concentric cyan sonar echo rings lighting `BelfryBell1/2/3`.
  - `shot_09_mole_seam_burst`: Shifted `Mole1` to `x=1420` and extended burrow to `f=112`. Clean subfloor burrow streak and breach (`min_hearts=5`, `idle=0`).
  - `shot_10_rat_predator_sprint`: Initial capture got knocked left to `x=460` by `SpikeBuster0`/`Rat0`. Moved rear obstacles clear and added vault over puddle and `ApexRat0`: final strip sprints full-tilt right (`640→1682`) reverting smoothly at `f=142`.
  - `shot_11_p10_cyan_parry_plate`: First-take hero shot — live electric cyan parry at `f=46` activates `WardenResonantPlate` with radiating rings and riposte cleave (`min_hearts=5`, `hitstop=[46, 127]`).
  - `shot_12_biome_black_lake`: Opening slash across flooded catwalk, vault arc over turquoise vents at `f=89`, zero idle frames.
  - `shot_13_biome_rot_forest`: Double hitstop (`[23, 61]`) cleaving `Stalker0` with `AshWeaver0` poised cleanly ahead on the right.
  - `shot_14_biome_black_ice`: Clean sprint across collapsing frost-rimmed `IceBridge0` plunging past `Skater0/1` (`min_hearts=5`).
  - `shot_15_p23_sonar_shaft`: Mid-fall Bat transform with expanding cyan sonar rings flying past `HollowDiver0` and lighting overhead ice resonant bells.
  - `shot_16_biome_blood_moon`: Re-shot at `L=22→3` with `Stalker0` shifted right so reaching hands are reserved strictly for `shot_17`. Final strip keeps full Blood-Moon sky and scarlet eclipse beams through `f=142`, culminating in an intense chromatic pre-collapse choke glitch at `f=144` bridging into Bar 22 cutoff.
- **Act III (`shot_17`, `shot_19`, `shot_20`, `shot_21`):**
  - `shot_17_zero_light_collapse`: Live `XDimensionDirector` collapse triggered at `f=18` (`L=1.5→0.0`); `f=52` captures skeletal reaching hands clamping in symmetrically while top-left diegetic HUD displays `X-DIM 0` (re-shot cleanly without `[UNBOUND] STATIC PULSE`).
  - `shot_19_null_hound_pebble_decoy`: Pitch-black pebble trail (`f=45`) draws `NullHound0` pounce below player vault (`f=90`), bright hitstop slash (`f=129`), clean upward exit (`f=170`).
  - `shot_20_wick_leech_spike_chain`: Re-shot with tighter horizontal framing (`end_pos=(1399, 361)`); luminous `f=0`/`f=1` melee slash trails, `WickLeech0` & `SpikeBuster0` clash (`f=60`, `f=120`), radial spike burst (`f=179`), and mid-air exit leap (`f=227`).
  - `shot_21_unlit_choir_portal_escape`: Initial capture suffered `deaths=1` from `Stalker0`/`Wraith` adds. Disabled arena adds for clean 1v1 boss framing and removed `[UNBOUND]` label. Final strip shatters The Unlit Choir (`portal_spawn=69`), ignites glowing `XDimensionPortal`, leaps through at `f=135` (`xdim_exit=135`), and explodes into **100% full-color Blood-Moon `P25`** (`f=164`, `f=247`, `f=313`, `end_light=95.94`, `min_hearts=5`, `deaths=0`). *(Note: shipped `unlit_choir_boss.gd:305` logs a benign physics-flush warning when adding the portal inside melee `body_entered`; game code was intentionally left untouched.)*
- **Act IV (`shot_22`–`shot_26`, `shot_28`):**
  - `shot_22_boss_matriarch_tide`: Caustic volley + tide slam + high aerial vaults over `SluiceMatriarchBoss` (`hitstop=[48, 137, 234]`).
  - `shot_23_boss_ratking_rupture`: Crisp `Volatile Rupture` spike-ring AoE blast hitting `ApexRat0` (`f=60`), bone eruption spikes (`f=179`), rising leap exit (`f=227`).
  - `shot_24_boss_choir_cyan_parry`: Re-shot with adds cleared and `UnlitChoirBoss` guided into strike range during `CYAN_LASH_ACTIVE`; landed live cyan parry at `f=95` illuminating pitch-black `P25` (`min_hearts=5`, `hitstop=[95, 147]`).
  - `shot_25_shoebill_p1_parry`: Sonic scream + swooping wing cyan parry at `f=215` with electric sparks directly beneath `HollowShoebillBoss`, transitioning into rising leap (`f=227`).
  - `shot_26_shoebill_sever_p2`: Re-shot with `"TOO THICK"` world prompt suppressed. Iconic `f=60` `WING_SEVER` frame captures crimson/cyan lightning ripping across the severed wing before the eye-stained gallery, followed by severed wing debris, rubble throw, and berserk Phase 2 broken-wing lunge (`hitstop=[49, 98, 395, 420, 505]`).
  - `shot_28_dread_coda_grief_lantern`: Eerie pitch-black `P6` false-checkpoint beacon glow (`f=0`), sweeping betrayal ring (`f=67`), hostile burst telegraph (`f=134`–`f=202`), hard zero-fade smash cut to pure black at `f>=240` (`f=256`).
