extends Node2D
class_name ShieldBubble
## Эллипс по непрозрачным границам спрайта. Последний удар виден и при нуле щита.
var active := false
var heat := 0.0

static func body(sprite: Sprite2D) -> Rect2:
	if sprite.texture == null:
		return Rect2(-72, -220, 144, 220)
	var r := Rect2(CharSizes.used_rect(sprite.texture))
	if sprite.flip_h:
		r.position.x = sprite.texture.get_width() - r.end.x
	r.position += sprite.get_rect().position
	return sprite.transform * r

func sync(actor: BattleActor) -> void:
	active = actor.shield > 0 and not actor.unit.is_dead
	visible = active or heat > 0
	if visible:
		var r := body(actor.sprite)
		position = r.get_center()
		scale = (r.size * 0.53 + Vector2(12, 12)) / 100.0
		queue_redraw()

func impact() -> void:
	heat = 1.0
	show()
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	heat = maxf(0, heat - delta / 0.31)
	visible = active or heat > 0
	set_process(heat > 0)
	queue_redraw()

func _draw() -> void:
	var c := Color("78dcff").lerp(Color("ff3749"), minf(1, heat * 1.75))
	var a := 1.0 if active else minf(1, heat * 2)
	var r := 100.0 + 4.0 * sin(heat * PI)
	draw_circle(Vector2.ZERO, r, Color(c, a * (0.075 + 0.19 * heat)))
	for i in 4:
		draw_arc(Vector2.ZERO, r - 2.8 * i, 0, TAU, 96, Color(c, a * (0.28 - 0.07 * i)), 4.0, true)
	draw_arc(Vector2.ZERO, r, 0, TAU, 96, Color(c.lightened(0.35), a * 0.92), 2.2, true)
	draw_arc(Vector2.ZERO, r - 7, 3.76, 4.34, 24, Color(Color.WHITE, a * 0.85), 4.0, true)
	draw_arc(Vector2.ZERO, r - 6, 0.52, 1.1, 24, Color(c, a * 0.78), 2.6, true)
