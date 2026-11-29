extends CanvasLayer
class_name AttentionScreen
## Предупреждение при первом запуске (assets/backgrounds/menu/attention.png) — поверх главного меню.
## Внизу переключатель «Режим для людей с боязнью женщин» (WomenWarning_, он же в настройках).
## Кликом не пропустить: кнопка «Далее» появляется через NEXT_DELAY секунд. Показывается один раз
## (WomenWarning.attention_seen).

signal finished

const NEXT_DELAY := 3.0
const SCENE := "res://scenes/ui/AttentionScreen.tscn"

@onready var mode_check: Button = $Root/ModeRow/ModeCheck
@onready var next_button: Button = $Root/NextButton

## Нужно ли показать (ещё не видели).
static func needed() -> bool:
	return not WomenWarning.attention_seen()

func _ready() -> void:
	$Root.mouse_filter = Control.MOUSE_FILTER_STOP   ## клики мимо ничего не делают
	EscClose.register_modal($Root)
	GameUi.style_checkbox(mode_check, 46)
	mode_check.set_pressed_no_signal(WomenWarning_.is_on())
	mode_check.text = "✓" if mode_check.button_pressed else ""
	mode_check.toggled.connect(func(on: bool) -> void: WomenWarning_.set_on(on))
	GameUi.style_button(next_button, 34)
	next_button.visible = false
	next_button.pressed.connect(_on_next)
	get_tree().create_timer(NEXT_DELAY).timeout.connect(func() -> void:
		if not is_instance_valid(next_button):
			return
		next_button.modulate.a = 0.0
		next_button.visible = true
		create_tween().tween_property(next_button, "modulate:a", 1.0, 0.4)
		next_button.grab_focus()
	)

func _on_next() -> void:
	WomenWarning.mark_attention_seen()
	finished.emit()
	queue_free()
