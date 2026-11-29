extends Node
class_name WomenWarning
## «Режим для людей с боязнью женщин»: все картинки женщин (чибики, спрайты в бою, портреты VN,
## эмоции, сцены, арты карт…) заменяются на warning — картинку ТОГО ЖЕ размера, на которой
## надпись assets/ui/general/warning_woman.png вписана по высоте и стоит снизу по центру.
## Узлы остаются прежними, поэтому всё так же двигается, сжимается, переворачивается.
##
## Как устроено: свой загрузчик ресурсов (Loader) стоит первым и отдаёт подмену вместо картинок из
## списка data/settings/women_warning.json. Включили / выключили на ходу — уже загруженные картинки
## перезагружаются и подменяются в открытой сцене, у персонажей (CharDB) и в кэшах.
## Настройка — GameSettings "women_warning" (общая для всех сохранений). Автозагрузка стоит первой,
## чтобы подмена работала с самого запуска.

const FILE := "res://data/settings/women_warning.json"
const SETTING := "women_warning"
## Окно предупреждения (scenes/ui/AttentionScreen.tscn) уже показывали.
const ATTENTION_SEEN := "attention_seen"

signal changed(on: bool)

var _on := false
var _cfg: Dictionary = {}
var _loader: Loader
## Пути подменяемых картинок: путь .png -> путь .ctex (импорт) и обратно.
var _orig_to_ctex: Dictionary = {}
var _ctex_to_orig: Dictionary = {}
var _warning: Image
var _scaled: Dictionary = {}   ## "w x h" -> Image надписи нужного размера

func _init() -> void:
	_load_cfg()
	_on = bool(GameSettings.get_value(SETTING, false))
	_scan()
	_loader = Loader.new()
	_loader.owner_ref = weakref(self)
	ResourceLoader.add_resource_format_loader(_loader, true)

func _exit_tree() -> void:
	if _loader != null:
		ResourceLoader.remove_resource_format_loader(_loader)

func is_on() -> bool:
	return _on

static func attention_seen() -> bool:
	return bool(GameSettings.get_value(ATTENTION_SEEN, false))

static func mark_attention_seen() -> void:
	GameSettings.set_value(ATTENTION_SEEN, true)

## Включить / выключить: сохраняется и сразу применяется к уже загруженному.
func set_on(on: bool) -> void:
	if on == _on:
		return
	_on = on
	GameSettings.set_value(SETTING, on)
	_refresh_loaded()
	changed.emit(on)

func _load_cfg() -> void:
	var data = JSON.parse_string(FileAccess.get_file_as_string(FILE)) if FileAccess.file_exists(FILE) else null
	_cfg = data if data is Dictionary else {}

## Какие картинки подменять: все *.png из папок include (по файлам .import — они есть и в сборке).
func _scan() -> void:
	var include: Array = _cfg.get("include", [])
	var dirs: Dictionary = {}
	for p in include:
		var s := String(p)
		dirs[s if s.ends_with("/") else s.get_base_dir() + "/"] = true
	for d in dirs:
		_scan_dir(String(d))

