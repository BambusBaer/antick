class_name Swarm
extends Node3D
## Alle Zecken. Der Gastgeber bewegt sie, die anderen zeigen nur ihren Stand.

const MODEL := preload("res://models/zecke.glb")
const NYMPH := 0
const TICK := 1
const KINDS := [
	{"speed": 2.7, "life": 24.0, "size": 0.65, "chitin": 1, "gnaw": 3.0},
	{"speed": 2.0, "life": 50.0, "size": 1.0, "chitin": 2, "gnaw": 7.0},
]
const SIGHT := 7.0
const SEND_INTERVAL := 0.1
const FIELDS := 12
## Blut je Sekunde, das eine festgesaugte Zecke zieht.
const SUCK := 7.0
const CRAWL_SOUND := preload("res://sounds/krabbeln.wav")
## Leises Krabbeln, so weit ist es zu hoeren.
const CRAWL_RANGE := 14.0
const CRAWL_VOLUME := -6.0

var round_state: Node  # Round, ohne Typ wegen gegenseitiger Abhaengigkeit
var soil: Soil
var paths: Paths
## Nur beim Gastgeber gefuellt.
var ticks := {}

var _views := {}
var _next_id := 1
var _send_wait := 0.0


func reset(new_soil: Soil) -> void:
	soil = new_soil
	paths = Paths.new(soil)
	ticks.clear()
	_next_id = 1
	for view: Dictionary in _views.values():
		view.node.queue_free()
	_views.clear()


func spawn(kind: int, at: Vector3, strength: float) -> void:
	var info: Dictionary = KINDS[kind]
	at.y = Soil.ground_height(at.x, at.z) + 0.3
	ticks[_next_id] = {
		"kind": kind, "at": at, "normal": Vector3.UP, "heading": Vector3.FORWARD,
		"life": info.life * strength, "blood": 0.0, "host": 0, "taken": 0.0, "wait": 0.0, "stun": 0.0,
		"node": -1, "node_age": 0.0,
		"gap": INF, "chase": 0.0, "bored": 0.0}
	_next_id += 1


## Laeuft nur beim Gastgeber.
func simulate(delta: float) -> void:
	paths.work()
	if not paths.is_ready():
		return
	for id: int in ticks.keys():
		if not ticks.has(id):
			continue  # Die Runde kann mitten im Durchlauf enden.
		_move(id, ticks[id], delta)
	_send_wait -= delta
	if _send_wait <= 0:
		_send_wait = SEND_INTERVAL
		_show.rpc(_pack())


func size_of(tick: Dictionary) -> float:
	return KINDS[tick.kind].size * (1.0 + tick.blood / 45.0)


## Trifft die naechste Zecke in Blickrichtung. Liefert, ob es einen Treffer gab.
func strike(from: Vector3, direction: Vector3, reach: float, damage: float, attacker: int) -> bool:
	var best := 0
	var best_distance := reach
	for id: int in ticks:
		var tick: Dictionary = ticks[id]
		# An sich selbst kommt man nicht heran, dafuer gibt es das Abschuetteln.
		if tick.host == attacker:
			continue
		var center: Vector3 = tick.at + tick.normal * 0.15
		var along := clampf((center - from).dot(direction), 0.0, reach)
		var miss := center.distance_to(from + direction * along)
		if miss < 0.45 + 0.35 * size_of(tick) and along < best_distance:
			best = id
			best_distance = along
	if best == 0:
		return false
	hurt(best, damage)
	return true


func hurt(id: int, damage: float) -> void:
	var tick: Dictionary = ticks[id]
	tick.life -= damage
	if tick.host != 0:
		release(id)
	else:
		tick.stun = maxf(tick.stun, 0.25)
	if tick.life <= 0:
		ticks.erase(id)
		round_state.on_tick_died(tick)
		_burst.rpc(tick.at, size_of(tick), tick.blood > 5)
	else:
		round_state.play.rpc("treffer", tick.at)


func release(id: int) -> void:
	var tick: Dictionary = ticks[id]
	tick.host = 0
	tick.stun = 2.0


func tick_on(ant_id: int) -> int:
	for id: int in ticks:
		if ticks[id].host == ant_id:
			return id
	return 0


