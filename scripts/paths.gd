class_name Paths
extends RefCounted
## Wegweiser fuer Zecken: Von jeder Stelle an Boden, Wand und Decke der
## Abstand zur Brut. Wird nach Grabungen Stueck fuer Stueck neu berechnet.

const BUDGET_USEC := 2500

var _soil: Soil
var _cost := PackedInt32Array()
var _next := PackedInt32Array()
var _frontier := PackedInt32Array()
var _head := 0
var _built_version := -1
var _working_version := -1
var _offsets := PackedInt32Array()


func _init(soil: Soil) -> void:
	_soil = soil
	for z in range(-1, 2):
		for y in range(-1, 2):
			for x in range(-1, 2):
				var steps := absi(x) + absi(y) + absi(z)
				if steps == 1 or steps == 2:
					_offsets.append(x + 65 * (y + 41 * z))


func is_ready() -> bool:
	return not _cost.is_empty()


## Rechnet ein kleines Stueck weiter.
func work() -> void:
	if _working_version < 0:
		if _built_version == _soil.version:
			return
		_start()
	var density := _soil.density
	var until := Time.get_ticks_usec() + BUDGET_USEC
	while _head < _frontier.size():
		var i := _frontier[_head]
		_head += 1
		var cost := _next[i] + 1
		for o in _offsets:
			var n := i + o
			if _next[n] != -1 or density[n] >= Soil.SOLID:
				continue
			_next[n] = -2
			for p in _offsets:
				if density[n + p] >= Soil.SOLID:
					_next[n] = cost
					_frontier.append(n)
					break
		if _head % 16 == 0 and Time.get_ticks_usec() > until:
			return
	_cost = _next
	_next = PackedInt32Array()
	_built_version = _working_version
	_working_version = -1


func finish() -> void:
	work()
	while _working_version >= 0:
		work()


## Naechster Wegpunkt zu einer beliebigen Stelle, -1 falls keiner in der Naehe ist.
func nearest(at: Vector3) -> int:
	var c := Vector3i((at / Soil.CELL).round()).clamp(Vector3i.ONE * 3, Soil.CELLS - Vector3i.ONE * 3)
	var best := -1
	var best_distance := INF
	for z in range(-2, 3):
		for y in range(-2, 3):
			for x in range(-2, 3):
				var i := c.x + x + 65 * (c.y + y + 41 * (c.z + z))
				if _cost[i] < 0:
					continue
				var p := point(i)
				var distance := p.distance_squared_to(at)
				if distance < best_distance and not _soil.is_solid((p + at) / 2):
					best = i
					best_distance = distance
	return best


## Der Nachbar, der naeher an der Brut liegt.
func next(node: int) -> int:
	var best := node
	for o in _offsets:
		var cost := _cost[node + o]
		if cost >= 0 and cost < _cost[best]:
			best = node + o
	return best


func is_valid(node: int) -> bool:
	return node >= 0 and _cost[node] >= 0


func point(node: int) -> Vector3:
	return Vector3(node % 65, node / 65 % 41, node / 2665) * Soil.CELL


func _start() -> void:
	_working_version = _soil.version
	_next.resize(_soil.density.size())
	_next.fill(-1)
	# Rand sperren, dann braucht die Suche keine Grenzpruefung.
	var c := Soil.CORNERS
	for z in c.z:
		for y in c.y:
			if z < 2 or y < 2 or z >= c.z - 2 or y >= c.y - 2:
				for x in c.x:
					_next[x + 65 * (y + 41 * z)] = -2
			else:
				for x in [0, 1, c.x - 2, c.x - 1]:
					_next[x + 65 * (y + 41 * z)] = -2
	_frontier = PackedInt32Array()
	_head = 0
	var goal := Vector3i((Vector3(Soil.NEST.x, Soil.FLOOR + 0.4, Soil.NEST.z) / Soil.CELL).round())
	for z in range(-2, 3):
		for x in range(-2, 3):
			var i := goal.x + x + 65 * (goal.y + 41 * (goal.z + z))
			_next[i] = 0
			_frontier.append(i)
