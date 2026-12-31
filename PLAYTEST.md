# The Lost Husk — AI Playtest Guide

## Run
`playtest/run.sh <inputs> [flags]` (auto-resolves `mesa-vulkan-drivers`/`xvfb`/Godot 4.7.1, imports on first run, fixed 60 FPS, prints harness lines + up to 10 distinct errors).
Flags: `--room=R1` `--spawn=start` `--light=80` `--xdim=0|1` `--hearts=5` `--pebbles=0` `--form=roach|bat|mole|rat` `--abilities=static_pulse,volatile_rupture,poison_shard,greed_siphon` `--corpses=guard:0,scientist:0,creature:0` `--flags=f1,f2` `--seed=1337` `--save-dir=user://playtest_saves/` `--shot-dir=res://playtest/out/`
Input file (1 cmd/line, `#` comments): `<frames> <actions|none>` | `snap` | `shot <name>` (640x360 PNG in `playtest/out/`).
Map legend (30x15, 32px): `@` player, `#` solid, `E` enemy, `x` corpse, `D`/`L` open/locked door, `!` hazard, `N` NPC, `C` checkpoint (`P3`,`P5`), `O` X-Dim portal, `G` switch, `B` pebble box (`P10`), `+` sanity pickup, `?` cache (X-Dim-only caches in `P5`,`P11`,`P16`,`P25`).

## Actions (InputMap)
Move/Jump: `move_left`, `move_right`, `move_up`, `move_down`, `jump`
Combat/Survival: `attack`, `parry`, `pebble_throw`, `heal`, `consume`, `shapeshift`, `ability_cast`, `slot_1`, `slot_2`
UI/Dialogue: `toggle_map`, `pause`, `ui_accept`, `ui_cancel`, `ui_up`, `ui_down`

## Room Connections (`[flag]` = locked door)
- Core: `R1`->P1,P4[p4_shortcut_open] | `P1`->R1,P2 | `P2`->P1,R_SCI | `R_SCI`->P2,P3 | `P3`->R_SCI,P4,P5 | `P4`->R1[p4_shortcut_open],P3
- Hub: `P5`->P6,P3,R16[seal_cistern],P10[p10_miniboss_dead],P11,P14 | `P6`->P5,R8,P9 | `R8`->P16,P6 | `P9`->P6,P25[r12_gate_open]
- Wing I (Lake): `P16`->P17,R8 | `P17`->R16[p17_sluice_open],P16 | `R16`->P5[seal_cistern],P17
- Wing II (Forest/Lab): `P11`->P5,P13[r12_boss_dead],P18 | `P18`->P11,P19 | `P19`->P18,P20,P21 | `P20`->P19,P10 | `P10`->P5,P20 | `P21`->P19
- Wing III (Ice/Burrow): `P14`->P5,P22 | `P22`->P14,P23 | `P23`->P22,P24 | `P24`->P23,R15 | `R15`->P24,P5[seal_burrow]
- Wing IV (Blood Moon/Finale): `P25`->P9,P26 | `P26`->P25,P27 | `P27`->P26,R12 | `R12`->P27,P13[r12_boss_dead] | `P13`->R12,P11,R17[r12_boss_dead] | `R17`->P13

