class_name SunFace
extends Node3D
## Die Ameisensonne: steht tagsueber am Himmel, schaut jeden an, blinzelt und lacht.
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
		ray.rotation.z = angle
	_ball(self, GOLD, Vector3.ZERO, Vector3(10, 10, 1))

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
		_ball(eye, BROWN, Vector3(0, -0.2, 0.5), Vector3(1.2, 1.4, 0.3))
		_ball(eye, Color.WHITE, Vector3(0.4, 0.3, 0.8), Vector3(0.35, 0.35, 0.1))
		_eyes.append(eye)
		_ball(self, Color(1.0, 0.4, 0.25), Vector3(side * 6.0, -1.5, 1.0), Vector3(1.6, 1.0, 0.3))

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
	var day: bool = round_state.active and round_state.state.phase == "tag"
	# Geht sanft auf und unter.
	_shown = move_toward(_shown, 1.0 if day else 0.0, delta * 0.8)
	visible = _shown > 0.0 and camera != null
	if not visible:
		return
	_time += delta
	var at := camera.global_position + DIRECTION.normalized() * DISTANCE
	at.y -= (1.0 - _shown) * 90.0
	# Die Vorderseite zeigt immer zur Kamera.
	look_at_from_position(at, camera.global_position, Vector3.UP, true)

	var laughing := fmod(_time, LAUGH_EVERY) > LAUGH_EVERY - LAUGH_TIME
	_smile.visible = not laughing
	_laugh.visible = laughing
	_laugh.scale.y = 0.75 + 0.25 * absf(sin(_time * 11.0))
	# Beim Lachen wackelt sie, ab und zu blinzelt sie.
	rotate_object_local(Vector3.BACK, 0.07 * sin(_time * 11.0) if laughing else 0.0)
	var blink := 0.1 if fmod(_time, 3.7) < 0.13 else 1.0
	for eye in _eyes:
		eye.scale.y = blink
	_rays.rotation.z = _time * 0.15
