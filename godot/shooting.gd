extends Node3D
## AK47: ráfaga, cargador, recarga, sonido, fogonazo, bala visible e impacto.
const MAG_SIZE := 30
const FIRE_INTERVAL := 0.1 # 600 disparos por minuto.
const RELOAD_TIME := 2.0
const BULLET_SPEED := 160.0
const MUZZLE := Vector3(-1.07, 0.38, 0.0) # Punta del cañón en el modelo.

var player: CharacterBody3D
var camera: Camera3D
var holder: Node3D
var label: Label
var ammo := MAG_SIZE
var cooldown := 0.0
var reloading := 0.0
var _bullets: Array[Dictionary] = []
var _shot_sound: AudioStreamPlayer
var _reload_sound: AudioStreamPlayer
var _flash: MeshInstance3D
var _flash_time := 0.0
var _tracer_mesh := BoxMesh.new()
var _spark_mesh := SphereMesh.new()

func _ready() -> void:
	_shot_sound = _sound("res://assets/sounds/ak47_shot.wav", 8)
	_reload_sound = _sound("res://assets/sounds/reload.wav", 1)
	_tracer_mesh.size = Vector3(0.025, 0.025, 1.6)
	_tracer_mesh.material = _glow(Color(1.0, 0.85, 0.35))
	_spark_mesh.radius = 0.07
	_spark_mesh.height = 0.14
	_spark_mesh.radial_segments = 6
	_spark_mesh.rings = 3
	_spark_mesh.material = _glow(Color(1.0, 0.7, 0.3))
	_flash = MeshInstance3D.new()
	_flash.mesh = _spark_mesh
	_flash.visible = false
	add_child(_flash)

func _sound(path: String, voices: int) -> AudioStreamPlayer:
	var audio := AudioStreamPlayer.new()
	audio.stream = load(path)
	audio.max_polyphony = voices
	add_child(audio)
	return audio

func _glow(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material

func reload() -> void:
	if reloading > 0.0 or ammo >= MAG_SIZE:
		return
	reloading = RELOAD_TIME
	_reload_sound.play()

func try_shoot() -> void:
	if player.swimming or player.vaulting:
		return
	if not player.armed:
		player.armed = true # Primero la saca de la espalda.
		cooldown = 0.25
		return
	if cooldown > 0.0 or reloading > 0.0:
		return
	if ammo <= 0:
		reload()
		return
	cooldown = FIRE_INTERVAL
	ammo -= 1
	# La bala va adonde apunta la mira (centro de la pantalla), con un poco de dispersión.
	var center := camera.get_viewport().get_visible_rect().size * 0.5
	var spread := 2.0 if player.aim_pressed else 7.0
	center += Vector2(randf_range(-spread, spread), randf_range(-spread, spread))
	var origin := camera.project_ray_origin(center)
	var finish := origin + camera.project_ray_normal(center) * 150.0
	var query := PhysicsRayQueryParameters3D.create(origin, finish)
	query.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var target: Vector3 = hit.get("position", finish)
	player.fire_timer = 0.3
	holder.set("aim_point", target)
	_shot_sound.pitch_scale = randf_range(0.95, 1.05)
	_shot_sound.play()
	_bullets.append({"target": target, "hit": not hit.is_empty(), "node": null})
	if ammo == 0:
		reload()

func _muzzle() -> Vector3:
	var weapon: Node3D = holder.get_child(0)
	return weapon.global_transform * MUZZLE

func _process(delta: float) -> void:
	cooldown = maxf(0.0, cooldown - delta)
	if reloading > 0.0:
		reloading -= delta
		if reloading <= 0.0:
			ammo = MAG_SIZE
	_flash_time -= delta
	_flash.visible = _flash_time > 0.0
	if _flash.visible:
		_flash.global_position = _muzzle()
	for i in range(_bullets.size() - 1, -1, -1):
		var bullet: Dictionary = _bullets[i]
		var node: MeshInstance3D = bullet["node"]
		var target: Vector3 = bullet["target"]
		if node == null:
			# Se crea un cuadro después, cuando el arma ya está apuntando.
			node = MeshInstance3D.new()
			node.mesh = _tracer_mesh
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(node)
			node.global_position = _muzzle()
			if node.global_position.distance_to(target) > 0.1:
				node.look_at(target)
			bullet["node"] = node
			_flash_time = 0.04
			continue
		var step := BULLET_SPEED * delta
		if node.global_position.distance_to(target) <= step:
			if bullet["hit"]:
				_impact(target)
			node.queue_free()
			_bullets.remove_at(i)
		else:
			node.global_position = node.global_position.move_toward(target, step)
	if label:
		label.text = "RECARGANDO…" if reloading > 0.0 else "%d / ∞" % ammo

func _impact(at: Vector3) -> void:
	var spark := MeshInstance3D.new()
	spark.mesh = _spark_mesh
	add_child(spark)
	spark.global_position = at
	var tween := spark.create_tween()
	tween.tween_property(spark, "scale", Vector3.ONE * 0.1, 0.25)
	tween.tween_callback(spark.queue_free)
