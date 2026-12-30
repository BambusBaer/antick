class_name Defeat
extends Control
## Niederlage: Eine Zeckenflut ueberrennt den Bildschirm, alles laeuft rot an,
## danach kommt die Statistik. Reine Anzeige, jeder Rechner zeigt seine eigene.

const TICK_MODEL := preload("res://models/zecke.glb")
const TICKS := 220
## Ab hier gibt es die Statistik, und der Gastgeber kann weiter.
const STATS_AFTER := 6.0

var round_state: Round

var _time := -1.0
var _flood: SubViewportContainer
var _flood_view: SubViewport
var _sun_box: SubViewportContainer
var _blood := Control.new()
var _stats: CenterContainer
var _text := Label.new()
var _ticks: Array[Dictionary] = []
var _drips: Array[Dictionary] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE

	_flood = _world()
	_flood_view = _flood.get_child(0)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-30, 25, 0)
	light.light_energy = 1.2
	_flood_view.add_child(light)

	_blood.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_blood.mouse_filter = MOUSE_FILTER_IGNORE
	_blood.draw.connect(_draw_blood)
	add_child(_blood)

	# Die wuetende Sonne liegt ueber dem Blut, damit man sie sieht.
	_sun_box = _world()
	var sun := SunFace.new()
	sun.round_state = round_state
	sun.overlay = true
	_sun_box.get_child(0).add_child(sun)

	_build_stats()
	_reset()


## Eine eigene kleine 3D-Welt ueber dem Spiel, mit Kamera.
func _world() -> SubViewportContainer:
	var box := SubViewportContainer.new()
	box.stretch = true
	box.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(box)
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var view := SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = true
	box.add_child(view)
	var camera := Camera3D.new()
	camera.fov = 75
	view.add_child(camera)
	return box


func _build_stats() -> void:
	_stats = CenterContainer.new()
	_stats.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_stats)
	_stats.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_stats.offset_top = 150  # Platz fuer die Sonne.
	var panel := PanelContainer.new()
	_stats.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	panel.add_child(margin)
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.custom_minimum_size.x = 440
	_text.add_theme_font_size_override("font_size", 21)
	margin.add_child(_text)


func can_continue() -> bool:
	return _time >= STATS_AFTER


func _reset() -> void:
	_time = -1.0
	for tick: Dictionary in _ticks:
		tick.node.queue_free()
	_ticks.clear()
	_drips.clear()
	_set_rendering(false)
	hide()


func _set_rendering(on: bool) -> void:
	var mode := SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	_flood_view.render_target_update_mode = mode
	(_sun_box.get_child(0) as SubViewport).render_target_update_mode = mode


func _start() -> void:
	_time = 0.0
	_set_rendering(true)
	_flood.modulate = Color.WHITE
	_stats.hide()
	show()
	var aspect := size.x / maxf(size.y, 1.0)
	var half := tan(deg_to_rad(37.5))
	# Zielpunkte als Raster ueber den ganzen Bildschirm, aussen zuerst.
	var spots: Array[Vector2] = []
	var columns := ceili(sqrt(TICKS * aspect))
	var rows := ceili(TICKS / float(columns))
	for row in rows:
		for column in columns:
			var spot := Vector2((column + randf()) / columns, (row + randf()) / rows) * 2.0 - Vector2.ONE
			spots.append(spot * 1.05)
	spots.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length_squared() > b.length_squared())
	for i in spots.size():
		var depth := randf_range(7.0, 10.0)
		var goal := Vector3(spots[i].x * half * aspect * depth, spots[i].y * half * depth, -depth)
		# Erst wenige, dann immer mehr.
		_add_tick(goal, randf_range(1.5, 2.3), 3.8 * sqrt(float(i) / spots.size()))
	# Zum Schluss springen ein paar direkt ins Gesicht.
	for i in 10:
		var goal := Vector3(randf_range(-2.2, 2.2), randf_range(-1.3, 1.3), randf_range(-3.6, -2.8))
		_add_tick(goal, randf_range(1.6, 2.2), 3.4 + 0.12 * i)
	for i in 40:
		_drips.append({"x": randf(), "width": randf_range(8, 34), "delay": randf_range(1.0, 4.0),
			"speed": randf_range(0.18, 0.45)})


