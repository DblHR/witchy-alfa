extends Node2D
class_name EffectFlights
## Координаты HUD. Ряды иконок пересоздаются при обновлении боя, поэтому
## храним ключ и владельца, а текущую позицию ячейки получаем заново.
const STEP := 116.0
const COLS := 10
const GATHER := 0.045
var bar: CardBuffBar
var seen := {}
var pending := {}
var active: Array[Dictionary] = []
var delay := 0.0

func _ready() -> void:
	z_index = 110
	set_process(false)

func globals(entries: Array) -> void:
	for e in entries:
		var key := String(e.key)
		if seen.has(key):
			continue
		seen[key] = true
		_queue(key, null, key, e.get("icon"), e.title, Color("ffcf76"))

func status(actor: BattleActor, id: String) -> void:
	var st := CardStatuses.get_status(id)
	if actor != null and st != null:
		_queue(str(actor.get_instance_id()) + "/" + id, actor, id,
			CardActorFx._icon(st.icon_path), st.title, st.color)

func _queue(key: String, actor: BattleActor, id: String, tex: Texture2D, title: String, tint: Color) -> void:
	if pending.is_empty():
		delay = GATHER
	pending[key] = {"key":key, "actor":actor, "global":actor == null, "id":id,
		"tex":tex, "title":title, "color":tint, "age":0.0}
	set_process(true)

func _locate(f: Dictionary) -> bool:
	var row: HBoxContainer
	if f.global:
		row = bar._row
	elif is_instance_valid(f.actor) and f.actor.is_inside_tree():
		row = f.actor.get_node_or_null("StatusRow")
	if row == null or not row.is_visible_in_tree():
		return false
	for cell in row.get_children():
		if cell.get_meta("buff_key" if f.global else "status_id", "") == f.id:
			var xf: Transform2D = get_global_transform_with_canvas().affine_inverse() * cell.get_global_transform_with_canvas()
			f.cell = cell
			f.end = xf * (cell.size * 0.5)
			f.radius = cell.size.y * xf.get_scale().y * 0.45
			return true
	return false

func _dispatch() -> void:
	var batch := []
	for f in pending.values():
		if _locate(f):
			batch.append(f)
	pending.clear()
	batch.sort_custom(func(a, b): return a.end.x < b.end.x)
	var lanes := {}
	for f in active:
		if f.age < f.hold + 0.24:
			lanes[f.lane] = true
	var lane := 0
	for i in batch.size():
		if i % COLS == 0:
			while lanes.has(lane):
				lane += 1
			lanes[lane] = true
		var f: Dictionary = batch[i]
		var count := mini(COLS, batch.size() - i + (i % COLS))
		f.lane = lane
		f.start = Vector2(960 + STEP * (i % COLS - (count - 1) * 0.5), 525 - STEP * lane)
		f.hold = 0.54 if f.global else 0.23
		f.duration = 0.46 if f.global else 0.32
		active.append(f)

func _process(delta: float) -> void:
	if not pending.is_empty() and not DialogueManager_.is_showing():
		delay -= delta
		if delay <= 0:
			_dispatch()
	for i in range(active.size() - 1, -1, -1):
		var f := active[i]
		f.age += delta
		if not _locate(f) or f.age >= f.hold + f.duration:
			if is_instance_valid(f.cell):
				f.cell.modulate.a = 1.0
			active.remove_at(i)
			continue
		var t := smoothstep(f.hold, f.hold + f.duration, f.age)
		# Не дублируем крупный значок в слоте. Пока он летит, место уже зарезервировано.
		f.cell.modulate.a = smoothstep(0.84, 1.0, t)
		f.pos = f.start.lerp(f.end, t)
		f["size"] = lerpf(53.0 if f.global else 41.0, f.radius, t) * smoothstep(0, 0.105, f.age)
	# Если траектории разных групп пересекаются, уменьшаем значки в месте сближения.
	for i in active.size():
		for j in range(i):
			var a := active[i]
			var b := active[j]
			var gap: float = a.pos.distance_to(b.pos) * 0.48
			if gap < (a["size"] + b["size"]) * 0.5:
				a["size"] = minf(a["size"], gap)
				b["size"] = minf(b["size"], gap)
	queue_redraw()
	set_process(not active.is_empty() or not pending.is_empty())

func _draw() -> void:
	for f in active:
		var p: Vector2 = f.pos
		var r: float = f["size"]
		if r < 1:
			continue
		draw_circle(p, r, Color("20142def"))
		draw_arc(p, r, 0, TAU, 56, f.color, r * 0.066, true)
		if f.tex != null:
			var extent: Vector2 = f.tex.get_size()
			extent *= r * 1.65 / maxf(extent.x, extent.y)
			draw_texture_rect(f.tex, Rect2(p - extent / 2, extent), false)
		else:
			draw_string(ThemeDB.fallback_font, p + Vector2(-r, r * 0.32), String(f.title).left(1),
				HORIZONTAL_ALIGNMENT_CENTER, r * 2, maxi(1, int(r)), f.color)
