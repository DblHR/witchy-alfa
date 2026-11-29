extends Panel
class_name SettingsPanel

## Окно «Настройки» в меню паузы:
##  - главный герой для диалогов и катсцен (StoryState_.main_hero, хранится в сохранении);
##    воин выбирается, только когда он уже есть в ростере;
##  - частота реплик в бою и между комнатами (GameSettings, общая для всех сохранений);
##  - громкость: общая и музыки, у каждой галочка «звук есть» (Music_ / MusicPlayer, хранится в GameSettings);
##  - «Режим для людей с боязнью женщин» (WomenWarning_);
##  - экран: окно / полный экран (ещё F11 или Alt+Enter) и размер окна (тоже GameSettings).

signal back_requested

const PANEL_SIZE := Vector2(600, 860)
const VOLUME_STEP := 5
const SELECTED_COLOR := Color(1.0, 0.62, 0.86)
const HERO_LABELS := {"witch": "Ведьмочка", "warrior": "Воин"}

var _hero_buttons: Dictionary = {}
var _hint: Label
var _back_btn: Button
var _banter_slider: HSlider
var _banter_caption: Label
var _screen_buttons: Dictionary = {}   ## false -> «Окно», true -> «Полный экран»
var _size_label: Label
var _volume_sliders: Dictionary = {}   ## "master" / "music" -> HSlider
var _volume_labels: Dictionary = {}
var _volume_checks: Dictionary = {}    ## "master" / "music" -> Button-галочка
var _women_check: Button               ## «Режим для людей с боязнью женщин» (WomenWarning_)
var _size_prev: Button
var _size_next: Button

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	custom_minimum_size = PANEL_SIZE
	size = PANEL_SIZE
	position = (Vector2(1920, 1080) - PANEL_SIZE) * 0.5
	GameUi.style_panel(self)
	_build()
	refresh()

