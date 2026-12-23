# Phase H Narrative and Technical Report

## Scope

Phase H adds branching moral reckoning, reactive bunker mutations, two shader updates, and three distinct Chapter 01 endings in P13. Every script uses strict GDScript 2.0 static typing with zero coroutines (`await`).

## Dialogue Architecture

Four JSON graphs live in `data/dialogue/ch01_graphs.json` with localized text in `data/dialogue/strings_en.json`:

1. `scientist_rsci` (`R_SCI`, `Scientist`): grounds Subject 777, the breathing oxblood walls, the P5 cistern bell, and the choice between restraint (`sci_swore_restraint`), hunger (`sci_confessed_hunger`), or asking about earlier subjects (`sci_asked_origin`). Branches when `human_corpses >= 2`, `seals >= 1`, or `sanity < 40`.
2. `voss_p6` (`P6`, `TechnicianVoss`): grounds the broken cistern lift, the P10 override key, and inward-shifting masonry. Branches on `has_boss_key`, `seals >= 2`, `rat_king_dead`, `human_corpses >= 2`, or `sanity < 40`. Choices record `voss_confronted_dome`, `voss_embraced_shift`, or `voss_kept_silence`.
3. `quarantine_log_p21` (`P21`, `LogTerminal`): grounds Subjects 01 through 12 (paying off the wall tally in P13), the Shoebill transfer to R12, and biometric assimilation drift. Choices record `p21_purged_record` or `p21_copied_schematic`.
4. `archive_terminal_r17` (`R17`, `ArchiveTerminal`): checks run assimilation (`assimilation_pct >= 65` or `human_corpses >= 4`). High assimilation triggers biometric rejection (`r17_rejected_specimen`). Otherwise the terminal shows the stacked four-floor shaft plan beneath the painted parapet dome and offers `RECORD WITNESS LOG` (`true_ending_witnessed = true`) or `SEAL ARCHIVE AND WALK BLIND` (`true_ending_witnessed = false`).

`scripts/systems/dialogue_runner.gd` runs all graphs with a hand-written tokenizer and recursive-descent evaluator. Undeclared variables and illegal tokens fail closed without calling `eval()`. `scripts/ui/dialogue_box.gd` renders a layer-15 bottom-third panel using Visual Bible 02 colors (`#040305`, `#371921`, `#170A0F`, `#16211E`, `#32423B`, `#38F5FF`). While `GameState.dialogue_active` is true, `PlayerFSM._physics_process` pauses movement and input.

`tools/validate_dialogue.py` validates graph structure, targets, expressions, reachability, profile walks, string completeness, and unslop rules (`DIALOGUE_VALID_OK: graphs=4 nodes=35 strings=76 unslop=0_violations`).

## Moral Reckoning Formula

`scripts/autoload/game_state.gd` computes `get_assimilation_ratio()` clamped to `[0.0, 1.0]`:

- `human_corpses_consumed * 0.16`
- `min(consumed_creature_count * 0.04, 0.20)`
- `min(shapeshift_count * 0.02, 0.14)`
- `sci_confessed_hunger` `+0.10`, `voss_embraced_shift` `+0.10`, `p21_purged_record` `+0.12`
- `sci_swore_restraint` `-0.06`, `voss_confronted_dome` `-0.05`, `p21_copied_schematic` `-0.06`

Tiers from `get_reckoning_tier()`:

- Tier `0` (Intact): default state. Preserves original Scientist, Voss, and low-sanity whisper lines.
- Tier `1` (Fractured): ratio `>= 0.25` or `human_corpses >= 2`.
- Tier `2` (Consumed): ratio `>= 0.65`, `human_corpses >= 4`, or both `static_pulse` and `volatile_rupture` unlocked.

## Shaders and Reactive Bunker

- `shaders/sanity_darkness.gdshader` adds `assimilation_vein` (stepped 6 FPS oxblood veins masked strictly to the outer vignette ring) and `witness_clarity` (cold verdigris midtone cooling). Both default to `0.0`.
- `shaders/bunker_memory_wall.gdshader` drives `ReactiveMemoryPlate` (`assets/art/ch01/murals/bunker_memory_seepage.png`, 256x256, binary alpha, zero flora, zero human silhouettes) with 2x2 Bayer thresholding against `memory_stage` and tint blending toward `assimilation`.
- Reactive rooms: `R1`, `R_SCI`, `P5`, `P6`, `P11`, `P21`, `R17`. Clinical rooms `P11`, `P20`, `P21`, `R12`, `R17` keep zero wild flora.
- `P5` keeps `max_radius == 0.72` and no `ReactiveMemoryPlate` on a clean tier-0, stage-0 state.
- `HallucinationDirector` keeps its `>= 14s` cooldown and `<= 0.24` flash alpha cap, switching whisper pools for tier 1, tier 2, and Witness runs.

## Ending Matrix in P13

| Ending ID | Unlock Rule | Reveal Plate | Wall Tally | Fissure Light |
| --- | --- | --- | --- | --- |
| `the_false_horizon` | Default when neither II nor III triggers | `false_horizon_shafts.png` | `11  12  13  --` | Pale ash (`#B8C2BD`) |
| `the_new_specimen` | Tier `2` (overrides Witness flag) | `ending_specimen_plate.png` (15+1 opaque colors, 79.2% dark floor) | `11  12  13  777` | Warning red (`#A63434`), 3 unblinking eyes, 0.22s shadow lag |
| `witness_of_the_cage` | Tier `< 2`, `true_ending_witnessed`, plus (`p21_quarantine_log` or `human_corpses < 3` or `caches >= 2`) | `ending_witness_plate.png` (12 opaque colors, 85.9% dark floor) | `01..13  RECORDED` | Cold stone (`#32423B`), `witness_clarity = 0.45` on reveal |

All three endings keep the `CHAPTER 01: THE SUNKEN HUSK -- COMPLETE` header for `verify_ch01_endgame.gd` compatibility, display a framed Visual Bible 02 End Card with run ledger (`DEATHS`, `CORPSES`, `SEALS`, `CACHES`, `RAT KING`), and reset all Phase H fields cleanly via `GameState.reset_run()`.

## Asset Manifest

`tools/build_phase_h_ending_art.py` generated three assets and updated `docs/ASSET_MANIFEST.json` to `total_assets: 97`:

- `assets/art/ch01/murals/ending_specimen_plate.png` (`1280x720`, 4x nearest from `320x180`, 16 opaque colors, 79.2% dark floor)
- `assets/art/ch01/murals/ending_witness_plate.png` (`1280x720`, 4x nearest from `320x180`, 12 opaque colors, 85.9% dark floor)
- `assets/art/ch01/murals/bunker_memory_seepage.png` (`256x256`, 2x nearest from `128x128`, 5 opaque colors, binary alpha `{0, 255}`)
