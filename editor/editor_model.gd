class_name EditorModel
extends RefCounted
## Editing logic for the stage editor. No UI here, so tests/test_editor.gd can cover it.
## Cells use the StageData chars: "." empty, "#" solid, "^" spike, "S" start, "G" goal, "K" key, "F" fire pillar.
## Undo: call begin_action() before a change (one drag = one action), then end_action().

const STAGE_COUNT := 23
const MAX_COLS := 800
const UNDO_LIMIT := 200
const EMPTY := "."
const TOOL_CHARS := {"empty": ".", "solid": "#", "spike": "^", "start": "S", "goal": "G", "key": "K", "fire": "F", "checkpoint": "C"}
## Placing one of these moves it: the old one is erased, so there is never more than one.
const UNIQUE_CHARS := ["S", "G"]

var name := ""
var minigame := ""
var rows := PackedStringArray()
var actors: Array[Dictionary] = []
## Set when the stage was loaded from a file and had to be repaired to fit the format.
var notice := ""
## Serialized text as it was last loaded or saved. is_dirty() compares against it.
var saved_text := ""
var _undo: Array = []


static func blank(width: int = StageData.MIN_COLS) -> EditorModel:
	var m := EditorModel.new()
	for y in StageData.ROWS:
		m.rows.append(_fill(EMPTY, width))
	m.saved_text = m.to_text()
	return m


static func from_stage(sd: StageData) -> EditorModel:
	var m := EditorModel.new()
	m.name = sd.name
	m.minigame = sd.minigame
	m.rows = sd.rows.duplicate()
	m.actors = sd.actors.duplicate(true)
	m.saved_text = m.to_text()  # the file as it is; normalize() makes the model dirty if it changes it
	if m.normalize():
		m.notice = "行や幅を形式に合わせて補正しました。保存すると反映されます"
	return m


## Pads or trims rows to ROWS lines of one common width (at least MIN_COLS). Returns true if it changed anything.
func normalize() -> bool:
	var before := rows.duplicate()
	var w := maxi(StageData.MIN_COLS, _longest_row())
	var fixed := PackedStringArray()
	for y in StageData.ROWS:
		var r: String = rows[y] if y < rows.size() else ""
		fixed.append(r + _fill(EMPTY, w - r.length()))
	rows = fixed
	return before != rows


func to_stage() -> StageData:
	var sd := StageData.new()
	sd.name = name
	sd.minigame = minigame
	sd.rows = rows.duplicate()
	sd.actors = actors.duplicate(true)
	return sd


func to_text() -> String:
	return to_stage().to_text()


func width() -> int:
	return rows[0].length() if rows.size() > 0 else 0


func in_bounds(x: int, y: int) -> bool:
	return y >= 0 and y < rows.size() and x >= 0 and x < rows[y].length()


func get_cell(x: int, y: int) -> String:
	return rows[y][x] if in_bounds(x, y) else ""


func count(ch: String) -> int:
	var n := 0
	for r in rows:
		for i in r.length():
			if r[i] == ch:
				n += 1
	return n


## Id of the gimmick character in this cell, "" if none.
func actor_at(x: int, y: int) -> String:
	for a in actors:
		if a["x"] == x and a["y"] == y:
			return a["id"]
	return ""


## Puts a character in the cell ("" removes it). Returns true if something changed.
func set_actor(x: int, y: int, id: String) -> bool:
	if not in_bounds(x, y) or actor_at(x, y) == id:
		return false
	actors = actors.filter(func(a: Dictionary) -> bool: return a["x"] != x or a["y"] != y)
	if id != "":
		actors.append({"id": id, "x": x, "y": y})
	return true


## Returns true if the cell changed. Out-of-bounds cells are ignored.
func set_cell(x: int, y: int, ch: String) -> bool:
	if not in_bounds(x, y) or ch.length() != 1 or get_cell(x, y) == ch:
		return false
	if UNIQUE_CHARS.has(ch):
		for i in rows.size():
			rows[i] = rows[i].replace(ch, EMPTY)
	var r: String = rows[y]
	rows[y] = r.substr(0, x) + ch + r.substr(x + 1)
	return true


func begin_action() -> void:
	_undo.append([rows.duplicate(), actors.duplicate(true)])
	if _undo.size() > UNDO_LIMIT:
		_undo.pop_front()


## Keeps the action on the undo stack only if something changed. Returns true if kept.
func end_action() -> bool:
	if _undo.is_empty():
		return false
	if _undo.back() == [rows, actors]:
		_undo.pop_back()
		return false
	return true


func undo() -> bool:
	if _undo.is_empty():
		return false
	var last: Array = _undo.pop_back()
	rows = last[0]
	actors = last[1]
	return true


func can_undo() -> bool:
	return not _undo.is_empty()


