# The Lost Husk — Compendium Phase 6 Audit Report

**Date:** 28 December 2026  
**Scope:** Phase 6 ONLY (Roster & Combat Grammar Audit, Darkness Fairness QA, Bestiary/HUD/Playtest Sync, Zero-Leak Check, Intel UHD Gen12 60 FPS Forward+ Audit). Retail exports/zip deferred to Phase 7.  
**Primary Authority:** `docs/PRIMARY_DESIGN_COMPENDIUM.md` (CANON, superseding earlier docs).

---

## 1. Established Roster Audit (9 Enemies — Live Verified Stats)

All Compendium §2 values were verified directly against live `.gd` and `.tscn` files. Zero legacy Guard split scripts or scenes (`guard_stun*`, `guard_dash*`, `guard_push*`) exist anywhere in `scripts/` or `scenes/`.

| # | Enemy | HP | Speed | Damage / Effect | Light Reward | KB Resist / Rule | Verified Key Behavior |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | **Guard** (`guard_enemy.gd`) | `110` (`160` P10 mini-boss override) | `165` | `1 Heart`, `1.2s` stun | `20` | `0.25` | Single unified Guard. Cyan parryable baton swing (`play_parry_glint` + glint VFX). |
| 2 | **Scientist** (`scientist_enemy.gd`) | `100` | `115` | `0 Hearts`, `3.0s` poison @ `5 Light/s` (`15` total) | `20` | `0.0` (enemy); **0 KB to player** | **Sole zero-knockback exception** via syringe (`<= 88px`) or needle dart (`380 px/s`, `1.6s` life). |
| 3 | **Regular Rat** (`regular_rat.gd`) | `35` | `155` (`215` flee) | `1 Heart` + KB | `8` | `0.0` | Flees nearby Apex Rat (`240px`), group `&"rat_prey"`, Rat Form source. |
| 4 | **Cannibal Apex Rat** (`cannibal_apex_rat.gd`) | `85` base (`-4`/stack, min `40`) | `115 + 15*s` | `1 Heart` (`2 Hearts` at `s >= 3`) | `10 + 3*s` | `0.0` | Max `4` stacks, `+1%` scale/stack. Live knockback during `FEEDING` releases prey & clears `is_grabbed`. |
| 5 | **Roach** (`roach.gd`) | `35` | `115` crawl | `1 Heart` + KB | `10` | `0.0` | `MOTION_MODE_FLOATING`, 360-degree surface perimeter crawl (`get_surface_normal()`). |
| 6 | **Mole** (`mole.gd`) | `65` | `185` burrow / `310` charge | `1 Heart` + KB | `15` | `0.0` | Invulnerable underground, `0.65s` visible tremor warning spot before emerge. |
| 7 | **Bat** (`bat.gd`) | `35` | `190` flight / `360` dive | `1 Heart` + KB | `12` | `0.0` | Individual bouncing arcs; verified mid-air `PebbleProjectile` hit & stun. |
| 8 | **Phantom** (`phantom.gd`) | `75` | `175` pursuit | `1 Heart` + KB | `45` | `noclip` (`collision_mask=0`) | `ATTACK_FLASH_DURATION_FRAMES = 3`. Sonar reveal (`alpha ~0.42`). **Fixed:** added proximity + strike audio tells (`PROXIMITY_CUE_RANGE = 195px`, `1.35s` cooldown + strike sting). |
| 9 | **Hollow Shoebill** (`hollow_shoebill_boss.gd`) | `220` P1 / `240` P2 | `220` | Two-phase duel | `100` | Boss | `R12.tscn` intact: P1 wing sweeps/aerial stomp/pebble-return -> wing-sever -> P2 guillotine/rubble. |

---

## 2. Selective `Nine Sols` Telegraph Grammar Audit

