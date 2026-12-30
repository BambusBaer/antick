class_name Round
extends Node3D
## Regeln einer Runde: Tag und Nacht, Blut, Rohstoffe, Lager, Baenke, Brut.
##
## Der Gastgeber rechnet, alle anderen bekommen mehrmals je Sekunde den Stand.

signal message(text: String)

const WAVES := 3
const FIRST_DAY := 40.0
const DAY := 100.0
const HOWL_BEFORE := 10.0
const BROOD_LIFE := 200.0
## Die Lebenspunkte der Brut, als Eier gezaehlt.
const EGGS := 20
const RESPAWN := 5.0
## Je Rohstoff, damit volle Erdtaschen nicht die Beute verhindern.
const BAG_SIZE := 15
const SYNC_INTERVAL := 0.2

const BROOD := Vector3(16, Soil.FLOOR, 16)
const STORE := Vector3(13.6, Soil.FLOOR, 18.4)
const MUSHROOM := Vector3(18.4, Soil.FLOOR, 13.6)
const NAMES := {"erde": "Erde", "blatt": "Blatt", "harz": "Harz", "kiesel": "Kiesel",
	"chitin": "Chitin", "blut": "Blut"}
const ENTRANCES: Array[Vector3] = [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT]
const DIRECTIONS := ["Norden", "Osten", "Süden", "Westen"]
const SPOTS := [
	{"kind": "blatt", "angle": 45, "radius": 12.0}, {"kind": "harz", "angle": 135, "radius": 12.0},
	{"kind": "kiesel", "angle": 225, "radius": 12.0}, {"kind": "blatt", "angle": 315, "radius": 12.0},
	{"kind": "harz", "angle": 68, "radius": 7.0}, {"kind": "kiesel", "angle": 248, "radius": 7.0}]
const SPOT_AMOUNT := 12
const BENCHES := {
	"waffenbank": {"name": "Waffenbank", "cost": {"erde": 10, "chitin": 3}},
	"kochstelle": {"name": "Kochstelle", "cost": {"erde": 10, "kiesel": 4}}}
const WORK := {
	"speer": {"name": "Stachelspeer", "cost": {"chitin": 2}, "at": "waffenbank"},
	"zangen": {"name": "Zangen schärfen", "cost": {"kiesel": 4, "harz": 2}, "at": "waffenbank"},
	"essen": {"name": "Blutblatt essen", "cost": {"blatt": 1, "blut": 1}, "at": "kochstelle"}}
const MODELS := {
	"kokon": preload("res://models/kokon.glb"), "brut": preload("res://models/brut.glb"),
	"lager": preload("res://models/lager.glb"), "leuchtpilz": preload("res://models/leuchtpilz.glb"),
	"waffenbank": preload("res://models/waffenbank.glb"), "kochstelle": preload("res://models/kochstelle.glb"),
	"blatt": preload("res://models/blattstelle.glb"), "harz": preload("res://models/harzstelle.glb"),
	"kiesel": preload("res://models/kieselstelle.glb"), "chitin": preload("res://models/chitinstueck.glb"),
	"blut": preload("res://models/blutstropfen.glb")}
const SOUNDS := {
	"heulschrei": preload("res://sounds/heulschrei.wav"), "graben": preload("res://sounds/graben.wav"),
	"treffer": preload("res://sounds/treffer.wav"), "platzen": preload("res://sounds/platzen.wav"),
	"sammeln": preload("res://sounds/sammeln.wav"), "saugen": preload("res://sounds/saugen.wav"),
	"fertig": preload("res://sounds/fertig.wav"), "aua": preload("res://sounds/aua.wav")}

var soil: Soil
var swarm: Swarm
## Kennung -> Ant, gehoert dem Hauptknoten.
var ants := {}
## Kennung -> Platz 0 bis 3, gehoert dem Hauptknoten.
var slots := {}
var active := false

## Alles, was an die anderen geht.
var state := {}
## Kennung -> {blood, bag, spear, jaws, dead, stuck}
var players := {}

