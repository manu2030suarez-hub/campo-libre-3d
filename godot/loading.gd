extends CanvasLayer
## Pantalla de carga: precarga los modelos en segundo plano y luego arma el mapa.

const ASSETS := [
	"res://assets/personajes/criminal.glb", "res://assets/armas/Ak47/ak47.glb",
	"res://assets/casas/casa1.glb", "res://assets/casas/casa2.glb",
	"res://assets/casas/casa3.glb", "res://assets/casas/casa4.glb",
	"res://assets/arboles/arbol.glb", "res://assets/arboles/sauce.glb",
	"res://assets/arboles/pino.glb", "res://assets/arboles/palmera.glb",
	"res://assets/arboles/abanico.glb",
]
const TIPS := [
	"Agachate para moverte con más cuidado.",
	"Recargá antes de entrar al pueblo.",
	"Las escaleras se suben caminando.",
]

var bar: ProgressBar
var percent: Label
var screen: Control
var shown := 0.0
var building := false
var loaded: Array[Resource] = [] # Mantiene los modelos en memoria hasta armar el mapa.

func _ready() -> void:
	screen = Control.new()
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(screen)
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0.05, 0.10, 0.20))
	gradient.set_color(1, Color(0.55, 0.27, 0.10))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_to = Vector2(0, 1)
	var background := TextureRect.new()
	background.texture = texture
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.add_child(background)

	_label("CAMPO LIBRE 3D", 72, 0.30, Color(1.0, 0.82, 0.25))
	_label(TIPS[randi() % TIPS.size()], 24, 0.70, Color(0.92, 0.92, 0.92))
	percent = _label("CARGANDO 0 %", 26, 0.76, Color.WHITE)

	bar = ProgressBar.new()
	bar.show_percentage = false
	bar.anchor_left = 0.12
	bar.anchor_right = 0.88
	bar.anchor_top = 0.85
	bar.anchor_bottom = 0.85
	bar.offset_bottom = 22
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.55)
	back.set_corner_radius_all(11)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(1.0, 0.72, 0.08)
	fill.set_corner_radius_all(11)
	bar.add_theme_stylebox_override("background", back)
	bar.add_theme_stylebox_override("fill", fill)
	screen.add_child(bar)

	for path in ASSETS:
		ResourceLoader.load_threaded_request(path)

func _label(text: String, size: int, height: float, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.anchor_right = 1.0
	label.anchor_top = height
	label.anchor_bottom = height
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	screen.add_child(label)
	return label

func _process(delta: float) -> void:
	if building:
		return
	var total := 0.0
	var pending := false
	for path in ASSETS:
		var progress := []
		var status := ResourceLoader.load_threaded_get_status(path, progress)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			pending = true
			total += progress[0]
		else:
			total += 1.0
	# Los modelos son el 90 %; el 10 % restante es armar el mapa.
	shown = move_toward(shown, total / ASSETS.size() * 90.0, delta * 90.0)
	bar.value = shown
	percent.text = "CARGANDO %d %%" % int(shown)
	if not pending and shown >= 89.9:
		building = true
		_build_map()

func _build_map() -> void:
	percent.text = "PREPARANDO EL MAPA..."
	for path in ASSETS:
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_LOADED:
			loaded.append(ResourceLoader.load_threaded_get(path))
	await get_tree().process_frame
	await get_tree().process_frame
	var main: Node = load("res://godot/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	bar.value = 100
	percent.text = "CARGANDO 100 %"
	await get_tree().create_timer(0.4).timeout
	var tween := create_tween()
	tween.tween_property(screen, "modulate:a", 0.0, 0.35)
	await tween.finished
	queue_free()