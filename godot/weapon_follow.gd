extends Node3D
## Mantiene el arma en la mano derecha sin heredar la escala 0.01 del esqueleto.
## Al disparar, aplica la animación "shoot" solo al torso y los brazos.
const SIZE := 0.45
const GRIP := Vector3(0.43, 0.21, 0.0) # Empuñadura en el modelo del AK (cañón = -X).
const UPPER := ["Spine", "Neck", "Head", "Shoulder", "Arm", "Hand"]

var skeleton: Skeleton3D
var body: Node3D
var player: CharacterBody3D
var aim_point := Vector3.ZERO
var _shoot_animation: Animation
var _time := 0.0

func _ready() -> void:
	top_level = true
	process_priority = 100 # Después de la animación.
	var found := body.find_children("*", "AnimationPlayer", true, false)
	if not found.is_empty():
		var animations: AnimationPlayer = found[0]
		if animations.has_animation("shoot"):
			_shoot_animation = animations.get_animation("shoot")

func _bone(bone_name: String) -> Vector3:
	var index := skeleton.find_bone(bone_name)
	return skeleton.global_transform * skeleton.get_bone_global_pose(index).origin

func _pose_upper_body(delta: float) -> void:
	_time = fmod(_time + delta, maxf(_shoot_animation.length, 0.01))
	for track in _shoot_animation.get_track_count():
		if _shoot_animation.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var bone_name := String(_shoot_animation.track_get_path(track).get_concatenated_subnames())
		if not UPPER.any(func(part): return bone_name.contains(part)):
			continue
		var index := skeleton.find_bone(bone_name)
		if index >= 0:
			skeleton.set_bone_pose_rotation(index, _shoot_animation.rotation_track_interpolate(track, _time))

## Arma cruzada en la espalda, siguiendo el torso.
func _carry_on_back() -> void:
	var chest := _bone("mixamorigSpine2")
	var up := (_bone("mixamorigNeck") - _bone("mixamorigSpine")).normalized()
	var right := body.global_transform.basis.x.normalized()
	var back := right.cross(up).normalized()
	var barrel := (up * 0.8 - right * 0.6).normalized()
	var x := -barrel
	var z := (back - x * back.dot(x)).normalized()
	var weapon_basis := Basis(x, z.cross(x), z).scaled(Vector3.ONE * SIZE)
	global_transform = Transform3D(weapon_basis, chest + back * 0.2 - weapon_basis * Vector3(0.0, 0.2, 0.0))

func _process(delta: float) -> void:
	if skeleton == null or body == null:
		return
	if player != null and (not player.armed or player.swimming or player.vaulting):
		_carry_on_back()
		return
	var firing: bool = player != null and player.fire_timer > 0.0
	# Agachado y arrastrándose ya tienen animaciones propias con arma.
	if firing and _shoot_animation and not player.crouch_pressed and not player.prone_pressed:
		_pose_upper_body(delta)
	var right := _bone("mixamorigRightHand").lerp(_bone("mixamorigRightHandMiddle1"), 0.7)
	var left := _bone("mixamorigLeftHand")
	var forward := -body.global_transform.basis.z.normalized()
	var barrel := (forward + Vector3.DOWN * 0.45).normalized()
	var to_left := left - right
	if firing and aim_point.distance_to(right) > 1.5:
		barrel = (aim_point - right).normalized()
	elif to_left.length() < 0.6 and to_left.length() > 0.12 and to_left.normalized().dot(forward) > 0.55:
		barrel = to_left.normalized()
	var x := -barrel
	var z := x.cross(Vector3.UP).normalized()
	var weapon_basis := Basis(x, z.cross(x), z).scaled(Vector3.ONE * SIZE)
	global_transform = Transform3D(weapon_basis, right - weapon_basis * GRIP)
