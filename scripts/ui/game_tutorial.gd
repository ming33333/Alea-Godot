extends CanvasLayer
class_name GameTutorial

signal finished
signal ended_early

enum Step {
	GOAL,
	EXAMPLE_FIVE,
	EXAMPLE_FH,
	EXAMPLE_ST,
	FIVE_PROMPT,
	FIVE_WAIT_CLICK,
	FIVE_DONE,
	SWAP_INTRO,
	SWAP_FH_PROMPT,
	SWAP_FH_WAIT_A,
	SWAP_FH_WAIT_B,
	SWAP_FH_DONE,
	SWAP_ST_PROMPT,
	SWAP_ST_WAIT_A,
	SWAP_ST_WAIT_B,
	SWAP_ST_DONE,
	RESOURCES,
	LIVES,
	ORB_GOAL,
	FINISH_LEVEL_1_PROMPT,
	FINISH_LEVEL_1_WAIT,
	WAIT_LEVEL_UP,
	POWER_EXPLAIN,
	WAIT_LEVEL_2,
	LEVEL2_EXPLAIN,
	DONE,
}

const DIALOGUE_CHAR_SEC := 0.038
const DIALOGUE_OPEN_PAUSE_SEC := 0.25
const DIALOGUE_PUNCTUATION_PAUSE_SEC := 0.45
const FLASH_SEC := 0.55
const PANEL_STYLE_BG := Color(0.08, 0.1, 0.14, 0.94)

var game: Node = null
var session: RunSession = null

var _step: int = Step.GOAL
var _root: Control
var _panel: PanelContainer
var _body: Label
var _continue_btn: Button
var _end_btn: Button
var _choice_hint: Label
var _reveal_token: int = 0
var _allowed_cells: Array[Vector2i] = []
var _selected_cell: Vector2i = Vector2i(-1, -1)
var _highlight_cells: Array[Vector2i] = []
var _flash_targets: Array[CanvasItem] = []
var _flash_tween: Tween
var _stats_arrow: TextureRect
var _stats_arrow_tween: Tween
var _busy: bool = false
var _example_next_step: int = -1
var _example_dice_row: HBoxContainer
var _finish_target: Vector2i = Vector2i(0, 4)
var _end_confirm: ConfirmationDialog


func setup(host: Node, run: RunSession) -> void:
	game = host
	session = run
	layer = 80
	_build_ui()
	await get_tree().create_timer(0.2).timeout
	_apply_blank_board()
	_go_to(Step.GOAL)


func is_blocking_play() -> bool:
	if not visible or _step == Step.DONE:
		return false
	if _step == Step.LEVEL2_EXPLAIN:
		return true
	if _step in [Step.FINISH_LEVEL_1_PROMPT, Step.FINISH_LEVEL_1_WAIT]:
		return true
	return _step < Step.FINISH_LEVEL_1_PROMPT


func allows_cell(row: int, col: int) -> bool:
	if not is_blocking_play():
		return true
	if _allowed_cells.is_empty():
		return false
	return Vector2i(row, col) in _allowed_cells


func wants_highlight(row: int, col: int) -> bool:
	return Vector2i(row, col) in _highlight_cells


func on_session_changed() -> void:
	if session == null:
		return
	if _step == Step.WAIT_LEVEL_UP and session.current_modal == RunSession.Modal.LEVEL_UP:
		_go_to(Step.POWER_EXPLAIN)
	elif _step == Step.WAIT_LEVEL_2:
		if session.level >= 2 and session.current_modal == RunSession.Modal.NONE:
			_go_to(Step.LEVEL2_EXPLAIN)


