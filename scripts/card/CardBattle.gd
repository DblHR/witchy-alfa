extends Node2D
class_name CardBattle
## Карточный бой: сцена, ход боя, рука и перетаскивание карт, комнаты забега.
##
## Части вынесены в отдельные скрипты:
##   CardCombat     — ядро правил: команды, щиты, статусы, урон (без UI и без знания карт)
##   effects/       — эффекты карт (урон, щит, статусы…); карты — ресурсы CardDef в resources/cards
##   statuses/      — описания статусов (Горение, Слизи, Нажим…), реестр CardStatuses
##   passives/      — пассивки героев (подписываются на сигналы CardCombat)
##   CardDeck       — колода, рука, сброс, сгоревшие карты (данные)
##   CardSleeve     — зона рукава и её карты
##   CardUltBar     — колонка ульт и заряд
##   CardPilePopup  — окно просмотра колоды/сброса
##   CardActorFx    — подписи над актёрами, idle, прыжок, всплывающий текст
##   CardDragPortrait — портрет героини, выезжающий слева при перетаскивании её карты
##   CardUltSplash  — заставка ульты по центру экрана
##   CardRun        — генерация и состояние забега; окна забега — *Popup / EventScreen
##   enemies/       — враги: EnemyDef (ходы, фазы), EnemyMove, EnemyApi; реестр EnemyDefs
##   CardBalance    — общие числа: рост от уровня, опыт, доверие, общие карты
##
## Из общего состояния читается отряд из Setup (DungRun.party_ids / party_level /
## party_slot_count).
## Опыт и доверие копятся за забег и начисляются только в конце (победа или поражение);
## при сдаче восстанавливаем состояние до запуска забега.
## Конец забега: FarmState_.advance_day() -> хаб (товар у Рикки обновляется утром — DayCycle.advance).
## BattleActor используется как «тупой» виджет (читает только Unit/CharacterData).

const BATTLE_ACTOR_SCENE: PackedScene = preload("res://scenes/BattleActor.tscn")
const VICTORY_TEXTURE: Texture2D = preload("res://assets/story/endscreen/victory.png")
const DEFEAT_TEXTURE: Texture2D = preload("res://assets/story/endscreen/defeat.png")
const _TargetRing := preload("res://scripts/card/TargetRing.gd")
const _TargetMark := preload("res://scripts/card/TargetMark.gd")

# --- Правила прототипа (все числа тестовые) ----------------------------------
const ENERGY_PER_TURN := 3
## Значок усталости в строке посохов и еды (DayCycle: забег без сна).
const FATIGUE_KEY := "fatigue"
const FATIGUE_ICON := "res://assets/ui/battle/fatigue.png"
const HAND_SIZE := 5
## Щит держится до начала следующего хода игрока (после удара врагов).
const SHIELD_EXPIRES_ON_NEW_TURN := true

## Добыча и дары забега (тестовые).
const LOOT_GOLD_BASE := 4         ## золото с врага = 4 + номер комнаты (как в автобаттлере)
const LOOT_QUARTZ_CHANCE := 0.10  ## шанс кварца с каждого врага
const CHEST_GOLD_BASE := 12
const CHEST_GOLD_PER_ROOM := 5

# --- Раскладка ---------------------------------------------------------------
const HAND_CENTER_X := 960.0
const HAND_TOP_Y := 845.0
const HAND_GAP := 16.0
## Рука не шире этого (от левого края первой карты до правого последней): если карт много, они
## заходят друг на друга, а не на рукав и зелья. 960 ± 420 — от зелий слева до рукава справа.
const HAND_MAX_WIDTH := 840.0
## Наведение на карту в «сжатой» руке: соседи отъезжают, чтобы освободить место увеличенной карте.
const HAND_HOVER_GAP := 196.0      ## расстояние от наведённой карты до соседей (шаг без нахлёста 166)
const HAND_MIN_STEP := 26.0        ## минимальный шаг между картами при раздвигании
const HAND_UNHOVER_DELAY := 0.06   ## пауза перед «сдвинуть обратно» (переход курсора на соседнюю карту)
## Зона «вернуть в руку» (невидимая): ниже линии, слева от рукава (рукав — справа от руки).
## Карты без выбора цели играются в любой точке вне неё.
const RETURN_RECT := Rect2(330, 770, 1055, 310)
## Слотов врагов: 4 в сцене + 5-й для призывов босса.
const ENEMY_SLOTS := 5
const EXTRA_ENEMY_SLOT_POS := Vector2(1790, 700)
## В бою с боссом враги раздвигаются: босс крупный, а к нему приходят призванные.
const BOSS_SLOT_POS: Array[Vector2] = [Vector2(1060, 715), Vector2(1335, 640), Vector2(1490, 728), Vector2(1650, 632), Vector2(1800, 722)]


@onready var room_label: Label = %RoomLabel
@onready var hint_label: Label = %HintLabel
@onready var exit_button: Button = %ExitButton
## Слой кнопки «Пропустить обучение»: выше UI боя (10) и подсказок, ниже паузы (100).
const TUTORIAL_SKIP_LAYER := 60
@onready var left_world: Node2D = %LeftSlotsWorld
@onready var right_world: Node2D = %RightSlotsWorld
@onready var hud: Control = %Hud
@onready var hand_layer: Control = %HandLayer
@onready var deck_button: Button = %DeckButton
@onready var discard_button: Button = %DiscardButton
@onready var end_turn_button: TextureButton = %EndTurnButton   ## «END» (assets/ui/battle/end_turn.png)
@onready var energy_orb: EnergyOrb = %EnergyOrb   ## жёлтый кругляшок с ячейками энергии
@onready var end_overlay: Control = %EndOverlay
@onready var end_image: TextureRect = %EndImage
@onready var end_text: Label = %EndText
## «Закончить забег» (картинка assets/ui/buttons/endFightButton.png, узел EndButton в CardBattle.tscn).
@onready var end_button: TextureButton = %EndButton

var left_team: Array[Unit] = []
var right_team: Array[Unit] = []
var left_actors: Array[BattleActor] = []
var right_actors: Array[BattleActor] = []
## Unit -> BattleActor (раньше каждый поиск перебирал и копировал списки актёров).
var _actor_of: Dictionary = {}

var _left_world_slots: Array[Node2D] = []
var _right_world_slots: Array[Node2D] = []
var _right_slot_default: Array[Vector2] = []

var _combat := CardCombat.new()
## Через него враги действуют (EnemyDef/EnemyMove): правила + призыв/исчезновение на сцене.
var _api: EnemyApi
## Посох и еда забега (DungRun.relics): хуки боя.
var _relics: CardRelics
## Номер хода в текущем бою (1 — первый): бонусы Данго/Желе/статуй.
var _turn_no := 0
## Статистика забега для итогового окна (CardRunStats).
var _stats := CardRunStats.new()
## Итоговая статистика скрыта (видно картинку победы/поражения).
var _stats_hidden := true
var _stats_panel: PanelContainer
var _stats_toggle: Button
## Пойманные приманкой за этот забег — строки для итога.
var _captured_lines: PackedStringArray = []
## Слоты зелий на этот забег (id зелий; «» — пусто или уже выпито). Берутся из DungRun.selected_potion_ids.
var _potions: Array[String] = []
## Баффы забега (под золотом) и слоты зелий (внизу слева, над колодой).
var _buff_bar: CardBuffBar
var _potion_bar: CardBuffBar
const POTION_BAR_POS := Vector2(24, 796)   ## слева внизу, над кнопкой автобоя
## Кнопки зелий — размера кнопок ульт (UltButton.BUTTON_SIZE).
const POTION_ICON := Vector2(96, 96)
## Зелья забега: сила (числа — тут, описание — RunItems.POTION_DEFS).
const POTION_HEAL := 0.40
const POTION_ENERGY := 2
var _deck := CardDeck.new()
var _sleeve: CardSleeve
var _ults: CardUltBar
var _pile_popup: CardPilePopup
var _admin: CardBattleAdmin
## Админ: следующий клик по юниту убивает его.
var _admin_kill_mode := false
## Другие режимы «кликни по цели» админки: "damage" (нанести урон) / "capture" (захватить) / "".
var _admin_pick := ""
var _drag_portrait: CardDragPortrait
var _enemy_drag_portrait: CardDragPortrait
## Сцены смены фаз босса (камера, полосы, анимации) — BossCinematic, data/battle/boss_fufu.json.
var _cine: BossCinematic
var _cine_running := false
## Вход к элите: героиня занята (спит / прыгает между телами), бой — по клику по ней.
var _elite_prelude: ElitePrelude

## Враги, которые ходят «как другой игрок» (пока Фуфу-босс): перед своим ходом не сразу, а с
## задержкой — справа выезжает её портрет, как будто с той стороны вытаскивают карту.
## Картинка: assets/characters/<char_id>/<char_id>_enemy_drag.png, нет её — <char_id>_drag.png.
## think — сколько секунд «думает» с портретом до удара, after — сколько портрет держится после.
const RIVAL_ENEMIES := {"fufu": {"think": 0.9, "after": 0.45}}
const RIVAL_DRAG_PATHS := ["res://assets/characters/%s/%s_enemy_drag.png", "res://assets/characters/%s/%s_drag.png"]

var _hand_views: Array[CardView] = []
var _dragging: CardView = null
var _drag_grab_offset := Vector2.ZERO
var _last_mouse := Vector2.ZERO
var _has_last_mouse := false
var _highlights: Array[Control] = []
var _active_rings: Array[Node2D] = []

var _energy: int = 0
var _room_index: int = 0
## Сколько плавающих надписей уже показано над юнитом в этом действии (чтобы не налезали).
var _float_stack: Dictionary = {}
var _busy := false
var _flights: EffectFlights
var _in_combat := false
var _run_start: Dictionary = {}

func can_surrender() -> bool:
	return _in_combat and not _ended and not _run_start.is_empty()

func surrender() -> void:
	if not can_surrender():
		return
	_ended = true
	_busy = true
	_in_combat = false
	BattleBanter_.end_battle()
	SaveManager_.restore_run_start(_run_start)
	SceneRouter_.go_to_hub()

## Сколько карт игрок ещё должен сбросить из руки (эффект «сбросьте карту»). Пока > 0 —
## клик по карте в руке сбрасывает её, остальные действия недоступны.
var _discard_left := 0
var _discard_prompt: Label
var _ended := false
var _end_victory := false

var _run: CardRun
var _banter: CardBanter
var _gold_label: Label
var _progress: RunProgress
var _room_loot: Dictionary = {}   ## что выпало в этой комнате: gold, xp, items
var _ui_layer: Node               ## сюда добавляются окна забега (над остальным UI)
## Обучение (после пролога «Новой игры»): один бой ведьмочки со слизнем, см. CardTutorial.
var _tutorial: CardTutorial

func _ready() -> void:
	set_process(false)   # _process нужен только во время перетаскивания
	# Один кадр на то, чтобы контейнеры посчитали размеры.
	await get_tree().process_frame

	room_label.text = "Карточный бой"
	# Лог событий боя на экран не выводится: всё видно по всплывающим числам над персонажами.
	hint_label.visible = false

	exit_button.pressed.connect(_on_exit_pressed)
	end_button.pressed.connect(_on_end_button_pressed)
	end_turn_button.pressed.connect(_on_end_turn_pressed)
	deck_button.pressed.connect(func() -> void: _open_pile(true))
	discard_button.pressed.connect(func() -> void: _open_pile(false))

	end_overlay.visible = false
	# Старые узлы сцены (зона розыгрыша и жёлтая рамка цели) больше не используются.
	%PlayZone.visible = false
	%TargetHighlight.visible = false

	_combat.heroes = left_team
	_combat.enemies = right_team
	_combat.floated.connect(_float_for)
	_combat.shield_hit.connect(func(unit: Unit):
		var actor := _find_actor(unit)
		if actor != null and actor.bubble != null:
			actor.bubble.impact())
	_combat.hurt.connect(_on_unit_hurt)
	_combat.died.connect(_on_unit_died)
	_combat.discard_requested.connect(_on_discard_requested)
	_combat.status_added.connect(_on_status_added)
	# MVP слоёв: захват и выдача дубликатов отключены.
	_combat.npc_card_played.connect(_on_npc_card)
	_combat.healed.connect(_on_unit_healed)
	_combat.shielded.connect(_on_unit_shielded)

	# Бесконечный забег (EndlessRun) — если его выбрали на подготовке.
	_run = CardRun.new(-1, EndlessRun.requested and not CardTutorial.requested,
		{} if CardTutorial.requested else RunScenario.requested)
	RunScenario.requested = {}
	EndlessRun.requested = false
	if CardTutorial.requested:
		CardTutorial.requested = false
		_tutorial = CardTutorial.new()
		_run.rooms.assign([{"kind": "tutorial", "event": "", "boss": false, "enemies": [CardTutorial.ENEMY_ID], "used": false}])
		exit_button.text = "Пропустить обучение"
		exit_button.add_theme_font_size_override("font_size", 24)
		# Кнопка обучения — на своём слое поверх подсказок обучения (они ловят клики по всему экрану).
		var skip_layer := CanvasLayer.new()
		skip_layer.name = "TutorialSkipLayer"
		skip_layer.layer = TUTORIAL_SKIP_LAYER
		add_child(skip_layer)
		exit_button.reparent(skip_layer)
	else:
		# В обычном бою выход доступен через меню паузы.
		exit_button.visible = false
	if _tutorial == null:
		_run_start = SaveManager_.take_run_start()
		GameStats.add(GameStats.RUNS)
		if _run.endless:
			GameStats.add(GameStats.ENDLESS_RUNS)
	_api = EnemyApi.new(_combat, self, _run.rng)
	if _tutorial == null:
		DungRun.begin_card_run()
	_relics = CardRelics.new(DungRun.relics if _tutorial == null else [], _run.rng)
	_combat.relics = _relics
	_combat.stats = _stats
	_stats.gold_start = DungRun.gold
	DungRun.run_gold_earned = 0
	_potions.assign(DungRun.selected_potion_ids)
	_ui_layer = hud.get_parent()
	_build_run_hud()
	_flights = EffectFlights.new()
	_flights.bar = _buff_bar
	_ui_layer.add_child(_flights)
	_cache_world_slots()
	_spawn_heroes()
	for u in left_team:
		if u.data.card_passive != null:
			u.data.card_passive.attach(_combat, u)

	_ults = CardUltBar.new()
	hud.add_child(_ults)
	_ults.build(left_team)
	_ults.ult_pressed.connect(_on_ult_pressed)

	_pile_popup = CardPilePopup.new()
	hud.add_child(_pile_popup)
	EscClose.register(_pile_popup, _pile_popup.close)

	_sleeve = CardSleeve.new()
	hud.add_child(_sleeve)
	_sleeve.card_clicked.connect(_on_sleeve_card_clicked)

	# Портрет при перетаскивании: под рукой, но над миром.
	_drag_portrait = CardDragPortrait.new()
	hud.add_child(_drag_portrait)
	hud.move_child(_drag_portrait, hand_layer.get_index())
	for u in left_team:
		CardDragPortrait.warm_up(u.data)
	# Враг-«игрок» (Фуфу): её портрет выезжает справа, пока она «вытаскивает карту».
	_cine = BossCinematic.new()
	_cine.name = "BossCinematic"
	add_child(_cine)
	_cine.setup(self)
	_elite_prelude = ElitePrelude.new()
	_elite_prelude.name = "ElitePrelude"
	add_child(_elite_prelude)
	_elite_prelude.setup(self)
	_enemy_drag_portrait = CardDragPortrait.new()
	_enemy_drag_portrait.name = "EnemyDragPortrait"
	_enemy_drag_portrait.from_right = true
	hud.add_child(_enemy_drag_portrait)
	hud.move_child(_enemy_drag_portrait, hand_layer.get_index())

	# Админ-панель — отдельным слоем поверх всех окон забега (ивенты, лут, выбор комнаты).
	_admin = CardBattleAdmin.new()
	var admin_layer := CanvasLayer.new()
	admin_layer.name = "AdminLayer"
	admin_layer.layer = (_ui_layer as CanvasLayer).layer + 1 if _ui_layer is CanvasLayer else 10
	add_child(admin_layer)
	admin_layer.add_child(_admin)
	_admin.setup(self)

	_setup_banter()
	_setup_auto_bot()
	if _tutorial != null:
		_admin.hide()
		end_turn_button.disabled = true
		_tutorial.setup(self)
		_ui_add(_tutorial)
	_busy = true
	await _scenario_action(_run.scenario.definition, "on_start")
	await _start_room(0)

