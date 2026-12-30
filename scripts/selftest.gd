extends Node
## Prueft das Zusammenspiel ohne Menschen.
##
## Aufruf:  godot --headless --path . -- --selftest --role=host --players=3
##          godot --headless --path . -- --selftest --role=join --players=3
## Jede Ameise graebt einen eigenen Gang. Am Ende muss der Fingerabdruck des
## Erdreichs auf allen Rechnern gleich sein.

var _args := {}


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=")
		_args[parts[0]] = parts[1] if parts.size() > 1 else "1"
	_run.call_deferred()


func _run() -> void:
	var main: Node = get_parent()
	var players := int(_args.get("players", "2"))
	await _wait(float(_args.get("delay", "0")))
	var start := Time.get_ticks_msec()
	if _args.get("role") == "host":
		main.host()
	else:
		main.join(_args.get("address", "127.0.0.1"))
	if not await _until(func() -> bool: return main.in_game, 20):
		return _fail("keine Verbindung")
	print("bereit nach %d ms" % (Time.get_ticks_msec() - start))
	var ant: Ant = main.local_ant()
	ant.use_input = false
	var before: String = main.soil.fingerprint()

	# Schraeg an den Eingaengen vorbei in die Erde graben und hineinlaufen.
	ant.look(PI / 4 + ant.color_index * PI / 2 - ant.rotation.y, -0.05)
	var frames: Array[int] = []
	var origin := ant.position
	var until := Time.get_ticks_msec() + 9000
	while Time.get_ticks_msec() < until:
		var t := Time.get_ticks_usec()
		ant.walk(Vector2(0, -1), get_physics_process_delta_time())
		ant.bite()
		await get_tree().physics_frame
		frames.append(Time.get_ticks_usec() - t)
	frames.sort()
	if not await _until(func() -> bool: return main.ants.size() == players, 20):
		return _fail("nur %d Ameisen" % main.ants.size())
	await _until_calm(main)
	if not main.in_game:
		return _fail("Verbindung verloren")
	var away := origin.distance_to(ant.position)
	print("ERGEBNIS ameisen=%d erde=%s veraendert=%s weg=%.1f bild_ms=%.1f/%.1f/%.1f y=%.1f" % [
		main.ants.size(), main.soil.fingerprint(), before != main.soil.fingerprint(),
		away, frames[frames.size() / 2] / 1000.0, frames[frames.size() * 95 / 100] / 1000.0, frames[-1] / 1000.0, ant.position.y])
	if _args.get("role") == "host":
		await _until(func() -> bool: return main.ants.size() == 1, 20)
	main.leave()
	await _wait(0.3)
	get_tree().quit(0 if away > 4 else 1)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


## Wartet, bis vier Sekunden lang niemand mehr gegraben hat.
func _until_calm(main: Node) -> void:
	var last := ""
	while main.in_game and last != main.soil.fingerprint():
		last = main.soil.fingerprint()
		await _wait(4.0)


func _until(condition: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not condition.call():
		if Time.get_ticks_msec() > end:
			return false
		await get_tree().process_frame
	return true


func _fail(reason: String) -> void:
	print("FEHLER: ", reason)
	get_tree().quit(1)
