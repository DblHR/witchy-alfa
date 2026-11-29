extends RefCounted
class_name EndlessRun
## Бесконечный забег: комнаты идут, пока отряд не погибнет; сложность растёт после первых комнат.
## Настройки — data/battle/endless.json. Открывается на 10-м уровне отряда, когда получены все
## персонажи: тогда кнопка «В бой» на подготовке (Setup) спрашивает, какой забег.
## Рекорд (до какой комнаты дошёл, каким отрядом и с каким снаряжением) — DungRun.endless_best, в сохранении.

const FILE := "res://data/battle/endless.json"
const UNLOCK_LEVEL := 10
## Классы врагов в CharDB — не персонажи отряда.
const NOT_PLAYABLE_CLASSES := ["рядовой враг", "босс"]

## Setup выбрал бесконечный забег — CardBattle забирает флаг при запуске.
static var requested := false

static var _cfg: Dictionary = {}

static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var data = JSON.parse_string(FileAccess.get_file_as_string(FILE)) if FileAccess.file_exists(FILE) else null
		_cfg = data if data is Dictionary else {}
	return _cfg

static func num(key: String, fallback: float) -> float:
	return float(cfg().get(key, fallback))

## Все персонажи, которых можно взять в отряд (из CharDB, без врагов).
static func playable_ids() -> Array[String]:
	var out: Array[String] = []
	if CharDB == null:
		return out
	for c in CharDB.characters:
		if c is CharacterData and not NOT_PLAYABLE_CLASSES.has((c as CharacterData).unit_class.to_lower()):
			out.append((c as CharacterData).id)
	return out

static func is_unlocked() -> bool:
	if DungRun == null or UnitRoster_ == null or int(DungRun.party_level) < UNLOCK_LEVEL:
		return false
	for id in playable_ids():
		if not UnitRoster_.has_unit(id):
			return false
	return true

# --- Комнаты (номер комнаты — с 1) ---------------------------------------------

static func is_boss_room(room_no: int) -> bool:
	var every := int(num("boss_every", 10))
	return every > 0 and room_no % every == 0

static func is_elite_room(room_no: int) -> bool:
	var every := int(num("elite_every", 5))
	return every > 0 and room_no % every == 0 and not is_boss_room(room_no)

## Медсестра Ноктрис — в комнате перед элитой и перед боссом.
static func is_nurse_room(room_no: int) -> bool:
	return bool(cfg().get("nurse_before_elite", true)) and is_elite_room(room_no + 1) \
		or bool(cfg().get("nurse_before_boss", true)) and is_boss_room(room_no + 1)

## Во сколько раз враги сильнее обычного в комнате room_no (HP и сила ходов).
static func power_mult(room_no: int) -> float:
	var calm := int(num("calm_rooms", 10))
	if room_no <= calm:
		return 1.0
	return pow(1.0 + num("growth_per_room", 0.05), float(room_no - calm))

# --- Рекорд --------------------------------------------------------------------

## Снимок забега для рекорда: комната, отряд, снаряжение, уровень.
static func make_record(room_no: int) -> Dictionary:
	var party: Array = []
	for id in DungRun.party_ids:
		if String(id) != "":
			party.append(String(id))
	var potions: Array = []
	for p in DungRun.selected_potion_ids:
		if String(p) != "":
			potions.append(String(p))
	return {
		"room": room_no,
		"party": party,
		"staff": DungRun.selected_artifact_id,
		"food": DungRun.selected_food_id,
		"potions": potions,
		"lure": DungRun.take_lure,
		"level": int(DungRun.party_level),
	}

## Записать результат. true — это новый рекорд.
static func submit(rec: Dictionary) -> bool:
	var best: Dictionary = DungRun.endless_best
	if not best.is_empty() and int(best.get("room", 0)) >= int(rec.get("room", 0)):
		return false
	DungRun.endless_best = rec.duplicate(true)
	return true

## «Комната 23 · Ведьмочка, Воин, Аки · Звёздный посох+ · Шашлык · Зелье слаймов, Тоник энергии».
static func record_text(rec: Dictionary) -> String:
	if rec.is_empty():
		return ""
	var parts := PackedStringArray()
	parts.append("Комната %d" % int(rec.get("room", 0)))
	var names := PackedStringArray()
	for id in rec.get("party", []):
		names.append(StoryDialogueDB_.get_character_name(String(id)) if StoryDialogueDB_ != null else String(id))
	if not names.is_empty():
		parts.append(", ".join(names))
	for key in ["staff", "food"]:
		var item := String(rec.get(key, ""))
		if item != "":
			parts.append(RunItems.get_item_name(item))
	var pots := PackedStringArray()
	for p in rec.get("potions", []):
		pots.append(RunItems.get_item_name(String(p)))
	if not pots.is_empty():
		parts.append(", ".join(pots))
	return "  ·  ".join(parts)
