extends Node3D

@export var radius: float = 34.0
@export var cell_size: float = 0.9
@export var density: float = 0.64
@export var max_instances: int = 2800
@export var update_interval: float = 0.8

var target: Node3D
var grass_node: MultiMeshInstance3D
var elapsed := 0.0
var last_center := Vector2(999999.0, 999999.0)
var obstacle_data: Array[Dictionary] = []

func initialize(player_node: Node3D) -> void:
	target = player_node
	_collect_obstacles()
	_create_multimesh()
	_rebuild()

func _process(delta: float) -> void:
	if target == null or grass_node == null:
		return
	elapsed += delta
	if elapsed < update_interval:
		return
	elapsed = 0.0
	var center := Vector2(target.global_position.x, target.global_position.z)
	if center.distance_to(last_center) >= 6.0:
		_rebuild()

func _hash_cell(x: int, z: int, salt: int) -> float:
	var n := sin(float(x) * 127.1 + float(z) * 311.7 + float(salt) * 74.7) * 43758.5453
	return n - floor(n)

func _collect_obstacles() -> void:
	obstacle_data.clear()
	for group_name in [&"arboles", &"obstacles"]:
		for item in get_tree().get_nodes_in_group(group_name):
			if not item is Node3D:
				continue
			var clearance := 1.8
			if item.has_meta("grass_clearance"):
				clearance = float(item.get_meta("grass_clearance"))
			obstacle_data.append({
				"point": Vector2(item.global_position.x, item.global_position.z),
				"radius": clearance
			})

func _blocked(point: Vector2) -> bool:
	for obstacle in obstacle_data:
		var center: Vector2 = obstacle["point"]
		var safe_radius: float = obstacle["radius"]
		if point.distance_squared_to(center) < safe_radius * safe_radius:
			return true
	return false

func _create_multimesh() -> void:
	var grass_texture := load("res://assets/textures/grass_tuft_alpha.svg") as Texture2D
	if grass_texture == null:
		push_warning("No se encontró grass_tuft_alpha.svg")
		return

	# Briznas finas y curvas en cuatro planos cruzados: evita el aspecto de cono/bloque.
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for blade_index in range(4):
		var angle := float(blade_index) * PI * 0.25
		var width := 0.072 + float(blade_index % 2) * 0.018
		var height := 0.34 + float((blade_index * 3) % 4) * 0.045
		var base := vertices.size()
		var blade_points := [
			Vector3(-width, 0.0, 0.0),
			Vector3(width, 0.0, 0.0),
			Vector3(width * 0.58, height * 0.58, 0.025),
			Vector3(width * 0.06, height, 0.11),
			Vector3(-width * 0.06, height, 0.11),
			Vector3(-width * 0.58, height * 0.58, 0.025)
		]
		for point in blade_points:
			vertices.append(point.rotated(Vector3.UP, angle))
			normals.append(Vector3(0.0, 0.0, 1.0).rotated(Vector3.UP, angle))
		uvs.append_array(PackedVector2Array([
			Vector2(0.0, 0.0), Vector2(1.0, 0.0),
			Vector2(0.78, 0.58), Vector2(0.54, 1.0),
			Vector2(0.46, 1.0), Vector2(0.22, 0.58)
		]))
		indices.append_array(PackedInt32Array([
			base, base + 1, base + 2,
			base, base + 2, base + 5,
			base + 5, base + 2, base + 3,
			base + 5, base + 3, base + 4
		]))

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var blade_mesh := ArrayMesh.new()
	blade_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha, diffuse_burley, specular_schlick_ggx;
