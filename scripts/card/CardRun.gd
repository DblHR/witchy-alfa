extends RefCounted
class_name CardRun
## Состояние и генерация забега карточного боя: 8-10 комнат, босс в последней,
## ивенты, выбор пути. Здесь только данные, без UI (UI — в CardBattle и *Popup/EventScreen).
##
## Комната — Dictionary:
##   kind: "battle" | "elite" | "boss" | "event" | "quest"
##   quest: id квеста (для kind == "quest"; «find_warrior» — бой с Фуфу, после него воин в ростере)
##   event: "shop" | "noctris" | "chest" | "statue" (для kind == "event")
##   variant: "white" | "black" (статуя)
##   enemies: Array[String] — id врагов из EnemyDefs (в порядке строя, первый — передний)
##   boss: bool
##   used: bool — ивент уже отыгран; stock — ассортимент лавки

const MIN_ROOMS := 8
const MAX_ROOMS := 10
## Босс этажа (его же можно получить в отряд после первой победы — UnitRoster_.unlock_boss_once).
const BOSS_ID := "fufu"
## Этаж забега. Пока есть только 1-й (слизни); от этажа — сила врагов и потолок уровня.
const FLOOR := 1

const LAYER_ROOMS := {1: Vector2i(5, 6), 2: Vector2i(6, 8), 3: Vector2i(8, 10)}
const LAYER_BOSSES := {1: "aki_enemy", 2: "luisa_enemy", 3: "fufu"}
# Вес предложений, а не гарантированная доля выбранных игроком комнат.
const LAYER_ROOM_DECKS := {
	1: {"battle": 13, "elite": 0, "chest": 2, "noctris": 2, "shop": 1, "statue_white": 1, "statue_black": 1},
	2: {"battle": 12, "elite": 2, "chest": 2, "noctris": 1, "shop": 1, "statue_white": 1, "statue_black": 1},
	3: {"battle": 11, "elite": 4, "chest": 1, "noctris": 1, "shop": 1, "statue_white": 1, "statue_black": 1},
}
var layer: int = 1

func boss_enemy_id() -> String:
	return BOSS_ID if endless else String(LAYER_BOSSES.get(layer, BOSS_ID))

func boss_character_id() -> String:
	return boss_enemy_id().trim_suffix("_enemy")

## Шансы (как в старом забеге): 70% бой, 30% ивент; ивенты поровну.
const BATTLE_CHANCE := 0.70
const EVENT_WEIGHTS := {"chest": 25, "statue": 25, "shop": 25, "noctris": 25}
## С какого уровня отряда встречается ивент-комната (до этого на её месте — бой).
## Пока все с 1-го: открытие по уровням (2 / 4 / 6) не понравилось — поставить числа, чтобы вернуть.
const EVENT_MIN_LEVEL := {"chest": 1, "shop": 1, "noctris": 1, "statue": 1}
## Ивенты, которые появляются только когда нужный персонаж уже в отряде (ростере).
## Лавка Сессилии и Ноктрис — после получения воина; до этого из ивентов только сундуки и статуи.
const EVENT_NEEDS_UNIT := {"shop": "warrior", "noctris": "warrior"}

## Элитная комната (слизнедевочка ранга A + слизень): шанс среди боёв, не раньше этой комнаты.
const ELITE_CHANCE := 0.25
const ELITE_FROM_ROOM := 3
const ELITE_MAX := 2
const STATUE_CHARGES := 3

## Квест «Пропавший воин» (выдаёт Рикка на 2-м уровне): пока он активен, с этим шансом
## следующая дверь — квестовая комната (единственная). Не позже комнаты QUEST_FORCE_ROOM.
const QUEST_ID := "find_warrior"
const QUEST_ROOM_CHANCE := 0.35
const QUEST_FORCE_ROOM := 3
var quest_placed := false

## Колода комнат («ограниченный рандом»). После комнаты игроку сдаются 2-3 карты из неё;
## выбранная уходит из колоды, остальные остаются. Первая комната (бой), комната перед боссом
## (лавка или медсестра) и босс — вне колоды.
##   battle / elite — бой и элита; chest, noctris, shop — ивенты; statue_white / statue_black — статуи.
const ROOM_DECK := {"battle": 9, "elite": 3, "chest": 3, "noctris": 2, "shop": 1, "statue_white": 1, "statue_black": 1}
## Сколько ивент-комнат можно пройти подряд: после стольких в следующей раздаче только бои.
const MAX_EVENTS_IN_ROW := 1
var room_deck: Array[String] = []
var _events_in_row := 0

