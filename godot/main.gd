extends Node3D

const PLAYER_SCRIPT = preload("res://godot/player.gd")
const CHARACTER_PATHS = [
	"res://assets/personajes/criminal.glb",
	"res://assets/personajes/chica.glb",
	"res://assets/personajes/saku.glb"
]

var player: CharacterBody3D
var camera_pivot: Node3D
var game_camera: Camera3D
var camera_spring_arm: SpringArm3D
var joystick := Vector2.ZERO
var touch_look_id := -1
var run_button_control: Button
var joystick_pad: Control
var action_buttons: Dictionary = {}
var active_touch_actions: Dictionary = {}
var joystick_touch_id := -1
var run_button_held := false
var joystick_auto_run := false
var last_look := Vector2.ZERO
var status_label: Label
var ammo := 30
var shot_cooldown := 0.0

func _ready() -> void:
	_build_world()
	_build_player()
	_build_hud()

func _build_world() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	var sky_shader := Shader.new()
	sky_shader.code = """
shader_type sky;
uniform vec3 horizon_color = vec3(0.78, 0.84, 0.86);
uniform vec3 zenith_color = vec3(0.10, 0.37, 0.68);
uniform vec3 cloud_color = vec3(0.96, 0.97, 0.96);
uniform vec3 sun_direction = vec3(0.2, 0.8, 0.3);
float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise2d(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = noise2d(p) * 0.55; p *= 2.0; v += noise2d(p) * 0.25;
	p *= 2.0; v += noise2d(p) * 0.12; p *= 2.0; v += noise2d(p) * 0.08; return v;
}
void sky() {
	vec3 dir = normalize(EYEDIR); float h = max(dir.y, 0.0);
	vec3 col = mix(horizon_color, zenith_color, pow(h, 0.62));
	vec2 cloud_uv = dir.xz / max(dir.y + 0.35, 0.25) * 1.7 + vec2(TIME * 0.035, TIME * 0.012);
	float cloud_mask = smoothstep(0.48, 0.68, fbm(cloud_uv)) * smoothstep(0.02, 0.30, dir.y);
	col = mix(col, cloud_color, cloud_mask * 0.88);
	float sun_glow = pow(max(dot(dir, normalize(sun_direction)), 0.0), 16.0);
	col += sun_glow * vec3(1.0, 0.72, 0.35) * 0.25; COLOR = col;
}
"""
	sky_mat.shader = sky_shader
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.72, 0.78)
	env.ambient_light_energy = 0.8
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sun.light_energy = 1.35
	add_child(sun)

	var ground := StaticBody3D.new()
	ground.name = "Suelo"
	var ground_mesh := ArrayMesh.new()
	var ground_vertices := PackedVector3Array()
	var ground_uvs := PackedVector2Array()
	var ground_normals := PackedVector3Array()
	var ground_indices := PackedInt32Array()
	var ground_segments := 130
	var ground_step := 260.0 / float(ground_segments)
	for iz in range(ground_segments + 1):
		var z := -130.0 + float(iz) * ground_step
		for ix in range(ground_segments + 1):
			var x := -130.0 + float(ix) * ground_step
			ground_vertices.append(Vector3(x, _river_channel_height(x, z), z))
			ground_uvs.append(Vector2(float(ix) / 8.0, float(iz) / 8.0))
			ground_normals.append(Vector3.UP)
			if ix < ground_segments and iz < ground_segments:
				var a := iz * (ground_segments + 1) + ix
				var b := a + 1
				var c := a + ground_segments + 1
				var d := c + 1
				ground_indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	var ground_arrays := []
	ground_arrays.resize(Mesh.ARRAY_MAX)
	ground_arrays[Mesh.ARRAY_VERTEX] = ground_vertices
	ground_arrays[Mesh.ARRAY_TEX_UV] = ground_uvs
	ground_arrays[Mesh.ARRAY_NORMAL] = ground_normals
	ground_arrays[Mesh.ARRAY_INDEX] = ground_indices
	ground_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ground_arrays)
	var mesh := MeshInstance3D.new()
	mesh.mesh = ground_mesh
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color(0.22, 0.36, 0.16)
	grass.roughness = 1.0
	mesh.material_override = grass
	ground.add_child(mesh)
	var collision := CollisionShape3D.new()
	collision.shape = ground_mesh.create_trimesh_shape()
	ground.add_child(collision)
	add_child(ground)

	# Construcción inicial del mapa usando los modelos originales del proyecto.
	_spawn_map_assets()
	_spawn_clouds()