var _sync_wait := 0.0
var _spawn_queue := []
var _spawn_wait := 0.0
var _howled := false
var _next_pickup := 1
var _strike_wait := {}
var _clock := 0.0
var _cocoons: Array[Node3D] = []
var _spot_views: Array[Node3D] = []
var _bench_views: Array[Node3D] = []
var _pickup_views := {}
var _brood_view: Node3D


func _ready() -> void:
	swarm = Swarm.new()
	swarm.name = "Swarm"
	swarm.round_state = self
	add_child(swarm)
	_brood_view = _place("brut", BROOD)
	_place("lager", STORE)
	_place("leuchtpilz", MUSHROOM)
	for slot in 4:
		_cocoons.append(_place("kokon", cocoon_position(slot)))
	for i in SPOTS.size():
		var view := _place(SPOTS[i].kind, spot_position(i))
		view.rotation.y = i * 1.7
		_spot_views.append(view)
	hide()


func _place(model: String, at: Vector3) -> Node3D:
	var view: Node3D = MODELS[model].instantiate()
	add_child(view)
	view.position = at
	return view


static func cocoon_position(slot: int) -> Vector3:
	var angle := deg_to_rad([27, 63, 207, 243][slot])
	return BROOD + Vector3(cos(angle), 0, sin(angle)) * 3.3


static func spawn_position(slot: int) -> Vector3:
	return cocoon_position(slot).lerp(BROOD, 0.32) + Vector3.UP * 0.5


static func spot_position(i: int) -> Vector3:
	var angle := deg_to_rad(SPOTS[i].angle)
	var x: float = Soil.NEST.x + cos(angle) * SPOTS[i].radius
	var z: float = Soil.NEST.z + sin(angle) * SPOTS[i].radius
	return Vector3(x, Soil.ground_height(x, z) - 0.05, z)


## Neue Runde. Beim Gastgeber mit frischem Stand, bei den anderen mit dem empfangenen.
func begin(new_soil: Soil, received := {}) -> void:
	soil = new_soil
	swarm.reset(soil)
	active = true
	show()
	_spawn_queue.clear()
	_howled = false
	if received.is_empty():
		players = {}
		var amounts := []
		for i in SPOTS.size():
			amounts.append(SPOT_AMOUNT)
		var stock := {}
		for kind: String in NAMES:
			stock[kind] = 0
		state = {"phase": "tag", "time": FIRST_DAY, "wave": 0, "level": 1, "brood": BROOD_LIFE,
			"stock": stock, "benches": [], "spots": amounts, "pickups": {}, "ticks": 0, "from": 0,
			"kills": [0, 0], "gnawed": [0.0, 0.0]}
		for id: int in slots:
			add_player(id)
		# Die erste Wegsuche schon jetzt, damit sie nachts bereitsteht.
		swarm.paths.finish()
	else:
		state = received.state
		players = received.players
	_protect()
	_update_views()


func end() -> void:
	active = false
	hide()
	swarm.ticks.clear()
	for view: Node3D in _pickup_views.values():
		view.queue_free()
	_pickup_views.clear()


func snapshot() -> Dictionary:
	return {"state": state, "players": players}


func add_player(id: int) -> void:
	var bag := {}
	for kind: String in NAMES:
		bag[kind] = 0
	players[id] = {"blood": 100.0, "bag": bag, "spear": false, "jaws": 0, "dead": 0.0, "stuck": false}


func remove_player(id: int) -> void:
	players.erase(id)


func is_dead(id: int) -> bool:
	return not players.has(id) or players[id].dead > 0


func slot_of(id: int) -> int:
	return slots.get(id, -1)


func ant_in_slot(slot: int) -> Ant:
	for id: int in slots:
		if slots[id] == slot:
			return ants.get(id)
	return null


## 1 bei vollem Blut, 0,5 kurz vor dem Ende. Gutes Essen darf darueber hinaus.
static func size_for(blood: float) -> float:
	return 0.5 + 0.5 * blood / 100.0


