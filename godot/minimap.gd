extends Control
## Minimapa simple: río, árboles y jugador. El norte queda arriba.
const RANGE := 60.0
var target: Node3D
var view: Node3D
var _elapsed := 0.0

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= 0.1:
		_elapsed = 0.0
		queue_redraw()

func _draw() -> void:
	var half := size * 0.5
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.22, 0.29, 0.20, 0.85))
	if target == null:
		return
	var center := Vector2(target.global_position.x, target.global_position.z)
	var k := half.x / RANGE
	var river := PackedVector2Array()
	for i in range(-130, 131, 5):
		river.append(half + (Vector2(-75.0 + 35.0 * sin(i * 0.012), i) - center) * k)
	draw_polyline(river, Color(0.45, 0.62, 0.72), 18.0 * k)
	for tree in get_tree().get_nodes_in_group("arboles"):
		var p: Vector2 = half + (Vector2(tree.global_position.x, tree.global_position.z) - center) * k
		if Rect2(Vector2.ZERO, size).grow(-3.0).has_point(p):
			draw_circle(p, 2.5, Color(0.08, 0.16, 0.08))
	var angle := -view.global_rotation.y if view else 0.0
	var arrow := PackedVector2Array([Vector2(0, -9), Vector2(6, 7), Vector2(0, 3), Vector2(-6, 7)])
	for i in arrow.size():
		arrow[i] = half + arrow[i].rotated(angle)
	draw_colored_polygon(arrow, Color(0.3, 0.95, 0.9))
	draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.45), false, 2.0)
