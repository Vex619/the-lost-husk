extends Node
## Procedural synthesized bunker audio bus and sanity-reactive DSP controller.
##
## Strictly typed GDScript 2.0 with zero coroutines.

const BUS_NAME: StringName = &"World"
const SAMPLE_RATE: int = 22050
const SFX_POOL_SIZE: int = 6

var _bus_index: int = -1
var _lowpass: AudioEffectLowPassFilter = null
var _distortion: AudioEffectDistortion = null
var _distortion_active: bool = false
var _current_cutoff: float = 18000.0

var _drone_player: AudioStreamPlayer = null
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0

var _wav_drone: AudioStreamWAV = null
var _wav_shard_fire: AudioStreamWAV = null
var _wav_shard_hit: AudioStreamWAV = null
var _wav_kill_chime: AudioStreamWAV = null
var _wav_brute_telegraph: AudioStreamWAV = null
var _wav_brute_slam: AudioStreamWAV = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_audio_bus()
	_build_synthesized_clips()
	_setup_players()
	if _drone_player != null and _wav_drone != null and not ProjectSettings.has_setting("autoload/AudioDirector"):
		_drone_player.stream = _wav_drone
		_drone_player.play()


func _exit_tree() -> void:
	if _drone_player != null:
		if _drone_player.playing:
			_drone_player.stop()
		_drone_player.stream = null
		_drone_player = null
	for p in _sfx_players:
		if p != null:
			if p.playing:
				p.stop()
			p.stream = null
	_sfx_players.clear()
	_wav_drone = null
	_wav_shard_fire = null
	_wav_shard_hit = null
	_wav_kill_chime = null
	_wav_brute_telegraph = null
	_wav_brute_slam = null
	_lowpass = null
	_distortion = null


func update_sanity_audio(current_sanity: float) -> void:
	if _bus_index < 0 or _lowpass == null or _distortion == null:
		return

	if current_sanity < 40.0:
		var t: float = clampf((40.0 - current_sanity) / 40.0, 0.0, 1.0)
		_current_cutoff = lerpf(18000.0, 950.0, t)
		_lowpass.cutoff_hz = _current_cutoff
		_distortion.drive = lerpf(0.05, 0.58, t)
		_distortion_active = true
		AudioServer.set_bus_effect_enabled(_bus_index, 1, true)
	else:
		_current_cutoff = 18000.0
		_lowpass.cutoff_hz = _current_cutoff
		_distortion.drive = 0.0
		_distortion_active = false
		AudioServer.set_bus_effect_enabled(_bus_index, 1, false)


func play_shard_fire() -> void:
	_play_clip(_wav_shard_fire, -7.0, randf_range(0.96, 1.06))


func play_shard_hit() -> void:
	_play_clip(_wav_shard_hit, -5.0, randf_range(0.95, 1.08))


func play_melee_swing() -> void:
	_play_clip(_wav_shard_fire, -5.5, randf_range(0.72, 0.84))


func play_melee_hit() -> void:
	_play_clip(_wav_shard_hit, -3.5, randf_range(0.86, 1.04))


func play_kill_chime() -> void:
	_play_clip(_wav_kill_chime, -4.5, 1.0)


func play_brute_telegraph() -> void:
	_play_clip(_wav_brute_telegraph, -4.0, randf_range(0.94, 1.02))


func play_brute_slam() -> void:
	_play_clip(_wav_brute_slam, -2.5, randf_range(0.95, 1.04))


func get_sanity_distortion_active() -> bool:
	return _distortion_active


func get_lowpass_cutoff() -> float:
	return _current_cutoff


func get_loaded_clip_count() -> int:
	var count: int = 0
	for clip in [_wav_drone, _wav_shard_fire, _wav_shard_hit, _wav_kill_chime, _wav_brute_telegraph, _wav_brute_slam]:
		if clip != null and clip.data.size() > 0:
			count += 1
	return count


func _setup_audio_bus() -> void:
	_bus_index = AudioServer.get_bus_index(BUS_NAME)
	if _bus_index < 0:
		AudioServer.add_bus()
		_bus_index = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(_bus_index, BUS_NAME)
		AudioServer.set_bus_send(_bus_index, &"Master")

	while AudioServer.get_bus_effect_count(_bus_index) > 0:
		AudioServer.remove_bus_effect(_bus_index, 0)

	_lowpass = AudioEffectLowPassFilter.new()
	_lowpass.cutoff_hz = _current_cutoff
	_lowpass.resonance = 0.45
	AudioServer.add_bus_effect(_bus_index, _lowpass, 0)

	_distortion = AudioEffectDistortion.new()
	_distortion.mode = AudioEffectDistortion.MODE_OVERDRIVE
	_distortion.drive = 0.0
	AudioServer.add_bus_effect(_bus_index, _distortion, 1)
	AudioServer.set_bus_effect_enabled(_bus_index, 1, false)