var rng := RandomNumberGenerator.new()
var floor_no: int = FLOOR
## Опыт, набранный за забег. Начисляется отряду только в конце (победа/поражение), не при выходе.
var xp_gained: int = 0
var _elites: int = 0
var rooms: Array[Dictionary] = []
var index: int = 0
var pending_choices: Array[Dictionary] = []

## Карты, добытые за забег (id из CardLibrary). Добавляются в колоду каждой комнаты.
var bonus_cards: Array[String] = []
## Карты, сгоревшие до конца забега (id, по одному на каждую сгоревшую копию; например приманка).
## Из колоды следующих комнат убирается столько же копий.
var burned_for_run: Array[String] = []

func burned_count(card_id: String) -> int:
	return burned_for_run.count(card_id)
## Карта Ноктрис: в следующем выборе комнаты — лишняя карта комнаты медсестры.
var extra_nurse_next := false
## Статуи: сколько ближайших побед действует дар.
var white_charges: int = 0   ## лечение после победы
var black_charges: int = 0   ## +урон картам в бою

## Бесконечный забег (EndlessRun, data/battle/endless.json): комнаты добавляются по ходу, босс — не последняя комната.
var endless := false
var scenario: RunScenario

func is_campaign() -> bool:
	return not endless and scenario.definition.is_empty()

func _init(run_seed: int = -1, endless_mode: bool = false, route: Dictionary = {}) -> void:
	if run_seed < 0:
		rng.randomize()
	else:
		rng.seed = run_seed
	endless = endless_mode
	scenario = RunScenario.new(route if not endless and RunScenario.valid_route(route) else {})
	if not scenario.definition.is_empty():
		layer = int(route.get("layer", 1))
		for _i in route.rooms.size():
			rooms.append({})
		rooms[0] = scenario.options_at(0, layer)[0]
		return
	if not endless and DungRun != null:
		layer = clampi(DungRun.selected_layer, 1, DungRun.unlocked_layer)
	var bounds: Vector2i = LAYER_ROOMS[layer]
	var total := 1 if endless else rng.randi_range(bounds.x, bounds.y)
	rooms.clear()
	for i in range(total):
		rooms.append({})
	rooms[0] = make_room(0)
	index = 0
	# Карты ещё не открытых ивентов (лавка, медсестра до воина) в колоду не кладём.
	var events := unlocked_events()
	var room_weights: Dictionary = ROOM_DECK if endless else LAYER_ROOM_DECKS[layer]
	for kind in room_weights:
		var event_id := "statue" if String(kind).begins_with("statue") else String(kind)
		if EVENT_WEIGHTS.has(event_id) and not events.has(event_id):
			continue
		if endless and kind == "elite":
			continue   ## в бесконечном забеге элита — каждая N-я комната, не из колоды
		for _k in range(int(room_weights[kind])):
			room_deck.append(String(kind))

## Сколько комнат в забеге. В бесконечном — до ближайшего босса включительно (для полоски «N / M»).
func total_rooms() -> int:
	if endless:
		var every := maxi(1, int(EndlessRun.num("boss_every", 10)))
		return (floori(float(index) / float(every)) + 1) * every
	return rooms.size()

## Во сколько раз враги комнаты i сильнее обычного (только в бесконечном забеге).
func power_mult(i: int = -1) -> float:
	if not endless:
		return 1.0
	return EndlessRun.power_mult((index if i < 0 else i) + 1)

func room(i: int = -1) -> Dictionary:
	var k := index if i < 0 else i
	if k < 0 or k >= rooms.size():
		return {}
	return rooms[k]

func is_last(i: int = -1) -> bool:
	if endless:
		return false
	var k := index if i < 0 else i
	return k >= rooms.size() - 1

