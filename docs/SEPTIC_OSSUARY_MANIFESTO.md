# SEPTIC OSSUARY — VISUAL BIBLE 02 (DARK OXBLOOD & CORPSE-FOG)

**Movement:** *Septic Ossuary* — **Revised Phase 0 Direction: Sadistic Oxblood & Corpse-Fog**  
**Project:** *The Lost Husk* (Chapter 01 = Complete Game, 30 Rooms, 4 Wings, 3 Seals, ~45–60 min)  
**Target Renderer:** Godot 4.7.1 Forward+ (`TEXTURE_FILTER_NEAREST` everywhere, `canvas_items` stretch)

> **Supersedes:** Earlier 20-color grey-concrete / heavy-gore palette (`Value <= 62%`). AI-generated reference `seed_a_prison_corridor` is **rejected and discarded** as smooth generic AI output.

---

## I. Space & Architectural Suffocation

The bunker does not showcase gore; it is a black, iron-oxide oubliette closing slowly around the wanderer. Corridors, detention alcoves, and observation galleries are asymmetrical cross-sections where jagged dark oxblood lintels, corroded black-iron rebar, and sparse hanging filaments crush the upper fifth of the frame while leaving walkable stone ledges unmistakably clean. **At least 50% of every frame lives in pitch void and darkest oxblood shadow (`#040305`, `#0C0609`, `#170A0F`).** Walls are ALWAYS sadistic dark oxblood-maroon—**zero white walls, zero grey concrete**. Every bay is labored over with irregular ashlar brick courses, spalled edges, bolted iron plates, and recessed drain grates. Space never stays neutral on return: mandatory backtracks quietly subtract light, thicken cold fog, and shift background apertures into unblinking stillness.

## II. Color, Restrained Dread & Corpse-Fog Materiality

Brightness is a currency hoarded for dread, never spent on spectacle. All environment, prop, mural, and creature surfaces are locked strictly to the **16-color "Sadistic Oxblood & Corpse-Fog" palette** (indices `0..15`, fitting `anidoodle` `PixelDraft` 4-bit op packing), capped at **`Value <= 52%`** (max `#7D857B`, V = 52.2%). There are zero white or neutral grey walls, no neon crimson, no hot magenta, and no arcade mint green. Deep oxblood-maroon walls carry rich low-value chroma (`V <= 29%`, max `S = 56.8%` on `#4A2029`) so shadow planes stay unmistakably blood-iron dark rather than washing into slate grey.

Horror relies on **restrained, non-loud dread**—NO loud blood or pus plastering. Organic hints are whispered in darkness (a faint `#4A2029` seepage hairline down mortar, a half-swallowed `#241A24`/`#382936` bruised ridge behind bars, muted `#4D4730` chitin rib curves). Tension breathes through **layered, drifting `2x2` Bayer-dithered cold corpse-verdigris fog** (`#0D1412`, `#16211E`, `#22302B`) pooling across floor slabs, leaking silently beneath cell bars, and parting against crisp **`#32423B`** walkable stone top rims. Solitary **1-cell `#7D857B`** specular catchlights appear LAST and sparingly so dark pixels read as cold, wet, and breathing.

## III. Hand-Crafted `anidoodle` Pixel-Grid Discipline

Environment plates, room prototypes, and animated pixel loops are authored genuinely by hand via the **`anidoodle` `pixelArt` pipeline** at native **`320x180`** art resolution and exported via exact **`4x` integer `blit` (`NEAREST`) -> `1280x720`** with **0 off-palette pixels**, zero anti-aliased halos, zero smoothing, and zero `ctx.filter`. Deterministic `rng(seed)` only; no AI slop smoothing (earlier `seed_a_prison_corridor` is rejected/discarded). Atmospheric corpse-verdigris fog uses deterministic **`2x2` ordered Bayer dithering** stepping cell-by-cell (`6 FPS`, every 2 frames of a 24-frame seamless loop). Existing `.tscn` mural/prop anchor dimensions remain preserved via strict integer `NEAREST` upscaling (`2x NEAREST` from `W/2 x H/2` where asset dimensions differ from `1280x720`), with `TEXTURE_FILTER_NEAREST` enforced across the entire scene tree (removing legacy linear filtering on `HandDrawnProp`).

## IV. Anti-Human Silhouette Law

