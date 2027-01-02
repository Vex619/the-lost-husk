# *The Lost Husk* — Official Reveal Trailer v2 Director's Cut Sheet

**Runtime:** `96.000s` (`5,760 frames` exact @ 60 FPS, 4K `3840×2160`)  
**Tempo Grid:** `120.0 BPM` (`4/4` time · `120f/bar` · `30f/beat` · `15f/eighth` · `48 bars`)  
**Shot Count:** `28` clips (`24` live Godot 4.7.1 gameplay clips + `4` stark 4K SDF cards)  
**Voiceover Policy:** **Zero TTS narration.** Narrative and mechanical rules are delivered exclusively through kinetic gameplay contrast, canonical X-Dimension sound cues, rhythmic percussion escalation, and razor-spare 1–4 word title cards.  
**Machine Spec:** [director_blueprint.json](file:///home/dharmishthantal/the-lost-husk/tools/trailer_v2/director_blueprint.json)

---

## Editorial Philosophy (Derek Lieu / *Silksong* Grammar)

1. **Zero Dead Walk-Right Seconds:** Every cut enters on active velocity (landing, slashing, bursting, or parrying) and exits on a matched momentum vector (`jump arc → landing`, `wall climb → vertical flight`, `slash swing → next biome cleave`, `cyan parry spark → boss parry`).
2. **Teach by Contrast, Then Break the Rule:** Act I proves `LIGHT IS SAFETY.` visually (`Light > 0` warm safe ring vs. passive monochrome X-Dimension outside). Act III shatters that rule at `0:42.000` (`Light == 0` collapse, hard silence drop, `X-DIM 0` diegetic HUD snap, temporary light trails only). Act IV's quiet coda twists the knife one final time (`Grief Lantern` false beacon).
3. **HUD Discipline:** `hud_mode: "hidden"` on 26/28 shots for pure cinema; `hud_mode: "diegetic_visible"` **only** on Shot 17 (Zero-Light `X-DIM  0` collapse) and Shot 21 (`X-DIM  0 → PORTAL → 100%` recovery) so the mechanic reads unmistakably without a single sentence of narration.

---

## Tempo & Act Architecture

| Act | Timecode | Bars | Frames | Musical Feel | Title Card(s) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **I — Breath & Hook** | `0:00.0 – 0:18.0` | `1–9` | `1,080` | Half-time sparse pulse (`60 BPM` feel) | `LIGHT IS SAFETY.` |
| **II — Kinetic Traversal, Assimilation & 4 Biomes** | `0:18.0 – 0:42.0` | `10–21` | `1,440` | Driving industrial groove (`120 BPM`) | `CONSUME THE FALLEN.` / `WEAR THEIR SHAPE.` |
| **III — The Zero-Light Collapse** | `0:42.0 – 1:00.0` | `22–30` | `1,080` | Hard `short_silence` drop → stalking sub-pulse | `WHEN THE LIGHT DIES...` / `IT WAKES.` |
| **IV — Boss Montage, Wing-Sever, Title & Coda** | `1:00.0 – 1:36.0` | `31–48` | `2,160` | Double-time war drums (`240 BPM` eighths) → dead-mute Wing-Sever → silence | `THE LOST HUSK` |

---

## Shot-by-Shot Cut Sheet (28 Clips)

### Act I — Breath & Hook (`0:00.000 – 0:18.000` · Bars 1–9 · 1,080f)

| # | Shot ID | Timecode | Dur | Room / State | Motion Match & Why It Earns Its Frames |
| :-: | :--- | :--- | :-: | :--- | :--- |
| 1 | `shot_01_cold_wake` | `0:00.0–0:04.5` | `270f` | `R1` · `Light 78` · `HUD off` | Cold black + solitary `cistern_bell` → lantern blooms over weeping fresco → rises and vaults right (`+0.85, -0.52`). Immediately establishes tone and responsive movement. |
| 2 | `shot_02_lantern_boundary` | `0:04.5–0:09.0` | `270f` | `P2` · `Light 54` · `HUD off` | Lands cleanly off R1 jump. Warm color inside lantern vs. stark monochrome outside where passive `SeamEater0` (`stone_scrape`) physically stops at the Light rim. Teaches the core world rule with zero words. |
| 3 | `shot_03_passive_choir_preview` | `0:09.0–0:13.5` | `270f` | `P5` · `Light 68` · `HUD off` | Staff thrust bridges into `P5` Step1A. Player fires shard from inside safe Light into passive `SegmentChoirPreview` (`segment_rattle`) looping outside—proving pre-emptive tactics from safety. |
| 4 | `shot_04_card_light_is_safety` | `0:13.5–0:15.5` | `120f` | **Card** (`LIGHT IS SAFETY.`) | 3-word obsidian thesis card (`shrine_vigil_chime`). Plants the promise Act III and the Coda will weaponize. |
| 5 | `shot_05_corpse_consume_hook` | `0:15.5–0:18.0` | `150f` | `P2` · `Light 72` · `HUD off` | Lethal opener slash on `Roach0` → `consume` (`bayer_dissolve`) → instant `shapeshift` burst (`mv_shapeshift_morph`) launching straight onto Bar 10 downbeat. |

---

### Act II — Kinetic Traversal, Assimilation & 4 Biomes (`0:18.000 – 0:42.000` · Bars 10–21 · 1,440f)

| # | Shot ID | Timecode | Dur | Room / State | Motion Match & Why It Earns Its Frames |
| :-: | :--- | :--- | :-: | :--- | :--- |
| 6 | `shot_06_roach_360_crawl` | `0:18.0–0:20.5` | `150f` | `P2` · `Roach` · `Light 70` | Bursts out of morph into 360° perimeter climb up `RoachDuctVault` wall and upside-down across ceiling (`0, -1.0` exit). Proves Roach isn't a generic ground form. |
| 7 | `shot_07_bat_sonar_cavern` | `0:20.5–0:23.0` | `150f` | `P5` · `Bat` · `Light 76` | Vertical ascent match into **Bat Form** flapping up `P5` belfry; sonar wave (`mv_sonar_echo`) reveals `BelfryBell1/2/3` in glowing rings. |
| 8 | `shot_08_card_consume_wear` | `0:23.0–0:24.5` | `90f` | **Card** (`CONSUME THE FALLEN.` / `WEAR THEIR SHAPE.`) | Tight 3-beat percussion smash-swap (`bulkhead_slam` → `gear_tendon_snap`). Crystallizes the assimilation loop without slowing the cut. |
| 9 | `shot_09_mole_seam_burst` | `0:24.5–0:27.0` | `150f` | `P11` · `Mole` · `Light 74` | Plunges down into `MoleLoopSeamW`, streaks beneath `Mole1` with floor vibration cracks, erupts out of `SubFloorSeam` (`mv_burrow_breach`, `+0.78, -0.62` exit). |
| 10 | `shot_10_rat_predator_sprint` | `0:27.0–0:29.5` | `150f` | `P14` · `Rat` · `Light 76` | Lands from eruption straight into **Rat Form** turbo-sprint past `ApexRat0` chasing `Rat1` (`evp_rat_chitter`), showcasing both Rat mobility and bounded ecology. |
| 11 | `shot_11_p10_cyan_parry_plate` | `0:29.5–0:32.5` | `180f` | `P10` · `Light 80` · `Static Pulse` | Sprint carries into `GuardMiniBoss` beside `WardenResonantPlate`. Electric `#38F5FF` cyan parry (`parry_clang_impact`, 4f hitstop) deflects shockwave into plate—teaching cyan parry & native puzzle resonance in 3 seconds. |
| 12 | `shot_12_biome_black_lake` | `0:32.5–0:34.5` | `120f` | `P16` · **Wing I: Black Lake** | Slash continuity into flooded cistern grates, turquoise lightning flash (`mv_hazard_undertow`), vaulting over `Leech1` (`+0.88, -0.47`). |
| 13 | `shot_13_biome_rot_forest` | `0:34.5–0:36.0` | `90f` | `P19` · **Wing II: Rot-Forest** | 1.5s kinetic flash landing into `Stalker0` cleave (`mv_hazard_spore`) slicing pale `AshWeaver0` tripwire threads. |
| 14 | `shot_14_biome_black_ice` | `0:36.0–0:37.5` | `90f` | `P22` · **Wing III: Black-Ice Rift** | 1.5s sprint onto `IceBridge0` as frost lightning shatters it (`mv_bridge_crumble`); player plunges vertically (`+0.25, +0.96`) past `Skater0/1`. |
| 15 | `shot_15_p23_sonar_shaft` | `0:37.5–0:39.5` | `120f` | `P23` · `Bat` · **Ice Sonar Shaft** | Seamless vertical plunge catch into **Bat Form**, firing sonar (`mv_sonar_echo`) past `HollowDiver0` silhouette and banking up-right. |
| 16 | `shot_16_biome_blood_moon` | `0:39.5–0:42.0` | `150f` | `P25` · **Wing IV: Blood-Moon** | Lands under sweeping scarlet eclipse beam (`mv_hazard_eclipse`). Graze drains Light `14 → 2`; lantern ring violently chokes inward as riser peaks to Bar 22 hard cutoff. |

---

### Act III — The Zero-Light Collapse (`0:42.000 – 1:00.000` · Bars 22–30 · 1,080f)

| # | Shot ID | Timecode | Dur | Room / State | Motion Match & Why It Earns Its Frames |
| :-: | :--- | :--- | :-: | :--- | :--- |
| 17 | `shot_17_zero_light_collapse` | `0:42.0–0:45.5` | `210f` | `P11` · `Light 1.5→0` · **`HUD ON`** | **THE KILLER HOOK.** Music cuts DEAD (`short_silence`). Top-left diegetic HUD collapses into 4-notch eclipse sigil **`X-DIM  0`**. Safe boundary dies; dormant `NullHound0` snaps hostile (`dry_click`). |
| 18 | `shot_18_card_when_light_dies` | `0:45.5–0:47.5` | `120f` | **Card** (`WHEN THE LIGHT DIES...` / `IT WAKES.`) | Dead-black monochrome horror card (`heartbeat_thud` → `bowed_metal_sting`). Lets the silence sting before pitch-black combat erupts. |
| 19 | `shot_19_null_hound_pebble_decoy` | `0:47.5–0:50.5` | `180f` | `P11` · `Light 0` · `X-Dim 1` | Pitch-black pebble throw carves a brief luminous trail left; `NullHound0` locks onto the clink (`dry_click`) and commits its non-homing pounce into the decoy as player vaults right. Proves trails = information, not safety. |
| 20 | `shot_20_wick_leech_spike_chain` | `0:50.5–0:54.5` | `240f` | `P14` · `Light 0` · `X-Dim 1` | `MeleeSlash` temporary light trail pulls `WickLeech0` surging down the fading arc; player kills `SpikeBuster0` (`death_rattle` fuse) whose radial blast illuminates the room and obliterates the incoming `WickLeech0`! Peak X-Dim ecology showcase. |
| 21 | `shot_21_unlit_choir_portal_escape` | `0:54.5–1:00.0` | `330f` | `P25` · `Light 0→100` · **`HUD ON`** | Shatters `UnlitChoirBoss` exposed core → `XDimensionPortal` blooms (`HUD: X-DIM 0 → PORTAL`) → player leaps headlong into portal at `0:59.4` exploding back into **100% FULL COLOR** squarely on Bar 31 Beat 1! |

---

### Act IV — Boss Montage, Wing-Sever Climax, Title Slam & Dread Coda (`1:00.000 – 1:36.000` · Bars 31–48 · 2,160f)

| # | Shot ID | Timecode | Dur | Room / State | Motion Match & Why It Earns Its Frames |
| :-: | :--- | :--- | :-: | :--- | :--- |
| 22 | `shot_22_boss_matriarch_tide` | `1:00.0–1:04.0` | `240f` | `R16` · **Sluice Matriarch** | Bursts out of 100%-Light flash into full-color double-time percussion (`240 BPM` feel). Leaps over caustic tide wave into heavy aerial cleave (`-0.85, +0.52`). |
| 23 | `shot_23_boss_ratking_rupture` | `1:04.0–1:08.0` | `240f` | `R15` · **The Rat King** | Downward cleave impacts into `R15` burrow; player detonates **`Volatile Rupture`** AoE (`hyperglitch_tear` + `bulkhead_slam`) blasting Rat King and swarm backward before leaping into parry stance. |
| 24 | `shot_24_boss_choir_cyan_parry` | `1:08.0–1:11.0` | `180f` | `P25` · **The Unlit Choir** | 3.0s kinetic flash back into X-Dim boss storm: frame-exact `#38F5FF` cyan parry on Crest Lash (`parry_clang_impact`, 5f hitstop) ignites the pitch-black frame and match-cuts straight on the cyan spark into R12. |
| 25 | `shot_25_shoebill_p1_parry` | `1:11.0–1:15.0` | `240f` | `R12` · **Hollow Shoebill P1** | Carries cyan spark into `HollowShoebillBoss` sonic scream (`shoebill_sonic_scream`) → Phase 1 wing-swing **cyan parry** (`parry_clang_impact`) → upward killing leap (`+0.75, -0.66`). |
| 26 | `shot_26_shoebill_sever_p2` | `1:15.0–1:24.0` | `540f` | `R12` · **Wing-Sever + Phase 2** | **THE SIGNATURE CLIMAX.** At `1:16.000` (Bar 39 Beat 1), **ALL MUSIC CUTS TO ZERO** for a solitary metallic-bone crack (`shoebill_wing_sever`) + `#A63434` arc + 10f hitstop as left wing tears free. Music roars back at `1:18.5` for concrete rubble rip (`shoebill_rubble_rip`) and berserk Phase 2 broken-wing lunge straight into lens (`shoebill_bill_clack`) → **SMASH CUT PURE BLACK** at `1:24.000`. |
| 27 | `shot_27_title_slam` | `1:24.0–1:31.5` | `450f` | **4K Title Slam** (`THE LOST HUSK`) | Twin steel slashes + `cistern_bell` + `death_toll` ignite 4K SDF emblem and serif **`THE LOST HUSK`** with rust/verdigris rule and subtle `CHAPTER 01  ·  LINUX & WINDOWS` tag, fading to 0.5s dead black silence. |
| 28 | `shot_28_dread_coda_grief_lantern` | `1:31.5–1:36.0` | `270f` | `P6` · `Light 0` · **Grief Lantern** | **4.5s Quiet Dread Coda.** Zero music. Pitch-black `P6`: `GriefLantern0` pulses gently like a safe Light Checkpoint. Two hesitant footsteps closer → pulse stutters wrong, hum sags (`flatline_sag`), sac snaps hostile (`dry_click`) → **HARD ZERO-FADE CUT TO BLACK** at `1:35.500`. |

---

## Downstream Pipeline Handoff Notes

- **Non-Destructive Isolation:** All v2 assets live strictly under `tools/trailer_v2/`. Legacy v1 files under `tools/trailer/` and shipped gameplay scripts remain untouched.
- **Deterministic Capture Hook:** Every shot specifies exact `room`, `spawn`, `pos`, `keep_frames`, `hud_mode`, `game_state`, and `target_hitstop_frame`/`target_parry_frame` so a future `tools/trailer_v2/record_trailer_v2.gd` and `tools/trailer_v2/mix_trailer_v2.py` can ingest `director_blueprint.json` directly with zero hardcoded drift.
- **Validation Gate:** Run `python3 tools/trailer_v2/validate_blueprint.py` before any render or score pass to enforce 60 FPS frame parity, zero timestamp overlap, and 100% on-disk room/audio asset integrity.