Color is **never** used alone to separate parryable from unparryable strikes:
- **`CombatVFX.TelegraphGlintNode` (`scripts/systems/combat_vfx.gd`) — Fixed:** fallback draw now renders a **cyan 4-point cardinal star (`+`) + hollow diamond** for parryable strikes vs. a **crimson diagonal warning `X` + pulsing danger ring** for unparryable strikes.
- **`GuardEnemy` (`scripts/enemies/guard_enemy.gd`):** cyan rim + `TelegraphGlintNode` + `play_parry_glint` audio cue.
- **`HollowShoebillBoss` (`scripts/enemies/hollow_shoebill_boss.gd`):** distinct cyan parryable (`play_parry_glint`) vs. crimson unparryable (`play_unparryable_warn`) glint + rim + animation.
- **`UnlitChoirBoss` (`scripts/enemies/unlit_choir_boss.gd`) — Fixed:** added `spawn_telegraph_glint` calls on `_start_cyan_crest_lash()` and `_start_sound_slam()`, non-color **diamond reticle (`+`)** for cyan parry lash, non-color **heavy diagonal `X` impact cross** for crimson sound slam, and `record_bestiary_kill(&"unlit_choir_boss")` on defeat.

---

## 3. Darkness Fairness QA (Compendium §10.3)

- **12 X-Dimension Sprite Sheets (`assets/art/ch01/xdim/*_sheet.png`):** zero pure black-on-black sheets. All 12 pass `lum >= 0.45 >= 10%` and `lum >= 0.55 >= 5%` opaque pixels.
  - Note: `seam_eater_sheet.png` measured `13.7%` midtone+bright (`lum >= 0.45`) and `5.5%` peak chalk/signal (`lum >= 0.55`/`0.70`), matching its flat architectural-seam silhouette role and confirmed readable in Vulkan captures.
- **16 Rooms Containing X-Dimension Entities (`P2, P5, P6, P10, P11, P14, P16, P17, P18, P19, P20, P21, P22, P23, P25, P26`):** every room mounts `XDimensionDirector` + `LightTrailManager`; every `XDimensionCreature` defines a non-empty `activation_cue`; `GriefLantern` is strictly excluded from `&"light_checkpoint"` and `&"x_dim_portal"`.
- **Checkpoints & Portal Beacon:** `RestCheckpoint` and spawned `XDimensionPortal` punch cleanly through `sanity_darkness.gdshader` with offscreen edge anchors in `XDimensionDirector`.

---

## 4. Bestiary, Field Journal, HUD & Playtest Harness Sync

- **`data/codex/bestiary.json`:** expanded from `18` -> **`30` entries** (`SPECIMEN-19..30`: Core 5, Wave 2 6, `The Unlit Choir` portal boss), all `sheet_path`s verified on disk.
- **`scripts/world/room.gd`:** mapped all 12 X-Dimension `class_name`s into `ENEMY_BESTIARY_IDS` (30/30 coverage), synced `PlayerHUD` X-Dimension state on `_ready()` and signal updates, and added `_exit_tree()` disconnecting all `GameState` autoload signals.
- **`scripts/ui/field_journal.gd`:** updated header to 30 species, added monochrome `X-DIM` / `X-DIM BOSS` badge styles, updated bestiary status footer, added `X-DIMENSION EXCURSIONS` and `THE UNLIT CHOIR` rows to Dossier, guarded `get_node_or_null("/root/GameState")` with `is_inside_tree()`, and added `remove_child(ch)` before `ch.queue_free()` in `_rebuild_dossier()`.
- **`scripts/ui/player_hud.gd`:** added diegetic Visual Bible 02 Zero-Light state indicator (`X-DIM  0` / `PORTAL OPEN` + notched collapsed bar frame + `7x7` hollow eclipse sigil) synced to `GameState.x_dim_state_changed` with clean `_exit_tree()` disconnect. Preserves `is_grace_warning_visible()` API.
- **`playtest/playtest_harness.gd`:** added `--xdim=0|1` and automatic Zero-Light handling for `--light=0`, mapped `XDimensionPortal` -> `"O"` in ASCII grids, and kept default log formatting untouched when `x_dim_active == false` so `smoke.txt` stays **byte-identical**.
- **`verify_phase_i_retail.gd`:** updated expected bestiary count `18` -> `30`.

