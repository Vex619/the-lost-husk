# The Lost Husk

**A 2D psychological horror Metroidvania built in Godot 4.7.1 (Forward+).**

Wake inside Containment as **Subject 777**. Carry a dying ring of Light across 30 interconnected chambers spanning four sunken wings. Outside your lantern's radius waits the monochrome **X-Dimension**—passive while your Light holds, lethal the instant it collapses to zero.

---

## Key Features (Chapter 01)

- **Dual-World Light & Zero-Light X-Dimension**
  - While `Light > 0`, the X-Dimension renders in monochrome beyond your safe Light boundary; its creatures stay passive and cannot cross in, though you can probe or strike them from safety.
  - At `Light == 0`, the protective boundary collapses into deep monochrome and all 12 X-Dimension species turn hostile. Melee swings, shards, and pebbles carve only temporary local light trails—never restoring protection. Escape requires reaching a **Light Checkpoint** (`P3`, `P5`) or defeating **The Unlit Choir** (`P25`) and entering its recovery portal (`100%` Light).
- **Corpse Assimilation & 4 Shapeshift Forms**
  - Consume fallen creatures to wear their form (`Roach`, `Bat`, `Mole`, `Rat`) for 360° wall-crawling, sonar flight, subfloor burrowing, and scent tracking—never restoring Light.
  - Assimilate Guards (`Static Pulse`) and Scientists (`Volatile Rupture`) to unlock staff abilities while shifting your Reckoning path toward one of **three endings** (`the_new_specimen`, `witness_of_the_cage`, `the_false_horizon`).
- **30 Interconnected Rooms Across 4 Sunken Wings**
  - Core Hub (`R1`–`R8`, `R_SCI`), Wing I (*Black Lake / Cistern*), Wing II (*Rot-Forest / Lab / Prison*), Wing III (*Black-Ice Rift / Burrow*), and Wing IV (*Blood-Moon & Underground Finale*).
  - Native-rule puzzle primitives: Light-as-matter bone walls, calcified parasites, corpse counterweights (consuming removes weight), Bat sonar / cyan-parry resonant plates, and pressure-valve machinery.
- **30-Species Bestiary & Boss Encounters**
  - Core roster (Guard, Scientist, Regular & Cannibal Apex Rats, Roach, Mole, Bat, Phantom) + 12 X-Dimension threats (`Segment Choir`, `Spike Buster`, `Wick Leech`, `Null Hound`, `Seam Eater`, Wave 2 ecology).
  - Multi-phase bosses including the **Sluice Matriarch** (`R16`), **Rat King** (`R15`), **The Unlit Choir** (`P25`), and the two-phase **Hollow Shoebill** (`R12`, wing-sever transition).
- **Intel UHD Gen12 60 FPS Forward+ Budget**
  - Pure analytical 2D shaders (`sanity_darkness.gdshader`, `dither_fog.gdshader`, `actor_rim_light.gdshader`, `terrain_surface_storytelling.gdshader`, `bunker_interior_depth.gdshader`, `diegetic_arc_hud.gdshader`). Zero `SDFGI`/`VoxelGI`/`SSIL`/`VolumetricFog`/`MSAA`, zero `await` coroutines in shipped scripts.

---

## Controls

| Action | Keyboard / Mouse | Gamepad |
| :--- | :--- | :--- |
| Move | `A` / `D` or Arrow Keys | Left Stick / D-Pad |
| Jump | `Space` / `W` / `Up` | South (`A` / Cross) |
| Attack | `J` / `X` / Left Click | West (`X` / Square) |
| Parry | `Shift` / `Q` | `LB` |
| Pebble Throw | `K` / Right Click | `RB` |
| Heal | `F` / `C` | East (`B` / Circle) |
| Consume Corpse | `E` | North (`Y` / Triangle) |
| Shapeshift | `R` | `LT` |
| Cast Staff Ability | `V` | — |

---

## Running & Verifying

Requires **Godot 4.7.1 (stable)**.

```bash
# Launch the game
godot --path .

# Static script & scene syntax check
godot --headless --path . --check-only --quit

# Deterministic 60 FPS playtest harness (see PLAYTEST.md for all flags)
bash playtest/run.sh playtest/smoke.txt
```

## Documentation

- [Primary Design Compendium](docs/PRIMARY_DESIGN_COMPENDIUM.md) — Canonical mechanics, X-Dimension rules, ecology, and puzzle grammar
- [Compendium Phase Roadmap](docs/COMPENDIUM_PHASE_ROADMAP.md) — 7-phase implementation plan and verification gates
- [Compendium Phase 6 Audit Report](docs/COMPENDIUM_AUDIT_REPORT.md) — Live roster, telegraph grammar, darkness fairness, and 60 FPS audit
- [AI Playtest Guide](PLAYTEST.md) — Harness flags, room graph, enemies, unlocks, and ending conditions
