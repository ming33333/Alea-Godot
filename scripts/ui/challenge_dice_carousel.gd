class_name ChallengeDiceCarousel
extends Control
## Pixel 3D dice on a rotating ring, one die per challenge orb.
##
## The die in front is the "main" die: drag it to spin it, or click it to play.
## Click a die on the side (or use the arrows) to bring it to the front.
## Everything is rendered into a small SubViewport and scaled up with
## nearest-neighbor filtering so it stays pixelated.

signal die_hovered(orb_id: String, anchor: Control)
signal die_unhovered(orb_id: String)
signal die_pressed(orb_id: String)
signal selection_changed(orb_id: String)

const RENDER_W := 320
const RENDER_H := 160
const NAV_ROW_H := 96.0
const NAV_ARROW_PX := 48.0

const RING_RX := 3.0
const RING_RZ := 1.5
const CAM_POS := Vector3(0.0, 2.7, 7.6)
const CAM_TARGET := Vector3(0.0, 0.0, 0.4)
const CAM_FOV := 28.0
const PICK_RADIUS := 0.62

const SPIN_SENS := 0.014
const SPIN_DAMPING := 2.2
const MAX_SPIN := 28.0
const CLICK_MOVE_PX := 6.0
const SELECT_SEC := 0.55

const GOLD := Color(1.0, 0.84, 0.42)
const LOCKED_TINT := Color(0.5, 0.54, 0.6)
## Shadow plane Y; unit cube half-extent is 0.5, so a face-down die sits at this + 0.5.
const GROUND_Y := -0.95
const REST_Y := GROUND_Y + 0.5
const WOOSH_SFX: AudioStream = preload("res://assets/sfx/woosh.mp3")

var _orbs: Array = []
var _ids: Array[String] = []
var _slots: Array[Node3D] = []
var _bobs: Array[Node3D] = []
var _dice: Array[PixelDie3D] = []
var _shadows: Array[MeshInstance3D] = []
var _anchors: Array[Control] = []
var _locked: Array[bool] = []
var _completed: Array[bool] = []
var _glow: Array[float] = []
var _shine: Array[float] = []
var _lift: Array[float] = []
var _spin: Array[Vector2] = []
var _slot_scale: Array[float] = []

var _viewport: SubViewport
var _cam: Camera3D
var _ring: Node3D
var _view: TextureRect
var _nav: HBoxContainer
var _name_label: Label
var _sub_label: Label
var _left_btn: TextureButton
var _right_btn: TextureButton

var _selected: int = 0
var _hover: int = -1
var _ring_angle: float = 0.0
var _ring_target: float = 0.0
var _ring_tween: Tween
var _t: float = 0.0
var _px_scale: int = 3

var _pressing: bool = false
var _dragging: bool = false
var _press_idx: int = -1
var _press_moved: float = 0.0
var _pending: Vector2 = Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_viewport()
	_build_view()
	_build_nav()
	resized.connect(_layout)
	mouse_exited.connect(_on_mouse_exited)
	_layout()


# --- public api -------------------------------------------------------------

func setup(orbs: Array) -> void:
	_clear_dice()
	_orbs = orbs
	var n: int = orbs.size()
	var shadow_tex: ImageTexture = _make_shadow_texture()
	for i in n:
		var orb: Dictionary = orbs[i]
		var gid: String = str(orb.get("id", ""))
		_ids.append(gid)

		var slot := Node3D.new()
		_ring.add_child(slot)
		_slots.append(slot)

		var shadow := MeshInstance3D.new()
		var sq := QuadMesh.new()
		sq.size = Vector2(1.2, 0.7)
		var smat := StandardMaterial3D.new()
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smat.albedo_texture = shadow_tex
		smat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		smat.cull_mode = BaseMaterial3D.CULL_DISABLED
		sq.material = smat
		shadow.mesh = sq
		shadow.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, -0.95, 0))
		slot.add_child(shadow)
		_shadows.append(shadow)

		var bob := Node3D.new()
		slot.add_child(bob)
		_bobs.append(bob)

		var die := PixelDie3D.new()
		bob.add_child(die)
		# Vanilla reads cream on the menu; other challenges use their palette color.
		var body: Color = (
			Color("#F5EBD5") if gid == "vanilla" else GameData.get_challenge_orb_color(gid)
		)
		die.build(body)
		die.basis = Basis.from_euler(
			Vector3(deg_to_rad(-24.0), deg_to_rad(34.0 + float(i) * 23.0), 0.0)
		)
		_dice.append(die)

		var anchor := Control.new()
		anchor.name = "Anchor_%s" % gid
		anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
		anchor.set_meta("challenge_orb_id", gid)
		add_child(anchor)
		_anchors.append(anchor)

		_locked.append(false)
		_completed.append(false)
		_glow.append(0.0)
		_shine.append(0.0)
		_lift.append(0.0)
		_spin.append(Vector2.ZERO)
		_slot_scale.append(1.0)
	_selected = 0
	_ring_angle = 0.0
	_ring_target = 0.0
	_update_nav_text()
	_layout()


