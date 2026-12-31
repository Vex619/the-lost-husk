# THE LOST HUSK - Primary Design Compendium

**Status:** CANON (SUPERSEDING)  
**Effective Date:** 28 December 2026  
**Source:** Consolidated 49-page *The Lost Husk: Complete Design Compendium* (Part I Mechanic Atlas, Part II Puzzle Design Field Guide, Part III Enemy & X-Dimension Field Guide)

---

## 0. Authority & Supersession Notice

**CANON (SUPERSEDING):** This document is the **Primary Design Authority** for *The Lost Husk*. It supersedes all earlier design, narrative, enemy, and mechanic documents and assumptions wherever they conflict.

### Explicit Superseding Overrides Over Legacy Repo Code
1. **Zero-Light X-Dimension replaces 5-second grace instant-death:** In `scripts/player/player_fsm.gd` (`_update_sanity()`), reaching `0` Light no longer kills the player after a 5-second grace countdown. Instead, it triggers the Zero-Light state transition and activates the hostile **X-Dimension**.
2. **Zero-Light recovery replaces ordinary Light refills while inside Zero-Light:** While Light is `0` (`x_dim_active`), ordinary `SanityPickup` items, normal enemy kills, and corpse consumption do NOT restore Light. The player must either reach a designated Light Checkpoint (`RestCheckpoint`) or defeat the X-Dimension Portal Boss and jump through its recovery portal to return to the normal world at **100% Light**. (While in the normal world with Light `> 0`, killing normal enemies still restores Light. Consuming corpses NEVER restores Light in either state.)
3. **Unified Guard supersedes old Guard splits:** A single unified **Guard** (`110 HP`, `1 Heart`, `1.2s` stun, `20 Light`) is canon. Do NOT revive older Stun Guard, Dash Guard, or Push Guard variants.
4. **Preserved Non-Negotiables (Unchanged):**
   - 30-room Chapter 01 structure (`R1`..`R17`, `P1`..`P27`, `R_SCI`).
   - Light drain paused in `R1` and `P1`, starting on first entry to `P2`.
   - 4 shapeshift forms (`roach`, `bat`, `mole`, `rat`); last consumed eligible creature determines stored form; consuming disabled while transformed.
   - Corpse-unlocked staff abilities: `Static Pulse` (3 Guard corpses) and `Volatile Rupture` (3 Scientist corpses).
   - Hollow Shoebill underground finale in `R12` with wing-sever transition (Phase 1 `220 HP` -> severed wing -> Phase 2 `240 HP`).
   - 3 seals (`seal_cistern`, `seal_prison`, `seal_burrow`) and 3 endings (`the_new_specimen`, `witness_of_the_cage`, `the_false_horizon`).
   - Strict GDScript 2.0 static typing, zero `await`/coroutines in shipped `scripts/` and `scenes/`, Intel UHD Gen12 60 FPS Forward+ budget (`SDFGI`, `VoxelGI`, `SSIL`, built-in `VolumetricFog`, `MSAA`, `UPDATE_ALWAYS` probes hard OFF).