func handle_die_click(row: int, col: int) -> bool:
	if not is_blocking_play() or _busy:
		return false
	if not allows_cell(row, col):
		return true
	match _step:
		Step.FIVE_WAIT_CLICK:
			_on_five_kind_clicked(row, col)
			return true
		Step.FINISH_LEVEL_1_WAIT:
			_on_finish_level_one_clicked(row, col)
			return true
		Step.SWAP_FH_WAIT_A, Step.SWAP_ST_WAIT_A:
			_selected_cell = Vector2i(row, col)
			_highlight_cells = [_selected_cell]
			if _step == Step.SWAP_FH_WAIT_A:
				_allowed_cells = [Vector2i(2, 4)]
				_highlight_cells.append(Vector2i(2, 4))
				_go_to(Step.SWAP_FH_WAIT_B)
			else:
				_allowed_cells = [Vector2i(4, 4)]
				_highlight_cells.append(Vector2i(4, 4))
				_go_to(Step.SWAP_ST_WAIT_B)
			_refresh_host()
			return true
		Step.SWAP_FH_WAIT_B, Step.SWAP_ST_WAIT_B:
			if _selected_cell.x < 0:
				return true
			_perform_guided_swap(_selected_cell, Vector2i(row, col))
			return true
		_:
			return true


func handle_die_reroll(_row: int, _col: int) -> bool:
	return is_blocking_play()


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -280.0
	_panel.offset_right = 280.0
	_panel.offset_top = -198.0
	_panel.offset_bottom = -14.0
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_panel)

	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_STYLE_BG
	style.set_corner_radius_all(10)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 18
	style.content_margin_bottom = 10
	_panel.add_theme_stylebox_override("panel", style)

	var shell := Control.new()
	shell.custom_minimum_size = Vector2(0, 140)
	_panel.add_child(shell)

	_end_btn = Button.new()
	_end_btn.text = "End"
	_end_btn.focus_mode = Control.FOCUS_NONE
	_end_btn.add_theme_font_size_override("font_size", 11)
	_end_btn.custom_minimum_size = Vector2(44, 22)
	_end_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_end_btn.anchor_left = 1.0
	_end_btn.anchor_right = 1.0
	_end_btn.offset_left = -52.0
	_end_btn.offset_right = -4.0
	_end_btn.offset_top = 4.0
	_end_btn.offset_bottom = 26.0
	_end_btn.pressed.connect(_on_end_pressed)
	shell.add_child(_end_btn)

	_body = Label.new()
	_body.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_body.anchor_bottom = 1.0
	_body.offset_left = 4.0
	_body.offset_right = -4.0
	_body.offset_top = 8.0
	_body.offset_bottom = -78.0
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_body.add_theme_font_size_override("font_size", 17)
	_body.add_theme_color_override("font_color", Color(0.92, 0.94, 0.97, 1))
	shell.add_child(_body)

	_example_dice_row = HBoxContainer.new()
	_example_dice_row.visible = false
	_example_dice_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_example_dice_row.add_theme_constant_override("separation", 6)
	_example_dice_row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_example_dice_row.offset_top = -72.0
	_example_dice_row.offset_bottom = -38.0
	shell.add_child(_example_dice_row)

	_choice_hint = Label.new()
	_choice_hint.visible = false
	_choice_hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_choice_hint.offset_top = -40.0
	_choice_hint.offset_bottom = -22.0
	_choice_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_choice_hint.add_theme_font_size_override("font_size", 12)
	_choice_hint.add_theme_color_override("font_color", Color(0.85, 0.72, 0.35, 1))
	shell.add_child(_choice_hint)

	_continue_btn = Button.new()
	_continue_btn.text = "Continue"
	_continue_btn.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_continue_btn.offset_left = 0.0
	_continue_btn.offset_right = 0.0
	_continue_btn.offset_top = -34.0
	_continue_btn.offset_bottom = 0.0
	_continue_btn.pressed.connect(_on_continue)
	shell.add_child(_continue_btn)

	_end_confirm = ConfirmationDialog.new()
	_end_confirm.title = "End tutorial?"
	_end_confirm.dialog_text = "Are you sure you want to end the tutorial early?"
	_end_confirm.ok_button_text = "End tutorial"
	_end_confirm.cancel_button_text = "Keep going"
	_end_confirm.confirmed.connect(_finish_tutorial.bind(true))
	add_child(_end_confirm)


