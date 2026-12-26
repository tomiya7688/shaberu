# Tests for game/stage_fx.gd (jump puff, goal, fall and key effects). Effects are drawing only and must end.
# Each test_* returns "" on pass or a failure message. The node is never added to the tree.
extends RefCounted

const StageFxScript := preload("res://game/stage_fx.gd")


func test_effects_appear_and_end() -> String:
	var fx = StageFxScript.new()
	fx.puff(Vector2.ZERO)
	fx.celebrate(Vector2.ZERO)
	fx.death(Vector2.ZERO)
	fx.sparkle(Vector2.ZERO)
	var started: int = fx.effect_count()
	fx._process(0.1)
	var mid: int = fx.effect_count()
	fx._process(10.0)
	var ended: int = fx.effect_count()
	fx.free()
	if started < 30:
		return "each effect should add particles, got %d" % started
	if mid == 0 or mid > started:
		return "effects should still be playing after 0.1 s, got %d then %d" % [started, mid]
	if ended != 0:
		return "effects must end on their own, %d left" % ended
	return ""


func test_clear_forgets_everything() -> String:
	var fx = StageFxScript.new()
	fx.death(Vector2(10, 10))
	fx.clear()
	var n: int = fx.effect_count()
	fx.free()
	return "" if n == 0 else "clear() should remove all effects, %d left" % n


func test_effects_are_drawing_only() -> String:
	# Effects move only their own particles: a stage cell or the player is never touched.
	var fx = StageFxScript.new()
	fx.celebrate(Vector2(100, 100))
	fx._process(0.2)
	var ok: bool = fx.position == Vector2.ZERO and fx.scale == Vector2.ONE
	fx.free()
	return "" if ok else "the effect node must not move or scale itself"
