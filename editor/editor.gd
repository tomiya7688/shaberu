extends Control
## Stage editor for a non-programmer. All UI text is Japanese. Editing rules live in editor_model.gd.
## Left drag paints the selected tool, right drag erases. Ctrl+S save, Ctrl+Z undo, F5 test play.

const MAIN_SCENE := "res://game/main.tscn"
const MAIN_SCRIPT := "res://game/main.gd"
const CELL_PX := 30
const SCROLL_STEP := 3
const KEY_SCROLL_STEP := 2
const TOOL_ORDER := ["empty", "solid", "spike", "start", "goal", "key", "fire", "actor", "checkpoint"]
const TOOL_LABELS := {
	"empty": "空（消しゴム）", "solid": "床", "spike": "トゲ",
	"start": "スタート (S)", "goal": "ゴール (G)", "key": "鍵 (K)", "fire": "火柱 (F)",
	"actor": "キャラ",
	"checkpoint": "中間地点 (C)",
}
const COLOR_BG := Color(0.10, 0.12, 0.20)
const COLOR_GRID := Color(1, 1, 1, 0.08)
const COLOR_SOLID := Color(0.30, 0.45, 0.35)
const COLOR_SPIKE := Color(0.85, 0.25, 0.25)
const COLOR_START := Color(0.35, 0.85, 0.45)
const COLOR_GOAL := Color(0.95, 0.85, 0.20)
const COLOR_KEY := Color(1.0, 0.75, 0.10)
const COLOR_CHECKPOINT := Color(0.3, 0.9, 0.5)
const COLOR_FIRE := Color(1.0, 0.45, 0.10)
const COLOR_ERROR := Color(1.0, 0.45, 0.45)

## The editor scene is freed while test play runs, so the session lives in statics.
static var _kept_model: EditorModel = null
static var _kept_stage_no := 1

var _model: EditorModel
var _stage_no := 1
var _tool := "solid"
var _actor_opt: OptionButton
var _scroll := 0
var _stroke := ""  # "" = no stroke, otherwise "paint" or "erase"
var _last_cell := Vector2i(-1, -1)
var _hover := Vector2i(-1, -1)
## Action to run after the user confirms discarding unsaved edits.
var _pending := Callable()

var _tool_buttons: Array[Button] = []
var _map: Control
var _hbar: HScrollBar
var _stage_spin: SpinBox
var _width_spin: SpinBox
var _name_edit: LineEdit
var _minigame_opt: OptionButton
var _status: Label
var _path_label: Label
var _confirm: ConfirmationDialog
var _alert: AcceptDialog


func _ready() -> void:
	_build_ui()
	get_tree().set_auto_accept_quit(false)  # so closing the window can ask about unsaved edits
	if _kept_model != null:
		_model = _kept_model
		_stage_no = _kept_stage_no
		_set_status("テストプレイから戻りました。編集中のステージを復元しました。")
		_refresh_all()
	else:
		_load_stage(1)


