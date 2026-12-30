class_name SunFace
extends Node3D
## Die Ameisensonne: steht tagsueber am Himmel, schaut jeden an, blinzelt und lacht.
## Bei Tod oder Niederlage wird sie rot, wuetend und lacht daemonisch.
## Reine Zierde, jeder Rechner zeigt seine eigene.

## Richtung am Himmel und Abstand zur Kamera.
const DIRECTION := Vector3(-0.45, 0.55, -0.7)
const DISTANCE := 130.0
const LAUGH_EVERY := 6.0
const LAUGH_TIME := 1.8

const GOLD := Color(1.0, 0.78, 0.12)
const ORANGE := Color(1.0, 0.5, 0.05)
const BROWN := Color(0.28, 0.1, 0.03)

var round_state: Round
## Die Sonne im Niederlage-Bild: immer wuetend, stumm, oben in der Mitte.
var overlay := false

var _gold: StandardMaterial3D
var _orange: StandardMaterial3D
var _pupils: Array[StandardMaterial3D] = []
var _cheeks: Array[Node3D] = []
var _evil := Node3D.new()
var _fangs := Node3D.new()
var _voice := AudioStreamPlayer.new()
var _anger := 0.0
var _was_angry := false

var _eyes: Array[Node3D] = []
var _rays := Node3D.new()
var _smile := Node3D.new()
var _laugh := Node3D.new()
var _time := 0.0
var _shown := 0.0


func _ready() -> void:
	add_child(_rays)
	for i in 14:
		var angle := TAU * i / 14.0
		var ray := _ball(_rays, ORANGE, Vector3(cos(angle), sin(angle), 0) * 12.5 + Vector3(0, 0, -1),
			Vector3(2.8, 0.9, 0.5))
		if _orange == null:
			_orange = ray.mesh.surface_get_material(0)
		(ray.mesh as SphereMesh).material = _orange
		ray.rotation.z = angle
	_gold = _ball(self, GOLD, Vector3.ZERO, Vector3(10, 10, 1)).mesh.surface_get_material(0)

	for side: float in [-1.0, 1.0]:
		# Fuehler mit Knubbel.
		for i in 8:
			var t := i / 7.0
			_ball(self, BROWN, Vector3(side * (3.0 + 6.0 * t * t), 8.5 + 7.0 * t, 0),
				Vector3.ONE * (1.3 if i == 7 else 0.45))
		var eye := Node3D.new()
		eye.position = Vector3(side * 3.4, 2.2, 1.2)
		add_child(eye)
		_ball(eye, Color.WHITE, Vector3.ZERO, Vector3(2.3, 2.7, 0.5))
		var pupil := _ball(eye, BROWN, Vector3(0, -0.2, 0.5), Vector3(1.2, 1.4, 0.3))
		_pupils.append(pupil.mesh.surface_get_material(0))
		# Zornige Augenbraue, innen tief.
		var brow := _ball(_evil, Color(0.1, 0.0, 0.0), Vector3(side * 3.4, 4.9, 2.0), Vector3(3.0, 0.7, 0.4))
		brow.rotation.z = side * 0.45
		_ball(eye, Color.WHITE, Vector3(0.4, 0.3, 0.8), Vector3(0.35, 0.35, 0.1))
		_eyes.append(eye)
		_cheeks.append(_ball(self, Color(1.0, 0.4, 0.25), Vector3(side * 6.0, -1.5, 1.0), Vector3(1.6, 1.0, 0.3)))

	# Ruhiges Laecheln: ein Bogen aus Punkten.
	add_child(_smile)
	for i in 21:
		var x := -4.0 + 0.4 * i
		_ball(_smile, BROWN, Vector3(x, -4.6 + 0.14 * x * x, 1.3), Vector3.ONE * 0.4)
	# Lachen: offener Mund mit Zunge.
	_laugh.position = Vector3(0, -3.8, 1.2)
	add_child(_laugh)
	_ball(_laugh, BROWN, Vector3.ZERO, Vector3(3.8, 2.6, 0.3))
	_ball(_laugh, Color(0.9, 0.25, 0.25), Vector3(0, -1.3, 0.3), Vector3(2.1, 1.0, 0.2))
	add_child(_evil)
	# Reisszaehne.
	_laugh.add_child(_fangs)
	for side: float in [-1.0, 1.0]:
		var fang := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.7
		cone.bottom_radius = 0.0
		cone.height = 2.0
		var white := StandardMaterial3D.new()
		white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cone.material = white
		fang.mesh = cone
		fang.position = Vector3(side * 1.9, 1.1, 0.8)
		fang.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fangs.add_child(fang)
	if not overlay:
		_voice.stream = load("res://sounds/daemonenlachen.wav")
		add_child(_voice)
	hide()


func _ball(parent: Node, color: Color, at: Vector3, radii: Vector3) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	mesh.material = material
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.position = at
	view.scale = radii
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(view)
	return view


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var active: bool = round_state.active
	var lost: bool = active and round_state.state.phase == "verloren"
	var angry := overlay or lost or (active and round_state.is_dead(multiplayer.get_unique_id()))
	var up: bool = angry or (active and round_state.state.phase == "tag")
	if angry and not _was_angry and _voice.stream:
		_voice.play()
	_was_angry = angry
	# Geht sanft auf und unter.
	_shown = move_toward(_shown, 1.0 if up else 0.0, delta * 0.8)
	visible = active and _shown > 0.0 and camera != null
	if not visible:
		return
	_time += delta
	_anger = move_toward(_anger, 1.0 if angry else 0.0, delta * 2.0)
	_gold.albedo_color = GOLD.lerp(Color(0.85, 0.04, 0.02), _anger)
	_orange.albedo_color = ORANGE.lerp(Color(0.35, 0.0, 0.0), _anger)
	for pupil in _pupils:
		pupil.albedo_color = BROWN.lerp(Color(1.0, 0.9, 0.0), _anger)
	for cheek in _cheeks:
		cheek.visible = not angry
	_evil.visible = angry
	_fangs.visible = angry

	var direction := Vector3(0, 0.45, -1) if overlay else DIRECTION
	var distance := 75.0 if overlay else DISTANCE
	var at := camera.global_position + direction.normalized() * distance
	at.y -= (1.0 - _shown) * 90.0
	# Die Vorderseite zeigt immer zur Kamera.
	look_at_from_position(at, camera.global_position, Vector3.UP, true)

	var laughing := angry or fmod(_time, LAUGH_EVERY) > LAUGH_EVERY - LAUGH_TIME
	var pace := 16.0 if angry else 11.0
	_smile.visible = not laughing
	_laugh.visible = laughing
	_laugh.scale = Vector3(1.3, 1.3, 1.0) if angry else Vector3.ONE
	_laugh.scale.y *= 0.75 + 0.25 * absf(sin(_time * pace))
	# Beim Lachen wackelt sie, ab und zu blinzelt sie.
	rotate_object_local(Vector3.BACK, (0.14 if angry else 0.07) * sin(_time * pace) if laughing else 0.0)
	var blink := 0.1 if not angry and fmod(_time, 3.7) < 0.13 else 1.0
	for eye in _eyes:
		eye.scale.y = blink
	_rays.rotation.z = _time * (0.9 if angry else 0.15)
