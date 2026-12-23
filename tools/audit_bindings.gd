extends SceneTree
## Headless InputMap audit per input-systems Pattern 5.
## Exits 0 when every non-ui_ action has both KBM and gamepad bindings with zero illegal conflicts.

const ALLOWED_SHARED_PAIRS: Array[Array] = [
	[&"jump", &"move_up"],
]
const KEYBOARD_ONLY: Array[StringName] = []


func _init() -> void:
	call_deferred(&"_run")


func _is_allowed_pair(a: StringName, b: StringName) -> bool:
	for pair: Array in ALLOWED_SHARED_PAIRS:
		if (pair[0] == a and pair[1] == b) or (pair[0] == b and pair[1] == a):
			return true
	return false


func _run() -> void:
	var problems: PackedStringArray = PackedStringArray()
	var actions: Array[StringName] = []
	for act: StringName in InputMap.get_actions():
		if not String(act).begins_with("ui_"):
			actions.append(act)

	for i: int in range(actions.size()):
		var action: StringName = actions[i]
		var events: Array[InputEvent] = InputMap.action_get_events(action)
		var has_kbm: bool = false
		var has_pad: bool = false
		for ev: InputEvent in events:
			if ev is InputEventKey or ev is InputEventMouseButton:
				has_kbm = true
			elif ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
				has_pad = true
		if not has_kbm:
			problems.append("%s: missing keyboard/mouse binding" % String(action))
		if not KEYBOARD_ONLY.has(action) and not has_pad:
			problems.append("%s: missing gamepad binding" % String(action))

		for j: int in range(i + 1, actions.size()):
			var other: StringName = actions[j]
			if _is_allowed_pair(action, other):
				continue
			for ev_a: InputEvent in events:
				for ev_b: InputEvent in InputMap.action_get_events(other):
					if ev_a.is_match(ev_b, true):
						problems.append("%s and %s share %s" % [String(action), String(other), ev_a.as_text()])

	for p: String in problems:
		printerr("BINDING: ", p)
	print("AUDIT_BINDINGS: checked=%d problems=%d" % [actions.size(), problems.size()])
	quit(0 if problems.is_empty() else 1)