func _move(id: int, tick: Dictionary, delta: float) -> void:
	tick.stun -= delta
	tick.wait -= delta
	if tick.host != 0:
		_suck(id, tick, delta)
		return
	if tick.stun > 0:
		return
	var info: Dictionary = KINDS[tick.kind]
	var size := size_of(tick)
	tick.bored -= delta
	var target := _nearest_ant(tick.at) if tick.bored <= 0 else null
	var goal := Vector3.ZERO
	var brood: Vector3 = round_state.BROOD
	if target:
		var gap: float = target.position.distance_to(tick.at)
		# Kommt sie nicht naeher, etwa an der Decke ueber der Ameise, geht sie zur Brut.
		if gap < tick.gap - 0.1 or gap < 1.6:
			tick.gap = gap
			tick.chase = 0.0
		tick.chase += delta
		if tick.chase > 1.5:
			tick.bored = 4.0
			tick.gap = INF
			tick.chase = 0.0
		if gap < 1.1 + 0.3 * size and tick.wait <= 0:
			if tick.kind == TICK and tick_on(target.id) == 0:
				tick.host = target.id
				tick.taken = 0.0
				round_state.play.rpc("aua", target.position)
				return
			tick.wait = 1.1
			tick.blood += round_state.take_blood(target.id, 7.0)
			tick.life += 3.0
			round_state.play.rpc("aua", target.position)
		if gap < 0.8:
			return
		goal = target.position
	elif tick.at.distance_to(brood) < 1.9:
		round_state.damage_brood(info.gnaw * size * delta, tick.kind)
		tick.heading = (brood - tick.at).normalized()
		return
	else:
		goal = _follow_path(tick, delta)
	if target:
		tick.node = -1
	var way: Vector3 = goal - tick.at
	way -= tick.normal * way.dot(tick.normal) * (0.8 if target else 0.0)
	if way.length() < 0.02:
		return
	# Volle Zecken sind staerker, aber traeger.
	var speed: float = info.speed / (1.0 + tick.blood / 90.0)
	var before: Vector3 = tick.at
	tick.at += way.normalized() * minf(speed * delta, way.length())
	tick.normal = tick.normal.lerp(soil.normal_at(tick.at), 0.25).normalized()
	# Auf der Oberflaeche halten.
	var height := (Soil.SOLID - soil.sample(tick.at)) / Soil.SLOPE
	tick.at += soil.normal_at(tick.at) * clampf(0.04 - height, -6.0 * delta, 12.0 * delta)
	var moved: Vector3 = tick.at - before
	moved -= tick.normal * moved.dot(tick.normal)
	if moved.length() > 0.001:
		tick.heading = tick.heading.lerp(moved.normalized(), 0.2)


## Von Wegpunkt zu Wegpunkt, so bleibt keine Zecke an Kanten haengen.
func _follow_path(tick: Dictionary, delta: float) -> Vector3:
	tick.node_age += delta
	if not paths.is_valid(tick.node):
		tick.node = paths.nearest(tick.at)
		tick.node_age = 0.0
		if tick.node < 0:
			# Mitten in der Luft, zum Beispiel weil der Boden weggegraben wurde.
			return tick.at + Vector3.DOWN
	var goal := soil.to_surface(paths.point(tick.node))
	if tick.at.distance_to(goal) < 0.3 or tick.node_age > 1.5:
		if tick.node_age > 1.5:
			tick.at = goal
		tick.node = paths.next(paths.next(tick.node))
		tick.node_age = 0.0
		goal = soil.to_surface(paths.point(tick.node))
	return goal


func _suck(id: int, tick: Dictionary, delta: float) -> void:
	var ant: Ant = round_state.ants.get(tick.host)
	if ant == null or round_state.is_dead(tick.host):
		release(id)
		tick.stun = 0.5
		return
	tick.at = ant.position
	tick.normal = Vector3.UP
	var got: float = round_state.take_blood(tick.host, SUCK * delta)
	tick.blood += got
	tick.taken += got
	tick.life += got * 0.4
	if tick.wait <= 0:
		tick.wait = 0.9
		round_state.play.rpc("saugen", ant.position)


func _nearest_ant(at: Vector3) -> Ant:
	var best: Ant = null
	var best_distance := SIGHT
	for id: int in round_state.ants:
		if round_state.is_dead(id):
			continue
		var ant: Ant = round_state.ants[id]
		var distance := ant.position.distance_to(at)
		if distance >= best_distance:
			continue
		# Nur wer nicht hinter Erde steckt, wird bemerkt.
		var free := true
		for i in range(1, 8):
			var p := at.lerp(ant.position, i / 8.0) + Vector3.UP * 0.25
			if soil.sample(p) > Soil.SOLID + 25:
				free = false
				break
		if free:
			best = ant
			best_distance = distance
	return best


func _pack() -> PackedFloat32Array:
	var data := PackedFloat32Array()
	for id: int in ticks:
		var t: Dictionary = ticks[id]
		data.append_array([id, t.kind, t.at.x, t.at.y, t.at.z, t.heading.x, t.heading.y, t.heading.z,
			t.normal.x, t.normal.y, t.normal.z, 0.0])
		# Traeger als Platznummer, denn Kennungen passen nicht genau in 32-Bit-Kommazahlen.
		var slot: int = round_state.slot_of(t.host) + 1 if t.host != 0 else 0
		data[-1] = slot + clampf(size_of(t) / 10.0, 0.0, 0.99)
	return data


