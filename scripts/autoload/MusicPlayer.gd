extends Node
## Музыка на всю игру (автозагрузка Music_): не обрывается при смене сцен, треки плавно сменяют друг друга.
## Что где играет — data/audio/music.json. Громкость (общая и музыки) — в настройках, хранится в
## user://settings.cfg; при первом запуске — default_volume из json (негромко).

const FILE := "res://data/audio/music.json"
const MUSIC_BUS := "Music"
const MASTER_KEY := "volume_master"
const MUSIC_KEY := "volume_music"
## Галочки «звук есть» в настройках (и кнопка музыки в главном меню): выключено — тишина,
## а громкость ползунка запоминается.
const MASTER_ON_KEY := "sound_on"
const MUSIC_ON_KEY := "music_on"

## Громкость или галочки поменялись (настройки, кнопка в меню) — чтобы все кнопки показывали одно и то же.
signal volume_changed
## Тише этого (дБ) — считаем, что трек выключен.
const SILENT_DB := -60.0

var _tracks: Dictionary = {}
var _scenes: Dictionary = {}
var _moments: Dictionary = {}
var _default := ""
var _fade := 1.5
var _default_volume: Dictionary = {"master": 100, "music": 40}

var _players: Array[AudioStreamPlayer] = []
var _active := 0
var _current := ""
var _last_scene: Node
var _fade_tween: Tween

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   ## и в паузе играет
	_load()
	_ensure_bus()
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = MUSIC_BUS
		p.volume_db = SILENT_DB
		add_child(p)
		_players.append(p)
	apply_volume()

func _load() -> void:
	var data = JSON.parse_string(FileAccess.get_file_as_string(FILE)) if FileAccess.file_exists(FILE) else null
	if not (data is Dictionary):
		return
	_tracks = data.get("tracks", {})
	_scenes = data.get("scenes", {})
	_moments = data.get("moments", {})
	_default = String(data.get("default", ""))
	_fade = float(data.get("fade_sec", _fade))
	_default_volume = data.get("default_volume", _default_volume)

func _ensure_bus() -> void:
	if AudioServer.get_bus_index(MUSIC_BUS) >= 0:
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, MUSIC_BUS)
	AudioServer.set_bus_send(idx, "Master")

## Сменилась сцена — включить её трек (тот же трек не перезапускается).
func _process(_delta: float) -> void:
	var cs := get_tree().current_scene
	if cs == _last_scene:
		return
	_last_scene = cs
	if cs == null:
		return
	play_track(String(_scenes.get(cs.scene_file_path, _default)))

## Музыка на момент внутри сцены (moments в json), например "run_end". До следующей смены сцены.
func play_moment(moment: String) -> void:
	if _moments.has(moment):
		play_track(String(_moments[moment]))

## Включить трек по имени из tracks; "" — тишина.
func play_track(track: String) -> void:
	if track == _current:
		return
	_current = track
	var stream := _load_stream(track)
	var old := _players[_active]
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween().set_parallel(true)
	if old.playing:
		_fade_tween.tween_property(old, "volume_db", SILENT_DB, _fade)
	if stream != null:
		_active = 1 - _active
		var p := _players[_active]
		p.stop()
		p.stream = stream
		p.volume_db = SILENT_DB
		p.play()
		var target := float((_tracks.get(track, {}) as Dictionary).get("volume_db", 0.0))
		_fade_tween.tween_property(p, "volume_db", target, _fade).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_fade_tween.chain().tween_callback(func() -> void:
		if old != _players[_active] or stream == null:
			old.stop()
	)

func current_track() -> String:
	return _current

func _load_stream(track: String) -> AudioStream:
	if track == "" or not _tracks.has(track):
		return null
	var path := String((_tracks[track] as Dictionary).get("file", ""))
	if path == "" or not ResourceLoader.exists(path):
		return null
	var stream := load(path) as AudioStream
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		(stream as AudioStreamWAV).loop_end = int((stream as AudioStreamWAV).get_length() * (stream as AudioStreamWAV).mix_rate)
	return stream

# --- Громкость, % (0..100) ------------------------------------------------------

func master_volume() -> int:
	return clampi(int(GameSettings.get_value(MASTER_KEY, int(_default_volume.get("master", 100)))), 0, 100)

func music_volume() -> int:
	return clampi(int(GameSettings.get_value(MUSIC_KEY, int(_default_volume.get("music", 40)))), 0, 100)

func set_master_volume(pct: int) -> void:
	GameSettings.set_value(MASTER_KEY, clampi(pct, 0, 100))
	apply_volume()

func set_music_volume(pct: int) -> void:
	GameSettings.set_value(MUSIC_KEY, clampi(pct, 0, 100))
	apply_volume()

func master_on() -> bool:
	return bool(GameSettings.get_value(MASTER_ON_KEY, true))

func music_on() -> bool:
	return bool(GameSettings.get_value(MUSIC_ON_KEY, true))

func set_master_on(on: bool) -> void:
	GameSettings.set_value(MASTER_ON_KEY, on)
	apply_volume()

func set_music_on(on: bool) -> void:
	GameSettings.set_value(MUSIC_ON_KEY, on)
	apply_volume()

func apply_volume() -> void:
	_set_bus_pct(0, master_volume() if master_on() else 0)
	_set_bus_pct(AudioServer.get_bus_index(MUSIC_BUS), music_volume() if music_on() else 0)
	volume_changed.emit()

## Проценты на слух: громкость растёт плавно, 0 — полная тишина.
func _set_bus_pct(idx: int, pct: int) -> void:
	if idx < 0:
		return
	AudioServer.set_bus_mute(idx, pct <= 0)
	var lin := pow(float(pct) / 100.0, 2.0)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(lin, 0.0001)))