func _exit_tree() -> void:
	if BattleBanter_ != null:
		BattleBanter_.end_battle()

# --- Команды -----------------------------------------------------------------

func _make_unit(id: String, level: int) -> Unit:
	var data: CharacterData = CharDB.get_by_id(id)
	if data == null:
		push_warning("CardBattle: персонаж не найден в CharDB: %s" % id)
		return null
	return Unit.new(data, level)

func _spawn_heroes() -> void:
	left_team.clear()
	if _tutorial != null:
		var w := _make_unit("witch", 1)   ## в обучении — только ведьмочка 1-го уровня
		if w != null:
			left_team.append(w)
		return
	var level := maxi(1, DungRun.party_level)
	var slot_count := mini(DungRun.party_slot_count, DungRun.party_ids.size())
	for i in range(slot_count):
		var id: String = DungRun.party_ids[i]
		if id == "":
			continue
		var unit := _make_unit(id, level)
		if unit != null:
			left_team.append(unit)
	# Страховка: если отряд пуст, берём ведьму, чтобы сцена не была пустой.
	if left_team.is_empty():
		var fallback := _make_unit("witch", level)
		if fallback != null:
			left_team.append(fallback)

func _spawn_enemies(room: Dictionary) -> void:
	# Усиление Фуфу против недокачанного отряда — только в квестовом бою за воина.
	EnemyFufu.quest_fight = String(room.get("kind", "")) == "quest"
	right_team.clear()
	for id in room.get("enemies", []):
		var def := EnemyDefs.get_def(String(id))
		if def == null:
			push_warning("CardBattle: враг не найден в EnemyDefs: %s" % id)
			continue
		var hp_override := CardTutorial.ENEMY_HP if _tutorial != null else 0
		if _tutorial == null and _run.is_campaign() and room.kind == "boss":
			hp_override = int(CardBalance.LAYER_BOSS_HP.get(String(id), 0))
		var enemy := def.make_unit(_run.floor_no, _run.rng, hp_override, _run.power_mult(_room_index))
		_apply_layer_enemy_balance(enemy, room, hp_override)
		right_team.append(enemy)
		if right_team.size() >= ENEMY_SLOTS:
			break

## Модификаторы обычного забега. Квест Фуфу, её финальная форма и Endless не меняются.
func _apply_layer_enemy_balance(enemy: Unit, room: Dictionary, hp_override: int = 0) -> void:
	if _tutorial != null or _run.endless or enemy == null or enemy.enemy_def == null:
		return
	var kind := String(room.get("kind", ""))
	if kind == "quest":
		return
	var enemy_id := enemy.enemy_def.id
	if kind == "boss":
		# Фазы только в собственных боях Аки и Луисы, не в призывах Фуфу.
		if _run.is_campaign() and enemy_id == _run.boss_enemy_id() and enemy_id in ["aki_enemy", "luisa_enemy"]:
			enemy.ai["layer_boss"] = true
			enemy.ai["layer_phase"] = 1
			if enemy_id == "luisa_enemy":
				enemy.ai["pow"] = float(enemy.ai.get("pow", 1.0)) * CardBalance.layer_power(_run.layer)
		return
	var enhanced := bool(room.get("enhanced", false))
	var hp_mult := CardBalance.layer_hp(_run.layer)
	var pow_mult := CardBalance.layer_power(_run.layer)
	if enhanced:
		hp_mult *= CardBalance.ELITE_HP_MULT
		pow_mult *= CardBalance.ELITE_POWER_MULT
		enemy.ai["layer_elite"] = true
		enemy.data = enemy.data.duplicate() as CharacterData
		enemy.data.display_name = "Усиленный: " + enemy.data.display_name
	# При делении блёбы HP уже рассчитано от усиленного родителя.
	if hp_override <= 0:
		enemy.max_hp = maxi(1, roundi(float(enemy.max_hp) * hp_mult))
		enemy.hp = enemy.max_hp
	enemy.ai["pow"] = float(enemy.ai.get("pow", 1.0)) * pow_mult

# --- Расстановка на сцене ----------------------------------------------------

func _cache_world_slots() -> void:
	_left_world_slots.clear()
	_right_world_slots.clear()
	for i in [3, 2, 1, 0]:
		_left_world_slots.append(left_world.get_node_or_null("LeftSlot%d" % i) as Node2D)
	for i in range(4):
		_right_world_slots.append(right_world.get_node_or_null("RightSlot%d" % i) as Node2D)
	# 5-й слот — для призывов (Фуфу зовёт слизней, а потом Аки с Луисой).
	while _right_world_slots.size() < ENEMY_SLOTS:
		var extra := Node2D.new()
		extra.name = "RightSlot%d" % _right_world_slots.size()
		extra.position = EXTRA_ENEMY_SLOT_POS
		extra.visible = false
		right_world.add_child(extra)
		_right_world_slots.append(extra)
	_right_slot_default.clear()
	for slot in _right_world_slots:
		_right_slot_default.append(slot.position if slot != null else Vector2.ZERO)

## Раскладка слотов врагов: обычная или раздвинутая для босса.
func _layout_enemy_slots(boss: bool) -> void:
	for i in range(_right_world_slots.size()):
		var slot := _right_world_slots[i]
		if slot != null:
			slot.position = BOSS_SLOT_POS[i] if boss and i < BOSS_SLOT_POS.size() else _right_slot_default[i]

func _clear_slot(slot: Node2D) -> void:
	for c in slot.get_children():
		slot.remove_child(c)
		c.queue_free()
	slot.visible = false

func _spawn_actor(slot: Node2D, unit: Unit, is_left: bool) -> BattleActor:
	var actor := BATTLE_ACTOR_SCENE.instantiate() as BattleActor
	slot.visible = true
	slot.add_child(actor)
	if not is_left:
		actor.is_boss = unit.enemy_def != null and unit.enemy_def.is_boss()
	actor.bind(unit, is_left)
	if not is_left:
		CardActorFx.fit_bars_to_sprite(actor)
		var name_l := CardActorFx.name_label(actor)
		name_l.text = unit.data.display_name
		name_l.visible = true
	CardActorFx.setup_overlays(actor, not is_left)
	_actor_of[unit] = actor
	return actor

func _populate_world_slots() -> void:
	left_actors.clear()
	right_actors.clear()
	_actor_of.clear()
	for slot in _left_world_slots + _right_world_slots:
		if slot != null:
			_clear_slot(slot)

	var left_start := maxi(0, _left_world_slots.size() - left_team.size())
	for i in range(left_team.size()):
		var idx := left_start + i
		if idx >= _left_world_slots.size():
			break
		if _left_world_slots[idx] != null:
			left_actors.append(_spawn_actor(_left_world_slots[idx], left_team[i], true))
	for i in range(mini(right_team.size(), _right_world_slots.size())):
		if _right_world_slots[i] != null:
			right_actors.append(_spawn_actor(_right_world_slots[i], right_team[i], false))
	for a in left_actors + right_actors:
		CardActorFx.start_idle(a)

func _find_actor(unit: Unit) -> BattleActor:
	var a: BattleActor = _actor_of.get(unit)
	return a if is_instance_valid(a) else null

func _refresh_actor(actor: BattleActor) -> void:
	if actor == null or actor.unit == null:
		return
	var unit := actor.unit
	if unit.is_dead:
		CardActorFx.stop_idle(actor)
	actor.update_visual()
	CardActorFx.set_charm_aura(actor, not unit.is_dead and _combat.is_charmed(unit))

	actor.set_shield(0 if unit.is_dead else _combat.shield_of(unit))

	var has_intent := _combat.intents.has(unit) and not unit.is_dead and not _ended
	if right_team.has(unit) or actor.has_node("IntentRow"):
		var parts: Array = EnemyIntent.parts(_api, unit, _combat.intents[unit]) if has_intent else []
		CardActorFx.refresh_intent(actor, parts, has_intent)

	CardActorFx.refresh_status_icons(actor, _combat.status_pairs(unit), not unit.is_dead)
	CardStatusFx.refresh(actor, _combat.status_pairs(unit), not unit.is_dead)
	if not _hover_tip_dirty:
		_hover_tip_dirty = true
		_hover_status_tip.call_deferred()   ## значки пересобраны — подсказка к новому значку под курсором

func _refresh_all_actors() -> void:
	for a in left_actors + right_actors:
		_refresh_actor(a)
	_ults.refresh()

# --- Отклик на события CardCombat --------------------------------------------

func _on_unit_hurt(unit: Unit, hp_damage: int) -> void:
	var actor := _find_actor(unit)
	if actor != null:
		if hp_damage > 0:
			actor.flash_red()
		_refresh_actor(actor)
	if hp_damage > 0 and unit.enemy_def != null and right_team.has(unit):
		unit.enemy_def.on_hurt(_api, unit, hp_damage)
	if hp_damage > 0 and left_team.has(unit):
		_relics.on_hero_hurt(_combat, unit)
	if hp_damage > 0 and not unit.is_dead:
		_banter_on_hurt(unit, hp_damage)

func _on_unit_died(unit: Unit) -> void:
	if left_team.has(unit):
		_stats.on_hero_died(unit.data.id)
		_purge_cards_of(unit)
		banter("ally_down", {"target": unit.data.id})
	elif right_team.has(unit):
		_combat.intents.erase(unit)
		_on_enemy_killed(unit)
		if unit.enemy_def != null:
			unit.enemy_def.on_death(_api, unit)
		var killed_ctx := {"actor": _banter_credit(), "enemy": unit.data.id, "enemy_name": unit.data.display_name}
		if not banter("kill_enemy", killed_ctx) and _combat.alive_enemies().size() == 1:
			banter("last_enemy", {})

func _on_status_added(unit: Unit, id: String) -> void:
	_flights.status(_find_actor(unit), id)
	if unit.enemy_def != null and right_team.has(unit) and CardCombat.is_alive(unit):
		unit.enemy_def.on_status(_api, unit, id)
	var on_hero := left_team.has(unit)
	var sctx := {"actor": _banter_credit(), "target": unit.data.id, "target_side": "ally" if on_hero else "enemy", "status": id}
	if not on_hero:
		sctx["enemy"] = unit.data.id
		sctx["enemy_name"] = unit.data.display_name
	banter("status_applied", sctx)

# --- Реплики отряда (data/banter, BattleBanterManager) ------------------------

## Порог «мало HP» для реплик (союзник / враг) и «сильный удар» (доля max HP за один удар).
const BANTER_LOW_HP := 0.3
const BANTER_ENEMY_LOW_HP := 0.25
const BANTER_BIG_HIT := 0.25

## Сообщить о событии репликам. В обучении молчим, чтобы не мешать подсказкам.
func banter(trigger_name: String, ctx: Dictionary = {}) -> bool:
	if _tutorial != null or BattleBanter_ == null:
		return false
	# Событие вызвано картой (убийство, статус, лечение, щит) — её id тоже попадает в условия.
	if not ctx.has("card") and _combat != null and _combat.current_card_id != "":
		ctx["card"] = _combat.current_card_id
	return BattleBanter_.trigger(trigger_name, ctx)

## Что бой сообщает о себе для условий реплик: тип комнаты, номер, ход.
func banter_room_info() -> Dictionary:
	var room := _run.room(_room_index) if _run != null else {}
	return {"room": String(room.get("kind", "")), "room_index": _room_index, "turn": _turn_no}

## Кто из героинь сейчас действует (чья карта разыгрывается), иначе "".
func _banter_credit() -> String:
	var c := String(_combat.credit)
	return c if _combat.hero_by_id(c) != null else ""

func _banter_on_hurt(unit: Unit, hp_damage: int) -> void:
	var before := unit.hp + hp_damage
	var ratio_before := float(before) / float(maxi(1, unit.max_hp))
	var ratio := float(unit.hp) / float(maxi(1, unit.max_hp))
	if left_team.has(unit):
		var said := false
		if ratio <= BANTER_LOW_HP and ratio_before > BANTER_LOW_HP:
			said = banter("ally_low_hp", {"target": unit.data.id})
		if not said and float(hp_damage) >= BANTER_BIG_HIT * float(unit.max_hp):
			banter("big_hit", {"target": unit.data.id})
	elif right_team.has(unit) and ratio <= BANTER_ENEMY_LOW_HP and ratio_before > BANTER_ENEMY_LOW_HP:
		banter("enemy_low_hp", {"target": unit.data.id, "enemy": unit.data.id, "enemy_name": unit.data.display_name, "actor": _banter_credit()})

func _on_unit_healed(unit: Unit, amount: int) -> void:
	if left_team.has(unit) and not _ended:
		banter("heal", {"actor": _banter_credit(), "target": unit.data.id, "target_side": "ally", "amount": amount})

func _on_unit_shielded(unit: Unit, amount: int) -> void:
	var actor := _find_actor(unit)
	if actor != null:
		actor.set_shield(_combat.shield_of(unit))
	if left_team.has(unit) and not _ended:
		banter("shield", {"actor": _banter_credit(), "target": unit.data.id, "target_side": "ally", "amount": amount})

## Для разговоров между комнатами: что было и что предлагают.
func _camp_context() -> Dictionary:
	var ctx := {"room_index": _room_index, "after_room": String(_run.room(_room_index).get("kind", ""))}
	var offered: Array = []
	for r in _run.pending_choices:
		var kind := String(r.get("kind", ""))
		offered.append(String(r.get("event", "")) if kind == "event" else kind)
	ctx["offered"] = offered
	var low := false
	var dead := false
	for u in left_team:
		if u == null:
			continue
		if u.is_dead:
			dead = true
		elif float(u.hp) / float(maxi(1, u.max_hp)) < 0.4:
			low = true
	ctx["hero_low_hp"] = low
	ctx["hero_dead"] = dead
	return ctx

func _float_for(unit: Unit, text: String, color: Color, font_size: int = 26) -> void:
	var actor := _find_actor(unit)
	if actor == null:
		return
	var n := int(_float_stack.get(unit, 0))
	_float_stack[unit] = n + 1
	var pos := actor.get_global_transform_with_canvas().origin
	CardActorFx.spawn_float_text(hud, hud.get_global_transform_with_canvas().affine_inverse() * pos + Vector2(-40, -240 - 34 * n), text, color, font_size)

# --- Комнаты и раздача -------------------------------------------------------

## Один обработчик для сцен, условий, локальных счётчиков и постоянных эффектов.
func _scenario_action(source: Dictionary, key: String) -> void:
	if not source.has(key):
		return
	var action: Dictionary = source[key]
	if not _run.scenario.matches(action):
		return
	if action.has("dialogue"):
		var d := StoryDialogueDB_.available_dialogue(String(action.dialogue))
		if not d.is_empty():
			await _play_story(d)
	_run.scenario.apply(action)

func _start_room(index: int) -> void:
	_busy = true
	_clear_hand_views()
	_room_index = index
	var room := _run.room(index)
	room_label.text = ("%d / ∞" % (index + 1)) if _run.endless else ("%d / %d" % [index + 1, _run.total_rooms()])

	_combat.reset()
	_float_stack.clear()
	refresh_run_hud()

	if room.has("scripted") and not room.get("entered", false):
		room["entered"] = true
		await _scenario_action(room.scripted, "on_enter")
	if room.kind == "story":
		_enter_camp()
		await _choose_path_and_go()
		return
	if String(room.get("kind", "")) == "event":
		await _start_event_room(room)
		return
	if String(room.get("kind", "")) == "quest":
		await _play_quest_intro(room)
		_quest_add_hero("warrior")

	if _tutorial == null:
		DungRun.battles_started += 1
	var counts_as_elite: bool = room.kind == "elite" or (_run.is_campaign() and room.kind == "boss" and _run.layer < 3)
	if not room.has("scripted") and counts_as_elite and not StoryState_.has_flag(DungRun.ELITE_SEEN_FLAG):
		StoryState_.set_flag(DungRun.ELITE_SEEN_FLAG)   ## после этого Рикка расскажет о приманке
	_set_battle_ui(true)
	_room_loot = {"gold": 0, "xp": 0, "items": {}}
	_spawn_enemies(room)
	_layout_enemy_slots(bool(room.get("boss", false)))
	_populate_world_slots()
	if String(room.get("kind", "")) == "elite" and _run.endless:
		await _play_elite_intro(room)
	elif room.kind == "boss" and _run.is_campaign():
		if _run.layer < 3:
			await _play_elite_intro(room) # Старые сцены Аки и Луисы, теперь перед боссом слоя.
		else:
			await _play_boss_intro(room)
	_ults.refresh()

	_sleeve.clear()
	if _tutorial == null:
		_deck.start_battle(_build_battle_deck())
	else:
		# В обучении нет случайного добора, рукава и расходников.
		for control in [deck_button, discard_button, _sleeve, _potion_bar]:
			control.hide()
		_ults.hide()
	_refresh_pile_buttons()
	_relics.on_battle_start(_combat, _run.white_charges > 0, _run.black_charges > 0)
	_turn_no = 0

	if _tutorial == null:   ## в обучении реплики отряда не мешают подсказкам
		_in_combat = true
		BattleBanter_.start_battle(self)
		banter("battle_start")
	await _begin_player_turn()

