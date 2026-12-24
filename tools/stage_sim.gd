# Headless model of game/player.gd on a stage grid. Used by tools/validate_stages.gd.
# One decision = 1/30 s (one voice command slot). Physics runs at 1/60 s (two ticks per decision).
# Grid rules follow game/stage_data.gd: 40 px cells, '#' solid, '^' spike, K keys, G goal.
# The feet are the bottom-centre of a 40 px wide box; the box's bottom edge is the feet.
extends RefCounted

const CELL := 40.0
const SPEED := 220.0
const GRAVITY := 1400.0
const HALF_W := 20.0
const STAND_H := 60.0
const CROUCH_H := 30.0
const DT := 1.0 / 60.0
const TICKS_PER_DECISION := 2
const EPS := 0.000001

## Fire pillar 'F': deadly while on. Clock starts at level start/respawn: on 0-2 s, off 2-4 s, repeating.
const FIRE_PERIOD_TICKS := 240
const FIRE_ON_TICKS := 120
const KIND_SOLID := 0
const KIND_SPIKE := 1
const KIND_FIRE := 2

## Two jumps: あ = small (rise ~63 px), ん = big (rise ~137 px). Both only from the floor.
const SMALL_JUMP_VELOCITY := -420.0
const BIG_JUMP_VELOCITY := -620.0

enum Act { NONE, JUMP_SMALL, JUMP_BIG, TURN, CROUCH_ON, CROUCH_OFF, STOP_ON, STOP_OFF }
const ACT_NAMES := ["none", "jump_small", "jump_big", "turn", "crouch_on", "crouch_off", "stop_on", "stop_off"]
const ACT_COUNT := 8


class Level extends RefCounted:
	var rows_n := 0
	var cols := 0
	var solid := PackedByteArray()
	var spike := PackedByteArray()
	var fire := PackedByteArray()
	var keys: Array[Vector2i] = []
	var goal := Vector2i(-1, -1)
	var spawn := Vector2i(-1, -1)
	var all_keys := 0
	var has_fire := false

	# Outside the grid sideways counts as wall; below it is open air (a fall); above it is open sky.
	func is_solid(c: int, r: int) -> bool:
		if r < 0 or r >= rows_n:
			return false
		if c < 0 or c >= cols:
			return true
		return solid[r * cols + c] == 1

	func is_spike(c: int, r: int) -> bool:
		if r < 0 or r >= rows_n or c < 0 or c >= cols:
			return false
		return spike[r * cols + c] == 1

	func is_fire(c: int, r: int) -> bool:
		if r < 0 or r >= rows_n or c < 0 or c >= cols:
			return false
		return fire[r * cols + c] == 1


class Body extends RefCounted:
	var fx := 0.0
	var fy := 0.0
	var vy := 0.0
	var dir := 1
	var crouch := false
	var stand_req := false
	var stopped := false
	var on_floor := false
	var keys := 0
	## Physics ticks elapsed since level start/respawn. Drives the fire clock.
	var ticks := 0
	var dead := false
	var cleared := false

	func copy() -> Body:
		var b := Body.new()
		b.fx = fx
		b.fy = fy
		b.vy = vy
		b.dir = dir
		b.crouch = crouch
		b.stand_req = stand_req
		b.stopped = stopped
		b.on_floor = on_floor
		b.keys = keys
		b.ticks = ticks
		b.dead = dead
		b.cleared = cleared
		return b

	# Quantised state for duplicate detection. Only used to prune the search, never to report a path.
	# Pruning key only: positions to 1 px, speed to 8 px/s. Stages with fire add the fire phase,
	# since states at different phases behave differently. Solutions are re-simulated exactly.
	func key(with_phase: bool) -> String:
		var phase := (ticks % FIRE_PERIOD_TICKS) / 8 if with_phase else 0
		return "%d|%d|%d|%d|%d|%d|%d|%d|%d|%d" % [roundi(fx / 4.0), roundi(fy), roundi(vy / 16.0),
				dir, int(crouch), int(stand_req), int(stopped), int(on_floor), keys, phase]


