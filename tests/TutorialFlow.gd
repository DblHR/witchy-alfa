extends Node
## Полный тест пролога пишет сохранение. Только отдельный профиль Linux!
## XDG_DATA_HOME="$(mktemp -d)/witchy-test" godot --headless res://tests/TutorialFlow.tscn
var b: CardBattle
var t: CardTutorial
var failed := false
var hits := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		push_error("FAIL " + what)
		failed = true
		get_tree().quit(1)

func _ready() -> void:
	if OS.get_name() != "Linux" or not OS.get_environment("XDG_DATA_HOME").ends_with("/witchy-test") or SaveManager_.has_save():
		push_error("Укажите пустой тестовый профиль XDG_DATA_HOME с именем witchy-test")
		get_tree().quit(2)
		return
	Engine.time_scale = 4.0
	StoryState_.reset_to_defaults()
	UnitRoster_.reset_to_defaults()
	DungRun.reset_to_defaults()
	check_damage_orders()
	await get_tree().process_frame
	CardTutorial.requested = true
	b = load(SceneRouter.CARD_BATTLE).instantiate()
	get_tree().root.add_child(b)
	get_tree().current_scene = b
	await until(func(): return DialogueManager_.is_showing(), "intro")
	t = b._tutorial
	check(b.left_team.size() == 1 and b.right_team.size() == 1, "teams")
	DialogueManager_._overlay._on_skip_pressed()
	await step(CardTutorial.Step.HAND)
	check(ids() == ["filler_strike", "filler_strike", "filler_shield"], "first hand")
	check(b.energy_orb.current == 3 and b.end_turn_button.disabled, "start")
	b._on_end_turn_pressed()
	check(b._turn_no == 1 and not b._busy, "no early end")
	click(t._next)
	await step(CardTutorial.Step.FILLERS)
	await drag("filler_strike", CardSleeve.RECT.get_center(), false)
	check(b._sleeve.cards.is_empty(), "sleeve")
	await drag("filler_shield")
	check(b._combat.shield_of(b.left_team[0]) == 15, "shield")
	await drag("filler_strike")
	await drag("filler_strike")
	await step(CardTutorial.Step.END_FIRST)
	check(not b.end_turn_button.disabled and b._energy == 0, "can end")
	click(b.end_turn_button)
	await step(CardTutorial.Step.COST)
	check(ids() == CardTutorial.SPELLS, "second hand")
	check(b.left_team[0].hp == b.left_team[0].max_hp - 3, "slap against shield")
	check(t._target_rects().size() == 3 and t._target_rects()[0].size.x <= 40, "cost corners")
	click(t._next)
	await step(CardTutorial.Step.ENERGY)
	click(t._back)
	await step(CardTutorial.Step.COST)
	click(t._next)
	await step(CardTutorial.Step.ENERGY)
	click(t._next)
	await step(CardTutorial.Step.SPELLS)
	await drag("witch_fan")
	await drag("witch_spark")
	await step(CardTutorial.Step.END_SECOND)
	check(b._energy == 1 and ids() == ["witch_rain"], "not enough energy")
	click(b.end_turn_button)
	await step(CardTutorial.Step.LAST_HAND)
	check(b.energy_orb.maximum == 5 and b._energy == 5, "third energy")
	check(b._ults._charge.witch == 2, "two charges")
	for id in ["witch_fan","witch_spark","witch_spark","witch_rain"]:
		await drag(id)
	await step(CardTutorial.Step.ULT)
	check(b._ults._charge.witch == 6 and b._energy == 0 and b.end_turn_button.disabled, "ult")
	var first := b.right_team[0]
	check(first.hp > 0, "alive until ult")
	print("before ult hp=",first.hp)
	b._combat.damage_dealt.connect(func(source, target, _damage):
		if target == b.left_team[0] and source != first:
			hits += 1
			print("ambush ",hits," hp=",target.hp)
			check(target.is_dead == (hits == 3), "third hit lethal"))
	if "--skip" in OS.get_cmdline_user_args():
		click(b.exit_button)
	else:
		click(b._ults._buttons[0])
		await until(func(): return DialogueManager_.is_showing(), "VN")
		check(first.is_dead and b.right_team.size() == 1, "first defeated")
		check(DialogueManager_._overlay._lines.size() == 2, "two lines")
		check(b._run.xp_gained == 0 and DungRun.gold == 0, "no loot")
		DialogueManager_._overlay._on_skip_pressed()
		await until(func(): return b.right_team.size() == 3, "three slimes")
		check(b._combat.enemy_phase, "enemy turn")
		await until(func(): return hits == 3, "three hits")
	await until(func(): return StoryState_.tutorial_battle_completed, "tutorial flag")
	check(not StoryState_.tutorial_battle_pending, "pending cleared")
	check(SaveManager_.has_save(), "save")
	await until(func(): return DialogueManager_.is_showing(), "Rikka")
	check(get_tree().current_scene.scene_file_path == SceneRouter.HUB, "hub")
	check(DialogueManager_._overlay._lines[0].speaker == "rikka", "Rikka first")
	print("hub + Rikka OK")
	print("TutorialFlow OK" if not failed else "FAIL")
	get_tree().quit(int(failed))