func damage_factor(id: int) -> float:
	return 0.6 + 0.4 * players[id].blood / 100.0


# --- Ablauf, nur Gastgeber ---------------------------------------------------

func _physics_process(delta: float) -> void:
	if not active or not multiplayer.is_server():
		return
	_clock += delta
	if state.phase == "tag" or state.phase == "nacht":
		_run_clock(delta)
		_run_players(delta)
		swarm.simulate(delta)
	_sync_wait -= delta
	if _sync_wait <= 0:
		sync_now()


func sync_now() -> void:
	_sync_wait = SYNC_INTERVAL
	state.ticks = swarm.ticks.size() + _spawn_queue.size()
	_receive.rpc(state, players)


func _run_clock(delta: float) -> void:
	if state.phase == "tag":
		state.time -= delta
		if state.time <= HOWL_BEFORE and not _howled:
			_howled = true
			state.from = randi() % 4
			var gate := Soil.NEST + ENTRANCES[state.from] * 14.0
			gate.y = Soil.ground_height(gate.x, gate.z) + 1.0
			_howl.rpc(gate, state.from)
		if state.time <= 0:
			state.phase = "nacht"
			state.wave += 1
			_plan_wave()
		return
	_spawn_wait -= delta
	if _spawn_wait <= 0 and not _spawn_queue.is_empty():
		_spawn_wait = maxf(1.6 - 0.3 * state.wave, 0.6)
		var order: Dictionary = _spawn_queue.pop_front()
		var dir := ENTRANCES[order.gate]
		var side := dir.cross(Vector3.UP) * randf_range(-5, 5)
		swarm.spawn(order.kind, Soil.NEST + dir * 14.3 + side, 1.0 + 0.35 * (state.level - 1))
	if _spawn_queue.is_empty() and swarm.ticks.is_empty():
		_howled = false
		if state.wave >= WAVES:
			state.phase = "gewonnen"
			_tell.rpc("Geschafft! Die Brut lebt.")
			play.rpc("fertig", BROOD)
		else:
			state.phase = "tag"
			state.time = DAY
			for i in SPOTS.size():
				state.spots[i] = SPOT_AMOUNT
			_tell.rpc("Die Nacht ist überstanden. Nächste Nacht in %d Sekunden." % int(DAY))


func _plan_wave() -> void:
	var count: int = players.size()
	var level: int = state.level
	var wave: int = state.wave
	var nymphs := 4 + 2 * wave + 3 * (count - 1) + 2 * (level - 1)
	var big := 0 if wave == 1 and level == 1 else (wave - 1) * 2 + (count - 1) * (wave - 1) + level - 1
	for i in nymphs:
		_spawn_queue.append({"kind": Swarm.NYMPH, "gate": state.from})
	for i in big:
		_spawn_queue.insert(randi() % (_spawn_queue.size() + 1), {"kind": Swarm.TICK, "gate": state.from})
	# In spaeteren Naechten kommt ein Teil von einer zweiten Seite.
	if wave >= 3 or level > 1:
		var second := (int(state.from) + 1 + randi() % 3) % 4
		for i in range(0, _spawn_queue.size(), 3):
			_spawn_queue[i].gate = second
	_tell.rpc("Nacht %d: Die Zecken kommen!" % wave)


func _run_players(delta: float) -> void:
	for id: int in players:
		var p: Dictionary = players[id]
		if p.dead > 0:
			p.dead -= delta
			if p.dead <= 0:
				p.dead = 0.0
				p.blood = 100.0
				sync_now()
				_hatch.rpc(id)
			continue
		p.stuck = swarm.tick_on(id) != 0
		var ant: Ant = ants.get(id)
		if ant == null:
			continue
		_collect(id, ant)
		if ant.position.distance_to(STORE) < 2.3 and _bag_count(p) > 0:
			for kind: String in p.bag:
				state.stock[kind] += p.bag[kind]
				p.bag[kind] = 0
			play.rpc("sammeln", STORE)


func _bag_count(p: Dictionary) -> int:
	var total := 0
	for kind: String in p.bag:
		total += p.bag[kind]
	return total