Zero human silhouettes, humanoid figures, human faces, hands, skulls, hooded corpses, or bilateral upright skeletons may appear in any environment mural, prop, hallucination sting, or enemy sprite. The horror is strictly biological assimilation and indifferent non-human anatomy: calcified baleen ribs, discreet shadow-tucked pore clusters, bar-crushed necrotic ridges, split crustacean molts, coiled beast intestines, horizontal cephalopod apertures, blind segmented larvae, and the towering avian horror of **The Hollow Shoebill**. Only the wanderer protagonist retains a cloaked silhouette—and even the fallen predecessor in `P13` is reduced to an abandoned wide-brim hat and cracked twin-lantern half-absorbed into a burst chitin cocoon.

## V. Kinetic & Acoustic Restraint

Motion and sound obey scarcity so the smallest twitch carries weight. Background organic boil, drifting corpse-fog bands, and peripheral living anomalies (a spindly blind cave-arachnid crossing an upper-right crack on stepped frames; a swollen gill-sac retracting behind `P11` bars when watched) step at `5–8 FPS` on pixel-snapped vertices, never drifting smoothly at `60 FPS`. Audio rests on a `-20 dB` subterranean silence floor with zero screaming stingers: quiet surface-adaptive footsteps (`-21` to `-24 dB`, 5 surfaces x 4 takes via `earshot` and CC0 Foley), weighted cloaked-air jump/wall-kick whooshes, and dry staccato bill-clacks echoing ahead of the final arena. Craftsmanship shows in what is withheld.

---

## Locked 16-Color Master Palette — *Sadistic Oxblood & Corpse-Fog*

Exact `0..15` indices for `anidoodle` `PixelDraft` 4-bit op packing (`max_colors: 16`, `max_value_pct: 52`, `0` off-palette pixels, zero white/grey walls):

| Idx | Hex | V% | Role & Strict Usage Rule |
|---:|---|---:|---|
| 0 | `#040305` | 2.0% | Pitch abyssal void / deep cell black (part of `>= 50%` dark floor) |
| 1 | `#0C0609` | 4.7% | Darkest oxblood wall shadow / corroded black iron (part of `>= 50%` dark floor) |
| 2 | `#170A0F` | 9.0% | Sadistic dark oxblood-burgundy wall base — **NO grey/white!** (part of `>= 50%` dark floor) |
| 3 | `#261118` | 14.9% | Dark bruised-maroon / iron-oxide masonry mid |
| 4 | `#371921` | 21.6% | Lit oxblood-plum brick bevel / oxidized wall edge |
| 5 | `#4A2029` | 29.0% | Faint coagulated seepage / stressed masonry fissure (subtle only — NOT loud gore) |
| 6 | `#130D14` | 7.8% | Deep bruised-violet shadow / wet bar dark |
| 7 | `#241A24` | 14.1% | Tarnished bruised-plum iron / shadow organic contour |
| 8 | `#382936` | 22.0% | Subtle bruised-flesh ridge — whispered in darkness, never loud |
| 9 | `#0D1412` | 7.8% | Deep cold fog shadow / damp crevice |
| 10 | `#16211E` | 12.9% | Low corpse-verdigris fog band — `2x2` Bayer-dithered |
| 11 | `#22302B` | 18.8% | Mid drifting fog curl / damp walkable bevel base |
| 12 | `#32423B` | 25.9% | **RESERVED** walkable stone top rim — cold fog-lit contrast |
| 13 | `#292619` | 16.1% | Dark olive-bile stain / drain filth (restrained) |
| 14 | `#4D4730` | 30.2% | Muted calcified chitin / dim deep-cell rib hint |
| 15 | `#7D857B` | 52.2% | **1-cell cold wet specular glint — sparse only** (`V = 52%` ceiling) |

**Exempt Gameplay Accents ONLY (never used for architecture, fog, or murals):**
- Player lantern: `#38F5FF` (`V = 100%`)
- Boss telegraph: `#A63434` (`V = 65.1%`)

**Palette Ceiling (enforced by `asset_report.py --max-colors 16`):** `unique_colors <= 16` (0 off-palette pixels), `Value <= 52%` (`#7D857B` sparse specular only), dark-mood share **`>= 50%`** in `#040305` / `#0C0609` / `#170A0F`.

## Luminance Separation Bands (`sanity = 100` and `sanity = 25`)

