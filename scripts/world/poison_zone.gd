class_name PoisonZone
extends Area2D
## Sculpted pixel-art bubbling toxic coolant rift draining sanity at 5.0/s.

@export var poison_drain_per_second: float = 5.0
@export var linger_poison_duration: float = 1.5

var _player_inside: PlayerFSM = null
var _shimmer_phase: float = 0.0
var _sprite: Sprite2D = null
var _glow: PointLight2D = null


func _ready() -> void:
	monitoring = true
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_build_rift_visual()


func _physics_process(delta: float) -> void:
	_shimmer_phase += delta * 4.5
	if _glow != null:
		_glow.energy = 0.55 + 0.14 * sin(_shimmer_phase)

	if _player_inside != null and _player_inside.current_state != PlayerFSM.State.DEATH:
		_player_inside.set_sanity(_player_inside.sanity - poison_drain_per_second * delta)


func _build_rift_visual() -> void:
	# Procedurally sculpt an organic bubbling pixel-art toxic fissure (zero flat box)
	var iw: int = 88
	var ih: int = 16
	var img: Image = Image.create(iw, ih, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	for px in range(iw):
		var edge: float = minf(float(px), float(iw - 1 - px)) / 10.0
		var taper: float = clampf(edge, 0.0, 1.0)
		var wave: int = int(roundf(sin(float(px) * 0.35) * 1.5 + cos(float(px) * 0.9) * 1.0))
		var top_y: int = clampi(4 + wave + int((1.0 - taper) * 4.0), 1, ih - 3)
		var bot_y: int = clampi(ih - 1 - int((1.0 - taper) * 3.0), top_y + 1, ih - 1)
		for py in range(top_y, bot_y + 1):
			var col: Color
			if py == top_y:
				col = Color(0.227, 1.0, 0.612, 0.85)
			elif py <= top_y + 2:
				col = Color(0.106, 0.478, 0.294, 0.92)
			elif py == bot_y:
				col = Color(0.025, 0.095, 0.065, 0.95)
			else:
				col = Color(0.065, 0.285, 0.180, 0.90)
			img.set_pixel(px, py, col)
		if (px % 11) == 3 and taper > 0.6:
			img.set_pixel(px, maxi(0, top_y - 2), Color(0.227, 1.0, 0.612, 0.78))

	_sprite = Sprite2D.new()
	_sprite.name = &"RiftSprite"
	_sprite.texture = ImageTexture.create_from_image(img)
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.scale = Vector2(3.0, 2.2)
	add_child(_sprite)

	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1.0, 1.0, 1.0, 0.72), Color(1.0, 1.0, 1.0, 0.0)])
	var ltex := GradientTexture2D.new()
	ltex.gradient = grad
	ltex.width = 96
	ltex.height = 96
	ltex.fill = GradientTexture2D.FILL_RADIAL
	ltex.fill_from = Vector2(0.5, 0.5)
	ltex.fill_to = Vector2(0.5, 0.0)

	_glow = PointLight2D.new()
	_glow.name = &"ToxicGlow"
	_glow.color = Color(0.106, 0.478, 0.294, 1.0)
	_glow.energy = 0.78
	_glow.texture = ltex
	_glow.texture_scale = 2.6
	add_child(_glow)

	var vapor := CPUParticles2D.new()
	vapor.name = &"ToxicVapor"
	vapor.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	vapor.emission_rect_extents = Vector2(120.0, 5.0)
	vapor.amount = 22
	vapor.lifetime = 2.0
	vapor.gravity = Vector2(0.0, -22.0)
	vapor.scale_amount_min = 2.5
	vapor.scale_amount_max = 5.0
	vapor.color = Color(0.106, 0.478, 0.294, 0.52)
	add_child(vapor)


func _on_body_entered(body: Node2D) -> void:
	if body is PlayerFSM:
		_player_inside = body as PlayerFSM


func _on_body_exited(body: Node2D) -> void:
	if body == _player_inside:
		_player_inside.apply_poison(linger_poison_duration)
		_player_inside = null