func _apply_blank_board() -> void:
	if session == null:
		return
	session.current_modal = RunSession.Modal.NONE
	session.selected_row = -1
	session.selected_col = -1
	session.active_power_type = ""
	session.awarded_rows = {}
	session.switches_used = 0
	session.rerolls_used = 0
	session.grid = []
	for _r in range(5):
		var row: Array = []
		for _c in range(5):
			row.append(DiceCellData.new(1, false))
		session.grid.append(row)
	_refresh_host()


func _apply_tutorial_board() -> void:
	if session == null:
		return
	session.current_modal = RunSession.Modal.NONE
	session.selected_row = -1
	session.selected_col = -1
	session.active_power_type = ""
	session.awarded_rows = {}
	session.switches_used = 0
	session.rerolls_used = 0
	var values: Array = [
		[4, 4, 4, 4, 2],
		[2, 2, 2, 3, 1],
		[5, 5, 6, 6, 3],
		[1, 2, 3, 4, 6],
		[6, 6, 6, 6, 5],
	]
	session.grid = []
	for row_vals in values:
		var row: Array = []
		for v in row_vals:
			row.append(DiceCellData.new(int(v), false))
		session.grid.append(row)
	_refresh_host()


func _go_to(step: int) -> void:
	_step = step
	_busy = false
	_clear_stats_arrow()
	if step not in [Step.EXAMPLE_FIVE, Step.EXAMPLE_FH, Step.EXAMPLE_ST]:
		_clear_mini_example()
	match step:
		Step.GOAL:
			_allowed_cells.clear()
			_highlight_cells.clear()
			_show_text(
				"Your goal is to complete the board. Every row needs a valid dice pattern.",
				true
			)
		Step.EXAMPLE_FIVE:
			_show_mini_example(
				[3, 3, 3, 3, 3],
				"Five of a Kind - five matching numbers.",
				Step.EXAMPLE_FH
			)
		Step.EXAMPLE_FH:
			_show_mini_example(
				[2, 2, 2, 5, 5],
				"Full House - three of one number and two of another.",
				Step.EXAMPLE_ST
			)
		Step.EXAMPLE_ST:
			_show_mini_example(
				[1, 2, 3, 4, 5],
				"Straight - five numbers in a row.",
				Step.FIVE_PROMPT
			)
		Step.FIVE_PROMPT:
			_apply_tutorial_board()
			_highlight_cells = [Vector2i(0, 4)]
			_allowed_cells.clear()
			_show_text(
				"Look at the top row. It is almost Five of a Kind. You just need that last die to be a 4.",
				true
			)
		Step.FIVE_WAIT_CLICK:
			_highlight_cells = [Vector2i(0, 4)]
			_allowed_cells = [Vector2i(0, 4)]
			_show_text("Tap the highlighted die.", false, "Waiting for your tap...")
			_refresh_host()
			_start_flash_cells()
		Step.FIVE_DONE:
			_allowed_cells.clear()
			_highlight_cells.clear()
			_stop_flash()
			_show_text("Nice! Five of a Kind locks the row.", true)
		Step.SWAP_INTRO:
			_show_text(
				"You can also swap adjacent dice when numbers are in the wrong places.",
				true
			)
		Step.SWAP_FH_PROMPT:
			_highlight_cells = [Vector2i(1, 4), Vector2i(2, 4)]
			_allowed_cells.clear()
			_show_text(
				"These two dice are neighbors. Swap them to make a Full House.",
				true
			)
			_start_flash_cells()
		Step.SWAP_FH_WAIT_A:
			_selected_cell = Vector2i(-1, -1)
			_highlight_cells = [Vector2i(1, 4)]
			_allowed_cells = [Vector2i(1, 4)]
			_show_text("Tap the first highlighted die.", false, "Tap the top die first")
			_refresh_host()
			_start_flash_cells()
		Step.SWAP_FH_WAIT_B:
			_show_text("Now tap the die below it to swap.", false, "Tap the bottom die")
			_refresh_host()
			_start_flash_cells()
		Step.SWAP_FH_DONE:
			_allowed_cells.clear()
			_highlight_cells.clear()
			_stop_flash()
			_show_text("Full House! That is the second pattern type.", true)
		Step.SWAP_ST_PROMPT:
			_highlight_cells = [Vector2i(3, 4), Vector2i(4, 4)]
			_allowed_cells.clear()
			_show_text(
				"One more. Swap these neighbors to make a Straight.",
				true
			)
			_start_flash_cells()
		Step.SWAP_ST_WAIT_A:
			_selected_cell = Vector2i(-1, -1)
			_highlight_cells = [Vector2i(3, 4)]
			_allowed_cells = [Vector2i(3, 4)]
			_show_text("Tap the first highlighted die.", false, "Tap the top die first")
			_refresh_host()
			_start_flash_cells()
		Step.SWAP_ST_WAIT_B:
			_show_text("Now tap the die below it to swap.", false, "Tap the bottom die")
			_refresh_host()
			_start_flash_cells()
		Step.SWAP_ST_DONE:
			_allowed_cells.clear()
			_highlight_cells.clear()
			_stop_flash()
			_show_text("Straight! Those are the three ways to complete a row.", true)
		Step.RESOURCES:
			_highlight_cells.clear()
			_show_text(
				"Each level gives a limited number of swaps and rerolls. Watch the counts in the top bar.",
				true
			)
			_point_at_stats_bar()
		Step.LIVES:
			_show_text(
				"If you get stuck you can reset the level, but you only have a few lives. Run out and you start over.",
				true
			)
			_point_at_stats_bar()
		Step.ORB_GOAL:
			_clear_stats_arrow()
			_clear_mini_example()
			var max_lvl: int = int(GameData.level_limits.get("max_level", 8))
			_show_text(
				"Beat Level %d/%d to complete this orb and earn its badge. Let's finish Level 1 now."
				% [max_lvl, max_lvl],
				true
			)
		Step.FINISH_LEVEL_1_PROMPT:
			_setup_almost_finished_level_one()
			_highlight_cells = [_finish_target]
			_allowed_cells.clear()
			_show_text(
				"Almost there. Tap the 6 to turn it into a 5 and finish Level 1.",
				true
			)
			_start_flash_cells()
		Step.FINISH_LEVEL_1_WAIT:
			_highlight_cells = [_finish_target]
			_allowed_cells = [_finish_target]
			_show_text("Tap the highlighted die.", false, "Waiting for your tap...")
			_refresh_host()
			_start_flash_cells()
		Step.WAIT_LEVEL_UP:
			_panel.visible = false
			_stop_dialogue_audio()
		Step.POWER_EXPLAIN:
			_panel.visible = true
			_show_text(
				"These are power up dice that help you on your journey. You only get 3.",
				false,
				"Pick a power die above"
			)
			_step = Step.WAIT_LEVEL_2
		Step.WAIT_LEVEL_2:
			pass
		Step.LEVEL2_EXPLAIN:
			_panel.visible = true
			_point_at_stats_bar()
			_show_text(
				"Rerolls drop by 1 every level. Swaps drop by 1 every other level. Plan carefully.",
				true
			)
		Step.DONE:
			_finish_tutorial(false)


