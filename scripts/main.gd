extends Node3D
## Startet das Spiel, verbindet bis zu vier Ameisen und verteilt Grabungen.
##
## Ein Spieler ist Gastgeber. Nur er entscheidet, ob eine Grabung gilt, und
## schickt sie dann an alle. Wer spaeter beitritt, bekommt zuerst den Bau.

const PORT := 24270
const MAX_PLAYERS := 4
const SEND_INTERVAL := 0.05

var soil: Soil
var ants := {}
var in_game := false

var _send_wait := 0.0
var _slots := {}
var _menu: Control
var _address: LineEdit
var _status: Label
var _hud: Label
var _pause: Control


func _ready() -> void:
	_build_world()
	_build_interface()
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
	if peer.create_server(PORT, MAX_PLAYERS - 1) != OK:
		_status.text = "Port %d ist belegt. Läuft das Spiel schon?" % PORT
		return false
	multiplayer.multiplayer_peer = peer
	_new_soil()
	soil.generate()
	_slots = {1: 0}
	_enter()
	return true


func join(address: String) -> bool:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, PORT) != OK:
		_status.text = "Diese Adresse ist ungültig."
		return false
	multiplayer.multiplayer_peer = peer
	_status.text = "Verbinde mit %s …" % address
	return true


func leave(message := "") -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	in_game = false
	for ant: Ant in ants.values():
		ant.queue_free()
	ants.clear()
	_slots.clear()
	if soil:
		soil.queue_free()
		soil = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_menu.show()
	_hud.hide()
	_status.text = message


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
	_menu.hide()
	_hud.show()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _add_ant(id: int) -> void:
	if not in_game or ants.has(id):
		return
	var ant := Ant.new()
	ant.name = "Ameise%d" % id
	ant.is_local = id == multiplayer.get_unique_id()
	ant.color_index = _slots[id]
	ant.position = Soil.NEST + Vector3(1.6, -0.9, 0).rotated(Vector3.UP, _slots[id] * PI / 2)
	add_child(ant)
	ants[id] = ant
	if ant.is_local:
		ant.dig_requested.connect(_on_dig_requested)


func _on_peer_connected(_id: int) -> void:
	pass  # Der Gastgeber meldet neue Ameisen, sobald sie den Bau angefordert haben.


func _on_peer_disconnected(id: int) -> void:
	_slots.erase(id)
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
	_receive_world.rpc_id(id, soil.density.compress(FileAccess.COMPRESSION_ZSTD), _slots)
	for other: int in _slots:
		if other != 1 and other != id:
			_announce.rpc_id(other, id, slot)
	_add_ant(id)


@rpc("authority", "reliable")
func _receive_world(data: PackedByteArray, slots: Dictionary) -> void:
	var size := Soil.CORNERS.x * Soil.CORNERS.y * Soil.CORNERS.z
	_new_soil()
	soil.load_snapshot(data.decompress(size, FileAccess.COMPRESSION_ZSTD))
	_slots = slots
	_enter()


@rpc("authority", "reliable")
func _announce(id: int, slot: int) -> void:
	_slots[id] = slot
	_add_ant(id)


func _on_dig_requested(at: Vector3) -> void:
	if multiplayer.is_server():
		_try_dig(1, at)
	else:
		_request_dig.rpc_id(1, at)


@rpc("any_peer", "reliable")
func _request_dig(at: Vector3) -> void:
	if multiplayer.is_server():
		_try_dig(multiplayer.get_remote_sender_id(), at)


func _try_dig(id: int, at: Vector3) -> void:
	var ant: Ant = ants.get(id)
	if ant == null or not at.is_finite():
		return
	if ant.position.distance_to(at) > Ant.REACH + 1.5 or not soil.can_dig(at, Ant.DIG_RADIUS):
		return
	_apply_dig.rpc(id, at)


@rpc("authority", "call_local", "reliable")
func _apply_dig(id: int, at: Vector3) -> void:
	if not in_game:
		return
	soil.dig(at, Ant.DIG_RADIUS)
	if ants.has(id) and not ants[id].is_local:
		ants[id].show_bite()


@rpc("any_peer", "unreliable_ordered")
func _state(at: Vector3, yaw: float, moving: bool) -> void:
	var ant: Ant = ants.get(multiplayer.get_remote_sender_id())
	if ant and not ant.is_local:
		ant.receive_state(at, yaw, moving)


func _process(delta: float) -> void:
	if not in_game:
		return
	_hud.text = "Ameisen: %d von %d   ·   WASD laufen, Leertaste springen, linke Maustaste graben, Esc Menü   ·   %d FPS" \
		% [ants.size(), MAX_PLAYERS, Engine.get_frames_per_second()]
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
			_hud.text = ""
			_pause.show()
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		_resume()



func _resume() -> void:
	_pause.hide()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _build_world() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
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
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 0.55
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 45
	add_child(sun)
	# Leuchtpilz in der grossen Flaeche, damit man sich zurechtfindet.
	var glow := OmniLight3D.new()
	glow.position = Soil.NEST + Vector3.UP * 1.2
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
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_constant_override("outline_size", 6)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.hide()
	layer.add_child(_hud)

	_menu = _panel(layer)
	var box: VBoxContainer = _menu.find_child("Box", true, false)
	var title := Label.new()
	title.text = "Antick · Techniktest"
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
