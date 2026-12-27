extends CharacterBody3D

@export var walk_speed := 4.2
@export var run_speed := 5.2
@export var crouch_speed := 2.0
@export var crawl_speed := 1.15
@export var jump_velocity := 5.4
const MAX_STEP := 0.85
var fall_gravity_multiplier := 1.55
var terminal_fall_speed := 24.0

var mobile_direction := Vector2.ZERO
var jump_requested := false
var run_pressed := false
var crouch_pressed := false
var prone_pressed := false
var aim_pressed := false
var gravity := 12.0
var animation_player: AnimationPlayer
var current_animation := ""
var visual_root: Node3D
var camera_pivot: Node3D
var fire_timer := 0.0 # Mayor que 0 mientras se dispara.
var armed := true # false: el arma va en la espalda.
var swimming := false
var vaulting := false
var _vault_t := 0.0
var _vault_from := Vector3.ZERO
var _vault_to := Vector3.ZERO
var _vault_lift := 0.0
const VAULT_TIME := 1.1
const SWIM_HEIGHT := -1.34 # Altura de los pies al flotar.

func _ready() -> void:
	# The GLB visual is attached immediately after this CharacterBody enters
	# the tree. Defer discovery so the imported AnimationPlayer already exists.
	call_deferred("_refresh_animation_player")

func _refresh_animation_player() -> void:
	animation_player = null
	_find_animation_player(self)
	if animation_player:
		if not animation_player.animation_finished.is_connected(_on_animation_finished):
			animation_player.animation_finished.connect(_on_animation_finished)
		_play(["idle"], true)
	else:
		push_warning("No se encontró AnimationPlayer dentro del personaje GLB.")

func _find_animation_player(node: Node) -> void:
	if node is AnimationPlayer and animation_player == null:
		animation_player = node as AnimationPlayer
		return
	for child in node.get_children():
		_find_animation_player(child)

func _find_animation(names: Array[String]) -> String:
	if animation_player == null:
		return ""
	var available := animation_player.get_animation_list()
	for wanted in names:
		for candidate in available:
			if candidate.to_lower() == wanted.to_lower():
				return candidate
	for wanted in names:
		for candidate in available:
			if candidate.to_lower().ends_with("/" + wanted.to_lower()):
				return candidate
	return ""

func _play(names: Array[String], looping := true, playback_speed := 1.0) -> void:
	if animation_player == null:
		return
	var chosen := _find_animation(names)
	if chosen.is_empty():
		return
	if chosen == current_animation and animation_player.is_playing():
		animation_player.speed_scale = playback_speed
		return
	var anim := animation_player.get_animation(chosen)
	if anim:
		anim.loop_mode = Animation.LOOP_LINEAR if looping else Animation.LOOP_NONE
	current_animation = chosen
	animation_player.speed_scale = playback_speed
	animation_player.play(chosen, 0.18)

func play_action(animation_names: Array[String]) -> void:
	_play(animation_names, false, 1.0)

func _on_animation_finished(animation_name: StringName) -> void:
	if String(animation_name) == current_animation:
		current_animation = ""

func _update_animation(moving: bool, airborne: bool, moving_backwards: bool) -> void:
	if airborne:
		_play(["jump"], false, 1.0)
	elif prone_pressed:
		if aim_pressed:
			if moving:
				_play(["crawl_gun_backward", "crawl_backward_gun", "arrastrar_con_arma"], true, 0.9)
			else:
				_play(["crawl_gun_forward", "crawl_forward_gun", "arrastrar_con_arma", "arrastrar"], true, 0.0)
		elif moving:
			_play(["crawl_backward", "arrastrar_atras"] if moving_backwards else ["crawl_forward", "arrastrar", "crawl"], true, 0.85)
		else:
			_play(["crawl_forward", "arrastrar", "crawl", "prone_idle"], true, 0.0)
	elif crouch_pressed:
		if aim_pressed:
			if moving and moving_backwards:
				_play(["crouch_gun_back"], true, 0.9)
			elif moving:
				_play(["crouch_gun_walk"], true, 0.9)
			else:
				_play(["crouch_gun_idle"], true, 1.0)
		elif moving:
			_play(["crouch_walk"], true, 0.9)
		else:
			_play(["crouch_idle"], true, 1.0)
	elif run_pressed and moving:
		_play(["run"], true, 1.0)
	elif aim_pressed:
		# The source avatar has an aim pose, but no standing aim-walk clip.
		_play(["aim"], true, 0.0)
	elif moving:
		_play(["walk"], true, 1.0)
	else:
		_play(["idle"], true, 1.0)

