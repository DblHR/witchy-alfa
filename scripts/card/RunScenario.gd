extends RefCounted
class_name RunScenario
## Сценарий живёт один забег. Только явные effects попадают в StoryState.
## Формат и пример — RUN_SCENARIOS.md. Пустой каталог не меняет генерацию.
const CATALOG := "res://data/runs/scenarios.json"
const EVENTS := ["chest", "noctris", "shop", "statue"]
const HOOKS := ["on_start", "on_enter", "on_clear", "on_victory", "on_defeat", "on_draw"]
static var requested: Dictionary = {}
var definition: Dictionary = {}
var counters: Dictionary = {}
var encounters: Array = []

static func catalog() -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	if not parsed is Dictionary or not parsed.get("scenarios", []) is Array or not parsed.get("encounters", []) is Array:
		push_warning("RunScenario: проверьте " + CATALOG)
		return {}
	return parsed

static func available() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var ids := {}
	for entry in catalog().get("scenarios", []):
		if not entry is Dictionary or not valid_route(entry) or ids.has(entry.get("id")):
			push_warning("RunScenario: неверный или повторный сценарий в " + CATALOG)
			continue
		ids[entry.id] = true
		if StoryDialogueDB_.check_conditions(entry.get("conditions", {})):
			result.append(entry)
	return result

static func valid_route(route: Dictionary) -> bool:
	if not route.get("id") is String or route.id.strip_edges().is_empty() or not route.get("rooms") is Array or route.rooms.is_empty():
		return false
	if int(route.get("layer", 1)) not in [1, 2, 3] or not valid_hooks(route):
		return false
	for i in route.rooms.size():
		var step = route.rooms[i]
		var options: Array = step if step is Array else [step]
		if options.size() > 3 or (i == 0 and options.size() != 1):
			return false
		# Хотя бы один доступный без условий путь — никогда не тупик.
		var fallback := false
		for option in options:
			if not option is Dictionary or not valid_room(option):
				return false
			if option.get("conditions", {}).is_empty() and option.get("requires", {}).is_empty():
				fallback = true
		if not fallback:
			return false
	return true

static func valid_hooks(data: Dictionary) -> bool:
	if not data.get("conditions", {}) is Dictionary or not data.get("requires", {}) is Dictionary:
		return false
	for key in HOOKS:
		var action = data.get(key, {})
		if not action is Dictionary or not action.get("effects", {}) is Dictionary or not action.get("add", {}) is Dictionary:
			return false
		if not action.get("conditions", {}) is Dictionary or not action.get("requires", {}) is Dictionary:
			return false
		if action.has("dialogue") and (not action.dialogue is String or StoryDialogueDB_.get_dialogue(action.dialogue).is_empty()):
			return false
	return true

static func valid_room(spec: Dictionary) -> bool:
	if not valid_hooks(spec):
		return false
	match spec.get("kind", ""):
		"story":
			return spec.has("on_enter") or spec.has("on_clear")
		"event":
			return spec.get("event") in EVENTS and spec.get("variant", "white") in ["white", "black"]
		"battle", "elite", "boss":
			if not spec.get("enemies") is Array or spec.enemies.is_empty() or spec.enemies.size() > 5:
				return false
			for enemy in spec.enemies:
				if not enemy is String or EnemyDefs.get_def(enemy) == null:
					return false
			return true
	return false

func _init(route: Dictionary = {}) -> void:
	if not route.is_empty():
		definition = route.duplicate(true)
		return
	for entry in catalog().get("encounters", []):
		if entry is Dictionary and valid_room(entry) and entry.kind != "boss" and int(entry.get("room", 0)) >= 2:
			encounters.append(entry)
		else:
			push_warning("RunScenario: пропущена неверная встреча в " + CATALOG)

func matches(data: Dictionary) -> bool:
	for key in data.get("requires", {}):
		if int(counters.get(key, 0)) < int(data.requires[key]):
			return false
	return StoryDialogueDB_.check_conditions(data.get("conditions", {}))

func apply(action: Dictionary) -> void:
	for key in action.get("add", {}):
		counters[key] = int(counters.get(key, 0)) + int(action.add[key])
	StoryDialogueDB_.apply_effects(action.get("effects", {}))

func options_at(index: int, layer: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var custom := not definition.is_empty()
	var step = definition.rooms[index] if custom else encounters
	for spec in (step if step is Array else [step]):
		if not custom and (int(spec.room) != index + 1 or int(spec.get("layer", layer)) != layer):
			continue
		if not matches(spec):
			continue
		# Данные интерфейса и состояние комнаты отделены от неизменного описания.
		var room := {"kind": spec.kind, "event": spec.get("event", ""), "used": false,
			"boss": spec.kind == "boss", "enemies": spec.get("enemies", []).duplicate() if spec.kind in ["battle", "elite", "boss"] else [],
			"variant": spec.get("variant", "white"), "enhanced": bool(spec.get("enhanced", false)),
			"scripted": spec}
		result.append(room)
		if not custom:
			break
	return result
