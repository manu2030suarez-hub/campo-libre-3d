extends CharacterBody3D

@export var walk_speed := 4.2
@export var run_speed := 6.8
@export var crouch_speed := 2.0
@export var crawl_speed := 1.15
@export var jump_velocity := 5.0
var mobile_direction := Vector2.ZERO
var jump_requested := false
var run_pressed := false
var crouch_pressed := false
var prone_pressed := false
var aim_pressed := false
var gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity"))
var animation_player: AnimationPlayer
var current_animation := ""

func _ready() -> void:
	_find_animation_player(self)

func _find_animation_player(node: Node) -> void:
	if node is AnimationPlayer and animation_player == null:
		animation_player = node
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
			if candidate.to_lower().contains(wanted.to_lower()):
				return candidate
	return ""

func _play(names: Array[String], looping := true) -> void:
	if animation_player == null:
		return
	var chosen := _find_animation(names)
	if chosen.is_empty() or chosen == current_animation:
		return
	current_animation = chosen
	animation_player.play(chosen)
	animation_player.speed_scale = 1.0
	var anim := animation_player.get_animation(chosen)
	if anim and not looping:
		animation_player.play(chosen)
		animation_player.animation_finished.connect(_on_animation_finished, CONNECT_ONE_SHOT)

func _on_animation_finished(_name: StringName) -> void:
	current_animation = ""

func _update_animation(moving: bool, airborne: bool) -> void:
	if airborne:
		_play(["jump", "fall", "air", "run"], false)
	elif prone_pressed:
		if aim_pressed:
			_play(["crawl_gun_idle", "crawl_gun_forward", "prone_aim", "crawl_gun"], true)
		elif moving:
			_play(["crawl_forward", "crawl"], true)
		else:
			_play(["crawl_forward", "crawl"], true)
	elif crouch_pressed:
		if aim_pressed:
			if moving:
				_play(["crouch_gun_walk", "crouch_gun_back"], true)
			else:
				_play(["crouch_gun_idle", "crouch_gun_walk"], true)
		elif moving:
			_play(["crouch_walk", "crouch_idle"], true)
		else:
			_play(["crouch_idle", "crouch_walk"], true)
	elif run_pressed and moving:
		_play(["run"], true)
	elif moving and aim_pressed:
		_play(["aim_walk", "walk_aim", "walk"], true)
	elif moving:
		_play(["walk", "run"], true)
	else:
		_play(["idle"], true)

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	elif jump_requested and not prone_pressed:
		velocity.y = jump_velocity
		crouch_pressed = false
		prone_pressed = false
	jump_requested = false

	var input_dir := mobile_direction
	if input_dir.length() < 0.05:
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var moving := input_dir.length() > 0.08
	var direction := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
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
		velocity.x = move_toward(velocity.x, 0, speed * 7.0 * delta)
		velocity.z = move_toward(velocity.z, 0, speed * 7.0 * delta)
	_update_animation(moving, not is_on_floor())
	move_and_slide()
