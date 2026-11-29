extends Control
class_name RunModePopup
## Выбор забега на подготовке (Setup), когда открыт бесконечный забег (EndlessRun.is_unlocked):
## «Обычный забег» / «Бесконечный забег», под ним — рекорд. Esc или «Назад» — отмена.

signal chosen(mode: String)   ## "normal" / "endless" / "" — отмена

const PANEL_SIZE := Vector2(640, 520)

var _panel: Panel

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = GameUi.DIM_COLOR
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_pick("")
	)
	add_child(dim)
	_panel = Panel.new()
	_panel.size = PANEL_SIZE
	_panel.position = (Vector2(1920, 1080) - PANEL_SIZE) * 0.5
	GameUi.style_panel(_panel)
	add_child(_panel)
	var box := VBoxContainer.new()
	box.position = Vector2(40, 28)
	box.size = PANEL_SIZE - Vector2(80, 56)
	box.add_theme_constant_override("separation", 18)
	_panel.add_child(box)

	var title := Label.new()
	title.text = "Какой забег?"
	title.custom_minimum_size = Vector2(0, 70)
	GameUi.style_title(title, 50)
	box.add_child(title)

	var normal := _big_button("Обычный забег")
	normal.name = "NormalButton"
	normal.pressed.connect(_pick.bind("normal"))
	box.add_child(normal)
	var endless := _big_button("Бесконечный забег")
	endless.name = "EndlessButton"
	endless.pressed.connect(_pick.bind("endless"))
	box.add_child(endless)

	var rec := Label.new()
	rec.name = "Record"
	rec.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rec.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rec.custom_minimum_size = Vector2(PANEL_SIZE.x - 80, 70)
	GameUi.style_text(rec, 21, 0.8)
	var best: Dictionary = DungRun.endless_best if DungRun != null else {}
	rec.text = ("Рекорд: " + EndlessRun.record_text(best)) if not best.is_empty() else ""
	box.add_child(rec)

	var back := Button.new()
	back.text = "Назад"
	back.custom_minimum_size = Vector2(0, 56)
	GameUi.style_button(back, 26)
	back.pressed.connect(_pick.bind(""))
	box.add_child(back)
	EscClose.register(self, _pick.bind(""))
	normal.grab_focus.call_deferred()

func _big_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 84)
	GameUi.style_button(b, 32)
	return b

func _pick(mode: String) -> void:
	if is_queued_for_deletion():
		return
	chosen.emit(mode)
	queue_free()