func _give(id: int, kind: String) -> bool:
	if players[id].bag[kind] >= BAG_SIZE:
		return false
	players[id].bag[kind] += 1
	return true


func _collect(id: int, ant: Ant) -> void:
	for key: int in state.pickups.keys():
		if ant.position.distance_to(state.pickups[key].at) < 1.4 and _give(id, state.pickups[key].kind):
			state.pickups.erase(key)
			play.rpc("sammeln", ant.position)


func take_blood(id: int, amount: float) -> float:
	var p: Dictionary = players[id]
	var got := minf(p.blood, amount)
	p.blood -= got
	if p.blood <= 0 and p.dead <= 0:
		p.dead = RESPAWN
		p.stuck = false
		for kind: String in p.bag:
			p.bag[kind] = 0
		_tell.rpc("Ameise %d ist leer gesaugt und schlüpft gleich neu." % (slot_of(id) + 1))
	return got


func eggs_lost() -> int:
	return EGGS - ceili(state.brood / BROOD_LIFE * EGGS)


func damage_brood(amount: float, kind: int) -> void:
	state.gnawed[kind] += minf(amount, maxf(state.brood, 0.0))
	state.brood -= amount
	if state.brood <= 0 and state.phase != "verloren":
		state.brood = 0.0
		state.phase = "verloren"
		swarm.ticks.clear()
		_spawn_queue.clear()
		_tell.rpc("Die Brut ist zerstört.")


func on_tick_died(tick: Dictionary) -> void:
	state.kills[tick.kind] += 1
	for i in Swarm.KINDS[tick.kind].chitin:
		_drop("chitin", tick.at)
	for i in clampi(1 + int(tick.blood / 15.0), 1, 4):
		_drop("blut", tick.at)


func _drop(kind: String, at: Vector3) -> void:
	var spot := at + Vector3(randf_range(-0.5, 0.5), 0.1, randf_range(-0.5, 0.5))
	state.pickups[_next_pickup] = {"kind": kind, "at": at if soil.is_solid(spot) else spot}
	_next_pickup += 1


# --- Wuensche der Ameisen, der Gastgeber prueft sie ---------------------------

func _sender() -> int:
	var id := multiplayer.get_remote_sender_id()
	return id if id != 0 else 1


## Zubeissen oder zustechen. Trifft Zecke, Schuerfstelle oder Erde, in dieser Reihenfolge.
@rpc("any_peer", "call_local", "reliable")
func act(direction: Vector3, with_spear: bool) -> void:
	var id := _sender()
	if not multiplayer.is_server() or not active or is_dead(id) or not direction.is_finite() \
			or direction.length() < 0.5:
		return
	var ant: Ant = ants.get(id)
	var p: Dictionary = players[id]
	if ant == null or (with_spear and not p.spear):
		return
	if _clock < _strike_wait.get(id, 0.0):
		return
	_strike_wait[id] = _clock + (0.55 if with_spear else 0.25)
	_show_act.rpc(id, with_spear)
	direction = direction.normalized()
	var from := ant.eye()
	var reach := 3.6 if with_spear else 2.4
	var power: float = 32.0 if with_spear else 12.0 + 8.0 * p.jaws
	if swarm.strike(from, direction, reach, power * damage_factor(id), id) or with_spear:
		return
	for i in SPOTS.size():
		var center := spot_position(i) + Vector3.UP * 0.6
		var along := clampf((center - from).dot(direction), 0.0, Ant.REACH)
		if center.distance_to(from + direction * along) < 0.9:
			if state.spots[i] > 0 and _give(id, SPOTS[i].kind):
				state.spots[i] -= 1
				play.rpc("sammeln", center)
			return
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from, from + direction * Ant.REACH, 1))
	if hit:
		var radius: float = Ant.DIG_RADIUS + 0.25 * p.jaws
		if soil.can_dig(hit.position, radius):
			_dig.rpc(id, hit.position, radius)