func get_die_anchor(orb_id: String) -> Control:
	var i: int = _ids.find(orb_id)
	return _anchors[i] if i >= 0 else null


func get_completed_ids() -> Array[String]:
	var out: Array[String] = []
	for i in _ids.size():
		if _completed[i]:
			out.append(_ids[i])
	return out


func selected_id() -> String:
	return _ids[_selected] if _selected < _ids.size() else ""


func set_locked(orb_id: String, locked: bool) -> void:
	var i: int = _ids.find(orb_id)
	if i >= 0:
		_locked[i] = locked


func set_completed(orb_id: String, completed: bool) -> void:
	var i: int = _ids.find(orb_id)
	if i < 0:
		return
	_completed[i] = completed
	_glow[i] = 1.0 if completed else 0.0
	if completed and i < _shadows.size() and _shadows[i] != null:
		_shadows[i].visible = false


func _rest_basis(i: int) -> Basis:
	# Flat on a face; keep current yaw so a spin settles without twisting sideways.
	var yaw: float = _dice[i].basis.get_euler().y
	return Basis.from_euler(Vector3(0.0, yaw, 0.0))


func set_glow_ramp(orb_id: String, ramp: float) -> void:
	var i: int = _ids.find(orb_id)
	if i >= 0:
		_glow[i] = clampf(ramp, 0.0, 1.0)


func play_idle_shine(orb_id: String, seconds: float = 1.0) -> void:
	var i: int = _ids.find(orb_id)
	if i < 0 or not _completed[i]:
		return
	var tw := create_tween()
	var rise: float = seconds * 0.42
	tw.tween_method(_set_shine.bind(i), 0.0, 1.0, rise)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_method(_set_shine.bind(i), 1.0, 0.0, seconds - rise)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


func select_id(orb_id: String, animated: bool = true, silent: bool = false) -> void:
	var i: int = _ids.find(orb_id)
	if i >= 0:
		select_index(i, animated, silent)


func select_index(index: int, animated: bool = true, silent: bool = false) -> void:
	var n: int = _ids.size()
	if n == 0:
		return
	index = posmod(index, n)
	if index == _selected:
		return
	var delta: int = posmod(index - _selected + n / 2, n) - n / 2
	_selected = index
	_ring_target -= float(delta) * _step()
	if _ring_tween != null and _ring_tween.is_valid():
		_ring_tween.kill()
	if animated:
		_ring_tween = create_tween()
		_ring_tween.tween_property(self, "_ring_angle", _ring_target, SELECT_SEC)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		_ring_angle = _ring_target
	_update_nav_text()
	if not silent:
		_play_woosh()
	selection_changed.emit(_ids[_selected])


# --- scene construction -----------------------------------------------------

func _build_viewport() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(RENDER_W, RENDER_H)
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.82)
	env.ambient_light_energy = 0.85

	_cam = Camera3D.new()
	_cam.fov = CAM_FOV
	_cam.environment = env
	_viewport.add_child(_cam)
	_cam.look_at_from_position(CAM_POS, CAM_TARGET)
	_cam.current = true

	var light := DirectionalLight3D.new()
	light.light_energy = 1.0
	_viewport.add_child(light)
	light.look_at_from_position(Vector3(-3.0, 5.0, 6.0), Vector3.ZERO)

	_ring = Node3D.new()
	_viewport.add_child(_ring)