func _spawn_clouds() -> void:
	# Port del sistema original: nubes 3D suaves + capa de nubes procedural animada en el cielo.
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261225
	var cloud_mat := StandardMaterial3D.new()
	cloud_mat.albedo_color = Color(0.97, 0.985, 1.0)
	cloud_mat.roughness = 1.0
	for i in range(18):
		var cloud := Node3D.new()
		cloud.name = "Nube_%02d" % i
		var puff_count := rng.randi_range(4, 8)
		for j in range(puff_count):
			var puff := MeshInstance3D.new()
			var sphere := SphereMesh.new()
			var radius := rng.randf_range(5.0, 10.0)
			sphere.radius = radius
			sphere.height = radius * 1.75
			sphere.radial_segments = 20
			sphere.rings = 12
			puff.mesh = sphere
			puff.material_override = cloud_mat
			puff.position = Vector3(float(j - puff_count / 2) * rng.randf_range(3.0, 5.0), rng.randf_range(-1.0, 1.8), rng.randf_range(-3.0, 3.0))
			puff.scale.y = rng.randf_range(0.42, 0.62)
			cloud.add_child(puff)
		cloud.position = Vector3(rng.randf_range(-250.0, 250.0), rng.randf_range(85.0, 150.0), rng.randf_range(-250.0, 250.0))
		cloud.set_meta("cloud_speed", rng.randf_range(1.5, 4.0))
		add_child(cloud)

func _spawn_map_assets() -> void:
	_spawn_plaza()
	_spawn_plaza_trees()
	_spawn_river()
	_spawn_field_grass()

func _river_center_x(z: float) -> float:
	return -75.0 + 35.0 * sin(z * 0.012)

func _river_half_width(z: float) -> float:
	return 9.0 + 3.0 * sin(z * 0.03)