func _exit_tree() -> void:
	_kept_model = _model
	_kept_stage_no = _stage_no
	var tree := get_tree()
	if tree != null:
		tree.set_auto_accept_quit(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_guard_discard(func() -> void: get_tree().quit())


# ---- UI construction ----

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var bar := HBoxContainer.new()
	root.add_child(bar)
	bar.add_child(_label("ステージ"))
	_stage_spin = _spin(1, EditorModel.STAGE_COUNT, 90)
	_stage_spin.value_changed.connect(_on_stage_spin_changed)
	bar.add_child(_stage_spin)
	bar.add_child(_label("名前"))
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "ステージ名"
	_name_edit.custom_minimum_size.x = 150
	_name_edit.text_changed.connect(_on_name_changed)
	bar.add_child(_name_edit)
	bar.add_child(_label("ミニゲーム"))
	_minigame_opt = OptionButton.new()
	_minigame_opt.item_selected.connect(_on_minigame_selected)
	bar.add_child(_minigame_opt)
	bar.add_child(_label("幅"))
	_width_spin = _spin(StageData.MIN_COLS, EditorModel.MAX_COLS, 90)
	_width_spin.value_changed.connect(_on_width_changed)
	bar.add_child(_width_spin)
	bar.add_child(_button("元に戻す", _do_undo))
	bar.add_child(_button("保存", _save))
	bar.add_child(_button("読込", _on_reload_pressed))
	bar.add_child(_button("テストプレイ", _test_play))

	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(mid)

	var palette := VBoxContainer.new()
	palette.custom_minimum_size.x = 180
	mid.add_child(palette)
	palette.add_child(_label("道具（数字キー 1〜9）"))
	var group := ButtonGroup.new()
	for i in TOOL_ORDER.size():
		var key: String = TOOL_ORDER[i]
		var b := Button.new()
		b.text = "%d. %s" % [i + 1, TOOL_LABELS[key]]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = key == _tool
		b.custom_minimum_size.y = 46
		b.pressed.connect(_on_tool_pressed.bind(key))
		palette.add_child(b)
		_tool_buttons.append(b)

	_actor_opt = OptionButton.new()
	for id in GimmickRegistry.ids():
		_actor_opt.add_item("%d. %s" % [_actor_opt.item_count + 1, GimmickRegistry.title(id)])
		_actor_opt.set_item_metadata(_actor_opt.item_count - 1, id)
	_actor_opt.item_selected.connect(func(_i: int) -> void: _select_tool_index(TOOL_ORDER.find("actor")))
	palette.add_child(_actor_opt)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(right)
	_map = Control.new()
	_map.mouse_filter = Control.MOUSE_FILTER_STOP
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map.custom_minimum_size = Vector2(0, StageData.ROWS * CELL_PX)
	_map.clip_contents = true
	_map.draw.connect(_draw_map)
	_map.gui_input.connect(_on_map_input)
	_map.resized.connect(_update_hbar)
	right.add_child(_map)
	_hbar = HScrollBar.new()
	_hbar.step = 1
	_hbar.value_changed.connect(_on_hbar_changed)
	right.add_child(_hbar)

	_status = _label("")
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_status)
	_path_label = _label("")
	root.add_child(_path_label)
	root.add_child(_label("左ドラッグ: 置く　右ドラッグ: 消す　ホイール / ← → : 横に動かす　"
		+ "Ctrl+Z: 元に戻す　Ctrl+S: 保存　F5: テストプレイ"))

	_confirm = ConfirmationDialog.new()
	_confirm.title = "確認"
	_confirm.dialog_text = "保存していない変更があります。破棄しますか？"
	_confirm.ok_button_text = "破棄する"
	_confirm.cancel_button_text = "やめる"
	_confirm.confirmed.connect(_on_discard_confirmed)
	_confirm.canceled.connect(_on_discard_canceled)
	add_child(_confirm)

	_alert = AcceptDialog.new()
	_alert.title = "テストプレイできません"
	add_child(_alert)


func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	return b