func _build_view() -> void:
	_view = TextureRect.new()
	_view.texture = _viewport.get_texture()
	_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_SCALE
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)


func _build_nav() -> void:
	_nav = HBoxContainer.new()
	_nav.add_theme_constant_override("separation", 12)
	_nav.alignment = BoxContainer.ALIGNMENT_CENTER
	_nav.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_nav)

	_left_btn = _make_arrow_button("carousel_left")
	_left_btn.pressed.connect(func() -> void: select_index(_selected - 1))
	_nav.add_child(_left_btn)

	var labels := VBoxContainer.new()
	labels.custom_minimum_size = Vector2(440, 0)
	labels.alignment = BoxContainer.ALIGNMENT_CENTER
	labels.add_theme_constant_override("separation", 0)
	labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_nav.add_child(labels)

	_name_label = Label.new()
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", 48)
	_name_label.add_theme_color_override("font_color", Color("#F5EBD5"))
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	labels.add_child(_name_label)

	_sub_label = Label.new()
	_sub_label.visible = false
	_sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	labels.add_child(_sub_label)

	_right_btn = _make_arrow_button("carousel_right")
	_right_btn.pressed.connect(func() -> void: select_index(_selected + 1))
	_nav.add_child(_right_btn)


func _make_arrow_button(icon_id: String) -> TextureButton:
	var btn := TextureButton.new()
	btn.texture_normal = PixelIconArt.get_icon(icon_id)
	btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	btn.ignore_texture_size = true
	btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	btn.custom_minimum_size = Vector2(NAV_ARROW_PX, NAV_ARROW_PX)
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pivot_offset = Vector2(NAV_ARROW_PX, NAV_ARROW_PX) * 0.5
	btn.mouse_entered.connect(func() -> void: btn.modulate = Color(1.25, 1.25, 1.25))
	btn.mouse_exited.connect(func() -> void: btn.modulate = Color.WHITE)
	btn.button_down.connect(func() -> void: btn.scale = Vector2(0.9, 0.9))
	btn.button_up.connect(func() -> void: btn.scale = Vector2.ONE)
	return btn


func _make_shadow_texture() -> ImageTexture:
	var w := 16
	var h := 8
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in h:
		for x in w:
			var nx: float = (float(x) + 0.5) / float(w) * 2.0 - 1.0
			var ny: float = (float(y) + 0.5) / float(h) * 2.0 - 1.0
			if nx * nx + ny * ny <= 1.0:
				img.set_pixel(x, y, Color(0.04, 0.16, 0.2, 0.55))
	return ImageTexture.create_from_image(img)


func _clear_dice() -> void:
	for s in _slots:
		s.queue_free()
	for a in _anchors:
		a.queue_free()
	_ids.clear()
	_slots.clear()
	_bobs.clear()
	_dice.clear()
	_shadows.clear()
	_anchors.clear()
	_locked.clear()
	_completed.clear()
	_glow.clear()
	_shine.clear()
	_lift.clear()
	_spin.clear()
	_slot_scale.clear()
	_hover = -1


# --- layout -----------------------------------------------------------------

func _layout() -> void:
	if _view == null:
		return
	var avail: Vector2 = size
	var s: int = clampi(
		int(floor(minf(avail.x / float(RENDER_W), (avail.y - NAV_ROW_H) / float(RENDER_H)))),
		1,
		6
	)
	_px_scale = s
	_view.size = Vector2(RENDER_W * s, RENDER_H * s)
	var group_h: float = _view.size.y + NAV_ROW_H
	var top: float = maxf(0.0, (avail.y - group_h) * 0.5)
	_view.position = Vector2((avail.x - _view.size.x) * 0.5, top)
	_nav.size = _nav.get_combined_minimum_size()
	_nav.position = Vector2(
		(avail.x - _nav.size.x) * 0.5,
		_view.position.y + _view.size.y
	)


