extends Node
## Подсказки tooltip_text у кнопок и прочих элементов — плашкой HoverTips (как у карт и статусов),
## а не встроенным окошком Godot. Встроенное окошко ловило курсор: задел его мышкой — и нажатие
## на кнопку сбрасывалось. Плашка HoverTips мышь не ловит. Встроенные подсказки выключены
## (project.godot: gui/timers/tooltip_delay_sec — очень большая задержка).
## Автозагрузка Tooltips_.

var _owner: Control
var _text := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _process(_delta: float) -> void:
	var c := get_viewport().gui_get_hovered_control()
	var tip := ""
	if c != null and c.is_visible_in_tree() and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		tip = c.get_tooltip(c.get_local_mouse_position())
	if tip.strip_edges() == "":
		if _owner != null:
			HoverTips.hide_tips(_owner)
			_owner = null
			_text = ""
		return
	if c == _owner and tip == _text and HoverTips.is_shown_for(c):
		return
	_owner = c
	_text = tip
	var target := c
	HoverTips.show_tips(c, func() -> Rect2: return _screen_rect(target), [HoverTips.box("", tip.replace("[", "[lb]"))])

## Прямоугольник элемента на экране (с учётом слоя и камеры).
static func _screen_rect(c: Control) -> Rect2:
	if c == null or not is_instance_valid(c):
		return Rect2()
	var xf := c.get_global_transform_with_canvas()
	return Rect2(xf.origin, c.size * xf.get_scale())
