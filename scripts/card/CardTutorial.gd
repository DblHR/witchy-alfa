class_name CardTutorial
extends Control
## Пролог. Переходы между этапами зависят от действий игрока.
## Обычные карты и ульта используют боевые эффекты и стоимость из ресурсов.

## Выставляет пролог перед переходом в бой; бой проверяет и сбрасывает.
static var requested := false

const INTRO_DIALOGUE := "tutorial_intro"
const SLIME_PORTRAIT := "res://assets/enemies/slimes/slime_blue.png"   ## шлёпыш — синий
const ENEMY_ID := "shlep"
# Максимум до ульты — 103 урона. С ультой даже при раннем касании — от 158.
const ENEMY_HP := 135
const AMBUSH_DIALOGUE := "tutorial_ambush"
const PLAY_RECT := Rect2(706, 386, 508, 292)
const SPELLS := ["witch_spark", "witch_fan", "witch_rain"]
## Флаг для хаба: после обучения показать диалог Рикки.
const RIKKA_FLAG := "pending_tutorial_rikka"
const RIKKA_DIALOGUE := "tutorial_rikka_after"

enum Step { WAIT, HAND, FILLERS, END_FIRST, COST, ENERGY, SPELLS, END_SECOND, LAST_HAND, ULT }

const TIPS := {
	Step.HAND: "Это твоя рука. Здесь карты, которые можно разыграть в этот ход.",
	Step.FILLERS: "Перетащи все три карты в подсвеченную область в центре экрана. Щит защитит Ведьмочку.",
	Step.END_FIRST: "Все карты сыграны. Нажми «Завершить ход», чтобы увидеть ответ слизня.",
	Step.COST: "А вот и заклинания Ведьмочки! Число в левом верхнем углу показывает, сколько энергии стоит карта.",
	Step.ENERGY: "В начале хода энергия восстанавливается. Сейчас у тебя 3 единицы, а на все три карты нужно 4.",
	Step.SPELLS: "Разыграй две карты. Поцелуй и танец поджигают слизня, а касание усиливает горение.",
	Step.END_SECOND: "На последнюю карту не хватает энергии. Заверши ход — она уйдёт в сброс.",
	Step.LAST_HAND: "На этот ход у тебя 5 энергии. Разыграй все четыре заклинания!",
	Step.ULT: "Карты Ведьмочки зарядили её ульту! Нажми на портрет слева. Для ульты энергия не нужна."
}

static func cards_for_turn(turn: int, witch: Unit) -> Array[CardInstance]:
	if turn == 1:
		return CardLibrary.filler_cards(2, 1)
	var cards: Array[CardInstance] = []
	for id in SPELLS:
		cards.append(CardLibrary.card_by_id(id, witch))
	# На втором ходу хватает энергии на любые две карты из трёх.
	# На третьем ещё четыре карты (1 + 1 + 2 + 1) доводят заряд до шести.
	if turn == 3:
		cards.append(CardLibrary.card_by_id("witch_spark", witch))
	return cards

const DIM := Color(0.02, 0.0, 0.05, 0.62)
const HOLE_PAD := 14.0
const MAX_HOLES := 4

const HOLES_SHADER := "shader_type canvas_item;
uniform vec4 dim_color : source_color = vec4(0.0, 0.0, 0.0, 0.6);
uniform vec2 frame_size = vec2(1920.0, 1080.0);
uniform int hole_count = 0;
uniform vec4 holes[4];
uniform float radius = 18.0;
uniform float pulse = 0.0;

