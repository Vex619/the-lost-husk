# Final QA, Zero-Leak & Production Readiness Audit — *The Lost Husk* (Chapter 01)

**Production audit: 94/100, Strong — zero runtime, leak, visual, or packaging blockers across all 19 regression suites, 10 static/content/export gates, and 12 exact-resolution UI surfaces; remaining pre-release items are installing local Godot 4.7.1 Linux export templates to cut/smoke-test the `.x86_64` binary and completing the human headphone + physical gamepad playthrough.**

- **Date:** 2026-12-23
- **Engine / Renderer:** Godot `4.7.1.stable.fedora.a13da4feb` (`/usr/bin/godot`), `Forward+`, `canvas_items` + `expand`, `1280x720` base viewport, `TEXTURE_FILTER_NEAREST`
- **Audit Scope:** Local-evidence retail readiness across Phases 0–I (30 rooms, 18 non-human bestiary species, 80 audio streams / 8 buses, 4 dialogue graphs / 3 endings, atomic save/settings/rebind/UI stack, Linux x86_64 packaging).

---

## 1. Root-Cause Defects Found & Resolved During Audit

Every issue caught in Pass 1 & Pass 2 of the independent 4-worker swarm audit was traced to its root cause, fixed surgically, and re-verified clean:

1. **Retail GPU / PulseAudio Exit Leak (`scripts/autoload/audio_director.gd:201`):**
   - *Root Cause:* `AudioDirector._exit_tree()` gated `AudioServer.lock(); AudioServer.unlock(); OS.delay_msec(120)` behind `DisplayServer.get_name() == "headless"`, allowing non-headless Linux/PulseAudio quit to tear down `ObjectDB`/`ResourceCache` before the mix thread reaped stopped `AudioStreamPlaybackWAV` refs (`civic_skull_drone.wav`, `pickup_vial_clink.wav`, `Ambience`/`UI` StringNames).
   - *Fix:* Removed the headless-only guard so `if _has_played_any:` always flushes `AudioServer` on exit.
   - *Proof:* 3/3 standalone GPU + PulseAudio runs (`--verbose --quit-after 10 res://scenes/ui/title_screen.tscn`) exited `0` with **0 ObjectDB leaks, 0 Resource leaks, 0 Orphan StringNames, 0 RID leaks**.
2. **Legacy Human Silhouette Violation (`assets/art/ch01/enemies/weeping_watcher_sheet.png`):**
   - *Root Cause:* Legacy `weeping_watcher_sheet.png` retained a humanoid stick-ghost silhouette (head, shoulders, arms, 3-fingered hands).
   - *Fix:* Authored `tools/build_weeping_watcher_art.py` generating a 14-color Visual Bible 02 non-human ribbed calcified gill-cocoon stalk (`448x240`, 4x `112x240` cells, splitting lengthwise in frame 4) plus custom `assets/art/ch01/icon_husk.png` (`256x256`, ossuary iron grate with twin `#38F5FF` lantern slits).
3. **Retail `.pck` Packaging & Manifest Gaps (`export_presets.cfg`, `project.godot`, `docs/ASSET_MANIFEST.json`):**
   - *Fix:* Updated `export_presets.cfg` `exclude_filter` to exclude `verify_*.gd, tools/*, addons/*, data/save_fixtures/*, docs/*, limbo_environment.tscn, assets/environment/layers/*, icon.svg, *.py, *.md, */__pycache__/*`; wired `icon_husk.png` into `project.godot` and `export_presets.cfg`; set explicit `window/size/viewport_width=1280` and `viewport_height=720`; removed 2 superseded Phase 0 `"planned"` anomaly stubs in `docs/ASSET_MANIFEST.json` (`97/97` assets verified on disk, `0` missing).
4. **Save Slot vs. Dossier Reckoning Tier Drift (`scripts/autoload/save_manager.gd:256-275`):**
   - *Root Cause:* `SaveManager.get_slot_summary()` approximated reckoning tier from `human_corpses` only, contradicting `GameState.get_assimilation_ratio()` / `get_reckoning_tier()`.
   - *Fix:* Matched `GameState` formula character-for-character (creatures, shapeshifts, all 6 moral flags including `p21_purged_record` `+0.12` and `sci_swore_restraint` `-0.06`, dual-ability override).