@rpc("authority", "call_local", "reliable")
func _dig(id: int, at: Vector3, radius: float) -> void:
	if not active:
		return
	var removed := soil.dig(at, radius)
	play_here("graben", at)
	if removed and multiplayer.is_server() and players.has(id):
		_give(id, "erde")


@rpc("authority", "call_local", "reliable")
func _show_act(id: int, with_spear: bool) -> void:
	if ants.has(id) and not ants[id].is_local:
		ants[id].show_act(with_spear)


## Was diese Ameise hier gerade bauen oder herstellen kann. Gilt fuer beide Seiten gleich.
func options(id: int) -> Array:
	var ant: Ant = ants.get(id)
	var list := []
	if ant == null or is_dead(id) or not active:
		return list
	for bench: Dictionary in state.benches:
		if ant.position.distance_to(bench.at) > 2.6:
			continue
		for key: String in WORK:
			var done: bool = (key == "speer" and players[id].spear) or (key == "zangen" and players[id].jaws > 0)
			if WORK[key].at == bench.kind and not done:
				list.append({"key": key, "name": WORK[key].name, "cost": WORK[key].cost,
					"why": "" if _affordable(WORK[key].cost) else "zu wenig im Lager"})
		return list
	for key: String in BENCHES:
		if state.benches.any(func(b: Dictionary) -> bool: return b.kind == key):
			continue
		var why := _bench_problem(ant)
		if why == "" and not _affordable(BENCHES[key].cost):
			why = "zu wenig im Lager"
		list.append({"key": key, "name": BENCHES[key].name + " bauen", "cost": BENCHES[key].cost, "why": why})
	return list


## Sucht rund um die Ameise die Stelle mit genug Platz.
func bench_place(ant: Ant) -> Vector3:
	for ring in 3:
		for i in 8:
			var at := ant.position + Vector3(ring * 0.5, 0, 0).rotated(Vector3.UP, i * PI / 4)
			if soil.is_solid(at):
				continue
			for k in 12:
				if soil.is_solid(at + Vector3.DOWN * 0.15):
					break
				at.y -= 0.15
			if soil.is_open(at + Vector3.UP * 1.1, 0.85):
				return at
			if ring == 0:
				break
	return Vector3.INF


## Jede Bank braucht eine eigene, selbst gegrabene Kammer.
func _bench_problem(ant: Ant) -> String:
	var at := bench_place(ant)
	if at == Vector3.INF:
		return "Kammer zu eng, grabt mehr Platz"
	if Vector2(at.x - Soil.NEST.x, at.z - Soil.NEST.z).length() < 6.5:
		return "braucht eine eigene Kammer, grabt eine"
	if Soil.ground_height(at.x, at.z) - at.y < 2.5:
		return "nur tief im Bau"
	for bench: Dictionary in state.benches:
		if bench.at.distance_to(at) < 5.0:
			return "zu nah an der anderen Bank"
	return ""


func _affordable(cost: Dictionary) -> bool:
	for kind: String in cost:
		if state.stock[kind] < cost[kind]:
			return false
	return true


@rpc("any_peer", "call_local", "reliable")
func order(key: String) -> void:
	var id := _sender()
	if not multiplayer.is_server():
		return
	for option: Dictionary in options(id):
		if option.key != key or option.why != "":
			continue
		for kind: String in option.cost:
			state.stock[kind] -= option.cost[kind]
		var p: Dictionary = players[id]
		match key:
			"speer":
				p.spear = true
			"zangen":
				p.jaws = 1
			"essen":
				p.blood = minf(p.blood + 50.0, 120.0)
			_:
				state.benches.append({"kind": key, "at": bench_place(ants[id])})
				_tell.rpc(BENCHES[key].name + " steht!")
		play.rpc("fertig", ants[id].position)
		sync_now()
		return


## Kreis-Minispiel geschafft: Die eigene Zecke faellt ab.
@rpc("any_peer", "call_local", "reliable")
func shake_off() -> void:
	var tick := swarm.tick_on(_sender())
	if multiplayer.is_server() and tick != 0:
		swarm.release(tick)