| Layer | Target Value / Indices | Enforcement |
|---|---|---|
| Pitch void, deep cells, crushing ceiling | `2% – 9%` (`#040305`, `#0C0609`, `#170A0F`) | **`>= 50%` of total canvas**; heavy negative space |
| Dark oxblood-maroon walls & ironwork | `5% – 29%` (`#0C0609` – `#4A2029`, `#130D14`, `#241A24`) | Zero white/grey walls; subtle fissures and whispered organic ridges only |
| Drifting cold corpse-verdigris fog | `8% – 19%` (`#0D1412`, `#16211E`, `#22302B`) | Layered `2x2` Bayer-dithered horizontal drift stepping at `6 FPS` |
| Walkable platform stone top rim | `19% – 26%` (`#22302B` base + `#32423B` rim) | **Reserved** cold fog-lit rim separating playable floor from oxblood walls |
| Sparse wet specular & chitin glints | `30% – 52%` (`#4D4730`, `#7D857B`) | Deep-cell rib hints and **1-cell** catchlights placed LAST |
| Gameplay cues ONLY (exempt from cap) | `> 52%` | Player cyan lanterns (`#38F5FF`), boss attack telegraphs (`#A63434`) |

---

## Rejected References

- **`seed_a_prison_corridor` AI image (`seed_a_prison_corridor_1797826376309.jpg`):** Rejected and discarded. Smooth generic AI output with washed grey/bright lighting violating the dark oxblood, crisp `anidoodle` `320x180 -> 4x` pixel-art, and restrained-gore mandates. Do not reuse, trace, or reference.

---

## 30-Room, 4-Wing, 3-Seal World Architecture (~45–60 min)

Chapter 01 expands from 16 legacy rooms into a **30-room interconnected nightmare** (`16` existing rooms upgraded + `14` new rooms: `P16–P27`, `R16`, `R17`). All 30 rooms obey the 16-color Visual Bible 02 palette, `TEXTURE_FILTER_NEAREST`, and the anti-human silhouette law. Each wing ends in a non-human boss that breaks one progression seal (`seal_cistern`, `seal_prison`, `seal_burrow`) required to unlock Wing 4's final descent.

| Zone | Rooms (Unique Count) | Boss | Seal Broken / Gate |
|---|---|---|---|
| **Core Hub** *(feeds Wing 1)* | `R1, P1, P2, R_SCI, P3, P4, P5, P6, R8` (**9** existing) | — | Starting loop, shortcuts & mandatory backtrack spine |
| **Wing 1 — Black Lake / Flooded Intake** *(with Core Hub: 12 rooms total)* | `P16, P17, R16` (**3** new) — `lake_water` terrain + *UndertowLeech* | *Sluice Barnacle Matriarch* (`sluice_matriarch_sheet.png`) | Breaks **`seal_cistern`** |
| **Wing 2 — Tangled Rot-Forest & Labs** | `P11, P18, P19, P20, P21, P10` (**6**: 2 existing + 4 new) — `forest_earth` terrain (`P18–P21`) + *BriarStalker* | *The Flayed Carapace* | Breaks **`seal_prison`** |
| **Wing 3 — Black-Ice Rift / Septic Burrow** | `P14, P22, P23, P24, R15` (**5**: 2 existing + 3 new) — `ice_glacier` terrain (`P22–P24`, `is_icy_terrain = true`, `floor_traction_scale = 0.36`) + *RimeSkater* (`P24` silence room) | *The Ossuary Brood-Knot* | Breaks **`seal_burrow`** |
| **Wing 4 — Blood-Moon Approach & Underground Bunker Finale** | `P9` (3-Seal airlock), `P25, P26, P27` (`blood_moon_sky` exterior parapet/spire/hatch + *EclipseWraith*, `P27` silence room), **`R12, P13, R17`** (**return underground**: `oxblood_lab` / `oxblood_prison`, zero sky!) (**7**: 3 existing + 4 new) | *The Hollow Shoebill* (`HollowShoebillBoss`, 2-phase Souls boss in `R12`) | Requires all 3 seals (`has_all_seals()`) |

**Unique Room Check:** `9 + 3 + 6 + 5 + 7 = 30` unique rooms (`16` upgraded + `14` new, zero double-counting).