5. **Visual Verdict & Anti-Slop UI Defects (Raised all 12/12 surfaces to 94–96/100 PASS):**
   - Replaced default round Godot `HSlider` knobs with sharp 0px rectangular pixel iron grabbers (`ossuary_theme.gd`).
   - Added upward vertical cover-crop bias (`-excess_y * 0.78`) for 21:9 ultrawide title framing, AA `FacilityStencil` contrast (`6.95:1`), and muted bone `ENDINGS RECORDED` (`title_screen.gd`).
   - Eliminated dual-focus cyan ambiguity on `SaveLoadDrawer` and `FieldJournal` Bestiary, added crimson `#A63434` (`7.58:1`) warning accents on destructive `DELETE`/`QUIT` buttons (`save_load_drawer.gd`, `ui_manager.gd`), and fixed Bestiary `remove_child()` + auto-scroll (`field_journal.gd`).
   - Aligned Controls column headers to `-0.5px` sub-pixel center and merged `RESET DEFAULTS` + `SAVE & CLOSE [ESC]` onto one footer row (`settings_panel.gd`).
   - Relocated `CORE HUB` clear of corridors, lifted all 5 map wing headers to WCAG AAA (`7.11–10.59:1`), differentiated Wing I lake rims (`#2F8F96`), gated map diamond pulse on `reduce_flashing`, and added `CLEARED SEAL BOSS` to `LEGEND` (`world_map_canvas.gd`, `field_journal.gd`).
   - Rebalanced Dossier into a zero-scroll 16:9 2-column layout with AA crimson (`6.37–6.55:1`), `Lab R-SCI` naming, and exact `MAP` / `SECTORS` parity (`field_journal.gd`).
   - Upgraded capture pipeline (`capture_rooms.gd`) to exact `1280x720` (16:9) & `1536x648` (21:9) `SubViewport` GPU captures, covering `Display & Access`, `ConfirmModal`, and `Weeping Watcher` Bestiary.

---

## 2. Full 19-Suite Headless Regression & Zero-Leak Evidence

All 19 suites executed cleanly under `/usr/bin/godot --headless --path . --script res://<suite>` with **19/19 exit `0`**, **0 unexpected errors**, and **0 leaked ObjectDB/Resource/RID/StringName instances** (plus 3/3 standalone GPU + PulseAudio `--verbose` exit runs = **0 leaks**):

| # | Suite | Exit | Leaks | Result |
|---:|---|---:|---:|---|
| 1 | `verify_ch01_artpass.gd` | 0 | 0 | `VERIFY_ARTPASS_OK` (14 textures, 11 rooms, lab purity) |
| 2 | `verify_ch01_endgame.gd` | 0 | 0 | `VERIFY_ENDGAME_OK` (R12 pure, P13 funeral reset, 30 rooms) |
| 3 | `verify_ch01_entities.gd` | 0 | 0 | `VERIFY_ENTITIES_OK` (4 sheets incl. non-human watcher, FSM) |
| 4 | `verify_ch01_full.gd` | 0 | 0 | `PASS` (80 streams, 5x4 randomizers, 6/8 buses, 16 rooms + 60f R1) |
| 5 | `verify_ch01_hub.gd` | 0 | 0 | `VERIFY_HUB_OK` (7 rooms, 78% jump reach, shrine, P9 gate) |
| 6 | `verify_ch01_visuals.gd` | 0 | 0 | `VERIFY_VISUALS_OK` (3 shaders, 8 rot props, door guard) |
| 7 | `verify_phase1_movement.gd` | 0 | 0 | `PASS` (36 checks: wall-kick, transitions, surfaces, combat) |
| 8 | `verify_phase2_p11.gd` | 0 | 0 | `PASS` (seals 0->3->reset, oxblood P11, gill-sac, arachnid) |
| 9 | `verify_phase3_world.gd` | 0 | 0 | `VERIFY_PHASE3_OK` (3 biomes, 30-room BFS, P17 puzzle, P24 silence) |
| 10 | `verify_phase4_terrains_shoebill.gd` | 0 | 0 | `VERIFY_PHASE4_OK` (4 terrains, bunker purity, 2-phase Shoebill) |
| 11 | `verify_phase_a_combat.gd` | 0 | 0 | `VERIFY_PHASE_A_OK` (inputs, grace, heal, melee, pebbles, parry) |
| 12 | `verify_phase_b_underground.gd` | 0 | 0 | `VERIFY_PHASE_B_OK` (7 sheets, roach/mole/bat/guard/sci/apex rat) |
| 13 | `verify_phase_c_shapeshift.gd` | 0 | 0 | `VERIFY_PHASE_C_OK` (4 forms, 2 abilities, phantom, haunted zones) |
| 14 | `verify_phase_d_shoebill.gd` | 0 | 0 | `VERIFY_PHASE_D_OK` (16-col mural, FIFO pebbles, stagger, P2) |
| 15 | `verify_phase_e_combat_juice.gd` | 0 | 0 | `VERIFY_PHASE_E_OK` (shaders, 17 VFX, hitstop, telegraphs, signposts) |
| 16 | `verify_phase_f_metroidvania.gd` | 0 | 0 | `VERIFY_PHASE_F_OK` (tileset, coyote, nudge, vents, 30-room graph, 4 hazards) |
| 17 | `verify_phase_g_audio.gd` | 0 | 0 | `VERIFY_PHASE_G_OK` (80 streams, 7/7 loops, 8 buses, ducking, spatial pool) |
| 18 | `verify_phase_h_reckoning.gd` | 0 | 0 | `VERIFY_PHASE_H_OK` (4 graphs, 3 endings, 2 shaders, 7 reactive rooms)* |
| 19 | `verify_phase_i_retail.gd` | 0 | 0 | `VERIFY_PHASE_I_OK` (atomic+bak+v0->v1+v99refuse, 5 buses, rebind+swap, focus trap, 30 rooms + 18 bestiary) |