# --- Автобой (CardAutoBot) -----------------------------------------------------
## Кнопка «Автобой» (CardBattle.tscn → AutoLayer/AutoBattleButton, поверх окон забега):
## нажали — бот играет за игрока (бои, выбор комнат, медсестра), ещё раз — выключить.
## В обучении кнопки нет.
var _bot: CardAutoBot

func _setup_auto_bot() -> void:
	_bot = CardAutoBot.new()
	_bot.name = "AutoBot"
	add_child(_bot)
	_bot.setup(self)
	var btn := get_node_or_null("%AutoBattleButton") as Button
	if btn == null:
		return
	btn.visible = _tutorial == null
	btn.toggled.connect(func(on: bool) -> void: _bot.set_enabled(on))
	_bot.toggled_bot.connect(_on_bot_toggled)
	_on_bot_toggled(false)

func _on_bot_toggled(on: bool) -> void:
	var btn := get_node_or_null("%AutoBattleButton") as Button
	if btn == null:
		return
	btn.set_pressed_no_signal(on)
	btn.text = "Автобой: вкл" if on else "Автобой: выкл"
	btn.add_theme_color_override("font_color", Color(0.6, 1.0, 0.65) if on else Color(0.88, 0.88, 0.88))

## Колода на бой: карты живых героев (выбранные в Setup), общие карты и добытые карты.
func _build_battle_deck() -> Array[CardInstance]:
	var cards := CardLibrary.base_deck(left_team)
	for card_id in _run.bonus_cards:
		var owner_id := CardLibrary.owner_of(card_id)
		var owner := _combat.hero_by_id(owner_id)
		if owner_id != "" and not CardCombat.is_alive(owner):
			continue
		var bonus := CardLibrary.card_by_id(card_id, owner)
		if bonus != null:
			cards.append(bonus)
	# Карты НПС за максимальное доверие (NpcTrust) — в каждом бою.
	for npc_card_id in NpcTrust.owned_cards():
		var npc_card := CardLibrary.card_by_id(npc_card_id)
		if npc_card != null:
			cards.append(npc_card)
	# Приманка: одна на забег, пока не разыграна (потом сгорает до конца забега).
	if DungRun.take_lure and Inventory_.has_item(DungRun.LURE_ITEM):
		cards.append(CardLibrary.lure_card())
	return _without_run_burned(cards)

## Убирает из колоды карты, сгоревшие до конца забега (по копии на каждое сгорание).
func _without_run_burned(cards: Array[CardInstance]) -> Array[CardInstance]:
	var left: Dictionary = {}
	for id in _run.burned_for_run:
		left[id] = int(left.get(id, 0)) + 1
	var out: Array[CardInstance] = []
	for c in cards:
		if int(left.get(c.id, 0)) > 0:
			left[c.id] -= 1
			continue
		out.append(c)
	return out

## Энергия на ход. Усталость (забег ночью, DayCycle) опускает максимум до 1 или 0.
func max_energy() -> int:
	if _tutorial != null:
		return 5 if _turn_no == 3 else ENERGY_PER_TURN
	var cap := DayCycle.fatigue_energy_cap(DungRun.run_fatigue)
	return ENERGY_PER_TURN if cap < 0 else mini(ENERGY_PER_TURN, cap)

func _begin_player_turn() -> void:
	_stats.turns += 1
	_turn_no += 1
	_energy = max_energy()
	_energy += int(_relics.turn_bonus(_turn_no).get("energy", 0))
	_combat.enemy_phase = false
	_combat.begin_player_turn()
	if _tutorial == null:
		_combat.roll_intents(_api)
	else:
		_ults.visible = _turn_no >= 2
		_tutorial_intents(18)
	_refresh_all_actors()
	if _turn_no > 1:
		banter("turn_start")
	await _deal_new_hand()
	if _tutorial != null:
		await _tutorial.start_turn(_turn_no)

func _clear_hand_views() -> void:
	_set_discard_left(0)
	for v in _hand_views:
		v.fly_to_and_free(_discard_pos())
	_hand_views.clear()
	_deck.discard_hand()
	_refresh_pile_buttons()

func _refresh_energy() -> void:
	energy_orb.set_energy(_energy, max_energy())
	for v in _hand_views:
		var cost := _combat.effective_cost(v.card)
		v.set_cost_text(cost, cost > v.card.cost)
		v.set_affordable(cost <= _energy and not _card_blocked(v.card))

func _deal_new_hand() -> void:
	_busy = true
	if _tutorial != null:
		_deck.hand.assign(CardTutorial.cards_for_turn(_turn_no, left_team[0]))
	else:
		# Карты из рукава возвращаются в руку первыми, добирается на столько же меньше.
		var from_sleeve := _sleeve.take_all()
		_deck.hand.append_array(from_sleeve)
		var extra := int(_relics.turn_bonus_cache.get("cards", 0))
		_relics.turn_bonus_cache["cards"] = 0
		_deck.draw(maxi(0, HAND_SIZE + extra - from_sleeve.size()))
	_refresh_pile_buttons()
	for c in _deck.hand:
		_add_card_view(c)
	_layout_hand(true)
	_refresh_energy()
	await _wait(0.3)
	await _auto_play_charmed()
	_busy = false

func _add_card_view(c: CardInstance) -> CardView:
	var v := CardView.new()
	v.setup(c, true)
	hand_layer.add_child(v)
	v.position = deck_button.get_global_rect().get_center() - CardView.CARD_SIZE * 0.5
	v.pressed.connect(_on_card_pressed)
	v.mouse_entered.connect(_on_hand_card_hover.bind(v, true))
	v.mouse_exited.connect(_on_hand_card_hover.bind(v, false))
	v.appear()
	_hand_views.append(v)
	return v

## Шаг между левыми краями карт: обычный (карта + зазор) или меньше, если иначе рука не влезает.
func _hand_step(count: int) -> float:
	var full := CardView.CARD_SIZE.x + HAND_GAP
	if count <= 1:
		return full
	return minf(full, (HAND_MAX_WIDTH - CardView.CARD_SIZE.x) / float(count - 1))

func _hand_slot_position(index: int, count: int) -> Vector2:
	var step := _hand_step(count)
	var total := CardView.CARD_SIZE.x + (count - 1) * step
	var x := HAND_CENTER_X - total * 0.5 + index * step
	return Vector2(x, HAND_TOP_Y)

## Позиции карт, когда наведена карта h: она стоит на своём месте, карты слева и справа сжимаются
## к краям руки, освобождая вокруг неё HAND_HOVER_GAP.
func _hand_hover_positions(h: int, count: int) -> Array[float]:
	var xs: Array[float] = []
	for i in range(count):
		xs.append(_hand_slot_position(i, count).x)
	var step := _hand_step(count)
	if step >= CardView.CARD_SIZE.x + HAND_GAP:
		return xs   ## рука не сжата — раздвигать нечего
	var left_edge := HAND_CENTER_X - HAND_MAX_WIDTH * 0.5
	var right_edge := HAND_CENTER_X + HAND_MAX_WIDTH * 0.5 - CardView.CARD_SIZE.x
	var xh := xs[h]
	if h > 0:
		var last := maxf(xh - HAND_HOVER_GAP, left_edge + (h - 1) * HAND_MIN_STEP)
		var sl := step if h == 1 else minf(step, (last - left_edge) / float(h - 1))
		for i in range(h):
			xs[i] = minf(xs[i], last - (h - 1 - i) * sl)
	var right_n := count - 1 - h
	if right_n > 0:
		var first := minf(xh + HAND_HOVER_GAP, right_edge - (right_n - 1) * HAND_MIN_STEP)
		var sr := step if right_n == 1 else minf(step, (right_edge - first) / float(right_n - 1))
		for i in range(h + 1, count):
			xs[i] = maxf(xs[i], first + (i - h - 1) * sr)
	return xs

var _hand_hover: CardView
var _hand_hover_token := 0

func _on_hand_card_hover(v: CardView, on: bool) -> void:
	_hand_hover_token += 1
	if on:
		_hand_hover = v
		_layout_hand(true)
		return
	if v != _hand_hover:
		return
	# Курсор мог уйти на соседнюю карту — не дёргаем руку туда-обратно.
	var token := _hand_hover_token
	await get_tree().create_timer(HAND_UNHOVER_DELAY).timeout
	if token == _hand_hover_token and is_inside_tree():
		_hand_hover = null
		_layout_hand(true)

func _layout_hand(animated: bool) -> void:
	var n := _hand_views.size()
	var hover_i := -1
	if _hand_hover != null and is_instance_valid(_hand_hover) and _dragging == null:
		hover_i = _hand_views.find(_hand_hover)
	var xs: Array[float] = []
	if hover_i >= 0:
		xs = _hand_hover_positions(hover_i, n)
	for i in range(n):
		var v := _hand_views[i]
		v.home_position = _hand_slot_position(i, n)
		if v == _dragging:
			continue
		var target := v.home_position if xs.is_empty() else Vector2(xs[i], HAND_TOP_Y)
		if animated:
			v.move_to(target, 0.14)
		else:
			v.position = target
		# Правая карта лежит поверх левой (наведённая — поверх всех, это делает сама карта).
		if v.get_parent() == hand_layer:
			hand_layer.move_child(v, -1)

func _wait(seconds: float) -> void:
	# Твин привязан к узлу: если сцену закрыли, ожидание просто не продолжится.
	var t := create_tween()
	t.tween_interval(seconds)
	await t.finished

func _set_pile_count(b: Button, n: int, title: String) -> void:
	var l := b.get_node_or_null("Count") as Label
	if l != null:
		l.text = str(n)
		b.text = ""
	else:
		b.text = "%s: %d" % [title, n]
	b.tooltip_text = "%s: %d" % [title, n]

func _refresh_pile_buttons() -> void:
	# Стопки — картинки (assets/ui/battle/draw_pile.png, discard_pile.png), число — на них (узел Count).
	_set_pile_count(deck_button, _deck.draw_pile.size(), "Колода")
	_set_pile_count(discard_button, _deck.discard_pile.size(), "Сброс")

func _discard_pos() -> Vector2:
	return discard_button.get_global_rect().get_center() - CardView.CARD_SIZE * 0.5

func _open_pile(is_draw_pile: bool) -> void:
	if _dragging != null:
		return
	if is_draw_pile:
		_pile_popup.open("Колода", _deck.draw_pile)
	else:
		_pile_popup.open("Сброс", _deck.discard_pile, "Сгорело", _deck.burned_pile)

# --- Перетаскивание ----------------------------------------------------------

func _can_act() -> bool:
	if _discard_left > 0:
		return false
	return not _busy and not _ended and _dragging == null

func _on_card_pressed(v: CardView) -> void:
	if _tutorial != null and not _tutorial.can_play_cards():
		return
	if _discard_left > 0 and not _busy and not _ended:
		_discard_from_hand(v)
		return
	if not _can_act():
		return
	_dragging = v
	# Точка карты под курсором (в координатах самой карты, с учётом увеличения при наведении):
	# после смены размера карта встаёт так, чтобы под курсором осталась та же точка.
	_drag_grab_offset = (v.get_global_transform().affine_inverse() * _mouse_pos()).clamp(Vector2.ZERO, CardView.CARD_SIZE)
	v.begin_drag()
	hand_layer.move_child(v, -1)
	_place_dragged()
	var owner := _combat.hero_by_id(v.card.owner_id)
	if owner != null:
		_drag_portrait.show_for(owner.data, CharacterPhases.phase_of(owner))
	set_process(true)
	_update_drag_feedback()

## Позиция мыши: берём из последнего события (get_mouse_position не обновляется синтетическим вводом).
func _mouse_pos() -> Vector2:
	return _last_mouse if _has_last_mouse else get_viewport().get_mouse_position()

func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_last_mouse = (event as InputEventMouse).position
		_has_last_mouse = true
		if event is InputEventMouseMotion:
			_hover_status_tip()   ## подсказка по статусам при наведении на юнита
	if (_admin_kill_mode or _admin_pick != "") and event is InputEventMouseButton and event.pressed:
		# Клик по самой админ-панели (поле с числом, кнопки) режим не сбрасывает.
		if _admin != null and _admin.is_over_panel(_mouse_pos()):
			return
		get_viewport().set_input_as_handled()
		if event.button_index == MOUSE_BUTTON_LEFT:
			var u := _unit_at(right_actors, _mouse_pos())
			if u == null and _admin_pick != "capture":
				u = _unit_at(left_actors, _mouse_pos())
			if u != null:
				match _admin_pick:
					"damage": admin_damage(u, _admin.damage_amount())
					"capture": admin_capture(u)
					_: admin_kill(u)
		admin_set_kill_mode(false)
		admin_set_pick_mode("")
		return
	if _dragging == null:
		return
	if event is InputEventMouseMotion:
		_place_dragged()
		_update_drag_feedback()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		get_viewport().set_input_as_handled()
		_finish_drag()

## Ставит перетаскиваемую карту так, чтобы точка захвата была под курсором
## (карта масштабируется от нижней середины, поэтому считаем через pivot и scale).
func _place_dragged() -> void:
	if _dragging == null:
		return
	var parent := _dragging.get_parent() as CanvasItem
	var m := parent.get_global_transform().affine_inverse() * _mouse_pos() if parent != null else _mouse_pos()
	var pivot := _dragging.pivot_offset
	_dragging.position = m - pivot - (_drag_grab_offset - pivot) * _dragging.scale

func _process(_delta: float) -> void:
	# Страховка: если отпускание кнопки «потерялось» (например, пауза), не застреваем.
	if _dragging != null and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_finish_drag()

# --- Подсказки при наведении на значки статусов и намерений (HoverTips) ------------------

## Значок под курсором: статус под юнитом или часть намерения над врагом.
var _tip_cell: Control
var _hover_tip_dirty := false

func _hover_status_tip() -> void:
	var cell: Control = null
	if _dragging == null and not _ended and not DialogueManager_.is_showing():
		cell = _tip_cell_at(_mouse_pos())
	if cell == _tip_cell and not _hover_tip_dirty:
		return
	_hover_tip_dirty = false
	if is_instance_valid(_tip_cell):
		HoverTips.hide_tips(_tip_cell)
	_tip_cell = cell
	if cell == null:
		return
	var boxes: Array = []
	var related := ""
	if cell.has_meta("status_id"):
		var actor := _actor_of_cell(cell)
		var id := String(cell.get_meta("status_id"))
		var st := CardStatuses.get_status(id)
		if st == null or actor == null:
			return
		var data: Dictionary = {}
		for pair in _combat.status_pairs(actor.unit):
			if (pair[0] as CardStatus).id == id:
				data = pair[1]
		if data.is_empty():
			return
		var lines := st.describe(data).split("\n", false, 1)
		boxes.append(HoverTips.box(lines[0], lines[1] if lines.size() > 1 else "", st.color, st.icon_path))
		boxes.append_array(CardKeywords.related_boxes(st.info, [id]))
	elif cell.has_meta("intent"):
		var part: Dictionary = cell.get_meta("intent")
		boxes.append(HoverTips.box("", String(part.get("tip", ""))))
		related = String(part.get("status", ""))
		if related != "":
			var kb := CardKeywords.box_for(related)
			if not kb.is_empty():
				boxes.append(kb)
				boxes.append_array(CardKeywords.related_boxes(CardStatuses.get_status(related).info, [related]))
	HoverTips.show_tips(cell, HoverTips.screen_rect.bind(cell), boxes)

