class_name Soil
extends Node3D
## Das grabbare Erdreich.
##
## Die Erde ist ein Raster aus Dichtewerten (0 = Luft, 255 = Erde). Graben senkt
## die Werte in einer Kugel. Aus dem Raster entsteht je Block ein Netz samt
## Kollision ("Surface Nets"). Alle Rechner fuehren dieselben Grabungen in
## derselben Reihenfolge aus und haben deshalb dasselbe Raster.

const CELL := 0.5
const CELLS := Vector3i(64, 40, 64)
const CORNERS := Vector3i(65, 41, 65)
const CHUNK := 16
const SOLID := 128
## So viel Dichte aendert sich je Meter Abstand zur Oberflaeche.
const SLOPE := 100.0
## Rand, der sich nicht abgraben laesst, damit niemand aus der Karte faellt.
const BORDER := 1.5

const SIZE := Vector3(CELLS) * CELL
const NEST := Vector3(16, 5, 16)
const NEST_RADIUS := Vector3(5.5, 2.6, 5.5)

## Hoehe des flachen Bodens der grossen Flaeche.
const FLOOR := 3.3

const STRIDE := Vector3i(1, 65, 65 * 41)

var density := PackedByteArray()
## Stellen, unter denen nicht gegraben wird, damit nichts in der Luft haengt.
var protected: Array[Vector3] = []
## Zaehlt jede Grabung mit, damit die Wegsuche Aenderungen bemerkt.
var version := 0
var _chunks := {}
var _dirty: Array[Vector3i] = []
var _material: StandardMaterial3D


func _ready() -> void:
	_material = StandardMaterial3D.new()
	_material.vertex_color_use_as_albedo = true
	_material.vertex_color_is_srgb = true
	_material.roughness = 1.0
	_material.uv1_triplanar = true
	_material.uv1_scale = Vector3.ONE * 0.35
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.03
	noise.fractal_octaves = 5
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.55, 0.55, 0.55))
	ramp.set_color(1, Color(1.25, 1.25, 1.25))
	var texture := NoiseTexture2D.new()
	texture.seamless = true
	texture.noise = noise
	texture.color_ramp = ramp
	_material.albedo_texture = texture


static func ground_height(x: float, z: float) -> float:
	var r2 := Vector2(x - NEST.x, z - NEST.z).length_squared()
	return 13.0 + 3.0 * exp(-r2 / 50.0) + 0.25 * sin(x * 0.7) * cos(z * 0.6)


## Anfangszustand: Huegel, grosse Flaeche und die vier Eingaenge.
func generate() -> void:
	density.resize(CORNERS.x * CORNERS.y * CORNERS.z)
	for z in CORNERS.z:
		for x in CORNERS.x:
			var h := ground_height(x * CELL, z * CELL)
			for y in CORNERS.y:
				density[_index(x, y, z)] = _to_density(h - y * CELL)
	_carve_nest()
	for dir: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var from := NEST + dir * 4.0 + Vector3.DOWN * 0.9
		var to := NEST + dir * 13.0
		to.y = ground_height(to.x, to.z) + 0.8
		var steps := int(from.distance_to(to) / 0.4)
		for i in steps + 1:
			_carve(from.lerp(to, float(i) / steps), 1.3)
	_mark_all()


func load_snapshot(data: PackedByteArray) -> void:
	density = data
	_mark_all()


func can_dig(at: Vector3, radius: float) -> bool:
	if at.y < FLOOR + 0.6 and Vector2(at.x - NEST.x, at.z - NEST.z).length() < 4.0:
		return false
	for point in protected:
		if Vector2(at.x - point.x, at.z - point.z).length() < 2.0 \
				and at.y < point.y + 0.6 and at.y > point.y - 3.0:
			return false
	var margin := BORDER + radius
	return at.x > margin and at.z > margin and at.y > margin \
		and at.x < SIZE.x - margin and at.z < SIZE.z - margin and at.y < SIZE.y


## Graebt eine Kugel ab. Baut die betroffenen Bloecke danach neu auf.
## Liefert, ob dabei nennenswert Erde weggekommen ist.
func dig(at: Vector3, radius: float) -> bool:
	var removed := _carve(at, radius)
	version += 1
	var reach := radius + 2.0
	var low := Vector3i(((at - Vector3.ONE * reach) / CELL).floor())
	var high := Vector3i(((at + Vector3.ONE * reach) / CELL).ceil())
	for z in range(maxi(low.z / CHUNK, 0), mini(high.z / CHUNK, _chunk_count().z - 1) + 1):
		for y in range(maxi(low.y / CHUNK, 0), mini(high.y / CHUNK, _chunk_count().y - 1) + 1):
			for x in range(maxi(low.x / CHUNK, 0), mini(high.x / CHUNK, _chunk_count().x - 1) + 1):
				var chunk := Vector3i(x, y, z)
				_dirty.erase(chunk)
				_dirty.push_front(chunk)
	return removed > 250