---

## 5. Zero-Leak, Zero-`await` & Intel UHD Gen12 60 FPS Forward+ Audit

- **Zero-`await` Check:** `rg -n '^\s*[^#].*\bawait\b' scripts/ scenes/` returned empty (`ZERO_AWAIT_OK`). (`await` remains permitted inside `playtest/playtest_harness.gd` only.)
- **Zero-Leak ObjectDB Check:** cycling `R1`, `P14`, `P25`, `FieldJournal`, and `PlayerHUD` yielded **`orphans before=0 after=0`**.
- **Intel UHD Gen12 (48 EUs, 35–45W shared TDP) Preflight:** `check_fedora_budget.sh` confirmed `Intel(R) Graphics (RPL-P)` Mesa ANV Vulkan `1.4.363`, AVX2 OK, 12 threads, `mangohud` installed. *(Optional note: `embree-devel`/`scons` are not installed; this 2D project does not require C++ Embree GI.)*
- **Banned Killer Check:** zero active `SDFGI`, `VoxelGI`, `SSIL`, built-in `VolumetricFog`, `MSAA`, `ReflectionProbe UPDATE_ALWAYS`, or `ALPHA_SCISSOR` anywhere in `project.godot`, `scenes/`, `scripts/`, or `shaders/`. (Only comment/function-name text `"fossil"` matched `ssil` substring inside `pixel_backdrop.gd`.)
- **Shader Loop Cost:**
  - `shaders/sanity_darkness.gdshader`: single-pass analytical cutouts with fixed `const int MAX_TRAILS = 16`, `if (i >= active_trails) break;`, zero multi-pass blur or texture loops.
  - `shaders/dither_fog.gdshader`: closed-form analytical `canvas_item` fog/shaft shader (zero froxel raymarching).

---

## 6. Verification Evidence

- `/usr/bin/godot --headless --path . --check-only --quit`: **exit 0**
- `verify_compendium_p6_audit.gd`: **`VERIFY_COMPENDIUM_P6_AUDIT: OK (0 failures)`**
- Compendium regressions: `p1_xdim`, `p2_core5`, `p3_puzzles`, `p4_wings`, `p5_boss` — **all exit 0**
- Existing regressions: `verify_phase_b_underground.gd`, `verify_phase_d_shoebill.gd`, `verify_phase_i_retail.gd` — **all exit 0**
- Expected legacy supersession note: `verify_phase_a_combat.gd` failed the 4 assertions expecting the superseded 5-second grace instant-death at `Light == 0` (Phase 1 canon replaced it with Zero-Light X-Dimension entry).
- Playtest determinism: `bash playtest/run.sh playtest/smoke.txt` run twice -> **`cmp` byte-identical (`SMOKE_BYTE_IDENTICAL_OK`)**.
- Zero-Light CLI smoke: `bash playtest/run.sh playtest/smoke.txt --room=P14 --light=0` -> boots cleanly at `START R=P14 pos=(180,559) L=0.0 ... xdim=1` with `0` script errors.
- Vulkan Forward+ Visual Inspections (Intel UHD Gen12 `1280x720`):
  - `p6_zero_light_hud.png` — crisp eclipse sigil + `X-DIM  0` collapsed bar + combat light trail.
  - `p6_dense_xdim_p14.png` — `SpikeBuster`, `WickLeech`, and `GraveTender` simultaneously readable in monochrome darkness.
  - `p6_field_journal_bestiary.png` — `BESTIARY (30/30)` with `THE UNLIT CHOIR` (`X-DIM BOSS` badge, reticle preview, clinical copy).