func _tip_cell_at(m: Vector2) -> Control:
	var hc := get_viewport().gui_get_hovered_control()
	if hc != null and (hc is BaseButton or hc is CardView):
		return null
	for a in left_actors + right_actors:
		if not is_instance_valid(a) or a.unit == null or a.unit.is_dead:
			continue
		for row_name in ["StatusRow", "IntentRow"]:
			var row := a.get_node_or_null(row_name) as Control
			if row == null or not row.is_visible_in_tree():
				continue
			for c in row.get_children():
				if c is Control and not (c as Control).is_queued_for_deletion() and HoverTips.screen_rect(c).has_point(m):
					return c as Control
	return null

func _actor_of_cell(cell: Control) -> BattleActor:
	var n: Node = cell
	while n != null and not (n is BattleActor):
		n = n.get_parent()
	return n as BattleActor

## Совместимость со старыми тестами: подсказка, показанная сейчас (или null).
var _status_tip: Control:
	get:
		return _tip_cell if is_instance_valid(_tip_cell) and HoverTips.is_shown_for(_tip_cell) else null

## Цели карт без выбора цели.
func _zone_targets(card: CardInstance) -> Array[Unit]:
	var out: Array[Unit] = []
	match card.target:
		CardInstance.Target.FRONT_ENEMY:
			var e := _combat.front_enemy()
			if e != null:
				out.append(e)
		CardInstance.Target.ALL_ENEMIES:
			out.append_array(_combat.alive_enemies())
		CardInstance.Target.SELF:
			var h := _combat.hero_by_id(card.owner_id)
			if CardCombat.is_alive(h):
				out.append(h)
	return out

## Что получит карта, если отпустить её в точке. Пустой список — «не сыграть».
func _drop_targets(card: CardInstance, point: Vector2) -> Array[Unit]:
	var out: Array[Unit] = []
	match card.target:
		CardInstance.Target.CHOSEN_ENEMY:
			var enemy := _unit_at(right_actors, point)
			if enemy != null:
				out.append(enemy)
		CardInstance.Target.CHOSEN_ALLY:
			var hero := _unit_at(left_actors, point)
			# В прологе союзница одна. Щит тоже можно отпустить в подсвеченном центре.
			if _tutorial != null and CardTutorial.PLAY_RECT.grow(CardTutorial.HOLE_PAD).has_point(point):
				hero = _combat.front_hero()
			if hero != null:
				out.append(hero)
		_:
			if not RETURN_RECT.has_point(point):
				out = _zone_targets(card)
	return out

func _update_drag_feedback() -> void:
	if _dragging == null:
		return
	var point := _mouse_pos()
	_drag_portrait.update_hover(point)
	var over_sleeve := _tutorial == null and CardSleeve.in_zone(point)
	_sleeve.set_hover(over_sleeve)
	_show_highlights([] as Array[Unit] if over_sleeve else _drop_targets(_dragging.card, point))

func _get_highlight(i: int) -> Control:
	while _highlights.size() <= i:
		var mark := Control.new()
		mark.set_script(_TargetMark)
		mark.visible = false
		hud.add_child(mark)
		_highlights.append(mark)
	return _highlights[i]

## Подсветка целей: кольцо под ногами и стрелка над головой.
## Союзники — зелёные, враги — красные.
func _show_highlights(units: Array[Unit]) -> void:
	_hide_rings()
	var shown := 0
	for u in units:
		var actor := _find_actor(u)
		if actor == null:
			continue
		var col: Color = _TargetRing.COLOR_ALLY if left_team.has(u) else _TargetRing.COLOR_ENEMY
		var rect := _actor_hit_rect(actor)
		var h := _get_highlight(shown)
		h.global_position = rect.position
		h.size = rect.size
		h.set("color", col)
		h.visible = true
		var ring := _ring_for(actor)
		ring.call("show_ring", clampf(rect.size.x * 0.42, 50.0, 120.0), col)
		_active_rings.append(ring)
		shown += 1
	for i in range(shown, _highlights.size()):
		_highlights[i].visible = false

func _hide_highlights() -> void:
	for h in _highlights:
		h.visible = false
	_hide_rings()

## Кольцо — первый ребёнок актёра, поэтому лежит под его спрайтом.
func _ring_for(actor: BattleActor) -> Node2D:
	var ring := actor.get_node_or_null("TargetRing") as Node2D
	if ring == null:
		ring = Node2D.new()
		ring.name = "TargetRing"
		ring.set_script(_TargetRing)
		actor.add_child(ring)
		actor.move_child(ring, 0)
		ring.global_scale = Vector2.ONE
		ring.visible = false
	return ring

func _hide_rings() -> void:
	for r in _active_rings:
		if is_instance_valid(r):
			r.call("hide_ring")
	_active_rings.clear()

func _actor_hit_rect(actor: BattleActor) -> Rect2:
	var rect := Rect2(actor.global_position + Vector2(-110, -260), Vector2(220, 300))
	var sprite := actor.sprite
	if sprite != null and sprite.texture != null:
		rect = sprite.get_global_transform() * sprite.get_rect()
	return rect.grow(20.0)

## Живой юнит под курсором среди актёров (если несколько — ближайший к центру).
func _unit_at(actors: Array[BattleActor], point: Vector2) -> Unit:
	var best: Unit = null
	var best_dist := INF
	for actor in actors:
		if actor == null or actor.unit == null or actor.unit.is_dead:
			continue
		var rect := _actor_hit_rect(actor)
		if not rect.has_point(point):
			continue
		var d := rect.get_center().distance_to(point)
		if d < best_dist:
			best_dist = d
			best = actor.unit
	return best

func _finish_drag() -> void:
	var v := _dragging
	if v == null:
		return
	_dragging = null
	set_process(false)
	_drag_portrait.hide_portrait()
	_hide_highlights()
	_sleeve.set_hover(false)
	v.end_drag()

	var point := _mouse_pos()
	if CardSleeve.in_zone(point):
		if _tutorial != null:
			v.move_to(v.home_position)
			return
		_put_in_sleeve(v)
		return
	var targets := _drop_targets(v.card, point)
	if targets.is_empty():
		v.move_to(v.home_position)   # не разыграна — обратно в руку
		return
	if _card_blocked(v.card):
		var owner := _combat.hero_by_id(v.card.owner_id)
		var why := "проглотить" if _combat.has_status(owner, CardStatuses.SWALLOWED) else "оглушение"
		CardActorFx.spawn_float_text(hud, v.global_position + Vector2(-10, -40), "Не может действовать: %s" % why, CardCombat.COL_STATUS, 22)
		v.move_to(v.home_position)
		return
	if _combat.effective_cost(v.card) > _energy:
		CardActorFx.spawn_float_text(hud, v.global_position + Vector2(-10, -40), "Не хватает энергии", CardCombat.COL_DAMAGE, 22)
		v.move_to(v.home_position)
		return
	_play_card(v, targets)

# --- Рукав -------------------------------------------------------------------

func _on_sleeve_card_clicked(card: CardInstance) -> void:
	if not _can_act():
		return
	_take_from_sleeve(card)

func _take_from_sleeve(c: CardInstance) -> void:
	if not _sleeve.take(c):
		return
	_deck.hand.append(c)
	var nv := _add_card_view(c)
	nv.position = _sleeve.card_origin()
	_layout_hand(true)
	_refresh_energy()

## Положить карту из руки в рукав (бесплатно). Рукав занят — карта из рукава меняется местами.
func _put_in_sleeve(v: CardView) -> void:
	var idx := _deck.hand.find(v.card)
	if idx == -1:
		v.move_to(v.home_position)
		return
	if _sleeve.is_full() and not _sleeve.cards.is_empty():
		_take_from_sleeve(_sleeve.cards[0])
	_deck.hand.erase(v.card)
	_sleeve.put(v.card)
	_stats.cards_sleeved += 1
	_hand_views.erase(v)
	v.queue_free()
	_layout_hand(true)
	_refresh_energy()

# --- Розыгрыш карты ----------------------------------------------------------

func _consume_card(v: CardView) -> void:
	_energy = maxi(0, _energy - _combat.effective_cost(v.card))
	_deck.play_card(v.card)
	if v.card.exhaust_scope == CardDef.Exhaust.RUN:
		_run.burned_for_run.append(v.card.id)
		_stats.cards_burned += 1
		refresh_run_hud()
	_hand_views.erase(v)
	_refresh_pile_buttons()
	if v.card.exhaust:
		v.burn_and_free()
	else:
		v.play_and_free()
	_layout_hand(true)
	_refresh_energy()

## Здесь заканчивается подготовка удара. Сразу после await вызывающий код
## применяет все эффекты карты одним пакетом, в том числе ответные пассивки.
func _strike(source: Unit, targets: Array[Unit], hostile: bool, color: Color) -> void:
	var actor := _find_actor(source)
	if actor == null:
		return
	var actors: Array[BattleActor] = []
	for u in targets:
		var target := _find_actor(u)
		if target != null and target.visible:
			actors.append(target)
	var strike := BattleStrike.new()
	add_child(strike)
	await strike.launch(actor, actors, hostile, color)

func _card_strike(card: CardInstance, caster: Unit, targets: Array[Unit], mirrored := false) -> void:
	var ctx := CardContext.new(_combat, caster, targets, card)
	ctx.mirrored = mirrored
	var victims: Array[Unit] = []
	var allies: Array[Unit] = []
	var tint := CardCombat.COL_SHIELD
	for effect in card.effects:
		if effect == null:
			continue
		if effect is EffHeal:
			tint = CardCombat.COL_HEAL
		for u in effect.resolve_targets(ctx):
			var group := victims if effect.deals_damage() or (_combat.is_enemy(u) != mirrored) else allies
			if not group.has(u):
				group.append(u)
	var hostile := not victims.is_empty()
	var recipients := victims if hostile else allies
	await _strike(caster if caster != null else _combat.front_hero(), targets if recipients.is_empty() else recipients, hostile, tint)

func _enemy_strike(enemy: Unit, move: EnemyMove, victim: Unit = null) -> void:
	var targets: Array[Unit] = []
	if victim != null:
		targets.append(victim)
	else:
		targets = _api.prepare(enemy, move)
	var hostile := victim != null or move.damage > 0 or move.status != "" or move.kind == EnemyMove.Kind.SWALLOW
	var action := move.title if move.title != "" else move.intent_text(_api.shown_damage(enemy, move))
	var caption := Label.new()
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.position = Vector2(420, 116)
	caption.size = Vector2(1080, 60)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.text = "%s  ·  %s" % [enemy.data.display_name, action]
	caption.add_theme_font_size_override("font_size", 32)
	caption.add_theme_color_override("font_color", move.intent_color().lightened(0.24))
	caption.add_theme_color_override("font_outline_color", Color("27132d"))
	caption.add_theme_constant_override("outline_size", 9)
	hud.add_child(caption)
	var tw := caption.create_tween()
	tw.tween_interval(0.54)
	tw.tween_property(caption, "modulate:a", 0.0, 0.15)
	tw.tween_callback(caption.queue_free)
	await _strike(enemy, targets, hostile, move.intent_color())

func _play_card(v: CardView, targets: Array[Unit]) -> void:
	var card := v.card
	var caster := _combat.hero_by_id(card.owner_id)
	_float_stack.clear()
	_busy = true
	_consume_card(v)
	await _card_strike(card, caster, targets)
	_stats.on_card_played(card, false)
	if card.id == "lure":
		Inventory_.remove_item(DungRun.LURE_ITEM, 1)
	_relics.before_card(card)
	_combat.play_card(card, caster, targets)
	_relics.after_card(_combat, card)
	_ults.gain(card.owner_id)
	_busy = false
	banter("card_played", {"actor": card.owner_id, "card": card.id, "card_kind": card.get_kind(), "card_cost": card.cost})
	_refresh_all_actors()
	if _tutorial != null:
		_tutorial.card_played()
		return
	_check_end()

## Добыча с врага: золото растёт с комнатой, опыт — от ранга врага и этажа, слизь со слизней,
## 10% на кварц. Золото и предметы выдаются сразу; опыт копится в забеге (_run.xp_gained)
## и начисляется в конце забега.
func _on_enemy_killed(enemy: Unit) -> void:
	if _tutorial != null:
		return
	var gold_gain := LOOT_GOLD_BASE + _room_index
	var rank := enemy.enemy_def.rank if enemy.enemy_def != null else "B"
	_stats.on_enemy_killed(enemy.enemy_def.id if enemy.enemy_def != null else enemy.data.id)
	var xp_gain := CardBalance.xp_for_kill(rank, _run.floor_no)
	if bool(enemy.ai.get("layer_elite", false)):
		gold_gain = roundi(float(gold_gain) * CardBalance.ELITE_GOLD_MULT)
		xp_gain = roundi(float(xp_gain) * CardBalance.ELITE_XP_MULT)
	DungRun.gain_gold(gold_gain)
	DungRun.run_gold_earned += gold_gain
	_run.xp_gained += xp_gain
	_room_loot["gold"] = int(_room_loot.get("gold", 0)) + gold_gain
	_room_loot["xp"] = int(_room_loot.get("xp", 0)) + xp_gain
	if enemy.enemy_def != null and enemy.enemy_def.drops_goop:
		_add_loot_item("slime_goop", 1)
	if _run.rng.randf() < LOOT_QUARTZ_CHANCE:
		_add_loot_item("quartz", 1)
	refresh_run_hud()

func _add_loot_item(item_id: String, amount: int) -> void:
	Inventory_.add_item(item_id, amount)
	var items: Dictionary = _room_loot["items"]
	items[item_id] = int(items.get(item_id, 0)) + amount

## Герой выбыл — его карты выходят из боя.
func _purge_cards_of(unit: Unit) -> void:
	var id := unit.data.id
	_deck.remove_owner_cards(id)
	_sleeve.remove_owner(id)
	for v in _hand_views.duplicate():
		if v.card.owner_id == id:
			_hand_views.erase(v)
			v.fly_to_and_free(_discard_pos())
	_layout_hand(true)
	_refresh_pile_buttons()
	_refresh_energy()

# --- Ход врагов --------------------------------------------------------------

func _on_end_turn_pressed() -> void:
	if not _can_act():
		return
	if _tutorial != null:
		if not _tutorial.can_end_turn():
			return
		_tutorial.wait_for_animation()
	_busy = true

	# 1. Рука уходит в сброс.
	_stats.cards_discarded_turn += _hand_views.size()
	_clear_hand_views()
	# Сработавшее очарование на своих (см. _auto_play_charmed) снимаем в конце хода игрока.
	for hero in _combat.alive_heroes():
		var hs: Dictionary = _combat.statuses.get(hero, {})
		if hs.has(CardStatuses.CHARM) and bool((hs[CardStatuses.CHARM] as Dictionary).get("spent", false)):
			hs.erase(CardStatuses.CHARM)
	# 2. Горение относится к ходу игрока и встречает ещё целый щит.
	await _wait(0.28)
	for unit in _combat.alive_enemies() + _combat.alive_heroes():
		if not CardCombat.is_alive(unit):
			continue
		var burning := _combat.has_status(unit, CardStatuses.BURN)
		if burning:
			_float_stack.clear()
			var actor := _find_actor(unit)
			if actor != null:
				var flame := BattleStrike.new()
				add_child(flame)
				flame.ignite(actor)
		_combat.end_player_turn(unit)
		if burning:
			_refresh_all_actors()
			await _wait(0.39)
	_relics.on_turn_end()
	_refresh_all_actors()
	refresh_run_hud()
	if _check_end():
		return
	if _cine.has_pending():
		await _run_boss_cinematics()
		if _ended or (_tutorial == null and not _in_combat):
			return

	_combat.enemy_phase = true
	_float_stack.clear()
	if SHIELD_EXPIRES_ON_NEW_TURN:
		_combat.clear_side_shields(true)
		_refresh_all_actors()
	if _combat.enemy_turn_start():
		_refresh_all_actors()
		await _wait(0.5)
		if _check_end():
			return
	await _cine.turn_zoom(true)

	# 3. Враги выполняют свои намерения (кто с приоритетом — раньше: кислотный снимает щиты
	#    до ударов остальных). Призванные в этот ход ходят со следующего.
	for enemy in _enemy_turn_order():
		if not CardCombat.is_alive(enemy):
			continue
		var move: EnemyMove = _combat.intents.get(enemy)
		if move == null:
			continue
		_float_stack.clear()
		if _combat.skips_turn(enemy):
			_float_for(enemy, "Пропуск хода", CardCombat.COL_STATUS)
			await _wait(0.35)
			continue
		var rival := _rival_config(enemy)
		if not rival.is_empty():
			await _rival_draw_card(enemy, rival)
			if not CardCombat.is_alive(enemy) or _ended:
				_enemy_drag_portrait.hide_portrait()
				continue
		if _combat.is_charmed(enemy):
			# Очарованный враг бьёт ближайшего союзника (следующего живого врага), если ход — удар.
			var victim := _combat.charm_victim(enemy)
			if victim == null or move.damage <= 0:
				if not rival.is_empty():
					_enemy_drag_portrait.hide_portrait()
				await _wait(0.35)
				continue
			await _enemy_strike(enemy, move, victim)
			for i in range(maxi(1, move.hits)):
				_combat.deal_damage(enemy, victim, EnemyApi.scaled(enemy, move.damage), false)
		else:
			await _enemy_strike(enemy, move)
			enemy.enemy_def.act(_api, enemy, move)
		_combat.intents.erase(enemy)
		_refresh_all_actors()
		if not rival.is_empty():
			await _wait(float(rival.get("after", 0.4)))
			_enemy_drag_portrait.hide_portrait()
		await _wait(0.55)
		if _combat.front_enemy() == null or _combat.alive_heroes().is_empty():
			await _cine.turn_zoom(false)
			if _check_end():
				return
		if _cine.has_pending():
			await _cine.turn_zoom(false)
			await _run_boss_cinematics()
			if _ended or (_tutorial == null and not _in_combat):
				return
			await _cine.turn_zoom(true)

	await _cine.turn_zoom(false)
	# 4. Конец раунда: длительные статусы теряют ход.
	_combat.end_round()

	# 5. Щиты героинь сгорают, новый ход: энергия, новые намерения, новая рука.
	if SHIELD_EXPIRES_ON_NEW_TURN:
		_combat.clear_side_shields(false)
	await _begin_player_turn()