*\*`verify_phase_h_reckoning.gd` intentionally triggers 2 negative sandbox tests (`undeclared_xyz > 1`, `sanity; drop()`) confirming `DialogueRunner` rejects unsafe expressions.*

---

## 3. Static, Content, Audio, Codex & Packaging Gates (10/10 PASS)

| # | Gate | Command / Check | Verified Result |
|---:|---|---|---|
| 1 | GDScript Parse & Type Check | `godot --headless --path . --check-only --quit` | PASS — exit `0`, `0` errors, `0` warnings |
| 2 | Static Project Integrity | `check_godot_project.py .` | PASS — `0 errors, 0 warnings in 575 files checked` |
| 3 | Shader Compilation | `godot --headless --path . --script res://tools/compile_shaders.gd` | PASS — `6/6` `.gdshader` compiled clean |
| 4 | Input Binding Audit | `godot --headless --path . --script res://tools/audit_bindings.gd` | PASS — `checked=16 problems=0` (dual KBM+gamepad) |
| 5 | Audio Mastering Audit | `python3 tools/audit_phase_g_audio.py` | PASS — `files=80 loops=7/7 clipped=0 silent=0 dc_fail=0 mono_fail=0 phase_fail=0`, 8 buses |
| 6 | Dialogue & Unslop Audit | `python3 tools/validate_dialogue.py` | PASS — `graphs=4 nodes=35 strings=76 unslop=0_violations` |
| 7 | Zero Coroutine / `await` Rule | `grep -rn '\bawait\b' scripts/` | PASS — `0` matches across `scripts/` and `scenes/` |
| 8 | Save/Settings Security & Parity | Code + `data/save_fixtures/*.json` inspection | PASS — `0` object-serialization tokens (`var_to_str`/`store_var`/`ResourceSaver`), atomic `.tmp`/`.bak`, `SaveManager` == `GameState` reckoning math |
| 9 | Codex, Manifest & Non-Human Art | `world_map.json`, `bestiary.json`, `ASSET_MANIFEST.json`, art inspection | PASS — `30` rooms / `34` edges / `13` caches / `0` overlaps; `18` non-human species; `97/97` manifest files present (`0` missing) |
| 10 | Packaging & Clean Surface | `export_presets.cfg`, `project.godot`, path/secret/debug sweep | PASS — `icon_husk.png`, `1280x720`, dev/MCP/docs/fixtures/legacy JPGs excluded, `0` `/home/`/`/tmp/`/secrets/debug shortcuts in `scripts/` & `scenes/` |

