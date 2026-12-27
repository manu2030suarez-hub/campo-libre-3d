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
var weapons: Node3D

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
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.68, 0.76, 0.79)
	env.fog_light_energy = 0.85
	env.fog_density = 0.0012
	env.fog_sky_affect = 0.45
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sun.light_energy = 1.15
	sun.shadow_enabled = false # Apagada: trababa el juego en el Galaxy A10.
	sun.directional_shadow_max_distance = 90.0
	sun.light_color = Color(1.0, 0.96, 0.88)
	add_child(sun)

	var ground := StaticBody3D.new()
	ground.name = "Suelo"
	var ground_mesh := ArrayMesh.new()
	var ground_vertices := PackedVector3Array()
	var ground_uvs := PackedVector2Array()
	var ground_normals := PackedVector3Array()
	var ground_indices := PackedInt32Array()
	var ground_segments := 180
	var ground_step := 600.0 / float(ground_segments)
	for iz in range(ground_segments + 1):
		var z := -300.0 + float(iz) * ground_step
		for ix in range(ground_segments + 1):
			var x := -300.0 + float(ix) * ground_step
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
	var ground_shader := Shader.new()
	ground_shader.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
uniform sampler2D dirt_mask : filter_linear_mipmap, repeat_disable;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 grass_dark : source_color = vec3(0.34, 0.37, 0.23);
uniform vec3 grass_light : source_color = vec3(0.48, 0.50, 0.32);
uniform vec3 soil_dark : source_color = vec3(0.39, 0.35, 0.25);
uniform vec3 soil_light : source_color = vec3(0.56, 0.51, 0.37);
varying vec2 p;
void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}
void fragment() {
	float broad = texture(detail_tex, p * 0.021).r;
	float mid = texture(detail_tex, p * 0.17).r;
	float fine = texture(detail_tex, p * 0.93).r;
	float dirt = texture(dirt_mask, p / 600.0 + 0.5).r;
	dirt = smoothstep(0.2, 0.8, dirt + (mid - 0.5) * 0.7);
	vec3 grass = mix(grass_dark, grass_light, smoothstep(0.3, 0.7, broad * 0.5 + mid * 0.5));
	vec3 soil = mix(soil_dark, soil_light, mid);
	ALBEDO = mix(grass, soil, dirt) * (0.68 + fine * 0.64);
	ROUGHNESS = 1.0;
}
"""
	var detail_noise := FastNoiseLite.new()
	detail_noise.seed = 7
	detail_noise.frequency = 0.045
	detail_noise.fractal_octaves = 4
	var detail_texture := NoiseTexture2D.new()
	detail_texture.width = 256
	detail_texture.height = 256
	detail_texture.seamless = true
	detail_texture.noise = detail_noise
	var ground_material := ShaderMaterial.new()
	ground_material.shader = ground_shader
	ground_material.set_shader_parameter("dirt_mask", preload("res://godot/grass_field.gd").make_dirt_mask())
	ground_material.set_shader_parameter("detail_tex", detail_texture)
	mesh.material_override = ground_material
	ground.add_child(mesh)
	var collision := CollisionShape3D.new()
	collision.shape = ground_mesh.create_trimesh_shape()
	(collision.shape as ConcavePolygonShape3D).backface_collision = true # Sólido también desde arriba.
	ground.add_child(collision)
	# Colisión base plana de respaldo: evita que el jugador quede en el aire
	# si el trimesh del terreno deformado no detecta correctamente el piso.
	var floor_collision := CollisionShape3D.new()
	floor_collision.name = "Colision_Suelo_Base"
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(600.0, 1.0, 600.0)
	floor_collision.shape = floor_shape
	floor_collision.position.y = -4.0 # Solo red de seguridad: el río tiene fondo.
	ground.add_child(floor_collision)
	add_child(ground)

	# Construcción inicial del mapa usando los modelos originales del proyecto.
	_spawn_map_assets()



func _spawn_map_assets() -> void:
	_spawn_plaza_trees()
	_spawn_river()
	_spawn_village()
	_spawn_field_grass()

func _spawn_plaza_trees() -> void:
	var positions: Array[Vector3] = []
	for s in [-1.0, 1.0]:
		for d in [9.5, 18.0]:
			positions.append(Vector3(s * 3.4, 0, d))
			positions.append(Vector3(s * 3.4, 0, -d))
			positions.append(Vector3(d, 0, s * 3.4))
			positions.append(Vector3(-d, 0, s * 3.4))
	for p in [Vector3(-13,0,-12), Vector3(14,0,-12), Vector3(-14,0,13), Vector3(13,0,14), Vector3(-18.8,0,-18.8), Vector3(18.8,0,-18.8), Vector3(-18.8,0,18.8), Vector3(18.8,0,18.8), Vector3(-17,0,-8), Vector3(17,0,8), Vector3(-8,0,-17), Vector3(8,0,17), Vector3(-7,0,-7), Vector3(7,0,-7), Vector3(-7,0,7), Vector3(7,0,7), Vector3(-10.5,0,1.2), Vector3(10.5,0,-1.2)]:
		positions.append(p)
	var tree_files := ["arbol.glb", "sauce.glb", "pino.glb", "palmera.glb", "abanico.glb"]
	for i in range(positions.size()):
		var file_name: String = tree_files[i % tree_files.size()]
		var scene := _load_glb("res://assets/arboles/" + file_name)
		if scene:
			var tree := scene.instantiate()
			tree.position = positions[i]
			tree.add_to_group("arboles")
			tree.set_meta("grass_clearance", 2.2)
			tree.scale = Vector3.ONE * (0.8 if i % 3 == 0 else 0.95)
			add_child(tree)
			_add_tree_trunk_collision(tree, file_name)
	# Árboles de borde para enmarcar el barrio sin invadir los caminos.
	for i in range(16):
		var angle := TAU * float(i) / 16.0
		var file_name: String = tree_files[(i + 2) % tree_files.size()]
		var scene := _load_glb("res://assets/arboles/" + file_name)
		if scene:
			var tree := scene.instantiate()
			tree.position = Vector3(cos(angle) * 52.0, 0, sin(angle) * 52.0)
			tree.add_to_group("arboles")
			tree.set_meta("grass_clearance", 2.6)
			tree.scale = Vector3.ONE * 1.15
			add_child(tree)
			_add_tree_trunk_collision(tree, file_name)


func _spawn_village() -> void:
	var village := Node3D.new()
	village.name = "Pueblo"
	village.set_script(load("res://godot/village.gd"))
	add_child(village)

## Textura de ruido repetible, generada una vez: olas (mapa normal) o espuma.
func _make_water_texture(as_normal: bool) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 7 if as_normal else 19
	noise.frequency = 0.03 if as_normal else 0.06
	var image := noise.get_seamless_image(256, 256)
	image.convert(Image.FORMAT_RGBA8)
	if as_normal:
		image.bump_map_to_normal_map(6.0)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

func _river_center_x(z: float) -> float:
	return -75.0 + 35.0 * sin(z * 0.012)

func _river_half_width(z: float) -> float:
	return 9.0 + 3.0 * sin(z * 0.03)

func _river_channel_height(x: float, z: float) -> float:
	var half_width := _river_half_width(z)
	var distance := absf(x - _river_center_x(z))
	var t := clampf((distance - half_width * 0.55) / (half_width * 0.45 + 2.5), 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	return lerpf(-2.4, 0.0, t)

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

	var water_shader := preload("res://godot/water.gdshader")
	var water_material := ShaderMaterial.new()
	water_material.shader = water_shader
	water_material.set_shader_parameter("ripples", _make_water_texture(true))
	water_material.set_shader_parameter("foam_noise", _make_water_texture(false))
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
	# El generador se inicializa diferido porque el jugador se crea después del mapa.
	var grass_field := Node3D.new()
	grass_field.name = "Pasto_Dinamico"
	grass_field.set_script(load("res://godot/grass_field.gd"))
	add_child(grass_field)
	call_deferred("_initialize_grass_field", grass_field)

func _initialize_grass_field(grass_field: Node3D) -> void:
	if is_instance_valid(grass_field) and player != null:
		grass_field.call("initialize", player)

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
	camera_pivot.position = Vector3(0.0, 1.32, 0.0)
	player.add_child(camera_pivot)

	camera_spring_arm = SpringArm3D.new()
	camera_spring_arm.name = "CameraSpringArm"
	camera_spring_arm.position = Vector3(0.68, 0.06, 0.0)
	camera_spring_arm.spring_length = 3.35
	camera_spring_arm.margin = 0.12
	camera_spring_arm.collision_mask = 1
	camera_spring_arm.rotation_degrees.x = 3.6
	player.camera_pivot = camera_pivot
	camera_pivot.add_child(camera_spring_arm)

	game_camera = Camera3D.new()
	game_camera.name = "ThirdPersonCamera"
	game_camera.position = Vector3.ZERO
	game_camera.fov = 55.0
	game_camera.h_offset = 0.28
	game_camera.v_offset = -0.10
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
			var holder := Node3D.new()
			holder.name = "AK47_ManoDerecha"
			holder.set_script(load("res://godot/weapon_follow.gd"))
			holder.set("skeleton", skeleton)
			holder.set("body", visual)
			holder.set("player", player)
			visual.add_child(holder)
			weapon.scale = Vector3.ONE
			holder.add_child(weapon)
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
		var radius := int(diameter * 0.5) - 1
		style.corner_radius_top_left = radius
		style.corner_radius_top_right = radius
		style.corner_radius_bottom_left = radius
		style.corner_radius_bottom_right = radius
		style.content_margin_left = diameter * 0.16
		style.content_margin_right = diameter * 0.16
		style.content_margin_top = diameter * 0.16
		style.content_margin_bottom = diameter * 0.16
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
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	var crosshair := Control.new()
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair)
	_anchor(crosshair, Control.PRESET_CENTER, Vector2.ZERO, Vector2(40, 40))
	crosshair.draw.connect(func():
		for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			crosshair.draw_line(Vector2(20, 20) + direction * 6.0, Vector2(20, 20) + direction * 15.0, Color(1, 1, 1, 0.9), 2.0))

	var minimap := Control.new()
	minimap.set_script(load("res://godot/minimap.gd"))
	minimap.position = Vector2(14, 14)
	minimap.size = Vector2(170, 170)
	minimap.clip_contents = true
	minimap.set("target", player)
	minimap.set("view", camera_pivot)
	root.add_child(minimap)

	# Distribución estilo battle royale: centro de cada control medido desde un borde.
	var pad := Control.new()
	joystick_pad = pad
	root.add_child(pad)
	_anchor(pad, Control.PRESET_BOTTOM_LEFT, Vector2(215, -172), Vector2(160, 160))
	pad.draw.connect(func(): _draw_joystick(pad))

	run_button_control = _hud_button(root, "run", "run.svg", 84, Control.PRESET_BOTTOM_LEFT, Vector2(215, -340))
	_hud_button(root, "fire2", "bullet.svg", 92, Control.PRESET_BOTTOM_LEFT, Vector2(78, -400))
	_hud_button(root, "fire", "bullet.svg", 128, Control.PRESET_BOTTOM_RIGHT, Vector2(-232, -182))
	_hud_button(root, "aim", "scope.svg", 84, Control.PRESET_BOTTOM_RIGHT, Vector2(-66, -326), true)
	_hud_button(root, "jump", "jump.svg", 84, Control.PRESET_BOTTOM_RIGHT, Vector2(-62, -205))
	_hud_button(root, "crouch", "crouch.svg", 84, Control.PRESET_BOTTOM_RIGHT, Vector2(-92, -84), true)
	_hud_button(root, "prone", "crawl.svg", 84, Control.PRESET_BOTTOM_RIGHT, Vector2(-222, -62), true)

	# Panel del arma (arriba a la derecha): tocarlo recarga.
	var panel := Button.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.04, 0.05, 0.07, 0.62)
	box.border_color = Color(1.0, 0.82, 0.25, 0.9)
	box.border_width_bottom = 3
	for state in ["normal", "hover", "pressed", "focus"]:
		panel.add_theme_stylebox_override(state, box)
	root.add_child(panel)
	_anchor(panel, Control.PRESET_TOP_RIGHT, Vector2(-134, 58), Vector2(240, 88))
	action_buttons["reload"] = panel
	status_label = Label.new()
	status_label.position = Vector2(14, 8)
	status_label.add_theme_font_size_override("font_size", 34)
	panel.add_child(status_label)
	weapons = Node3D.new()
	weapons.set_script(load("res://godot/shooting.gd"))
	weapons.set("player", player)
	weapons.set("camera", game_camera)
	weapons.set("holder", player.find_child("AK47_ManoDerecha", true, false))
	weapons.set("label", status_label)
	add_child(weapons)
	var caption := Label.new()
	caption.text = "AK47 · RECARGAR"
	caption.position = Vector2(14, 56)
	caption.add_theme_font_size_override("font_size", 16)
	panel.add_child(caption)

	# Casilla del arma: tocar para guardarla en la espalda o sacarla.
	var slot := Button.new()
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.toggle_mode = true
	slot.button_pressed = true
	slot.text = "AK47"
	slot.add_theme_font_size_override("font_size", 22)
	root.add_child(slot)
	_anchor(slot, Control.PRESET_CENTER_BOTTOM, Vector2(0, -88), Vector2(150, 52))
	action_buttons["weapon"] = slot

	var hp := ProgressBar.new()
	hp.show_percentage = false
	hp.value = 100.0
	hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.45)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.93, 0.94, 0.95, 0.95)
	hp.add_theme_stylebox_override("background", back)
	hp.add_theme_stylebox_override("fill", fill)
	root.add_child(hp)
	_anchor(hp, Control.PRESET_CENTER_BOTTOM, Vector2(0, -24), Vector2(330, 14))
	var hp_text := Label.new()
	hp_text.text = "HP 200/200"
	hp_text.position = Vector2(0, -24)
	hp_text.add_theme_font_size_override("font_size", 15)
	hp.add_child(hp_text)

func _anchor(control: Control, preset: int, center: Vector2, control_size: Vector2) -> void:
	control.set_anchors_preset(preset)
	control.offset_left = center.x - control_size.x * 0.5
	control.offset_top = center.y - control_size.y * 0.5
	control.offset_right = center.x + control_size.x * 0.5
	control.offset_bottom = center.y + control_size.y * 0.5

func _hud_button(root: Control, action: String, icon: String, diameter: float, preset: int, center: Vector2, toggle: bool = false) -> Button:
	var button := Button.new()
	_style_round_button(button, diameter)
	button.toggle_mode = toggle
	button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_set_action_icon(button, "res://assets/ui/" + icon, action)
	root.add_child(button)
	_anchor(button, preset, center, Vector2(diameter, diameter))
	action_buttons[action] = button
	return button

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
					"prone":
						var prone_value: bool = not player.prone_pressed
						player.prone_pressed = prone_value
						if prone_value:
							player.crouch_pressed = false
							player.run_pressed = false
						(action_buttons["prone"] as Button).button_pressed = prone_value
						(action_buttons["crouch"] as Button).button_pressed = false
					"aim":
						player.aim_pressed = not player.aim_pressed
						if player.aim_pressed:
							player.armed = true
						(action_buttons["aim"] as Button).button_pressed = player.aim_pressed
					"fire", "fire2":
						weapons.try_shoot()
					"reload":
						weapons.reload()
					"weapon":
						player.armed = not player.armed
						if not player.armed:
							player.aim_pressed = false
							(action_buttons["aim"] as Button).button_pressed = false
				return
			if joystick_pad and joystick_pad.get_global_rect().has_point(event.position):
				joystick_touch_id = touch_id
				var local_point: Vector2 = joystick_pad.get_global_transform().affine_inverse() * event.position
				joystick = _joystick_vector(local_point)
				_update_joystick_auto_run()
				joystick_pad.queue_redraw()
				return
			var viewport_size := get_viewport().get_visible_rect().size
			if event.position.x > viewport_size.x * 0.42:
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
		elif active_touch_actions.get(event.index, "") in ["fire", "fire2"]:
			camera_pivot.rotation.y -= event.relative.x * 0.006
			camera_pivot.rotation.x = clamp(camera_pivot.rotation.x - event.relative.y * 0.004, -0.65, 0.35)
		elif event.index == touch_look_id:
			var look_delta: Vector2 = event.position - last_look
			last_look = event.position
			camera_pivot.rotation.y -= look_delta.x * 0.006
			camera_pivot.rotation.x = clamp(camera_pivot.rotation.x - look_delta.y * 0.004, -0.65, 0.35)

func _update_joystick_auto_run() -> void:
	# Carrera automática al empujar el joystick casi hasta el borde superior.
	# La histéresis evita que el sprint parpadee por pequeñas variaciones del dedo.
	if joystick.y <= -0.52:
		joystick_auto_run = true
	elif joystick.y >= -0.42:
		joystick_auto_run = false
	_update_run_state()

func _update_run_state() -> void:
	if player:
		player.run_pressed = run_button_held or joystick_auto_run

func _process(delta: float) -> void:
	for cloud in get_children():
		if cloud.has_meta("cloud_speed"):
			cloud.position.x += float(cloud.get_meta("cloud_speed")) * delta
			if cloud.position.x > 115.0:
				cloud.position.x = -115.0
	if action_buttons.has("weapon"):
		(action_buttons["weapon"] as Button).button_pressed = player.armed
	# Disparo automático mientras se mantiene apretado.
	for held in active_touch_actions.values():
		if held == "fire" or held == "fire2":
			weapons.try_shoot()
			break
	if player:
		player.mobile_direction = joystick
	if game_camera and player:
		var target_fov := 55.0
		if player.aim_pressed:
			target_fov = 42.0
		elif player.run_pressed and player.mobile_direction.length() > 0.08:
			target_fov = 58.0
		game_camera.fov = lerpf(game_camera.fov, target_fov, 1.0 - exp(-delta * 6.5))