### Phase 4 Outer Terrains & Return Underground
- **4 Distinct Outer Horror Terrains** (locked to 16-color Visual Bible 02 palette, `320x180 -> 4x NEAREST`, zero human silhouettes; `#A63434` exempt accent only on `blood_moon_sky_bg.png`, `EclipseWraith`, and *Hollow Shoebill*):
  1. **Water — Black Lake (`lake_water` / `P16, P17, R16`):** `UndertowLeech` (submerged untargetable ambush glide -> ripple telegraph -> breaching lunge).
  2. **Earth — Tangled Rot-Forest (`forest_earth` / `P18–P21`):** `BriarStalker` (camouflaged root-mimic -> erupting root spikes applying `player.apply_snare()` -> scythe rush; zero wild flora props in clinical `P20`/`P21`).
  3. **Ice — Black-Ice Rift (`ice_glacier` / `P22–P24`):** `is_icy_terrain = true` drops `player.floor_traction_scale` to `0.36`; `RimeSkater` executes low-friction glide charges and 3-shard diverging frost spits (`P24` silent).
  4. **Blood-Moon Sky (`blood_moon_sky` / `P25–P27`):** `P25`/`P26` use pitch-down drone (`0.78`) + distant `shoebill_bill_clack` echoes (`-18 dB`) and `EclipseWraith` parabolic swoops dropping 2 crimson ash cinders; `P27` enforces Playdead Silence-as-Floor before dropping back underground.
- **Return Underground (`R12`, `P13`, `R17`):** Strictly underground bunker (`oxblood_lab` / `oxblood_prison`, ZERO `blood_moon_sky`), clinical purity (0 wild flora in `R12`/`R17`). Original Chapter 1 underground enemies remain intact in `P2, P6, P9, P10, P11, P14, R15` (see `docs/PARTNER_ENEMY_SWAP_GUIDE.md`).

---

## Locked Revision Pillars (Chapter 01)

1. **Spatial Gaslighting on Mandatory Backtracks:** `P5`, `P6`, `P11`, and `R_SCI` silently mutate on `has_boss_key` / `r12_boss_dead` (creeping roots on the `P5` bench, Voss's vanished coat hem in `P6`, emptied vat in `R_SCI`, unblinking apertures in `P11`/`P13`).
2. **Perceived Suffocation:** Overhanging `z_index = 6` dark oxblood lintel/rebar framing (top `18%` / bottom `10%`, never blocking enemy sightlines), exponential camera zoom creep (`1.0 -> 1.12`) clamped inside `room_size`, and tightened darkness vignette in `P11`, `P9`, and `P14`.
3. **Peripheral Living Anomalies:** Rare, quiet `5–8 FPS` background loops (`shaft_arachnid_crawl`, `prison_gill_sac_boil`) animating in corners or retracting when watched, plus drifting `2x2` Bayer-dithered corpse-verdigris fog.
4. **100% Non-Human Roster + Souls-Like Final Boss (*The Hollow Shoebill*):** Replaces `GraftedChoir` in underground `R12` with a 2-phase prehistoric avian horror inspired by *Balaeniceps rex*:
   - **Phase 1 (Airborne, 220 HP):** Hover stalk, 4-quill bill-clack volley, expanding supersonic scream shockwave (`shoebill_sonic_scream.wav` + hyperglitch `0.55`), and crimson-shadow *eagle-for-a-rat* dive plunge with grounded punish window.
   - **Wing-Sever Finisher Transition (`WING_SEVER_FINISHER` -> `CRASH_LAND`):** At `0` Phase 1 HP, a `#A63434` slash arc severs the left wing (`shoebill_wing_sever.wav`, hyperglitch `1.0`, trauma `1.0`), spinning off permanent **`SeveredWingDebris`** (`shoebill_severed_wing.png`) onto the bunker floor before crash-landing into Phase 2 with full `240 HP`.
   - **Phase 2 (Broken-Wing Grounded Melee + Demolisher Rubble Throw, 240 HP):** Delayed clog-beak guillotine slams, 2–3 hit snap lunge combos, low broken-wing drag sweeps (jump/pogo punish), and *Dying Light* Demolisher-style **`RUBBLE_RIP` -> `RUBBLE_THROW`** concrete boulder arcs ripped straight out of the underground bunker floor (`shoebill_rubble_rip.wav`; 2-slab barrage below `35%` HP).
   - **Defeat & Persistence:** Sets `r12_boss_dead` + `unlocked_poison_shard`, refills sanity, unseals `ToP27`/`ToP13`, and persists `SeveredWingDebris` across reloads.
5. **Movement & `earshot` Audio Upgrades:** Fix `W+A` wall-jump drop bug (wall-stick grace `0.10s`, wall-coyote `0.12s`, jump buffer `0.10s`, kick lock `0.09s`), add *Silksong*-style `run_start`, `run_stop`, `turn`, and `land` strips (`80x80` `NEAREST`), damped lantern swing, and `earshot` cloaked-air jump/wall-kick whooshes + 5-surface x 4-take quiet footsteps (`-21` to `-24 dB`) + 5 Phase 4 Shoebill/ice WAVs (`62` total `AudioDirector` streams).
