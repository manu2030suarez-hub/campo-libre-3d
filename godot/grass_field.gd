extends Node3D

@export var radius: float = 36.0
@export var cell_size: float = 1.0
@export var density: float = 0.62
@export var max_instances: int = 3000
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

	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for angle in [0.0, 1.0471976, 2.0943951]:
		var base := vertices.size()
		var corners := [
			Vector3(-0.30, 0.0, 0.0),
			Vector3(0.30, 0.0, 0.0),
			Vector3(0.20, 0.62, 0.0),
			Vector3(-0.20, 0.62, 0.0)
		]
		for corner in corners:
			vertices.append(corner.rotated(Vector3.UP, angle))
			normals.append(Vector3.UP)
		uvs.append_array(PackedVector2Array([
			Vector2(0, 0), Vector2(1, 0),
			Vector2(1, 1), Vector2(0, 1)
		]))
		indices.append_array(PackedInt32Array([
			base, base + 1, base + 2,
			base, base + 2, base + 3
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
render_mode cull_disabled, depth_prepass_alpha;
uniform sampler2D grass_texture : source_color, filter_linear_mipmap, repeat_disable;
void vertex() {
	float phase = INSTANCE_CUSTOM.r * 6.28318;
	float sway = sin(TIME * 1.45 + phase + MODEL_MATRIX[3].x * 0.31 + MODEL_MATRIX[3].z * 0.27) * 0.055;
	VERTEX.x += sway * UV.y;
}
void fragment() {
	vec4 blade = texture(grass_texture, UV);
	float base_shade = mix(0.58, 1.0, smoothstep(0.0, 0.38, UV.y));
	ALBEDO = COLOR.rgb * blade.rgb * base_shade;
	ALPHA = blade.a;
	ALPHA_SCISSOR_THRESHOLD = 0.48;
	ROUGHNESS = 1.0;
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

			var fade := clampf(1.0 - distance / radius, 0.0, 1.0)
			var scale := (0.62 + _hash_cell(gx, gz, 4) * 0.72) * (0.25 + fade * 0.75)
			var rotation := _hash_cell(gx, gz, 5) * TAU
			var basis := Basis().rotated(Vector3.UP, rotation).scaled(Vector3.ONE * scale)
			mm.set_instance_transform(count, Transform3D(basis, Vector3(x, -0.17, z)))

			var dry := _hash_cell(gx, gz, 6)
			var tint := Color(0.34, 0.43, 0.17).lerp(Color(0.72, 0.64, 0.30), dry * 0.72)
			mm.set_instance_color(count, tint)
			mm.set_instance_custom_data(count, Color(_hash_cell(gx, gz, 7), 0, 0, 1))
			count += 1

	mm.visible_instance_count = count
