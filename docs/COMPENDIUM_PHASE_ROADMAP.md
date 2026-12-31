# THE LOST HUSK - 7-Phase Compendium Implementation Roadmap

**Primary Authority:** `docs/PRIMARY_DESIGN_COMPENDIUM.md` (supersedes earlier design docs wherever they conflict).  
**Rule:** Execute ONE phase per fresh thread in `/home/dharmishthantal/the-lost-husk`. Never jump ahead into later phases.

---

## Codebase Gap Summary (Baseline Before Phase 1)

| System / File | Current State (Legacy) | Target State (Compendium Canon) |
| :--- | :--- | :--- |
| `scripts/player/player_fsm.gd` (`_update_sanity`, lines 1087-1114) | `sanity <= 0.0` triggers 5s grace countdown then `State.DEATH`. | `sanity <= 0.0` triggers Zero-Light transition beat (`short_silence`, deepen grayscale, hand animation) and activates hostile X-Dimension (`x_dim_active = true`). No 5s grace instant-death. |
| `scripts/autoload/game_state.gd` | Tracks `sanity`, `hearts`, flags, seals, endings; no X-Dimension state. | Adds `x_dim_active`, `x_dim_transition_count`, `x_dim_boss_dead`, `x_dim_portal_open`, `light_radius_px`, `set_x_dim_active()`, `exit_x_dim_to_normal()` (restores `100%` Light). |
| `scripts/world/sanity_pickup.gd` & `notify_enemy_killed()` | Always restore Light. | Blocked from restoring Light while `x_dim_active == true`. Normal world (`Light > 0`) keeps normal kill Light rewards; consuming corpses NEVER restores Light. |
| `scripts/world/rest_checkpoint.gd` | Restores hearts/sanity & saves checkpoint. | Also exits Zero-Light (`x_dim_active = false`), resets Light to `100%`, and remains visibly readable in darkness. |
| `shaders/sanity_darkness.gdshader` | Radial darkness + vignette + 5s `grace_grayscale`. | Dual-world split: Normal world inside Light radius; monochrome X-Dimension outside Light radius; full dark/monochrome collapse at `Light == 0`; renders up to a fixed cap of temporary combat light-trail cutouts/reveals without multi-pass blur (Intel UHD 60 FPS safe). |
| `scripts/player/melee_slash.gd`, `shard_projectile.gd`, `pebble_projectile.gd` | Visual sparks/trails only; no illumination reveal or sound event bus. | Register temporary local light trails in `LightTrailManager` (reveals local slice of geometry, never restores Light protection) and emit sound impulses (`emit_sound_event`) for bounded ecology. |
| `scripts/world/room.gd` & `scripts/environment/level_controller.gd` | No X-Dimension director or light-trail uploader. | Mount `XDimensionDirector` + `LightTrailManager`; push safe Light radius and trail uniforms each frame; keep `R1`/`P1` Light drain pause intact. |
| `scripts/enemies/` | Existing Ch01 & biome roster; zero X-Dimension Core 5 / Wave 2 / Portal Boss. | Add shared `XDimensionCreature` base contract (`scripts/enemies/x_dim_creature.gd`), Core 5 (Phase 2), Wave 2 + `The Unlit Choir` + `XDimensionPortal` (Phase 5). |
| `scripts/puzzles/` *(new)* | Existing `gear_switch.gd`, `perception_secret.gd`, `mole_burrow_seam.gd`, `crumble_bridge.gd`, `vertical_updraft.gd`, `bat_sonar_ceiling.gd`. | Add 6 reusable native-rule puzzle primitives (Phase 3) and wire Hub + Wing I-IV curated concepts (Phases 3 & 4). |
| `data/codex/bestiary.json` & `scripts/ui/` | Ch01 bestiary, Light bar, no Zero-Light state. | Sync Zero-Light HUD state, X-Dimension bestiary entries, and `playtest/` harness determinism (Phase 6). |

---

## Phase Overview Matrix

| Phase | Focus | Model Setting | Core Verification Gate |
| :--- | :--- | :--- | :--- |
| **Phase 1** | X-Dimension Core, Zero-Light Transition & Combat Light Trails | `Orchestrator Neon xhigh with Executor Helium xhigh` | `--check-only`, `verify_compendium_p1_xdim.gd`, `playtest/run.sh` determinism, Vulkan PNGs (`Light > 0` vs `Light == 0` + trail) |
| **Phase 2** | Core 5 X-Dimension Creatures, 6 Sound Cues & Bounded Ecology | `Orchestrator Neon xhigh with Executor Helium xhigh` | `--check-only`, `verify_compendium_p2_core5.gd`, audio cue check, monochrome silhouette PNG QA |
| **Phase 3** | Native-Rule Puzzle Primitives + Hub & Wing I/II Puzzles | `Orchestrator Neon xhigh with Executor Helium xhigh` | `--check-only`, `verify_compendium_p3_puzzles.gd` (no softlocks, corpse trade-off, parry plate), playtest smoke |
| **Phase 4** | Wing III/IV Puzzles, R12 Arena Machinery & X-Dim Secret Routes | `Helium xhigh` | `--check-only`, `verify_compendium_p4_wings.gd`, playtest determinism, Vulkan screenshots of `R12`/`P25`/`P23` |
| **Phase 5** | Wave 2 X-Dim Creatures + Portal Boss (`The Unlit Choir`) & Portal | `Neon xhigh` | `--check-only`, `verify_compendium_p5_boss.gd` (full defeat -> portal -> `100%` Light), PNG QA |
| **Phase 6** | Roster/Parry Audit, Darkness Fairness, Codex/HUD & 60 FPS Audit | `Orchestrator Neon xhigh with Executor Helium xhigh` | `--check-only`, `verify_compendium_p6_audit.gd`, `playtest/` determinism x2, zero-leak & Intel UHD budget check |
| **Phase 7** | Linux/Windows Exports, `PLAYTEST.md` & `<30MB` Playtest Zip | `Carbon high` | Export success logs, zip `<30MB` without excluded dirs/keys, `--check-only` |

---

## Phase 1 - X-Dimension Core, Zero-Light State Transition & Temporary Combat Light Trails

