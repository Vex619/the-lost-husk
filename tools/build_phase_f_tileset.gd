extends SceneTree

const ATLAS_PATH: String = "res://assets/art/ch01/metroidvania/mv_trim_tiles_atlas.png"
const OUTPUT_DIR_RES: String = "res://assets/tiles"
const OUTPUT_PATH: String = "res://assets/tiles/bunker_mv_tileset.tres"
const TILE_SIZE_PX: int = 32
const ATLAS_COLS: int = 8
const ATLAS_ROWS: int = 4


func _init() -> void:
	var tex: Texture2D = load(ATLAS_PATH) as Texture2D
	if tex == null:
		push_error("Failed to load tileset atlas texture: %s" % ATLAS_PATH)
		quit(1)
		return

	var ts: TileSet = TileSet.new()
	ts.tile_size = Vector2i(TILE_SIZE_PX, TILE_SIZE_PX)
	ts.add_custom_data_layer(0)
	ts.set_custom_data_layer_name(0, "surface_type")
	ts.set_custom_data_layer_type(0, TYPE_STRING)

	var src: TileSetAtlasSource = TileSetAtlasSource.new()
	src.texture = tex
	src.texture_region_size = Vector2i(TILE_SIZE_PX, TILE_SIZE_PX)
	var source_id: int = ts.add_source(src)
	if source_id < 0:
		push_error("Failed to add TileSetAtlasSource to TileSet.")
		quit(1)
		return

	for y: int in range(ATLAS_ROWS):
		for x: int in range(ATLAS_COLS):
			var coords: Vector2i = Vector2i(x, y)
			src.create_tile(coords)
			var td: TileData = src.get_tile_data(coords, 0)
			if td != null:
				td.set_custom_data("surface_type", _surface_for_tile(x, y))

	var abs_dir: String = ProjectSettings.globalize_path(OUTPUT_DIR_RES)
	var mk_err: Error = DirAccess.make_dir_recursive_absolute(abs_dir)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		push_error("Failed to create tileset directory '%s' (err=%d)" % [abs_dir, mk_err])
		quit(1)
		return

	var save_err: Error = ResourceSaver.save(ts, OUTPUT_PATH)
	if save_err != OK:
		push_error("Failed to save TileSet '%s' (err=%d)" % [OUTPUT_PATH, save_err])
		quit(1)
		return

	print("BUILD_TILESET_OK")
	quit(0)


func _surface_for_tile(x: int, y: int) -> String:
	match y:
		0:
			return "metal_grate"
		1:
			return "tile"
		2:
			return "wet_sludge" if x <= 3 else "organic_rot"
		3:
			return "stone"
		_:
			return "stone"