# --- Окончание боя -----------------------------------------------------------

## Враг ходит «как игрок» (RIVAL_ENEMIES)? Настройки или {}.
func _rival_config(enemy: Unit) -> Dictionary:
	if enemy == null or enemy.enemy_def == null:
		return {}
	return RIVAL_ENEMIES.get(enemy.enemy_def.id, {})

## Картинка «вытаскивает карту» для врага-игрока.
## Фаза босса — своя картинка: fufu_enemy_drag_phase2.png и т.д. (CharacterPhases).
func _rival_drag_texture(enemy: Unit) -> Texture2D:
	var cid := enemy.enemy_def.char_id if enemy.enemy_def.char_id != "" else enemy.enemy_def.id
	for p in RIVAL_DRAG_PATHS:
		var path := String(p) % [cid, cid]
		if ResourceLoader.exists(path):
			return CharacterPhases.texture(load(path) as Texture2D, CharacterPhases.phase_of(enemy))
	return null

## Враг-игрок «тянет карту»: справа выезжает портрет, пауза think — потом удар.
func _rival_draw_card(enemy: Unit, cfg: Dictionary) -> void:
	_enemy_drag_portrait.show_texture(_rival_drag_texture(enemy), "rival:%s#%d" % [enemy.enemy_def.id, CharacterPhases.phase_of(enemy)])
	await _wait(float(cfg.get("think", 0.8)))

## Порядок хода врагов: сначала ходы с приоритетом, дальше — по строю.
func _enemy_turn_order() -> Array[Unit]:
	var rows: Array = []
	var alive := _combat.alive_enemies()
	for i in range(alive.size()):
		var move: EnemyMove = _combat.intents.get(alive[i])
		rows.append([-(move.priority if move != null else 0), i, alive[i]])
	rows.sort()
	var out: Array[Unit] = []
	for r in rows:
		out.append(r[2])
	return out

## Нет живых слева/справа -> поражение/победа/ничья.
## Возвращает true, если дальше ход продолжать нельзя (переход в комнату или конец боя).
func _check_end() -> bool:
	if _ended:
		return true
	var left_alive := not _combat.alive_heroes().is_empty()
	var right_alive := _combat.front_enemy() != null
	if left_alive and right_alive:
		return false
	# Героиня ещё отвечает на вопрос поимки — конец боя после ответа.
	if _quiz_open:
		_end_after_quiz = true
		return true

	# Квестовый бой (Фуфу и воин): квест засчитан при любом исходе.
	if String(_run.room(_room_index).get("kind", "")) == "quest":
		_finish_quest_room(_run.room(_room_index))

	# В сценарии босс может быть промежуточным. В Endless последней комнаты нет.
	if left_alive and not _run.is_last(_room_index):
		_busy = true
		_on_room_cleared()
		return true

	var is_draw := not left_alive and not right_alive
	_finish_run(left_alive and not is_draw, is_draw)
	return true

# --- Админ-панель (CardBattleAdmin) ----------------------------------------

func admin_can_act() -> bool:
	return not _ended and not _busy

func admin_heal(heroes: bool) -> void:
	if _ended:
		return
	_float_stack.clear()
	for u in (left_team if heroes else right_team):
		if CardCombat.is_alive(u):
			_combat.heal(u, u.max_hp - u.hp)
	_refresh_all_actors()

func admin_set_kill_mode(on: bool) -> void:
	_admin_kill_mode = on and admin_can_act()
	if _admin_kill_mode:
		_admin_pick = ""
	_admin.show_pick_mode("kill" if _admin_kill_mode else _admin_pick)

## Режим выбора цели для «Нанести урон» ("damage") и «Захватить» ("capture"); "" — выключить.
func admin_set_pick_mode(mode: String) -> void:
	_admin_pick = mode if admin_can_act() else ""
	if _admin_pick != "":
		_admin_kill_mode = false
	_admin.show_pick_mode("kill" if _admin_kill_mode else _admin_pick)

## Нанести ровно amount урона (сначала по щиту, как обычный удар; статусы не учитываются).
func admin_damage(u: Unit, amount: int) -> void:
	if not CardCombat.is_alive(u) or not admin_can_act() or amount <= 0:
		return
	_float_stack.clear()
	_combat.apply_damage(u, amount)
	_refresh_all_actors()
	_check_end()

## Захватить врага без приманки: как будто его добила приманка (правила те же: слизни не ловятся,
## Фуфу — только после первой победы над ней).
func admin_capture(u: Unit) -> void:
	if not CardCombat.is_alive(u) or not right_team.has(u) or not admin_can_act():
		return
	_float_stack.clear()
	admin_kill(u)

## Мгновенно убить юнита (щит не спасает). Добыча и выбывание карт — как при обычной смерти.
func admin_kill(u: Unit, check_end: bool = true) -> void:
	if not CardCombat.is_alive(u) or not admin_can_act():
		return
	_float_stack.clear()
	_combat.remove_shield(u)
	_combat.apply_damage(u, u.hp)
	_refresh_all_actors()
	if check_end:
		_check_end()

func admin_clear_room() -> void:
	if not admin_can_act():
		return
	for e in _combat.alive_enemies():
		admin_kill(e, false)
	_check_end()

func admin_lose() -> void:
	if not admin_can_act():
		return
	for h in _combat.alive_heroes():
		admin_kill(h, false)
	_check_end()

## Админ: воскресить всех павших союзников (полное HP); их карты возвращаются в колоду добора.
func admin_revive_allies() -> void:
	if _ended:
		return
	var revived: Array[String] = []
	for u in left_team:
		if u != null and u.is_dead:
			u.is_dead = false
			u.hp = u.max_hp
			_combat.statuses.erase(u)
			revived.append(u.data.id)
			var a := _find_actor(u)
			if a != null:
				if a.sprite != null:
					a.sprite.visible = true
					a.sprite.modulate = Color.WHITE
				CardActorFx.start_idle(a)
	if revived.is_empty():
		return
	for c in _build_battle_deck():
		if revived.has(c.owner_id):
			_deck.draw_pile.append(c)
	_deck.draw_pile.shuffle()
	_ults.refresh()
	_refresh_pile_buttons()
	_refresh_all_actors()

## Админ: сразу в комнату босса (последняя комната забега). Не в ход врагов.
func admin_go_to_boss() -> void:
	if not _run.scenario.definition.is_empty() or _tutorial != null or DialogueManager_.is_showing() or _ended or _combat.enemy_phase or _cine_running:
		return
	for e in _combat.alive_enemies():
		enemy_vanish(e)
	# Окна забега (выбор комнаты, событие, добыча) — закрыть.
	if _ui_layer != null:
		for c in _ui_layer.get_children():
			if c is RoomCardHand or c is EventScreen or c is LootPopup:
				c.queue_free()
	_banter.stop()
	_run.pending_choices.clear()
	_busy = true
	_run.index = _run.total_rooms() - 1
	var target := _run.make_room(_run.index)
	_run.rooms[_run.index] = target
	if _run.is_campaign():
		await _before_boss()
	await _start_room(_run.index)

func admin_charge_ults() -> void:
	if _ended:
		return
	_ults.charge_all()
	_ults.refresh()

# --- Сброс карты на выбор ----------------------------------------------------

func _on_discard_requested(count: int) -> void:
	_set_discard_left(_discard_left + count)

func _set_discard_left(n: int) -> void:
	_discard_left = mini(n, _hand_views.size()) if n > 0 else 0
	if _discard_prompt == null:
		_discard_prompt = Label.new()
		_discard_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_discard_prompt.position = Vector2(560, 760)
		_discard_prompt.size = Vector2(800, 40)
		_discard_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_discard_prompt.add_theme_font_size_override("font_size", 28)
		_discard_prompt.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
		_discard_prompt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
		_discard_prompt.add_theme_constant_override("outline_size", 8)
		hud.add_child(_discard_prompt)
	_discard_prompt.visible = _discard_left > 0
	if _discard_left > 0:
		_discard_prompt.text = "Выберите карту для сброса" if _discard_left == 1 else "Выберите карты для сброса: %d" % _discard_left

func _discard_from_hand(v: CardView) -> void:
	if not _deck.discard_card(v.card):
		return
	_hand_views.erase(v)
	_stats.cards_discarded_effect += 1
	v.fly_to_and_free(_discard_pos())
	_layout_hand(true)
	_refresh_pile_buttons()
	_refresh_energy()
	_set_discard_left(_discard_left - 1)

const AFTER_RUN_FLAG := "pending_after_run"

## VN прерывает переход, пока игрок не закончит диалог. Повторные приветствия
## выбираются отдельно и не заменяют первое знакомство.
func _play_story(d: Dictionary) -> bool:
	if d.is_empty():
		return false
	var lines := StoryDialogueDB_.resolve_lines(d)
	if lines.is_empty():
		return false
	_set_battle_ui(false)
	await _show_lines_and_wait(lines)
	StoryState_.mark_dialogue_seen(String(d.get("id", "")))
	StoryDialogueDB_.apply_effects(d.get("on_finish", {}))
	return true

func _first_meeting_pending(id: String) -> bool:
	# Учитываем прохождения из предыдущих сборок.
	return not UnitRoster_.boss_defeated(id) and not StoryState_.has_seen_dialogue("elite_intro_" + id) \
		and not StoryState_.has_seen_dialogue("boss_meet_" + id)

func _play_first_meeting(id: String) -> bool:
	if not _first_meeting_pending(id):
		return false
	return await _play_story(StoryDialogueDB_.pick_npc_dialogue(id, "boss_meet"))

func _before_boss() -> void:
	var id := _run.boss_character_id()
	if _first_meeting_pending(id):
		await _play_story(StoryDialogueDB_.pick_npc_dialogue(id, "boss_before"))

func _finish_run(victory: bool, is_draw: bool) -> void:
	_set_discard_left(0)
	_ended = true
	_in_combat = false
	_busy = true
	_end_victory = victory
	_refresh_all_actors()
	var room := _run.room(_room_index)
	if victory and _tutorial == null:
		DungRun.rooms_cleared = _room_index + 1
	if victory and room.kind not in ["event", "story"]:
		_stats.battles_won += 1
	var outcome := "on_victory" if victory else ("on_draw" if is_draw else "on_defeat")
	await _scenario_action(room.get("scripted", {}), "on_clear" if victory else outcome)
	await _scenario_action(_run.scenario.definition, outcome)
	if _tutorial == null:
		_count_run_stats(victory, is_draw)
	var boss_win := victory and String(_run.room(_room_index).get("kind", "")) == "boss"
	if boss_win and _tutorial == null and _run.is_campaign() and UnitRoster_ != null:
		var boss_id := _run.boss_character_id()
		var first_win := not UnitRoster_.boss_defeated(boss_id)
		var recruited := not UnitRoster_.has_unit(boss_id)
		UnitRoster_.unlock_boss_once(boss_id)
		DungRun.complete_layer(_run.layer)
		if recruited:
			_captured_lines.append("%s — теперь в отряде!" % StoryDialogueDB_.get_character_name(boss_id))
		if first_win:
			await _wait(0.6)
			_clear_hand_views()
			await _play_story(StoryDialogueDB_.pick_npc_dialogue(boss_id, "boss_victory"))
	var level_before := maxi(1, DungRun.party_level)
	var xp_before := int(DungRun.xp)
	# Поражение без опыта — в копилку доступа к админ-панелям (AdminAccess).
	if not victory and not is_draw and _tutorial == null:
		AdminAccess.note_loss(int(_run.xp_gained))
	var summary := _apply_run_progress()
	if _run.endless and _tutorial == null:
		summary.insert(0, _endless_record_line())
	# В хабе после забега могут сыграть сцены типа "after_run" (например, утро с Фуфу на 10 доверия).
	if StoryState_ != null and _tutorial == null:
		StoryState_.set_flag(AFTER_RUN_FLAG)
	for line in _captured_lines:
		summary.append(line)
	_show_end_overlay(victory, is_draw)
	_show_run_summary(summary)
	# Полоска опыта поверх картинки: проявляется, заполняется и гаснет.
	var xp_bar := CardXpBar.new()
	xp_bar.position = Vector2((1920.0 - CardXpBar.PANEL_SIZE.x) * 0.5, 36)
	end_overlay.add_child(xp_bar)
	xp_bar.play(level_before, xp_before, _run.xp_gained, _run.floor_no)

## Общая статистика сохранения (GameStats, окно «Статистика» в паузе) — итоги этого забега.
func _count_run_stats(victory: bool, is_draw: bool) -> void:
	if victory and not _run.endless:
		GameStats.add(GameStats.RUNS_WON)
	elif not victory and not is_draw:
		GameStats.add(GameStats.RUNS_LOST)
	GameStats.add(GameStats.BATTLES_WON, _stats.battles_won)
	GameStats.add(GameStats.CARDS, _stats.cards_played)
	GameStats.add(GameStats.TURNS, _stats.turns)
	GameStats.add(GameStats.GOLD, maxi(0, DungRun.gold - _stats.gold_start))
	for id in _stats.kills_by_enemy:
		var n := int(_stats.kills_by_enemy[id])
		GameStats.add(GameStats.ENEMIES, n)
		var def := EnemyDefs.get_def(String(id))
		if def != null and (def.is_boss() or (_run.is_campaign() and victory and String(id) == _run.boss_enemy_id())):
			GameStats.add(GameStats.BOSSES, n)

## Бесконечный забег закончился: записать рекорд (EndlessRun.submit) — строка для итога.
func _endless_record_line() -> String:
	var rec := EndlessRun.make_record(_room_index + 1)
	if EndlessRun.submit(rec):
		return "Новый рекорд бесконечного забега: комната %d!" % (_room_index + 1)
	return "Бесконечный забег: комната %d. Рекорд — %s" % [_room_index + 1, EndlessRun.record_text(DungRun.endless_best)]