static func make_level(sd: StageData) -> Level:
	var lv := Level.new()
	lv.rows_n = sd.rows.size()
	lv.cols = sd.width()
	var n := lv.rows_n * lv.cols
	lv.solid.resize(n)
	lv.solid.fill(0)
	lv.spike.resize(n)
	lv.spike.fill(0)
	lv.fire.resize(n)
	lv.fire.fill(0)
	for r in lv.rows_n:
		for c in lv.cols:
			var ch := sd.rows[r][c]
			var idx := r * lv.cols + c
			if ch == "#":
				lv.solid[idx] = 1
			elif ch == "^":
				lv.spike[idx] = 1
			elif ch == "F":
				lv.fire[idx] = 1
			elif ch == "K":
				lv.keys.append(Vector2i(c, r))
			elif ch == "S":
				lv.spawn = Vector2i(c, r)
			elif ch == "G":
				lv.goal = Vector2i(c, r)
	lv.all_keys = (1 << lv.keys.size()) - 1
	for r in sd.rows:
		if r.contains("F"):
			lv.has_fire = true
	return lv


static func spawn_body(lv: Level) -> Body:
	var b := Body.new()
	b.fx = (lv.spawn.x + 0.5) * CELL
	b.fy = (lv.spawn.y + 1) * CELL
	b.on_floor = _grounded(lv, b)
	return b


static func _h(b: Body) -> float:
	return CROUCH_H if b.crouch else STAND_H


# True if the box (feet at fx, fy; height h) strictly overlaps a cell of the given kind.
static func _hits(lv: Level, fx: float, fy: float, h: float, kind: int) -> bool:
	var c0 := floori((fx - HALF_W + EPS) / CELL)
	var c1 := floori((fx + HALF_W - EPS) / CELL)
	var r0 := floori((fy - h + EPS) / CELL)
	var r1 := floori((fy - EPS) / CELL)
	for c in range(c0, c1 + 1):
		for r in range(r0, r1 + 1):
			if kind == KIND_SOLID:
				if lv.is_solid(c, r):
					return true
			elif kind == KIND_SPIKE:
				if lv.is_spike(c, r):
					return true
			elif lv.is_fire(c, r):
				return true
	return false


# Fire is on during the first 2 s of each 4 s cycle, counted in physics ticks from level start.
static func fire_on(ticks: int) -> bool:
	return (ticks % FIRE_PERIOD_TICKS) < FIRE_ON_TICKS


# Standing on a solid row directly under the feet.
static func _grounded(lv: Level, b: Body) -> bool:
	var fr := b.fy / CELL
	var rr := roundi(fr)
	if absf(fr - rr) > EPS:
		return false
	var c0 := floori((b.fx - HALF_W + EPS) / CELL)
	var c1 := floori((b.fx + HALF_W - EPS) / CELL)
	for c in range(c0, c1 + 1):
		if lv.is_solid(c, rr):
			return true
	return false


static func _move_x(lv: Level, b: Body, dx: float) -> void:
	var h := _h(b)
	var nx := b.fx + dx
	if not _hits(lv, nx, b.fy, h, KIND_SOLID):
		b.fx = nx
		return
	# Walls stop you: place the box touching the blocking cell edge. Direction is not changed.
	if dx > 0.0:
		nx = floori((nx + HALF_W - EPS) / CELL) * CELL - HALF_W
	else:
		nx = (floori((nx - HALF_W + EPS) / CELL) + 1) * CELL + HALF_W
	if (dx > 0.0 and nx < b.fx) or (dx < 0.0 and nx > b.fx) or _hits(lv, nx, b.fy, h, KIND_SOLID):
		nx = b.fx
	b.fx = nx


static func _move_y(lv: Level, b: Body) -> void:
	var h := _h(b)
	var ny := b.fy + b.vy * DT
	if not _hits(lv, b.fx, ny, h, KIND_SOLID):
		b.fy = ny
		return
	if b.vy > 0.0:
		# Landed: feet snap to the top edge of the solid row they entered.
		b.fy = floori((ny - EPS) / CELL) * CELL
	else:
		# Head hit a ceiling: top snaps to the bottom edge of the solid row it entered.
		b.fy = (floori((ny - h + EPS) / CELL) + 1) * CELL + h
	b.vy = 0.0