func _update_nav_text() -> void:
	if _name_label == null or _selected >= _orbs.size():
		return
	var orb: Dictionary = _orbs[_selected]
	_name_label.text = str(orb.get("name", ""))
	_sub_label.text = ""


func _step() -> float:
	return TAU / float(maxi(_ids.size(), 1))


# --- per-frame --------------------------------------------------------------

func _process(delta: float) -> void:
	if _ids.is_empty():
		return
	_t += delta
	var step: float = _step()
	var lift_rate: float = 1.0 - exp(-8.0 * delta)
	for i in _ids.size():
		var a: float = float(i) * step + _ring_angle
		var depth: float = (cos(a) + 1.0) * 0.5
		var s: float = 0.55 + 0.45 * pow(depth, 1.6)
		_slot_scale[i] = s
		_slots[i].position = Vector3(sin(a) * RING_RX, 0.0, cos(a) * RING_RZ)
		_slots[i].scale = Vector3.ONE * s

		var lift_target: float = 0.0
		var bob_amp: float = 0.07
		var completed_busy: bool = (
			_completed[i]
			and ((_dragging and i == _selected) or _spin[i].length() > 0.02)
		)
		if _completed[i]:
			# Finished challenges rest flat on a face (no bob/shadow), but stay spinnable.
			bob_amp = 0.0
			_shadows[i].visible = false
			if completed_busy:
				# Lift a bit while spinning so corners clear the ground.
				lift_target = REST_Y + 0.28
			else:
				lift_target = REST_Y
				var from_q: Quaternion = _dice[i].basis.get_rotation_quaternion()
				var to_q: Quaternion = _rest_basis(i).get_rotation_quaternion()
				_dice[i].basis = Basis(from_q.slerp(to_q, lift_rate)).orthonormalized()
		else:
			if i == _selected:
				lift_target = 0.14
			if i == _hover or (_dragging and i == _selected):
				lift_target += 0.1
			_shadows[i].visible = true
			_shadows[i].scale = Vector3.ONE * clampf(1.0 - _lift[i] * 0.8, 0.6, 1.0)
		_lift[i] = lerpf(_lift[i], lift_target, lift_rate)
		_bobs[i].position.y = sin(_t * 2.1 + float(i) * 1.3) * bob_amp + _lift[i]

		var brightness: float = lerpf(0.58, 1.0, depth)
		var tint := Color(brightness, brightness, brightness, 1.0)
		if _locked[i]:
			tint = Color(
				LOCKED_TINT.r * brightness,
				LOCKED_TINT.g * brightness,
				LOCKED_TINT.b * brightness,
				1.0
			)
		var em := Color(0, 0, 0, 1)
		if _completed[i]:
			var pulse: float = 0.5 + 0.5 * sin(_t * 2.6 + float(i))
			var g: float = _glow[i]
			em += GOLD * (0.2 + 0.14 * pulse) * g
			em += Color(1, 1, 1, 0) * 0.55 * _shine[i] * g
		if i == _hover and not _locked[i] and not _completed[i]:
			em += Color(1, 1, 1, 0) * 0.13
		_dice[i].set_look(tint, em)

		_update_anchor(i)

	if _dragging:
		var rot: Vector2 = _pending * SPIN_SENS
		_pending = Vector2.ZERO
		if delta > 0.0:
			_spin[_selected] = _spin[_selected].lerp(rot / delta, 0.5).limit_length(MAX_SPIN)
		_apply_spin(_selected, rot)
	for i in _ids.size():
		if _dragging and i == _selected:
			continue
		if _spin[i] != Vector2.ZERO:
			_apply_spin(i, _spin[i] * delta)
			_spin[i] *= exp(-SPIN_DAMPING * delta)
			if _spin[i].length() < 0.02:
				_spin[i] = Vector2.ZERO