## Конец забега (победа или поражение): опыт отряду и доверие героиням из отряда.
## Возвращает строки итога для экрана конца.
func _apply_run_progress() -> PackedStringArray:
	var lines := PackedStringArray()
	var res: Dictionary = DungRun.apply_run_xp(_run.xp_gained, _run.floor_no)
	var xp_line := "Опыт отряда: +%d" % int(res.get("gained", 0))
	if int(res.get("levels", 0)) > 0:
		xp_line += " — уровень %d!" % int(res.get("level", 1))
	else:
		xp_line += " (уровень %d, %d/%d)" % [int(res.get("level", 1)), DungRun.xp, DungRun.xp_to_next_level()]
	if bool(res.get("capped", false)):
		xp_line += "\nПотолок этажа: уровень %d" % CardBalance.level_cap(_run.floor_no)
	lines.append(xp_line)
	if UnitRoster_ != null:
		for id in DungRun.party_ids:
			var data: CharacterData = CharDB.get_by_id(String(id)) if String(id) != "" else null
			if data == null:
				continue
			var before := UnitRoster_.get_relationship(data.id)
			# Настроение (Mood): радостная — больше доверия, грустная — меньше; после забега — повеселела.
			var mood := Mood.state(data.id)
			var gain := roundi(CardBalance.TRUST_PER_RUN * Mood.battle_trust_mult(data.id))
			UnitRoster_.add_trust(data.id, gain)
			Mood.on_run(data.id)
			var after := UnitRoster_.get_relationship(data.id)
			var t := "%s: доверие +%d" % [data.display_name, gain]
			if Mood.has_mood(data.id) and mood != Mood.NEUTRAL:
				t += " (настроение %s)" % String(Mood.NAMES.get(mood, ""))
			if after > before:
				t += " — уровень отношений %d!" % after
			lines.append(t)
	return lines

## Итог забега: панель со статистикой (CardRunStats) поверх картинки победы/поражения.
## Сначала панель скрыта; кнопка под «КОНЧИТЬ» показывает/прячет её.
const STATS_RECT := Rect2(60, 190, 1500, 860)
## «Показать / скрыть статистику» на экране конца забега — в левом верхнем углу.
const STATS_TOGGLE_RECT := Rect2(24, 24, 300, 64)

func _show_run_summary(lines: PackedStringArray) -> void:
	if _stats_panel == null:
		_stats_panel = PanelContainer.new()
		_stats_panel.position = STATS_RECT.position
		_stats_panel.size = STATS_RECT.size
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0.07, 0.03, 0.10, 0.86)
		bg.set_corner_radius_all(18)
		bg.set_border_width_all(2)
		bg.border_color = Color(1.0, 0.85, 0.55, 0.35)
		bg.content_margin_left = 24
		bg.content_margin_right = 24
		bg.content_margin_top = 16
		bg.content_margin_bottom = 16
		_stats_panel.add_theme_stylebox_override("panel", bg)
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_stats_panel.add_child(scroll)
		var text := RichTextLabel.new()
		text.name = "RunSummary"
		text.bbcode_enabled = true
		text.fit_content = true
		text.scroll_active = false
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.add_theme_font_size_override("normal_font_size", 20)
		text.add_theme_font_size_override("bold_font_size", 20)
		text.add_theme_color_override("default_color", Color(0.96, 0.93, 1.0))
		text.add_theme_constant_override("table_h_separation", 18)
		scroll.add_child(text)
		end_overlay.add_child(_stats_panel)
		_stats_toggle = Button.new()
		_stats_toggle.position = STATS_TOGGLE_RECT.position
		_stats_toggle.size = STATS_TOGGLE_RECT.size
		_stats_toggle.focus_mode = Control.FOCUS_NONE
		GameUi.style_button(_stats_toggle, 22)
		_stats_toggle.pressed.connect(func() -> void: _set_stats_hidden(not _stats_hidden))
		end_overlay.add_child(_stats_toggle)
	var label := _stats_panel.find_child("RunSummary", true, false) as RichTextLabel
	var rooms := "Комнат пройдено: %d / %d" % [_room_index + (1 if _end_victory else 0), _run.total_rooms()]
	if _run.endless:
		rooms = "Бесконечный забег: комната %d" % (_room_index + 1)
	label.text = _stats.to_bbcode(_relics, lines, DungRun.gold, rooms)
	# Сначала — только картинка победы/поражения; статистика — по кнопке в углу.
	_set_stats_hidden(true)

func _set_stats_hidden(hidden: bool) -> void:
	_stats_hidden = hidden
	if _stats_panel != null:
		_stats_panel.visible = not hidden
	if _stats_toggle != null:
		_stats_toggle.text = "Показать статистику" if hidden else "Скрыть статистику"
	end_text.visible = not hidden

func _show_end_overlay(victory: bool, is_draw: bool) -> void:
	end_overlay.visible = true
	# Экран победы / поражения — музыка главного меню (moments.run_end в data/audio/music.json).
	var music := get_node_or_null("/root/Music_")
	if music != null:
		music.call("play_moment", "run_end")
	if is_draw:
		end_text.text = "Ничья"
		end_image.texture = null
		return
	if victory:
		end_text.text = "УФФ ПОЛЕГЧЕ, КОВБОЙ <3"
		end_image.texture = VICTORY_TEXTURE
		GalleryData.mark_seen_texture(VICTORY_TEXTURE)
	else:
		end_text.text = "ЧЁ ЗА ТЕНТАКЛИ КАКОЙ ХЕНТАЙ"
		end_image.texture = DEFEAT_TEXTURE
		GalleryData.mark_seen_texture(DEFEAT_TEXTURE)

func _on_end_button_pressed() -> void:
	if not _ended:
		return
	FarmState_.advance_day()
	SceneRouter_.go_to_hub()

func _on_exit_pressed() -> void:
	if _tutorial != null:
		_busy = true
		_ended = true
		_tutorial.finish(false)
		return
	if _banter != null:
		_banter.stop()
	SceneRouter_.go_to_setup()

# --- Оглушение и очарование героинь ------------------------------------------

## Карта героини, которая сейчас не может действовать (оглушена или проглочена).
func _card_blocked(card: CardInstance) -> bool:
	if card.owner_id == "":
		return false
	return _combat.hero_disabled(_combat.hero_by_id(card.owner_id))

## Очарованная героиня: при раздаче её карты в руке сами разыгрываются против своих —
## урон по союзницам, щиты и лечение врагам. Энергия не тратится, очарование спадает.
func _auto_play_charmed() -> void:
	for hero in _combat.alive_heroes():
		if not _combat.has_status(hero, CardStatuses.CHARM):
			continue
		var charm_state: Dictionary = _combat.statuses.get(hero, {}).get(CardStatuses.CHARM, {})
		if bool(charm_state.get("spent", false)):
			continue
		var own: Array[CardView] = []
		for v in _hand_views:
			if v.card.owner_id == hero.data.id:
				own.append(v)
		if not own.is_empty():
			_float_stack.clear()
			_float_for(hero, "Очарование: карты разыгрываются сами!", Color(1.0, 0.55, 0.85), 30)
			await _wait(0.45)
		for v in own:
			if not CardCombat.is_alive(hero) or _ended:
				break
			if not _hand_views.has(v):
				continue
			_float_stack.clear()
			var targets := _mirrored_targets(v.card, hero)
			_hand_views.erase(v)
			_deck.play_card(v.card)
			if v.card.exhaust:
				v.burn_and_free()
			else:
				v.play_and_free()
			_layout_hand(true)
			_refresh_pile_buttons()
			if not targets.is_empty():
				var spell := v.card
				await _card_strike(spell, hero, targets, true)
				_stats.on_card_played(spell, false)
				_combat.play_card(spell, hero, targets, true)
			_refresh_all_actors()
			_refresh_energy()
			await _wait(0.55)
			if _check_end():
				return
		# Очарование уже сработало, но значок висит до конца хода игрока — чтобы было видно,
		# почему карты разыгрались сами. Снимается по «Завершить ход».
		charm_state["spent"] = true
		_refresh_all_actors()

## Цели зеркальной карты: «по врагу» -> по союзнице (не по себе, если есть другие),
## «союзнице/себе» -> переднему врагу.
func _mirrored_targets(card: CardInstance, caster: Unit) -> Array[Unit]:
	var out: Array[Unit] = []
	var allies := _combat.targetable_heroes()
	match card.target:
		CardInstance.Target.ALL_ENEMIES:
			out = allies
		CardInstance.Target.CHOSEN_ENEMY, CardInstance.Target.FRONT_ENEMY:
			for i in range(allies.size() - 1, -1, -1):
				if allies[i] != caster:
					out.append(allies[i])
					break
			if out.is_empty() and CardCombat.is_alive(caster):
				out.append(caster)
		_:
			var e := _combat.front_enemy()
			if e != null:
				out.append(e)
	return out

# --- Враги: призыв, исчезновение, проглатывание (зовёт EnemyApi) -----------

## Свободный слот врага: слот near (если он уже мёртв), иначе первый слот с мёртвым, иначе новый.
func _free_enemy_slot(near: Unit) -> int:
	var near_idx := right_team.find(near) if near != null else -1
	if near_idx >= 0 and not CardCombat.is_alive(near):
		return near_idx
	for i in range(right_team.size()):
		if not CardCombat.is_alive(right_team[i]) and i != near_idx:
			return i
	if right_team.size() < mini(ENEMY_SLOTS, _right_world_slots.size()):
		return right_team.size()
	return -1

func enemy_summon(ids: Array, hp: int, near: Unit) -> Array[Unit]:
	var out: Array[Unit] = []
	for id in ids:
		var def := EnemyDefs.get_def(String(id))
		if def == null:
			continue
		var idx := _free_enemy_slot(near)
		if idx < 0:
			break
		var u := def.make_unit(_run.floor_no, _run.rng, hp, _run.power_mult(_room_index))
		_apply_layer_enemy_balance(u, _run.room(_room_index), hp)
		var slot := _right_world_slots[idx]
		if idx < right_team.size():
			var old := right_team[idx]
			var old_actor := _find_actor(old)
			if old_actor != null:
				right_actors.erase(old_actor)
			_actor_of.erase(old)
			_combat.intents.erase(old)
			right_team[idx] = u
		else:
			right_team.append(u)
		_clear_slot(slot)
		var actor := _spawn_actor(slot, u, false)
		right_actors.append(actor)
		CardActorFx.start_idle(actor)
		actor.scale = Vector2(0.2, 0.2)
		actor.create_tween().tween_property(actor, "scale", Vector2.ONE * (1.35 if actor.is_boss else 1.0), 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_combat.roll_intent(_api, u)
		_float_for(u, def.title, CardCombat.COL_STATUS, 22)
		out.append(u)
	_refresh_all_actors()
	return out

## Враг исчезает без смерти и добычи (блёба поделилась, призванные ушли вместе с Фуфу).
func enemy_vanish(u: Unit) -> void:
	if u == null or u.is_dead:
		return
	u.is_dead = true
	u.hp = 0
	_combat.statuses.erase(u)
	_combat.remove_shield(u)
	_combat.intents.erase(u)
	var actor := _find_actor(u)
	if actor != null:
		# Актёр больше не обновляется (иначе update_visual снова показал бы его серым).
		right_actors.erase(actor)
		_actor_of.erase(u)
		CardActorFx.stop_idle(actor)
		var t := actor.create_tween()
		t.tween_property(actor, "modulate:a", 0.0, 0.3)
		t.tween_callback(actor.queue_free)

## Проглоченная героиня пропадает со сцены (подписи и HP остаются).
func enemy_set_hero_hidden(hero: Unit, hidden: bool) -> void:
	var actor := _find_actor(hero)
	if actor != null and actor.sprite != null:
		actor.sprite.visible = not hidden
	_refresh_all_actors()

func enemy_reroll(u: Unit) -> void:
	_combat.roll_intent(_api, u)
	_refresh_actor(_find_actor(u))

# --- Ультимейты --------------------------------------------------------------

func _on_ult_pressed(btn: UltButton) -> void:
	if _tutorial != null and not _tutorial.can_ult():
		return
	if not _can_act():
		return
	var hero := btn.unit
	if hero == null or hero.is_dead or not btn.is_ready():
		return
	if _combat.hero_disabled(hero):
		CardActorFx.spawn_float_text(hud, btn.global_position + Vector2(60, 0), "Не может действовать", CardCombat.COL_STATUS, 22)
		return
	var ult := _ults.ult_of(hero.data.id)
	if ult == null:
		return
	var targets := _ult_targets(ult, hero)
	if targets.is_empty():
		return

	if _tutorial != null:
		_tutorial.wait_for_animation()
	_ults.spend(hero.data.id)
	_refresh_all_actors()
	var splash_tex := CardUltSplash.splash_for(hero.data)
	if splash_tex != null:
		# Заставка: пока она на экране, ход стоит; эффекты ульты — после неё, чтобы были видны цифры.
		_busy = true
		var splash := CardUltSplash.new()
		add_child(splash)
		splash.play(splash_tex)
		await splash.finished
		_busy = false
		# Пока шла заставка, цель могла смениться (например, уже некого бить) — пересчитаем.
		if ult.target != CardInstance.Target.SELF:
			targets = _ult_targets(ult, hero)
	else:
		CardActorFx.show_banner(hud, "%s — %s" % [hero.data.display_name, ult.title], ult.color.lightened(0.45))
	_float_stack.clear()
	_busy = true
	await _card_strike(ult, hero, targets)
	banter("ult", {"actor": hero.data.id, "card": ult.id, "card_kind": "ult", "card_cost": ult.cost})
	_stats.on_card_played(ult, true)
	_relics.before_card(ult)
	_combat.play_card(ult, hero, targets)
	_relics.after_card(_combat, ult)
	_busy = false
	_refresh_all_actors()
	if _tutorial != null:
		await _tutorial_ambush(hero)
		return
	_check_end()

func _ult_targets(ult: CardInstance, hero: Unit) -> Array[Unit]:
	var targets: Array[Unit] = []
	match ult.target:
		CardInstance.Target.ALL_ENEMIES:
			targets.assign(_combat.alive_enemies())
		CardInstance.Target.SELF:
			targets.append(hero)
		_:
			var front := _combat.front_enemy()
			if front != null:
				targets.append(front)
	return targets

# --- Забег: HUD, лагерь между комнатами, награды ----------------------------

## Плашка золота слева сверху (assets/ui/buttons/goldStatus.png — та же, что в лавке).
const GOLD_PLATE := "res://assets/ui/buttons/goldStatus.png"
const GOLD_PLATE_RECT := Rect2(14, 10, 220, 79)

func _build_run_hud() -> void:
	# Золото — плашка интерфейса с монеткой (как в лавке и на подготовке), число на ней.
	var plate := TextureRect.new()
	plate.name = "GoldStatus"
	plate.texture = load(GOLD_PLATE) as Texture2D if ResourceLoader.exists(GOLD_PLATE) else null
	plate.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	plate.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.position = GOLD_PLATE_RECT.position
	plate.size = GOLD_PLATE_RECT.size
	hud.add_child(plate)
	_gold_label = Label.new()
	_gold_label.position = Vector2(GOLD_PLATE_RECT.size.x * 0.33, 0)
	_gold_label.size = Vector2(GOLD_PLATE_RECT.size.x * 0.6, GOLD_PLATE_RECT.size.y)
	_gold_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_gold_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gold_label.add_theme_font_size_override("font_size", 30)
	_gold_label.add_theme_color_override("font_color", Color(1, 0.95, 0.8, 1))
	_gold_label.add_theme_color_override("font_outline_color", Color(0.2, 0.08, 0.02, 1))
	_gold_label.add_theme_constant_override("outline_size", 5)
	plate.add_child(_gold_label)

	_buff_bar = CardBuffBar.new()
	_buff_bar.position = Vector2(24, GOLD_PLATE_RECT.end.y + 8.0)
	hud.add_child(_buff_bar)
	_buff_bar.entry_pressed.connect(_on_buff_pressed)
	_potion_bar = CardBuffBar.new()
	_potion_bar.name = "PotionBar"
	_potion_bar.position = POTION_BAR_POS
	_potion_bar.icon_size = POTION_ICON
	_potion_bar.tip_above = true
	hud.add_child(_potion_bar)
	_potion_bar.entry_pressed.connect(_on_buff_pressed)

	# Постоянный счётчик прогресса забега сверху по центру.
	_progress = RunProgress.new()
	_progress.position = Vector2(0, 14)
	_progress.size = Vector2(1920, 30)
	hud.add_child(_progress)

func refresh_run_hud() -> void:
	if _gold_label == null:
		return
	if _progress != null:
		_progress.setup(_run.total_rooms(), _room_index)
	var text := str(DungRun.gold)
	_gold_label.text = text
	if _buff_bar != null and _relics != null:
		var all := _buff_entries()
		_potion_bar.set_entries(all.filter(func(d: Dictionary) -> bool: return bool(d.get("potion", false))))
		var effects := all.filter(func(d: Dictionary) -> bool: return not bool(d.get("potion", false)))
		_buff_bar.set_entries(effects)
		if _tutorial == null:
			_flights.globals(effects)

# --- Приманка ----------------------------------------------------------------

## Приманка добила врага (или добили «на крючке»). Героиня (у врага есть char_id) сначала задаёт
## вопрос (data/capture/questions.json): ответили как надо — попадает в отряд, а если уже есть — копия;
## не так — сбегает. Фуфу ловится только после первой победы над ней.
func _on_lure_kill(u: Unit) -> void:
	var def := u.enemy_def
	var char_id := def.char_id if def != null else ""
	if char_id == "" or CharDB.get_by_id(char_id) == null:
		_float_for(u, "Слизни не ловятся", CardCombat.COL_STATUS, 26)
		return
	if _run.room().has("scripted") and not UnitRoster_.has_unit(char_id):
		_float_for(u, "Её пока не поймать…", CardCombat.COL_STATUS, 26)
		return
	if def.is_boss() and not UnitRoster_.boss_defeated(char_id):
		_float_for(u, "Её пока не поймать…", CardCombat.COL_STATUS, 26)
		return
	var hero_name := (CharDB.get_by_id(char_id) as CharacterData).display_name
	if not _ask_capture_question(u, char_id, hero_name):
		_capture(u, char_id, hero_name)

func _capture(u: Unit, char_id: String, hero_name: String) -> void:
	GameStats.add(GameStats.CAPTURES)
	if UnitRoster_.has_unit(char_id):
		var dupe_id := UnitRoster_.add_copy(char_id)
		_float_for(u, "Копия: %s!" % hero_name, Color(1.0, 0.6, 0.85), 32)
		var dupe_def := CardLibrary.def_by_id(dupe_id) if dupe_id != "" else null
		if dupe_def != null:
			_captured_lines.append("Поймана копия: %s — дубль карты «%s» (можно взять в колоду вторую такую же)" % [hero_name, dupe_def.title])
		else:
			_captured_lines.append("Поймана копия: %s (дубли всех карт уже есть)" % hero_name)
	else:
		UnitRoster_.unlock_unit(char_id)
		_float_for(u, "Поймана: %s!" % hero_name, Color(1.0, 0.6, 0.85), 34)
		banter("capture", {"target": char_id, "enemy": u.data.id, "enemy_name": hero_name})
		_captured_lines.append("Поймана: %s — теперь в отряде!" % hero_name)
	_give_hero_dupe()

## ВРЕМЕННО: за любую пойманную героиню Ведьмочка или Воин получает дубль случайной карты
## (UnitRoster.add_random_hero_dupe).
func _give_hero_dupe() -> void:
	var got := UnitRoster_.add_random_hero_dupe()
	if got.is_empty():
		return
	var card_def := CardLibrary.def_by_id(String(got["card"]))
	if card_def != null:
		_captured_lines.append("%s: дубль карты «%s»" % [StoryDialogueDB_.get_character_name(String(got["unit"])), card_def.title])

# --- Вопрос при поимке -------------------------------------------------------
## data/capture/questions.json: героиня задаёт один случайный вопрос, ответы перемешаны.
## Пока открыт вопрос, бой не заканчивается (_check_end ждёт ответа).
const CAPTURE_QUESTIONS := "res://data/capture/questions.json"
var _quiz_open := false
var _end_after_quiz := false

## Вопрос героини: {"text", "answers": [{"text", "ok", "reply"}]}; нет — {}.
func _capture_question(char_id: String) -> Dictionary:
	if not FileAccess.file_exists(CAPTURE_QUESTIONS):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(CAPTURE_QUESTIONS))
	if not (data is Dictionary):
		return {}
	var qs: Dictionary = (data as Dictionary).get("questions", {})
	var list: Array = qs.get(char_id, qs.get("*", []))
	return list[randi() % list.size()] if not list.is_empty() else {}