static func _collect(lv: Level, b: Body) -> void:
	var cc := floori(b.fx / CELL)
	var rr := floori((b.fy - 1.0) / CELL)
	for i in lv.keys.size():
		var k := lv.keys[i]
		if k.x == cc and k.y == rr:
			b.keys |= (1 << i)
	if lv.goal.x == cc and lv.goal.y == rr and b.keys == lv.all_keys:
		b.cleared = true


# One physics tick. Mirrors Player.tick() followed by move_and_slide().
static func _tick(lv: Level, b: Body) -> void:
	if b.stand_req and b.crouch and not _hits(lv, b.fx, b.fy, STAND_H, KIND_SOLID):
		b.crouch = false
		b.stand_req = false
	var floor_contact := b.on_floor
	b.vy += GRAVITY * DT
	if floor_contact and b.vy > 0.0:
		b.vy = 0.0
	# Stop (ん) freezes horizontal movement only; gravity still applies.
	_move_x(lv, b, 0.0 if b.stopped else b.dir * SPEED * DT)
	_move_y(lv, b)
	b.on_floor = _grounded(lv, b)
	b.ticks += 1
	if b.fy > lv.rows_n * CELL or _hits(lv, b.fx, b.fy, _h(b), KIND_SPIKE):
		b.dead = true
		return
	if fire_on(b.ticks) and _hits(lv, b.fx, b.fy, _h(b), KIND_FIRE):
		b.dead = true
		return
	_collect(lv, b)


# One decision slot: apply the voice command, then two physics ticks.
static func slot(lv: Level, b: Body, act: int) -> void:
	match act:
		Act.JUMP_SMALL:
			if b.on_floor:
				b.vy = SMALL_JUMP_VELOCITY
				b.on_floor = false
		Act.JUMP_BIG:
			if b.on_floor:
				b.vy = BIG_JUMP_VELOCITY
				b.on_floor = false
		Act.TURN:
			b.dir = -b.dir
		Act.CROUCH_ON:
			b.crouch = true
			b.stand_req = false
		Act.CROUCH_OFF:
			b.stand_req = true
			if b.crouch and not _hits(lv, b.fx, b.fy, STAND_H, KIND_SOLID):
				b.crouch = false
				b.stand_req = false
		Act.STOP_ON:
			b.stopped = true
		Act.STOP_OFF:
			b.stopped = false
	for i in TICKS_PER_DECISION:
		if b.dead or b.cleared:
			return
		_tick(lv, b)


# Plays a full action list (one entry per slot). Returns {cleared, slot, dead}.
static func simulate(lv: Level, acts: Array) -> Dictionary:
	var b := spawn_body(lv)
	for s in acts.size():
		slot(lv, b, acts[s])
		if b.dead:
			return {"cleared": false, "slot": s, "dead": true}
		if b.cleared:
			return {"cleared": true, "slot": s, "dead": false}
	return {"cleared": false, "slot": acts.size(), "dead": false}


# Breadth-first search over decision slots with a visited set (state + fire phase when present).
# BFS returns a run with the fewest inputs and the earliest clear, which keeps timing margins honest.
# Returns one action per slot up to the first clearing slot (Act.NONE = idle), or [] if nothing clears
# within max_slots.
static func solve(lv: Level, max_slots: int) -> Array:
	var parent := PackedInt32Array([-1])
	var act_of := PackedInt32Array([0])
	var phased := lv.has_fire
	var start := spawn_body(lv)
	var seen := {start.key(phased): true}
	var frontier: Array = [[start, 0]]
	var order := [Act.NONE, Act.JUMP_BIG, Act.JUMP_SMALL, Act.TURN, Act.CROUCH_ON, Act.CROUCH_OFF, Act.STOP_ON, Act.STOP_OFF]
	for _s in max_slots:
		var nxt: Array = []
		for item in frontier:
			var b0: Body = item[0]
			for a in order:
				if _is_noop(b0, a):
					continue
				var b: Body = b0.copy()
				slot(lv, b, a)
				if b.dead:
					continue
				parent.append(item[1])
				act_of.append(a)
				var id := parent.size() - 1
				if b.cleared:
					return _path_of(parent, act_of, id)
				var k := b.key(phased)
				if seen.has(k):
					continue
				seen[k] = true
				nxt.append([b, id])
		frontier = nxt
		if frontier.is_empty():
			break
	return []


