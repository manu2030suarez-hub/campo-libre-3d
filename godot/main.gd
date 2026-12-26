extends Node3D

const PLAYER_SCRIPT = preload("res://godot/player.gd")
const CHARACTER_PATHS = [
	"res://assets/personajes/criminal.glb",
	"res://assets/personajes/chica.glb",
	"res://assets/personajes/saku.glb"
]

var player: CharacterBody3D
var camera_pivot: Node3D
var joystick := Vector2.ZERO
var touch_look_id := -1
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
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.10, 0.37, 0.68)
	sky_mat.sky_horizon_color = Color(0.78, 0.84, 0.86)
	sky_mat.ground_bottom_color = Color(0.20, 0.27, 0.18)
	sky_mat.ground_horizon_color = Color(0.48, 0.58, 0.48)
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
	var cloud_mat := StandardMaterial3D.new()
	cloud_mat.albedo_color = Color(0.96, 0.98, 1.0, 0.94)
	cloud_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cloud_mat.roughness = 1.0
	for i in range(18):
		var cloud := Node3D.new()
		for j in range(5):
			var puff := MeshInstance3D.new()
			var sphere := SphereMesh.new()
			sphere.radius = 3.8 + float((i + j) % 4) * 1.15
			sphere.height = sphere.radius * 0.9
			puff.mesh = sphere
			puff.material_override = cloud_mat
			puff.position = Vector3(float(j - 2) * 3.6, float(j % 2) * 0.8, sin(float(j)) * 2.0)
			puff.scale.y = 0.48
			cloud.add_child(puff)
		cloud.position = Vector3(float((i * 37) % 180) - 90.0, 42.0 + float(i % 5) * 4.0, float((i * 53) % 180) - 90.0)
		cloud.set_meta("cloud_speed", 0.7 + float(i % 4) * 0.18)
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
	var loaded_character: PackedScene
	for path in CHARACTER_PATHS:
		if ResourceLoader.exists(path):
			loaded_character = load(path) as PackedScene
			if loaded_character:
				break
	if loaded_character:
		var model := loaded_character.instantiate()
		model.scale = Vector3.ONE
		visual.add_child(model)
	else:
		_add_placeholder_player(visual)

	var weapon_scene := _load_glb("res://assets/armas/Ak47/ak47.glb")
	if weapon_scene:
		var weapon := weapon_scene.instantiate()
		weapon.name = "AK47"
		weapon.position = Vector3(0.42, 1.05, -0.28)
		weapon.rotation_degrees = Vector3(0, 90, 0)
		weapon.scale = Vector3.ONE * 0.45
		visual.add_child(weapon)

	camera_pivot = Node3D.new()
	camera_pivot.position = Vector3(0, 1.5, 0)
	player.add_child(camera_pivot)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 1.0, 5.0)
	camera.rotation_degrees.x = -10
	camera.current = true
	camera_pivot.add_child(camera)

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
	pad.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	pad.position = Vector2(24, -184)
	pad.custom_minimum_size = Vector2(160, 160)
	pad.size = Vector2(160, 160)
	pad.gui_input.connect(_on_joystick_input)
	root.add_child(pad)
	pad.draw.connect(func(): _draw_joystick(pad))

	var jump_button := Button.new()
	jump_button.text = "SALTAR"
	jump_button.size = Vector2(104, 64)
	jump_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	jump_button.position = Vector2(-132, -92)
	jump_button.pressed.connect(func(): player.jump_requested = true)
	root.add_child(jump_button)

	var run_button := Button.new()
	run_button.text = "CORRER"
	run_button.size = Vector2(104, 58)
	run_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	run_button.position = Vector2(-132, -166)
	run_button.button_down.connect(func(): player.run_pressed = true)
	run_button.button_up.connect(func(): player.run_pressed = false)
	root.add_child(run_button)

	var crouch_button := Button.new()
	crouch_button.text = "AGACHAR"
	crouch_button.size = Vector2(104, 54)
	crouch_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	crouch_button.position = Vector2(-252, -92)
	crouch_button.toggle_mode = true
	crouch_button.toggled.connect(func(value: bool):
		player.crouch_pressed = value
		if value: player.prone_pressed = false
	)
	root.add_child(crouch_button)

	var prone_button := Button.new()
	prone_button.text = "ARRASTRAR"
	prone_button.size = Vector2(104, 54)
	prone_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	prone_button.position = Vector2(-252, -156)
	prone_button.toggle_mode = true
	prone_button.toggled.connect(func(value: bool):
		player.prone_pressed = value
		if value: player.crouch_pressed = false
	)
	root.add_child(prone_button)

	var aim_button := Button.new()
	aim_button.text = "APUNTAR"
	aim_button.size = Vector2(104, 54)
	aim_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	aim_button.position = Vector2(-252, -220)
	aim_button.toggle_mode = true
	aim_button.toggled.connect(func(value: bool): player.aim_pressed = value)
	root.add_child(aim_button)

	var fire_button := Button.new()
	fire_button.text = "DISPARAR"
	fire_button.size = Vector2(116, 68)
	fire_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	fire_button.position = Vector2(-132, -246)
	fire_button.pressed.connect(_shoot)
	root.add_child(fire_button)

func _draw_joystick(pad: Control) -> void:
	pad.draw_circle(Vector2(80, 80), 68, Color(1, 1, 1, 0.18))
	pad.draw_arc(Vector2(80, 80), 68, 0, TAU, 48, Color(1, 1, 1, 0.55), 3)
	pad.draw_circle(Vector2(80, 80) + joystick * 42.0, 27, Color(1, 1, 1, 0.65))

func _on_joystick_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			joystick = _joystick_vector(event.position)
		else:
			joystick = Vector2.ZERO
	elif event is InputEventScreenDrag:
		joystick = _joystick_vector(event.position)
	elif event is InputEventMouseButton:
		joystick = _joystick_vector(event.position) if event.pressed else Vector2.ZERO
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		joystick = _joystick_vector(event.position)

func _joystick_vector(point: Vector2) -> Vector2:
	var center := Vector2(80, 80)
	return ((point - center) / 58.0).limit_length(1.0)

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and event.position.x > get_viewport().get_visible_rect().size.x * 0.42:
			touch_look_id = event.index
			last_look = event.position
		elif not event.pressed and event.index == touch_look_id:
			touch_look_id = -1
	elif event is InputEventScreenDrag and event.index == touch_look_id:
		var look_delta: Vector2 = event.position - last_look
		last_look = event.position
		player.rotate_y(-look_delta.x * 0.006)
		camera_pivot.rotation.x = clamp(camera_pivot.rotation.x - look_delta.y * 0.004, -0.65, 0.35)

func _shoot() -> void:
	if shot_cooldown > 0.0 or ammo <= 0 or not camera_pivot:
		return
	shot_cooldown = 0.12
	ammo -= 1
	var camera := camera_pivot.get_child(0) as Camera3D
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
		if status_label:
			status_label.text = "CAMPO LIBRE 3D · MUNICIÓN: %d/30" % ammo
