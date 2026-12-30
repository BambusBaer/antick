extends SceneTree
## Macht Kontrollbilder: ein Gastgeber stellt eine Szene, ein Mitspieler knipst.
## Aufruf:  godot --headless --path . -s tools/bilder.gd -- --host &
##          godot --path . -s tools/bilder.gd -- --out=/pfad/praefix

var main: Node
var game: Node


func _init() -> void:
	_run.call_deferred()


func seconds(time: float) -> void:
	await create_timer(time).timeout


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	game = main.round_state
	if "--host" in OS.get_cmdline_user_args():
		await _pose()
	else:
		await _photograph()
	quit()


func _pose() -> void:
	main.host()
	main.local_ant().use_input = false
	while main.ants.size() < 2:
		await process_frame
	var guest: int = main.ants.keys()[1]
	var me: Node = main.local_ant()
	main.soil.protected.clear()
	for step in 12:
		game._dig.rpc(0, Vector3(16, 4.3, 16) + Vector3(0.707, 0, 0.707) * (4.0 + step * 0.45), 1.5)
	game.state.benches = [{"kind": "waffenbank", "at": Vector3(22.6, 3.0, 22.6)}]
	game.state.stock.chitin = 7
	game.state.stock.erde = 14
	game.players[1].spear = true
	game.players[guest].spear = true
	me.place(Vector3(15.2, 3.8, 13.2))
	me.look(PI, 0)
	for i in 5:
		game.swarm.spawn(i % 2, Vector3(16, 0, 3), 1.0)
	var i := 0
	for t: Dictionary in game.swarm.ticks.values():
		t.at = Vector3(12.5 + i * 0.8, 3.4, 11.8 + (i % 2) * 0.7)
		t.heading = Vector3(0.2, 0, 1).normalized()
		t.stun = 100.0
		i += 1
	game.swarm.ticks.values()[3].blood = 60.0
	game.players[1].blood = 75.0
	game.state.phase = "nacht"
	game.state.wave = 2
	await seconds(9)
	game.swarm.ticks.values()[1].host = 1
	await seconds(4)
	game.swarm.ticks.values()[3].host = guest
	await seconds(12)


func _photograph() -> void:
	# Ohne Grafikkarte dauert jedes Bild lange, deshalb nur die Aufnahmen zeichnen.
	# Braucht --fixed-fps nicht, weil der Gastgeber in echter Zeit laeuft.
	RenderingServer.render_loop_enabled = false
	main.join("127.0.0.1")
	while not main.in_game:
		await process_frame
	var me: Node = main.local_ant()
	me.use_input = false
	await seconds(2)
	me.place(Vector3(14.6, 3.8, 15.6))
	me.look(0.25 - me.rotation.y, -0.12)
	await seconds(1)
	await _save("1_zecken")
	var camera := Camera3D.new()
	main.add_child(camera)
	camera.fov = 65
	camera.make_current()
	await _view(camera, Vector3(12.0, 5.4, 20.6), Vector3(16.5, 3.6, 15), "2_bau")
	await _view(camera, Vector3(20.6, 4.7, 20.9), Vector3(22.6, 3.5, 22.6), "3_bank")
	await _view(camera, Vector3(28, 17.5, 28), Vector3(18, 13.5, 18), "4_aussen")
	await seconds(maxf(0.0, 9.5 - Time.get_ticks_msec() / 1000.0 + 2.0))
	await _view(camera, Vector3(16.6, 4.5, 15.2), Vector3(15.2, 3.8, 13.2), "5_gesaugt")
	await _view(camera, Vector3(16.5, 4.9, 12.0), Vector3(15.2, 3.7, 13.4), "5_speer")
	camera.queue_free()
	me._camera.make_current()
	while me.stuck == false:
		await process_frame
	await seconds(1.6)
	await _save("6_minispiel")


func _view(camera: Camera3D, from: Vector3, to: Vector3, name: String) -> void:
	camera.position = from
	camera.look_at(to)
	await _save(name)


func _save(name: String) -> void:
	var out := "bild_"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	RenderingServer.render_loop_enabled = true
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + name + ".png")
	RenderingServer.render_loop_enabled = false