func _apply_spin(i: int, rot: Vector2) -> void:
	if rot == Vector2.ZERO:
		return
	var b: Basis = Basis(Vector3.UP, rot.x) * Basis(Vector3.RIGHT, rot.y) * _dice[i].basis
	_dice[i].basis = b.orthonormalized()


func _update_anchor(i: int) -> void:
	var world: Vector3 = _bobs[i].global_position
	var radius_world: float = PICK_RADIUS * _slot_scale[i]
	var center_vp: Vector2 = _cam.unproject_position(world)
	var edge_vp: Vector2 = _cam.unproject_position(
		world + _cam.global_transform.basis.x * radius_world
	)
	var r: float = center_vp.distance_to(edge_vp) * float(_px_scale)
	var anchor: Control = _anchors[i]
	var center_local: Vector2 = _view.position + center_vp * float(_px_scale)
	anchor.size = Vector2(r * 2.0, r * 2.0)
	anchor.position = center_local - anchor.size * 0.5


# --- picking & input --------------------------------------------------------

func _pick(local: Vector2) -> int:
	if _view == null or _cam == null or _ids.is_empty():
		return -1
	var vp_pos: Vector2 = (local - _view.position) / float(_px_scale)
	if vp_pos.x < 0.0 or vp_pos.y < 0.0 or vp_pos.x > RENDER_W or vp_pos.y > RENDER_H:
		return -1
	var origin: Vector3 = _cam.project_ray_origin(vp_pos)
	var dir: Vector3 = _cam.project_ray_normal(vp_pos)
	var best: int = -1
	var best_t: float = INF
	for i in _ids.size():
		var center: Vector3 = _bobs[i].global_position
		var r: float = PICK_RADIUS * _slot_scale[i]
		var oc: Vector3 = origin - center
		var b: float = oc.dot(dir)
		var c: float = oc.dot(oc) - r * r
		var disc: float = b * b - c
		if disc < 0.0:
			continue
		var t: float = -b - sqrt(disc)
		if t > 0.0 and t < best_t:
			best_t = t
			best = i
	return best


func _has_point(point: Vector2) -> bool:
	return _pressing or _pick(point) >= 0


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var idx: int = _pick(mb.position)
			if idx >= 0:
				_pressing = true
				_dragging = false
				_press_idx = idx
				_press_moved = 0.0
				_pending = Vector2.ZERO
				accept_event()
	elif event is InputEventMouseMotion and not _pressing:
		_update_hover(_pick((event as InputEventMouseMotion).position))


func _input(event: InputEvent) -> void:
	if not _pressing:
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		_press_moved += motion.relative.length()
		if _press_idx == _selected:
			if not _dragging and _press_moved > CLICK_MOVE_PX:
				_dragging = true
				mouse_default_cursor_shape = Control.CURSOR_DRAG
				_update_hover(-1)
			if _dragging:
				_pending += motion.relative
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			var was_drag: bool = _dragging
			var idx: int = _press_idx
			_pressing = false
			_dragging = false
			_press_idx = -1
			mouse_default_cursor_shape = Control.CURSOR_ARROW
			if not was_drag and _press_moved <= CLICK_MOVE_PX and idx >= 0:
				if idx == _selected:
					die_pressed.emit(_ids[idx])
				else:
					select_index(idx)


func _on_mouse_exited() -> void:
	if not _pressing:
		_update_hover(-1)


func _update_hover(idx: int) -> void:
	if idx == _hover:
		return
	if _hover >= 0 and _hover < _ids.size():
		die_unhovered.emit(_ids[_hover])
	_hover = idx
	if idx >= 0 and idx < _ids.size():
		die_hovered.emit(_ids[idx], _anchors[idx])
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	else:
		mouse_default_cursor_shape = Control.CURSOR_ARROW


# --- helpers ----------------------------------------------------------------

func _set_shine(value: float, i: int) -> void:
	if i >= 0 and i < _shine.size():
		_shine[i] = value


func _play_woosh() -> void:
	var player := AudioStreamPlayer.new()
	player.stream = WOOSH_SFX
	player.volume_db = linear_to_db(AudioSettings.get_master_volume_linear()) - 6.0
	player.bus = "Master"
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