## Enemies per Room (from `scenes/rooms/ch01/*.tscn`, incl. X-Dimension)
- Safe (0 enemies): `R1`, `P1`, `R_SCI`, `P3`, `P4`, `R8`, `P24`, `P27`, `P13`, `R17`
- `P2`: roach:2, mole:1, weeping_watcher:1, seam_eater:1 | `P5`: roach:3, bat:3, segment_choir:1 | `P6`: weeping_watcher:1, spike_buster:1, grief_lantern:1
- `P9`: guard_enemy:1, scientist_enemy:1, husk_crawler:1 | `P10`: guard_enemy:1, scientist_enemy:1, roach:1, bat:1, seam_eater:1
- `P11`: mole:3, weeping_watcher:1, null_hound:1 | `P14`: regular_rat:3, cannibal_apex_rat:1, spike_buster:1, wick_leech:1, grave_tender:1
- `P16`: undertow_leech:3, wick_leech:1, hollow_diver:1 | `P17`: undertow_leech:3, bellows_maw:1 | `R16`: sluice_matriarch_boss:1
- `P18`: briar_stalker:2, ash_weaver:1 | `P19`: briar_stalker:3, weeping_watcher:1, ash_weaver:1 | `P20`: briar_stalker:3, guard_enemy:1, scientist_enemy:1, null_hound:1 | `P21`: briar_stalker:3, borrowed_face:1
- `P22`: rime_skater:3, spike_buster:1, hollow_diver:1 | `P23`: rime_skater:3, hollow_diver:1 | `R15`: rat_king_boss:1, regular_rat:2, cannibal_apex_rat:1
- `P25`: eclipse_wraith:2, briar_stalker:1, segment_choir:1, unlit_choir_boss:1 | `P26`: eclipse_wraith:3, segment_choir:1 | `R12`: hollow_shoebill_boss:1

## Zero-Light X-Dimension & Recovery
- `Light > 0` (drain paused in `R1`/`P1` until `P2`): monochrome exterior outside Light radius; X-Dim creatures stay passive outside safe Light (attackable from inside Light); normal kills restore Light.
- `Light == 0` (`x_dim_active`): replaces 5s grace instant-death; boundary collapses (`short_silence` beat) and all X-Dim creatures (`segment_choir`, `spike_buster`, `wick_leech`, `null_hound`, `seam_eater`, `grief_lantern`, `ash_weaver`, `bellows_maw`, `hollow_diver`, `borrowed_face`, `grave_tender`, `unlit_choir_boss`) turn hostile.
- Melee, shards, and pebbles leave temporary local light trails + sound events only (never restore Light protection). While `x_dim_active`, `SanityPickup`, normal kills, and corpse `consume` do **not** restore Light (corpse `consume` never restores Light).
- Recovery (`100%` Light, exits `x_dim_active`): reach a `RestCheckpoint` (`P3`, `P5`) OR defeat `The Unlit Choir` (`unlit_choir_boss` in `P25`) and jump through its `XDimensionPortal` (`O`).

## Unlocks: Abilities, Seals & Endings
- Shapeshift (`shapeshift`, 15 Light, 10s): `consume` dead `roach`, `bat`, `mole`, or `rat` (`regular_rat`/`cannibal_apex_rat`); last consumed stored.
- `static_pulse` (20 Light, 1.8s stun): `consume` 3 `guard_enemy` corpses (`P9`,`P10`,`P20`). `volatile_rupture` (25 Light, 50 AoE dmg): `consume` 3 `scientist_enemy` corpses (`P9`,`P10`,`P20`). `pebble_box` (8 pebbles): `P10`.
- Passives: `unlocked_greed_siphon` (+50% kill Light) = kill `rat_king_boss` (`R15`); `unlocked_poison_shard` (+35% shard dmg) = kill `hollow_shoebill_boss` (`R12`, 220->wing-sever->240 HP).
- 3 Seals (open `P9` airlock -> `r12_gate_open` -> `P25..R12`): `seal_cistern` (`R16`), `seal_prison` (`P10` miniboss `guard_enemy`), `seal_burrow` (`R15`).
- Endings (walk right `x>=2240` in `P13` after `r12_boss_dead`):
  - `the_new_specimen`: Reckoning Tier 2 (assimilation >= 0.65 OR `guard+scientist` corpses >= 4 OR both `static_pulse` & `volatile_rupture`).
  - `witness_of_the_cage`: Tier < 2 AND `true_ending_witnessed` (`R17` terminal) AND (`p21_quarantine_log` OR human corpses < 3 OR >= 2 hidden caches).
  - `the_false_horizon`: default when neither condition above is met.