func is_solid(at: Vector3) -> bool:
	return sample(at) >= SOLID


## Dichte an beliebiger Stelle, zwischen den Rasterpunkten gemittelt.
func sample(at: Vector3) -> float:
	var p := (at / CELL).clamp(Vector3.ZERO, Vector3(CELLS) - Vector3.ONE * 0.001)
	var b := Vector3i(p)
	var f := p - Vector3(b)
	var i := _index(b.x, b.y, b.z)
	return lerpf(
		lerpf(lerpf(density[i], density[i + 1], f.x), lerpf(density[i + 65], density[i + 66], f.x), f.y),
		lerpf(lerpf(density[i + 2665], density[i + 2666], f.x),
			lerpf(density[i + 2730], density[i + 2731], f.x), f.y), f.z)


## Richtung aus der Erde heraus.
func normal_at(at: Vector3) -> Vector3:
	var e := 0.3
	var n := Vector3(
		sample(at - Vector3(e, 0, 0)) - sample(at + Vector3(e, 0, 0)),
		sample(at - Vector3(0, e, 0)) - sample(at + Vector3(0, e, 0)),
		sample(at - Vector3(0, 0, e)) - sample(at + Vector3(0, 0, e)))
	return n.normalized() if n.length() > 0.5 else Vector3.UP


## Naechste Stelle auf der Oberflaeche.
func to_surface(at: Vector3) -> Vector3:
	for i in 2:
		at -= normal_at(at) * (SOLID - sample(at)) / SLOPE
	return at


## Ist rund um diese Stelle genug Luft, zum Beispiel fuer eine Bank?
func is_open(at: Vector3, radius: float) -> bool:
	for dir: Vector3 in [Vector3.ZERO, Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.FORWARD, Vector3.BACK]:
		if is_solid(at + dir * radius):
			return false
	return true


func fingerprint() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(density)
	return ctx.finish().hex_encode().left(16)


func is_built() -> bool:
	return _dirty.is_empty() and not _chunks.is_empty()


func build_now() -> void:
	while not _dirty.is_empty():
		_build_chunk(_dirty.pop_front())


func _process(_delta: float) -> void:
	# Hoechstens ein paar Millisekunden je Bild, damit nichts ruckelt.
	var start := Time.get_ticks_usec()
	while not _dirty.is_empty() and Time.get_ticks_usec() - start < 6000:
		_build_chunk(_dirty.pop_front())


func _index(x: int, y: int, z: int) -> int:
	return x + 65 * (y + 41 * z)


func _to_density(depth: float) -> int:
	return clampi(roundi(SOLID + depth * SLOPE), 0, 255)


func _chunk_count() -> Vector3i:
	return Vector3i((Vector3(CELLS) / CHUNK).ceil())


func _mark_all() -> void:
	_dirty.clear()
	var count := _chunk_count()
	for z in count.z:
		for y in count.y:
			for x in count.x:
				_dirty.append(Vector3i(x, y, z))


func _carve(at: Vector3, radius: float) -> int:
	var removed := 0
	var reach := radius + 1.4
	var low := Vector3i(((at - Vector3.ONE * reach) / CELL).floor()).clamp(Vector3i.ZERO, CELLS)
	var high := Vector3i(((at + Vector3.ONE * reach) / CELL).ceil()).clamp(Vector3i.ZERO, CELLS)
	for z in range(low.z, high.z + 1):
		for y in range(low.y, high.y + 1):
			for x in range(low.x, high.x + 1):
				var i := _index(x, y, z)
				var d := _to_density(at.distance_to(Vector3(x, y, z) * CELL) - radius)
				if d < density[i]:
					removed += density[i] - d
					density[i] = d
	return removed


func _carve_nest() -> void:
	var low := Vector3i(((NEST - NEST_RADIUS * 1.5) / CELL).floor()).clamp(Vector3i.ZERO, CELLS)
	var high := Vector3i(((NEST + NEST_RADIUS * 1.5) / CELL).ceil()).clamp(Vector3i.ZERO, CELLS)
	for z in range(low.z, high.z + 1):
		for y in range(low.y, high.y + 1):
			for x in range(low.x, high.x + 1):
				var p := Vector3(x, y, z) * CELL
				var ball := (((p - NEST) / NEST_RADIUS).length() - 1.0) * NEST_RADIUS.y
				# Flacher Boden, damit spaeter Baenke darauf stehen koennen.
				var d := maxf(ball, NEST.y - 1.7 - p.y)
				var i := _index(x, y, z)
				density[i] = mini(density[i], _to_density(d))