- **Model Setting:** `Orchestrator Neon xhigh with Executor Helium xhigh`
- **Skills:** `/godot-core /godot-shaders /igpu-60fps-godot-architect /statechart /physics-tuning /game-feel /godot-gdscript-headless-testing /karpathy-guidelines /verification-before-completion`
- **Why this model:** Cross-cutting architecture spanning `GameState`, `PlayerFSM`, `LevelController`, `BunkerRoom`, `RestCheckpoint`, `SanityPickup`, `sanity_darkness.gdshader`, combat projectiles/slashes, and new `XDimensionDirector` + `LightTrailManager`; Neon locks invariants and GPU-safe shader math, Helium executes cleanly across all files.
- **Deliverables:**
  - `scripts/autoload/game_state.gd`: `x_dim_active`, `x_dim_transition_count`, `x_dim_boss_dead`, `x_dim_portal_open`, `light_radius_px`, `x_dim_state_changed(active: bool)` signal, `set_x_dim_active()`, `exit_x_dim_to_normal()` (restores `100%` Light).
  - `scripts/systems/light_trail_manager.gd` *(new)*: Fixed ring-buffer of temporary world-space illumination trail segments (from `MeleeSlash`, `ShardProjectile`, `PebbleProjectile`) + `emit_sound_event(world_pos: Vector2, intensity: float, kind: StringName)` bus for bounded ecology (consumed in Phase 2).
  - `scripts/systems/x_dimension_director.gd` *(new)*: Owns the Zero-Light transition beat (`short_silence` drop, grayscale deepen, diegetic hand/reach overlay animation, delayed threat ambience return), safe Light boundary geometry query (`is_inside_safe_light(world_pos: Vector2) -> bool`), and checkpoint destination beacon readability in darkness.
  - `scripts/player/player_fsm.gd`: Replace the 5-second grace instant-death in `_update_sanity()` with Zero-Light entry via `GameState.set_x_dim_active(true)`. Keep `R1`/`P1` Light drain paused until first entry to `P2`.
  - `scripts/world/sanity_pickup.gd` + `GameState.notify_enemy_killed()`: Block Light restoration while `x_dim_active == true`. Preserve normal-world kill Light rewards; consuming corpses never restores Light.
  - `scripts/world/rest_checkpoint.gd`: Exit Zero-Light via `exit_x_dim_to_normal()`, keep checkpoint readable as a dim anchor in darkness.
  - `scripts/player/melee_slash.gd`, `shard_projectile.gd`, `pebble_projectile.gd`: Emit temporary light trails and sound events (`melee_swing`, `shard_fire`, `pebble_impact`).
  - `shaders/sanity_darkness.gdshader` + `scripts/environment/level_controller.gd` + `scripts/world/room.gd`: Monochrome X-Dimension exterior outside active Light radius when `Light > 0`; collapsed deep monochrome at `Light == 0`; fixed-array analytical light-trail cutouts (zero multi-pass blur, Intel UHD 60 FPS safe).
- **Mandatory Gate:** `/usr/bin/godot --headless --path . --check-only --quit`, new `verify_compendium_p1_xdim.gd` proving (a) Zero-Light enters X-Dimension instead of dying after 5s, (b) `R1` 90s idle still survives, (c) `SanityPickup` / normal kills do not restore Light in Zero-Light, (d) `RestCheckpoint` exits Zero-Light at `100%` Light, (e) melee/shard/pebble spawn finite decaying trails; `playtest/run.sh playtest/smoke.txt` x2 identical; Vulkan screenshots of `Light > 0`, `Light == 0`, and active combat trail.

### Fresh-Thread Prompt (Phase 1)
```text
/godot-core /godot-shaders /igpu-60fps-godot-architect /statechart /physics-tuning /game-feel /godot-gdscript-headless-testing /karpathy-guidelines /verification-before-completion

Read `AGENTS.md`, `docs/PRIMARY_DESIGN_COMPENDIUM.md`, and `docs/COMPENDIUM_PHASE_ROADMAP.md` first. `docs/PRIMARY_DESIGN_COMPENDIUM.md` is the superseding primary design authority.

Execute **Phase 1 only**: X-Dimension Core, Zero-Light State Transition, and Temporary Combat Light Trails. Do NOT implement Core 5 enemies (Phase 2), puzzle primitives (Phase 3), Wave 2 enemies, or the Portal Boss (Phase 5).

Required implementation:
1. Update `scripts/autoload/game_state.gd` to track `x_dim_active`, `x_dim_transition_count`, `x_dim_boss_dead`, `x_dim_portal_open`, `light_radius_px`, signal `x_dim_state_changed(active: bool)`, `set_x_dim_active(active: bool)`, and `exit_x_dim_to_normal()` (restores Light to `100%` and clears `x_dim_active`). Keep save/load round-trips clean.
2. Create `scripts/systems/light_trail_manager.gd`: fixed-size ring buffer of decaying world-space light-trail segments (zero dynamic allocations per frame, zero multi-pass shaders) plus a room-scoped sound-event signal/ring (`emit_sound_event(world_pos, intensity, kind)`) ready for Phase 2 ecology.
3. Create `scripts/systems/x_dimension_director.gd`: handles the Zero-Light transition beat (brief `short_silence` ambience drop, deepening monochrome/grayscale, brief diegetic hand animation, distant activation cue, tense audio return), exposes `is_inside_safe_light(world_pos: Vector2) -> bool`, and keeps Light Checkpoints faintly readable in darkness.
4. Update `scripts/player/player_fsm.gd` (`_update_sanity()`): replace the legacy 5-second grace instant-death with entering the X-Dimension when Light hits `0`. Preserve the `R1`/`P1` Light drain pause until first entry to `P2`.
5. Block ordinary `SanityPickup` (`scripts/world/sanity_pickup.gd`) and `GameState.notify_enemy_killed()` from restoring Light while `x_dim_active` is `true`. Preserve normal-world kill Light rewards; consuming corpses must never restore Light. Make `scripts/world/rest_checkpoint.gd` call `exit_x_dim_to_normal()` on entry.
6. Register temporary light trails and sound events from `scripts/player/melee_slash.gd`, `scripts/player/shard_projectile.gd`, and `scripts/player/pebble_projectile.gd`. Temporary trails reveal local geometry only and must never restore Light protection or permanently illuminate rooms.
7. Update `shaders/sanity_darkness.gdshader`, `scripts/environment/level_controller.gd`, and `scripts/world/room.gd`: render the X-Dimension as monochrome outside the active Light radius when `Light > 0`, collapse to deep monochrome darkness at `Light == 0`, and punch analytical temporary light-trail reveals through the darkness shader using a fixed uniform array (Intel UHD Gen12 60 FPS Forward+ budget, zero `SDFGI`/`VoxelGI`/`SSIL`/`VolumetricFog`/`MSAA`).
8. Respect strict GDScript 2.0 static typing and zero `await`/coroutines in all shipped `scripts/` and `scenes/`. Keep `R1..R17`/`P1..P27` structure intact.

Verification required before finishing:
- Run `/usr/bin/godot --headless --path . --check-only --quit` (must exit 0).
- Create and run headless `verify_compendium_p1_xdim.gd` asserting: Zero-Light enters X-Dimension instead of dying after 5s, `R1` idle survives 90s, `SanityPickup` and normal kills cannot restore Light during `x_dim_active`, `RestCheckpoint` restores `100%` Light and exits `x_dim_active`, `MeleeSlash`/`ShardProjectile`/`PebbleProjectile` register decaying light trails and sound events, and `SaveManager` round-trips `x_dim_active`.
- Run `playtest/run.sh playtest/smoke.txt` twice and confirm identical output.
- Capture and visually inspect Vulkan screenshots of `Light > 0` (monochrome exterior), `Light == 0` (collapsed Zero-Light with readable checkpoint), and active combat light trail.
```