func _river_channel_height(x: float, z: float) -> float:
	var half_width := _river_half_width(z)
	var distance := absf(x - _river_center_x(z))
	var t := clampf((distance - half_width * 0.55) / (half_width * 0.45 + 2.5), 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	return lerpf(-0.95, 0.0, t)

func _spawn_river() -> void:
	# Cauce sinuoso basado en el río del HTML original, con orillas y agua animada.
	var segments := 160
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in range(segments + 1):
		var z := lerpf(-130.0, 130.0, float(i) / float(segments))
		var center := _river_center_x(z)
		var half_width := _river_half_width(z) * 0.94
		vertices.append(Vector3(center - half_width, -0.34, z))
		vertices.append(Vector3(center + half_width, -0.34, z))
		uvs.append(Vector2(0.0, float(i) / float(segments) * 12.0))
		uvs.append(Vector2(1.0, float(i) / float(segments) * 12.0))
		normals.append(Vector3.UP)
		normals.append(Vector3.UP)
		if i < segments:
			var a := i * 2
			indices.append_array(PackedInt32Array([a, a + 2, a + 1, a + 1, a + 2, a + 3]))
	var water_arrays := []
	water_arrays.resize(Mesh.ARRAY_MAX)
	water_arrays[Mesh.ARRAY_VERTEX] = vertices
	water_arrays[Mesh.ARRAY_TEX_UV] = uvs
	water_arrays[Mesh.ARRAY_NORMAL] = normals
	water_arrays[Mesh.ARRAY_INDEX] = indices
	var water_mesh := ArrayMesh.new()
	water_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, water_arrays)

	var water_shader := Shader.new()
	water_shader.code = """
shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_opaque;
void vertex() {
	float a = sin(VERTEX.x * 1.36 + VERTEX.z * 1.02 + TIME * 1.6) * 0.035;
	float b = sin(VERTEX.x * -1.45 + VERTEX.z * 2.52 + TIME * 2.2) * 0.025;
	float c = sin(VERTEX.x * 0.14 - VERTEX.z * 0.68 + TIME * 1.1) * 0.030;
	float d = sin(VERTEX.x * 5.1 - VERTEX.z * 1.5 + TIME * 3.1) * 0.012;
	VERTEX.y += a + b + c + d;
}
void fragment() {
	float edge = abs(UV.x - 0.5) * 2.0;
	float wave_a = sin(UV.y * 19.0 + TIME * 1.7 + UV.x * 4.0);
	float wave_b = sin(UV.y * 37.0 - TIME * 1.2 + UV.x * 8.0);
	float glint = smoothstep(0.72, 0.98, wave_a * 0.5 + wave_b * 0.25 + 0.35);
	vec3 deep = vec3(0.18, 0.20, 0.11);
	vec3 shallow = vec3(0.45, 0.40, 0.22);
	vec3 water_color = mix(deep, shallow, smoothstep(0.48, 0.96, edge));
	float fresnel = 0.04 + 0.96 * pow(1.0 - max(dot(normalize(NORMAL), normalize(VIEW)), 0.0), 4.0);
	water_color = mix(water_color, vec3(0.68, 0.80, 0.90), fresnel * 0.45);
	water_color = mix(water_color, vec3(0.94, 0.97, 0.95), glint * 0.18);
	float foam = smoothstep(0.84, 1.0, edge) * (0.35 + 0.35 * sin(UV.y * 31.0 + TIME * 1.6 + wave_a));
	ALBEDO = mix(water_color, vec3(0.95, 0.97, 0.96), clamp(foam, 0.0, 0.65));
	ALPHA = clamp(mix(0.42, 0.94, 1.0 - edge * 0.55) + fresnel * 0.18 + foam, 0.35, 1.0);
	ROUGHNESS = 0.18;
	METALLIC = 0.04;
}
"""
	var water_material := ShaderMaterial.new()
	water_material.shader = water_shader
	var water_instance := MeshInstance3D.new()
	water_instance.name = "Rio_Agua_Animada"
	water_instance.mesh = water_mesh
	water_instance.material_override = water_material
	add_child(water_instance)

	# Dos franjas de arena/tierra definen las orillas siguiendo las curvas del cauce.
	for side in [-1.0, 1.0]:
		var bank_vertices := PackedVector3Array()
		var bank_uvs := PackedVector2Array()
		var bank_normals := PackedVector3Array()
		var bank_indices := PackedInt32Array()
		for i in range(segments + 1):
			var z := lerpf(-130.0, 130.0, float(i) / float(segments))
			var center := _river_center_x(z)
			var half_width := _river_half_width(z)
			var inner_x: float = center + float(side) * half_width * 0.88
			var outer_x: float = center + float(side) * (half_width + 2.8)
			bank_vertices.append(Vector3(inner_x, -0.025, z))
			bank_vertices.append(Vector3(outer_x, 0.012, z))
			bank_uvs.append(Vector2(0.0, float(i) / float(segments) * 8.0))
			bank_uvs.append(Vector2(1.0, float(i) / float(segments) * 8.0))
			bank_normals.append(Vector3.UP)
			bank_normals.append(Vector3.UP)
			if i < segments:
				var a := i * 2
				if side < 0.0:
					bank_indices.append_array(PackedInt32Array([a, a + 1, a + 2, a + 1, a + 3, a + 2]))
				else:
					bank_indices.append_array(PackedInt32Array([a, a + 2, a + 1, a + 1, a + 2, a + 3]))
		var bank_arrays := []
		bank_arrays.resize(Mesh.ARRAY_MAX)
		bank_arrays[Mesh.ARRAY_VERTEX] = bank_vertices
		bank_arrays[Mesh.ARRAY_TEX_UV] = bank_uvs
		bank_arrays[Mesh.ARRAY_NORMAL] = bank_normals
		bank_arrays[Mesh.ARRAY_INDEX] = bank_indices
		var bank_mesh := ArrayMesh.new()
		bank_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, bank_arrays)
		var bank_material := StandardMaterial3D.new()
		bank_material.albedo_color = Color(0.48, 0.37, 0.23)
		bank_material.roughness = 1.0
		var bank_instance := MeshInstance3D.new()
		bank_instance.name = "Orilla_Rio"
		bank_instance.mesh = bank_mesh
		bank_instance.material_override = bank_material
		add_child(bank_instance)

	# Tres puentes de madera, como en el mapa web.
	for z in [-100.0, 0.0, 100.0]:
		var bridge_x := _river_center_x(z)
		var bridge := StaticBody3D.new()
		bridge.name = "Puente_Rio"
		bridge.position = Vector3(bridge_x, 1.05, z)
		var deck := MeshInstance3D.new()
		var deck_mesh := BoxMesh.new()
		deck_mesh.size = Vector3(46.0, 0.28, 5.8)
		deck.mesh = deck_mesh
		var wood := StandardMaterial3D.new()
		wood.albedo_color = Color(0.31, 0.22, 0.13)
		wood.roughness = 0.92
		deck.material_override = wood
		bridge.add_child(deck)
		var deck_collision := CollisionShape3D.new()
		var deck_shape := BoxShape3D.new()
		deck_shape.size = deck_mesh.size
		deck_collision.shape = deck_shape
		bridge.add_child(deck_collision)
		for side in [-1.0, 1.0]:
			var rail := MeshInstance3D.new()
			var rail_mesh := BoxMesh.new()
			rail_mesh.size = Vector3(46.0, 0.12, 0.14)
			rail.mesh = rail_mesh
			rail.position = Vector3(0, 0.92, side * 2.8)
			rail.material_override = wood
			bridge.add_child(rail)
		add_child(bridge)