func _build() -> void:
	var box := VBoxContainer.new()
	box.position = Vector2(40, 24)
	box.size = PANEL_SIZE - Vector2(80, 48)
	box.add_theme_constant_override("separation", 14)
	add_child(box)

	var title := Label.new()
	title.text = "Настройки"
	title.custom_minimum_size = Vector2(0, 70)
	GameUi.style_title(title, 52)
	box.add_child(title)

	var caption := Label.new()
	caption.text = "Главный герой в диалогах и катсценах"
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	GameUi.style_text(caption, 24)
	box.add_child(caption)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	var group := ButtonGroup.new()
	for hero_id in HERO_LABELS.keys():
		var b := Button.new()
		b.text = String(HERO_LABELS[hero_id])
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = Vector2(200, 56)
		GameUi.style_toggle(b, 26)
		b.pressed.connect(_on_hero_pressed.bind(String(hero_id)))
		row.add_child(b)
		_hero_buttons[hero_id] = b

	_hint = Label.new()
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	GameUi.style_text(_hint, 19, 0.7)
	_hint.custom_minimum_size = Vector2(PANEL_SIZE.x - 80, 56)
	box.add_child(_hint)

	box.add_child(GameUi.separator())
	_banter_caption = Label.new()
	_banter_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	GameUi.style_text(_banter_caption, 24)
	box.add_child(_banter_caption)
	_banter_slider = HSlider.new()
	_banter_slider.min_value = GameSettings.BANTER_MIN
	_banter_slider.max_value = GameSettings.BANTER_MAX
	_banter_slider.step = GameSettings.BANTER_STEP
	_banter_slider.custom_minimum_size = Vector2(PANEL_SIZE.x - 80, 32)
	GameUi.style_slider(_banter_slider)
	_banter_slider.value_changed.connect(func(v: float) -> void:
		GameSettings.set_banter_percent(int(v))
		_refresh_banter_caption()
	)
	box.add_child(_banter_slider)

	box.add_child(GameUi.separator())
	for key in ["master", "music"]:
		var vrow := HBoxContainer.new()
		vrow.add_theme_constant_override("separation", 14)
		box.add_child(vrow)
		var vc := Button.new()
		GameUi.style_checkbox(vc)
		vc.toggled.connect(_on_volume_toggled.bind(key))
		vrow.add_child(vc)
		_volume_checks[key] = vc
		var vl := Label.new()
		vl.custom_minimum_size = Vector2(290, 40)
		vl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		GameUi.style_text(vl, 24)
		vrow.add_child(vl)
		var vs := HSlider.new()
		vs.min_value = 0
		vs.max_value = 100
		vs.step = VOLUME_STEP
		vs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		vs.custom_minimum_size = Vector2(0, 32)
		GameUi.style_slider(vs)
		vs.value_changed.connect(_on_volume_changed.bind(key))
		vrow.add_child(vs)
		_volume_sliders[key] = vs
		_volume_labels[key] = vl

	var wrow := HBoxContainer.new()
	wrow.add_theme_constant_override("separation", 14)
	box.add_child(wrow)
	_women_check = Button.new()
	GameUi.style_checkbox(_women_check)
	_women_check.toggled.connect(func(on: bool) -> void:
		var ww := get_node_or_null("/root/WomenWarning_")
		if ww != null:
			ww.call("set_on", on)
	)
	wrow.add_child(_women_check)
	var wl := Label.new()
	wl.text = "Режим для людей с боязнью женщин"
	wl.custom_minimum_size = Vector2(0, 40)
	wl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	GameUi.style_text(wl, 24)
	wrow.add_child(wl)

	box.add_child(GameUi.separator())
	var screen_row := HBoxContainer.new()
	screen_row.alignment = BoxContainer.ALIGNMENT_CENTER
	screen_row.add_theme_constant_override("separation", 16)
	box.add_child(screen_row)
	var screen_group := ButtonGroup.new()
	for full in [false, true]:
		var sb := Button.new()
		sb.toggle_mode = true
		sb.button_group = screen_group
		sb.custom_minimum_size = Vector2(230, 56)
		GameUi.style_toggle(sb, 24)
		sb.pressed.connect(func() -> void:
			GameSettings.set_fullscreen(full)
			refresh()
		)
		screen_row.add_child(sb)
		_screen_buttons[full] = sb

	var size_row := HBoxContainer.new()
	size_row.alignment = BoxContainer.ALIGNMENT_CENTER
	size_row.add_theme_constant_override("separation", 12)
	box.add_child(size_row)
	_size_prev = Button.new()
	_size_prev.text = "◀"
	_size_prev.custom_minimum_size = Vector2(56, 50)
	GameUi.style_button(_size_prev, 24)
	_size_prev.pressed.connect(_step_window_size.bind(-1))
	size_row.add_child(_size_prev)
	_size_label = Label.new()
	_size_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_size_label.custom_minimum_size = Vector2(300, 50)
	_size_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	GameUi.style_text(_size_label, 24)
	size_row.add_child(_size_label)
	_size_next = Button.new()
	_size_next.text = "▶"
	_size_next.custom_minimum_size = Vector2(56, 50)
	GameUi.style_button(_size_next, 24)
	_size_next.pressed.connect(_step_window_size.bind(1))
	size_row.add_child(_size_next)

	_back_btn = Button.new()
	_back_btn.text = "Назад"
	_back_btn.custom_minimum_size = Vector2(0, 60)
	GameUi.style_button(_back_btn, 28)
	_back_btn.pressed.connect(func(): back_requested.emit())
	box.add_child(_back_btn)

