extends Node3D
## Pasto 3D por bloques: briznas reales (sin texturas alfa) en MultiMesh.
## Dos capas que se solapan: "cerca" (detalle) y "base" (cobertura hasta media distancia).
## Cada brizna se encoge según la distancia a la cámara, así no hay cortes bruscos.

const CHUNK := 6.0
const MASK_SIZE := 256
const MAP_SIZE := 600.0
const LAYERS := [
	{"spacing": 0.52, "blades": 18, "segments": 2, "width": 0.015, "fade": Vector2(9.0, 15.0), "salt": 11},
	{"spacing": 1.05, "blades": 10, "segments": 1, "width": 0.034, "fade": Vector2(19.0, 30.0), "salt": 29},
]

const SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
uniform vec2 fade_range;
uniform vec3 root_color : source_color = vec3(0.27, 0.30, 0.17);
uniform vec3 tip_color : source_color = vec3(0.43, 0.47, 0.28);
varying float blade_h;
varying vec3 tint;
void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float d = distance(origin.xz, CAMERA_POSITION_WORLD.xz);
	float keep = 1.0 - smoothstep(fade_range.x, fade_range.y, d);
	blade_h = UV.y;
	tint = COLOR.rgb;
	VERTEX *= keep;
	// Viento: las raíces (UV.y = 0) no se mueven; cada brizna tiene su fase.
	float phase = UV.x * 6.283 + origin.x * 0.45 + origin.z * 0.31;
	float gust = 0.65 + 0.35 * sin(TIME * 0.37 + origin.x * 0.09 - origin.z * 0.07);
	float bend = UV.y * UV.y * gust * keep;
	vec3 wind = vec3(sin(TIME * 1.6 + phase), 0.0, sin(TIME * 1.15 + phase * 1.7)) * 0.028 * bend;
	// El viento está en coordenadas del mundo: lo paso al espacio de la mata.
	VERTEX += inverse(mat3(MODEL_MATRIX)) * wind;
}
void fragment() {
	ALBEDO = mix(root_color, tip_color, smoothstep(0.0, 1.0, blade_h)) * tint;
	ROUGHNESS = 1.0;
	// Normal hacia arriba: las dos caras se iluminan igual que el suelo.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
"""

var target: Node3D
var obstacle_data: Array[Dictionary] = []
var _meshes: Array[ArrayMesh] = []
var _chunks: Array[Dictionary] = [{}, {}]
var _elapsed := 0.0

## Máscara de tierra compartida con el suelo: 1 = tierra, 0 = césped.
static func dirt_amount(x: float, z: float, noise: FastNoiseLite) -> float:
	var patch := smoothstep(0.02, 0.36, noise.get_noise_2d(x, z))
	var path_x := sin(z * 0.03) * 14.0 + 4.0
	var path := 1.0 - smoothstep(1.0, 3.2, absf(x - path_x))
	return maxf(patch, path)

static func make_noise() -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = 2030
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.055
	noise.fractal_octaves = 3
	return noise

static func make_dirt_mask() -> ImageTexture:
	var noise := make_noise()
	var image := Image.create(MASK_SIZE, MASK_SIZE, false, Image.FORMAT_L8)
	var step := MAP_SIZE / float(MASK_SIZE)
	for py in range(MASK_SIZE):
		for px in range(MASK_SIZE):
			var v := dirt_amount((px + 0.5) * step - MAP_SIZE * 0.5, (py + 0.5) * step - MAP_SIZE * 0.5, noise)
			image.set_pixel(px, py, Color(v, v, v))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

var _noise: FastNoiseLite

func initialize(player_node: Node3D) -> void:
	target = player_node
	_noise = make_noise()
	for layer in LAYERS:
		_meshes.append(_make_clump(layer))
	_collect_obstacles()
	_update_chunks(1000)

func _process(delta: float) -> void:
	if target == null:
		return
	_elapsed += delta
	if _elapsed < 0.1:
		return
	_elapsed = 0.0
	# Pocos bloques nuevos por vez para evitar tirones.
	_update_chunks(2)

func _update_chunks(budget: int) -> void:
	var camera := get_viewport().get_camera_3d()
	var at := camera.global_position if camera else target.global_position
	var center := Vector2(at.x, at.z)
	for i in range(LAYERS.size()):
		var reach: float = LAYERS[i]["fade"].y + CHUNK * 0.75
		var wanted: Array[Vector2i] = []
		var cells := int(ceil(reach / CHUNK))
		var origin := Vector2i(floori(center.x / CHUNK), floori(center.y / CHUNK))
		for ix in range(-cells, cells + 1):
			for iz in range(-cells, cells + 1):
				var key := origin + Vector2i(ix, iz)
				if _chunk_center(key).distance_to(center) <= reach and not _chunks[i].has(key):
					wanted.append(key)
		wanted.sort_custom(func(a, b): return _chunk_center(a).distance_squared_to(center) < _chunk_center(b).distance_squared_to(center))
		for key in wanted.slice(0, budget):
			_chunks[i][key] = _build_chunk(i, key)
		for key in _chunks[i].keys():
			if _chunk_center(key).distance_to(center) > reach + CHUNK:
				var node: Node = _chunks[i][key]
				if node:
					node.queue_free()
				_chunks[i].erase(key)

func _chunk_center(key: Vector2i) -> Vector2:
	return (Vector2(key) + Vector2(0.5, 0.5)) * CHUNK

func _build_chunk(layer_index: int, key: Vector2i) -> MultiMeshInstance3D:
	var layer: Dictionary = LAYERS[layer_index]
	var spacing: float = layer["spacing"]
	var side := int(round(CHUNK / spacing))
	var cell := CHUNK / float(side)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x, key.y, layer["salt"]))
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	for ix in range(side):
		for iz in range(side):
			var x := key.x * CHUNK + (ix + rng.randf_range(-0.1, 1.1)) * cell
			var z := key.y * CHUNK + (iz + rng.randf_range(-0.1, 1.1)) * cell
			var turn := rng.randf() * TAU
			var size := rng.randf_range(0.7, 1.25)
			var shade := rng.randf_range(0.85, 1.12)
			var warmth := rng.randf_range(-0.07, 0.07)
			var dirt := dirt_amount(x, z, _noise)
			if rng.randf() < dirt * 0.92 or _excluded(x, z):
				continue
			# Ondulaciones de altura: zonas de pasto más alto y más corto.
			size *= 1.0 + 0.3 * _noise.get_noise_2d(z * 2.3, x * 2.3)
			size *= 1.0 - dirt * 0.2
			var basis := Basis(Vector3.UP, turn).scaled(Vector3(size, size, size))
			transforms.append(Transform3D(basis, Vector3(x, -0.01, z)))
			colors.append(Color(shade + warmth, shade, shade - warmth * 0.5))
	if transforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _meshes[layer_index]
	mm.instance_count = transforms.size()
	# El nodo va en el origen del mundo, así las transformaciones son globales.
	for n in range(transforms.size()):
		mm.set_instance_transform(n, transforms[n])
		mm.set_instance_color(n, colors[n])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

func _excluded(x: float, z: float) -> bool:
	# Solo queda despejado el río (y el pie de cada árbol).
	var river_x := -75.0 + 35.0 * sin(z * 0.012)
	var river_width := 9.0 + 3.0 * sin(z * 0.03)
	if absf(x - river_x) < river_width + 4.0:
		return true
	var point := Vector2(x, z)
	for obstacle in obstacle_data:
		var safe: float = obstacle["radius"]
		if point.distance_squared_to(obstacle["point"]) < safe * safe:
			return true
	return false

func _collect_obstacles() -> void:
	obstacle_data.clear()
	for group_name in [&"arboles", &"obstacles"]:
		for item in get_tree().get_nodes_in_group(group_name):
			if not item is Node3D:
				continue
			# Margen chico: el pasto llega hasta el pie de los troncos.
			var clearance: float = float(item.get_meta("grass_clearance", 1.8)) * 0.2
			obstacle_data.append({"point": Vector2(item.global_position.x, item.global_position.z), "radius": clearance})
	for house in get_tree().get_nodes_in_group(&"casas"):
		obstacle_data.append({"point": Vector2(house.global_position.x, house.global_position.z), "radius": 6.7})

## Una mata: briznas finas, curvas y afiladas, todas distintas.
func _make_clump(layer: Dictionary) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(layer["salt"]) * 97
	var segments: int = layer["segments"]
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var spread: float = layer["spacing"] * 0.45
	for b in range(layer["blades"]):
		var root_angle := rng.randf() * TAU
		var root := Vector3(cos(root_angle), 0.0, sin(root_angle)) * sqrt(rng.randf()) * spread
		var lean_angle := root_angle + rng.randf_range(-1.3, 1.3)
		var lean := Vector3(cos(lean_angle), 0.0, sin(lean_angle))
		var side := lean.cross(Vector3.UP).rotated(Vector3.UP, rng.randf_range(-0.6, 0.6))
		# Un tercio son briznas cortas que rellenan la base de la mata.
		var height := rng.randf_range(0.04, 0.11) if b % 3 == 0 else rng.randf_range(0.10, 0.25)
		var reach := height * rng.randf_range(0.15, 0.75)
		var width: float = layer["width"] * rng.randf_range(0.65, 1.35)
		var phase := rng.randf()
		var base := vertices.size()
		for s in range(segments + 1):
			var t := float(s) / float(segments)
			var spine := root + lean * reach * t * t + Vector3.UP * height * (t - 0.22 * t * t) / 0.78
			var half := side * width * 0.5 * (1.0 - t * t)
			var points := [spine] if s == segments else [spine - half, spine + half]
			for p in points:
				vertices.append(p)
				normals.append(Vector3.UP)
				uvs.append(Vector2(phase, t))
		for s in range(segments):
			var a := base + s * 2
			if s == segments - 1:
				indices.append_array(PackedInt32Array([a, a + 2, a + 1]))
			else:
				indices.append_array(PackedInt32Array([a, a + 2, a + 1, a + 1, a + 2, a + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var shader := Shader.new()
	shader.code = SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("fade_range", layer["fade"])
	mesh.surface_set_material(0, material)
	return mesh
