extends RefCounted
class_name GameStats
## Общая статистика сохранения для окна «Статистика» в паузе (ui/StatsPanel.gd).
## Хранится в счётчиках StoryState с приставкой "stat_" — значит, в сохранении. Считается с step118:
## в старых сохранениях до этого — нули.

const PREFIX := "stat_"
## Ключи: что считаем (добавлять — здесь и в StatsPanel.ROWS).
const RUNS := "runs"                 ## забегов начато (без обучения)
const RUNS_WON := "runs_won"         ## забегов с победой над боссом
const RUNS_LOST := "runs_lost"       ## забегов, где отряд погиб
const ENDLESS_RUNS := "endless_runs" ## бесконечных забегов
const BATTLES_WON := "battles_won"   ## выигранных боёв (комнат)
const ENEMIES := "enemies"           ## побеждённых врагов
const BOSSES := "bosses"             ## побеждённых боссов
const CAPTURES := "captures"         ## пойманных героинь (и копий)
const CARDS := "cards"               ## разыгранных карт
const TURNS := "turns"               ## ходов в бою
const GOLD := "gold"                 ## золота заработано в забегах (за вычетом потраченного там же)

static func add(key: String, amount: int = 1) -> void:
	if StoryState_ != null and amount != 0:
		StoryState_.add_counter(PREFIX + key, amount)

static func value(key: String) -> int:
	return StoryState_.get_counter(PREFIX + key) if StoryState_ != null else 0

## Время «2 ч 05 мин» / «15 мин» / «40 сек».
static func format_time(seconds: float) -> String:
	if seconds < 60.0:
		return "%d сек" % floori(seconds)
	return SaveManager.format_play_time(seconds)