func _grass_hash(a: float, b: float, k: float) -> float:
	var value := sin(a * 127.1 + b * 311.7 + k * 74.7) * 43758.5453
	return value - floor(value)

func _grass_smooth(value: float, edge0: float, edge1: float) -> float:
	var t := clampf((value - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

func _grass_patch(x: float, z: float) -> float:
	return sin(x * 0.045 + sin(z * 0.031) * 2.0) + sin(z * 0.052 + sin(x * 0.027) * 2.0)

func _spawn_field_grass() -> void:
	# Textura alfa de matas de hojas, equivalente a la textura Canvas del HTML.
	var grass_texture := load("res://assets/textures/grass_tuft_alpha.svg") as Texture2D
	if grass_texture == null:
		push_warning("No se pudo cargar la textura original de matas de pasto.")
		return

	var blade_mesh := ArrayMesh.new()
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for angle in [0.0, 1.0471976, 2.0943951]:
		var base := vertices.size()
		var corners := [
			Vector3(-0.35, 0.0, 0.0),
			Vector3(0.35, 0.0, 0.0),
			Vector3(0.35, 0.42, 0.0),
			Vector3(-0.35, 0.42, 0.0)
		]
		for corner in corners:
			vertices.append(corner.rotated(Vector3.UP, angle) + Vector3(0.0, 0.20, 0.0))
			normals.append(Vector3.UP)
		uvs.append_array(PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]))
		indices.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	blade_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var grass_shader := Shader.new()
	grass_shader.code = """
shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;
uniform sampler2D grass_texture : source_color, filter_linear_mipmap, repeat_disable;
void vertex() {
	float phase = INSTANCE_CUSTOM.r * 6.28318;
	float sway = sin(TIME * 1.7 + phase + MODEL_MATRIX[3].x * 0.6 + MODEL_MATRIX[3].z * 0.4) * 0.07;
	VERTEX.x += sway * UV.y;
}
void fragment() {
	vec4 blade = texture(grass_texture, UV);
	ALBEDO = COLOR.rgb * blade.rgb;
	ALPHA = blade.a;
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	ROUGHNESS = 1.0;
}
"""
	var grass_material := ShaderMaterial.new()
	grass_material.shader = grass_shader
	grass_material.set_shader_parameter("grass_texture", grass_texture)
	blade_mesh.surface_set_material(0, grass_material)

	# Matas del campo alrededor de la plaza: misma celda, radio, hash y tonos del HTML.
	var field_multi := MultiMesh.new()
	field_multi.transform_format = MultiMesh.TRANSFORM_3D
	field_multi.use_colors = true
	field_multi.use_custom_data = true
	field_multi.mesh = blade_mesh
	field_multi.instance_count = 11700
	var field_count := 0
	var cell := 0.85
	var half := 54
	for i in range(-half, half):
		for k in range(-half, half):
			var x := (float(i) + _grass_hash(float(i), float(k), 1.0)) * cell
			var z := (float(k) + _grass_hash(float(i), float(k), 2.0)) * cell
			var far := Vector2(x, z).length() / (float(half) * cell)
			if far > 1.0 or _grass_hash(float(i), float(k), 3.0) < 0.12:
				continue
			if (absf(x) < 34.0 and absf(z) < 34.0) or (absf(x) < 42.0 and z >= 34.0 and z < 104.0):
				continue
			var river_distance := absf(x - _river_center_x(z))
			if river_distance < _river_half_width(z) + 11.0:
				continue
			var dirt_path := 1.0 - _grass_smooth(absf(x - sin(z * 0.03) * 14.0 - 4.0), 1.2, 3.4)
			var dirt_patch := _grass_smooth(_grass_patch(x * 2.3 + 40.0, z * 2.3 - 17.0), 1.0, 1.7)
			if maxf(dirt_path, dirt_patch) > 0.25:
				continue
			if field_count >= 11700:
				break
			var fade := _grass_smooth(far, 0.7, 1.0)
			var size := (0.45 + _grass_hash(float(i), float(k), 4.0) * 0.8) * (1.0 - fade)
			var rotation := _grass_hash(float(i), float(k), 5.0) * TAU
			var basis := Basis().rotated(Vector3.UP, rotation).scaled(Vector3.ONE * size)
			field_multi.set_instance_transform(field_count, Transform3D(basis, Vector3(x, -0.17, z)))
			var gold_mix := _grass_smooth(_grass_patch(x, z), -0.3, 0.7)
			var gold := gold_mix > _grass_hash(float(i), float(k), 6.0)
			field_multi.set_instance_color(field_count, Color(0.70, 0.60, 0.27) if gold else Color(0.40, 0.44, 0.18))
			field_multi.set_instance_custom_data(field_count, Color(_grass_hash(float(i), float(k), 7.0), 0.0, 0.0, 1.0))
			field_count += 1
	field_multi.visible_instance_count = field_count
	var field_instance := MultiMeshInstance3D.new()
	field_instance.name = "Pasto_Texturizado_Campo_11700"
	field_instance.multimesh = field_multi
	add_child(field_instance)

	# Los cuatro canteros de Plaza Sandino conservan sus matas densas.
	var bed_multi := MultiMesh.new()
	bed_multi.transform_format = MultiMesh.TRANSFORM_3D
	bed_multi.use_colors = true
	bed_multi.use_custom_data = true
	bed_multi.mesh = blade_mesh
	bed_multi.instance_count = 4800
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261226
	var count := 0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			for i in range(1200):
				var x: float = sx * rng.randf_range(5.65, 19.75)
				var z: float = sz * rng.randf_range(5.65, 19.75)
				var size := rng.randf_range(0.72, 1.28)
				var rotation := rng.randf_range(0.0, TAU)
				var basis := Basis().rotated(Vector3.UP, rotation).scaled(Vector3.ONE * size)
				bed_multi.set_instance_transform(count, Transform3D(basis, Vector3(x, 0.065, z)))
				var tint := Color(0.70, 0.60, 0.27) if rng.randf() < 0.48 else Color(0.40, 0.44, 0.18)
				bed_multi.set_instance_color(count, tint)
				bed_multi.set_instance_custom_data(count, Color(rng.randf(), 0.0, 0.0, 1.0))
				count += 1
	var bed_instance := MultiMeshInstance3D.new()
	bed_instance.name = "Pasto_Texturizado_Canteros"
	bed_instance.multimesh = bed_multi
	add_child(bed_instance)

