extends EnemyDef
class_name EnemyLayerBoss
## Две фазы Аки и Луисы только в их собственных сюжетных босс-комнатах.
const PHASE_AT := 0.5
const AKI_PHASE_SHIELD := 50
var phase_two: EnemyDef

func choose(api: EnemyApi, me: Unit) -> EnemyMove:
	if bool(me.ai.get("layer_boss", false)) and int(me.ai.get("layer_phase", 1)) == 2 and phase_two != null:
		return phase_two.choose(api, me)
	return super.choose(api, me)

func on_hurt(api: EnemyApi, me: Unit, _amount: int) -> void:
	if not bool(me.ai.get("layer_boss", false)) or not CardCombat.is_alive(me):
		return
	if int(me.ai.get("layer_phase", 1)) >= 2 or float(me.hp) > float(me.max_hp) * PHASE_AT:
		return
	me.ai["layer_phase"] = 2
	if id == "aki_enemy":
		api.say(me, "Экстренная помощь!", CardCombat.COL_STATUS)
		api.combat.add_shield(me, AKI_PHASE_SHIELD)
		api.summon(["shlep"], 0, me)
	elif id == "luisa_enemy":
		# Уже объявленное намерение не меняем; новые действия со следующего выбора.
		api.say(me, "Вы меня достали!", CardCombat.COL_STATUS)
