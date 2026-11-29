extends Panel
class_name StatsPanel
## Окно «Статистика» в меню паузы: время этой сессии и всего в сохранении, прогресс и итоги забегов
## (GameStats — счётчики в сохранении). Открывается кнопкой «Статистика» (PauseMenu.tscn).

signal back_requested

const PANEL_SIZE := Vector2(680, 960)
## Строки забегов: ключ GameStats -> подпись.
const ROWS := [
	[GameStats.RUNS, "Забегов"],
	[GameStats.RUNS_WON, "Побед над боссом этажа"],
	[GameStats.RUNS_LOST, "Поражений"],
	[GameStats.ENDLESS_RUNS, "Бесконечных забегов"],
	[GameStats.BATTLES_WON, "Выиграно боёв"],
	[GameStats.ENEMIES, "Побеждено врагов"],
	[GameStats.BOSSES, "Побеждено боссов"],
	[GameStats.CAPTURES, "Поймано героинь"],
	[GameStats.CARDS, "Разыграно карт"],
	[GameStats.TURNS, "Ходов в бою"],
	[GameStats.GOLD, "Золота добыто в забегах"],
]

var _text: RichTextLabel
var _back_btn: Button

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	custom_minimum_size = PANEL_SIZE
	size = PANEL_SIZE
	position = (Vector2(1920, 1080) - PANEL_SIZE) * 0.5
	GameUi.style_panel(self)
	var box := VBoxContainer.new()
	box.position = Vector2(40, 24)
	box.size = PANEL_SIZE - Vector2(80, 48)
	box.add_theme_constant_override("separation", 12)
	add_child(box)
	var title := Label.new()
	title.text = "Статистика"
	title.custom_minimum_size = Vector2(0, 70)
	GameUi.style_title(title, 52)
	box.add_child(title)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = false
	_text.scroll_active = true
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.add_theme_font_size_override("normal_font_size", 21)
	_text.add_theme_font_size_override("bold_font_size", 21)
	_text.add_theme_color_override("default_color", ShopUi.TEXT_COLOR)
	_text.add_theme_constant_override("table_h_separation", 24)
	_text.add_theme_constant_override("table_v_separation", 4)
	box.add_child(_text)
	_back_btn = Button.new()
	_back_btn.text = "Назад"
	_back_btn.custom_minimum_size = Vector2(0, 60)
	GameUi.style_button(_back_btn, 28)
	_back_btn.pressed.connect(func(): back_requested.emit())
	box.add_child(_back_btn)

## Пересчитать (вызывать при каждом открытии).
func refresh() -> void:
	var session := float(Time.get_ticks_msec()) / 1000.0
	var in_save := SaveManager_.play_time if SaveManager_ != null else 0.0
	var t := "[table=2]"
	t += _section("Время")
	t += _rows([
		["Эта сессия", GameStats.format_time(session)],
		["Всего в этом сохранении", GameStats.format_time(in_save)],
	])
	t += _section("Прогресс")
	var prog: Array = []
	prog.append(["Уровень отряда", str(int(DungRun.party_level)) if DungRun != null else "1"])
	prog.append(["День", str(DayCycle.day_number())])
	prog.append(["Персонажей", str(UnitRoster_.unlocked_unit_ids.size()) if UnitRoster_ != null else "1"])
	var best: Dictionary = DungRun.endless_best if DungRun != null else {}
	if not best.is_empty():
		prog.append(["Рекорд бесконечного забега", "комната %d" % int(best.get("room", 0))])
	t += _rows(prog)
	t += _section("Забеги")
	var rows: Array = []
	for r in ROWS:
		rows.append([String(r[1]), str(GameStats.value(String(r[0])))])
	t += _rows(rows)
	_text.text = t + "[/table]"

## Заголовок раздела — строкой таблицы (одна общая таблица, чтобы числа стояли ровно).
func _section(title: String) -> String:
	return "[cell][b][color=#%s]%s[/color][/b][/cell][cell] [/cell]" % [ShopUi.TITLE_COLOR.to_html(false), title]

func _rows(rows: Array) -> String:
	var t := ""
	for r in rows:
		t += "[cell]   %s[/cell][cell][b]%s[/b][/cell]" % [String(r[0]), String(r[1])]
	return t

func focus_default() -> void:
	if _back_btn != null:
		_back_btn.grab_focus()
