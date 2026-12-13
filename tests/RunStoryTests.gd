extends Node
## godot --headless --path . res://tests/RunStoryTests.tscn
var checks := 0
var failed := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error("FAIL " + label)

func _ready() -> void:
	Engine.time_scale = 6.0
	SaveManager_._autosave_enabled = false
	StoryState_.reset_to_defaults()
	UnitRoster_.reset_to_defaults()
	DungRun.reset_to_defaults()
	UnitRoster_.unlock_unit("warrior")
	StoryState_.set_main_hero("warrior")
	await get_tree().process_frame
	for i in [1, 2, 3]:
		DungRun.selected_layer = i
		var id := CardRun.new(1).boss_character_id()
		for visit in range(3):
			DungRun.selected_layer = i
			await boss_visit(id, visit)
		check(UnitRoster_.boss_defeated(id), "boss " + id)
		check(UnitRoster_.has_unit(id), "recruit " + id)
	await hub()
	validate_dialogues()
	await scenarios()
	print("RESULT checks=", checks, " failed=", failed)
	get_tree().quit(1 if failed else 0)

func validate_dialogues() -> void:
	for hero in ["witch", "warrior"]:
		StoryState_.set_main_hero(hero)
		for d in StoryDialogueDB_.dialogues_by_id.values():
			if d.get("type") not in ["boss_before","boss_meet","boss_victory","reserved"] and not String(d.id).begins_with("hub_aki_") and not String(d.id).begins_with("hub_luisa_") and d.id != "fufu_arrival":
				continue
			for line in StoryDialogueDB_.resolve_lines(d):
				var found: bool = line.speaker == "narrator"
				for c in line.characters:
					if c.id == line.speaker:
						found = true
					check(c.portrait != null, d.id + " portrait " + c.id)
				check(found and line.characters.size() <= 3, d.id + " cast")
				if d.id == "hub_luisa_trust8":
					check(line.speaker in ["luisa", hero], "hero alias")

func battle() -> CardBattle:
	var b := load(SceneRouter.CARD_BATTLE).instantiate() as CardBattle
	add_child(b)
	for frame in 350:
		await get_tree().process_frame
		if b._run != null and (not b._busy or DialogueManager_.is_showing() or b._ended or b._ui_layer.get_node_or_null("RoomCardHand") != null):
			return b
	check(false, "battle timeout")
	return b

func close_dialogue() -> String:
	var o := DialogueManager_._overlay
	var text := String(o._lines[0].text)
	o._on_skip_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	return text

func boss_visit(id: String, visit: int) -> void:
	var b := await battle()
	b._enter_camp()
	b._run.index = b._run.total_rooms() - 2
	b._room_index = b._run.index
	b._choose_path_and_go()
	var phases := []
	var chosen := false
	var finished := false
	for frame in 600:
		await get_tree().process_frame
		if DialogueManager_.is_showing():
			var first := await close_dialogue()
			phases.append(first)
		elif not chosen and b._ui_layer.get_node_or_null("RoomCardHand") != null:
			check(b.right_team.is_empty(), "still outside")
			check(phases.size() == (1 if visit == 0 else 0), "approach " + id)
			chosen = true
			b._ui_layer.get_node("RoomCardHand")._choose(0)
		elif b._elite_prelude.is_waiting():
			b._elite_prelude.wake()
		elif chosen and not b._busy and not finished:
			check(not b.right_team.is_empty(), "inside")
			finished = true
			b._finish_run(visit != 0, false)
		elif b.end_overlay.visible:
			break
	check(b.end_overlay.visible and finished, "end " + id)
	var expected := []
	if visit == 0:
		expected = ["boss_before_" + id, "boss_meet_" + id]
		check(not UnitRoster_.boss_defeated(id), "loss")
	else:
		var repeat_found := false
		for d in StoryDialogueDB_.dialogues_by_npc.get(id, []):
			if d.type == "elite_greet" and not d.get("once", false) and StoryDialogueDB_.resolve_lines(d)[0].text in phases:
				repeat_found = true
		if id == "fufu":
			repeat_found = not phases.is_empty() and String(phases[0]).begins_with("О-о-о, ")
		check(repeat_found, "routine " + id)
		if visit == 1:
			expected.append("fufu_claim" if id == "fufu" else "boss_victory_" + id)
	for key in expected:
		check(StoryState_.has_seen_dialogue(key) and StoryDialogueDB_.get_dialogue(key).lines[0].text in phases, key)
	check(phases.size() == expected.size() + int(visit > 0), "phase count " + id)
	print("VISIT ", id, " ", visit, " scenes=", phases.size())
	var saved: Dictionary = JSON.parse_string(JSON.stringify(StoryState_.serialize_state()))
	StoryState_.reset_to_defaults()
	StoryState_.apply_state(saved)
	b.queue_free()
	await get_tree().process_frame

