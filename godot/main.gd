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
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(260, 260)
	mesh.mesh = plane
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color(0.22, 0.36, 0.16)
	grass.roughness = 1.0
	mesh.material_override = grass
	ground.add_child(mesh)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(260, 0.5, 260)
	collision.shape = shape
	collision.position.y = -0.25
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
	var tree_files := [
		"arbol.glb", "palmera.glb", "pino.glb", "sauce.glb", "abanico.glb"
	]
	for i in range(30):
		var file_name: String = tree_files[i % tree_files.size()]
		var path := "res://assets/arboles/" + file_name
		var tree_scene := _load_glb(path)
		if tree_scene:
			var tree := tree_scene.instantiate()
			var angle := TAU * float(i) / 30.0
			var radius := 17.0 + float(i % 4) * 5.0
			tree.position = Vector3(cos(angle) * radius, 0, sin(angle) * radius)
			tree.scale = Vector3.ONE * (0.85 + float(i % 3) * 0.15)
			add_child(tree)
			_add_tree_trunk_collision(tree, file_name)

	for i in range(4):
		var house_path := "res://assets/casas/casa" + str(i + 1) + ".glb"
		var house_scene := _load_glb(house_path)
		if house_scene:
			var house := house_scene.instantiate()
			var angle := TAU * float(i) / 4.0 + 0.45
			house.position = Vector3(cos(angle) * 34.0, 0, sin(angle) * 34.0)
			house.rotation.y = -angle + PI
			house.scale = Vector3.ONE
			add_child(house)

	for i in range(4):
		var wall_path := "res://assets/gloo/gloo_wall.glb" if i % 2 == 0 else "res://assets/gloo/cobra_gloo_wall.glb"
		var wall_scene := _load_glb(wall_path)
		if wall_scene:
			var wall := wall_scene.instantiate()
			var angle := TAU * float(i) / 4.0 + 0.7
			wall.position = Vector3(cos(angle) * 11.0, 0, sin(angle) * 11.0)
			wall.rotation.y = -angle
			wall.scale = Vector3.ONE
			add_child(wall)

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
	action_buttons["jump"] = jump_button

	run_button_control = Button.new()
	run_button_control.text = "CORRER"
	run_button_control.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	run_button_control.position = Vector2(-188, -214)
	_style_round_button(run_button_control, 76, 11)
	run_button_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(run_button_control)
	action_buttons["run"] = run_button_control

	var crouch_button := Button.new()
	crouch_button.text = "AGACHAR"
	crouch_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	crouch_button.position = Vector2(-278, -214)
	_style_round_button(crouch_button, 76, 10)
	crouch_button.toggle_mode = true
	crouch_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crouch_button)
	action_buttons["crouch"] = crouch_button

	var prone_button := Button.new()
	prone_button.text = "ARRAST."
	prone_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	prone_button.position = Vector2(-278, -126)
	_style_round_button(prone_button, 76, 10)
	prone_button.toggle_mode = true
	prone_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(prone_button)
	action_buttons["prone"] = prone_button

	var aim_button := Button.new()
	aim_button.text = "APUNTAR"
	aim_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	aim_button.position = Vector2(-188, -126)
	_style_round_button(aim_button, 76, 10)
	aim_button.toggle_mode = true
	aim_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(aim_button)
	action_buttons["aim"] = aim_button

	var fire_button := Button.new()
	fire_button.text = "DISPARAR"
	fire_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	fire_button.position = Vector2(-128, -126)
	_style_round_button(fire_button, 112, 12)
	fire_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(fire_button)
	action_buttons["fire"] = fire_button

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
						player.run_pressed = true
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
						(action_buttons["prone"] as Button).button_pressed = prone_value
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
					var another_run_touch := false
					for held_action in active_touch_actions.values():
						if held_action == "run":
							another_run_touch = true
					player.run_pressed = another_run_touch
			if released_id == joystick_touch_id:
				joystick_touch_id = -1
				joystick = Vector2.ZERO
			if released_id == touch_look_id:
				touch_look_id = -1
	elif event is InputEventScreenDrag:
		if event.index == joystick_touch_id and joystick_pad:
			var local_point: Vector2 = joystick_pad.get_global_transform().affine_inverse() * event.position
			joystick = _joystick_vector(local_point)
		elif event.index == touch_look_id:
			var look_delta: Vector2 = event.position - last_look
			last_look = event.position
			player.rotate_y(-look_delta.x * 0.006)
			camera_pivot.rotation.x = clamp(camera_pivot.rotation.x - look_delta.y * 0.004, -0.65, 0.35)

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
