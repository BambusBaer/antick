class_name Ant
extends CharacterBody3D
## Eine Ameise. Die eigene wird gesteuert, die der anderen folgt deren Meldungen.
## Blut, Ausruestung und Groesse kommen vom Gastgeber (siehe Round).

signal acted(direction: Vector3, with_spear: bool)

const MODEL := preload("res://models/ameise.glb")
const JAWS := preload("res://models/zangen.glb")
const SPEAR := preload("res://models/speer.glb")
const SPEED := 5.0
const JUMP := 6.0
const CLIMB := 4.0
const RADIUS := 0.45
const REACH := 2.6
const DIG_RADIUS := 0.95
const MOUSE := 0.0025
const COLORS: Array[Color] = [
	Color(0.72, 0.16, 0.06), Color(0.12, 0.38, 0.72), Color(0.85, 0.55, 0.05), Color(0.35, 0.6, 0.15)]

var id := 1
var is_local := false
var color_index := 0
## Wird im Selbsttest auf false gesetzt, damit keine Tasten noetig sind.
var use_input := true
var pitch := 0.0
var moving := false
var size := 1.0
var dead := false
var stuck := false

var _shape := SphereShape3D.new()
var _camera: Camera3D
var _model: Node3D
var _player: AnimationPlayer
var _jaws: Array[Node3D] = []
var _spear: Node3D
var _spear_rest := Vector3.ZERO
var _cooldown := 0.0
var _bite_left := 0.0
var _thrust_left := 0.0
var _target_position := Vector3.ZERO
var _target_yaw := 0.0


func _ready() -> void:
	floor_max_angle = deg_to_rad(62)
	floor_snap_length = 0.35
	collision_layer = 2
	collision_mask = 1
	_shape.radius = RADIUS
	var shape := CollisionShape3D.new()
	shape.shape = _shape
	add_child(shape)
	_target_position = position

	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.85, 0.6)
	lamp.light_energy = 1.1
	lamp.omni_range = 8.0
	lamp.position = Vector3(0, 0.5, -0.3)
	lamp.light_cull_mask = 1  # Die eigenen Zangen wuerden sonst ueberstrahlt.
	add_child(lamp)

	_spear = SPEAR.instantiate()
	_spear.hide()
	if is_local:
		_camera = Camera3D.new()
		_camera.near = 0.05
		_camera.fov = 80
		add_child(_camera)
		_camera.make_current()
		var jaws := JAWS.instantiate()
		jaws.position = Vector3(0, -0.3, -0.3)
		jaws.rotation.x = 0.55
		_camera.add_child(jaws)
		for part: Node3D in jaws.get_children():
			part.position.x = -0.2 if part.name.ends_with("L") else 0.2
			(part as MeshInstance3D).layers = 2
			_jaws.append(part)
		_spear_rest = Vector3(0.42, -0.3, -0.45)
		_spear.rotation = Vector3(0.12, 0.12, 0)
		_camera.add_child(_spear)
	else:
		_model = MODEL.instantiate()
		add_child(_model)
		_player = _model.find_child("AnimationPlayer")
		for clip in ["laufen", "warten"]:
			_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		_tint(COLORS[color_index % COLORS.size()])
		var back := BoneAttachment3D.new()
		_model.find_child("Skeleton3D").add_child(back)
		back.bone_name = "back"
		# Schraeg ueber dem Ruecken. Der Knochen zeigt nach vorne.
		_spear.rotation = Vector3(PI / 2 - 0.2, 0, 0.35)
		_spear_rest = Vector3(0.05, -0.1, 0.04)
		back.add_child(_spear)
	_spear.position = _spear_rest


func _tint(color: Color) -> void:
	var mesh: MeshInstance3D = _model.find_child("Ameise")
	for i in mesh.mesh.get_surface_count():
		var material: BaseMaterial3D = mesh.mesh.surface_get_material(i)
		if material.resource_name == "Chitin":
			var own: BaseMaterial3D = material.duplicate()
			own.albedo_color = color
			mesh.set_surface_override_material(i, own)


func _unhandled_input(event: InputEvent) -> void:
	if is_local and use_input and event is InputEventMouseMotion \
			and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look(-event.relative.x * MOUSE, -event.relative.y * MOUSE)


