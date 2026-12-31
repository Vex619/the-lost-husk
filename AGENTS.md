# Project Rules: The Lost Husk (Godot 4.7.1 + Blender 5.3.0)

## Primary Design Authority (Supersedes Earlier Docs)
- **`docs/PRIMARY_DESIGN_COMPENDIUM.md`** is the **primary design instruction set** for all gameplay, X-Dimension, enemy, ecology, and puzzle decisions, **superseding all earlier design, narrative, and mechanic docs wherever they conflict**.
- **`docs/COMPENDIUM_PHASE_ROADMAP.md`** tracks the 7-phase implementation plan, model settings, handpicked skills, and per-phase verification gates.
- Binding superseding rules (never revert to legacy behavior):
  1. `Light == 0` enters the hostile **X-Dimension** (no 5-second grace instant-death). Temporary melee, shard, and pebble light trails reveal local geometry only and never restore protection. While at zero Light, ordinary Light pickups, normal kills, and corpse consumption do NOT restore Light; recovery requires reaching a designated Light Checkpoint or defeating the X-Dimension Portal Boss and entering its recovery portal (`100%` Light).
  2. `Light > 0` renders the X-Dimension in monochrome outside the safe Light radius; X-Dimension creatures stay passive and cannot cross into the illuminated safe area, though the player can attack them from inside the Light.
  3. Single unified Guard (`110 HP`, `1 Heart`, `1.2s` stun, `20 Light`) and Scientist (`100 HP`, `3s` poison at `5 Light/s`, sole zero-knockback exception) are canon. Do NOT revive older Guard splits.
  4. Never turn every room into a formal puzzle, never rely on color alone for monochrome/X-Dimension tells, and never violate the Intel UHD 60 FPS Forward+ budget or zero-`await` shipped-script rule.

## Environment & Tooling
- **OS:** Fedora Linux
- **Engine:** Godot `4.7.1.stable` (`/usr/bin/godot`) — Renderer: **Forward+**
- **3D DCC:** Blender `5.3.0` (`/usr/bin/blender`)
- **Project Structure:** Keep `.glb` exports in `assets/`, `.tscn` files in `scenes/`, `.gd` files in `scripts/`, `.gdshader` files in `shaders/`, and Blender `bpy` scripts in `tools/`.
- **Orchestration Protocol:** When running in Orchestrator mode, Neon must define exact node hierarchies, exported `.glb` paths, and input actions before Hydrogen writes code.

## Godot 4.7.1 Rules (GDScript & Scenes)
1. **Strict Static Typing:** Always use explicit static types for variables, parameters, and return types (e.g., `var velocity: Vector3 = Vector3.ZERO`, `func get_health() -> float:`).
2. **Modern Godot 4.7 APIs Only:** Never use Godot 3.x classes (`KinematicBody`, `Spatial`, `yield`) or deprecated Godot 4.0–4.2 methods. Use `await`, typed `Array[Type]`, and modern `Callable` signal connections (`signal_name.connect(_on_signal)`).
3. **Scene & Node Safety:** Never guess `@onready` node paths. Always inspect the target `.tscn` file before referencing child nodes, or expose `@export` node references.
4. **Intel UHD Gen12 60 FPS Optimization (Forward+ — follow `igpu-60fps-godot-architect`):**
   - **Hard OFF (Never Enable on Intel UHD):** `SDFGI`, `VoxelGI`, `SSIL`, built-in `VolumetricFog`, `MSAA`, `ReflectionProbe` with `UPDATE_ALWAYS`, and large `ALPHA_SCISSOR` foliage quads.
   - **Fog, Atmosphere & Foliage (Pure Math First):** Always use closed-form analytical shaders — in 2D scenes use lightweight `canvas_item` math/dither shaders (e.g., `shaders/dither_fog.gdshader` with Bayer/IGN dithering, zero multi-pass screen blurs); in 3D scenes use the closed-form `CompositorEffect` fog (`analytical_rdr2_fog.glsl`) and opaque `MultiMeshInstance3D` foliage (`tsushima_foliage.gdshader`), with 720p internal resolution (`FSR` / `FSR2` at `0.67` for 1080p 3D), LODs, and `VisibilityNotifier3D` / occlusion culling.
   - **Frame Budget:** Target ≤ 16.67 ms (GPU critical path ≤ 13.8 ms, draw calls ≤ 250, CPU package ≤ 55–65% so shared 35–45W TDP never throttles Intel UHD). Verify live with `MANGOHUD=1` via `igpu-60fps-godot-architect/scripts/check_fedora_budget.sh`.
5. **Mandatory CLI Verification:** After creating or modifying any `.gd` or `.tscn` file, you MUST run:
   ```bash
   /usr/bin/godot --headless --path . --check-only --quit
   ```
   Do not report a task complete until this check passes with zero script or parse errors.

## Blender 5.3.0 Rules (`bpy` & Asset Pipeline)
1. **Blender 5.x API Strictness:** Target Blender 5.3.0 Python API exclusively. Do not use legacy Blender 3.x/4.x `Principled BSDF` socket names or removed `bmesh`/modifier properties.
2. **Godot Export Standards:**
   - Apply scale and rotation (`bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)`) before export.
   - Use **+Y Forward / +Z Up** standard glTF 2.0 conventions so meshes orient cleanly in Godot (`-Z` forward).
   - Export as binary `.glb` (`export_format='GLB'`) directly into `assets/` with tangents enabled for normal maps.
3. **Mandatory Headless & Visual Gate:** Every `bpy` script saved in `tools/` MUST be tested headless before finishing:
   ```bash
   /usr/bin/blender --background --python tools/<script_name.py>
   ```
   Include an assertion block verifying `len(obj.data.polygons) > 0` and bounding-box dimensions (`obj.dimensions`), and render a quick low-sample check image (`/tmp/preview.png`) to inspect visually when creating new geometry or materials.