## Задать вопрос. false — вопроса нет (ловим сразу).
func _ask_capture_question(u: Unit, char_id: String, hero_name: String) -> bool:
	var q := _capture_question(char_id)
	if q.is_empty() or DialogueManager_ == null or StoryDialogueDB_ == null:
		return false
	var answers: Array = (q.get("answers", []) as Array).duplicate()
	answers.shuffle()
	var result := {"ok": false}
	var choices: Array = []
	for a in answers:
		if not (a is Dictionary):
			continue
		var reply: Array = []
		if String(a.get("reply", "")) != "":
			reply = StoryDialogueDB_.resolve_lines({"id": "capture_" + char_id, "npc": char_id,
				"lines": [{"speaker": char_id, "text": String(a["reply"])}]})
		choices.append({"text": String(a.get("text", "")), "lines": reply,
			"then": _set_quiz_result.bind(result, bool(a.get("ok", false)))})
	var lines := StoryDialogueDB_.resolve_lines({"id": "capture_" + char_id, "npc": char_id,
		"lines": [{"speaker": char_id, "text": String(q.get("text", ""))}]})
	if lines.is_empty():
		return false
	lines[lines.size() - 1]["choices"] = choices
	_float_for(u, "Клюнула!", Color(1.0, 0.6, 0.85), 30)
	_quiz_open = true
	DialogueManager_.show_sequence(lines, _on_capture_answered.bind(u, char_id, hero_name, result))
	return true

func _set_quiz_result(result: Dictionary, ok: bool) -> void:
	result["ok"] = ok

func _on_capture_answered(u: Unit, char_id: String, hero_name: String, result: Dictionary) -> void:
	_quiz_open = false
	if bool(result.get("ok", false)):
		_capture(u, char_id, hero_name)
	else:
		_float_for(u, "Сбежала!", CardCombat.COL_STATUS, 30)
		_captured_lines.append("Не вышло уговорить: %s — сбежала." % hero_name)
	if _end_after_quiz:
		_end_after_quiz = false
		_check_end()

# --- Строка зелий и баффов ---------------------------------------------------

func _buff_entries() -> Array:
	var out: Array = []
	for i in range(_potions.size()):
		var pid := _potions[i]
		if pid == "":
			out.append({"key": "potion:%d" % i, "potion": true, "empty": true, "title": "Пустой слот зелья",
				"desc": "Зелья выбираются перед забегом (до двух). "})
			continue
		var item_id := RunItems.get_potion_item_id(pid)
		out.append({"key": "potion:%d" % i, "potion": true, "icon": Inventory_.get_item_icon(item_id),
			"title": RunItems.get_potion_name(pid), "desc": RunItems.get_potion_desc(pid) + "\nНажмите, чтобы выпить (в свой ход)."})
	# Усталость — рядом с посохами и едой.
	if DungRun.run_fatigue > 0:
		out.append({"key": FATIGUE_KEY, "icon": load(FATIGUE_ICON) as Texture2D if ResourceLoader.exists(FATIGUE_ICON) else null,
			"title": "Усталость" if DungRun.run_fatigue == 1 else "Сильная усталость",
			"desc": "Ушли в подземелье не выспавшись. Максимум энергии на ход: %d.\nВыспитесь дома, чтобы снять." % max_energy()})
	for id in _relics.items:
		out.append({"key": id, "icon": Inventory_.get_item_icon(id), "title": RunItems.get_item_name(id),
			"desc": RunItems.get_item_desc(id), "stats": _relics.stats_text(id)})
	if _run.white_charges > 0 or _relics.white_active:
		out.append({"key": CardRelics.STATUE_WHITE, "icon": _statue_icon("statue_white"), "badge": str(_run.white_charges),
			"title": "Дар белой статуи", "desc": "Ещё боёв: %d. +1 энергия в первые 2 хода боя, после победы отряд лечится на 10%% макс. HP." % _run.white_charges,
			"stats": _relics.stats_text(CardRelics.STATUE_WHITE)})
	if _run.black_charges > 0 or _relics.black_active:
		out.append({"key": CardRelics.STATUE_BLACK, "icon": _statue_icon("statue_black"), "badge": str(_run.black_charges),
			"title": "Дар чёрной статуи", "desc": "Ещё боёв: %d. +1 карта в первые 2 хода боя, урон карт +20%%." % _run.black_charges,
			"stats": _relics.stats_text(CardRelics.STATUE_BLACK)})
	if _relics.rage_active or _relics.stat(CardRelics.RAGE, "dmg") > 0:
		out.append({"key": CardRelics.RAGE, "icon": Inventory_.get_item_icon("rage_phial"), "badge": "!" if _relics.rage_active else "",
			"title": "Фиал ярости", "desc": "Урон карт +30% до конца хода." if _relics.rage_active else "Выдохся.",
			"stats": _relics.stats_text(CardRelics.RAGE)})
	return out

func _statue_icon(key: String) -> Texture2D:
	return AssetCatalog_.get_event_npc_texture(key) if AssetCatalog_ != null else null

func _on_buff_pressed(key: String) -> void:
	if not key.begins_with("potion:"):
		return
	var slot := int(key.get_slice(":", 1))
	if slot < 0 or slot >= _potions.size() or _potions[slot] == "":
		return
	if not _can_act():
		return
	var pid := _potions[slot]
	_stats.potions.append(pid)
	if not DungRun.drink_potion(pid):
		_potions[slot] = ""
		refresh_run_hud()
		return
	_potions[slot] = ""
	_apply_potion(pid)

## Действие зелья (из слота или от карты Сессилии).
func _apply_potion(pid: String) -> void:
	_float_stack.clear()
	match pid:
		"heal_potion":
			var low: Unit = null
			for u in _combat.alive_heroes():
				if low == null or float(u.hp) / u.max_hp < float(low.hp) / low.max_hp:
					low = u
			if low != null:
				_relics._count("slime_potion", "heal", _combat.heal(low, ceili(float(low.max_hp) * POTION_HEAL)))
		"energy_potion":
			_energy += POTION_ENERGY
			_refresh_energy()
		"battle_potion":
			_flights.seen.erase(CardRelics.RAGE)
			_relics.rage_active = true
	_refresh_all_actors()
	refresh_run_hud()

## Карта НПС разыграна (CardCombat.npc_card_played).
const NPC_CARD_POTIONS := ["heal_potion", "energy_potion", "battle_potion"]
func _on_npc_card(kind: String) -> void:
	match kind:
		"noctris":
			_run.extra_nurse_next = true
		"sessilia":
			var pid: String = NPC_CARD_POTIONS[_run.rng.randi_range(0, NPC_CARD_POTIONS.size() - 1)]
			_apply_potion(pid)
			var front := _combat.front_hero()
			if front != null:
				_combat.floated.emit(front, RunItems.get_potion_name(pid), Color(0.75, 0.6, 1.0), 30)
	refresh_run_hud()

func _setup_banter() -> void:
	_banter = CardBanter.new()
	add_child(_banter)
	_banter.speech_layer = get_node_or_null("%BattleSpeechLayer") as BattleSpeechLayer
	_banter.actor_for_hero = func(hero_id: String) -> Variant:
		var u := _combat.hero_by_id(hero_id)
		if not CardCombat.is_alive(u):
			return null
		return _find_actor(u)
	_banter.alive_hero_ids = func() -> Array[String]:
		return run_alive_ids()

## Показывает/прячет всё боевое: рука, энергия, колода, ульты, рукав. В лагере остаются только герои и окна.
func _set_battle_ui(on: bool) -> void:
	for c in [hand_layer, end_turn_button, energy_orb, deck_button, discard_button, _ults, _sleeve, _potion_bar]:
		if c != null:
			c.visible = on
	# «Автобой» — только во время боя (не поверх событий, лавки, выбора комнаты).
	var auto_btn := get_node_or_null("%AutoBattleButton") as Control
	if auto_btn != null:
		auto_btn.visible = on and _tutorial == null

## Лагерь: враги убраны, герои стоят и болтают.
func _enter_camp() -> void:
	_in_combat = false
	_busy = true
	_set_battle_ui(false)
	for slot in _right_world_slots:
		if slot != null:
			_clear_slot(slot)
	for u in right_team:
		_actor_of.erase(u)
	right_actors.clear()
	right_team.clear()
	_combat.intents.clear()
	_refresh_all_actors()

func _ui_add(node: Control) -> void:
	_ui_layer.add_child(node)

# --- Квестовая комната ------------------------------------------------------

## Сценка перед квестовым боем (data/dialogues/quests/warrior_quest.json).
func _play_quest_intro(room: Dictionary) -> void:
	if bool(room.get("intro_seen", false)) or StoryDialogueDB_ == null or DialogueManager_ == null:
		return
	room["intro_seen"] = true
	var d := StoryDialogueDB_.get_dialogue("find_warrior_room_intro")
	var lines := StoryDialogueDB_.resolve_lines(d) if not d.is_empty() else []
	if lines.is_empty():
		return
	_set_battle_ui(false)
	var done := [false]
	DialogueManager_.show_sequence(lines, func() -> void: done[0] = true)
	var waited := 0.0
	while not done[0] and is_inside_tree():
		await get_tree().process_frame
		waited += get_process_delta_time()
		# Страховка: окно диалога не появилось — не держим игрока.
		if waited > 0.7 and (DialogueManager_._overlay == null or not is_instance_valid(DialogueManager_._overlay) or not DialogueManager_._overlay.visible):
			break
	if StoryState_ != null:
		StoryState_.mark_dialogue_seen("find_warrior_room_intro")

## Встреча с элитной героиней (Аки / Луиса): сначала она занята своим делом (ElitePrelude,
## data/battle/elite_intros.json) и ждёт клика, потом — VN-приветствие, каждый раз.
## Реплики — data/dialogues/story/elite_intro.json: первая встреча и повторные с условиями;
## счётчик встреч — elite_met_<id>. Формы слов — по главному герою и числу живых в отряде.
## Тип приветствий элиты в data/dialogues/story/elite_intro.json (npc — id героини).
const ELITE_GREET_TYPE := "elite_greet"

func _play_elite_intro(room: Dictionary) -> void:
	_set_battle_ui(false)
	await _elite_prelude.play(room)
	if _run.is_campaign() and room.kind == "boss":
		var id := _run.boss_character_id()
		if await _play_first_meeting(id):
			StoryState_.add_counter("elite_met_" + id, 1)
			_set_battle_ui(true)
			return
	if StoryDialogueDB_ != null and StoryState_ != null and DialogueManager_ != null:
		for e in room.get("enemies", []):
			var girl := String(e).trim_suffix("_enemy")
			StoryDialogueDB_.party_size_override = _combat.alive_heroes().size()
			var d := StoryDialogueDB_.pick_npc_dialogue(girl, ELITE_GREET_TYPE)
			var lines: Array = StoryDialogueDB_.resolve_lines(d) if not d.is_empty() else []
			StoryDialogueDB_.party_size_override = -1
			if d.is_empty():
				continue
			StoryState_.mark_dialogue_seen(String(d.get("id", "")))
			StoryState_.add_counter("elite_met_" + girl, 1)
			StoryDialogueDB_.apply_effects(d.get("on_finish", {}))
			if not lines.is_empty():
				await _show_lines_and_wait(lines)
			break
	_set_battle_ui(true)

## Встреча с Фуфу. Повторные приветствия — boss_intro_<id>.
func _play_boss_intro(room: Dictionary) -> void:
	if StoryDialogueDB_ == null or DialogueManager_ == null or _run.endless:
		return   ## в бесконечном забеге босс без приветствия
	var enemies: Array = room.get("enemies", [])
	if enemies.is_empty():
		return
	var id := _run.boss_character_id()
	if await _play_first_meeting(id):
		_set_battle_ui(true)
		return
	var d := StoryDialogueDB_.get_dialogue("boss_intro_" + id)
	if d.is_empty():
		return
	StoryDialogueDB_.party_size_override = _combat.alive_heroes().size()
	var lines := StoryDialogueDB_.resolve_lines(d)
	StoryDialogueDB_.party_size_override = -1
	if lines.is_empty():
		return
	_set_battle_ui(false)
	await _show_lines_and_wait(lines)
	_set_battle_ui(true)

