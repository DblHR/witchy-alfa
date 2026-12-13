extends CanvasLayer

signal resume_requested
signal main_menu_requested
signal quit_requested

@onready var panel: Control = $Panel
@onready var background: Control = $BackGround
@onready var resume_btn: Button = $Panel/VBoxContainer/Resume
@onready var settings_btn: Button = $Panel/VBoxContainer/Settings
@onready var stats_btn: Button = get_node_or_null("Panel/VBoxContainer/Stats")
@onready var main_menu_btn: Button = $Panel/VBoxContainer/MainMenu
@onready var save_btn: Button = $Panel/VBoxContainer/Save
@onready var quit_btn: Button = $Panel/VBoxContainer/Quit

## Окно настроек создаётся кодом (ui/SettingsPanel.gd) и открывается поверх паузы вместо панели.
var _settings: SettingsPanel
## Окно «Статистика» (ui/StatsPanel.gd) — так же, поверх паузы вместо панели.
var _stats: StatsPanel
var _surrender := Button.new()
var _question := Panel.new()
var _cancel := Button.new()
var _confirm := Button.new()

func _ready() -> void:
	# Menu must work while the game is paused.
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	# When hidden, it must NOT block clicks.
	if background != null:
		background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_surrender()
	_apply_style()

	# Connect buttons in code (avoids relying on editor connections).
	if resume_btn != null:
		resume_btn.pressed.connect(func(): resume_requested.emit())
	if settings_btn != null:
		settings_btn.pressed.connect(open_settings)
	if stats_btn != null:
		stats_btn.pressed.connect(open_stats)
	if main_menu_btn != null:
		main_menu_btn.pressed.connect(func(): main_menu_requested.emit())
	if save_btn != null:
		save_btn.pressed.connect(_on_save_pressed)
	if quit_btn != null:
		quit_btn.pressed.connect(func(): quit_requested.emit())

	_settings = SettingsPanel.new()
	_settings.visible = false
	_settings.back_requested.connect(close_settings)
	add_child(_settings)
	_stats = StatsPanel.new()
	_stats.visible = false
	_stats.back_requested.connect(close_stats)
	add_child(_stats)

	visible = false

## Вид как у остальных окон игры (GameUi): кремовая панель, розовый заголовок, сливовые кнопки.
func _apply_style() -> void:
	GameUi.style_panel(panel)
	var title := get_node_or_null("Panel/MenuLabel") as Label
	if title != null:
		GameUi.style_title(title, 60)
	var box := get_node_or_null("Panel/VBoxContainer") as VBoxContainer
	if box != null:
		box.add_theme_constant_override("separation", 14)
		for b in box.get_children():
			if b is Button:
				GameUi.style_button(b as Button, 30)

## «Сохранить» (раньше была в инвентаре). Сохранять нечего (главное меню без загруженной игры) — кнопка серая.
func _on_save_pressed() -> void:
	if SaveManager_ == null:
		return
	SaveManager_.save_game()
	save_btn.text = "Сохранено ✓"
	save_btn.disabled = true
	await get_tree().create_timer(1.2, true, false, true).timeout
	if is_instance_valid(save_btn):
		save_btn.text = "Сохранить"
		save_btn.disabled = false

func _build_surrender() -> void:
	_surrender.name = "Surrender"
	_surrender.text = "Сдаться"
	_surrender.custom_minimum_size.y = 66
	var box := main_menu_btn.get_parent()
	box.add_child(_surrender)
	box.move_child(_surrender, main_menu_btn.get_index())
	_surrender.pressed.connect(func():
		panel.hide()
		_question.show()
		_cancel.grab_focus())

	add_child(_question)
	_question.hide()
	_question.size = Vector2(740, 360)
	_question.position = Vector2(590, 360)
	GameUi.style_panel(_question)
	var title := Label.new()
	title.text = "Сдаться?"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size = Vector2(740, 88)
	title.position.y = 14
	GameUi.style_title(title, 48)
	_question.add_child(title)
	var info := Label.new()
	info.text = "Вы вернётесь домой и потеряете все награды и прогресс этого забега. Еда, зелья и другие потраченные расходники вернутся в инвентарь."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	info.size = Vector2(640, 136)
	info.position = Vector2(50, 100)
	GameUi.style_text(info, 26)
	_question.add_child(info)
	_confirm.text = "Подтвердить"
	_cancel.text = "Отмена"
	for button in [_confirm, _cancel]:
		button.position = Vector2(55 if button == _confirm else 380, 254)
		button.size = Vector2(305, 68)
		GameUi.style_button(button, 28)
		_question.add_child(button)
	_cancel.pressed.connect(cancel_surrender)
	_confirm.pressed.connect(func():
		var battle := get_tree().current_scene
		if battle != null and battle.has_method("can_surrender") and battle.can_surrender():
			resume_requested.emit()
			battle.surrender()
		else:
			cancel_surrender())

func cancel_surrender() -> bool:
	if not _question.visible:
		return false
	_question.hide()
	panel.show()
	_surrender.grab_focus()
	return true

func open() -> void:
	var battle := get_tree().current_scene
	_surrender.visible = battle != null and battle.has_method("can_surrender") and battle.can_surrender()
	panel.size.y = 720 if _surrender.visible else 640
	panel.position.y = (1080 - panel.size.y) * 0.5
	visible = true
	if save_btn != null:
		save_btn.text = "Сохранить"
		save_btn.disabled = false
	close_settings()
	if background != null:
		background.mouse_filter = Control.MOUSE_FILTER_STOP
	if resume_btn != null:
		resume_btn.focus_mode = Control.FOCUS_ALL
		resume_btn.grab_focus()

func close() -> void:
	_question.hide()
	visible = false
	if _settings != null:
		_settings.visible = false
	if _stats != null:
		_stats.visible = false
	if background != null:
		background.mouse_filter = Control.MOUSE_FILTER_IGNORE

func is_settings_open() -> bool:
	return (_settings != null and _settings.visible) or (_stats != null and _stats.visible)

func open_stats() -> void:
	if _stats == null:
		return
	_stats.refresh()
	_stats.visible = true
	panel.visible = false
	_stats.focus_default()

func close_stats() -> void:
	if _stats != null:
		_stats.visible = false
	if panel != null:
		panel.visible = true
		if visible and stats_btn != null:
			stats_btn.grab_focus()

func open_settings() -> void:
	if _settings == null:
		return
	_settings.refresh()
	_settings.visible = true
	panel.visible = false
	_settings.focus_default()

func close_settings() -> void:
	if _stats != null:
		_stats.visible = false
	if _settings != null:
		_settings.visible = false
	if panel != null:
		panel.visible = true
		if visible and settings_btn != null:
			settings_btn.grab_focus()
