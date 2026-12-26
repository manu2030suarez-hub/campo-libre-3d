extends CharacterBody3D

@export var walk_speed := 4.2
@export var run_speed := 5.2
@export var crouch_speed := 2.0
@export var crawl_speed := 1.15
@export var jump_velocity := 5.4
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

func _physics_process(delta: float) -> void:
	if not is_on_floor():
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
	if prone_pressed:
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

	move_and_slide()
	_update_animation(moving, not is_on_floor(), moving_backwards)
