extends Node3D
## Menue, Verbindung von bis zu vier Ameisen, Licht und Himmel.
##
## Ein Spieler ist Gastgeber. Nur er entscheidet, was gilt (siehe Round).
## Wer spaeter beitritt, bekommt zuerst den Bau und den Spielstand.

const PORT := 24270
const MAX_PLAYERS := 4
const SEND_INTERVAL := 0.05

var soil: Soil
var round_state: Round
var ants := {}
var in_game := false
## Fuer Tests mit --port=… aenderbar.
var port := PORT

var _send_wait := 0.0
var _slots := {}
var _menu: Control
var _address: LineEdit
var _status: Label
var _hud: Hud
var _defeat: Defeat
var _sun: DirectionalLight3D
var _environment: Environment
var _sky: ProceduralSkyMaterial
var _pause: Control


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			port = int(arg.get_slice("=", 1))
	_build_world()
	round_state = Round.new()
	round_state.name = "Round"
	round_state.ants = ants
	add_child(round_state)
	var sun_face := SunFace.new()
	sun_face.round_state = round_state
	add_child(sun_face)
	_build_interface()
	round_state.message.connect(_hud.announce)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(func() -> void: _request_world.rpc_id(1))
	multiplayer.connection_failed.connect(func() -> void: leave("Keine Verbindung. Stimmt die Adresse?"))
	multiplayer.server_disconnected.connect(func() -> void: leave("Der Gastgeber hat das Spiel beendet."))
	if OS.get_cmdline_user_args().has("--selftest"):
		var test := Node.new()
		test.set_script(load("res://scripts/selftest.gd"))
		add_child(test)


func host() -> bool:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(port, MAX_PLAYERS - 1) != OK:
		_status.text = "Port %d ist belegt. Läuft das Spiel schon?" % port
		return false
	multiplayer.multiplayer_peer = peer
	_new_soil()
	soil.generate()
	_slots = {1: 0}
	round_state.slots = _slots
	round_state.begin(soil)
	_enter()
	return true


func join(address: String) -> bool:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, port) != OK:
		_status.text = "Diese Adresse ist ungültig."
		return false
	multiplayer.multiplayer_peer = peer
	_status.text = "Verbinde mit %s …" % address
	return true


func leave(message := "") -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	in_game = false
	round_state.end()
	_clear_ants()
	_slots = {}
	if soil:
		soil.queue_free()
		soil = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_menu.show()
	_hud.hide()
	_status.text = message


func _clear_ants() -> void:
	for ant: Ant in ants.values():
		ant.free()
	ants.clear()


## Nach einer Niederlage: frischer Bau fuer alle, die gerade da sind.
func restart() -> void:
	_clear_ants()
	_new_soil()
	soil.generate()
	round_state.begin(soil)
	_enter()
	for id: int in _slots:
		if id != 1:
			_receive_world.rpc_id(id, soil.density.compress(FileAccess.COMPRESSION_ZSTD), _slots, round_state.snapshot())


func local_ant() -> Ant:
	return ants.get(multiplayer.get_unique_id())


func _new_soil() -> void:
	if soil:
		soil.free()
	soil = Soil.new()
	add_child(soil)


func _enter() -> void:
	# Erst der Boden, dann die Ameise, sonst faellt sie hindurch.
	soil.build_now()
	in_game = true
	for id: int in _slots:
		_add_ant(id)
	_hud.ant = local_ant()
	_menu.hide()
	_hud.show()
	_hud.announce("Du schlüpfst aus dem Kokon. Grabt, sammelt und schützt die Brut!")
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _add_ant(id: int) -> void:
	if not in_game or ants.has(id):
		return
	var ant := Ant.new()
	ant.id = id
	ant.name = "Ameise%d" % id
	ant.is_local = id == multiplayer.get_unique_id()
	ant.color_index = _slots[id]
	ant.position = Round.spawn_position(_slots[id])
	add_child(ant)
	ants[id] = ant
	if ant.is_local:
		ant.acted.connect(func(direction: Vector3, with_spear: bool) -> void:
			round_state.act.rpc_id(1, direction, with_spear))


func _on_peer_connected(_id: int) -> void:
	pass  # Der Gastgeber meldet neue Ameisen, sobald sie den Bau angefordert haben.


func _on_peer_disconnected(id: int) -> void:
	_slots.erase(id)
	round_state.remove_player(id)
	if ants.has(id):
		ants[id].queue_free()
		ants.erase(id)


@rpc("any_peer", "reliable")
func _request_world() -> void:
	var id := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or _slots.has(id):
		return
	var slot := 0
	while slot in _slots.values():
		slot += 1
	_slots[id] = slot
	round_state.add_player(id)
	_receive_world.rpc_id(id, soil.density.compress(FileAccess.COMPRESSION_ZSTD), _slots, round_state.snapshot())
	for other: int in _slots:
		if other != 1 and other != id:
			_announce.rpc_id(other, id, slot)
	_add_ant(id)


@rpc("authority", "reliable")
func _receive_world(data: PackedByteArray, slots: Dictionary, received: Dictionary) -> void:
	_clear_ants()
	var size := Soil.CORNERS.x * Soil.CORNERS.y * Soil.CORNERS.z
	_new_soil()
	soil.load_snapshot(data.decompress(size, FileAccess.COMPRESSION_ZSTD))
	_slots = slots
	round_state.slots = _slots
	round_state.begin(soil, received)
	_enter()