func look(yaw_change: float, pitch_change: float) -> void:
	rotation.y += yaw_change
	pitch = clampf(pitch + pitch_change, -1.5, 1.5)
	_camera.rotation.x = pitch


## Augenhoehe, von hier aus wird gebissen und gestochen.
func eye() -> Vector3:
	return position + Vector3.UP * 0.3 * size


func view_direction() -> Vector3:
	return -_camera.global_basis.z


## Uebernimmt den Stand vom Gastgeber.
func apply(p: Dictionary, delta: float) -> void:
	dead = p.dead > 0
	stuck = p.stuck
	size = lerpf(size, Round.size_for(p.blood), 1.0 - exp(-6.0 * delta))
	_shape.radius = RADIUS * size
	_spear.visible = p.spear
	if _camera:
		_camera.position.y = 0.3 * size
	if _model:
		_model.visible = not dead
		_model.scale = Vector3.ONE * size
		_model.position.y = -RADIUS * size


func place(at: Vector3) -> void:
	position = at
	velocity = Vector3.ZERO
	_target_position = at


func _physics_process(delta: float) -> void:
	_cooldown -= delta
	if not is_local:
		_follow(delta)
		return
	if not use_input:
		return  # Der Selbsttest ruft walk() selbst auf.
	var wish := Vector2.ZERO
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not dead:
		wish.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		wish.y = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		if Input.is_physical_key_pressed(KEY_SPACE) and is_on_floor():
			velocity.y = JUMP
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			bite()
		elif Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and _spear.visible:
			thrust()
	walk(wish.normalized(), delta)


func walk(wish: Vector2, delta: float) -> void:
	# Kleine Ameisen sind flinker, mit Zecke am Kopf geht es nur muehsam.
	var speed := SPEED * (1.3 - 0.3 * size) * (0.45 if stuck else 1.0)
	var direction := basis * Vector3(wish.x, 0, wish.y)
	velocity.x = move_toward(velocity.x, direction.x * speed, 40 * delta)
	velocity.z = move_toward(velocity.z, direction.z * speed, 40 * delta)
	velocity.y -= 14.0 * delta
	# Ameisen klettern: Wer gegen eine Wand laeuft, steigt an ihr hoch.
	if is_on_wall() and wish != Vector2.ZERO and direction.dot(get_wall_normal()) < -0.2:
		velocity.y = maxf(velocity.y, CLIMB)
	move_and_slide()
	moving = wish != Vector2.ZERO
	# Unsichtbare Wand am Kartenrand.
	position.x = clampf(position.x, 1.0, Soil.SIZE.x - 1.0)
	position.z = clampf(position.z, 1.0, Soil.SIZE.z - 1.0)


func bite() -> void:
	if _cooldown <= 0:
		_cooldown = 0.3
		show_act(false)
		acted.emit(view_direction(), false)


func thrust() -> void:
	if _cooldown <= 0:
		_cooldown = 0.6
		show_act(true)
		acted.emit(view_direction(), true)


func show_act(with_spear: bool) -> void:
	if with_spear:
		_thrust_left = 0.3
	else:
		_bite_left = 0.4
		if _player:
			_player.play("beissen", 0.05)


func _process(delta: float) -> void:
	_bite_left -= delta
	_thrust_left -= delta
	if _player and _bite_left <= 0:
		_player.play("laufen" if moving else "warten", 0.15)
	var open := sin(clampf(_bite_left / 0.4, 0, 1) * PI) * 0.6
	for jaw in _jaws:
		jaw.rotation.y = open if jaw.name.ends_with("L") else -open
	var push := sin(clampf(_thrust_left / 0.3, 0, 1) * PI)
	_spear.position = _spear_rest + _spear.basis * Vector3(0, 0, -0.9 * push)


func receive_state(at: Vector3, yaw: float, is_moving: bool) -> void:
	_target_position = at
	_target_yaw = yaw
	moving = is_moving


func _follow(delta: float) -> void:
	var weight := 1.0 - exp(-14.0 * delta)
	if position.distance_to(_target_position) > 4.0:
		position = _target_position
	position = position.lerp(_target_position, weight)
	rotation.y = lerp_angle(rotation.y, _target_yaw, weight)