## Показать все ждущие сцены смены фаз босса. Пока идут — игрок ничего не делает (_busy);
## потом бой продолжается с того же места (ход игрока — доходит, ход врагов — ходят дальше).
func _run_boss_cinematics() -> void:
	if _cine == null or _cine_running:
		return
	_cine_running = true
	var was_busy := _busy
	_busy = true
	while not _ended:
		var p := _cine.next_pending()
		if p.is_empty():
			break
		await _cine.play(p["unit"], int(p["idx"]))
		_refresh_all_actors()
	_busy = was_busy
	_cine_running = false
	_refresh_energy()
	_check_end()

## Показать реплики и дождаться конца (окно не появилось — не держим игрока).
func _show_lines_and_wait(lines: Array) -> void:
	var done := [false]
	DialogueManager_.show_sequence(lines, func() -> void: done[0] = true)
	var waited := 0.0
	while not done[0] and is_inside_tree():
		await get_tree().process_frame
		waited += get_process_delta_time()
		if waited > 0.7 and (DialogueManager_._overlay == null or not is_instance_valid(DialogueManager_._overlay) or not DialogueManager_._overlay.visible):
			break

## Героиня квеста встаёт в отряд (впереди) с этого боя и до конца забега: её карты в колоде, ульта в колонке.
func _quest_add_hero(hero_id: String) -> void:
	if _combat.hero_by_id(hero_id) != null or left_team.size() >= _left_world_slots.size():
		return
	var unit := _make_unit(hero_id, maxi(1, DungRun.party_level))
	if unit == null:
		return
	left_team.append(unit)
	if unit.data.card_passive != null:
		unit.data.card_passive.attach(_combat, unit)
	var charges: Dictionary = _ults._charge.duplicate()
	_ults.build(left_team)
	for k in charges:
		_ults._charge[k] = charges[k]
	_ults.refresh()
	CardDragPortrait.warm_up(unit.data)

## Бой квестовой комнаты закончился (победа или поражение): воин найден — сценка в хабе после забега.
func _finish_quest_room(room: Dictionary) -> void:
	if bool(room.get("used", false)):
		return
	room["used"] = true
	if StoryState_ == null:
		return
	StoryState_.set_flag("find_warrior_room_done", true)
	StoryState_.set_flag("pending_find_warrior_after_battle", true)
	_captured_lines.append("Воин найден! Он присоединится к отряду дома.")

func _on_room_cleared() -> void:
	_in_combat = false
	banter("victory")
	await _wait(0.8)
	_clear_hand_views()
	_float_stack.clear()
	_stats.battles_won += 1
	# Статуи: белая лечит после победы; обе тратят одну боевую комнату.
	_relics.on_battle_won(_combat)
	if _run.white_charges > 0:
		_run.white_charges -= 1
	if _run.black_charges > 0:
		_run.black_charges -= 1
	_refresh_all_actors()
	refresh_run_hud()
	await _wait(0.4)
	_enter_camp()
	await _show_loot()
	await _choose_path_and_go()

func _show_loot() -> void:
	var popup := LootPopup.new()
	_ui_add(popup)
	popup.setup(_room_loot)
	_banter.play_camp("loot", _camp_context())
	await popup.closed
	await _wait(0.3)

func _choose_path_and_go() -> void:
	if _run.is_last():
		await _finish_run(true, false)
		return
	DungRun.rooms_cleared = _room_index + 1
	await _scenario_action(_run.room().get("scripted", {}), "on_clear")
	_run.prepare_choices()
	if _run.pending_choices.is_empty():
		push_error("CardRun: нет доступных комнат до конца маршрута")
		await _finish_run(false, true)
		return
	# Подход к двери, ещё в лагере, до появления карты и до спавна босса.
	if _run.is_campaign() and _run.pending_choices.size() == 1 and _run.pending_choices[0].kind == "boss":
		_banter.stop()
		await _before_boss()
	# Выбор комнаты — картами в руке (колода комнат: CardRun.ROOM_DECK).
	var popup := RoomCardHand.new()
	_ui_add(popup)
	popup.setup(_run.pending_choices, _run.room_deck_summary())
	_banter.play_camp("choice", _camp_context())
	var choice: int = await popup.chosen
	popup.queue_free()
	_banter.stop()
	_run.choose(choice)
	await _start_room(_run.index)

func _start_event_room(room: Dictionary) -> void:
	right_team.clear()
	_populate_world_slots()
	_enter_camp()
	var is_statue := String(room.get("event", "")) == "statue"
	var shrine: StatueShrine = null
	if is_statue:
		## Статуя стоит справа на месте врагов; окно дара открывается по клику на неё.
		shrine = _spawn_statue_shrine(room)
		await shrine.clicked
	elif String(room.get("event", "")) == "chest" and not bool(room.get("used", false)):
		## Сундук тоже стоит справа; по клику — окно сундука на весь экран, а с шансом MIMIC_CHANCE —
		## это мимик: бой с ним в этой же комнате.
		var chest := _spawn_chest_prop()
		await chest.clicked
		chest.vanish()
		if not room.has("scripted") and _run.rng.randf() < MIMIC_CHANCE:
			room["kind"] = "battle"
			room["enemies"] = [EnemyDefs.MIMIC_ID]
			room["mimic"] = true
			await _start_room(_run.index)
			return
	var screen := EventScreen.new()
	screen.world_mode = is_statue
	_ui_add(screen)
	screen.setup(self, room)   ## полноэкранная комната с диалогом NPC — реплики отряда тут не нужны
	await screen.finished
	screen.queue_free()
	# Опыт за пройденную ивент-комнату (копится в забеге, как за врагов).
	_run.xp_gained += CardBalance.XP_EVENT_ROOM
	if hud != null and shrine == null:
		CardActorFx.spawn_float_text(hud, Vector2(960, 420), "+%d опыта" % CardBalance.XP_EVENT_ROOM, Color(0.75, 0.9, 1.0), 30)
	elif shrine != null:
		CardActorFx.spawn_float_text(hud, STATUE_POS + Vector2(-60, -420), "+%d опыта" % CardBalance.XP_EVENT_ROOM, Color(0.75, 0.9, 1.0), 30)
	refresh_run_hud()
	if shrine != null and is_instance_valid(shrine):
		shrine.vanish()
	_banter.stop()
	await _choose_path_and_go()

const STATUE_POS := Vector2(1390, 716)
## Сундук в комнате-сундуке: картинка (вырезанный сундук), масштаб, шанс мимика.
const CHEST_PROP_TEXTURE := "res://assets/ui/dreams/dream_chest.png"
const CHEST_PROP_SCALE := 0.95
const MIMIC_CHANCE := 0.10

func _spawn_chest_prop() -> StatueShrine:
	var chest := StatueShrine.new()
	chest.name = "ChestProp"
	chest.position = STATUE_POS
	right_world.add_child(chest)
	chest.setup(load(CHEST_PROP_TEXTURE) as Texture2D, false, CHEST_PROP_SCALE)
	return chest

func _spawn_statue_shrine(room: Dictionary) -> StatueShrine:
	var shrine := StatueShrine.new()
	shrine.name = "StatueShrine"
	shrine.position = STATUE_POS
	right_world.add_child(shrine)
	var key := "statue_white" if String(room.get("variant", "")) == "white" else "statue_black"
	shrine.setup(AssetCatalog_.get_event_npc_texture(key) if AssetCatalog_ != null else null, key == "statue_black")
	return shrine

# --- API для окон забега (EventScreen вызывает по имени) ---------------------

func get_run() -> CardRun:
	return _run

func run_gold() -> int:
	return DungRun.gold

func run_gain_gold(amount: int) -> void:
	DungRun.gain_gold(amount)
	DungRun.run_gold_earned += maxi(0, amount)
	refresh_run_hud()

func run_spend_gold(amount: int) -> bool:
	var ok := DungRun.spend_gold(amount)
	refresh_run_hud()
	return ok

func run_alive_ids() -> Array[String]:
	var out: Array[String] = []
	for u in left_team:
		if u != null and not u.is_dead:
			out.append(u.data.id)
	return out

func run_has_wounded() -> bool:
	for u in left_team:
		if u != null and not u.is_dead and u.hp < u.max_hp:
			return true
	return false

func run_has_dead() -> bool:
	for u in left_team:
		if u != null and u.is_dead:
			return true
	return false

func run_heal_all_flat(amount: int) -> void:
	_float_stack.clear()
	for u in left_team:
		if u != null and not u.is_dead:
			_combat.heal(u, amount)
	_refresh_all_actors()

func run_heal_all_percent(percent: float) -> void:
	_float_stack.clear()
	for u in left_team:
		if u != null and not u.is_dead:
			_combat.heal(u, ceili(float(u.max_hp) * percent))
	_refresh_all_actors()

## Воскрешает первого павшего героя. Возвращает его имя («» — никого).
func run_revive_one(percent: float) -> String:
	for u in left_team:
		if u != null and u.is_dead:
			u.is_dead = false
			u.hp = maxi(1, int(float(u.max_hp) * percent))
			_refresh_all_actors()
			CardActorFx.start_idle(_find_actor(u))
			return u.data.display_name
	return ""

func run_add_card(card_id: String) -> void:
	_run.bonus_cards.append(card_id)

func run_take_statue(variant: String) -> void:
	_flights.seen.erase(CardRelics.STATUE_WHITE if variant == "white" else CardRelics.STATUE_BLACK)
	if variant == "white":
		_run.white_charges += CardRelics.STATUE_ROOMS
	else:
		_run.black_charges += CardRelics.STATUE_ROOMS
	refresh_run_hud()

## Героини для окна медсестры: [{id, name, hp, max_hp, dead}].
func run_heroes() -> Array:
	var out: Array = []
	for u in left_team:
		if u != null:
			out.append({"id": u.data.id, "name": u.data.display_name, "hp": maxi(0, u.hp), "max_hp": u.max_hp, "dead": u.is_dead})
	return out

func run_heal_hero(hero_id: String, percent: float) -> void:
	var u := _combat.hero_by_id(hero_id)
	if CardCombat.is_alive(u):
		_float_stack.clear()
		_combat.heal(u, ceili(float(u.max_hp) * percent))
		_refresh_all_actors()

func run_revive_hero(hero_id: String, percent: float) -> void:
	for u in left_team:
		if u != null and u.data.id == hero_id and u.is_dead:
			u.is_dead = false
			u.hp = maxi(1, int(float(u.max_hp) * percent))
			_refresh_all_actors()
			CardActorFx.start_idle(_find_actor(u))
			return

## Товары Сессилии для этой комнаты (кешируются в room["stock"]).
func run_sessilia_stock(room: Dictionary) -> Array:
	if not room.has("stock"):
		room["stock"] = DungRun.roll_sessilia_stock(_run.rng)
	return room["stock"]

## Купить товар Сессилии: золото списывается, предметы — в инвентарь.
func run_buy_offer(offer: Dictionary) -> bool:
	if bool(offer.get("sold", false)) or not run_spend_gold(int(offer.get("price", 0))):
		return false
	Inventory_.add_item(String(offer["id"]), int(offer.get("count", 1)))
	offer["sold"] = true
	NpcTrust.add_gold("sessilia", int(offer.get("price", 0)))   ## доверие Сессилии за покупки
	return true

## Сундук: золото всегда; кварц, лут с мобов этажа, семена и (редко) неоткрытый рецепт еды —
## каждое со своим шансом. Возвращает текст для окна.
const CHEST_QUARTZ_CHANCE := 0.6
const CHEST_LOOT_CHANCE := 0.5
const CHEST_SEED_CHANCE := 0.2
const CHEST_RECIPE_CHANCE := 0.12

## Открыть сундук: выдать добычу. В room["chest_loot"] — список {id, n} для показа иконками
## (id "gold" — монеты); возвращает то же самое текстом.
func run_roll_chest(chest_room: Dictionary) -> String:
	var r := _run.rng
	var loot: Array = []
	var gold_amount := CHEST_GOLD_BASE + _room_index * CHEST_GOLD_PER_ROOM
	run_gain_gold(gold_amount)
	loot.append({"id": "gold", "n": gold_amount})
	var lines: Array[String] = ["Золото ×%d" % gold_amount]
	if r.randf() < CHEST_QUARTZ_CHANCE:
		var q := r.randi_range(1, 3)
		Inventory_.add_item("quartz", q)
		loot.append({"id": "quartz", "n": q})
		lines.append("Кварц ×%d" % q)
	if r.randf() < CHEST_LOOT_CHANCE:
		var loot_id: String = DungRun.SESSILIA_FLOOR_LOOT[r.randi_range(0, DungRun.SESSILIA_FLOOR_LOOT.size() - 1)]
		var n := r.randi_range(2, 4)
		Inventory_.add_item(loot_id, n)
		loot.append({"id": loot_id, "n": n})
		lines.append("%s ×%d" % [RunItems.get_item_name(loot_id), n])
	if r.randf() < CHEST_SEED_CHANCE:
		var seed_id: String = DungRun.RIKKA_SEEDS[r.randi_range(0, DungRun.RIKKA_SEEDS.size() - 1)]
		var sn := r.randi_range(1, 2)
		Inventory_.add_item(seed_id, sn)
		loot.append({"id": seed_id, "n": sn})
		lines.append("%s ×%d" % [RunItems.get_item_name(seed_id), sn])
	var unknown := AlchemyDB.unknown_recipe_items()
	if not unknown.is_empty() and r.randf() < CHEST_RECIPE_CHANCE:
		var rec := unknown[r.randi_range(0, unknown.size() - 1)]
		Inventory_.add_item(rec, 1)
		loot.append({"id": rec, "n": 1, "note": "изучен!"})
		lines.append("%s — изучен!" % RunItems.get_item_name(rec))
	if StoryState_ != null and StoryState_.is_quest_active("sessilia_headphones") and not Inventory_.has_item("warm_headphones"):
		if r.randf() < 0.18:
			Inventory_.add_item("warm_headphones", 1)
			loot.append({"id": "warm_headphones", "n": 1, "note": "лежали между монетами"})
			lines.append("Тёплые наушники (между монетами)")
	chest_room["chest_loot"] = loot
	return "В сундуке:\n" + "\n".join(lines)

# --- Обучение (CardTutorial) -------------------------------------------------

## Намерение и удар используют один и тот же EnemyMove. Урон в прологе
## задаётся явно, независимо от множителей сложности обычного забега.
func _tutorial_intents(damage: int) -> void:
	_combat.intents.clear()
	for slime in _combat.alive_enemies():
		var slap := EnemyMove.new("slap", "Шлепок")
		slap.damage = damage
		slime.ai["pow"] = 1.0 / maxf(0.001, CardBalance.enemy_power_mult)
		_combat.intents[slime] = slap

## После ульты не заканчиваем забег. Три шлёпыша занимают освободившиеся
## места, затем по очереди бьют Ведьмочку за одну вражескую фазу.
func _tutorial_ambush(witch: Unit) -> void:
	_busy = true
	# Страховка на случай будущих изменений урона горения.
	var survivor := _combat.front_enemy()
	if survivor != null:
		_combat.apply_damage(survivor, survivor.hp)
	_set_battle_ui(false)
	await _wait(0.85)
	var scene := StoryDialogueDB_.get_dialogue(CardTutorial.AMBUSH_DIALOGUE)
	await _show_lines_and_wait(StoryDialogueDB_.resolve_lines(scene))
	if _ended or not is_inside_tree():
		return
	_combat.end_player_turn()
	_combat.enemy_phase = true
	var slimes := enemy_summon([CardTutorial.ENEMY_ID, CardTutorial.ENEMY_ID, CardTutorial.ENEMY_ID], 0, null)
	var hp_left := witch.hp + _combat.shield_of(witch)
	_tutorial_intents(ceili(float(hp_left) / slimes.size()))
	_refresh_all_actors()
	await _wait(0.63)
	await _cine.turn_zoom(true)
	for slime in slimes:
		_float_stack.clear()
		await _enemy_strike(slime, _combat.intents[slime])
		slime.enemy_def.act(_api, slime, _combat.intents[slime])
		_combat.intents.erase(slime)
		_refresh_all_actors()
		await _wait(0.52)
	await _cine.turn_zoom(false)
	_ended = true
	_tutorial.finish()

func tutorial_hand_views() -> Array[CardView]:
	return _hand_views

func tutorial_ult_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if _ults != null:
		for c in _ults.get_children():
			if c is Control and (c as Control).visible:
				out.append((c as Control).get_global_rect())
	return out