func _on_continue() -> void:
	if _busy or not _continue_btn.visible or _continue_btn.disabled:
		return
	match _step:
		Step.GOAL:
			_go_to(Step.EXAMPLE_FIVE)
		Step.EXAMPLE_FIVE, Step.EXAMPLE_FH, Step.EXAMPLE_ST:
			if _example_next_step >= 0:
				var nxt: int = _example_next_step
				_example_next_step = -1
				_go_to(nxt)
		Step.FIVE_PROMPT:
			_go_to(Step.FIVE_WAIT_CLICK)
		Step.FIVE_DONE:
			_go_to(Step.SWAP_INTRO)
		Step.SWAP_INTRO:
			_go_to(Step.SWAP_FH_PROMPT)
		Step.SWAP_FH_PROMPT:
			_go_to(Step.SWAP_FH_WAIT_A)
		Step.SWAP_FH_DONE:
			_go_to(Step.SWAP_ST_PROMPT)
		Step.SWAP_ST_PROMPT:
			_go_to(Step.SWAP_ST_WAIT_A)
		Step.SWAP_ST_DONE:
			_go_to(Step.RESOURCES)
		Step.RESOURCES:
			_go_to(Step.LIVES)
		Step.LIVES:
			_go_to(Step.ORB_GOAL)
		Step.ORB_GOAL:
			_go_to(Step.FINISH_LEVEL_1_PROMPT)
		Step.FINISH_LEVEL_1_PROMPT:
			_go_to(Step.FINISH_LEVEL_1_WAIT)
		Step.LEVEL2_EXPLAIN:
			_go_to(Step.DONE)


