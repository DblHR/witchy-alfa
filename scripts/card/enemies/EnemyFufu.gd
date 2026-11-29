extends EnemyDef
class_name EnemyFufu
## Фуфу — босс 1-го этажа. Фазы на каждые 25% потерянного HP. Как только HP прошло порог
## (даже в ход игрока), CardBattle показывает сцену смены фазы (BossCinematic, data/battle/boss_fufu.json):
##   75% (фаза 2) — маска трескается, Фуфу разворачивается и призывает двух мини-слизней;
##   50% (фаза 3) — маска слетает (дальше чиби как у игрока), подходит и глотает переднюю героиню.
##         Свой следующий ход ничего не делает («переваривает»), в конце хода выплёвывает
##         (урон — DIGEST_SHARE от макс. HP героини, 0 — без урона). Выплюнет раньше, если Фуфу
##         оглушить / очаровать или нанести ей SPIT_DAMAGE_SHARE от её макс. HP;
##   25% (фаза 4) — отряд подбадривает друг друга, Фуфу разворачивается и зовёт Аки и Луису.
## Убить Фуфу = победа: все призванные исчезают, добивать их не нужно.
## Картинки: фаза 1 — fufu_mask.png, 2 — fufu_mask_phase2.png, 3 и 4 — fufu_battle.png
## (и fufu_battle_phase4.png, если появится); портрет хода — fufu_enemy_drag(_phaseN).png.
## Фуфу в отряде игрока — без маски (это другая картинка: CharDB).

const PHASES: Array[float] = [0.75, 0.5, 0.25]
const PHASE_MOVES: Array[String] = ["summon_minis", "swallow", "summon_girls"]
const MINI_POOL: Array[String] = ["mini_shlep", "mini_bubble", "mini_acid", "blob_mini"]
const GIRLS: Array[String] = ["aki_enemy", "luisa_enemy"]
const SPIT_DAMAGE_SHARE := 0.10
## Урон, когда выплёвывает после «переваривания» (доля макс. HP героини, сквозь щит). 0 — без урона.
const DIGEST_SHARE := 0.6
const MASK_TEXTURE := "res://assets/characters/fufu/fufu_mask.png"
const FACE_TEXTURE := "res://assets/characters/fufu/fufu_battle.png"
## Номер фазы Фуфу (1..4) — в me.ai["boss_phase"], его видит CharacterPhases.phase_of (картинки).
## Очередь сцен смены фаз (номера в PHASES) — me.ai["cine"]: её разбирает CardBattle.
## Только в квестовом бою за воина (CardBattle выставляет quest_fight перед появлением врагов).
static var quest_fight := false
## Недокачанный отряд: на каждый уровень отряда ниже RECOMMENDED_LEVEL Фуфу крепче и бьёт сильнее,
## а на каждой новой фазе получает щит (доля макс. HP за каждый недостающий уровень).
## Без надписей и значков — просто бой тяжелее. На RECOMMENDED_LEVEL и выше ничего не меняется.
const RECOMMENDED_LEVEL := 6
const UNDERLEVEL_HP := 0.15       ## +15% HP за уровень
const UNDERLEVEL_POWER := 0.05    ## +5% к урону и щитам за уровень
const UNDERLEVEL_PHASE_SHIELD := 0.03   ## щит на новой фазе: 3% макс. HP за уровень

var _phase_moves: Dictionary = {}
var _digest: EnemyMove

