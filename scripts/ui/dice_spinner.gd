class_name DiceSpinner
extends Control
## Pixelated 3D die. It hovers in place; click and drag to spin it, release to let it coast.
##
## The cube is rendered into a tiny SubViewport and scaled up with nearest-neighbor
## filtering, so edges and shading stay chunky and pixelated.

const BG_COLOR := Color8(66, 147, 147)
const RENDER_PX := 112
const FACE_PX := 16

const DRAG_SENSITIVITY := 0.014
const SPIN_DAMPING := 2.2
const MAX_SPIN := 28.0

@export var show_background: bool = true
@export var display_size: float = 480.0

var _view: TextureRect
var _viewport: SubViewport
var _pivot: Node3D
var _die: Node3D
var _shadow: TextureRect

var _t: float = 0.0
var _lift: float = 0.0
var _dragging: bool = false
var _pending: Vector2 = Vector2.ZERO
var _spin_vel: Vector2 = Vector2.ZERO


func _ready() -> void:
	if show_background:
		var bg := ColorRect.new()
		bg.color = BG_COLOR
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)
	_build_shadow()
	_build_viewport()
	_build_view()
	resized.connect(_layout)
	_layout()


func _build_shadow() -> void:
	var w := 28
	var h := 7
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in h:
		for x in w:
			var nx: float = (float(x) + 0.5) / float(w) * 2.0 - 1.0
			var ny: float = (float(y) + 0.5) / float(h) * 2.0 - 1.0
			if nx * nx + ny * ny <= 1.0:
				img.set_pixel(x, y, Color(0.04, 0.2, 0.22, 0.55))
	_shadow = TextureRect.new()
	_shadow.texture = ImageTexture.create_from_image(img)
	_shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shadow.stretch_mode = TextureRect.STRETCH_SCALE
	_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_shadow)


func _build_viewport() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(RENDER_PX, RENDER_PX)
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.82)
	env.ambient_light_energy = 0.8

	var cam := Camera3D.new()
	cam.fov = 35.0
	cam.environment = env
	cam.position = Vector3(0, 0, 4.0)
	_viewport.add_child(cam)
	cam.current = true

	var light := DirectionalLight3D.new()
	light.light_energy = 1.0
	_viewport.add_child(light)
	light.look_at_from_position(Vector3(-2.0, 3.0, 4.0), Vector3.ZERO)

	_pivot = Node3D.new()
	_viewport.add_child(_pivot)
	_die = Node3D.new()
	_die.basis = Basis.from_euler(Vector3(deg_to_rad(-24.0), deg_to_rad(34.0), 0.0))
	_pivot.add_child(_die)
	_build_cube(_die)


func _build_cube(parent: Node3D) -> void:
	# Opposite faces add up to 7.
	var faces: Array = [
		[1, Vector3(0, 0, 1), Vector3.UP],
		[6, Vector3(0, 0, -1), Vector3.UP],
		[2, Vector3(1, 0, 0), Vector3.UP],
		[5, Vector3(-1, 0, 0), Vector3.UP],
		[3, Vector3(0, 1, 0), Vector3(0, 0, -1)],
		[4, Vector3(0, -1, 0), Vector3(0, 0, 1)],
	]
	for f in faces:
		var value: int = f[0]
		var normal: Vector3 = f[1]
		var up: Vector3 = f[2]
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = _make_face_texture(value)
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		mat.roughness = 1.0
		mat.metallic_specular = 0.0
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		quad.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.transform = Transform3D(Basis.looking_at(-normal, up), normal * 0.5)
		parent.add_child(mi)


