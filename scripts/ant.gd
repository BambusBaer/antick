class_name Ant
extends CharacterBody3D
## Eine Ameise. Die eigene wird gesteuert, die der anderen folgt deren Meldungen.

signal dig_requested(at: Vector3)

const MODEL := preload("res://models/ameise.glb")
const JAWS := preload("res://models/zangen.glb")
const SPEED := 5.0
const JUMP := 6.0
const CLIMB := 4.0
const RADIUS := 0.45
const REACH := 2.6
const DIG_RADIUS := 0.95
const DIG_PAUSE := 0.3
const MOUSE := 0.0025
const COLORS: Array[Color] = [
	Color(0.72, 0.16, 0.06), Color(0.12, 0.38, 0.72), Color(0.85, 0.55, 0.05), Color(0.35, 0.6, 0.15)]

var is_local := false
var color_index := 0
## Wird im Selbsttest auf false gesetzt, damit keine Tasten noetig sind.
var use_input := true
var pitch := 0.0
var moving := false

var _camera: Camera3D
var _model: Node3D
var _player: AnimationPlayer
var _jaws: Array[Node3D] = []
var _cooldown := 0.0
var _bite_left := 0.0
var _target_position := Vector3.ZERO
var _target_yaw := 0.0


func _ready() -> void:
	floor_max_angle = deg_to_rad(62)
	floor_snap_length = 0.35
	collision_layer = 2
	collision_mask = 1
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	shape.shape.radius = RADIUS
	add_child(shape)
	_target_position = position

	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.85, 0.6)
	lamp.light_energy = 1.1
	lamp.omni_range = 8.0
	lamp.position = Vector3(0, 0.5, -0.3)
	lamp.light_cull_mask = 1  # Die eigenen Zangen wuerden sonst ueberstrahlt.
	add_child(lamp)

	if is_local:
		_camera = Camera3D.new()
		_camera.position.y = 0.3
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
	else:
		_model = MODEL.instantiate()
		_model.position.y = -RADIUS
		add_child(_model)
		_player = _model.find_child("AnimationPlayer")
		for clip in ["laufen", "warten"]:
			_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		_tint(COLORS[color_index % COLORS.size()])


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


func _physics_process(delta: float) -> void:
	_cooldown -= delta
	if not is_local:
		_follow(delta)
		return
	if not use_input:
		return  # Der Selbsttest ruft walk() selbst auf.
	var wish := Vector2.ZERO
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		wish.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		wish.y = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		if Input.is_physical_key_pressed(KEY_SPACE) and is_on_floor():
			velocity.y = JUMP
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			bite()
	walk(wish.normalized(), delta)


func walk(wish: Vector2, delta: float) -> void:
	var direction := basis * Vector3(wish.x, 0, wish.y)
	velocity.x = move_toward(velocity.x, direction.x * SPEED, 40 * delta)
	velocity.z = move_toward(velocity.z, direction.z * SPEED, 40 * delta)
	velocity.y -= 14.0 * delta
	# Ameisen klettern: Wer gegen eine Wand laeuft, steigt an ihr hoch.
	if is_on_wall() and wish != Vector2.ZERO and direction.dot(get_wall_normal()) < -0.2:
		velocity.y = maxf(velocity.y, CLIMB)
	move_and_slide()
	moving = wish != Vector2.ZERO
	# Unsichtbare Wand am Kartenrand.
	position.x = clampf(position.x, 1.0, Soil.SIZE.x - 1.0)
	position.z = clampf(position.z, 1.0, Soil.SIZE.z - 1.0)


## Zubeissen: meldet die Stelle, an der gegraben werden soll.
func bite() -> void:
	if _cooldown > 0:
		return
	_cooldown = DIG_PAUSE
	show_bite()
	var from := _camera.global_position
	var to := from - _camera.global_basis.z * REACH
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from, to, 1))
	if hit:
		dig_requested.emit(hit.position)


func show_bite() -> void:
	_bite_left = 0.4
	if _player:
		_player.play("beissen", 0.05)


func _process(delta: float) -> void:
	_bite_left -= delta
	if _player and _bite_left <= 0:
		_player.play("laufen" if moving else "warten", 0.15)
	if not _jaws.is_empty():
		var open := sin(clampf(_bite_left / 0.4, 0, 1) * PI) * 0.6
		for jaw in _jaws:
			jaw.rotation.y = open if jaw.name.ends_with("L") else -open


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