func ids() -> Array:
	return b._deck.hand.map(func(c): return c.id)

func step(want: int) -> void:
	await until(func(): return t._step == want, "step " + str(want))
	await get_tree().create_timer(0.35).timeout
	print("step ", want," hand=",ids()," panel=", t._panel.get_global_rect(), " holes=",t._target_rects())
	check(t._panel.size.y > 55 and t._panel.get_global_rect().end.y < 740, "panel")

func until(condition: Callable, what: String) -> void:
	for i in 800:
		if condition.call():
			return
		await get_tree().process_frame
	check(false, "timeout " + what)

func mouse(point: Vector2, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.position = point
	get_viewport().push_input(ev, true)

func click(v: Control) -> void:
	var p := v.get_global_rect().get_center()
	mouse(p, true)
	mouse(p, false)

func drag(id: String, point := Vector2(960, 540), played := true) -> void:
	var prev := ids().size()
	for v in b.tutorial_hand_views():
		if v.card.id == id:
			mouse(v.get_global_rect().get_center(), true)
			check(b._dragging == v, "press " + id)
			mouse(point, false)
			await get_tree().create_timer(0.4).timeout
			await until(func(): return not b._busy, "impact " + id)
			check(ids().size() == prev - int(played), "drop " + id)
			return
	check(false, "missing " + id)

# Перебираем все порядки двух карт второго и четырёх карт третьего хода.
# Две одинаковые карты считаем одним вариантом.
func orders(cards: Array, count: int) -> Array:
	if count == 0:
		return [[]]
	var result := []
	for id in cards:
		var rest := cards.duplicate()
		rest.erase(id)
		for tail in orders(rest, count - 1):
			var order := [id] + (tail as Array)
			if not result.has(order):
				result.append(order)
	return result

func check_damage_orders() -> void:
	var witch := Unit.new(CharDB.get_by_id("witch"), 1)
	var third := CardTutorial.cards_for_turn(3, witch).map(func(c): return c.id)
	var count := 0
	var min_total := 999
	var max_before := 0
	for second_order in orders(CardTutorial.SPELLS, 2):
		for third_order in orders(third, 4):
			var combat := CardCombat.new()
			var slime := EnemyDefs.get_def("shlep").make_unit(1,RandomNumberGenerator.new(),1000)
			combat.heroes.append(witch)
			combat.enemies.append(slime)
			for card in CardTutorial.cards_for_turn(1, witch):
				if card.id == "filler_strike":
					combat.play_card(card, null, [slime])
			for id in second_order:
				combat.play_card(CardLibrary.card_by_id(id, witch), witch, [slime])
			combat.end_player_turn()
			combat.enemy_turn_start()
			combat.end_round()
			for id in third_order:
				combat.play_card(CardLibrary.card_by_id(id, witch), witch, [slime])
			max_before = maxi(max_before,1000 - slime.hp)
			combat.play_card(CardLibrary.ult_for(witch), witch, [slime])
			min_total = mini(min_total,1000 - slime.hp)
			count += 1
	print("orders=",count," max_before=",max_before," min_total=",min_total)
	check(count == 72 and max_before < CardTutorial.ENEMY_HP and min_total >= CardTutorial.ENEMY_HP, "ult lethal only")
