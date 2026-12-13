extends Node2D
class_name BattleStrike
## Один общий момент попадания для всех целей, независимо от длины траектории.
const RANGED := {
	"witch": Color("ff7429"), "aki": Color("ff78bf"), "luisa": Color("459fff"),
	"bubble": Color("60efde"), "acid": Color("bcf144")
}
const SPLIT := 0.34
var tint: Color
var origin: Vector2
var ends: Array[Vector2] = []
var fork: Vector2
var contact: Vector2
var progress := 0.0
var burst := -1.0
var missile := false
var melee := false
var fire := false
var healing := false

static func center(actor: BattleActor) -> Vector2:
	return actor.to_global(ShieldBubble.body(actor.sprite).get_center())

func launch(actor: BattleActor, targets: Array[BattleActor], hostile: bool, support_color: Color) -> void:
	# Следующая карта может прийти во время возврата после рывка.
	if actor.has_meta("dash_back"):
		var recovery: Tween = actor.get_meta("dash_back")
		if recovery.is_valid() and recovery.is_running():
			await recovery.finished
	if actor.has_meta("hop_tween"):
		var hop: Tween = actor.get_meta("hop_tween")
		if hop.is_valid():
			hop.kill()
		actor.position.y = actor._base_position.y
	z_index = 32
	origin = center(actor)
	var id := actor.unit.data.id.trim_suffix("_enemy").trim_prefix("mini_")
	melee = hostile and not RANGED.has(id)
	fire = id == "witch" and hostile
	healing = not hostile and support_color == CardCombat.COL_HEAL
	tint = RANGED.get(id, Color("ffca6e")) if hostile else support_color
	if not hostile and id in ["aki", "luisa"]:
		tint = RANGED[id]
	var near := INF
	var nearest := origin
	var altitude := 0.0
	for target in targets:
		var point := center(target)
		ends.append(point)
		var d := point.distance_to(origin)
		if d < near and target != actor:
			near = d
			nearest = point
			altitude = target.global_position.y - actor.global_position.y
	if ends.is_empty():
		ends.append(origin)
	var windup := create_tween().set_parallel()
	if melee and near < INF:
		var direction := signf(nearest.x - origin.x)
		var reach := minf(near * 0.55, 116)
		contact = Vector2(nearest.x - direction * reach, origin.y + altitude)
		var finish := actor.global_position + (contact - origin)
		var home := actor.position
		var old_z := actor.z_index
		actor.z_index = 12
		windup.tween_property(actor, "global_position", finish, 0.21).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		windup.tween_method(_travel, 0.0, 1.0, 0.21)
		await windup.finished
		var back := actor.create_tween()
		actor.set_meta("dash_back", back)
		back.tween_interval(0.04)
		back.tween_property(actor, "position", home, 0.17).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		back.tween_callback(func():
			actor.z_index = old_z
			actor.remove_meta("dash_back"))
	else:
		missile = near < INF
		fork = origin.lerp(nearest, SPLIT) + Vector2(0, -46)
		CardActorFx.hop(actor, 22)
		windup.tween_method(_travel, 0.0, 1.0, 0.295 if missile else 0.18)
		await windup.finished
	impact()

func ignite(actor: BattleActor) -> void:
	z_index = 32
	tint = Color("ff792b")
	fire = true
	ends.append(center(actor))
	impact()

func impact() -> void:
	_bloom(0)
	var fade := create_tween()
	fade.tween_method(_bloom, 0.0, 1.0, 0.27)
	fade.tween_callback(queue_free)

func _travel(t: float) -> void:
	progress = t
	queue_redraw()

func _bloom(t: float) -> void:
	burst = t
	queue_redraw()

func _point(i: int, t: float) -> Vector2:
	if ends.size() == 1:
		return origin.lerp(ends[i], t) - Vector2(0, 65 * sin(PI * t))
	if t <= SPLIT:
		return origin.lerp(fork, t / SPLIT)
	var q := (t - SPLIT) / (1.0 - SPLIT)
	return fork.lerp(ends[i], q) - Vector2(0, (42 + i * 58) * sin(PI * q))

func _draw() -> void:
	if burst >= 0:
		for p in ends:
			_draw_hit(p)
	elif missile:
		for i in ends.size():
			if i > 0 and progress <= SPLIT:
				break
			var p := _point(i, progress)
			for j in range(12, 0, -1):
				var t := progress - j * 0.012
				if t < 0 or (i > 0 and t <= SPLIT):
					continue
				var q := _point(i, t)
				var k := 1.0 - j / 14.0
				draw_circle(q, 16 * k, Color(tint, k * 0.84))
				if fire:
					draw_circle(q + Vector2(0, sin(t * 40) * 10 - j * 1.9), 8 * k, Color("ffcf57"))
			draw_circle(p, 32, Color(tint, 0.19))
			draw_circle(p, 21, tint)
			draw_circle(p, 13, tint.lightened(0.5))
			draw_circle(p + Vector2(-3, -3), 8, Color.WHITE)
	elif melee:
		var p := origin.lerp(contact, progress * progress)
		var dir := signf(contact.x - origin.x)
		for j in 3:
			var a := p + Vector2(-dir * j * 19, (j - 1) * 28)
			draw_line(a, a - Vector2(dir * 145 * progress, 0), Color(tint, progress * 0.76), 4, true)

func _draw_hit(p: Vector2) -> void:
	var a := 1.0 - burst
	var r := 19 + 65 * (1.0 - a * a)
	draw_circle(p, 36 * a, Color(tint, a * 0.5))
	draw_arc(p, r, 0, TAU, 48, Color(tint, a), 1 + a * 4, true)
	if healing:
		p.y -= burst * 48
		for v in [Vector2.RIGHT, Vector2.UP]:
			draw_line(p - 18 * v, p + 18 * v, Color(Color.WHITE, a), 8, true)
	for i in 9:
		var dir := Vector2.from_angle(0.3 + i * TAU / 9)
		var start := p + dir * (r - 12) - Vector2(0, burst * 40 if fire else 0)
		draw_line(start, start + dir * (12 + (i % 3) * 10) * a, Color(tint.lightened(0.5), a), 5, true)
