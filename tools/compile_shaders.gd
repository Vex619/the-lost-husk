extends SceneTree
## Headless shader compilation check for every .gdshader under res://.

func _initialize() -> void:
	var paths: PackedStringArray = _find("res://", "gdshader")
	for path in paths:
		print("compiling ", path)
		var shader: Shader = load(path) as Shader
		if shader == null:
			printerr("SHADER ERROR: failed to load ", path)
			quit(1)
			return
		shader.get_shader_uniform_list()
	print("Compiled %d shaders" % paths.size())
	quit(0)


func _find(dir: String, ext: String) -> PackedStringArray:
	var found: PackedStringArray = PackedStringArray()
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() == ext:
			found.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with("."):
			found.append_array(_find(dir.path_join(sub), ext))
	return found
