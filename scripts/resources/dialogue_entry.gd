class_name DialogueEntry
extends Resource
## Single NPC dialogue line with optional low-sanity (< 40.0) perception warp.

@export_multiline var normal_text: String = ""
@export_multiline var low_sanity_text: String = ""


func resolve_text(current_sanity: float, threshold: float = 40.0) -> String:
	if current_sanity < threshold and not low_sanity_text.is_empty():
		return low_sanity_text
	return normal_text