func _add_tree_trunk_collision(tree: Node3D, tree_type: String) -> void:
	var body := StaticBody3D.new()
	body.name = "Colision_Tronco"
	var shape_node := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.28 if tree_type == "palmera.glb" or tree_type == "abanico.glb" else 0.42
	shape.height = 3.6
	shape_node.shape = shape
	shape_node.position.y = 1.65
	body.add_child(shape_node)
	tree.add_child(body)

func _load_glb(path: String) -> PackedScene:
	if not ResourceLoader.exists(path):
		push_warning("No se encontró el modelo: " + path)
		return null
	var resource = load(path)
	if resource is PackedScene:
		return resource
	push_warning("No se pudo importar como escena: " + path)
	return null

func _make_tree() -> Node3D:
	var root := Node3D.new()
	var trunk := MeshInstance3D.new()
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.22
	trunk_mesh.bottom_radius = 0.32
	trunk_mesh.height = 2.4
	trunk.mesh = trunk_mesh
	trunk.position.y = 1.2
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.28, 0.16, 0.08)
	trunk.material_override = bark
	root.add_child(trunk)
	var crown := MeshInstance3D.new()
	var crown_mesh := SphereMesh.new()
	crown_mesh.radius = 1.45
	crown_mesh.height = 2.8
	crown.mesh = crown_mesh
	crown.position.y = 3.0
	var leaves := StandardMaterial3D.new()
	leaves.albedo_color = Color(0.12, 0.32, 0.10)
	crown.material_override = leaves
	root.add_child(crown)
	return root

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Jugador"
	player.set_script(PLAYER_SCRIPT)
	var collider := CollisionShape3D.new()
	var capsule_shape := CapsuleShape3D.new()
	capsule_shape.radius = 0.38
	capsule_shape.height = 1.8
	collider.shape = capsule_shape
	collider.position.y = 0.9
	player.add_child(collider)
	add_child(player)
	player.position = Vector3(0, 1.0, 5.0)

	var visual := Node3D.new()
	visual.name = "Visual"
	player.add_child(visual)
	player.visual_root = visual
	var loaded_character: PackedScene
	for path in CHARACTER_PATHS:
		if ResourceLoader.exists(path):
			loaded_character = load(path) as PackedScene
			if loaded_character:
				break
	if loaded_character:
		var model := loaded_character.instantiate()
		model.scale = Vector3.ONE
		model.rotation.y = PI # Imported avatar faces +Z; Godot forward is -Z.
		visual.add_child(model)
	else:
		_add_placeholder_player(visual)

	_attach_weapon_to_hand(visual)

	# Cámara tercera persona cercana: hombro derecho y avatar algo a la izquierda del centro.
	camera_pivot = Node3D.new()
	camera_pivot.name = "CameraPivot"
	camera_pivot.position = Vector3(0.0, 1.38, 0.0)
	player.add_child(camera_pivot)

	camera_spring_arm = SpringArm3D.new()
	camera_spring_arm.name = "CameraSpringArm"
	camera_spring_arm.position = Vector3(0.62, 0.08, 0.0)
	camera_spring_arm.spring_length = 3.35
	camera_spring_arm.margin = 0.12
	camera_spring_arm.collision_mask = 1
	camera_spring_arm.rotation_degrees.x = 4.5
	player.camera_pivot = camera_pivot
	camera_pivot.add_child(camera_spring_arm)

	game_camera = Camera3D.new()
	game_camera.name = "ThirdPersonCamera"
	game_camera.position = Vector3.ZERO
	game_camera.fov = 55.0
	game_camera.h_offset = 0.24
	game_camera.v_offset = -0.08
	game_camera.current = true
	camera_spring_arm.add_child(game_camera)