## Changes the width. Growing pads with empty cells. Shrinking is refused if it would cut off a placed cell.
## Returns "" on success, otherwise the reason (in Japanese).
func resize(new_width: int) -> String:
	if new_width < StageData.MIN_COLS or new_width > MAX_COLS:
		return "幅は%d〜%d列の間で指定してください" % [StageData.MIN_COLS, MAX_COLS]
	var old := width()
	if new_width == old:
		return ""
	if new_width < old:
		for r in rows:
			if r.substr(new_width).replace(EMPTY, "").length() > 0:
				return "右端に置いたものがあるため幅を減らせません。先に消してください"
		for a in actors:
			if a["x"] >= new_width:
				return "右端に置いたものがあるため幅を減らせません。先に消してください"
	begin_action()
	for y in rows.size():
		var r: String = rows[y]
		rows[y] = r.substr(0, new_width) if new_width < old else r + _fill(EMPTY, new_width - old)
	end_action()
	return ""


## Problems that would stop test play, in Japanese. Empty when the stage is valid.
func problems() -> PackedStringArray:
	var out := PackedStringArray()
	var err := to_stage().validate()
	if err == "":
		return out
	if err.begins_with("need exactly one S"):
		var s := count("S")
		var g := count("G")
		if s != 1:
			out.append(_count_problem("スタート(S)", s))
		if g != 1:
			out.append(_count_problem("ゴール(G)", g))
		return out
	out.append(describe_error(err))
	return out


## Japanese text for a StageData.validate() message.
static func describe_error(err: String) -> String:
	if err.begins_with("rows must be"):
		return "行数が%d行ではありません" % StageData.ROWS
	if err.begins_with("at least"):
		return "幅は%d列以上必要です" % StageData.MIN_COLS
	if err == "rows differ in length":
		return "行ごとに幅がそろっていません"
	if err.begins_with("unknown char"):
		return "使えない文字があります: " + err.trim_prefix("unknown char ")
	return "検査エラー: " + err


func is_dirty() -> bool:
	return to_text() != saved_text


func mark_saved() -> void:
	saved_text = to_text()


# ---- files ----

const USER_STAGE_DIR := "user://stages"
const PROJECT_STAGE_DIR := "res://stages"


## Where stages are written. The project folder when run from the editor, the user folder in exported builds.
static func stage_dir() -> String:
	return PROJECT_STAGE_DIR if OS.has_feature("editor") else USER_STAGE_DIR


## Files that may hold stage `number`, best first. An exported build's editor saves to user:// but its
## shipped stages are in res://, so loading falls back to the res:// copy (as game/main.gd does).
static func read_candidates(number: int, from_editor: bool) -> Array[String]:
	var file := "stage_%02d.json" % number
	var out: Array[String] = []
	if not from_editor:
		out.append("%s/%s" % [USER_STAGE_DIR, file])
	out.append("%s/%s" % [PROJECT_STAGE_DIR, file])
	return out


static func stage_path(number: int) -> String:
	return "%s/stage_%02d.json" % [stage_dir(), number]


static func display_path(path: String) -> String:
	return ProjectSettings.globalize_path(path)


## Returns the stage for this number. Missing files give a blank stage. "error" is true when the file exists but cannot be read.
static func read_stage(number: int) -> Dictionary:
	var path := ""
	for p in read_candidates(number, OS.has_feature("editor")):
		if FileAccess.file_exists(p):
			path = p
			break
	if path == "":
		return {"model": blank(), "note": "ステージ%d はまだありません。新しく作ります。" % number, "error": false}
	var sd := StageData.load_file(path)
	if sd == null:
		return {"model": blank(), "note": "ファイルを読めませんでした（壊れているかもしれません）: " + display_path(path), "error": true}
	var m := from_stage(sd)
	var note := "読み込みました: " + display_path(path)
	if m.notice != "":
		note += "（" + m.notice + "）"
	return {"model": m, "note": note, "error": false}


## Returns "" on success, otherwise the reason.
static func write_text(path: String, text: String) -> String:
	var derr := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	if derr != OK:
		return "フォルダを作れません: " + error_string(derr)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return "書き込めません: " + error_string(FileAccess.get_open_error())
	f.store_string(text)
	f.close()
	return ""


## Names of res://minigames/*.gd without the extension, sorted.
static func minigame_names() -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at("res://minigames"):
		var base: String = f.trim_suffix(".remap")
		if base.ends_with(".gd"):
			var n := base.get_basename()
			if not out.has(n):
				out.append(n)
	out.sort()
	return out


# ---- helpers ----

func _longest_row() -> int:
	var w := 0
	for r in rows:
		w = maxi(w, r.length())
	return w


static func _fill(ch: String, n: int) -> String:
	var s := ""
	for i in maxi(0, n):
		s += ch
	return s


static func _count_problem(label: String, n: int) -> String:
	if n == 0:
		return "%sがありません。1つ置いてください" % label
	return "%sが%d個あります。1つにしてください" % [label, n]