func _setup_players() -> void:
	_drone_player = AudioStreamPlayer.new()
	_drone_player.name = &"DronePlayer"
	_drone_player.bus = BUS_NAME
	_drone_player.volume_db = -14.0
	add_child(_drone_player)

	for i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = StringName("SfxPlayer_%d" % i)
		p.bus = BUS_NAME
		add_child(p)
		_sfx_players.append(p)


func _play_clip(clip: AudioStreamWAV, volume_db: float, pitch_scale: float) -> void:
	if _bus_index >= 0 and AudioServer.is_bus_mute(_bus_index):
		return
	if clip == null or _sfx_players.is_empty():
		return
	var player: AudioStreamPlayer = _sfx_players[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_players.size()
	player.stream = clip
	player.volume_db = volume_db
	player.pitch_scale = pitch_scale
	player.play()


func _build_synthesized_clips() -> void:
	_wav_drone = _gen_drone(4.0)
	_wav_shard_fire = _gen_shard_fire(0.11)
	_wav_shard_hit = _gen_shard_hit(0.10)
	_wav_kill_chime = _gen_kill_chime(0.38)
	_wav_brute_telegraph = _gen_brute_telegraph(0.42)
	_wav_brute_slam = _gen_brute_slam(0.35)


func _make_wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 2)
	for i in range(samples.size()):
		var clamped: float = clampf(samples[i], -1.0, 1.0)
		pcm.encode_s16(i * 2, int(clamped * 32767.0))
	wav.data = pcm
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	return wav


func _gen_drone(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * float(SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var lfo: float = 0.72 + 0.28 * sin(TAU * 0.25 * t)
		var s: float = 0.45 * sin(TAU * 65.0 * t)
		s += 0.28 * sin(TAU * 130.0 * t)
		s += 0.14 * sin(TAU * 195.0 * t) * lfo
		s += 0.08 * sin(TAU * 310.0 * t) * lfo
		out[i] = s * 0.48
	return _make_wav(out, true)


func _gen_shard_fire(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * float(SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / duration
		var freq: float = lerpf(1800.0, 3400.0, u)
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = exp(-18.0 * u)
		var noise: float = (sin(float(i) * 12.9898) * 43758.5453)
		noise = (noise - floorf(noise)) * 2.0 - 1.0
		out[i] = (0.65 * sin(phase) + 0.35 * noise) * env * 0.75
	return _make_wav(out, false)


func _gen_shard_hit(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * float(SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / duration
		var env: float = exp(-22.0 * u)
		var s: float = 0.6 * sin(TAU * 2200.0 * t) + 0.4 * sin(TAU * 580.0 * t)
		out[i] = s * env * 0.85
	return _make_wav(out, false)


func _gen_kill_chime(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * float(SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / duration
		var freq: float = 880.0
		if u > 0.30:
			freq = 1320.0
		if u > 0.62:
			freq = 1760.0
		var env: float = sin(PI * minf(u * 4.0, 1.0)) * exp(-4.5 * u)
		out[i] = (0.7 * sin(TAU * freq * t) + 0.3 * sin(TAU * freq * 1.5 * t)) * env * 0.75
	return _make_wav(out, false)


func _gen_brute_telegraph(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * float(SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / duration
		var env: float = sin(PI * u)
		var growl: float = sin(TAU * 140.0 * t + 1.5 * sin(TAU * 42.0 * t))
		var scrape: float = 0.35 * sin(TAU * 1420.0 * t)
		out[i] = (0.7 * growl + scrape) * env * 0.70
	return _make_wav(out, false)


func _gen_brute_slam(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * float(SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / duration
		var freq: float = lerpf(115.0, 38.0, minf(u * 1.8, 1.0))
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = exp(-7.5 * u)
		var noise: float = sin(float(i) * 78.233) * 43758.5453
		noise = (noise - floorf(noise)) * 2.0 - 1.0
		out[i] = (0.75 * sin(phase) + 0.25 * noise * exp(-14.0 * u)) * env * 0.90
	return _make_wav(out, false)