func _add_tick(goal: Vector3, scale_to: float, delay: float) -> void:
	var node: Node3D = TICK_MODEL.instantiate()
	_flood_view.add_child(node)
	var outward := Vector3(goal.x, goal.y, 0)
	outward = outward.normalized() if outward.length() > 0.01 else Vector3.UP
	# Ruecken zur Kamera, Kopf zur Bildmitte (der Kopf zeigt im Modell nach -Z).
	node.basis = Basis(Vector3.BACK.cross(outward), Vector3.BACK, outward).scaled(Vector3.ONE * scale_to)
	var from := goal + outward * 18.0
	node.position = from
	var player: AnimationPlayer = node.find_child("AnimationPlayer")
	player.get_animation("krabbeln").loop_mode = Animation.LOOP_LINEAR
	player.play("krabbeln", -1.0, randf_range(1.5, 2.5))
	player.seek(randf() * player.current_animation_length)
	_ticks.append({"node": node, "player": player, "from": from, "goal": goal, "delay": delay})


func _process(delta: float) -> void:
	var lost: bool = round_state.active and round_state.state.phase == "verloren"
	if not lost:
		if _time >= 0:
			_reset()
		return
	if _time < 0:
		_start()
	_time += delta
	for tick: Dictionary in _ticks:
		var way := clampf((_time - tick.delay) / 0.9, 0.0, 1.0)
		tick.node.position = tick.from.lerp(tick.goal, way)
	if _time >= STATS_AFTER:
		if not _stats.visible:
			_stats.show()
			_flood.modulate = Color(1, 1, 1, 0.3)
			# Standbild hinter der Statistik, das spart Leistung.
			for tick: Dictionary in _ticks:
				tick.player.pause()
		_text.text = _summary()
	_blood.queue_redraw()


func _summary() -> String:
	var s := round_state.state
	var nymphs: int = s.kills[Swarm.NYMPH]
	var big: int = s.kills[Swarm.TICK]
	var eaten := round_state.eggs_lost()
	var by_big := 0
	var total: float = s.gnawed[Swarm.NYMPH] + s.gnawed[Swarm.TICK]
	if total > 0:
		by_big = roundi(eaten * s.gnawed[Swarm.TICK] / total)
	var lines := PackedStringArray([
		"DIE BRUT IST VERLOREN",
		"Staffel %d, Nacht %d" % [s.level, s.wave],
		"",
		"Besiegte Angreifer",
		"Zeckennymphen: %d" % nymphs,
		"Große Zecken: %d" % big,
		"Zusammen: %d" % (nymphs + big),
		"",
		"Zerstörte Eier: %d von %d" % [eaten, Round.EGGS],
		"von Nymphen: %d   ·   von großen Zecken: %d" % [eaten - by_big, by_big],
		"",
		"Enter: neues Spiel" if multiplayer.is_server() else "Warte auf den Gastgeber …"])
	return "\n".join(lines)


func _draw_blood() -> void:
	if _time < 0:
		return
	var area := _blood.size
	var red := clampf((_time - 1.2) / 3.8, 0.0, 1.0)
	_blood.draw_rect(Rect2(Vector2.ZERO, area), Color(0.45, 0.0, 0.02, 0.88 * red))
	# Blutnasen laufen von oben herab.
	for drip: Dictionary in _drips:
		var length: float = maxf(_time - drip.delay, 0.0) * drip.speed * area.y
		if length <= 0:
			continue
		length = minf(length, area.y)
		var x: float = drip.x * area.x
		var color := Color(0.62, 0.0, 0.02, 0.92)
		_blood.draw_rect(Rect2(x - drip.width / 2, 0, drip.width, length), color)
		_blood.draw_circle(Vector2(x, length), drip.width * 0.65, color)
