extends Node3D
## Pueblo armado con las casas GLB originales. La colisión sale de la propia
## malla: paredes, huecos, puertas abiertas y escaleras coinciden con lo que se ve.

const HOUSE_SIZE := 15.0
# [modelo, x, z, giro en grados]. Calle central en x = 76, frentes hacia la calle.
const HOUSES := [
	[1, 65.0, -20.0, 90.0], [2, 65.0, 0.0, 90.0], [3, 65.0, 20.0, 90.0],
	[4, 87.0, -20.0, -90.0], [1, 87.0, 0.0, -90.0], [2, 87.0, 20.0, -90.0],
]

func _ready() -> void:
	var models := {}
	for data in HOUSES:
		var number: int = data[0]
		if not models.has(number):
			models[number] = _prepare(number)
		var model: Dictionary = models[number]
		if model.is_empty():
			continue
		var house := Node3D.new()
		house.name = "Casa%d" % number
		house.position = Vector3(data[1], 0.0, data[2])
		house.rotation_degrees.y = data[3]
		# El pasto no crece dentro de la casa.
		house.add_to_group("casas")
		house.set_meta("grass_clearance", HOUSE_SIZE * 0.6)

		var visual: Node3D = model.scene.instantiate()
		visual.scale = Vector3.ONE * model.scale
		visual.position = model.offset
		house.add_child(visual)

		var body := StaticBody3D.new()
		body.add_to_group("casa_cuerpo")
		body.transform = visual.transform * model.mesh_transform
		var collision := CollisionShape3D.new()
		collision.shape = model.shape
		body.add_child(collision)
		house.add_child(body)
		add_child(house)

## Carga el GLB una sola vez: escala, apoyo en el suelo y forma compartida.
func _prepare(number: int) -> Dictionary:
	var scene := load("res://assets/casas/casa%d.glb" % number) as PackedScene
	if scene == null:
		push_warning("No se pudo cargar casa%d.glb" % number)
		return {}
	var instance: Node3D = scene.instantiate()
	var mesh_node: MeshInstance3D = instance.find_children("*", "MeshInstance3D", true, false)[0]
	var mesh_transform := mesh_node.transform
	var parent := mesh_node.get_parent()
	while parent != instance:
		mesh_transform = (parent as Node3D).transform * mesh_transform
		parent = parent.get_parent()
	var box: AABB = mesh_transform * mesh_node.mesh.get_aabb()
	var factor := HOUSE_SIZE # Los modelos miden 1 unidad: escala fija.
	var shape := mesh_node.mesh.create_trimesh_shape()
	shape.backface_collision = true
	instance.free()
	var center := box.get_center()
	return {
		"scene": scene,
		"scale": factor,
		"offset": Vector3(-center.x, -box.position.y, -center.z) * factor,
		"mesh_transform": mesh_transform,
		"shape": shape,
	}