uniform sampler2D grass_texture : source_color, filter_linear_mipmap, repeat_disable;
void vertex() {
	float phase = INSTANCE_CUSTOM.r * 6.28318;
	float height_mask = clamp(UV.y, 0.0, 1.0);
	float sway = sin(TIME * 1.15 + phase + MODEL_MATRIX[3].x * 0.31 + MODEL_MATRIX[3].z * 0.27) * 0.032;
	VERTEX.x += sway * height_mask;
	VERTEX.z += sway * 0.28 * height_mask;
}
void fragment() {
	vec4 blade = texture(grass_texture, UV);
	float root_shadow = mix(0.42, 1.0, smoothstep(0.03, 0.52, UV.y));
	float tip_variation = 0.94 + 0.06 * sin(UV.y * 8.0 + INSTANCE_CUSTOM.r * 6.28318);
	ALBEDO = COLOR.rgb * blade.rgb * root_shadow * tip_variation;
	ALPHA = blade.a;
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	ROUGHNESS = 0.96;
	METALLIC = 0.0;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("grass_texture", grass_texture)
	blade_mesh.surface_set_material(0, material)

	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = blade_mesh
	multimesh.instance_count = max_instances

	grass_node = MultiMeshInstance3D.new()
	grass_node.name = "Pasto_MultiMesh_Movil"
	grass_node.multimesh = multimesh
	add_child(grass_node)

func _rebuild() -> void:
	if target == null or grass_node == null:
		return
	_collect_obstacles()
	var center := Vector2(target.global_position.x, target.global_position.z)
	last_center = center
	var mm := grass_node.multimesh
	var count := 0
	var cells := int(ceil(radius / cell_size))
	var origin_x := int(floor(center.x / cell_size))
	var origin_z := int(floor(center.y / cell_size))

	for ix in range(-cells, cells + 1):
		for iz in range(-cells, cells + 1):
			if count >= max_instances:
				break
			var gx := origin_x + ix
			var gz := origin_z + iz
			if _hash_cell(gx, gz, 1) > density:
				continue
			var point := Vector2(
				(float(gx) + _hash_cell(gx, gz, 2)) * cell_size,
				(float(gz) + _hash_cell(gx, gz, 3)) * cell_size
			)
			var distance := point.distance_to(center)
			if distance > radius:
				continue
			# Dos escalas: briznas densas cerca del jugador y cobertura más corta y rala al borde.
			var radial := distance / radius
			var local_density := lerpf(density, 0.12, smoothstep(0.42, 1.0, radial))
			if _hash_cell(gx, gz, 8) > local_density:
				continue

			var x := point.x
			var z := point.y
			# Plaza, caminos principales y corredor del río permanecen despejados.
			if (absf(x) < 34.0 and absf(z) < 34.0) or (absf(x) < 42.0 and z >= 34.0 and z < 104.0):
				continue
			var river_x := -75.0 + 35.0 * sin(z * 0.012)
			var river_width := 9.0 + 3.0 * sin(z * 0.03)
			if absf(x - river_x) < river_width + 11.0:
				continue
			if _blocked(point):
				continue

			var fade := 1.0 - smoothstep(0.68, 1.0, radial)
			var near_scale := 0.52 + _hash_cell(gx, gz, 4) * 0.42
			var far_scale := 0.24 + _hash_cell(gx, gz, 9) * 0.20
			var scale := lerpf(near_scale, far_scale, smoothstep(0.38, 0.92, radial)) * (0.10 + fade * 0.90)
			var rotation := _hash_cell(gx, gz, 5) * TAU
			var basis := Basis().rotated(Vector3.UP, rotation).scaled(Vector3.ONE * scale)
			mm.set_instance_transform(count, Transform3D(basis, Vector3(x, -0.17, z)))

			var variation := _hash_cell(gx, gz, 6)
			var olive := Color(0.20, 0.31, 0.13).lerp(Color(0.39, 0.46, 0.21), variation * 0.58)
			var edge_tint := olive.lerp(Color(0.35, 0.37, 0.25), smoothstep(0.55, 1.0, radial))
			mm.set_instance_color(count, edge_tint)
			mm.set_instance_custom_data(count, Color(_hash_cell(gx, gz, 7), 0, 0, 1))
			count += 1

	mm.visible_instance_count = count