---

## Phase 2 - Core 5 X-Dimension Creatures, Sound Language & Bounded Ecology

- **Model Setting:** `Orchestrator Neon xhigh with Executor Helium xhigh`
- **Skills:** `/swarm /game-ai /ai-behavior-trees-utility-ai /create-game-assets /anidoodle /audio-design /godot-audio /real-sfx /godot-nodes-scenes /visual-verdict /verification-before-completion`
- **Why this model:** Neon designs the shared `XDimensionCreature` base contract, monochrome silhouette specs, 6 canonical §10.2 sound cues, and ecology wiring; Helium + `/swarm` builds all 5 Core creatures, pixel sprite sheets, mastered audio cues, and safe teach-first placements in parallel.
- **Deliverables:**
  - `scripts/enemies/x_dim_creature.gd` *(new base class)*: Passive outside Light radius (`Light > 0`, **never crosses into safe Light boundary**, idle/patrol/sleep/feed/groom behavior), attackable from inside Light, immediate posture/rhythm shift on `x_dim_active`, monochrome non-black-on-black readable silhouettes, respects `reduce_flashing` and Guardrails #25-40.
  - 5 Core creatures + `.tscn` + pixel-art sprite sheets (`assets/art/ch01/xdim/`, `TEXTURE_FILTER_NEAREST`):
    1. `segment_choir.gd` (`P5` passive preview + `P25`/`P26`): aerial looping segments, countable pale/separated vulnerable segments, pebble stagger, melee low-pass punish (`segment_rattle`).
    2. `spike_buster.gd` (`P6`, `P14`, `P22`): dormant mineral crawler, inflate/anchor/radial burst, delayed death fuse (`death_rattle`) that **damages nearby X-Dimension creatures**.
    3. `wick_leech.gd` (`P14`, `P16`): pale parasite drifting toward trails, stopping at safe boundary, following newest light trail to origin and lashing at Zero-Light (visible tracking delay).
    4. `null_hound.gd` (`P11`, `P20`): eyeless four-limbed sound hunter (`dry_click`), triangulates footsteps/swings/pebbles, non-homing committed pounce toward last heard position.
    5. `seam_eater.gd` (`P2`, `P10`): flat many-legged crack ambusher (`stone_scrape`), travels architectural seams, directional crack tell, short snap and retreat.
  - 6 canonical §10.2 mastered WAVs (`assets/audio/ch01/xdim/`, registered in `AudioDirector`): `dry_click`, `low_inhale`, `stone_scrape`, `segment_rattle`, `short_silence`, `death_rattle` (wire `short_silence` into Phase 1 transition beat if placeholder was used).
  - Bounded room-scoped ecology hook-ups (`Wick Leech -> light trail`, `Spike Buster -> X-Dimension creature friendly-fire`, `Null Hound -> noise/pebble decoy`, plus light-flee/vibration/sonar stimulus checks on existing `Roach`/`Mole`/`Bat` where safe).
  - Safe teach-first placement in `P2`, `P5`, `P6`, `P10`, `P11`, `P14`, `P16`, `P20`, `P22`, `P25`, `P26` (verify each creature alone first before pairing).
- **Mandatory Gate:** `--check-only` exit 0, `verify_compendium_p2_core5.gd` testing safe boundary enforcement (`Light > 0` never crosses into Light), player attacking from inside Light, Zero-Light activation, all 3 ecology interactions (leech tracks pebble trail, hound commits non-homing pounce to pebble sound, spike buster blast damages neighboring X-Dim creature), audio bus/manifest check, monochrome silhouette PNG visual audit.