func _init() -> void:
	super("fufu", "Фуфу", "S")
	char_id = "fufu"
	drops_goop = true
	hp_min = 820   ## было 520: на 2-м уровне отряда её проходили слишком легко
	hp_max = 820

	var m := EnemyMove.new("summon_minis", "Позвать малышей", EnemyMove.Kind.SUMMON)
	m.intent = "Призыв слизней"
	m.custom = func(api: EnemyApi, me: Unit, _mv: EnemyMove) -> void:
		var ids: Array = []
		for i in range(2):
			ids.append(MINI_POOL[api.rng.randi_range(0, MINI_POOL.size() - 1)])
		api.summon(ids, 0, me)
	_phase_moves["summon_minis"] = m

	m = EnemyMove.new("swallow", "Проглотить", EnemyMove.Kind.SWALLOW)
	m.tip = "Оглушите или очаруйте Фуфу либо нанесите ей %d%% её здоровья — выплюнет раньше без урона." % roundi(SPIT_DAMAGE_SHARE * 100.0)
	m.custom = func(api: EnemyApi, me: Unit, _mv: EnemyMove) -> void:
		swallow(api, me)
	_phase_moves["swallow"] = m

	m = EnemyMove.new("summon_girls", "Девочки, помогите!", EnemyMove.Kind.SUMMON)
	m.intent = "Зовёт Аки и Луису"
	m.custom = func(api: EnemyApi, me: Unit, _mv: EnemyMove) -> void:
		api.summon(GIRLS, 0, me)
	_phase_moves["summon_girls"] = m

	_digest = EnemyMove.new("digest", "Переваривает", EnemyMove.Kind.DIGEST)
	_digest.tip = "Пока переваривает, не атакует. В конце хода выплюнет. Оглушите, очаруйте или нанесите ей %d%% здоровья — выплюнет раньше без урона." % roundi(SPIT_DAMAGE_SHARE * 100.0)
	_digest.custom = func(api: EnemyApi, me: Unit, _mv: EnemyMove) -> void:
		digest(api, me)

## Босс в маске (и в карточке комнаты, и в бою).
func char_data() -> CharacterData:
	var d := super.char_data()
	if ResourceLoader.exists(MASK_TEXTURE) and (d.battle_texture == null or d.battle_texture.resource_path != MASK_TEXTURE):
		d.battle_texture = load(MASK_TEXTURE) as Texture2D
	return d

## Своя копия данных у каждой Фуфу в бою — маску снимаем только с неё.
func make_unit(floor_no: int, rng: RandomNumberGenerator, hp_override: int = 0, power_mult: float = 1.0) -> Unit:
	var u := super.make_unit(floor_no, rng, hp_override, power_mult)
	u.data = u.data.duplicate() as CharacterData
	var gap := underlevel_gap()
	if gap > 0 and hp_override <= 0:
		u.max_hp = roundi(float(u.max_hp) * (1.0 + UNDERLEVEL_HP * gap))
		u.hp = u.max_hp
		u.ai["pow"] = float(u.ai.get("pow", 1.0)) * (1.0 + UNDERLEVEL_POWER * gap)
	u.ai["underlevel"] = gap
	return u

## На сколько уровней отряд не дотягивает до RECOMMENDED_LEVEL (0 — дотягивает).
static func underlevel_gap() -> int:
	if not quest_fight:
		return 0
	var lvl := 1
	if DungRun != null:
		lvl = maxi(1, int(DungRun.party_level))
	return maxi(0, RECOMMENDED_LEVEL - lvl)

## Фаза Фуфу (1..4) — для картинок (CharacterPhases.phase_of).
static func set_phase(me: Unit, phase: int) -> void:
	if me != null:
		me.ai["boss_phase"] = phase

static func unmask(me: Unit) -> void:
	if me != null and me.data != null and ResourceLoader.exists(FACE_TEXTURE):
		me.data.battle_texture = load(FACE_TEXTURE) as Texture2D

## Урон «переваривания» по героине.
static func digest_damage(hero: Unit) -> int:
	return roundi(float(hero.max_hp) * DIGEST_SHARE) if hero != null else 0

static func is_phase_move(move: EnemyMove) -> bool:
	return move != null and PHASE_MOVES.has(move.id)

func choose(api: EnemyApi, me: Unit) -> EnemyMove:
	if me.ai.get("swallowed") != null:
		return _digest
	return super.choose(api, me)