func _show_mini_example(values: Array, text: String, next_step: int) -> void:
	_example_next_step = next_step
	_allowed_cells.clear()
	_highlight_cells.clear()
	_apply_blank_board()
	_set_mini_example_dice(values)
	_show_text(text, true)


func _set_mini_example_dice(values: Array) -> void:
	if _example_dice_row == null:
		return
	for child in _example_dice_row.get_children():
		child.queue_free()
	for v in values:
		var face := TextureRect.new()
		face.custom_minimum_size = Vector2(28, 28)
		face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var tex: Texture2D = DiceSprites.get_face(int(v))
		if tex == null:
			tex = DiceFaceArt.get_pip_face(int(v))
		face.texture = tex
		if tex == null:
			var fallback := Label.new()
			fallback.text = str(int(v))
			fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			fallback.custom_minimum_size = Vector2(28, 28)
			fallback.add_theme_font_size_override("font_size", 14)
			_example_dice_row.add_child(fallback)
		else:
			_example_dice_row.add_child(face)
	_example_dice_row.visible = true


func _clear_mini_example() -> void:
	if _example_dice_row == null:
		return
	for child in _example_dice_row.get_children():
		child.queue_free()
	_example_dice_row.visible = false


func _on_five_kind_clicked(row: int, col: int) -> void:
	if row != 0 or col != 4:
		return
	_busy = true
	_allowed_cells.clear()
	_stop_flash()
	session.grid[0][4].push_history(4)
	_refresh_host()
	await get_tree().create_timer(0.35).timeout
	session.process_row_completions()
	_refresh_host()
	_go_to(Step.FIVE_DONE)


func _perform_guided_swap(a: Vector2i, b: Vector2i) -> void:
	_busy = true
	_allowed_cells.clear()
	_stop_flash()
	var from_cell: DiceCellData = session.grid[a.x][a.y]
	var to_cell: DiceCellData = session.grid[b.x][b.y]
	var from_val: int = from_cell.value
	var to_val: int = to_cell.value
	from_cell.push_history(to_val)
	to_cell.push_history(from_val)
	from_cell.locked = true
	to_cell.locked = true
	session.switches_used += 1
	session.selected_row = -1
	session.selected_col = -1
	session.dice_swished.emit(a.x, a.y, b.x, b.y)
	await get_tree().create_timer(0.45).timeout
	session.process_row_completions()
	_refresh_host()
	if _step == Step.SWAP_FH_WAIT_B:
		_go_to(Step.SWAP_FH_DONE)
	else:
		_go_to(Step.SWAP_ST_DONE)