func _spin(lo: int, hi: int, min_w: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 1
	s.allow_greater = false
	s.allow_lesser = false
	s.custom_minimum_size.x = min_w
	return s


# ---- state changes ----

## Runs action now, or after the user agrees to discard unsaved edits.
func _guard_discard(action: Callable) -> void:
	if _model.is_dirty():
		_pending = action
		_confirm.popup_centered()
	else:
		action.call()


func _on_discard_confirmed() -> void:
	var action := _pending
	_pending = Callable()
	if action.is_valid():
		action.call()


func _on_discard_canceled() -> void:
	_pending = Callable()
	_stage_spin.set_value_no_signal(_stage_no)


func _load_stage(n: int) -> void:
	_stage_no = n
	var r := EditorModel.read_stage(n)
	_model = r["model"]
	_set_status(r["note"], r["error"])
	_refresh_all()


func _save() -> void:
	var path := EditorModel.stage_path(_stage_no)
	var err := EditorModel.write_text(path, _model.to_text())
	if err != "":
		_set_status("保存できませんでした: " + err, true)
		return
	_model.mark_saved()
	_set_status("保存しました: " + EditorModel.display_path(path))
	_refresh_path()


func _do_undo() -> void:
	if _model.undo():
		_set_status("元に戻しました")
		_refresh_after_edit()
	else:
		_set_status("これ以上元に戻せません")


func _test_play() -> void:
	var probs := _model.problems()
	if not probs.is_empty():
		_show_alert("次を直してからテストプレイしてください:\n・" + "\n・".join(probs))
		return
	var script := load(MAIN_SCRIPT) as GDScript
	if script == null or not _has_static_var(script, "test_stage"):
		_show_alert("game/main.gd に test_stage がありません。テストプレイできません。")
		return
	script.set("test_stage", _model.to_stage())
	get_tree().change_scene_to_file(MAIN_SCENE)


func _has_static_var(script: GDScript, var_name: String) -> bool:
	for p in script.get_property_list():
		if p["name"] == var_name:
			return true
	return false


func _show_alert(msg: String) -> void:
	_alert.dialog_text = msg
	_alert.popup_centered(Vector2i(560, 220))


# ---- UI events ----

func _on_stage_spin_changed(v: float) -> void:
	var n := int(v)
	if n == _stage_no:
		return
	_guard_discard(func() -> void: _load_stage(n))


func _on_reload_pressed() -> void:
	_guard_discard(func() -> void: _load_stage(_stage_no))


func _on_name_changed(t: String) -> void:
	_model.name = t
	_refresh_path()


func _on_minigame_selected(i: int) -> void:
	_model.minigame = str(_minigame_opt.get_item_metadata(i))
	_refresh_path()


func _on_width_changed(v: float) -> void:
	if int(v) == _model.width():
		return
	var err := _model.resize(int(v))
	if err != "":
		_set_status(err, true)
	else:
		_set_status("幅を %d 列にしました" % _model.width())
	_refresh_after_edit()


func _on_tool_pressed(key: String) -> void:
	_tool = key


func _on_hbar_changed(v: float) -> void:
	_set_scroll(int(v))


func _on_map_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_scroll_by(-SCROLL_STEP)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_scroll_by(SCROLL_STEP)
		elif mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_start_stroke("paint" if mb.button_index == MOUSE_BUTTON_LEFT else "erase", _cell_at(mb.position))
			else:
				_end_stroke()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_hover = _cell_at(mm.position)
		if _stroke != "":
			_paint_line(_last_cell, _hover)
			_last_cell = _hover
		_map.queue_redraw()


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	# While a text box has focus, let it keep the keys (typing, its own undo, caret movement).
	var typing := get_viewport().gui_get_focus_owner() is LineEdit
	var handled := true
	if k.keycode == KEY_F5:
		_test_play()
	elif k.keycode == KEY_S and k.ctrl_pressed:
		_save()
	elif k.keycode == KEY_Z and k.ctrl_pressed and not typing:
		_do_undo()
	elif k.keycode == KEY_LEFT and not typing:
		_scroll_by(-KEY_SCROLL_STEP)
	elif k.keycode == KEY_RIGHT and not typing:
		_scroll_by(KEY_SCROLL_STEP)
	elif k.keycode >= KEY_1 and k.keycode < KEY_1 + TOOL_ORDER.size() and not typing:
		_select_tool_index(k.keycode - KEY_1)
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()


func _select_tool_index(i: int) -> void:
	_tool_buttons[i].button_pressed = true
	_on_tool_pressed(TOOL_ORDER[i])


# ---- painting ----

func _cell_at(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / CELL_PX) + _scroll, floori(pos.y / CELL_PX))


func _start_stroke(kind: String, cell: Vector2i) -> void:
	_stroke = kind
	_model.begin_action()
	_last_cell = cell
	_paint_line(cell, cell)


func _end_stroke() -> void:
	if _stroke == "":
		return
	_stroke = ""
	_model.end_action()
	_refresh_after_edit()


func _paint_line(a: Vector2i, b: Vector2i) -> void:
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y))
	for i in range(steps + 1):
		var t := 0.0 if steps == 0 else float(i) / steps
		_paint_cell(Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t))))
	_map.queue_redraw()


func _paint_cell(c: Vector2i) -> void:
	if _stroke == "erase":
		_model.set_cell(c.x, c.y, EditorModel.EMPTY)
		_model.set_actor(c.x, c.y, "")
	elif _tool == "actor":
		_model.set_actor(c.x, c.y, str(_actor_opt.get_item_metadata(_actor_opt.selected)))
	else:
		_model.set_cell(c.x, c.y, EditorModel.TOOL_CHARS[_tool])


# ---- scrolling ----

func _visible_cols() -> int:
	return maxi(1, floori(_map.size.x / CELL_PX))


func _max_scroll() -> int:
	return maxi(0, _model.width() - _visible_cols())


func _scroll_by(d: int) -> void:
	_set_scroll(_scroll + d)


func _set_scroll(v: int) -> void:
	_scroll = clampi(v, 0, _max_scroll())
	_hbar.set_value_no_signal(_scroll)
	_map.queue_redraw()


func _update_hbar() -> void:
	if _model == null:
		return
	_hbar.min_value = 0
	_hbar.max_value = _model.width()
	_hbar.page = _visible_cols()
	_set_scroll(_scroll)


# ---- drawing ----