static func _make_face_texture(value: int) -> ImageTexture:
	var s: int = FACE_PX
	var dark := Color(0.08, 0.08, 0.12)
	var light := Color(0.97, 0.96, 0.92)
	var shade := Color(0.78, 0.78, 0.84)
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(dark)
	for y in range(1, s - 1):
		for x in range(1, s - 1):
			img.set_pixel(x, y, light)
	for i in range(1, s - 1):
		img.set_pixel(i, s - 2, shade)
		img.set_pixel(s - 2, i, shade)

	var grid: Array[int] = [3, 7, 11]
	var layouts: Dictionary = {
		1: [Vector2i(1, 1)],
		2: [Vector2i(0, 0), Vector2i(2, 2)],
		3: [Vector2i(0, 0), Vector2i(1, 1), Vector2i(2, 2)],
		4: [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 2), Vector2i(2, 2)],
		5: [Vector2i(0, 0), Vector2i(2, 0), Vector2i(1, 1), Vector2i(0, 2), Vector2i(2, 2)],
		6: [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2)],
	}
	var pip_color: Color = Color(0.82, 0.2, 0.26) if value == 1 else dark
	for cell in layouts[value]:
		var px: int = grid[cell.x]
		var py: int = grid[cell.y]
		for dy in 2:
			for dx in 2:
				img.set_pixel(px + dx, py + dy, pip_color)
	return ImageTexture.create_from_image(img)


func _build_view() -> void:
	_view = TextureRect.new()
	_view.texture = _viewport.get_texture()
	_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_SCALE
	_view.mouse_filter = Control.MOUSE_FILTER_STOP
	_view.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_view.gui_input.connect(_on_view_gui_input)
	add_child(_view)


func _layout() -> void:
	if _view == null:
		return
	var d: float = display_size
	_view.size = Vector2(d, d)
	_view.position = (size - _view.size) * 0.5
	_update_shadow(0.0)


func _update_shadow(bob: float) -> void:
	if _shadow == null or _view == null:
		return
	var scale_px: float = display_size / float(RENDER_PX)
	var shrink: float = clampf(1.0 - bob * 1.2, 0.7, 1.15)
	var sw: float = 28.0 * scale_px * 0.85 * shrink
	var sh: float = 7.0 * scale_px * 0.85 * shrink
	_shadow.size = Vector2(sw, sh)
	var center: Vector2 = _view.position + _view.size * 0.5
	_shadow.position = Vector2(center.x - sw * 0.5, center.y + display_size * 0.36 - sh * 0.5)
	_shadow.modulate.a = clampf(1.0 - bob * 1.6, 0.35, 1.0)


func _inside_die(local_pos: Vector2) -> bool:
	return local_pos.distance_to(_view.size * 0.5) <= display_size * 0.42


func _on_view_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and _inside_die(mb.position):
			_dragging = true
			_pending = Vector2.ZERO
			_view.mouse_default_cursor_shape = Control.CURSOR_DRAG
			accept_event()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and _dragging:
			_dragging = false
			_view.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	elif event is InputEventMouseMotion and _dragging:
		_pending += (event as InputEventMouseMotion).relative


func _process(delta: float) -> void:
	if _pivot == null:
		return
	_t += delta
	_lift = lerpf(_lift, 0.16 if _dragging else 0.0, 1.0 - exp(-8.0 * delta))
	var bob: float = sin(_t * 2.2) * 0.07 + _lift
	_pivot.position.y = bob
	_pivot.rotation.z = sin(_t * 1.4) * 0.03
	_update_shadow(bob)

	if _dragging:
		var rot: Vector2 = _pending * DRAG_SENSITIVITY
		_pending = Vector2.ZERO
		if delta > 0.0:
			_spin_vel = _spin_vel.lerp(rot / delta, 0.5)
			_spin_vel = _spin_vel.limit_length(MAX_SPIN)
		_apply_spin(rot)
	else:
		_apply_spin(_spin_vel * delta)
		_spin_vel *= exp(-SPIN_DAMPING * delta)
		if _spin_vel.length() < 0.02:
			_spin_vel = Vector2.ZERO


func _apply_spin(rot: Vector2) -> void:
	if rot == Vector2.ZERO:
		return
	var b: Basis = Basis(Vector3.UP, rot.x) * Basis(Vector3.RIGHT, rot.y) * _die.basis
	_die.basis = b.orthonormalized()
