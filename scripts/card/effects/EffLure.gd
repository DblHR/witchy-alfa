extends CardEffect
class_name EffLure
## Приманка: одноразовый контроль, без урона, захвата и эффекта «На крючке».
const CHARM_TURNS := 3

func _apply_one(ctx: CardContext, target: Unit) -> void:
	if CardCombat.is_alive(target):
		ctx.combat.add_status(target, CardStatuses.CHARM, 0, CHARM_TURNS)

func describe(_caster: Unit, _card_target: CardInstance.Target) -> String:
	return "[e]Очарование[/e] на %d хода." % CHARM_TURNS