func _setup_almost_finished_level_one() -> void:
	_clear_stats_arrow()
	_clear_mini_example()
	# Keep the board from earlier tutorial steps. Rewrite the leftover
	# incomplete row (55661 after the full-house swap) into 11561, then
	# the player taps the 6 → 5 for a full house (11551) to clear Level 1.
	var leftover_row: int = _find_leftover_tutorial_row()
	_finish_target = Vector2i(leftover_row, 3)
	var finish_vals: Array = [1, 1, 5, 6, 1]
	for c in range(5):
		var cell: DiceCellData = session.grid[leftover_row][c]
		cell.value = int(finish_vals[c])
		cell.locked = false
	if leftover_row in session.awarded_rows:
		session.awarded_rows.erase(leftover_row)
	session.level = 1
	session.current_modal = RunSession.Modal.NONE
	session.selected_row = -1
	session.selected_col = -1
	_refresh_host()


func _find_leftover_tutorial_row() -> int:
	# Prefer the post-swap FH leftover row (index 2). Fall back to any
	# unawarded row so the finish step still works if state drifts.
	if session != null and session.grid.size() > 2 and not session.awarded_rows.has(2):
		return 2
	if session != null:
		for r in range(session.grid.size()):
			if not session.awarded_rows.has(r):
				return r
	return 2


func _on_finish_level_one_clicked(row: int, col: int) -> void:
	if row != _finish_target.x or col != _finish_target.y:
		return
	_busy = true
	_allowed_cells.clear()
	_stop_flash()
	session.grid[row][col].push_history(5)
	_refresh_host()
	await get_tree().create_timer(0.3).timeout
	session.process_row_completions()
	_refresh_host()
	_panel.visible = false
	_stop_dialogue_audio()
	_step = Step.WAIT_LEVEL_UP
	_busy = false
	on_session_changed()


func _show_text(text: String, show_continue: bool, hint: String = "") -> void:
	_panel.visible = true
	_continue_btn.visible = show_continue
	_continue_btn.disabled = true
	_continue_btn.modulate.a = 0.42
	_choice_hint.visible = not hint.is_empty()
	_choice_hint.text = hint
	_reveal_text(text, show_continue)


func _reveal_text(text: String, enable_continue: bool) -> void:
	_reveal_token += 1
	var token: int = _reveal_token
	_body.text = ""
	await get_tree().create_timer(DIALOGUE_OPEN_PAUSE_SEC).timeout
	if token != _reveal_token:
		_stop_dialogue_audio()
		return
	AudioSettings.begin_dialogue_audio(0.3)
	var display: String = ""
	for i in text.length():
		if token != _reveal_token:
			_stop_dialogue_audio()
			return
		display += text[i]
		_body.text = display
		var delay: float = DIALOGUE_CHAR_SEC
		var ch: String = text[i]
		if ch in ".!?":
			delay += DIALOGUE_PUNCTUATION_PAUSE_SEC
			AudioSettings.pause_dialogue_sfx()
			await get_tree().create_timer(delay).timeout
			if token != _reveal_token:
				_stop_dialogue_audio()
				return
			AudioSettings.resume_dialogue_sfx()
			continue
		elif ch == ",":
			delay += DIALOGUE_PUNCTUATION_PAUSE_SEC * 0.4
		await get_tree().create_timer(delay).timeout
	_stop_dialogue_audio()
	if token != _reveal_token:
		return
	if enable_continue:
		_continue_btn.disabled = false
		_continue_btn.modulate.a = 1.0


func _stop_dialogue_audio() -> void:
	AudioSettings.end_dialogue_audio()


func _start_flash_cells() -> void:
	_stop_flash()
	_flash_targets.clear()
	if game == null:
		return
	for cell in _highlight_cells:
		var btn: Variant = game.call("_tutorial_get_die", cell.x, cell.y)
		if btn is CanvasItem:
			_flash_targets.append(btn as CanvasItem)
	_run_flash_loop()


