class_name TouchPad
extends Control
## On-screen action button with real multi-touch: each finger is tracked by its touch index.
## Emits changed(true) when the first finger goes down and changed(false) when the last one lifts.
## Only shown in debug builds (the released game is voice-only); menus use normal Buttons.

signal changed(pressed: bool)

var caption := ""
var _fingers: Dictionary = {}  # touch index -> true


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _input(event: InputEvent) -> void:
	var t := event as InputEventScreenTouch
	if t == null or not is_visible_in_tree():
		return
	if t.pressed:
		if not _fingers.has(t.index) and get_global_rect().has_point(t.position):
			var was_up := _fingers.is_empty()
			_fingers[t.index] = true
			get_viewport().set_input_as_handled()
			if was_up:
				changed.emit(true)
			queue_redraw()
	elif _fingers.has(t.index):
		_fingers.erase(t.index)
		get_viewport().set_input_as_handled()
		if _fingers.is_empty():
			changed.emit(false)
		queue_redraw()


func is_held() -> bool:
	return not _fingers.is_empty()


func _draw() -> void:
	var held := is_held()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.15, 0.2, 0.3, 0.8 if held else 0.45))
	draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.6), false, 3.0)
	var font := get_theme_default_font()
	var lines := caption.split("\n")
	var line_h := 30.0
	var top := size.y * 0.5 - (lines.size() - 1) * line_h * 0.5
	for i in lines.size():
		draw_string(font, Vector2(0, top + i * line_h + 9.0), lines[i],
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 26, Color(1, 1, 1, 0.95))