## Подтягивает текущий выбор героя из StoryState (вызывать при каждом открытии).
func refresh() -> void:
	var has_warrior := UnitRoster_ != null and UnitRoster_.has_unit("warrior")
	var current := "witch"
	if StoryState_ != null:
		current = String(StoryState_.get_main_hero())
	for hero_id in _hero_buttons.keys():
		var b: Button = _hero_buttons[hero_id]
		var selected: bool = hero_id == current
		b.set_pressed_no_signal(selected)
		b.disabled = hero_id == "warrior" and not has_warrior
		# Выбранный герой — с галочкой и розовой кнопкой (GameUi.style_toggle).
		b.text = ("✓ " if selected else "") + String(HERO_LABELS[hero_id])
	if has_warrior:
		_hint.text = "Влияет на то, чьё имя и портрет будут в диалогах отношений и с НПС."
	else:
		_hint.text = "Выбор откроется, когда к вам присоединится Воин."
	_banter_slider.set_value_no_signal(GameSettings.banter_percent())
	_refresh_banter_caption()
	_refresh_volume()
	var ww := get_node_or_null("/root/WomenWarning_")
	var w_on := ww != null and bool(ww.call("is_on"))
	_women_check.set_pressed_no_signal(w_on)
	_women_check.text = "✓" if w_on else ""
	_refresh_screen()

func _music() -> Node:
	return get_node_or_null("/root/Music_")

func _refresh_volume() -> void:
	var m := _music()
	for key in _volume_sliders.keys():
		var pct := 0
		if m != null:
			pct = int(m.call("master_volume" if key == "master" else "music_volume"))
		var on := m != null and bool(m.call("master_on" if key == "master" else "music_on"))
		var check: Button = _volume_checks[key]
		check.set_pressed_no_signal(on)
		check.text = "✓" if on else ""
		(_volume_sliders[key] as HSlider).set_value_no_signal(pct)
		(_volume_labels[key] as Label).text = "%s: %d%%" % ["Общая громкость" if key == "master" else "Музыка", pct]
		(_volume_labels[key] as Label).modulate.a = 1.0 if on else 0.45
		(_volume_sliders[key] as HSlider).modulate.a = 1.0 if on else 0.45
		(_volume_sliders[key] as HSlider).editable = m != null

## Галочка снята — звука нет (громкость ползунка остаётся), поставлена — снова есть.
func _on_volume_toggled(on: bool, key: String) -> void:
	var m := _music()
	if m == null:
		return
	m.call("set_master_on" if key == "master" else "set_music_on", on)
	_refresh_volume()

func _on_volume_changed(v: float, key: String) -> void:
	var m := _music()
	if m == null:
		return
	m.call("set_master_volume" if key == "master" else "set_music_volume", int(v))
	_refresh_volume()

func _refresh_screen() -> void:
	var full := GameSettings.is_fullscreen()
	for k in _screen_buttons.keys():
		var b: Button = _screen_buttons[k]
		var on: bool = k == full
		b.set_pressed_no_signal(on)
		b.text = ("✓ " if on else "") + ("Полный экран" if k else "Окно")
	var sz := GameSettings.current_window_size()
	_size_label.text = "Окно: %d × %d" % [sz.x, sz.y]
	_size_label.modulate.a = 0.45 if full else 1.0
	_size_prev.disabled = full
	_size_next.disabled = full

## Следующий / предыдущий размер окна из тех, что помещаются на экран.
func _step_window_size(dir: int) -> void:
	var sizes := GameSettings.available_window_sizes()
	var cur := GameSettings.current_window_size()
	var idx := -1
	for i in range(sizes.size()):
		if sizes[i] == cur:
			idx = i
	if idx < 0:
		# Окно растянули мышкой — ближайший размер в нужную сторону.
		idx = 0
		for i in range(sizes.size()):
			if sizes[i].x <= cur.x:
				idx = i
		if dir < 0 and sizes[idx].x < cur.x:
			dir = 0
	idx = clampi(idx + dir, 0, sizes.size() - 1)
	GameSettings.set_window_size(sizes[idx])
	refresh()

func _refresh_banter_caption() -> void:
	var p := GameSettings.banter_percent()
	var word := "молчат" if p == 0 else ("редко" if p < 100 else ("обычно" if p == 100 else "часто"))
	_banter_caption.text = "Реплики героев в бою: %d%% (%s)" % [p, word]

func focus_default() -> void:
	if _back_btn != null:
		_back_btn.grab_focus()

func _on_hero_pressed(hero_id: String) -> void:
	if StoryState_ != null:
		StoryState_.set_main_hero(hero_id)
	refresh()