### Fresh-Thread Prompt (Phase 2)
```text
/swarm /game-ai /ai-behavior-trees-utility-ai /create-game-assets /anidoodle /audio-design /godot-audio /real-sfx /godot-nodes-scenes /visual-verdict /verification-before-completion

Read `AGENTS.md`, `docs/PRIMARY_DESIGN_COMPENDIUM.md`, and `docs/COMPENDIUM_PHASE_ROADMAP.md` first. Confirm Phase 1 (`GameState.x_dim_active`, `XDimensionDirector`, `LightTrailManager`) is present.

Execute **Phase 2 only**: Core 5 X-Dimension Creatures, the 6 Canonical Sound Language Cues, and Bounded Ecology. Do NOT add Wave 2 creatures or `The Unlit Choir` portal boss (Phase 5) and do NOT add new puzzle rooms (Phases 3-4).

Required implementation:
1. Create `scripts/enemies/x_dim_creature.gd` base class enforcing the Compendium X-Dimension invariants:
   - Passive (`patrol`/`sleep`/`feed`/`groom`) while `Light > 0` and strictly prevented from crossing into the illuminated safe Light boundary.
   - Attackable by the player from inside the Light boundary.
   - Clear posture, motion, and audio shift when `GameState.x_dim_active` becomes `true`.
   - Never pure black-on-black in monochrome; single dominant shape per enemy with negative-space limb separation (Guardrails #25-40).
2. Implement the Core 5 creatures with matching `.tscn` scenes in `scenes/enemies/` and nearest-filtered pixel sprite sheets in `assets/art/ch01/xdim/`:
   - `Segment Choir` (`segment_choir.gd`): looping aerial hunter with countable pale/separated vulnerable segments; pebbles expose/stagger, melee punishes low pass (`segment_rattle`).
   - `Spike Buster` (`spike_buster.gd`): squat mineral-like crawler; inflates/anchors/bursts radially; delayed death fuse (`death_rattle`) whose blast damages nearby X-Dimension creatures.
   - `Wick Leech` (`wick_leech.gd`): thin pale parasite; drifts toward combat trails and stops at safe boundary; tracks newest melee/shard/pebble trail to origin at Zero-Light with visible tracking delay.
   - `Null Hound` (`null_hound.gd`): eyeless four-limbed sound pursuer (`dry_click`); triangulates footsteps/attacks/pebbles from `LightTrailManager` and commits to a non-homing pounce at the last heard position.
   - `Seam Eater` (`seam_eater.gd`): flat many-legged seam ambusher (`stone_scrape`); travels architectural seams, gives a directional crack tell, snaps across a short line, then retreats.
3. Synthesize and master all 6 canonical §10.2 WAV cues (`assets/audio/ch01/xdim/`, 44100 Hz stereo `pcm_s16le`, loudness-checked): `dry_click`, `low_inhale`, `stone_scrape`, `segment_rattle`, `short_silence`, `death_rattle`. Register them in `scripts/autoload/audio_director.gd` and wire `short_silence` into `XDimensionDirector`'s Zero-Light transition beat.
4. Wire bounded room-scoped ecology only (no global simulation): `Wick Leech -> light trail`, `Spike Buster blast -> nearby X creatures`, `Null Hound -> noise/pebble decoy`, and verify existing `Apex Rat -> Regular Rat` remains intact.
5. Place Core 5 in safe teach-first positions per Compendium §11 (`P2` Seam Eater, `P5` Segment Choir preview, `P6` Spike Buster, `P10` Seam Eater, `P11` Null Hound, `P14` Spike Buster + Wick Leech, `P16` Wick Leech, `P20` Null Hound, `P22` Spike Buster, `P25`/`P26` Segment Choir) without breaking mandatory Ch01 flow.
6. Strict GDScript 2.0 static typing and zero `await`/coroutines in all shipped scripts/scenes.

Verification required before finishing:
- `/usr/bin/godot --headless --path . --check-only --quit` (exit 0).
- Create and run `verify_compendium_p2_core5.gd` verifying all 5 creatures obey the safe Light boundary when `Light > 0`, can be attacked from inside Light, turn hostile at `Light == 0`, trigger their canonical sound cues, and execute all 3 ecology interactions (leech trail tracking, hound non-homing decoy pounce, spike buster blast hitting adjacent X-Dim creature).
- Verify all 6 WAV cues exist, import cleanly, and pass audio bus/peak validation.
- Capture and visually inspect Vulkan monochrome PNG contact sheet showing all 5 passive vs. hostile silhouettes in darkness.
```

---

## Phase 3 - Native-Rule Puzzle Primitives & Hub + Wing I/II Puzzles

