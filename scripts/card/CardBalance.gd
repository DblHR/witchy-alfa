extends RefCounted
class_name CardBalance
## Общие числа баланса в одном месте: рост от уровня, опыт, доверие, общие карты.
## Всё тестовое — крутить здесь, а не по скриптам.

# --- Уровни ------------------------------------------------------------------
## Рост от базы: +3% обычно, +20% на каждом пятом уровне.
const GROWTH_PER_LEVEL := 0.03
const GROWTH_SPIKE := 0.20
const GROWTH_STEP_PER_FLOOR := 0.005
## Этажей 7, каждый ограничивает рост 10 уровнями (этаж 1 — до 10, этаж 2 — до 20…).
const LEVELS_PER_FLOOR := 10
const FLOOR_COUNT := 7
const MAX_LEVEL := LEVELS_PER_FLOOR * FLOOR_COUNT

## Множитель: 1.0 на 1-м, 1.29 на 5-м, 1.61 на 10-м.
static func level_mult(level: int) -> float:
	var result := 1.0
	for lvl in range(2, maxi(level, 1) + 1):
		if lvl % 5 == 0:
			result += GROWTH_SPIKE
		else:
			result += GROWTH_PER_LEVEL + floori(float(lvl - 1) / LEVELS_PER_FLOOR) * GROWTH_STEP_PER_FLOOR
	return result

static func scale_by_level(base: int, level: int) -> int:
	return roundi(float(base) * level_mult(level))

## Потолок уровня для этажа.
static func level_cap(floor_no: int) -> int:
	return clampi(floor_no, 1, FLOOR_COUNT) * LEVELS_PER_FLOOR

## Сила врагов этажа: этаж 1 = ×1.0, каждый следующий — как +9 уровней героя.
static func floor_mult(floor_no: int) -> float:
	return level_mult(1 + (maxi(floor_no, 1) - 1) * (LEVELS_PER_FLOOR - 1))

# --- Сила врагов ---------------------------------------------------------------
## Общие ручки сложности поверх чисел в EnemyDefs: HP врагов и сила их ходов (урон, щиты, лечение).
## HP героинь — hero_hp_mult (поверх base_hp × рост от уровня).
## Цель: забег 10–12 минут (полный на 10 комнат — до 15); отряд без Фуфу
##   до 5–7 уровня до босса не доходит, на 7–9 доходит и иногда побеждает, на 10 проходит спокойно.
## Числа step32 — после выравнивания карт по «бюджету» (1 энергия ≈ 15 урона / 15 щита):
## слизень ~110 HP и бьёт на ~30–50. Дальше подстраивать по живым забегам (бот играет
## намного слабее человека — по нему калибровать нельзя).
static var hero_hp_mult := 0.75
static var enemy_hp_mult := 1.5
static var enemy_power_mult := 3.0
## Босс (ранг S) бьёт слабее обычных врагов (× к enemy_power_mult): трудность забега — в дороге до босса.
static var boss_power_mult := 0.7

# Первый этаж: множители относительно текущего базового баланса (не для Endless).
const LAYER_HP: Array[float] = [1.0, 1.15, 1.30]
const LAYER_POWER: Array[float] = [1.0, 1.10, 1.20]
const LAYER_BOSS_HP := {"aki_enemy": 450, "luisa_enemy": 600, "fufu": 1430}
const ELITE_HP_MULT := 1.45
const ELITE_POWER_MULT := 1.20
const ELITE_GOLD_MULT := 1.50
const ELITE_XP_MULT := 2.0

static func layer_hp(layer_no: int) -> float:
	return LAYER_HP[clampi(layer_no, 1, 3) - 1]

static func layer_power(layer_no: int) -> float:
	return LAYER_POWER[clampi(layer_no, 1, 3) - 1]