func _draw_map() -> void:
	if _model == null:
		return
	var font := get_theme_default_font()
	_map.draw_rect(Rect2(Vector2.ZERO, _map.size), COLOR_BG)
	var last := mini(_scroll + _visible_cols() + 1, _model.width())
	for x in range(_scroll, last):
		var sx := (x - _scroll) * CELL_PX
		for y in StageData.ROWS:
			var origin := Vector2(sx, y * CELL_PX)
			_draw_cell(origin, _model.get_cell(x, y), font)
			_map.draw_rect(Rect2(origin, Vector2(CELL_PX, CELL_PX)), COLOR_GRID, false)
		if x % 10 == 0:
			_map.draw_string(font, Vector2(sx + 3, 14), str(x), HORIZONTAL_ALIGNMENT_LEFT, -1, 12,
				Color(1, 1, 1, 0.6))
	if _hover.x >= _scroll and _hover.x < last and _hover.y >= 0 and _hover.y < StageData.ROWS:
		var hp := Vector2((_hover.x - _scroll) * CELL_PX, _hover.y * CELL_PX)
		_map.draw_rect(Rect2(hp, Vector2(CELL_PX, CELL_PX)), Color(1, 1, 1, 0.7), false, 2.0)


func _draw_cell(origin: Vector2, ch: String, font: Font) -> void:
	var rect := Rect2(origin, Vector2(CELL_PX, CELL_PX))
	match ch:
		"#":
			_map.draw_rect(rect, COLOR_SOLID)
		"^":
			_map.draw_colored_polygon(PackedVector2Array([
				origin + Vector2(0, CELL_PX), origin + Vector2(CELL_PX * 0.5, CELL_PX * 0.2),
				origin + Vector2(CELL_PX, CELL_PX)]), COLOR_SPIKE)
		"S":
			_draw_marker(rect, COLOR_START, "S", font)
		"G":
			_draw_marker(rect, COLOR_GOAL, "G", font)
		"K":
			_map.draw_circle(origin + Vector2(CELL_PX, CELL_PX) * 0.5, CELL_PX * 0.4, COLOR_KEY)
			_draw_letter(origin, "K", font)
		"F":
			_draw_marker(rect, COLOR_FIRE, "F", font)
		"C":
			_draw_marker(rect, COLOR_CHECKPOINT, "C", font)


func _draw_marker(rect: Rect2, color: Color, letter: String, font: Font) -> void:
	_map.draw_rect(rect.grow(-2), color)
	_draw_letter(rect.position, letter, font)


func _draw_letter(origin: Vector2, letter: String, font: Font) -> void:
	_map.draw_string(font, origin + Vector2(0, CELL_PX - 9), letter, HORIZONTAL_ALIGNMENT_CENTER, CELL_PX, 18,
		Color.BLACK)


# ---- refresh ----

func _refresh_all() -> void:
	_stage_spin.set_value_no_signal(_stage_no)
	_width_spin.set_value_no_signal(_model.width())
	_name_edit.text = _model.name
	_fill_minigames()
	_update_hbar()
	_refresh_path()
	_map.queue_redraw()


func _refresh_after_edit() -> void:
	_width_spin.set_value_no_signal(_model.width())
	_update_hbar()
	_refresh_path()
	_map.queue_redraw()


func _refresh_path() -> void:
	var path := EditorModel.stage_path(_stage_no)
	var dirty := _model.is_dirty()
	_path_label.text = "保存先: %s%s" % [EditorModel.display_path(path), "　※保存していない変更があります" if dirty else ""]
	_path_label.modulate = COLOR_ERROR if dirty else Color.WHITE


func _fill_minigames() -> void:
	_minigame_opt.clear()
	var installed := EditorModel.minigame_names()
	_minigame_opt.add_item("なし")
	_minigame_opt.set_item_metadata(0, "")
	var sel := 0
	var names := installed.duplicate()
	if _model.minigame != "" and not names.has(_model.minigame):
		names.append(_model.minigame)
	for n in names:
		var text: String = n if installed.has(n) else n + "（見つかりません）"
		_minigame_opt.add_item(text)
		var i := _minigame_opt.item_count - 1
		_minigame_opt.set_item_metadata(i, n)
		if n == _model.minigame:
			sel = i
	_minigame_opt.select(sel)


func _set_status(msg: String, is_error := false) -> void:
	_status.text = msg
	_status.modulate = COLOR_ERROR if is_error else Color.WHITE