func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found:
			return found
	return null

func _attach_weapon_to_hand(visual: Node3D) -> void:
	var weapon_scene := _load_glb("res://assets/armas/Ak47/ak47.glb")
	if weapon_scene == null:
		return
	var weapon := weapon_scene.instantiate() as Node3D
	if weapon == null:
		push_warning("El modelo AK47 no tiene una raíz Node3D.")
		return
	weapon.name = "AK47"
	weapon.scale = Vector3.ONE * 0.45
	weapon.process_mode = Node.PROCESS_MODE_INHERIT

	var skeleton := _find_skeleton(visual)
	if skeleton:
		var bone_names: Array[String] = []
		for i in range(skeleton.get_bone_count()):
			bone_names.append(skeleton.get_bone_name(i))
		print("CAMPO LIBRE 3D - HUESOS DEL PERSONAJE: ", bone_names)
		var right_hand_bone := -1
		var preferred_tokens := ["righthand", "hand_r", "hand.r", "right_hand", "mixamorig:righthand"]
		for i in range(skeleton.get_bone_count()):
			var normalized := skeleton.get_bone_name(i).to_lower().replace(" ", "").replace("-", "_")
			for token in preferred_tokens:
				if normalized == token or normalized.ends_with(token):
					right_hand_bone = i
					break
			if right_hand_bone >= 0:
				break
		if right_hand_bone >= 0:
			var hand_attachment := BoneAttachment3D.new()
			hand_attachment.name = "AK47_ManoDerecha"
			hand_attachment.bone_name = skeleton.get_bone_name(right_hand_bone)
			skeleton.add_child(hand_attachment)
			hand_attachment.add_child(weapon)
			weapon.position = Vector3(0.035, 0.015, -0.045)
			weapon.rotation_degrees = Vector3(0.0, 90.0, 0.0)
			_force_weapon_visible(weapon)
		else:
			push_warning("No se encontró hueso de mano derecha. Se usa marcador provisional; revisá el listado de huesos impreso arriba.")
			var hand_marker := Marker3D.new()
			hand_marker.name = "MarcadorManoDerecha_AK47"
			hand_marker.position = Vector3(0.32, 1.18, -0.20)
			visual.add_child(hand_marker)
			hand_marker.add_child(weapon)
			weapon.position = Vector3.ZERO
			weapon.rotation_degrees = Vector3(0.0, 90.0, 0.0)
			_force_weapon_visible(weapon)
	else:
		push_warning("El personaje GLB no contiene Skeleton3D; no se pudo anclar el AK47 a la mano.")
		visual.add_child(weapon)
		weapon.position = Vector3(0.32, 1.18, -0.20)
		weapon.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		_force_weapon_visible(weapon)

func _force_weapon_visible(node: Node) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).visible = true
	for child in node.get_children():
		_force_weapon_visible(child)

func _style_round_button(button: Button, diameter: float, font_size: int = 12) -> void:
	button.custom_minimum_size = Vector2(diameter, diameter)
	button.size = Vector2(diameter, diameter)
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.96))
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.07, 0.09, 0.11, 0.58)
		style.border_color = Color(0.92, 0.96, 1.0, 0.42)
		style.set_border_width_all(2)
		var radius := int(diameter * 0.5)
		style.corner_radius_top_left = radius
		style.corner_radius_top_right = radius
		style.corner_radius_bottom_left = radius
		style.corner_radius_bottom_right = radius
		style.content_margin_left = 5.0
		style.content_margin_right = 5.0
		style.content_margin_top = 5.0
		style.content_margin_bottom = 5.0
		if state == "hover":
			style.bg_color = Color(0.18, 0.22, 0.25, 0.72)
		elif state == "pressed":
			style.bg_color = Color(0.32, 0.38, 0.42, 0.82)
		elif state == "disabled":
			style.bg_color = Color(0.07, 0.09, 0.11, 0.30)
		button.add_theme_stylebox_override(state, style)

