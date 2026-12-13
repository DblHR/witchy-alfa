extends Node
## XDG_DATA_HOME="$(mktemp -d)/witchy-test" godot --headless res://tests/BattleFXTests.tscn
var b: CardBattle
var failures := 0
var checks := 0
var events := []
var fire_frames := []

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + what)

func _ready() -> void:
	if OS.get_name() != "Linux" or not OS.get_environment("XDG_DATA_HOME").ends_with("/witchy-test") or SaveManager_.has_save():
		push_error("Нужен пустой тестовый профиль witchy-test")
		get_tree().quit(2)
		return
	Engine.time_scale = 2.0
	SaveManager_.reset_all_state()
	SaveManager_._autosave_enabled = true
	StoryState_.intro_played = true
	StoryState_.tutorial_battle_pending = false
	StoryState_.tutorial_battle_completed = true
	UnitRoster_.unlock_unit("warrior")
	DungRun.party_ids.assign(["witch", "warrior", ""])
	DungRun.gold = 137
	Inventory_.add_item("mace_staff_common")
	Inventory_.add_item("kebab")
	Inventory_.add_item("rage_phial")
	DungRun.selected_artifact_id = "mace_staff_common"
	DungRun.selected_food_id = "kebab"
	DungRun.selected_potion_ids.assign(["battle_potion", ""])
	var meals := Inventory_.get_item_count("kebab")
	var potions := Inventory_.get_item_count("rage_phial")
	var day := DayCycle.phase()
	var runs := GameStats.value(GameStats.RUNS)
	SaveManager_.mark_run_start()
	DayCycle.on_run_launched()
	RunScenario.requested = {"id":"fx", "rooms":[{"kind":"battle","enemies":["shlep","bubble","acid"]}]}
	await get_tree().process_frame
	b = load(SceneRouter.CARD_BATTLE).instantiate()
	get_tree().root.add_child(b)
	get_tree().current_scene = b
	for i in 300:
		await get_tree().process_frame
		if b._run != null and not b._busy:
			break
	check(b.can_surrender() and b.right_team.size() == 3, "battle ready")
	check(Inventory_.get_item_count("kebab") == meals - 1, "meal consumed")
	var f := b._flights
	check(f.active.size() == 2, "staff and food")
	for flight in f.active:
		check(flight.end.y < 200 and flight.tex != null, "global slot")
	await b._wait(1.05)
	b.refresh_run_hud()
	check(f.active.is_empty() and f.pending.is_empty(), "refresh without repeat")
	b.run_take_statue("white")
	b._on_buff_pressed("potion:0")
	check(Inventory_.get_item_count("rage_phial") == potions - 1, "potion consumed")
	await b._wait(0.18)
	check(f.active.size() == 2, "statue and potion")
	await b._wait(1.0)
	var c := b._combat
	var e := b.right_team
	for u in e:
		c.add_status(u, CardStatuses.BURN, 1, 1)
		c.add_shield(u, 30)
		var move := EnemyMove.new("attack", "Проверка")
		move.damage = 8
		c.intents[u] = move
	b._refresh_all_actors()
	await b._wait(0.16)
	check(f.active.size() == 3, "burn batch")
	for i in f.active.size():
		var a: Dictionary = f.active[i]
		check(a.end.y > 600 and a.tex != null, "status cell")
		for j in i:
			var other: Dictionary = f.active[j]
			check(a.pos.distance_to(other.pos) > a["size"] + other["size"], "spacing")
	await b._wait(0.6)
	var witch := c.hero_by_id("witch")
	var warrior := c.hero_by_id("warrior")
	var knight := b._find_actor(warrior)
	var home := knight.position
	await b._strike(warrior, e, true, Color.WHITE)
	check(knight.position.x > home.x and knight.global_position.x < b.right_actors[0].global_position.x, "dash nearest")
	await b._wait(0.32)
	check(knight.position.is_equal_approx(home), "dash returns")
	b._strike(witch, e, true, Color.WHITE)
	await b._wait(0.18)
	var split := false
	for node in b.get_children():
		if node is BattleStrike and node.fire and node.missile and node.ends.size() == 3:
			split = node._point(0, 0.1) == node._point(2, 0.1) and node._point(0, 1) != node._point(2, 1)
	check(split, "fireball split")
	await b._wait(0.45)
	c.add_shield(warrior, 10)
	b._refresh_all_actors()
	c.hurt.connect(on_hit)
	b._on_end_turn_pressed()
	check(events.is_empty() and not c.enemy_phase, "delay")
	for i in 600:
		await get_tree().process_frame
		if not b._busy:
			break
	check(events == ["shlep","bubble","acid","warrior","warrior","warrior"], "order " + str(events))
	check(fire_frames.size() == 3 and fire_frames[0] < fire_frames[1] and fire_frames[1] < fire_frames[2], "separate ticks")
	check(not c.enemy_phase and not b._cine._camera.enabled and b._turn_no == 2, "zoom restored")
	for u in e:
		check(u.hp == u.max_hp and c.shield_of(u) == 0 and not c.has_status(u, CardStatuses.BURN), "burn absorbed")
	b._energy = 5
	e[0].hp = 300
	e[0].max_hp = 300
	for i in 2:
		var old_hp := e[0].hp
		var chop := CardLibrary.card_by_id("warrior_chop", warrior)
		b._deck.hand.append(chop)
		var view := b._add_card_view(chop)
		b._play_card(view, [e[0]])
		check(e[0].hp == old_hp and not b._can_act(), "no damage before contact")
		for frame in 100:
			await get_tree().process_frame
			if not b._busy:
				break
		check(e[0].hp < old_hp, "hit after dash")
	await b._wait(0.35)
	check(knight.position.is_equal_approx(home) and knight.z_index == 0, "two consecutive dashes")
	c.apply_damage(e[0], e[0].hp)
	check(DungRun.gold > 137, "loot earned")
	StoryState_.set_flag("fx_temp")
	SaveManager_.save_game()
	var shot := EnemyMove.new("shot", "Залп")
	shot.damage = 10
	c.intents[e[1]] = shot
	b._on_end_turn_pressed()
	for frame in 150:
		await get_tree().process_frame
		if b._cine._camera.zoom.x > 1.08 and b._cine._camera.enabled:
			break
	await b._wait(0.12)
	check(c.enemy_phase and b.can_surrender(), "surrender during enemy attack")
	var menu = PauseManager_.pause_menu
	PauseManager_.open()
	await get_tree().process_frame
	check(menu._surrender.visible and menu.panel.get_global_rect().encloses(menu.quit_btn.get_global_rect()), "pause layout")
	menu._surrender.pressed.emit()
	check(menu._question.visible and not menu.panel.visible, "confirm dialog")
	menu._cancel.pressed.emit()
	check(get_tree().paused and menu.panel.visible and not menu._question.visible, "cancel")
	menu._surrender.pressed.emit()
	menu._confirm.pressed.emit()
	await get_tree().scene_changed
	check(get_tree().current_scene.scene_file_path == SceneRouter.HUB and not get_tree().paused, "returned to hub")
	PauseManager_.open()
	check(not menu._surrender.visible, "hidden outside battle")
	PauseManager_.close()
	check(SaveManager_.load_game(), "reload rollback")
	check(DungRun.gold == 137 and not StoryState_.has_flag("fx_temp"), "no loot or flags")
	check(Inventory_.get_item_count("kebab") == meals and Inventory_.get_item_count("rage_phial") == potions, "refund")
	check(DayCycle.phase() == day and GameStats.value(GameStats.RUNS) == runs, "clock and stats")
	print("BattleFX checks=", checks, " failed=", failures)
	get_tree().quit(int(failures != 0))

func on_hit(unit: Unit, damage: int) -> void:
	var actor := b._find_actor(unit)
	events.append(unit.data.id)
	if events.size() <= 3:
		fire_frames.append(Engine.get_process_frames())
		check(not b._combat.enemy_phase and damage == 0 and actor.bubble.heat > 0, "burn hits bubble")
	elif events.size() <= 6:
		check(b._combat.enemy_phase and b._cine._camera.zoom.x > 1, "enemy zoom")
		var at_impact := false
		for node in b.get_children():
			if node is BattleStrike and node.burst == 0:
				at_impact = true
		check(at_impact, "hit synchronized")
		check((damage > 0) == (actor.sprite.modulate.g < 0.9), "red flash only on HP")