func _scan_dir(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		var full := dir_path.path_join(name)
		if dir.current_is_dir():
			if not name.begins_with("."):
				_scan_dir(full)
		elif name.ends_with(".png.import"):
			var orig := full.trim_suffix(".import")
			if _matches(orig):
				var ctex := _ctex_of(full)
				if ctex != "":
					_orig_to_ctex[orig] = ctex
					_ctex_to_orig[ctex] = orig
		name = dir.get_next()
	dir.list_dir_end()

func _matches(path: String) -> bool:
	for ex in _cfg.get("exclude", []):
		if path.contains(String(ex)):
			return false
	for inc in _cfg.get("include", []):
		if path.begins_with(String(inc)):
			return true
	return false

## Путь импортированной картинки (.ctex) из файла .import.
static func _ctex_of(import_path: String) -> String:
	var f := FileAccess.open(import_path, FileAccess.READ)
	if f == null:
		return ""
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.begins_with("path") and line.contains("="):
			return line.get_slice("=", 1).strip_edges().trim_prefix("\"").trim_suffix("\"")
	return ""

## Размер картинки по заголовку .ctex (GST2, версия, ширина, высота) — без загрузки самой картинки.
static func _ctex_size(ctex: String) -> Vector2i:
	var f := FileAccess.open(ctex, FileAccess.READ)
	if f == null or f.get_length() < 16:
		return Vector2i.ZERO
	if f.get_buffer(4).get_string_from_ascii() != "GST2":
		return Vector2i.ZERO
	f.get_32()
	var w := f.get_32()
	var h := f.get_32()
	return Vector2i(w, h)

func handles(path: String) -> bool:
	return _on and (_orig_to_ctex.has(path) or _ctex_to_orig.has(path))

func is_woman_path(path: String) -> bool:
	return _orig_to_ctex.has(path)

## Подмена: прозрачная картинка размером с оригинал, надпись вписана по высоте, снизу по центру.
func make_texture(path: String) -> Texture2D:
	var orig := path if _orig_to_ctex.has(path) else String(_ctex_to_orig.get(path, ""))
	var size := _ctex_size(String(_orig_to_ctex.get(orig, "")))
	if size.x <= 0 or size.y <= 0:
		return null
	if _warning == null:
		var tex := load(String(_cfg.get("warning", "res://assets/ui/general/warning_woman.png"))) as Texture2D
		if tex == null:
			return null
		_warning = tex.get_image()
		if _warning.is_compressed():
			_warning.decompress()
		_warning.convert(Image.FORMAT_RGBA8)
	var k := minf(float(size.x) / _warning.get_width(), float(size.y) / _warning.get_height())
	var sw := maxi(1, roundi(_warning.get_width() * k))
	var sh := maxi(1, roundi(_warning.get_height() * k))
	var key := "%dx%d" % [sw, sh]
	var stripe: Image = _scaled.get(key, null)
	if stripe == null:
		stripe = _warning.duplicate() as Image
		stripe.resize(sw, sh, Image.INTERPOLATE_BILINEAR)
		_scaled[key] = stripe
	var canvas := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	canvas.blit_rect(stripe, Rect2i(0, 0, sw, sh), Vector2i(floori((size.x - sw) / 2.0), size.y - sh))
	return ImageTexture.create_from_image(canvas)

## Режим переключили на ходу: уже загруженные картинки — перезагрузить (подмена или оригинал)
## и поставить новые туда, где держатся старые: узлы открытой сцены, персонажи CharDB, карты, враги.
func _refresh_loaded() -> void:
	var swap: Dictionary = {}   ## id старой картинки -> новая
	for orig in _orig_to_ctex:
		if not ResourceLoader.has_cached(orig):
			continue
		var old := ResourceLoader.get_cached_ref(orig)
		# Новая картинка занимает путь в кэше (take_over_path): дальше load() отдаёт уже её.
		# (CACHE_MODE_REPLACE не годится — он копирует свойства в старый объект того же типа.)
		var fresh: Texture2D = make_texture(orig) if _on else \
			ResourceLoader.load(String(_orig_to_ctex[orig]), "", ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
		if old == null or fresh == null:
			continue
		fresh.take_over_path(orig)
		swap[old.get_instance_id()] = fresh
	_clear_caches()
	if swap.is_empty():
		return
	_swap_in_tree(get_tree().root, swap)
	if CharDB != null:
		for c in CharDB.characters:
			_swap_in_object(c, swap)
	for pair in [["res://scripts/card/CardLibrary.gd", "_index"], ["res://scripts/card/enemies/EnemyDefs.gd", "_all"]]:
		var dict = _static_dict(pair[0], pair[1])
		if dict is Dictionary:
			for d in (dict as Dictionary).values():
				if d is Object:
					_swap_in_object(d, swap)

func _swap_in_tree(node: Node, swap: Dictionary) -> void:
	_swap_in_object(node, swap)
	for c in node.get_children():
		_swap_in_tree(c, swap)

## Свойства-картинки у узлов (Sprite2D, TextureRect, TextureButton, NinePatchRect, Button…).
## Узлы проверяем только по этому списку: обходить все свойства всех узлов долго, и среди них
## бывают ссылки на уже удалённые объекты (на этом раньше и падало при выключении режима).
const NODE_TEXTURE_PROPS := ["texture", "texture_normal", "texture_pressed", "texture_hover",
	"texture_disabled", "texture_focused", "icon"]

## Старая картинка из swap — заменить новой: у узла по списку свойств, у ресурса — по всем его свойствам.
func _swap_in_object(obj: Object, swap: Dictionary) -> void:
	if obj == null or not is_instance_valid(obj):
		return
	if obj is Node:
		for prop in NODE_TEXTURE_PROPS:
			if prop in obj:
				_swap_prop(obj, prop, swap)
		return
	for p in obj.get_property_list():
		if int(p.get("type", 0)) != TYPE_OBJECT:
			continue
		var prop := String(p["name"])
		var v = obj.get(prop)
		if v == null or not is_instance_valid(v):
			continue
		if v is Texture2D:
			_swap_prop(obj, prop, swap)
		elif v is Resource and String((v as Resource).resource_path).begins_with("res://resources/characters/"):
			_swap_in_object(v, swap)   ## данные персонажа внутри врага (EnemyDef)

func _swap_prop(obj: Object, prop: String, swap: Dictionary) -> void:
	var v = obj.get(prop)
	if v == null or not is_instance_valid(v) or not (v is Texture2D):
		return
	var id := (v as Object).get_instance_id()
	if swap.has(id):
		obj.set(prop, swap[id])

## Кэши картинок и размеров в скриптах — собираются заново сами. Скрипты берутся по пути (не по
## имени класса): так автозагрузка не тянет их — и их картинки — раньше, чем встанет загрузчик.
const CACHES := [
	["res://scripts/card/CharacterPhases.gd", "_cache"],
	["res://scripts/ui/inventory/CharacterBust.gd", "_cache"],
	["res://scripts/card/CardUltSplash.gd", "_cache"],
	["res://scripts/dialogue/VnPortraits.gd", "_rect_cache"],
	["res://scripts/ui/CharSizes.gd", "_bbox_cache"],
	["res://scripts/HubWanderer.gd", "_images"],
	["res://scripts/card/CardView.gd", "_card_art_cache"],
	["res://scripts/card/CardView.gd", "_art_cache"],
	["res://scripts/card/CardView.gd", "_overlay_cache"],
	["res://scripts/card/CardView.gd", "_tag_art_cache"],
]

func _clear_caches() -> void:
	for pair in CACHES:
		var dict = _static_dict(pair[0], pair[1])
		if dict is Dictionary:
			(dict as Dictionary).clear()

static func _static_dict(script_path: String, var_name: String) -> Variant:
	if not ResourceLoader.exists(script_path):
		return null
	var scr := load(script_path) as GDScript
	return scr.get(var_name) if scr != null else null

## Загрузчик: отдаёт подмену вместо картинок из списка, пока режим включён.
class Loader extends ResourceFormatLoader:
	var owner_ref: WeakRef

	func _ww() -> Object:
		return owner_ref.get_ref() if owner_ref != null else null

	func _get_recognized_extensions() -> PackedStringArray:
		return PackedStringArray(["ctex", "png"])

	func _recognize_path(path: String, _type: StringName) -> bool:
		var w = _ww()
		return w != null and w.handles(path)

	func _handles_type(type: StringName) -> bool:
		return type in [&"Texture2D", &"CompressedTexture2D", &"Texture", &"ImageTexture"]

	func _get_resource_type(path: String) -> String:
		var w = _ww()
		return "ImageTexture" if w != null and w.handles(path) else ""

	func _load(path: String, original_path: String, _use_sub_threads: bool, _cache_mode: int) -> Variant:
		var w = _ww()
		if w == null:
			return ERR_UNAVAILABLE
		var key := original_path if w.is_woman_path(original_path) else path
		var tex: Texture2D = w.make_texture(key)
		return tex if tex != null else ERR_FILE_CORRUPT