### Label Key
- **CANON (SUPERSEDING):** Agreed rules that override prior design or legacy code.
- **ESTABLISHED REFERENCE:** Source-grounded baseline from existing project documents and build.
- **ADOPTED PHASED PLAN:** Selected concepts scheduled into Phases 1-7 (`docs/COMPENDIUM_PHASE_ROADMAP.md`).
- **GUARDRAILS:** Mandatory rules (#1-#48) enforced across every phase.

---

## 1. The X-Dimension (CANON - Part III §2 & §2.1)

The X-Dimension is **always present outside the active Light radius**. While Light remains above zero, its creatures are passive and cannot cross into the illuminated safe area. At zero Light, the protective boundary collapses, the X-Dimension becomes fully active, and its creatures turn hostile.

| System | Canonical Rule | Design Consequence |
| :--- | :--- | :--- |
| **Light above zero** | Normal world active inside Light radius; X-Dimension visible in monochrome outside the active Light radius. | Player can observe and study threats before they activate. |
| **Creature state (`Light > 0`)** | X-Dimension creatures are **passive** (patrol, sleep, feed, groom, or react to each other - do not all stare at Subject 777) and **cannot enter the illuminated safe area**. | The Light boundary is reliable safety; never casually break this rule. |
| **Player interaction (`Light > 0`)** | Player can attack X-Dimension creatures from inside the Light. | Enables pre-emptive tactics and learning vulnerabilities. |
| **Light reaches zero** | Safe boundary collapses; environment becomes extremely dark/monochrome; creatures turn **hostile**. | Zero Light is a major state transition, not merely a low resource. |
| **Recovery** | Ordinary Light pickups, normal kills, and corpse consumption do **NOT** restore Light while at zero Light. Player must reach a designated Light Checkpoint (`RestCheckpoint`) OR defeat a very difficult X-Dimension boss. | Excursion has a clear objective and return condition. |
| **Boss recovery** | Defeating the X-Dimension boss opens a recovery portal. Jumping through returns the player to the normal world with **100% Light**. | High-risk alternative escape, not routine farming. |
| **Combat illumination** | Melee swings (`MeleeSlash`), shards (`ShardProjectile`), and pebbles (`PebbleProjectile`) leave **temporary light trails**. | Combat briefly reveals fragments of environment/geometry without restoring Light protection or permanently marking enemies/safe zones. |

### Zero-Light Transition Beat & Fairness Rules (§2.1)
- **Transition beat at `Light == 0`:** Brief ambience drop (`short_silence`), grayscale deepens, hand animation plays, distant creatures begin moving/activating, then tense threat audio returns.
- **Temporary light trails:** Reveal only a local slice of space and nearby geometry. Trail duration, radius, and intensity must be tuned to room scale, projectile speed, and enemy density so combat remains tense without permanent illumination.
- **Fairness in darkness:** Every unavoidable/lethal threat requires a non-visual audio cue or visible pre-attack tell. Avoid pure black-on-black silhouettes for damaging enemies.
- **Checkpoints:** Must remain memorable, readable destinations in darkness, never invisible goals hidden in black.
- **Optional Zero-Light rewards:** Include a small number of X-Dimension-only routes, caches, or lore finds to reward voluntary exploration without forcing repeated Zero-Light trips.

---

## 2. Existing Lost Husk Roster & Global Combat Rules (ESTABLISHED REFERENCE - Part III §3 & §3.1)

Do not invent stats for fields marked TBD without verifying current build values in Phase 6.

| Enemy | Established Identity & Behaviour | Caution / Notes |
| :--- | :--- | :--- |
| **Guard** | Human security combatant; baton, stun, and knockback. Closes distance before striking. Recorded values: `110 HP`, `1 Heart`, `1.2s` stun, `20 Light` reward. | Single unified Guard. Do NOT revive Stun/Dash/Push Guard splits. |
| **Scientist** | Human experimental/ranged status enemy. Poison attack: `100 HP`, `3s` duration, drains `5 Light/s` (`15` total), `20 Light` reward. **SOLE exception to default player knockback** (`0 Heart` damage, `0` knockback). | Verify attack delivery/range and unlock conditions in Phase 6. |
| **Regular Rat** | Common prey creature; Rat transformation form; prey for Cannibal Apex Rat. | Revalidate HP, speed, damage, and Light reward against build. |
| **Cannibal Apex Rat** | Predator that feeds on Regular Rats. Recorded values: `85` base HP (`40` min), `115` base speed, `+15` speed/stack, max `4` stacks, `+1%` size/stack, `-4` max HP/stack, reward `10 + 3 * stacks` Light. At `3+` stacks deals `2 Hearts`. Knockback while feeding releases prey. | Feeding/prey-release behaviour is as important as stats. |
| **Roach** | Small surface-crawling pest; Roach transformation form. Traverses connected collision perimeter in 360 degrees (floors, walls, undersides/ceilings); follows corners and reverses when blocked. | Its traversal identity is its value; do not reduce to a plain ground walker. |
| **Mole** | Underground ambusher; Mole transformation form. Tracks player in bounded territory, gives fair tremor warning, emerges near path, attacks, returns underground. Invulnerable underground. | Tremor telegraph must remain fair and readable. |
| **Bat** | Flying transformation creature. Individual flight paths, dive-bomb and bite; melee only in range; hittable mid-air by pebbles. Sonar is a perception tool. | Revalidate tuning in Phase 6. |
| **Phantom** | Special enemy; invisible except `2-3` frames during attack; passes through walls/platforms. Substantial Light reward. | Keep special, not routine; attack cue must be fair despite near-invisibility. |
| **Chaos Shoebill** | First major underground boss (`R12`); non-humanoid biological Chaos silhouette. Recorded two HP phases: `220 HP` -> wing-sever transition -> `240 HP` broken-wing ground melee/rubble phase. | Preserve biological animalistic silhouette and R12 underground finale. |

### Global Combat & Assimilation Rules (§3.1)
- Successful enemy hit causes player **knockback by default** (Scientist is the sole exception; Guard adds stun).
- Killing normal enemies restores Light (in normal world with `Light > 0`). **Consuming corpses NEVER restores Light.**
- `Roach`, `Bat`, `Mole`, and `Rat` are the 4 transformation forms; the last consumed eligible creature determines the next available form. Consumption is unavailable while transformed.
- Guard (`3` corpses) unlocks `Static Pulse`; Scientist (`3` corpses) unlocks `Volatile Rupture`.
- **Combat telegraph grammar (`Nine Sols` adaptation):** Distinguish **cyan-parryable** strikes from **crimson-evade** strikes selectively, with clear delayed attacks, feints, and fair punish windows (not applied to every enemy).

---

## 3. X-Dimension Creature Roster, Sound Language & Bounded Ecology (ADOPTED PHASED PLAN - Part III §5-13)

Build and validate the **Core 5** first (Phase 2) before adding Wave 2 creatures or the Portal Boss (Phase 5).

### 3.1 Core 5 Roster (Phase 2 - Part III §13)

| Priority | Creature | Role & Dominant Silhouette | Passive (`Light > 0`) vs. Hostile (`Light == 0`) Behaviour | Counterplay, Ecology & Sound Cue | Candidate Rooms |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Core 1** | **Segment Choir** | Aerial segmented hunter; long looping body | Drifts in loops beyond Light boundary. At zero Light, coils around upper geometry and lunges in a travelling wave. Only a few segments are vulnerable (pale/separated before attack wave). | Pebbles expose/stagger vulnerable segments; melee punishes low pass. Keep vulnerable segments visually countable. Cue: `segment_rattle`. | `P5`, `P25`, `P26` |
| **Core 2** | **Spike Buster** | Explosive area denial; squat mineral-like armored crawler | Resembles dormant mineral growth outside Light. At zero Light, inflates, anchors, and detonates a radial spike burst. Also explodes on death after a clear delayed fuse. | Bait detonation, retreat, cross during recovery. **Blast damages nearby X-Dimension creatures.** Cue: `death_rattle`. | `P6`, `P14`, `P22` |
| **Core 3** | **Wick Leech** | Light-trail hunter; thin pale parasite | Drifts toward temporary attack trails and stops reliably at the safe boundary. At zero Light, tracks the newest melee/shard/pebble trail toward its origin, then lashes along it. | Throw pebble/shard decoy, then relocate before leech arrives. Requires visible tracking delay and follow animation. | `P14`, `P16` |
| **Core 4** | **Null Hound** | Territorial ground pursuer; four-limbed eyeless silhouette | Patrols territory; head points toward sound rather than sprite. At zero Light, triangulates repeated footsteps/attacks/impacts and commits to a non-homing pounce at the last heard position. | Throw pebble as sound decoy to draw away. Never home after pounce commitment. Cue: `dry_click`. | `P11`, `P20` |
| **Core 5** | **Seam Eater** | Wall/floor crack ambusher; flat many-legged seam organism | Moves invisibly/subtly along architectural seams. At zero Light, emerges from a crack tell, snaps across a short line, and retreats into another seam. | Watch wall/floor seam texture, bait emergence, punish exposed body. Directional tell required. Cue: `stone_scrape`. | `P2`, `P10` |

### 3.2 Wave 2 Roster (Phase 5 - after Core 5 are proven)

- **Grief Lantern** (False beacon/lure, `P6`): Floating dim sac imitating a distant checkpoint with irregular pulse, wrong shadow, and wrong hum. Never copies the real checkpoint's complete visual language. Introduce only after real checkpoints are understood.
- **Ash Weaver** (Zone controller/trapper, `P18`/`P19`): Extrudes pale tripwire threads across gaps/corridors. Cut threads with melee, break anchor nodes with pebbles, or lure creatures into them. Strong contrast and sound cues in grayscale.
- **Bellows Maw** (Wall pressure/projectile enemy, `P17`): Ribbed valve embedded in wall; inhales loose objects/air then fires compressed debris down corridor. Cue: `low_inhale`. Never covers every escape route.
- **Hollow Diver** (Vertical shaft ambusher, `P16`/`P22`/`P23`): Eel-like shape circling vertical shafts; dives through previous player position and rebounds off opposite surface. Path-shadow/ripple preview and punishable rebound pause.
- **Borrowed Face** (Psychological echo stalker, `P21`): Mimics player's last pose passively; at zero Light executes a delayed copy of the player's last action. Bait with a safe action and move during its delay.
- **Grave Tender** (Corpse-hauling scavenger, `P14`): Collects corpses and drags them toward a nest, competing with player corpse consumption and changing room state if ignored.

*Reference-only pool (not scheduled unless warranted after Phase 5):* `Ceiling Choir`, `Pale Broodmother`, `Glass Mite`, `Mourning Bell`, `Suture Worm`, `Blind Cartographer`, `Rift Tick`, `Pale Mimic`, `Silt Eel`, `Anchor Husk`, `The Listener`.

### 3.3 X-Dimension Portal Boss (Phase 5 - Part III §7)
- **Selected Apex Boss:** **`The Unlit Choir`** - Culmination of Core 5 grammar (separate exposed vulnerable nodes/segments, body forms moving arena hazard, temporary trail-tracking attacks, sound-committed slams, detonating shells, final core emerges after interrupting repeating pattern).
- **Alternate Concepts Retained for Reference Only:** `The Borrower`, `Pale Matriarch`, `Hollow Surveyor`.
- **Victory Reward:** Defeating `The Unlit Choir` spawns an **`XDimensionPortal`**. Jumping through exits Zero-Light and returns the player to the normal world with **100% Light**.

### 3.4 Six Canonical Sound Language Cues (§10.2)

| Cue ID | Meaning | Primary User |
| :--- | :--- | :--- |
| `dry_click` | Target acquisition or tracking lock | Null Hound |
| `low_inhale` | Projectile or pressure attack charging | Bellows Maw |
| `stone_scrape` | Surface/crack traversal or approach | Seam Eater |
| `segment_rattle` | Specific segment exposed or about to attack | Segment Choir |
| `short_silence` | State transition or nearby apex threat | Zero-Light entry / Portal Boss |
| `death_rattle` | Delayed death fuse incoming | Spike Buster |

### 3.5 Silhouette Rules (§10.1)
- One dominant shape per enemy: segmented line, swollen sphere, inverted triangle, narrow blade, or broad crawling mass.
- Attack-bearing anatomy points visibly toward danger (mouth, tail, limbs, sac, horn, or exposed segment).
- Use negative space to separate limbs and segments in monochrome.
- Never rely on color coding alone; differentiate using shape, brightness, motion, and sound.
- Passive idle must be slow and restrained; hostile activation must visibly change posture and rhythm.

### 3.6 Bounded Enemy Ecology (§8 & §8.1)
Keep ecology **room-scoped and authored** (never full Rain World simulation). Cap active interactions per encounter:
- `Cannibal Apex Rat -> Regular Rat`: Hunts and feeds on Rats, gaining stacks. Save prey, lure Apex into trap, or fight a stronger fed rat.
- `Wick Leech -> light trail`: Follows newest combat trail toward origin. Throw decoy pebbles and relocate.
- `Spike Buster -> other X creatures`: Death/burst explosion damages nearby X-Dimension creatures. Bait detonation into clusters.
- `Null Hound -> noise`: Tracks footsteps, swings, and pebble impacts. Throw decoys away from route.
- `Grave Tender -> corpse`: Drags corpses to nest. Race it for consumption or follow its route as a clue.
- Compact stimulus-response rules (`Toki Tori 2+`): Roach flees light, Rat follows scent, Mole tracks floor vibration, Bat reacts to sonar.

---

## 4. High-Fit Mechanics & Native-Rule Puzzle Grammar (Part I §5-7 & Part II §4-8)

### 4.1 Best-Fit Priority Matrix (Part I §5)
- **High (build):** perception-as-navigation (Light/sonar/sound), form-combination puzzles (Roach/Bat/Mole/Rat), bounded enemy ecology, reactive environments, machinery puzzles (valves/gears/counterweights/pipes), body-as-tool (corpse/creature weight).
- **Medium (use sparingly):** short echo puzzle (1-2 lab rooms max), tendril/arena traversal (boss or environmental, do NOT add a 5th permanent form without strong reason), local gravity/airflow anomalies.
- **Low (avoid):** broad terrain sculpting (`Semblance` style), full ecosystem simulation (`Rain World` scale).

### 4.2 Core Native Puzzle Primitives (Part II §2 & §4)
Prefer combining a small set of reusable rules tied to *The Lost Husk*'s native world over one-off gimmick contraptions:
1. **Light-as-matter / Light-as-state (`Closure` + `Creaks`):** Lantern light makes specific bone walls solid (intangible in darkness; sonar reveals truth) and calcifies certain parasites into inert movable blocks/weights.
2. **Body / Corpse as Counterweight (`DeathLeap` + `Inside`):** Heavy corpses, crates, or calcified creatures hold pressure plates. **Consuming the corpse removes the weight** (explicit resource vs. utility trade-off).
3. **Acoustic / Sonar & Parry Resonance (`OVIVO` + `Nine Sols`):** Bat sonar reveals hanging resonant bells, ceiling acoustic pockets, and hidden seams. Cyan parry deflected into a resonant plate activates adjacent room machinery (crimson strikes cannot).
4. **Causal Pressure & Valve Machinery (`The Pedestrian` + `Shift Quantum`):** Rotating valves/gears visibly route flow, flood/drain chambers, power updrafts, and unlatch return shortcuts.
5. **Creature-Behaviour Keys (`Toki Tori 2+`):** Lure Mole tremors, Briar Stalker charges into brittle conduits, or Apex Rat prey chases to alter room geometry.

### 4.3 Nine-Part Puzzle Framework (Part II §5)
1. **Player's visible goal:** Door, cache, lift, sealed gate, upper ledge, or NPC.
2. **Rule:** One clear physical/behavioral rule controlling the room.
3. **Clue:** Safe demonstration, wall mark, repeated animation, or audio cue before danger.
4. **First experiment:** Low-risk test without severe damage or progress loss.
5. **State change:** Obvious visual/audio transition when triggered.
6. **Traversal payoff:** Readable new route opened.
7. **Twist:** Recombination (second switch, limited charge, enemy pressure, form swap, moving hazard).
8. **Failure feedback:** Show *why* it failed (no pressure, disconnected pipe, insufficient weight, wrong order, wrong state).
9. **Optional mastery:** Faster route, hidden cache, or safer line for players who master the rule.

### 4.4 Six-Stage Puzzle Progression (Part II §7)
`Teach` (one rule, safe) -> `Confirm` (same rule, new layout) -> `Combine` (two taught rules) -> `Pressure` (add enemy/timer/hazard) -> `Mastery` (optional cache/shortcut) -> `Echo` (revisit old rule in new biome).

### 4.5 Room-Specific Puzzle Concepts (Part II §6 - Optional/Curated Proposals)
Keep pacing varied: alternate puzzle rooms with traversal, combat, quiet, and social rooms (Guardrail #13). Never force every room into a formal puzzle.

**Hub & Core (Phase 3):**
- `P2` - *Burrow vibration relay:* Mole tremor activates buried pressure plate; observe surface ripple and lure/avoid route for optional side cache vent.
- `R_SCI` - *Specimen triage cabinet:* Three pictogram-labelled drawers (pressure, Light, heat); Scientist dialogue gives partial context for optional safe vent + research token.
- `P3` - *Drainage counterweight:* Heavy loose object or corpse holds elevated counterweight for blocked drain gate; consuming the corpse removes its weight.
- `P4` - *Twin-gear return lock:* Gear 1 moves counterweight exposing route to Gear 2; Gear 2 aligns return bolt shortcut to `R1`.
- `P5` - *Belfry resonance cache:* Three suspended pitch bells revealed by Bat sonar; wall carving/ambient sequence gives order; safe first bell teaches sonar interaction.
- `R8` - *Silence-as-floor crossing:* Ambient audio drops; read water ripples and lantern flicker to pick fair stepping stones.

**Wing I - Lake / Cistern (Phase 3):**
- `P16` - *Undertow current routing:* Manual valve redirects current across two channels to drift a floating platform away from leech breach zone.
- `P17` - *Sluice pressure sequence:* Two valves control lower gate flood vs. upper updraft; pressurize to ascend, vent to exit; optional sonar cache above main path.

**Wing II - Forest / Lab / Prison (Phase 3):**
- `P11` - *Mole-only ground map:* Branching buried seams visible in Mole Form via soil vibration/cracks (one loops back, one reaches subfloor cache).
- `P18` - *Spore geyser rhythm:* Three offset geysers with visual puff + audio rumble tells; safe ledge rests; later Briar Stalker reacts to disturbance.
- `P19` - *Root reliquary three-way junction:* Each branch teaches one rule (Mole seam, CrumbleBridge, spore geyser); optional cache combines two branches deliberately.
- `P21` - *Archive scent / terminal cross-clue:* Incomplete console record paired with Rat Form scent trail leading to hidden wall plate containing the missing line.
- `P20` - *Briar Stalker lure:* Bait root mimic scythe rush into a distinct brittle conduit support to break open the route to `P10`.
- `P10` - *Parry-to-unlock mechanism:* Deflect a cyan-telegraphed Warden strike near a resonant security plate to expose the Warden's weak side (arena interaction, not a separate switch hunt).

**Wing III - Ice / Burrow (Phase 4):**
- `P14` - *Predator feeding chain:* Optional puzzle letting Apex Rat chase prey across collapsible bridge, then collapsing bridge to separate predator without harming prey.
- `P22` - *Brittle ice load distribution:* Shelf breaks under repeated weight; single jump or Mole route crosses safely, deliberate break lowers a secret ledge into reach.
- `P23` - *Sonar ceiling route:* Bat sonar reveals 3 ceiling anchors (2 safe ledges, 1 hollow acoustic pocket hiding cache) distinguished by echo length.
- `P24` - *Stillness / brood approach:* Zero-enemy anticipation lead-in before `R15`; move only when floor pressure pulse retreats.

**Wing IV - Blood Moon / Finale (Phase 4):**
- `P9` - *Three-seal airlock logic:* Three distinct physical seal sockets powered in architectural order; console confirms each seal individually.
- `P25` - *Eclipse beam shadow path:* Rotating beam swept across bridge; pillars + CrumbleBridge provide cover; optional Roach vent runs behind emitter to cache.
- `P26` - *Updraft and beam timing:* Bat Form glides updraft through sweeping beam to side niche; human form interacts with cache.
- `P27` - *Descent hatch vertical drop:* Two airflow layers and one safe pocket; silence emphasizes visual wind cues for timed drop release.
- `R12` - *Shoebill arena machinery:* Boss attacks can break a floor plate to expose buried mechanism or shift cover for pebble lines while keeping the boss duel central.

---

## 5. Master Guardrails Checklist (#1-#48 - GUARDRAILS)

### Avoid Gimmick Soup (Part I §7)
1. One room teaches one primary new rule; combine with a second only after the first is understood.
2. Show a mechanic in a safe context before demanding it under enemy pressure.
3. Traversal gates communicate the required form through shape, material, sound, or environmental evidence.
4. Optional secrets reward curiosity; mandatory progression must not require obscure pixel hunting.
5. Every puzzle has a readable feedback loop: action, response, state change, confirmation.
6. Prefer mechanics reinforcing Light, consumption, forms, facility machinery, ecological horror, or memory.
7. Do not add an ability just because another game has it; ask what new topology or decision it creates.
8. Quiet rooms, recovery rooms, and environmental storytelling are valid encounter beats.
9. Use short, low-cost failure loops for precision challenges; preserve checkpoints before longer fights.
10. Any temporary loss/alteration of controls must be signalled, brief, and narratively justified.
11. Prototype combinations on paper first: verbs, state changes, object interactions, and exploits.
12. Keep accessibility diegetic: clear telegraphs, reduced flashing, readable contrast, and optional skips.

### Puzzle Design Guardrails (Part II §8)
13. Do not make every room a formal puzzle. Alternate puzzle, traversal, combat, social, quiet, and secret rooms.
14. Make the player observe a mechanic before demanding mastery.
15. Every puzzle needs a visible goal and traceable cause-and-effect chain.
16. Prefer small reusable environmental rules combined in new ways over bespoke one-off contraptions.
17. Make wrong states readable (why a valve lacks pressure, why a wire is dead, why a creature ignored bait).
18. Do not use color alone to signal important states; pair with shape, icon, animation, position, or audio.
19. Do not require pixel-hunting for mandatory progression; optional secrets need consistent clue language.
20. Do not hide a key interaction behind an enemy hitbox or camera edge.
21. Keep timing challenges separate from logic challenges until the player understands both.
22. Use backtracking puzzles sparingly; shortcuts reward solving rather than forcing repeated travel.
23. Do not copy case-study puzzles verbatim; adapt principles into original roles and constraints.
24. Prototype each puzzle as a simple diagram and numbered solution before building it.

### Enemy Sheet & Iteration Checklist (Part III §4.1 & §12)
25. **Identity:** One-sentence fantasy and one signature verb.
26. **Read:** Silhouette, idle behavior, sound cue, pre-attack tell, and danger direction.
27. **Fight:** Approach, attack, recovery, vulnerability, movement limits, and counterplay.
28. **Aftermath:** Death behavior, corpse/consumption interaction, Light reward, ecology reaction, room consequence.
29. Write a one-sentence role; if it needs three sentences, the identity is too broad.
30. Draw a black silhouette; body direction and likely attack must read without color.
31. Define one signature movement verb and one signature attack.
32. Define passive behavior when the player is absent or protected by Light.
33. Define aggro trigger: distance, sight, sound, vibration, Light state, or territory.
34. Specify wind-up, active hitbox, recovery, cooldown, and interruption rules.
35. Specify staff, pebble/shard, jumping, knockback, and shapeshift form interactions.
36. Test alone in a safe room before placing over hazards or beside another enemy.
37. Test in groups; check overlapping tells and knockback into other hitboxes.
38. Define death state, corpse use, Light reward, and ecology consequences.
39. Create fair variants by changing one dimension (timing, range, direction, surface, pattern, or recovery).
40. Only then design an elite or boss that recombines learned behaviors.

### Final Design Principles (Part III §15)
41. Behavior before stats. A memorable enemy is defined by what it makes the player do.
42. Readability before surprise. Horror can hide information, but combat must communicate the rule that caused damage.
43. Ecology before crowd size. A few creatures with relationships beat many unrelated attackers.
44. Light is a world rule. The safe boundary is dependable while Light remains; collapse at zero feels consequential.
45. Temporary illumination is information, not safety. Trails reveal fragments but never restore protection.
46. One new behavior at a time. Teach, then combine.
47. Use the room as part of the enemy: geometry, water, ceilings, vents, hazards, and routes belong to encounter design.
48. Keep proposals separate from canon. Select creatures that fit story and progression; discard the rest.