func _add_placeholder_player(parent: Node3D) -> void:
	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.38
	capsule.height = 1.8
	body.mesh = capsule
	body.position.y = 0.9
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.30, 0.22)
	body.material_override = mat
	parent.add_child(body)

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)

	status_label = Label.new()
	status_label.text = "CAMPO LIBRE 3D · PROTOTIPO GODOT"
	status_label.position = Vector2(18, 14)
	status_label.add_theme_font_size_override("font_size", 18)
	root.add_child(status_label)

	var pad := Control.new()
	joystick_pad = pad
	pad.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	pad.position = Vector2(24, -184)
	pad.custom_minimum_size = Vector2(160, 160)
	pad.size = Vector2(160, 160)
	root.add_child(pad)
	pad.draw.connect(func(): _draw_joystick(pad))

	var jump_button := Button.new()
	jump_button.text = "SALTAR"
	jump_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	jump_button.position = Vector2(-98, -214)
	_style_round_button(jump_button, 76, 11)
	jump_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(jump_button)
	_set_action_icon(jump_button, "res://assets/ui/jump.svg", "SALTAR")
	action_buttons["jump"] = jump_button

	run_button_control = Button.new()
	run_button_control.text = "CORRER"
	run_button_control.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	run_button_control.position = Vector2(-188, -214)
	_style_round_button(run_button_control, 76, 11)
	run_button_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(run_button_control)
	_set_action_icon(run_button_control, "res://assets/ui/run.svg", "CORRER")
	action_buttons["run"] = run_button_control

	var crouch_button := Button.new()
	crouch_button.text = "AGACHAR"
	crouch_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	crouch_button.position = Vector2(-278, -214)
	_style_round_button(crouch_button, 76, 10)
	crouch_button.toggle_mode = true
	crouch_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crouch_button)
	_set_action_icon(crouch_button, "res://assets/ui/crouch.svg", "AGACHARSE")
	action_buttons["crouch"] = crouch_button

	var prone_button := Button.new()
	prone_button.text = "ARRAST."
	prone_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	prone_button.position = Vector2(-278, -126)
	_style_round_button(prone_button, 76, 10)
	prone_button.toggle_mode = true
	prone_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(prone_button)
	_set_action_icon(prone_button, "res://assets/ui/crawl.svg", "ARRASTRARSE")
	action_buttons["prone"] = prone_button

	var aim_button := Button.new()
	aim_button.text = "APUNTAR"
	aim_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	aim_button.position = Vector2(-188, -126)
	_style_round_button(aim_button, 76, 10)
	aim_button.toggle_mode = true
	aim_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(aim_button)
	_set_action_icon(aim_button, "res://assets/ui/aim.svg", "APUNTAR")
	action_buttons["aim"] = aim_button

	var fire_button := Button.new()
	fire_button.text = "DISPARAR"
	fire_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	fire_button.position = Vector2(-128, -126)
	_style_round_button(fire_button, 112, 12)
	fire_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(fire_button)
	_set_action_icon(fire_button, "res://assets/ui/fire.svg", "DISPARAR")
	action_buttons["fire"] = fire_button

func _set_action_icon(button: Button, path: String, label: String) -> void:
	var texture := load(path) as Texture2D
	if texture:
		button.icon = texture
		button.expand_icon = true
	button.text = ""
	button.tooltip_text = label

func _draw_joystick(pad: Control) -> void:
	pad.draw_circle(Vector2(80, 80), 68, Color(1, 1, 1, 0.18))
	pad.draw_arc(Vector2(80, 80), 68, 0, TAU, 48, Color(1, 1, 1, 0.55), 3)
	pad.draw_circle(Vector2(80, 80) + joystick * 42.0, 27, Color(1, 1, 1, 0.65))

