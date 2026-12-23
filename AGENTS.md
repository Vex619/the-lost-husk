# Project Rules: The Lost Husk (Godot 4.7.1 + Blender 5.3.0)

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
4. **Forward+ Optimization:** Leverage Forward+ features appropriately (SDFGI, volumetric fog, decal/reflection probes), but enforce LODs, `VisibilityNotifier3D` / occlusion culling, and compressed textures for open-world performance.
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