## New Game Plus: Der Bau bleibt, die Naechte werden haerter.
func next_season() -> void:
	if state.phase != "gewonnen":
		return
	state.phase = "tag"
	state.level += 1
	state.wave = 0
	state.time = DAY
	state.brood = BROOD_LIFE
	state.gnawed = [0.0, 0.0]
	_howled = false
	_tell.rpc("Staffel %d: Die Zecken werden zäher." % state.level)


# --- Meldungen an alle --------------------------------------------------------

@rpc("authority", "reliable")
func _receive(new_state: Dictionary, new_players: Dictionary) -> void:
	if not active:
		return
	state = new_state
	players = new_players


@rpc("authority", "call_local", "reliable")
func _hatch(id: int) -> void:
	if ants.has(id):
		ants[id].place(spawn_position(slot_of(id)))


@rpc("authority", "call_local", "reliable")
func _howl(at: Vector3, from: int) -> void:
	_sound("heulschrei", at, 60.0)
	message.emit("Heulschrei aus dem %s! Gleich wird es Nacht." % DIRECTIONS[from])


@rpc("authority", "call_local", "reliable")
func _tell(text: String) -> void:
	message.emit(text)


@rpc("authority", "call_local", "unreliable")
func play(sound: String, at: Vector3) -> void:
	play_here(sound, at)


func play_here(sound: String, at: Vector3) -> void:
	_sound(sound, at, 22.0)


func _sound(sound: String, at: Vector3, distance: float) -> void:
	var player := AudioStreamPlayer3D.new()
	player.stream = SOUNDS[sound]
	player.max_distance = distance
	player.unit_size = distance / 4.0
	player.pitch_scale = randf_range(0.92, 1.08)
	add_child(player)
	player.position = at
	player.play()
	player.finished.connect(player.queue_free)


# --- Anzeige ------------------------------------------------------------------

func _process(delta: float) -> void:
	if not active:
		return
	_update_views()
	for id: int in players:
		if ants.has(id):
			ants[id].apply(players[id], delta)
	for view: Node3D in _pickup_views.values():
		view.rotation.y += 2.0 * delta


func _protect() -> void:
	soil.protected.clear()
	for i in SPOTS.size():
		soil.protected.append(spot_position(i))
	for bench: Dictionary in state.benches:
		soil.protected.append(bench.at)


func _update_views() -> void:
	for slot in 4:
		# Der Kokon ist ganz, solange niemand daraus geschluepft ist.
		var hatched := false
		for id: int in slots:
			if slots[id] == slot and not is_dead(id):
				hatched = true
		_cocoons[slot].scale = _cocoons[slot].scale.lerp(
			Vector3(1.25, 0.3, 1.25) if hatched else Vector3.ONE, 0.08)
	_brood_view.scale = Vector3.ONE * (0.55 + 0.45 * state.brood / BROOD_LIFE)
	for i in SPOTS.size():
		_spot_views[i].scale = Vector3.ONE * (0.35 + 0.65 * state.spots[i] / float(SPOT_AMOUNT))
	if _bench_views.size() != state.benches.size():
		for view in _bench_views:
			view.queue_free()
		_bench_views.clear()
		for bench: Dictionary in state.benches:
			var view := _place(bench.kind, bench.at)
			var toward: Vector3 = Soil.NEST - bench.at
			view.rotation.y = atan2(toward.x, toward.z)
			_bench_views.append(view)
			var light := OmniLight3D.new()
			light.light_color = Color(1.0, 0.8, 0.55)
			light.light_energy = 0.9
			light.omni_range = 5.0
			light.position = Vector3(0, 1.7, 0.6)
			view.add_child(light)
		_protect()
	for key: int in state.pickups:
		if not _pickup_views.has(key):
			_pickup_views[key] = _place(state.pickups[key].kind, state.pickups[key].at)
	for key: int in _pickup_views.keys():
		if not state.pickups.has(key):
			_pickup_views[key].queue_free()
			_pickup_views.erase(key)