# --- Опыт ---------------------------------------------------------------------
## Сколько «средних» забегов на каждый уровень внутри этажа: с 1-го до 10-го уровня — 9 шагов,
## 2+2+2+3+3+3+4+4+5 = 28 забегов, вровень с доверием (10 уровней за 28 забегов).
## Последнее число — переход на следующий этаж (10 → 11), он доступен только со 2-го этажа.
const RUNS_PER_LEVEL: Array[int] = [2, 2, 2, 3, 3, 3, 4, 4, 5, 5]
## Сколько опыта даёт «средний» пройденный забег 1-го этажа (≈ 11 слизней + элитка + босс).
const XP_PER_RUN := 200
## Опыт за врага по рангу (на 1-м этаже; дальше × floor_mult).
const XP_BY_RANK := {"B": 10, "A": 25, "S": 60}

## Первые уровни дешевле таблицы: соло-ведьма проходит 1–2 комнаты (~20–40 опыта за забег),
## а на 2-м уровне Рикка даёт квест на воина. Уровень -> сколько опыта до следующего.
const EARLY_LEVEL_XP := {1: 100, 2: 200}

## Все уровни дешевле таблиц выше на столько (0.7 = на 30% меньше опыта на уровень).
const LEVEL_XP_MULT := 0.7
## Опыт за пройденную ивент-комнату (сундук, лавка, медсестра, статуя).
const XP_EVENT_ROOM := 10

static func xp_to_next_level(level: int) -> int:
	var lvl := maxi(level, 1)
	var raw := 0
	if EARLY_LEVEL_XP.has(lvl):
		raw = int(EARLY_LEVEL_XP[lvl])
	else:
		var floor_no := (lvl - 1) / LEVELS_PER_FLOOR + 1
		var runs: int = RUNS_PER_LEVEL[(lvl - 1) % LEVELS_PER_FLOOR]
		raw = roundi(float(XP_PER_RUN * runs) * floor_mult(floor_no))
	return maxi(1, roundi(float(raw) * LEVEL_XP_MULT))

static func xp_for_kill(rank: String, floor_no: int) -> int:
	return roundi(float(int(XP_BY_RANK.get(rank, 10))) * floor_mult(floor_no))

# --- Улучшение карт -------------------------------------------------------------
## Каждые столько уровней отряда каждая героиня получает очко улучшения карты.
const UPGRADE_EVERY_LEVELS := 5
## Улучшенная карта: все её числа (урон, щит, лечение) × этот множитель.
const UPGRADE_MULT := 1.15
## Карта без чисел (только статусы): улучшение даёт +столько стаков (или ходов, если стаков нет).
const UPGRADE_STATUS_BONUS := 1

static func upgrade_points_for_level(level: int) -> int:
	return maxi(0, level) / UPGRADE_EVERY_LEVELS

# --- Доверие ------------------------------------------------------------------
## Очки доверия на каждый уровень отношений (за забег с героиней в отряде — TRUST_PER_RUN очков).
const TRUST_STEPS: Array[int] = [100, 200, 200, 200, 300, 300, 300, 400, 400, 400]
const TRUST_PER_RUN := 100
## Во сколько раз выросли очки доверия с 0.60.92 (раньше было 1 очко за забег) — для старых сохранений.
const TRUST_SCALE := 100

## Уровень отношений по накопленным очкам.
static func trust_level(points: int) -> int:
	var lvl := 0
	var need := 0
	for step in TRUST_STEPS:
		need += step
		if points < need:
			break
		lvl += 1
	return lvl

## Сколько очков нужно, чтобы ровно достигнуть уровня.
static func trust_points_for_level(level: int) -> int:
	var total := 0
	for i in range(clampi(level, 0, TRUST_STEPS.size())):
		total += TRUST_STEPS[i]
	return total

# --- Общие карты и статусы ---------------------------------------------------
## Удар / Щит из общей колоды: база на 1-м уровне отряда, растут по общей кривой.
## (Множитель применяется ко всем эффектам без владельца — CardEffect.scaled.)
static func party_level() -> int:
	return maxi(1, int(DungRun.party_level)) if DungRun != null else 1

## Горение: урон за стак на 1-м уровне отряда, растёт с уровнем отряда.
const BURN_PER_STACK := 5

static func burn_per_stack() -> int:
	return scale_by_level(BURN_PER_STACK, party_level())