## Новая комната на позицию i по тем же правилам, что в старом забеге.
func make_room(i: int) -> Dictionary:
	var n := rooms.size()
	if i == 0:
		return _battle_room(0, n)
	if endless:
		while rooms.size() <= i:
			rooms.append({})
		var fixed := _endless_fixed_room(i + 1)
		return fixed if not fixed.is_empty() else _battle_room(i, n)
	if i == n - 1:
		var boss_enemies: Array[String] = [boss_enemy_id()]
		if layer == 1:
			boss_enemies.assign(["shlep", "shlep", boss_enemy_id()])
		return {"kind": "boss", "event": "", "boss": true, "enemies": boss_enemies, "used": false}
	var events := unlocked_events()
	if i == n - 2:
		# Перед боссом безопасная комната: лавка или медсестра (что открыто); иначе любая открытая, иначе бой.
		var safe: Array[String] = []
		for id in ["shop", "noctris"]:
			if events.has(id):
				safe.append(id)
		if not safe.is_empty():
			return _event_room(safe[rng.randi_range(0, safe.size() - 1)])
		if not events.is_empty():
			return _event_room(_pick_weighted(events))
		return _battle_room(i, n)
	if rng.randf() < BATTLE_CHANCE or events.is_empty():
		if layer > 1 and i >= ELITE_FROM_ROOM and _elites < ELITE_MAX and rng.randf() < ELITE_CHANCE:
			_elites += 1
			return _elite_room(i)
		return _battle_room(i, n)
	return _event_room(_pick_weighted(events))

## Ивенты, открытые на текущем уровне отряда: {id: вес}.
static func unlocked_events() -> Dictionary:
	var lvl := maxi(1, int(DungRun.party_level)) if DungRun != null else 99
	var out := {}
	for id in EVENT_WEIGHTS:
		if lvl < int(EVENT_MIN_LEVEL.get(id, 1)):
			continue
		var need_unit := String(EVENT_NEEDS_UNIT.get(id, ""))
		if need_unit != "" and (UnitRoster_ == null or not UnitRoster_.has_unit(need_unit)):
			continue
		out[id] = EVENT_WEIGHTS[id]
	return out

func _pick_weighted(weights: Dictionary) -> String:
	var total := 0
	for k in weights:
		total += int(weights[k])
	var roll := rng.randi_range(1, total)
	for k in weights:
		roll -= int(weights[k])
		if roll <= 0:
			return String(k)
	return String(weights.keys()[0])

## Обычный бой: слизни ранга B. «Вес» комнаты растёт с номером: Шлёпыш/Пузырь/Кислотный — 1,
## Большая блёба — 2 (она делится). Пузырь один не ходит — он прикрывает соседей.
func _battle_room(i: int, _n: int) -> Dictionary:
	var budget := clampi(1 + int(floor(float(i + 1) * 0.5)), 1, 4)
	var enemies: Array[String] = []
	var left := budget
	while left > 0 and enemies.size() < 4:
		var pick := String(EnemyDefs.FLOOR1_B[rng.randi_range(0, EnemyDefs.FLOOR1_B.size() - 1)])
		if pick == "blob" and (left < 2 or enemies.has("blob")):
			pick = "shlep"
		if pick == "bubble" and (enemies.is_empty() and left == 1):
			pick = "shlep"
		enemies.append(pick)
		left -= 2 if pick == "blob" else 1
	# Бойцы впереди, Пузырь (поддержка) позади.
	enemies.sort_custom(func(a: String, b: String) -> bool: return a != "bubble" and b == "bubble")
	return {"kind": "battle", "event": "", "boss": false, "enemies": enemies, "used": false}

## Элита: Аки или Луиса и слизень перед ней.
func _elite_room(i: int = -1) -> Dictionary:
	if not endless:
		var room_data := _battle_room(index + 1 if i < 0 else i, rooms.size())
		room_data["kind"] = "elite"
		room_data["enhanced"] = true
		return room_data
	# Старый состав элиты в бесконечном режиме.
	var girl := String(EnemyDefs.FLOOR1_A[rng.randi_range(0, EnemyDefs.FLOOR1_A.size() - 1)])
	var front := "shlep" if rng.randf() < 0.5 else "acid"
	return {"kind": "elite", "event": "", "boss": false, "enemies": [front, girl], "used": false}

## Квест на воина активен, а его комнату ещё не проходили.
static func quest_due() -> bool:
	return StoryState_ != null and StoryState_.is_quest_active(QUEST_ID) and not StoryState_.has_flag("find_warrior_room_done")