float box(vec2 p, vec4 r) {
	vec2 c = r.xy + r.zw * 0.5;
	vec2 q = abs(p - c) - r.zw * 0.5 + vec2(radius);
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

void fragment() {
	vec2 p = UV * frame_size;
	float d = 1e6;
	for (int i = 0; i < 4; i++) {
		if (i < hole_count) {
			d = min(d, box(p, holes[i]));
		}
	}
	float outside = smoothstep(-1.5, 1.5, d);
	vec4 col = vec4(dim_color.rgb, dim_color.a * outside);
	float ring = (1.0 - smoothstep(0.0, 3.0, abs(d - 2.0))) * (0.55 + 0.45 * pulse);
	col = mix(col, vec4(1.0, 0.86, 0.45, 1.0), ring);
	COLOR = col;
}
"

signal finished

var battle: CardBattle
var _step := Step.WAIT
var _dim: ColorRect
var _mat: ShaderMaterial
var _panel: PanelContainer
var _label: Label
var _next: Button
var _back: Button
var _pulse_tween: Tween
var _fade: Tween
var _done := false
var _free_play := false

func setup(p_battle: CardBattle) -> void:
	battle = p_battle
	name = "CardTutorial"
	position = Vector2.ZERO
	size = Vector2(1920, 1080)
	mouse_filter = Control.MOUSE_FILTER_STOP

	_dim = ColorRect.new()
	_dim.position = Vector2.ZERO
	_dim.size = size
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = HOLES_SHADER
	_mat.shader = sh
	_mat.set_shader_parameter("dim_color", DIM)
	_mat.set_shader_parameter("frame_size", size)
	_dim.material = _mat
	add_child(_dim)

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.04, 0.12, 0.95)
	sb.border_color = RunUiKit.GOLD
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(18)
	sb.content_margin_left = 30
	sb.content_margin_right = 30
	sb.content_margin_top = 22
	sb.content_margin_bottom = 22
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 12
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	_panel.add_child(box)
	_label = Label.new()
	_label.custom_minimum_size = Vector2(620, 0)
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_font_size_override("font_size", 30)
	_label.add_theme_color_override("font_color", Color(1, 0.97, 1))
	box.add_child(_label)
	# «◂ Назад» слева, «Далее ▸» справа: случайно пролистанную подсказку можно вернуть.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	_back = RunUiKit.make_button("◂  Назад", Vector2(170, 54), 24)
	_back.pressed.connect(_go_back)
	row.add_child(_back)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_next = RunUiKit.make_button("Далее  ▸", Vector2(200, 54), 26)
	_next.pressed.connect(_advance)
	row.add_child(_next)

	_pulse_tween = create_tween().set_loops()
	_pulse_tween.tween_method(_set_pulse, 0.0, 1.0, 0.6).set_trans(Tween.TRANS_SINE)
	_pulse_tween.tween_method(_set_pulse, 1.0, 0.0, 0.6).set_trans(Tween.TRANS_SINE)
	visible = false

## Вступление (ведьмочка замечает слизня), затем подсказки.
func begin() -> void:
	var lines := _intro_lines()
	if not lines.is_empty() and DialogueManager_ != null:
		DialogueManager_.show_sequence(lines)
		await get_tree().process_frame
		while DialogueManager_.is_showing():
			await get_tree().create_timer(0.1).timeout
	if _done:
		return
	_show_step(Step.HAND)

## Реплики вступления из tutorial.json; у слизня нет карточки персонажа — берём его спрайт.
func _intro_lines() -> Array:
	if StoryDialogueDB_ == null:
		return []
	var d := StoryDialogueDB_.get_dialogue(INTRO_DIALOGUE)
	if d.is_empty():
		return []
	var lines := StoryDialogueDB_.resolve_lines(d)
	var slime_tex := load(SLIME_PORTRAIT) as Texture2D
	for line in lines:
		for c in line.get("characters", []):
			if c is Dictionary and String(c.get("id", "")) == "slime":
				c["portrait"] = slime_tex
				c["name"] = "Слизень"
	return lines

func _gui_input(event: InputEvent) -> void:
	# Клик по затемнению тоже листает подсказки (но не в свободной игре).
	if not _free_play and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		_advance()

func _advance() -> void:
	match _step:
		Step.HAND: _show_step(Step.FILLERS)
		Step.COST: _show_step(Step.ENERGY)
		Step.ENERGY: _show_step(Step.SPELLS)

func _go_back() -> void:
	if _step == Step.ENERGY:
		_show_step(Step.COST)

func can_play_cards() -> bool:
	return not _done and _step in [Step.FILLERS, Step.SPELLS, Step.LAST_HAND]

func can_end_turn() -> bool:
	return not _done and _step in [Step.END_FIRST, Step.END_SECOND]

func can_ult() -> bool:
	return not _done and _step == Step.ULT

func start_turn(turn: int) -> void:
	match turn:
		1: await begin()
		2: _show_step(Step.COST)
		3: _show_step(Step.LAST_HAND)

