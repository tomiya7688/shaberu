# Shared stage file format, used by the game, the editor and the validator.
# JSON: {"name": String, "minigame": String ("" = none), "rows": [String x 18]}
# Cell = 40px. Chars: . empty, # solid, ^ spike, S spawn, G goal, K key (optional).
# S/G/K mark the cell whose BOTTOM edge is the floor the player stands on.
# F fire pillar cell: deadly while on. Cycle 4 s from level start/respawn: on 0-2 s, off 2-4 s.
# C checkpoint: once passed, a fall restarts here instead of at S.
# If any K exists, all keys must be collected before G clears. Falling below the grid is death.
class_name StageData
extends RefCounted

const CELL := 40
const ROWS := 18
const MIN_COLS := 32
const CHARS := ".#^SGKFC"

var name := ""
var minigame := ""
var rows: PackedStringArray = []
## Gimmick characters: [{"id": String, "x": int, "y": int}], cell = where the character's feet are.
var actors: Array[Dictionary] = []

static func from_text(text: String) -> StageData:
	# JSON.new().parse reports bad input through its return value, without logging an ERROR.
	var json := JSON.new()
	var d = json.data if json.parse(text) == OK else null
	if typeof(d) != TYPE_DICTIONARY or typeof(d.get("rows")) != TYPE_ARRAY:
		return null
	var s := StageData.new()
	s.name = str(d.get("name", ""))
	s.minigame = str(d.get("minigame", ""))
	for r in d["rows"]:
		s.rows.append(str(r))
	var list = d.get("actors", [])
	if typeof(list) == TYPE_ARRAY:
		for a in list:
			if typeof(a) == TYPE_DICTIONARY:
				s.actors.append({"id": str(a.get("id", "")), "x": int(a.get("x", -1)), "y": int(a.get("y", -1))})
	return s

static func load_file(path: String) -> StageData:
	return from_text(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null

func to_text() -> String:
	var d := {"name": name, "minigame": minigame, "rows": Array(rows)}
	if not actors.is_empty():
		d["actors"] = actors
	return JSON.stringify(d, "  ")

func width() -> int:
	return rows[0].length() if rows.size() > 0 else 0

# Returns "" when valid, else the reason.
func validate() -> String:
	if rows.size() != ROWS:
		return "rows must be %d" % ROWS
	if width() < MIN_COLS:
		return "at least %d columns" % MIN_COLS
	for r in rows:
		if r.length() != width():
			return "rows differ in length"
		for c in r:
			if not CHARS.contains(c):
				return "unknown char " + c
	if cells("S").size() != 1 or cells("G").size() != 1:
		return "need exactly one S and one G"
	for a in actors:
		if not GimmickRegistry.has(a["id"]):
			return "unknown actor " + str(a["id"])
		if a["x"] < 0 or a["x"] >= width() or a["y"] < 0 or a["y"] >= ROWS:
			return "actor out of range " + str(a["id"])
	return ""

func cells(ch: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in rows.size():
		for x in rows[y].length():
			if rows[y][x] == ch:
				out.append(Vector2i(x, y))
	return out

# World position of a player's feet standing in this cell.
static func feet(cell: Vector2i) -> Vector2:
	return Vector2((cell.x + 0.5) * CELL, (cell.y + 1) * CELL)