- **Model Setting:** `Orchestrator Neon xhigh with Executor Helium xhigh`
- **Skills:** `/puzzle /level-design /platformer /godot-nodes-scenes /godot-physics /godot-signals-groups /game-feel /karpathy-guidelines /verification-before-completion`
- **Why this model:** Neon designs 6 compact reusable native-rule puzzle primitives enforcing anti-gimmick-soup Guardrails #1-24 and zero softlocks; Helium builds and wires curated Hub + Wing I/II rooms cleanly.
- **Deliverables:**
  - `scripts/puzzles/` *(new reusable native-rule primitives, zero bespoke throwaway contraptions)*:
    1. `light_matter_block.gd` (`Closure` rule): Solid bone wall while illuminated by player lantern or trail; intangible in darkness; Bat sonar reveals real/false state clearly without color-only cues.
    2. `calcified_parasite.gd` (`Creaks` rule): Moves along track when dark; freezes into inert pushable/standable counterweight block inside active Light.
    3. `counterweight_plate.gd` (`DeathLeap`/`Inside` rule): Holds active state under heavy corpse, crate, or calcified parasite; **consuming the corpse removes weight immediately** and displays readable failure feedback (Guardrail #17).
    4. `resonant_plate.gd` (`Nine Sols`/`OVIVO` rule): Activates on Bat sonar pulse OR cyan-parried attack deflection (crimson strikes rejected with distinct feedback); supports multi-bell pitch sequence lock.
    5. `pressure_valve.gd` (`The Pedestrian`/`Shift Quantum` rule): Manual valve/gear toggling visible pressure conduits, water currents, floating platforms, or updrafts with non-color pipe/gauge state cues.
    6. `brittle_conduit.gd` + `pictogram_cabinet.gd`: Destructible structural support (broken by Mole tremor or Briar Stalker rush) and 3-drawer pictogram triage cabinet (`R_SCI`).
  - Curated Hub + Wing I + Wing II room integration following `Teach -> Confirm -> Combine -> Pressure -> Mastery` (do NOT turn every room into a formal puzzle, Guardrail #13):
    - Hub: `P2` (burrow vibration relay -> optional side cache), `R_SCI` (optional pictogram specimen triage cabinet), `P3` (drainage counterweight with corpse trade-off), `P4` (twin-gear return lock to `R1`), `P5` (belfry 3-bell sonar resonance cache with safe teach bell), `R8` (silence-as-floor ripple/flicker crossing).
    - Wing I (Lake/Cistern): `P16` (undertow current routing valve + drifting platform), `P17` (two-valve sluice pressure sequence + optional sonar cache).
    - Wing II (Forest/Lab/Prison): `P11` (branching Mole-only ground seam map), `P18` (offset spore geyser rhythm with visual+audio tells), `P19` (3-way root reliquary combining two rules for optional cache), `P21` (archive terminal + Rat Form scent trail cross-clue), `P20` (Briar Stalker lure into brittle conduit), `P10` (cyan-parry-to-unlock resonant security plate exposing Warden weak side).
- **Mandatory Gate:** `--check-only` exit 0, `verify_compendium_p3_puzzles.gd` verifying all 6 primitives (Light-matter solid/intangible toggle, calcified parasite freeze, corpse consumption dropping counterweight, cyan parry vs. crimson reject, pressure valve causality, zero softlocks after consuming a corpse), `playtest/run.sh playtest/smoke.txt` pass.

### Fresh-Thread Prompt (Phase 3)
```text
/puzzle /level-design /platformer /godot-nodes-scenes /godot-physics /godot-signals-groups /game-feel /karpathy-guidelines /verification-before-completion

Read `AGENTS.md`, `docs/PRIMARY_DESIGN_COMPENDIUM.md`, and `docs/COMPENDIUM_PHASE_ROADMAP.md` first. Confirm Phases 1 and 2 are complete.

Execute **Phase 3 only**: 6 reusable native-rule puzzle primitives plus curated Hub, Wing I (Lake), and Wing II (Forest/Lab/Prison) puzzle implementations. Do NOT touch Wing III/IV rooms (Phase 4) or Wave 2 / Portal Boss (Phase 5).

Follow Guardrails #1-24 strictly: one new rule taught safely per room before combining, no gimmick soup, non-color state indicators (shape/icon/animation/audio), readable failure feedback, zero pixel-hunting for mandatory progression, and zero softlocks (especially when consuming a corpse used as a weight).

Required implementation:
1. Create compact reusable primitives in `scripts/puzzles/`:
   - `light_matter_block.gd`: solid bone wall when inside active Light/trail; intangible in darkness; Bat sonar outlines true state.
   - `calcified_parasite.gd`: moves outside Light, calcifies into an inert pushable/standable counterweight block inside active Light.
   - `counterweight_plate.gd`: depresses under corpse, crate, or calcified parasite; consuming a resting corpse removes the weight and updates state visibly (never softlocks mandatory progression - keep an alternate loose weight or resettable trigger).
   - `resonant_plate.gd`: triggers from Bat sonar pulse OR cyan-parried strike deflection (explicitly rejects crimson strikes with clear feedback); supports ordered pitch-bell sequence mode.
   - `pressure_valve.gd`: toggles linked conduits, drifting platforms, water currents, or updrafts with visible pipe/gauge feedback.
   - `brittle_conduit.gd` and `pictogram_cabinet.gd`: support broken by enemy charge/tremor and 3-drawer pictogram triage interactable.
2. Integrate the Compendium §4.5 puzzle designs cleanly across:
   - Hub: `P2` (Mole burrow vibration relay, optional cache), `R_SCI` (optional pictogram specimen triage cabinet), `P3` (drainage counterweight with corpse trade-off), `P4` (twin-gear return shortcut to `R1`), `P5` (3-bell sonar resonance cache with safe teach bell), `R8` (silence-as-floor ripple crossing).
   - Wing I: `P16` (undertow current valve routing), `P17` (two-valve sluice pressure sequence + optional sonar cache).
   - Wing II: `P11` (branching Mole-only ground seam map), `P18` (offset spore geyser rhythm), `P19` (3-way root reliquary), `P21` (archive terminal + Rat Form scent cross-clue), `P20` (Briar Stalker lure into brittle conduit), `P10` (cyan-parry-to-unlock resonant plate exposing Warden weak side).
3. Keep `R1`, `P1`, `R_SCI`, `P3`, `P4`, `R8` pacing calm/readable; alternate puzzle beats with traversal/combat/quiet beats. Strict GDScript 2.0 static typing and zero `await`/coroutines.

Verification required before finishing:
- `/usr/bin/godot --headless --path . --check-only --quit` (exit 0).
- Create and run `verify_compendium_p3_puzzles.gd` asserting every primitive state change, failure feedback, corpse-consume counterweight release without softlock, cyan-parry vs. crimson-reject behavior, and scene integrity across all 14 touched rooms.
- Run `playtest/run.sh playtest/smoke.txt` and confirm clean output.
```

---

## Phase 4 - Wing III/IV Puzzles, R12 Shoebill Arena Machinery & X-Dimension Secret Routes

- **Model Setting:** `Helium xhigh`
- **Skills:** `/puzzle /level-design /platformer /godot-nodes-scenes /godot-tilemap /camera-systems /game-visuals /verification-before-completion`
- **Why this model:** All puzzle primitives and X-Dimension APIs are locked by Phases 1-3; Helium xhigh authors the remaining Wing III/IV rooms and optional X-Dimension secret routes quickly and cleanly without planning overhead.
- **Deliverables:**
  - Wing III (Ice/Burrow) room puzzles reusing Phase 3 primitives:
    - `P14`: optional Apex Rat predator feeding-chain bridge separation puzzle (solvable without harming passive prey).
    - `P22`: brittle ice load-distribution shelf (single jump/Mole safe crossing; deliberate break lowers a secret ledge).
    - `P23`: Bat sonar ceiling route with 3 echo anchors (2 safe niches, 1 hollow acoustic pocket cache differentiated by echo length).
    - `P24`: zero-enemy stillness/brood approach lead-in before `R15` (visual floor pressure pulse rhythm).
  - Wing IV (Blood Moon / Underground Finale) room puzzles & arena machinery:
    - `P9`: three-seal airlock logic with individual seal socket confirmation feedback.
    - `P25`: rotating eclipse beam shadow path (pillars + CrumbleBridge cover + optional Roach vent behind emitter).
    - `P26`: Bat Form updraft + eclipse beam timing niche (human form interacts with cache).
    - `P27`: silent descent hatch vertical drop with two airflow layers and one safe pocket.
    - `R12`: Hollow Shoebill arena machinery (boss attacks can fracture a floor plate to expose buried cover/mechanism or shift pebble sightlines while keeping the two-phase wing-sever duel central and unbroken).
  - 3-4 optional **X-Dimension-only secret routes/caches/lore plates** (e.g., `LightMatterBlock` false-wall passages + dark-only resonant markers across `P5`, `P11`, `P16`, `P25`) rewarding voluntary Zero-Light excursions without forcing mandatory Zero-Light trips.
- **Mandatory Gate:** `--check-only` exit 0, `verify_compendium_p4_wings.gd` validating all Wing III/IV puzzles, `R12` phase 1 -> wing sever -> phase 2 unbroken with optional floor-plate fracture, and all X-Dim secret routes unreachable while `Light > 0` / reachable when `Light == 0`; `playtest/run.sh` smoke determinism; Vulkan screenshots of `P23`, `P25`, and `R12`.

### Fresh-Thread Prompt (Phase 4)
```text
/puzzle /level-design /platformer /godot-nodes-scenes /godot-tilemap /camera-systems /game-visuals /verification-before-completion

Read `AGENTS.md`, `docs/PRIMARY_DESIGN_COMPENDIUM.md`, and `docs/COMPENDIUM_PHASE_ROADMAP.md` first. Reuse the existing `scripts/puzzles/` primitives from Phase 3 and `XDimensionDirector`/`LightTrailManager` from Phase 1. Do NOT invent redundant one-off puzzle scripts.

Execute **Phase 4 only**: Wing III/IV puzzles, `R12` Shoebill arena machinery, and 3-4 optional X-Dimension-only secret routes/caches. Do NOT add Wave 2 creatures or `The Unlit Choir` (Phase 5).

Required implementation:
1. Wing III (Ice/Burrow):
   - `P14`: optional predator feeding-chain puzzle using a collapsible bridge to separate the Cannibal Apex Rat from prey without forcing prey harm.
   - `P22`: brittle ice shelf with load distribution (single jump or Mole crosses safely; deliberate collapse lowers a secret ledge).
   - `P23`: Bat sonar ceiling route with 3 echo anchors (2 safe ledges, 1 hollow cache pocket distinguished by echo length, zero text hint required).
   - `P24`: quiet zero-enemy brood approach lead-in to `R15` with readable floor pressure-pulse rhythm.
2. Wing IV (Blood Moon / Underground Finale):
   - `P9`: three-seal airlock with individual visual/audio confirmation per seal socket.
   - `P25`: rotating eclipse beam shadow path (pillar/CrumbleBridge cover + optional Roach vent behind emitter to cache).
   - `P26`: Bat updraft + sweeping beam timing to side niche (normal form claims cache).
   - `P27`: silent descent hatch with two airflow layers and one safe pocket.
   - `R12`: optional Shoebill arena floor-plate fracture / cover-shift triggered by boss attacks without disturbing existing Phase 1 (`220 HP`) -> wing-sever -> Phase 2 (`240 HP`) boss pacing or underground bunker finale aesthetic.
3. Add 3-4 strictly optional **X-Dimension-only** caches/lore routes (using `LightMatterBlock` / darkness state) in `P5`, `P11`, `P16`, and `P25` so voluntary Zero-Light exploration is rewarded without making Zero-Light mandatory.
4. Preserve all room transitions, `world_map.json` edge integrity, strict GDScript 2.0 static typing, and zero `await`/coroutines.

Verification required before finishing:
- `/usr/bin/godot --headless --path . --check-only --quit` (exit 0).
- Create and run `verify_compendium_p4_wings.gd` validating all Wing III/IV mechanics, `R12` boss transitions + arena plate fracture, and X-Dim optional cache gating (`Light > 0` blocked vs. `Light == 0` accessible).
- Run `playtest/run.sh playtest/smoke.txt` twice for determinism.
- Capture and visually inspect Vulkan PNGs of `P23`, `P25`, and `R12`.
```

---

## Phase 5 - Wave 2 X-Dimension Creatures & Portal Boss (`The Unlit Choir`) + Recovery Portal

- **Model Setting:** `Neon xhigh`
- **Skills:** `/game-ai /game-feel /godot-shaders /create-game-assets /anidoodle /audio-design /godot-audio /camera-systems /visual-verdict /verification-before-completion`
- **Why this model:** High-nuance psychological creatures and the culminating Souls-hard multi-phase Portal Boss (`The Unlit Choir`) demand unified design, telegraph timing, arena choreography, and recovery portal polish in one unbroken Neon xhigh context.
- **Deliverables:**
  - Wave 2 X-Dimension creatures extending `XDimensionCreature` (with nearest-filtered pixel sprite sheets in `assets/art/ch01/xdim/` and audio wiring):
    1. `grief_lantern.gd` (`P6`): False checkpoint beacon with irregular pulse, wrong shadow, and distorted hum (never copies the full visual language of real `RestCheckpoint`).
    2. `ash_weaver.gd` (`P18`/`P19`): Extrudes pale tripwire threads across gaps; cuttable with melee, breakable anchor nodes via pebbles, ensnares moving creatures.
    3. `bellows_maw.gd` (`P17`): Wall-mounted valve firing compressed debris after `low_inhale` cue (never blocks every escape route).
    4. `hollow_diver.gd` (`P16`/`P22`/`P23`): Vertical shaft eel ambusher with path-shadow/ripple preview and punishable rebound pause.
    5. `borrowed_face.gd` (`P21`): Delayed echo stalker copying the player's last action after a readable delay.
    6. `grave_tender.gd` (`P14`): Corpse-hauling scavenger dragging corpses toward a nest (bounded ecology competing with player consumption).
  - Portal Boss: `scripts/enemies/unlit_choir_boss.gd` + `scenes/enemies/unlit_choir_boss.tscn` (`The Unlit Choir`):
    - Accessible as the culmination encounter during Zero-Light (dedicated X-Dim boss trigger/arena hook without altering `R12`'s Hollow Shoebill underground finale).
    - Recombines Core 5 grammar across clear Souls-hard phases: exposed countable nodes/segments, temporary light-trail-tracking lashes, sound-committed slams, detonating shells, final core exposed after interrupting its repeating pattern.
    - Respects `short_silence` intro beat, cyan-parryable vs. crimson-evade telegraphs, and `reduce_flashing`.
  - Recovery Portal: `scripts/world/x_dim_portal.gd` + `scenes/world/x_dim_portal.tscn`:
    - Spawns upon defeating `The Unlit Choir`. Jumping through calls `GameState.exit_x_dim_to_normal()` (returns player to normal world with **100% Light** and clean transition VFX/audio).
- **Mandatory Gate:** `--check-only` exit 0, `verify_compendium_p5_boss.gd` testing all 6 Wave 2 creatures (including `Grief Lantern` visual divergence check, `Ash Weaver` thread cut, `Bellows Maw` `low_inhale` cue, `Borrowed Face` delay copy, `Grave Tender` corpse drag) plus full `The Unlit Choir` multi-phase defeat -> `XDimensionPortal` spawn -> jump-through -> `x_dim_active == false` & `sanity == 100.0`; Vulkan visual QA contact sheet.

### Fresh-Thread Prompt (Phase 5)
```text
/game-ai /game-feel /godot-shaders /create-game-assets /anidoodle /audio-design /godot-audio /camera-systems /visual-verdict /verification-before-completion

Read `AGENTS.md`, `docs/PRIMARY_DESIGN_COMPENDIUM.md`, and `docs/COMPENDIUM_PHASE_ROADMAP.md` first. Confirm Core 5 (`scripts/enemies/x_dim_creature.gd`) and Phases 1-4 are complete.

Execute **Phase 5 only**: Wave 2 X-Dimension Creatures (6 creatures), the Portal Boss (`The Unlit Choir`), and the `100%`-Light `XDimensionPortal`. Keep the `R12` Hollow Shoebill underground finale completely intact.

Required implementation:
1. Build the 6 Wave 2 creatures extending `XDimensionCreature` with pixel sprite sheets (`assets/art/ch01/xdim/`, `TEXTURE_FILTER_NEAREST`) and scenes in `scenes/enemies/`:
   - `Grief Lantern` (`P6`): dim false checkpoint lure with irregular pulse, wrong shadow, and wrong hum (must NOT copy real `RestCheckpoint` visual language verbatim).
   - `Ash Weaver` (`P18`/`P19`): pale tripwire threads across gaps; cut with melee, shatter anchor nodes with pebbles, snares moving entities.
   - `Bellows Maw` (`P17`): wall pressure valve firing debris after `low_inhale` cue (always leaves an escape lane).
   - `Hollow Diver` (`P16`/`P22`/`P23`): vertical shaft eel with path-shadow/ripple preview and punishable rebound pause.
   - `Borrowed Face` (`P21`): mimics pose passively; executes a delayed copy of the player's last action at Zero-Light.
   - `Grave Tender` (`P14`): drags corpses toward a nest, competing with player corpse consumption (bounded ecology).
2. Implement `The Unlit Choir` (`scripts/enemies/unlit_choir_boss.gd`, `scenes/enemies/unlit_choir_boss.tscn`):
   - Souls-hard multi-phase culmination recombining Core 5 rules: separate countable vulnerable nodes/segments, moving body arena hazard, temporary trail-tracking attacks, sound-committed slams, detonating shells, and final core exposed after interrupting its repeating pattern.
   - Use `short_silence` intro cue, cyan-parryable vs. crimson-evade attack tells, and readable monochrome silhouettes (Guardrails #25-40).
   - Trigger cleanly as the X-Dimension boss encounter without overwriting `R12`'s Hollow Shoebill finale.
3. Implement `XDimensionPortal` (`scripts/world/x_dim_portal.gd`, `scenes/world/x_dim_portal.tscn`):
   - Spawns when `The Unlit Choir` dies. Jumping through exits Zero-Light via `GameState.exit_x_dim_to_normal()`, restoring `100%` Light with clean transition VFX and audio.
4. Strict GDScript 2.0 static typing, zero `await`/coroutines, Intel UHD 60 FPS safe.

Verification required before finishing:
- `/usr/bin/godot --headless --path . --check-only --quit` (exit 0).
- Create and run `verify_compendium_p5_boss.gd` proving all 6 Wave 2 creatures' signature behaviors and a full `The Unlit Choir` defeat -> `XDimensionPortal` spawn -> jump-through -> `x_dim_active == false` and `sanity == 100.0`.
- Capture and visually inspect Vulkan monochrome PNG contact sheet of Wave 2 creatures, `The Unlit Choir`, and `XDimensionPortal`.
```

---

## Phase 6 - Roster & Combat Grammar Audit, Darkness Fairness QA, Codex/HUD/Playtest Sync & 60 FPS Audit

- **Model Setting:** `Orchestrator Neon xhigh with Executor Helium xhigh`
- **Skills:** `/production-audit /igpu-60fps-godot-architect /systematic-debugging /game-ui-ux /godot-ui-control /godot-gdscript-headless-testing /no-ai-design-slop /visual-verdict /verification-before-completion`
- **Why this model:** Broad verification and refinement pass across existing roster, combat telegraph grammar, darkness fairness, UI/codex, deterministic playtest harness, memory leaks, and Intel UHD 60 FPS frame budget.
- **Deliverables:**
  - Audit all 9 existing Compendium §3 enemies against current build values:
    - Single unified Guard (`110 HP`, `1 Heart`, `1.2s` stun, `20 Light`, zero legacy split variants).
    - Scientist (`100 HP`, `3s` poison @ `5 Light/s`, sole zero-knockback exception).
    - Cannibal Apex Rat exact stacking math (`85` base, `-4`/stack min `40`, `115+15*s` speed, `+1%`/stack size, `10+3*s` Light, `2` Hearts at `3+`, prey release on feeding knockback).
    - Roach 360-degree perimeter crawl, Mole tremor telegraph & underground invulnerability, Bat mid-air pebble hit & sonar, Phantom 2-3 frame attack flash & fair audio/sonar cue, Hollow Shoebill `220/240 HP` wing-sever.
    - Selective `Nine Sols` cyan-parryable vs. crimson-evade telegraph audit (shape + brightness + sound, never color alone).
  - Darkness Fairness QA (§10.3) across every X-Dimension room: zero pure black-on-black threats, every lethal attack has audio/visual tell, checkpoints readable from darkness.
  - Sync `data/codex/bestiary.json`, `scripts/ui/field_journal.gd`, and `scripts/ui/player_hud.gd` with Zero-Light/X-Dimension state icon, Core 5 + Wave 2 + `The Unlit Choir` entries, and clean visual polish (`no-ai-design-slop`).
  - Update `playtest/` harness flags (add `--xdim=0|1` / `--light=0` check support without altering gameplay) and verify determinism x2.
  - Memory/ObjectDB leak check + Intel UHD Gen12 60 FPS Forward+ audit (`SDFGI`, `VoxelGI`, `SSIL`, `VolumetricFog`, `MSAA`, `UPDATE_ALWAYS` OFF; `dither_fog` & `sanity_darkness` cost check).
- **Mandatory Gate:** `--check-only` exit 0, `verify_compendium_p6_audit.gd` (all roster invariants + darkness fairness + zero ObjectDB leaks + zero `await` grep across `scripts/` and `scenes/`), `playtest/run.sh playtest/smoke.txt` x2 identical, `igpu-60fps-godot-architect` budget check, Vulkan HUD + journal + Zero-Light screenshots.

### Fresh-Thread Prompt (Phase 6)
```text
/production-audit /igpu-60fps-godot-architect /systematic-debugging /game-ui-ux /godot-ui-control /godot-gdscript-headless-testing /no-ai-design-slop /visual-verdict /verification-before-completion

Read `AGENTS.md`, `docs/PRIMARY_DESIGN_COMPENDIUM.md`, and `docs/COMPENDIUM_PHASE_ROADMAP.md` first. Confirm Phases 1-5 are complete.

Execute **Phase 6 only**: Roster & Combat Grammar Audit, Darkness Fairness QA, Bestiary/HUD/Playtest Sync, Leak Check, and Intel UHD 60 FPS Forward+ Audit. Do NOT create retail export builds/zips yet (Phase 7).

Required audit and fixes:
1. Audit all 9 established enemies (Compendium §2) against live scripts: unified Guard (`110 HP`, `1 Heart`, `1.2s` stun, `20 Light`, confirm no old Guard splits exist), Scientist (`100 HP`, `3s` @ `5 Light/s` poison, sole zero-knockback exception), Cannibal Apex Rat exact stacking & prey-release math, Roach 360-degree crawl, Mole tremor telegraph, Bat mid-air pebble hit, Phantom `2-3` frame attack flash + fair audio/sonar cue, and Hollow Shoebill `220/240 HP` wing-sever. Document any TBD numeric values verified from live code.
2. Audit selective `Nine Sols` cyan-parryable vs. crimson-evade telegraph clarity across melee/boss encounters (must pair color with shape, motion, or audio).
3. Run Darkness Fairness QA (Compendium §10.3) across every room containing X-Dimension enemies: zero pure black-on-black lethal enemies, non-visual audio cue or pre-attack tell for unavoidable threats, readable checkpoints in Zero-Light.
4. Update `data/codex/bestiary.json`, `scripts/ui/field_journal.gd`, and `scripts/ui/player_hud.gd` with Core 5 + Wave 2 + `The Unlit Choir` entries and a diegetic Zero-Light/X-Dimension HUD state indicator (no cluttered text dumps, keep Visual Bible 02 aesthetic).
5. Check `playtest/` harness support for starting at `--light=0` / X-Dimension state without breaking determinism. Confirm zero `await` in shipped `scripts/` and `scenes/`.
6. Run zero-leak / ObjectDB audit and Intel UHD Gen12 60 FPS Forward+ compliance check (`SDFGI`, `VoxelGI`, `SSIL`, built-in `VolumetricFog`, `MSAA`, `UPDATE_ALWAYS` probes all OFF; verify shader trail loop cost stays well under frame budget).

Verification required before finishing:
- `/usr/bin/godot --headless --path . --check-only --quit` (exit 0).
- Create and run `verify_compendium_p6_audit.gd` passing all roster, fairness, codex, HUD, and zero-leak checks.
- Run `playtest/run.sh playtest/smoke.txt` twice and confirm byte-identical output.
- Inspect Vulkan PNGs of Zero-Light HUD, updated Field Journal / Bestiary, and one dense X-Dimension encounter.
- Write a concise audit summary to `docs/COMPENDIUM_AUDIT_REPORT.md` noting any fixes applied.
```

---

## Phase 7 - Retail Linux/Windows Exports, Playtest Package & Docs Sync

- **Model Setting:** `Carbon high`
- **Skills:** `/godot-export /game-docs /ponytail /token-efficiency /verification-before-completion`
- **Why this model:** Mechanical export, playtest zip packaging, and concise documentation sync once gameplay is frozen and audited in Phase 6.
- **Deliverables:**
  - Updated `PLAYTEST.md` (strictly under 60 lines: how to run, actions, room connections, updated enemy counts read directly from `.tscn` files, Zero-Light X-Dimension/Portal Boss/puzzle/ability/ending summary).
  - Updated Linux (`build/linux/`) and Windows (`build/windows/`) release exports (if Windows export templates are installed; otherwise report missing templates clearly without guessing or bypassing).
  - Clean `<30MB` `the-lost-husk-playtest.zip` (excluding `.godot/`, `build/`, `.git/`, `godot_mcp_config.json`, keys; using tiny silent audio stubs inside the zip copy only, never touching originals).
  - Clean `git status` report showing exact shipped files changed.
- **Mandatory Gate:** `--check-only` exit 0, export command exit status reported verbatim, `PLAYTEST.md` line count `<60`, zip size `<30MB` verified with `ls -lh` and `unzip -l` check confirming excluded dirs/keys absent and original audio hashes untouched.

### Fresh-Thread Prompt (Phase 7)
```text
/godot-export /game-docs /ponytail /token-efficiency /verification-before-completion

Read `AGENTS.md`, `docs/PRIMARY_DESIGN_COMPENDIUM.md`, `docs/COMPENDIUM_PHASE_ROADMAP.md`, and `docs/COMPENDIUM_AUDIT_REPORT.md` first. Confirm Phase 6 audit passed.

Execute **Phase 7 only**: Refresh `PLAYTEST.md`, export release builds, and rebuild the `<30MB` playtest zip. Do NOT alter gameplay scripts or scenes.

Required steps:
1. Regenerate `PLAYTEST.md` strictly under 60 lines using exact live data parsed from `scenes/rooms/ch01/*.tscn` (enemy counts including X-Dimension placements, room connections, action names, Zero-Light X-Dimension + recovery checkpoint + `The Unlit Choir` portal rules, abilities, and endings).
2. Run release exports from `/home/dharmishthantal/the-lost-husk`:
   - Linux: `/usr/bin/godot --headless --path . --export-release "Linux" build/linux/the_lost_husk.x86_64`
   - Windows: `/usr/bin/godot --headless --path . --export-release "Windows Desktop" build/windows/the_lost_husk.exe` (first check available export presets/templates; if a template is missing, report it clearly instead of failing silently or downloading unprompted).
3. Rebuild `the-lost-husk-playtest.zip` under `30MB`: exclude `.godot/`, `build/`, `.git/`, `godot_mcp_config.json`, and any keys/secrets. Use tiny silent audio stubs inside the staging zip copy ONLY; never modify original files in `assets/audio/`.
4. Verify `/usr/bin/godot --headless --path . --check-only --quit` exits 0, `wc -l PLAYTEST.md` < 60, `ls -lh` confirms export sizes and zip `<30MB`, and `unzip -l` confirms no excluded paths leaked into the zip.
```