## Busca un hueco abierto delante: algo bajo (alféizar) con paso libre encima.
func try_vault() -> bool:
	if visual_root == null or prone_pressed or swimming:
		return false
	var direction := -visual_root.global_transform.basis.z
	direction.y = 0.0
	direction = direction.normalized()
	var space := get_world_3d().direct_space_state
	var side := direction.cross(Vector3.UP) * 0.25
	var sill := -1.0
	var distance := 0.0
	for height in [0.45, 0.65, 0.85, 1.05, 1.25, 1.45, 1.65, 1.85]:
		var from: Vector3 = global_position + Vector3.UP * float(height)
		var hit := _ray(space, from, from + direction * 1.3)
		if not hit.is_empty() and (hit.collider as Node).is_in_group("casa_cuerpo"):
			sill = height
			distance = from.distance_to(hit.position)
	if sill < 0.0:
		return false
	# Si está tapada o trancada, algo corta estos rayos y no se salta.
	for height in [sill + 0.3, sill + 0.7]:
		for offset in [-side, Vector3.ZERO, side]:
			var from: Vector3 = global_position + Vector3.UP * height + offset
			if not _ray(space, from, from + direction * (distance + 1.0)).is_empty():
				return false
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.5
	for beyond in [0.8, 1.1, 1.4]:
		var point: Vector3 = global_position + direction * (distance + beyond)
		var floor_hit := _ray(space, point + Vector3.UP * (sill + 0.3), point + Vector3.DOWN * 8.0)
		if floor_hit.is_empty():
			continue
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape
		query.transform = Transform3D(Basis(), floor_hit.position + Vector3.UP * 0.85)
		query.exclude = [get_rid()]
		if space.intersect_shape(query, 1).is_empty():
			vaulting = true
			_vault_t = 0.0
			_vault_from = global_position
			_vault_to = floor_hit.position + Vector3.UP * 0.02
			_vault_lift = maxf(0.0, sill - 0.6)
			crouch_pressed = false
			velocity = Vector3.ZERO
			current_animation = ""
			var length := 1.8
			var clip := _find_animation(["vault"])
			if not clip.is_empty():
				length = animation_player.get_animation(clip).length
			_play(["vault"], false, length / VAULT_TIME)
			return true
	return false

func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [get_rid()]
	return space.intersect_ray(query)

func _update_vault(delta: float) -> void:
	var arm := camera_pivot.get_child(0) as SpringArm3D
	arm.collision_mask = 0 # La cámara acompaña el salto sin chocar con la pared.
	_vault_t = minf(1.0, _vault_t + delta / VAULT_TIME)
	var eased := smoothstep(0.1, 0.9, _vault_t)
	var next := _vault_from.lerp(_vault_to, eased)
	next.y += sin(_vault_t * PI) * _vault_lift
	global_position = next
	if _vault_t >= 1.0:
		vaulting = false
		current_animation = ""
		arm.collision_mask = 1