@rpc("authority", "call_local", "unreliable_ordered")
func _show(data: PackedFloat32Array) -> void:
	var seen := {}
	for i in range(0, data.size(), FIELDS):
		var id := int(data[i])
		seen[id] = true
		if not _views.has(id):
			_views[id] = _make_view(int(data[i + 1]), Vector3(data[i + 2], data[i + 3], data[i + 4]))
		var view: Dictionary = _views[id]
		view.at = Vector3(data[i + 2], data[i + 3], data[i + 4])
		view.heading = Vector3(data[i + 5], data[i + 6], data[i + 7])
		view.normal = Vector3(data[i + 8], data[i + 9], data[i + 10])
		view.slot = int(data[i + 11]) - 1
		view.size = fmod(data[i + 11], 1.0) * 10.0
	for id: int in _views.keys():
		if not seen.has(id):
			_views[id].node.queue_free()
			_views.erase(id)


func _make_view(kind: int, at: Vector3) -> Dictionary:
	var node: Node3D = MODEL.instantiate()
	add_child(node)
	node.position = at
	var player: AnimationPlayer = node.find_child("AnimationPlayer")
	for clip in ["krabbeln", "saugen"]:
		player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	player.play("krabbeln")
	# Raeumlicher Ton, damit man hoert, woher sie kommt. Grosse klingen tiefer.
	var crawl := AudioStreamPlayer3D.new()
	crawl.stream = CRAWL_SOUND
	crawl.max_distance = CRAWL_RANGE
	crawl.unit_size = CRAWL_RANGE / 4.0
	crawl.volume_db = CRAWL_VOLUME
	crawl.pitch_scale = (1.25 if kind == NYMPH else 0.85) * randf_range(0.9, 1.1)
	node.add_child(crawl)
	crawl.finished.connect(crawl.play)
	crawl.play(randf() * CRAWL_SOUND.get_length())
	return {"node": node, "crawl": crawl, "player": player, "skeleton": node.find_child("Skeleton3D"), "kind": kind,
		"at": at, "heading": Vector3.FORWARD, "normal": Vector3.UP, "slot": -1, "size": KINDS[kind].size}


func _process(delta: float) -> void:
	var weight := 1.0 - exp(-12.0 * delta)
	for view: Dictionary in _views.values():
		var node: Node3D = view.node
		var ant: Ant = round_state.ant_in_slot(view.slot)
		var base: float = KINDS[view.kind].size
		var goal := Basis.IDENTITY
		# Nur wer wirklich krabbelt, ist zu hoeren.
		view.crawl.stream_paused = ant != null or node.position.distance_to(view.at) < 0.04
		if ant:
			# Sitzt der Ameise schraeg vorne auf dem Kopf.
			var s := ant.size
			# In der Ego-Sicht etwas tiefer, damit sie nicht das ganze Bild verdeckt.
			var seat := Vector3(0.25, -0.35, -1.15) if ant.is_local else Vector3(0.12, 0.05, -0.75)
			node.position = ant.position + ant.basis * (seat * s)
			goal = ant.basis * Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, 0.5)
			view.player.play("saugen", 0.2)
		else:
			node.position = node.position.lerp(view.at, weight)
			var side: Vector3 = view.heading.cross(view.normal)
			if side.length() > 0.05:
				side = side.normalized()
				goal = Basis(side, view.normal, side.cross(view.normal))
			else:
				goal = node.basis.orthonormalized()
			view.player.play("krabbeln", 0.2)
		var turned := node.basis.orthonormalized().get_rotation_quaternion() \
			.slerp(goal.get_rotation_quaternion(), weight)
		node.basis = Basis(turned).scaled(Vector3.ONE * base * lerpf(1.0, minf(view.size / base, 3.0), 0.3))
		# Vor allem der Hinterleib schwillt an.
		var swell: float = view.size / base
		var skeleton: Skeleton3D = view.skeleton
		skeleton.set_bone_pose_scale(skeleton.find_bone("sack"), Vector3.ONE * lerpf(1.0, minf(swell, 3.0), 0.6))


@rpc("authority", "call_local", "reliable")
func _burst(at: Vector3, size: float, bloody: bool) -> void:
	round_state.play_here("platzen", at)
	var particles := CPUParticles3D.new()
	particles.one_shot = true
	particles.amount = 24
	particles.explosiveness = 1.0
	particles.lifetime = 0.7
	particles.direction = Vector3.UP
	particles.spread = 80
	particles.initial_velocity_min = 2.0
	particles.initial_velocity_max = 4.5 * sqrt(size)
	particles.gravity = Vector3(0, -12, 0)
	var ball := SphereMesh.new()
	ball.radius = 0.06 * size
	ball.height = 0.12 * size
	ball.radial_segments = 8
	ball.rings = 4
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.65, 0.02, 0.03) if bloody else Color(0.3, 0.2, 0.12)
	material.roughness = 0.2
	ball.material = material
	particles.mesh = ball
	add_child(particles)
	particles.position = at
	particles.emitting = true
	particles.finished.connect(particles.queue_free)