func _joystick_vector(point: Vector2) -> Vector2:
	var center := Vector2(80, 80)
	var v := ((point - center) / 58.0).limit_length(1.0)
	# En pantalla Y negativo es arriba; Godot usa -Z como adelante.
	return Vector2(v.x, v.y)

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			var touch_id: int = event.index
			var action := ""
			for key in action_buttons.keys():
				var control: Control = action_buttons[key]
				if control.get_global_rect().has_point(event.position):
					action = String(key)
					break
			if not action.is_empty():
				active_touch_actions[touch_id] = action
				match action:
					"run":
						run_button_held = true
						_update_run_state()
					"jump":
						player.jump_requested = true
					"crouch":
						var crouch_value: bool = not player.crouch_pressed
						player.crouch_pressed = crouch_value
						if crouch_value:
							player.prone_pressed = false
						(action_buttons["crouch"] as Button).button_pressed = crouch_value
						(action_buttons["prone"] as Button).button_pressed = false
						(action_buttons["prone"] as Button).text = "ARRAST."
					"prone":
						var prone_value: bool = not player.prone_pressed
						player.prone_pressed = prone_value
						if prone_value:
							player.crouch_pressed = false
							player.run_pressed = false
						(action_buttons["prone"] as Button).button_pressed = prone_value
						(action_buttons["prone"] as Button).text = "LEVANTAR" if prone_value else "ARRAST."
						(action_buttons["crouch"] as Button).button_pressed = false
					"aim":
						player.aim_pressed = not player.aim_pressed
						(action_buttons["aim"] as Button).button_pressed = player.aim_pressed
					"fire":
						_shoot()
				return
			if joystick_pad and joystick_pad.get_global_rect().has_point(event.position):
				joystick_touch_id = touch_id
				var local_point: Vector2 = joystick_pad.get_global_transform().affine_inverse() * event.position
				joystick = _joystick_vector(local_point)
				_update_joystick_auto_run()
				joystick_pad.queue_redraw()
				return
			var viewport_size := get_viewport().get_visible_rect().size
			if event.position.x > viewport_size.x * 0.42 and event.position.y < viewport_size.y - 260.0:
				touch_look_id = touch_id
				last_look = event.position
		else:
			var released_id: int = event.index
			if active_touch_actions.has(released_id):
				var action: String = active_touch_actions[released_id]
				active_touch_actions.erase(released_id)
				if action == "run":
					run_button_held = false
					for held_action in active_touch_actions.values():
						if held_action == "run":
							run_button_held = true
					_update_run_state()
			if released_id == joystick_touch_id:
				joystick_touch_id = -1
				joystick = Vector2.ZERO
				joystick_auto_run = false
				_update_run_state()
				if joystick_pad:
					joystick_pad.queue_redraw()
			if released_id == touch_look_id:
				touch_look_id = -1
	elif event is InputEventScreenDrag:
		if event.index == joystick_touch_id and joystick_pad:
			var local_point: Vector2 = joystick_pad.get_global_transform().affine_inverse() * event.position
			joystick = _joystick_vector(local_point)
			_update_joystick_auto_run()
			joystick_pad.queue_redraw()
		elif event.index == touch_look_id:
			var look_delta: Vector2 = event.position - last_look
			last_look = event.position
			camera_pivot.rotation.y -= look_delta.x * 0.006
			camera_pivot.rotation.x = clamp(camera_pivot.rotation.x - look_delta.y * 0.004, -0.65, 0.35)

func _update_joystick_auto_run() -> void:
	# Carrera automática al empujar el joystick casi hasta el borde superior.
	# La histéresis evita que el sprint parpadee por pequeñas variaciones del dedo.
	if joystick.y <= -0.84:
		joystick_auto_run = true
	elif joystick.y >= -0.68:
		joystick_auto_run = false
	_update_run_state()

func _update_run_state() -> void:
	if player:
		player.run_pressed = run_button_held or joystick_auto_run

func _shoot() -> void:
	if shot_cooldown > 0.0 or ammo <= 0 or not camera_pivot:
		return
	shot_cooldown = 0.12
	ammo -= 1
	if player:
		player.play_action(["shoot"])
	var camera := game_camera
	if camera:
		var origin := camera.global_position
		var finish := origin - camera.global_transform.basis.z * 120.0
		var query := PhysicsRayQueryParameters3D.create(origin, finish)
		query.exclude = [player]
		get_world_3d().direct_space_state.intersect_ray(query)
	if status_label:
		status_label.text = "CAMPO LIBRE 3D · MUNICIÓN: %d/30" % ammo

func _process(delta: float) -> void:
	for cloud in get_children():
		if cloud.has_meta("cloud_speed"):
			cloud.position.x += float(cloud.get_meta("cloud_speed")) * delta
			if cloud.position.x > 115.0:
				cloud.position.x = -115.0
	shot_cooldown = maxf(0.0, shot_cooldown - delta)
	if player:
		player.mobile_direction = joystick
	if game_camera and player:
		var target_fov := 55.0
		if player.aim_pressed:
			target_fov = 42.0
		elif player.run_pressed and player.mobile_direction.length() > 0.08:
			target_fov = 58.0
		game_camera.fov = lerpf(game_camera.fov, target_fov, 1.0 - exp(-delta * 6.5))
	if player:
		if status_label:
			status_label.text = "CAMPO LIBRE 3D · MUNICIÓN: %d/30" % ammo