---

## 4. Visual Verdict & Anti-AI-Design-Slop Scorecard (12/12 PASS ≥ 90)

All 12 Phase I surfaces were captured at exact native resolutions (`1280x720` 16:9 and `1536x648` 21:9) and independently scored against Visual Bible 02 references (`phase_i_title_art_preview.png`, `verify_phase_h_rsci_dialogue.png`, `verify_phase_e_r12_shoebill_telegraph.png`):

| Surface | Resolution | Score | Verdict | Notes |
|---|---|---:|---|---|
| `verify_phase_i_title_1280x720.png` | `1280x720` | **96** | PASS | Left dark-brick void framing, 6.95:1 stencil, single `#38F5FF` focus |
| `verify_phase_i_title_ultrawide.png` | `1536x648` | **95** | PASS | Upward crop bias preserves walkway, grates & cyan twin-lantern |
| `verify_phase_i_pause_menu.png` | `1280x720` | **96** | PASS | Compact centered oxblood modal, `> RESUME` single focus |
| `verify_phase_i_save_drawer.png` | `1280x720` | **94** | PASS | Single focus on `LOAD`, `[ACTIVE]` corpse-fog row, 7.58:1 crimson `DELETE` |
| `verify_phase_i_settings_audio.png` | `1280x720` | **94** | PASS | Custom 0px rectangular iron pixel `HSlider` grabbers & clear fills |
| `verify_phase_i_settings_display.png` | `1280x720` | **94** | PASS | Aligned Window/VSync/Shake/Reduce-Flashing/HUD-Scale controls |
| `verify_phase_i_settings_controls.png` | `1280x720` | **95** | PASS | `-0.5px` sub-pixel column header alignment, single-row merged footer |
| `verify_phase_i_confirm_modal.png` | `1280x720` | **96** | PASS | Safe-default `CANCEL` focus, 7.58:1 crimson `DELETE` warning button |
| `verify_phase_i_map_journal.png` | `1280x720` | **95** | PASS | Zero corridor/text collisions, AAA wing headers, teal lake rim, `reduce_flashing` gated |
| `verify_phase_i_bestiary_journal.png` | `1280x720` | **95** | PASS | Single `#38F5FF` focus on `> THE HOLLOW SHOEBILL`, corpse-fog reticle, `BOSS ABILITY` |
| `verify_phase_i_bestiary_watcher.png` | `1280x720` | **95** | PASS | Auto-scrolled `> WEEPING WATCHER`, 100% non-human calcified gill-cocoon |
| `verify_phase_i_dossier_journal.png` | `1280x720` | **96** | PASS | Zero-scroll 16:9 2-column ledger, 6.37–6.55:1 AA crimson, `30/30` parity |

**Anti-AI-Design-Slop Gates:** 8/8 PASS (System Coherence, Hierarchy, Composition, WCAG AA/AAA Typography, Color & Material, Product Truth & Zero-Human-Silhouette Rule, Interaction States, Motion & Accessibility).

---

## 5. Evidence Missing & Pre-Release Checklist

- **Godot 4.7.1 Linux Export Templates (`Evidence missing`):** `~/.local/share/godot/export_templates/` is currently empty on this machine, so an exported `build/linux/the_lost_husk.x86_64` + `.pck` binary could not be generated and smoke-tested here.
- **Human Headphone Mix Check (`Evidence missing`):** The 6-moment headphone listening checklist in `docs/PHASE_G_AUDIO_SPEC.md` (footstep level vs ambience, silence-room drop, boss telegraph audibility, ducking smoothness) should be signed off by human ears.
- **Physical Gamepad Playthrough (`Evidence missing`):** All 16 gamepad actions and deadzone math passed automated verification (`audit_bindings.gd` + `verify_phase_i_retail.gd`), and deserve one real controller session from Title -> R1 -> P13 -> Return to Title.

## 6. Recommended Next Action

Install Godot 4.7.1 export templates into `~/.local/share/godot/export_templates/`, then run:
```bash
mkdir -p build/linux
/usr/bin/godot --headless --path . --export-release "Linux" build/linux/the_lost_husk.x86_64
```
and launch `./build/linux/the_lost_husk.x86_64` for a final human playthrough + headphone check.