@rpc("authority", "reliable")
func _announce(id: int, slot: int) -> void:
	_slots[id] = slot
	_add_ant(id)


@rpc("any_peer", "unreliable_ordered")
func _state(at: Vector3, yaw: float, moving: bool) -> void:
	var ant: Ant = ants.get(multiplayer.get_remote_sender_id())
	if ant and not ant.is_local:
		ant.receive_state(at, yaw, moving)


func _process(delta: float) -> void:
	if not in_game:
		return
	_update_light(delta)
	_send_wait -= delta
	var ant := local_ant()
	if ant and _send_wait <= 0 and not multiplayer.get_peers().is_empty():
		_send_wait = SEND_INTERVAL
		_state.rpc(ant.position, ant.rotation.y, ant.moving)


func _unhandled_input(event: InputEvent) -> void:
	if not in_game:
		return
	if event.is_action_pressed("ui_cancel"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			_pause.show()
	elif event.is_action_pressed("ui_accept") and multiplayer.is_server() and event is InputEventKey \
			and event.keycode != KEY_SPACE:
		if round_state.state.phase == "gewonnen":
			round_state.next_season()
		elif round_state.state.phase == "verloren" and _defeat.can_continue():
			restart()
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		_resume()



func _resume() -> void:
	_pause.hide()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _update_light(delta: float) -> void:
	var night: bool = round_state.state.phase == "nacht"
	var weight := 1.0 - exp(-0.8 * delta)
	_sun.light_energy = lerpf(_sun.light_energy, 0.12 if night else 0.55, weight)
	_sun.light_color = _sun.light_color.lerp(Color(0.5, 0.6, 1.0) if night else Color(1, 0.96, 0.88), weight)
	_environment.ambient_light_energy = lerpf(_environment.ambient_light_energy, 0.4 if night else 0.55, weight)
	_sky.sky_top_color = _sky.sky_top_color.lerp(
		Color(0.01, 0.02, 0.08) if night else Color(0.25, 0.5, 0.85), weight)
	_sky.sky_horizon_color = _sky.sky_horizon_color.lerp(
		Color(0.08, 0.1, 0.2) if night else Color(0.75, 0.85, 0.9), weight)
	_sky.ground_horizon_color = _sky.sky_horizon_color


func _build_world() -> void:
	var environment := Environment.new()
	_environment = environment
	environment.background_mode = Environment.BG_SKY
	environment.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
	_sky = sky
	sky.sky_top_color = Color(0.25, 0.5, 0.85)
	sky.sky_horizon_color = Color(0.75, 0.85, 0.9)
	sky.ground_horizon_color = Color(0.45, 0.5, 0.35)
	environment.sky.sky_material = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.55, 0.5, 0.5)
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	_sun = sun
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 0.55
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 45
	add_child(sun)
	# Leuchtpilz in der grossen Flaeche, damit man sich zurechtfindet.
	var glow := OmniLight3D.new()
	glow.position = Round.MUSHROOM + Vector3.UP * 1.6
	glow.light_color = Color(0.5, 0.95, 0.75)
	glow.light_energy = 3.0
	glow.omni_range = 13.0
	add_child(glow)
	# Wiese rund um die Karte, damit man am Rand nicht ins Leere schaut.
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color(0.27, 0.46, 0.15)
	grass.roughness = 1.0
	var far := 200.0
	var middle := Soil.SIZE / 2
	for side: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var meadow := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		var along_x := side.x != 0
		plane.size = Vector2(far, far * 2) if along_x else Vector2(Soil.SIZE.x, far)
		plane.material = grass
		meadow.mesh = plane
		meadow.position = Vector3(middle.x, 12.85, middle.z) \
			+ side * ((middle.x if along_x else middle.z) + far / 2 - 0.5)
		add_child(meadow)


func _build_interface() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Hud.new()
	_hud.round_state = round_state
	_hud.hide()
	layer.add_child(_hud)

	_defeat = Defeat.new()
	_defeat.round_state = round_state
	layer.add_child(_defeat)

	_menu = _panel(layer)
	var box: VBoxContainer = _menu.find_child("Box", true, false)
	var title := Label.new()
	title.text = "Antick"
	title.add_theme_font_size_override("font_size", 32)
	box.add_child(title)
	_button(box, "Neues Spiel eröffnen", host)
	_address = LineEdit.new()
	_address.text = "127.0.0.1"
	_address.placeholder_text = "Adresse des Gastgebers"
	box.add_child(_address)
	_button(box, "Beitreten", func() -> void: join(_address.text.strip_edges()))
	_button(box, "Beenden", get_tree().quit)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)

	_pause = _panel(layer)
	_pause.hide()
	box = _pause.find_child("Box", true, false)
	_button(box, "Weiterspielen", _resume)
	_button(box, "Spiel verlassen", func() -> void:
		_pause.hide()
		leave())


func _panel(parent: Node) -> Control:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.custom_minimum_size.x = 360
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)
	return center


func _button(parent: Node, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 40
	button.pressed.connect(action)
	parent.add_child(button)
