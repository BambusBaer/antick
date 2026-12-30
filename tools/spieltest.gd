extends SceneTree
## Spielt die Regeln allein durch: Graben, Welle, Beute, Bank, Speer, Festsaugen.
## Aufruf:  godot --headless --path . -s tools/spieltest.gd

var main: Node
var game: Node
var ant: Node
var failures := 0


func _init() -> void:
	_run.call_deferred()


func check(name: String, ok: bool, detail: Variant = "") -> void:
	print("%s  %s  %s" % ["ok    " if ok else "FEHLER", name, detail])
	if not ok:
		failures += 1


func frames(count: int) -> void:
	for i in count:
		await physics_frame


func aim_at(target: Vector3) -> void:
	var d: Vector3 = target - ant.eye()
	ant.look(wrapf(atan2(-d.x, -d.z) - ant.rotation.y, -PI, PI), 0)
	ant.look(0, atan2(d.y, Vector2(d.x, d.z).length()) - ant.pitch)


func nearest() -> Dictionary:
	var best := {}
	for t: Dictionary in game.swarm.ticks.values():
		if best.is_empty() or t.at.distance_to(ant.position) < best.at.distance_to(ant.position):
			best = t
	return best


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	Engine.time_scale = 4.0
	Engine.physics_ticks_per_second = 240
	Engine.max_physics_steps_per_frame = 64
	main.host()
	game = main.round_state
	ant = main.local_ant()
	ant.use_input = false
	var me: Dictionary = game.players[1]
	await frames(30)
	check("Ameise steht im Bau", ant.position.y > 3.3 and ant.position.y < 4.5, ant.position)

	# Eine eigene Kammer graben.
	var room := Vector3(23.5, 4.6, 23.5)
	for t in 400:
		aim_at(room)
		ant.walk(Vector2(0, -1), 1.0 / 60)
		if t % 5 == 0:
			ant.bite()
		await physics_frame
		if ant.position.distance_to(room) < 1.2:
			break
	for t in 40:
		ant.look(0.7, 0)
		ant.look(0, 0.35 + sin(t * 0.8) * 0.5 - ant.pitch)
		ant.bite()
		ant.walk(Vector2.ZERO, 1.0 / 60)
		await frames(20)
	check("Erde gesammelt", me.bag.erde >= 10, me.bag.erde)
	var where: Vector3 = ant.position
	var early: Array = game.options(1)
	check("Kammer taugt fuer eine Bank", early[0].why in ["", "zu wenig im Lager"], early[0].why)

	# Erste Nacht nur mit den Zangen.
	ant.place(game.spawn_position(0))
	game.state.time = 10.5
	await frames(120)
	check("Heulschrei kommt", game._howled)
	game.state.time = 0.05
	await frames(5)
	check("Nacht beginnt", game.state.phase == "nacht", game.state.ticks)
	var first_contact := -1.0
	var start := Time.get_ticks_msec()
	var lowest := 100.0
	var elapsed := 0
	while game.state.phase == "nacht" and elapsed < 60 * 90:
		var t := nearest()
		ant.walk(Vector2.ZERO, 1.0 / 60)
		if not t.is_empty() and t.at.distance_to(ant.position) < 2.4:
			if first_contact < 0:
				first_contact = elapsed / 60.0
			aim_at(t.at + t.normal * 0.15)
			ant.bite()
		lowest = minf(lowest, me.blood)
		elapsed += 1
		await physics_frame
	check("Welle erreicht den Bau", first_contact > 0, "nach %.0f s" % first_contact)
	for t: Dictionary in game.swarm.ticks.values():
		print("        uebrig: ", t)
	check("Welle ist zu schaffen", game.state.phase == "tag" and game.state.brood > 0,
		"%.0f s, wenigstes Blut %.0f, Brut %.0f" % [elapsed / 60.0, lowest, game.state.brood])

	# Beute holen und einlagern.
	for key: int in game.state.pickups.keys():
		if game.state.pickups.has(key):
			ant.place(game.state.pickups[key].at + Vector3.UP * 0.3)
			await frames(3)
	ant.place(game.STORE + Vector3.UP * 0.5)
	await frames(10)
	var stock: Dictionary = game.state.stock
	check("Beute reicht fuer Bank und Speer", stock.erde >= 10 and stock.chitin >= 5, stock)

	ant.place(where)
	for i in 30:
		ant.walk(Vector2.ZERO, 1.0 / 60)
		await physics_frame
	game.order("waffenbank")
	check("Waffenbank gebaut", game.state.benches.size() == 1, game.options(1))
	game.order("speer")
	check("Speer hergestellt", me.spear)

	# Schuerfen.
	var spot: Vector3 = game.spot_position(0)
	ant.place(spot + Vector3(1.6, 0.8, 0))
	aim_at(spot + Vector3.UP * 0.6)
	await frames(60)
	aim_at(spot + Vector3.UP * 0.6)
	ant.bite()
	await frames(5)
	check("Blatt geschuerft", me.bag.blatt == 1, me.bag)

	# Festsaugen, schrumpfen, abschuetteln.
	game.state.phase = "nacht"
	game.state.wave = 2
	ant.place(game.spawn_position(0))
	await frames(10)
	game.swarm.spawn(1, Vector3(16, 0, 3), 1.0)
	var tick: Dictionary = game.swarm.ticks.values()[0]
	tick.at = ant.position + Vector3(1.0, -0.2, 0)
	await frames(80)
	check("Zecke saugt sich fest", game.swarm.tick_on(1) != 0)
	var before: float = me.blood
	await frames(240)
	check("Blut sinkt, Zecke waechst", me.blood < before - 10 and game.swarm.size_of(tick) > 1.2,
		"%.0f, Groesse %.2f" % [me.blood, game.swarm.size_of(tick)])
	check("Ameise schrumpft", ant.size < 0.95, ant.size)
	game.shake_off()
	check("Abschuetteln loest sie", game.swarm.tick_on(1) == 0)
	tick.at = ant.position + ant.basis * Vector3(0, 0, -1.5)
	var life: float = tick.life
	aim_at(tick.at)
	await frames(60)
	aim_at(tick.at + tick.normal * 0.15)
	ant.thrust()
	await frames(5)
	check("Speer trifft", tick.life < life - 15, life - tick.life)

	# Ohne Blut zurueck in den Kokon.
	game.take_blood(1, 500)
	check("Ohne Blut tot", me.dead > 0)
	await frames(60 * 6)
	check("Neu geschluepft", me.dead == 0 and me.blood > 50)

	# Allein gelassene Brut geht verloren.
	ant.place(Vector3(3, 15, 3))
	game.state.brood = 5.0
	tick.host = 0
	tick.node = -1
	tick.at = game.spawn_position(2)
	for i in 60 * 40:
		ant.walk(Vector2.ZERO, 1.0 / 60)
		await physics_frame
		if game.state.phase == "verloren":
			break
	check("Zerstoerte Brut beendet die Runde", game.state.phase == "verloren", [game.state.brood, tick.at, tick.stun, game.swarm.ticks.size()])
	main.restart()
	await frames(10)
	check("Neustart", game.state.phase == "tag" and game.state.benches.is_empty() and main.ants.size() == 1)
	print("FERTIG in %d ms, %d Fehler" % [Time.get_ticks_msec() - start, failures])
	quit(1 if failures else 0)