## Действие смены фазы (из сцены BossCinematic): "summon_minis" / "swallow" / "summon_girls".
func phase_action(api: EnemyApi, me: Unit, action_id: String) -> void:
	var m: EnemyMove = _phase_moves.get(action_id)
	if m != null and m.custom.is_valid():
		m.custom.call(api, me, m)

func on_hurt(api: EnemyApi, me: Unit, amount: int) -> void:
	if not CardCombat.is_alive(me):
		return
	# Проглоченная героиня: копим урон — набрали долю макс. HP, Фуфу выплёвывает.
	if me.ai.get("swallowed") != null:
		me.ai["swallow_taken"] = int(me.ai.get("swallow_taken", 0)) + amount
		if int(me.ai["swallow_taken"]) >= ceili(float(me.max_hp) * SPIT_DAMAGE_SHARE):
			spit(api, me)
	# Пороги фаз: каждая прошедшая — в очередь сцен (CardBattle покажет её, как только сможет).
	var done: Array = me.ai.get("phases_done", [])
	var cine: Array = me.ai.get("cine", [])
	for i in range(PHASES.size()):
		if done.has(i) or float(me.hp) > float(me.max_hp) * PHASES[i]:
			continue
		done.append(i)
		cine.append(i)
		var gap := int(me.ai.get("underlevel", 0))
		if gap > 0:
			api.combat.add_shield(me, roundi(float(me.max_hp) * UNDERLEVEL_PHASE_SHIELD * gap))
	me.ai["phases_done"] = done
	me.ai["cine"] = cine

func on_status(api: EnemyApi, me: Unit, status_id: String) -> void:
	# Оглушение и очарование — проглоченного выплёвывает.
	if (status_id == CardStatuses.STUN or status_id == CardStatuses.CHARM) and me.ai.get("swallowed") != null:
		spit(api, me)

func on_death(api: EnemyApi, me: Unit) -> void:
	unmask(me)   ## картинка поражения — без маски
	if me.ai.get("swallowed") != null:
		spit(api, me)
	for u in api.allies_of(me):
		api.vanish(u)

# --- Проглотить / выплюнуть / переварить ------------------------------------

func swallow(api: EnemyApi, me: Unit) -> void:
	var hero := api.front_hero()
	if hero == null:
		return
	api.combat.add_status(hero, CardStatuses.SWALLOWED, 1, 0)
	me.ai["swallowed"] = hero
	me.ai["swallow_taken"] = 0
	api.set_hero_hidden(hero, true)
	api.say(me, "Ам!", Color(1.0, 0.45, 0.8))
	# Следующий свой ход — «переваривает» (намерение меняется сразу).
	if api.combat.intents.has(me):
		api.reroll(me)

func spit(api: EnemyApi, me: Unit) -> void:
	var hero: Unit = me.ai.get("swallowed")
	if hero == null:
		return
	me.ai.erase("swallowed")
	me.ai.erase("swallow_taken")
	api.combat.remove_stacks(hero, CardStatuses.SWALLOWED, 0, true)
	api.set_hero_hidden(hero, false)
	api.say(hero, "Выплюнута!", CardCombat.COL_HEAL)
	# Если уже собиралась переваривать — выбирает другое действие.
	if CardCombat.is_alive(me) and api.combat.intents.get(me) == _digest:
		api.reroll(me)

## Ход «переваривает»: не атакует, в конце хода выплёвывает (урон — DIGEST_SHARE, 0 — без урона).
func digest(api: EnemyApi, me: Unit) -> void:
	var hero: Unit = me.ai.get("swallowed")
	if hero == null:
		return
	var dmg := digest_damage(hero)
	me.ai.erase("swallowed")
	me.ai.erase("swallow_taken")
	api.combat.remove_stacks(hero, CardStatuses.SWALLOWED, 0, true)
	api.set_hero_hidden(hero, false)
	if dmg > 0:
		api.combat.remove_shield(hero)
		api.combat.apply_damage(hero, dmg)
	else:
		api.say(hero, "Выплюнута!", CardCombat.COL_HEAL)
