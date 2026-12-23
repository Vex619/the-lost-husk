# Partner Enemy Swap Guide — Chapter 01 Underground

One-page reference for replacing or reskinning the original Chapter 01 underground encounters while keeping gameplay, combat hitboxes, room progression, and headless QA green.

## 1. Original Underground Rooms & Mounted Nodes

| Room | Scene File | Mounted Enemy Nodes | PackedScene Path | Notes |
| --- | --- | --- | --- | --- |
| `P2` | `scenes/rooms/ch01/P2.tscn` | `WeepingWatcher`, `Crawler0`, `Crawler1` | `weeping_watcher.tscn`, `husk_crawler.tscn` | Standard patrol + peripheral dread prop |
| `P6` | `scenes/rooms/ch01/P6.tscn` | `WeepingWatcher` | `weeping_watcher.tscn` | Non-damaging peripheral dread entity |
| `P9` | `scenes/rooms/ch01/P9.tscn` | `Crawler0` | `husk_crawler.tscn` | Single corridor patrol |
| `P10` | `scenes/rooms/ch01/P10.tscn` | `FlayedArchivist` | `flayed_archivist.tscn` | Mini-boss (`exit_door`, `secondary_exit_door` wired in scene) |
| `P11` | `scenes/rooms/ch01/P11.tscn` | `WeepingWatcher`, `Crawler0`, `Crawler1`, `Crawler2` | `weeping_watcher.tscn`, `husk_crawler.tscn` | Vertical slice prison corridor |
| `P14` | `scenes/rooms/ch01/P14.tscn` | `SporeTick0`, `SporeTick1` | `spore_tick.tscn` | Fast drainage-throat swarmers |
| `R15` | `scenes/rooms/ch01/R15.tscn` | `RatKingBoss` | `rat_king_boss.tscn` | Optional boss (`exit_door`, `secondary_exit_door` wired in scene) |

## 2. Swappable Enemy Scenes & Sprite Sheet Specs

All scenes live under `scenes/enemies/`. Sprite sheets live under `assets/art/ch01/enemies/`.

| Scene | Root Type | Sheet (`hframes`, total px, cell px) | Default HP / Reward | Frame Layout |
| --- | --- | --- | --- | --- |
| `husk_crawler.tscn` | `CharacterBody2D` | `husk_crawler_sheet.png` (`5`, `640x96`, `128x96`) | `20` HP / `+20` sanity | `0-3` crawl cycle, `4` hurt/death |
| `spore_tick.tscn` | `CharacterBody2D` | `spore_tick_sheet.png` (`4`, `320x64`, `80x64`) | `20` HP / `+20` sanity | `0-1` skitter, `2` lunge, `3` hurt/death |
| `weeping_watcher.tscn` | `Node2D` (`z_index = -1`) | `weeping_watcher_sheet.png` (`4`, `448x240`, `112x240`) | `0` dmg / `0` sanity | `0-2` idle watch, `3` jaw snap |
| `flayed_archivist.tscn` | `CharacterBody2D` | `flayed_archivist_sheet.png` (`6`, `1440x240`, `240x240`) | `140` HP / refill | `0-1` stalk, `2` telegraph, `3` lunge, `4` slam, `5` recover/dead |
| `rat_king_boss.tscn` | `CharacterBody2D` | `rat_king_sheet.png` (`6`, `1440x192`, `240x192`) | `180` HP / refill | `0-1` stalk, `2` telegraph, `3` roll, `4` whip, `5` eruption |

**Sprite Sheet Contract:**
- Horizontal strip PNG, **RGBA with strict binary alpha (`0` or `255` only)**.
- `<= 16` palette colors (Visual Bible 02 palette, zero anti-aliasing, zero blur).
- Bottom-centered silhouette in each cell so `Sprite2D.position = Vector2(0, -cell_h / 2)` keeps feet grounded at `y = 0`.
- `texture_filter = 1` (`CanvasItem.TEXTURE_FILTER_NEAREST`) on `Sprite2D`.

## 3. Required Script & Node Contract

Every drop-in replacement script must use **strict GDScript 2.0 static typing** and **zero `await` / coroutines**:

1. **Damage & Dissolution Hooks:**
   - `func take_damage(amount: float) -> void` (invoked by `MeleeSlash` and `ShardProjectile`).
   - `func is_dissolving() -> bool` (returns `_stepper != null and _stepper.is_dissolving()`).
2. **Configuration & Stepping:**
   - `@export var stats: EnemyStats = null` (`max_hp`, `move_speed`, `sanity_reward`, `telegraph_time`, `recover_time`, `step_fps`).
   - Child node `UncannyStepper` (`scripts/components/uncanny_stepper.gd`) with `target_sprite = NodePath("../Sprite2D")`. Use `set_cycle()`, `set_locked_frame()`, `trigger_hit_feedback()`, and `start_dissolve(true)`.
3. **Player Damage & Kill Rewards:**
   - Check both `get_slide_collision_count()` and symmetric proximity bounds against `PlayerFSM`.
   - Call `player.take_heavy_hit(sanity_damage, poison_duration, global_position)` only when `not player.is_hurt_invulnerable()`.
   - On lethal non-boss hit: disable `CollisionShape2D` with `set_deferred(&"disabled", true)`, call `GameState.notify_enemy_killed(sanity_reward)` and `GameState.emit_combat_impact(...)`, play `AudioController.play_kill_chime()` and `bayer_dissolve` via `AudioDirector`.
4. **Boss Preservation Rules (`P10`, `R15`):**
   - Keep `@export var exit_door: DoorTrigger` and `secondary_exit_door: DoorTrigger`, plus `state_changed` / `defeated` signals.
   - Preserve room callbacks (`show_boss_title`, `show_boss_health`, `hide_boss_health`, `show_toast`) and `GameState` flags (`p10_miniboss_dead`, `has_boss_key`, `seal_prison`; `rat_king_dead`, `unlocked_greed_siphon`, `seal_burrow`).
   - Keep `R15` `SporeTick` add cap `<= 2`.

## 4. Verification Before Handoff

```bash
/usr/bin/godot --headless --path . --check-only --quit
! grep -rnE '\bawait\b' scripts/
```

Then run `verify_ch01_entities.gd`, `verify_ch01_endgame.gd`, `verify_ch01_artpass.gd`, and `verify_phase3_world.gd` headless.