func _point_at_stats_bar() -> void:
	_stop_flash()
	_flash_targets.clear()
	if game == null:
		return
	var bar: Variant = game.call("_tutorial_get_stat_node", "stats_bar")
	if bar is CanvasItem:
		_flash_targets.append(bar as CanvasItem)
	_run_flash_loop()
	_show_stats_arrow()


func _show_stats_arrow() -> void:
	if game == null:
		return
	var bar: Variant = game.call("_tutorial_get_stat_node", "stats_bar")
	if not (bar is Control):
		return
	var bar_ctrl := bar as Control
	if _stats_arrow == null or not is_instance_valid(_stats_arrow):
		_stats_arrow = TextureRect.new()
		_stats_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_stats_arrow.z_index = 90
		PixelIconArt.apply_texture_rect(_stats_arrow, "arrow_down", 48)
		_root.add_child(_stats_arrow)
	var rect: Rect2 = bar_ctrl.get_global_rect()
	_stats_arrow.global_position = Vector2(
		rect.get_center().x - 24.0,
		rect.position.y - 54.0
	)
	_stats_arrow.visible = true
	_stats_arrow.modulate = Color.WHITE
	if _stats_arrow_tween != null and _stats_arrow_tween.is_valid():
		_stats_arrow_tween.kill()
	var base_y: float = _stats_arrow.position.y
	_stats_arrow_tween = create_tween().set_loops()
	_stats_arrow_tween.set_parallel(true)
	_stats_arrow_tween.tween_property(_stats_arrow, "position:y", base_y - 8.0, 0.45)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_stats_arrow_tween.tween_property(_stats_arrow, "modulate:a", 0.35, 0.7)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_stats_arrow_tween.chain()
	_stats_arrow_tween.set_parallel(true)
	_stats_arrow_tween.tween_property(_stats_arrow, "position:y", base_y, 0.45)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_stats_arrow_tween.tween_property(_stats_arrow, "modulate:a", 1.0, 0.7)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _clear_stats_arrow() -> void:
	if _stats_arrow_tween != null and _stats_arrow_tween.is_valid():
		_stats_arrow_tween.kill()
	_stats_arrow_tween = null
	if _stats_arrow != null and is_instance_valid(_stats_arrow):
		_stats_arrow.queue_free()
	_stats_arrow = null


func _run_flash_loop() -> void:
	if _flash_targets.is_empty():
		return
	_flash_tween = create_tween().set_loops()
	_flash_tween.tween_method(_set_flash_alpha, 1.0, 0.35, FLASH_SEC)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_flash_tween.tween_method(_set_flash_alpha, 0.35, 1.0, FLASH_SEC)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _set_flash_alpha(a: float) -> void:
	for node in _flash_targets:
		if is_instance_valid(node):
			node.modulate = Color(1.0, 1.0, 1.0, a)


func _stop_flash() -> void:
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_tween = null
	for node in _flash_targets:
		if is_instance_valid(node):
			node.modulate = Color.WHITE
	_flash_targets.clear()


func _refresh_host() -> void:
	if game != null and game.has_method("_tutorial_refresh"):
		game.call("_tutorial_refresh")


func _on_end_pressed() -> void:
	if _end_confirm == null:
		_finish_tutorial(true)
		return
	_end_confirm.popup_centered()


func _finish_tutorial(early: bool = false) -> void:
	_reveal_token += 1
	_stop_dialogue_audio()
	_stop_flash()
	_clear_stats_arrow()
	_clear_mini_example()
	SaveService.set_tutorial_active(false)
	SaveService.mark_tutorial_offer_seen()
	visible = false
	_step = Step.DONE
	if early and session != null and session.level <= 1 and session.current_modal == RunSession.Modal.NONE:
		session.start_challenge_orb_run(session.challenge_orb_id)
		_refresh_host()
	if early:
		ended_early.emit()
	else:
		finished.emit()