func _build_chunk(chunk: Vector3i) -> void:
	var origin := chunk * CHUNK
	var end := (origin + Vector3i.ONE * CHUNK).min(CELLS)
	var first := (origin - Vector3i.ONE).max(Vector3i.ZERO)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var lookup := {}

	# Je Zelle mit Oberflaeche ein Punkt, gemittelt aus den Kantenschnitten.
	var corner := PackedInt32Array()
	corner.resize(8)
	for z in range(first.z, end.z):
		for y in range(first.y, end.y):
			var i := _index(first.x, y, z) - 1
			for x in range(first.x, end.x):
				i += 1
				corner[0] = density[i]
				corner[1] = density[i + 1]
				corner[2] = density[i + 65]
				corner[3] = density[i + 66]
				corner[4] = density[i + 2665]
				corner[5] = density[i + 2666]
				corner[6] = density[i + 2730]
				corner[7] = density[i + 2731]
				var mask := 0
				for c in 8:
					if corner[c] >= SOLID:
						mask |= 1 << c
				if mask == 0 or mask == 255:
					continue
				var sum := Vector3.ZERO
				var hits := 0
				for edge: Vector2i in EDGES:
					if ((mask >> edge.x) & 1) == ((mask >> edge.y) & 1):
						continue
					var a := corner[edge.x]
					var b := corner[edge.y]
					sum += OFFSETS[edge.x].lerp(OFFSETS[edge.y], (127.5 - a) / float(b - a))
					hits += 1
				var normal := Vector3(
					corner[0] + corner[2] + corner[4] + corner[6] - corner[1] - corner[3] - corner[5] - corner[7],
					corner[0] + corner[1] + corner[4] + corner[5] - corner[2] - corner[3] - corner[6] - corner[7],
					corner[0] + corner[1] + corner[2] + corner[3] - corner[4] - corner[5] - corner[6] - corner[7])
				normal = normal.normalized() if normal != Vector3.ZERO else Vector3.UP
				var p := (Vector3(x, y, z) + sum / hits) * CELL
				lookup[i] = vertices.size()
				vertices.append(p)
				normals.append(normal)
				colors.append(_color_at(p, normal))

	# Je Rasterkante, die von Erde zu Luft wechselt, ein Viereck.
	for z in range(origin.z, end.z):
		for y in range(origin.y, end.y):
			var i := _index(origin.x, y, z) - 1
			for x in range(origin.x, end.x):
				i += 1
				var inside := density[i] >= SOLID
				for axis in 3:
					if inside == (density[i + STRIDE[axis]] >= SOLID):
						continue
					var u := STRIDE[(axis + 1) % 3]
					var v := STRIDE[(axis + 2) % 3]
					var here := Vector3i(x, y, z)
					if here[(axis + 1) % 3] == 0 or here[(axis + 2) % 3] == 0:
						continue
					var a: int = lookup[i - u - v]
					var b: int = lookup[i - v]
					var c: int = lookup[i]
					var d: int = lookup[i - u]
					if inside:
						indices.append_array([a, c, b, a, d, c])
					else:
						indices.append_array([a, b, c, a, c, d])

	_store_chunk(chunk, vertices, normals, colors, indices)


func _color_at(p: Vector3, normal: Vector3) -> Color:
	var depth := ground_height(p.x, p.z) - p.y
	if depth < 0.45 and normal.y > 0.5:
		return Color(0.3, 0.52, 0.16)
	return Color(0.55, 0.36, 0.2).lerp(Color(0.34, 0.2, 0.13), clampf(depth / 11.0, 0.0, 1.0))


func _store_chunk(chunk: Vector3i, vertices: PackedVector3Array, normals: PackedVector3Array,
		colors: PackedColorArray, indices: PackedInt32Array) -> void:
	var body: StaticBody3D = _chunks.get(chunk)
	if body == null:
		body = StaticBody3D.new()
		body.add_child(MeshInstance3D.new())
		body.add_child(CollisionShape3D.new())
		add_child(body)
		_chunks[chunk] = body
	var view: MeshInstance3D = body.get_child(0)
	var shape: CollisionShape3D = body.get_child(1)
	if indices.is_empty():
		view.mesh = null
		shape.shape = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _material)
	view.mesh = mesh
	var faces := PackedVector3Array()
	faces.resize(indices.size())
	for k in indices.size():
		faces[k] = vertices[indices[k]]
	var collision := ConcavePolygonShape3D.new()
	collision.backface_collision = true
	collision.set_faces(faces)
	shape.shape = collision


const OFFSETS: Array[Vector3] = [
	Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0),
	Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(0, 1, 1), Vector3(1, 1, 1)]
const EDGES: Array[Vector2i] = [
	Vector2i(0, 1), Vector2i(2, 3), Vector2i(4, 5), Vector2i(6, 7),
	Vector2i(0, 2), Vector2i(1, 3), Vector2i(4, 6), Vector2i(5, 7),
	Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7)]