func hub() -> void:
	var h = load(SceneRouter.HUB).instantiate()
	add_child(h)
	await get_tree().process_frame
	await get_tree().process_frame
	check(DialogueManager_.is_showing(), "arrival")
	if DialogueManager_.is_showing():
		await close_dialogue()
	check(StoryState_.has_seen_dialogue("fufu_arrival"), "arrival done")
	for id in ["aki","luisa"]:
		var data: CharacterData = CharDB.get_by_id(id)
		for lvl in [2,3,4,5,7,8,10]:
			UnitRoster_.set_relationship(id, lvl)
			check(CardLibrary.is_unlocked(data, 0) == (lvl >= 8), "card " + id)
			var news: bool = lvl in [3,5,8]
			check(StoryDialogueDB_.npc_has_news(id, ["hub_talk"]) == news, "badge " + id)
			if not news:
				continue
			check(h.walkers.has(id), "walker " + id)
			h.talk_to(id)
			if DialogueManager_.is_showing():
				await close_dialogue()
			check(StoryState_.has_seen_dialogue("hub_%s_trust%d" % [id, lvl]), "hub talk")
		check(TrustRewards.next_reward(data, 8).is_empty(), "no 10")
	check(not StoryState_.has_seen_dialogue("aki_trial_start"), "no trial")
	h.queue_free()
	await get_tree().process_frame

func scenarios() -> void:
	var spec := {"id":"test", "on_start":{"add":{"key":1}},
		"rooms":[{"kind":"story","on_clear":{"add":{"key":1}}},
			[{"kind":"boss","enemies":["shlep"],"requires":{"key":2},"on_clear":{"add":{"win":1}}},
			{"kind":"battle","enemies":["bubble"]}]],
		"on_victory":{"requires":{"win":1},"effects":{"complete_quest":"test"}},
		"on_defeat":{"effects":{"set_flags":["loss"]}}}
	check(RunScenario.valid_route(spec), "route")
	check(not RunScenario.valid_route({"id":"x","rooms":[{"kind":"battle","enemies":["typo"]}]}), "unknown enemy")
	check(not RunScenario.valid_route({"id":"x","rooms":[{"kind":"battle","enemies":["acid"],"requires":{"x":1}}]}), "dead end")
	UnitRoster_.reset_to_defaults()
	DungRun.reset_to_defaults()
	StoryState_.reset_to_defaults()
	for win in [false,true]:
		RunScenario.requested = spec
		var b := await battle()
		check(b._run.pending_choices.size() == 2, "branches")
		b._ui_layer.get_node("RoomCardHand")._choose(0)
		for i in 400:
			await get_tree().process_frame
			if not b._busy:
				if win:
					b.admin_clear_room()
				else:
					b.admin_lose()
			if b.end_overlay.visible:
				break
		check(b._ended and b._end_victory == win, "result")
		check(DungRun.rooms_cleared == (2 if win else 1) and DungRun.battles_started == 1, "room counters")
		check(StoryState_.is_quest_completed("test") == win, "quest")
		check(StoryState_.has_flag("loss"), "defeat hook")
		check(not UnitRoster_.has_unit("aki") and DungRun.unlocked_layer == 1, "campaign isolation")
		check(not StoryState_.has_flag("find_warrior_room_done"), "warrior isolation")
		b.queue_free()
		await get_tree().process_frame
	RunScenario.requested = {"id":"vn","rooms":[{"kind":"story","on_enter":{"dialogue":"boss_intro_fufu"},
		"on_clear":{"effects":{"set_flags":["vn_clear"]}}}],"on_victory":{"effects":{"set_flags":["vn_win"]}}}
	var vn := await battle()
	check(DialogueManager_.is_showing() and not StoryState_.has_flag("vn_clear"), "VN before effects")
	if DialogueManager_.is_showing():
		await close_dialogue()
	for i in 12:
		await get_tree().process_frame
	check(StoryState_.has_flag("vn_win") and StoryState_.has_flag("vn_clear") and vn._ended, "VN ending")
	check(not UnitRoster_.has_unit("fufu") and not StoryState_.has_seen_dialogue("boss_meet_fufu"), "VN isolation")
	vn.queue_free()
	await get_tree().process_frame
	var r := CardRun.new(4)
	r.scenario.encounters = [{"kind":"story","room":2,"forced":true,"on_enter":{"add":{"x":1}}}]
	r.prepare_choices()
	check(r.pending_choices.size() == 1 and r.pending_choices[0].kind == "story", "insertion")
	check(r.scenario.counters.is_empty(), "local reset")
	StoryState_.start_quest(CardRun.QUEST_ID)
	r.index = r.rooms.size() - 4
	r.scenario.encounters[0].room = r.index + 2
	r.prepare_choices()
	check(r.pending_choices[0].kind == "quest", "warrior priority")
	r.index = r.rooms.size() - 2
	r.scenario.encounters[0].room = r.index + 2
	r.prepare_choices()
	check(r.pending_choices[0].kind == "boss", "boss priority")
	var endless := CardRun.new(4, true, spec)
	endless.prepare_choices()
	check(endless.endless and endless.scenario.definition.is_empty(), "endless")