# An input that changes nothing (jump in the air, stop while not stopped, ...) is never a real command.
static func _is_noop(b: Body, act: int) -> bool:
	match act:
		Act.JUMP_SMALL, Act.JUMP_BIG:
			return not b.on_floor
		Act.CROUCH_ON:
			return b.crouch
		Act.CROUCH_OFF:
			return not b.crouch and not b.stand_req
		Act.STOP_ON:
			return b.stopped
		Act.STOP_OFF:
			return not b.stopped
	return false


static func _path_of(parent: PackedInt32Array, act_of: PackedInt32Array, id: int) -> Array:
	var out: Array = []
	while parent[id] != -1:
		out.push_front(act_of[id])
		id = parent[id]
	return out


# Timing margin for one input: how many consecutive decision positions around its slot still clear
# when only that input is moved (the others stay where they are). Counts the slot itself.
static func window_slots(lv: Level, path: Array, idx: int, max_shift: int) -> int:
	var base := path.duplicate()
	base.append_array(range(max_shift + 2).map(func(_i: int) -> int: return 0))
	var act: int = base[idx]
	var lo := 0
	for d in range(-1, -max_shift - 1, -1):
		if _shift_clears(lv, base, idx, act, d):
			lo = d
		else:
			break
	var hi := 0
	for d in range(1, max_shift + 1):
		if _shift_clears(lv, base, idx, act, d):
			hi = d
		else:
			break
	return hi - lo + 1


static func _shift_clears(lv: Level, base: Array, idx: int, act: int, d: int) -> bool:
	var t := idx + d
	if t < 0 or t >= base.size() or base[t] != 0:
		return false
	var p := base.duplicate()
	p[idx] = 0
	p[t] = act
	return simulate(lv, p)["cleared"]


# Returns {ok, worst_slots, worst_index} for a clearing path. ok requires every input to keep
# clearing across at least min_slots consecutive decision positions.
static func check_margin(lv: Level, path: Array, min_slots: int, max_shift: int) -> Dictionary:
	var worst := 1 << 30
	var worst_i := -1
	for i in path.size():
		if path[i] == Act.NONE:
			continue
		var w := window_slots(lv, path, i, max_shift)
		if w < worst:
			worst = w
			worst_i = i
	return {"ok": worst >= min_slots, "worst_slots": worst, "worst_index": worst_i}


# The breadth-first path puts every input at the earliest slot that clears, which sits on the edge of
# its timing window. Move each input to the middle of the range where it still clears (others fixed),
# repeated a few rounds. The result is trimmed to the clearing slot. Returns [] if the path does not clear.
static func centre(lv: Level, path: Array, rounds: int, reach: int) -> Array:
	var p := path.duplicate()
	p.append_array(range(reach + 2).map(func(_i: int) -> int: return 0))
	for _r in rounds:
		for i in p.size():
			if p[i] == 0:
				continue
			var act: int = p[i]
			var lo := 0
			for d in range(-1, -reach - 1, -1):
				if _shift_clears(lv, p, i, act, d):
					lo = d
				else:
					break
			var hi := 0
			for d in range(1, reach + 1):
				if _shift_clears(lv, p, i, act, d):
					hi = d
				else:
					break
			var mid := floori((lo + hi) / 2.0)
			if mid != 0 and _shift_clears(lv, p, i, act, mid):
				p[i] = 0
				p[i + mid] = act
	var r := simulate(lv, p)
	if not r["cleared"]:
		return []
	return p.slice(0, r["slot"] + 1)