## Квестовая комната: сценка, потом бой с Фуфу (как с боссом; проиграть — нормально).
static func quest_room() -> Dictionary:
	return {"kind": "quest", "quest": QUEST_ID, "event": "", "boss": true, "enemies": [EnemyDefs.FLOOR1_BOSS], "used": false}

func _event_room(event_id: String) -> Dictionary:
	var r := {"kind": "event", "event": event_id, "boss": false, "used": false}
	if event_id == "statue":
		r["variant"] = "white" if rng.randf() < 0.5 else "black"
	return r

## Варианты следующей комнаты: 2-3 карты из колоды комнат. Перед боссом и за комнату до него —
## одна карта без выбора (как и квестовая комната).
func prepare_choices() -> void:
	pending_choices.clear()
	var next_i := index + 1
	if not scenario.definition.is_empty():
		if next_i < rooms.size():
			pending_choices.assign(scenario.options_at(next_i, layer))
		return
	if endless:
		while rooms.size() <= next_i:
			rooms.append({})
		var fixed := _endless_fixed_room(next_i + 1)
		if not fixed.is_empty():
			pending_choices.append(fixed)
			return
		# Остальные комнаты — только бои: выбор из 2-3 разных составов врагов.
		for _k in range(rng.randi_range(2, 3)):
			var b := _battle_room(next_i, rooms.size())
			b["deck_card"] = ""
			pending_choices.append(b)
		return
	if next_i >= rooms.size():
		return
	var n := rooms.size()
	if not endless and next_i >= n - 2:
		pending_choices.append(make_room(next_i))
		_add_extra_nurse()
		return
	if not endless and not quest_placed and quest_due() and (next_i >= mini(QUEST_FORCE_ROOM, n - 3) or rng.randf() < QUEST_ROOM_CHANCE):
		quest_placed = true
		pending_choices.append(quest_room())
		return
	# Сюжетная встреча может заменить только обычное предложение, после квеста Воина.
	var extra := scenario.options_at(next_i, layer)
	if not extra.is_empty() and bool(extra[0].scripted.get("forced", false)):
		pending_choices.assign(extra)
		return
	var count := rng.randi_range(2, 3)
	# Тасуем копию колоды и берём сверху подходящие карты (сами карты остаются в колоде до выбора).
	var order := room_deck.duplicate()
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: String = order[i]
		order[i] = order[j]
		order[j] = tmp
	var events := unlocked_events()
	var fights_only := _events_in_row >= MAX_EVENTS_IN_ROW
	var event_cards := 0
	var seen_events: Dictionary = {}
	var elite_in_hand := false
	for card: String in order:
		if pending_choices.size() >= count:
			break
		var room := {}
		match card:
			"battle":
				room = _battle_room(next_i, n)
			"elite":
				# Элита — не раньше своей комнаты, не больше ELITE_MAX за забег, одна в раздаче.
				if layer == 1 or next_i < ELITE_FROM_ROOM or _elites >= ELITE_MAX or elite_in_hand:
					continue
				elite_in_hand = true
				room = _elite_room(next_i)
			_:
				var event_id := "statue" if card.begins_with("statue") else card
				# Ивентов в раздаче — не больше, чем «все, кроме одной»; одинаковые не повторяются.
				if fights_only or not events.has(event_id) or seen_events.has(card) or event_cards >= count - 1:
					continue
				seen_events[card] = true
				event_cards += 1
				room = _event_room(event_id)
				if event_id == "statue":
					room["variant"] = "white" if card == "statue_white" else "black"
		room["deck_card"] = card
		pending_choices.append(room)
	# Колода не дала нужного числа карт (кончились бои) — добираем обычными боями.
	while pending_choices.size() < count:
		pending_choices.append(_battle_room(next_i, n))
	if not extra.is_empty():
		pending_choices.append(extra[0])
	_add_extra_nurse()

## Бесконечный забег: обязательная комната без выбора — первые бои, элита, босс и медсестра
## перед элитой и перед боссом. {} — выбор между боями.
func _endless_fixed_room(room_no: int) -> Dictionary:
	var i := room_no - 1
	if EndlessRun.is_boss_room(room_no):
		return {"kind": "boss", "event": "", "boss": true, "enemies": [EnemyDefs.FLOOR1_BOSS], "used": false}
	if EndlessRun.is_elite_room(room_no):
		return _elite_room()
	if room_no <= int(EndlessRun.num("first_battles", 3)):
		return _battle_room(i, rooms.size())
	if EndlessRun.is_nurse_room(room_no):
		return _event_room("noctris")
	return {}