func _update_water() -> void:
	var map := get_parent()
	var p := global_position
	var in_river: bool = map.has_method("_river_center_x") and absf(p.z) < 130.0 \
		and absf(p.x - map._river_center_x(p.z)) < map._river_half_width(p.z)
	swimming = in_river and map._river_channel_height(p.x, p.z) < -1.35 and p.y < (-0.7 if swimming else -1.0)
	if visual_root:
		visual_root.position.y = move_toward(visual_root.position.y, 0.8 if swimming else 0.0, 0.08)
	if camera_pivot:
		camera_pivot.position.y = move_toward(camera_pivot.position.y, 2.1 if swimming else 1.32, 0.04)

## Sube escalones bajos caminando, sin tener que saltar.
func _step_up(delta: float) -> void:
	var motion := Vector3(velocity.x, 0.0, velocity.z) * delta
	if not is_on_floor() or velocity.y > 0.0 or motion.length() < 0.001:
		return
	if not test_move(global_transform, motion):
		return # No hay nada delante.
	var hit := KinematicCollision3D.new()
	var up := Vector3.UP * MAX_STEP
	if test_move(global_transform, up, hit):
		up = hit.get_travel() # Sube solo lo que permita la altura libre.
	if up.y < 0.1:
		return
	var forward := motion.normalized() * maxf(motion.length(), 0.45)
	var raised := global_transform.translated(up)
	if test_move(raised, forward):
		return # Es una pared, no un escalón.
	if not test_move(raised.translated(forward), -up, hit):
		return
	var rise: float = up.y + hit.get_travel().y
	if rise > 0.02 and hit.get_normal().y > 0.3:
		global_position.y += rise + 0.02

func _physics_process(delta: float) -> void:
	if vaulting:
		jump_requested = false
		_update_vault(delta)
		return
	_update_water()
	if jump_requested and not swimming and is_on_floor() and try_vault():
		jump_requested = false
		return
	if swimming:
		velocity.y = clampf((SWIM_HEIGHT - global_position.y) * 4.0, -3.0, 2.0)
		jump_requested = false
		crouch_pressed = false
		prone_pressed = false
	elif not is_on_floor():
		var gravity_scale: float = 1.0 if velocity.y > 0.0 else fall_gravity_multiplier
		velocity.y = maxf(velocity.y - gravity * gravity_scale * delta, -terminal_fall_speed)
	elif jump_requested and not prone_pressed:
		velocity.y = jump_velocity
		crouch_pressed = false
		prone_pressed = false

	jump_requested = false
	var input_dir := mobile_direction
	if input_dir.length() < 0.05:
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var moving := input_dir.length() > 0.08
	var moving_backwards := input_dir.y > 0.15
	var direction := Vector3.ZERO
	if camera_pivot:
		var camera_right: Vector3 = camera_pivot.global_transform.basis.x
		var camera_forward: Vector3 = -camera_pivot.global_transform.basis.z
		camera_right.y = 0.0
		camera_forward.y = 0.0
		direction = (camera_right.normalized() * input_dir.x + camera_forward.normalized() * -input_dir.y).normalized()
	else:
		direction = (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	if moving and visual_root:
		var local_direction: Vector3 = global_transform.basis.inverse() * direction
		visual_root.rotation.y = atan2(-local_direction.x, -local_direction.z)
	fire_timer = maxf(0.0, fire_timer - delta)
	if fire_timer > 0.0 and visual_root and camera_pivot:
		visual_root.rotation.y = camera_pivot.rotation.y # Mira hacia donde dispara.
	var speed := walk_speed
	if swimming:
		speed = 2.4
	elif prone_pressed:
		speed = crawl_speed
	elif crouch_pressed:
		speed = crouch_speed
	elif run_pressed or Input.is_key_pressed(KEY_SHIFT):
		speed = run_speed

	if direction != Vector3.ZERO:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, speed * 7.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, speed * 7.0 * delta)

	_step_up(delta)
	move_and_slide()
	if swimming:
		# El modelo no trae animación de nado: se usa la de arrastrarse.
		_play(["crawl_forward"], true, 1.1 if moving else 0.35)
	else:
		_update_animation(moving, not is_on_floor(), moving_backwards)