func card_played() -> void:
	var remaining := battle.tutorial_hand_views().size()
	match _step:
		Step.FILLERS:
			if remaining == 0:
				_show_step(Step.END_FIRST)
		Step.SPELLS:
			if remaining == 1:
				_show_step(Step.END_SECOND)
		Step.LAST_HAND:
			if remaining == 0:
				_show_step(Step.ULT)

func _show_step(step: Step) -> void:
	if _done:
		return
	_step = step
	visible = true
	_free_play = can_play_cards() or can_end_turn() or can_ult()
	mouse_filter = Control.MOUSE_FILTER_IGNORE if _free_play else Control.MOUSE_FILTER_STOP
	_mat.set_shader_parameter("dim_color", Color(DIM, 0.0) if _free_play else DIM)
	battle.end_turn_button.disabled = not can_end_turn()
	_next.visible = not _free_play
	_back.visible = step == Step.ENERGY
	_panel.mouse_filter = mouse_filter
	_label.text = TIPS[step]
	var center := Vector2(960, 242) if _free_play else Vector2(960, 520)
	if can_ult():
		center = Vector2(545, 340)
	_set_holes(_target_rects())
	_place_panel(center)
	if _fade != null:
		_fade.kill()
	_panel.modulate.a = 0.0
	_fade = create_tween()
	_fade.tween_property(_panel, "modulate:a", 1.0, 0.16)

func _place_panel(center: Vector2) -> void:
	_panel.reset_size()
	var sz := _panel.get_combined_minimum_size()
	_panel.size = sz
	_panel.position = (center - sz * 0.5).clamp(Vector2(16, 16), size - sz - Vector2(16, 16))

## Прямоугольники подсветки (координаты экрана 1920×1080).
func _target_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	match _step:
		Step.HAND:
			out.append(_hand_rect())
		Step.FILLERS, Step.SPELLS:
			out.append(PLAY_RECT)
		Step.COST:
			for v in battle.tutorial_hand_views():
				out.append(v.cost_badge_rect())
		Step.ENERGY, Step.LAST_HAND:
			out.append(battle.energy_orb.get_global_rect())
		Step.END_FIRST, Step.END_SECOND:
			out.append(battle.end_turn_button.get_global_rect())
		Step.ULT:
			out.append_array(battle.tutorial_ult_rects())
	return out

func _hand_rect() -> Rect2:
	var r := Rect2()
	var first := true
	for v in battle.tutorial_hand_views():
		var vr := v.get_global_rect()
		r = vr if first else r.merge(vr)
		first = false
	return r

func _set_holes(rects: Array[Rect2]) -> void:
	var arr := PackedVector4Array()
	for r in rects:
		if arr.size() >= MAX_HOLES or r.size == Vector2.ZERO:
			continue
		var g := r.grow(HOLE_PAD)
		var lp := g.position - global_position
		arr.append(Vector4(lp.x, lp.y, g.size.x, g.size.y))
	var count := arr.size()
	while arr.size() < MAX_HOLES:
		arr.append(Vector4.ZERO)
	_mat.set_shader_parameter("holes", arr)
	_mat.set_shader_parameter("hole_count", count)

func _set_pulse(v: float) -> void:
	_mat.set_shader_parameter("pulse", v)

func wait_for_animation() -> void:
	_step = Step.WAIT
	battle.end_turn_button.disabled = true
	visible = false
	_set_holes([])

## Слизни победили (или игрок пропустил обучение): в хаб, там Рикка.
func finish(fade: bool = true) -> void:
	if _done:
		return
	_done = true
	if DialogueManager_ != null and DialogueManager_.is_showing():
		DialogueManager_.hide_overlay()
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.visible = false
	_set_holes([])
	if fade:
		await get_tree().create_timer(0.8).timeout
		var tw := create_tween()
		tw.tween_method(func(a: float) -> void: _mat.set_shader_parameter("dim_color", Color(0, 0, 0, a)), 0.0, 1.0, 0.7)
		await tw.finished
	mark_done()
	finished.emit()
	SceneRouter_.go_to_hub()

static func mark_done() -> void:
	if StoryState_ != null:
		StoryState_.tutorial_battle_pending = false
		StoryState_.tutorial_battle_completed = true
		StoryState_.set_flag(RIKKA_FLAG, true)
		StoryState_.changed.emit()
	if SaveManager_ != null:
		SaveManager_.save_game()