## Карта Ноктрис: к выбору добавляется комната медсестры (сверх колоды комнат; из колоды не берётся).
## Не перед боссом — тогда ждёт следующего выбора.
func _add_extra_nurse() -> void:
	if not extra_nurse_next or (not endless and index + 1 >= rooms.size() - 1):
		return
	extra_nurse_next = false
	var room := _event_room("noctris")
	room["deck_card"] = ""
	room["extra"] = true
	pending_choices.append(room)

func choose(choice_index: int) -> Dictionary:
	if pending_choices.is_empty():
		return {}
	choice_index = clampi(choice_index, 0, pending_choices.size() - 1)
	index += 1
	rooms[index] = pending_choices[choice_index]
	pending_choices.clear()
	# Выбранная карта уходит из колоды; остальные остались в ней.
	var card := String(rooms[index].get("deck_card", ""))
	if card != "":
		room_deck.erase(card)
		if card == "elite":
			_elites += 1
	_events_in_row = _events_in_row + 1 if String(rooms[index].get("kind", "")) == "event" else 0
	return rooms[index]

## Что осталось в колоде комнат: «Бой ×9, Элита ×3, …» (для подсказки в UI).
func room_deck_summary() -> String:
	var parts := PackedStringArray()
	for kind in ROOM_DECK:
		var left := room_deck.count(String(kind))
		if left > 0:
			parts.append("%s ×%d" % [deck_card_title(String(kind)), left])
	return ", ".join(parts)

static func deck_card_title(card: String) -> String:
	match card:
		"battle": return "Бой"
		"elite": return "Элита"
		"statue_white": return "Белая статуя"
		"statue_black": return "Чёрная статуя"
	return event_name(card)

# --- Описания для UI ---------------------------------------------------------

## «Шлёпыш ×2, Пузырь» — состав комнаты.
static func enemy_list(r: Dictionary) -> String:
	var counts: Dictionary = {}
	var order: Array[String] = []
	for id in r.get("enemies", []):
		var k := String(id)
		if not counts.has(k):
			order.append(k)
		counts[k] = int(counts.get(k, 0)) + 1
	var parts := PackedStringArray()
	for k in order:
		var n := int(counts[k])
		var prefix := "Усиленный: " if bool(r.get("enhanced", false)) else ""
		parts.append(prefix + EnemyDefs.title_of(k) + ("" if n == 1 else " ×%d" % n))
	return "\n".join(parts)

static func event_name(event_id: String, variant: String = "") -> String:
	match event_id:
		"shop": return "Лавка ламии"
		"noctris": return "Медсестра"
		"chest": return "Сундук"
		"statue": return "Белая статуя" if variant == "white" else "Чёрная статуя"
	return "Событие"

static func room_title(r: Dictionary) -> String:
	if r.has("scripted") and r.scripted.has("title"):
		return String(r.scripted.title)
	match String(r.get("kind", "")):
		"battle": return "Бой"
		"elite": return "Элита"
		"boss": return "Босс"
		"story": return "Встреча"
		"quest": return "???"
		"event": return event_name(String(r.get("event", "")), String(r.get("variant", "")))
	return "?"

static func room_hint(r: Dictionary) -> String:
	if r.has("scripted") and r.scripted.has("hint"):
		return String(r.scripted.hint)
	match String(r.get("kind", "")):
		"battle", "elite":
			return enemy_list(r)
		"boss":
			return enemy_list(r) if r.has("scripted") else "Финал забега:\n" + enemy_list(r)
		"quest":
			return "Кто-то зовёт\nна помощь…"
		"event":
			match String(r.get("event", "")):
				"shop": return "Зелья, еда\nи посохи"
				"noctris": return "Лечение или\nвоскрешение"
				"chest": return "Золото и\nдобыча"
				"statue":
					return "Лечит после\nпобед" if String(r.get("variant", "")) == "white" else "Усиливает урон\nкарт"
	return ""
