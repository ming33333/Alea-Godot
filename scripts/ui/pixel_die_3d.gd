class_name PixelDie3D
extends Node3D
## A pixel-art cube. Build it once with a body color, then tint or glow it at runtime.

const FACE_PX := 16
const INK := Color(0.08, 0.08, 0.12)
const PAPER := Color("#FFF8E0")

var _materials: Array[StandardMaterial3D] = []


func build(body_color: Color) -> void:
	var body := Color(body_color.r, body_color.g, body_color.b, 1.0)
	# Keep faces warm/creamy instead of cooling toward gray paper.
	var light: Color = body.lerp(PAPER, 0.22)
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
		mat.albedo_texture = _make_face_texture(value, light)
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		mat.roughness = 1.0
		mat.metallic_specular = 0.0
		mat.emission_enabled = true
		mat.emission = Color(0, 0, 0)
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		quad.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.transform = Transform3D(Basis.looking_at(-normal, up), normal * 0.5)
		add_child(mi)
		_materials.append(mat)


func set_look(tint: Color, emission: Color) -> void:
	for mat in _materials:
		mat.albedo_color = tint
		mat.emission = emission


static func _make_face_texture(value: int, light: Color) -> ImageTexture:
	# Drawn on a 16-unit layout, rendered at 2x so the outline is half as thick.
	var k: int = 2
	var s: int = FACE_PX * k
	var shade: Color = light.lerp(Color(0.9, 0.78, 0.48), 0.22)
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(INK)
	for y in range(1, s - 1):
		for x in range(1, s - 1):
			img.set_pixel(x, y, light)
	for i in range(1, s - 1):
		for t in range(k):
			img.set_pixel(i, s - 2 - t, shade)
			img.set_pixel(s - 2 - t, i, shade)

	var grid: Array[int] = [3, 7, 11]
	var layouts: Dictionary = {
		1: [Vector2i(1, 1)],
		2: [Vector2i(0, 0), Vector2i(2, 2)],
		3: [Vector2i(0, 0), Vector2i(1, 1), Vector2i(2, 2)],
		4: [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 2), Vector2i(2, 2)],
		5: [Vector2i(0, 0), Vector2i(2, 0), Vector2i(1, 1), Vector2i(0, 2), Vector2i(2, 2)],
		6: [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2)],
	}
	for cell in layouts[value]:
		var px: int = grid[cell.x] * k
		var py: int = grid[cell.y] * k
		for dy in 2 * k:
			for dx in 2 * k:
				img.set_pixel(px + dx, py + dy, INK)
	return ImageTexture.create_from_image(img)
