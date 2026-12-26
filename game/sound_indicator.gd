class_name SoundIndicator
extends Control
## Tester feedback on the HUD: the sound the recogniser just heard (a large kana that fades out) and a small
## microphone level meter with a peak marker. Display only: it changes no input or game state.
## It listens to VoiceInput.sound, which is the state machine behind every recogniser (fallback or calibrated),
## and reads VoiceInput.loudness each frame, so it works with whichever classifier is active.

## Sound label -> the kana shown for it (the labels are the ones VoiceInput emits).
const KANA := {
	&"a": "あ", &"i": "い", &"u": "う", &"e": "え", &"o": "お",
	&"ya": "や", &"yu": "ゆ", &"yo": "よ", &"n": "ん", &"shi": "し",
}
## Seconds the kana stays fully visible after its sound ends, then it fades out over FADE_SECONDS.
const HOLD_SECONDS := 0.6
const FADE_SECONDS := 0.9
## Meter scale: RMS at or below this many dB is an empty meter, full scale (0 dB) is a full one.
const METER_FLOOR_DB := -60.0
## The peak marker falls back this many meter units per second.
const PEAK_FALL_PER_SECOND := 0.6
const SIZE := Vector2(240, 330)

const PANEL_COLOR := Color(0.05, 0.06, 0.12, 0.55)
const KANA_COLOR := Color(1.0, 0.95, 0.55)
const TEXT_COLOR := Color(0.9, 0.92, 1.0, 0.9)
const METER_BG := Color(0.0, 0.0, 0.0, 0.5)
const METER_LOW := Color(0.35, 0.85, 0.45)
const METER_HIGH := Color(1.0, 0.7, 0.2)

## The sound last heard (pressed or released). &"" until the first sound.
var current_label: StringName = &""
## True while the current sound is held.
var is_sounding := false
## Opacity of the kana, 0 (gone) to 1 (fully shown).
var kana_alpha := 0.0
## Mic level 0..1 of the last frame, and the peak marker that falls back slowly.
var level := 0.0
var peak := 0.0

var _since_release := 0.0
var _source: Object = null


func _init() -> void:
	custom_minimum_size = SIZE
	size = SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Meter position for a frame's RMS: 0 at or below METER_FLOOR_DB, 1 at full scale, linear in dB between.
static func level_for_rms(rms: float) -> float:
	if rms <= 0.0:
		return 0.0
	var db := 20.0 * log(rms) / log(10.0)
	return clampf((db - METER_FLOOR_DB) / -METER_FLOOR_DB, 0.0, 1.0)


## The kana for a sound label; the romaji label itself for anything without a kana.
static func kana_for(label: StringName) -> String:
	return KANA.get(label, String(label))


## Follows a VoiceInput (or any object with a `sound` signal and a `loudness` property). Rebinding replaces the old source.
func bind(source: Object) -> void:
	if _source != null and is_instance_valid(_source) and _source.has_signal("sound") \
			and _source.sound.is_connected(on_sound):
		_source.sound.disconnect(on_sound)
	_source = source
	if source != null and source.has_signal("sound"):
		source.sound.connect(on_sound)


## One sound event from the recogniser: a press shows its kana at once, a release starts the fade.
func on_sound(label: StringName, pressed: bool) -> void:
	if pressed:
		current_label = label
		is_sounding = true
		kana_alpha = 1.0
		_since_release = 0.0
	elif label == current_label:
		is_sounding = false
		_since_release = 0.0
	queue_redraw()


## Sets the meter from a frame's loudness (RMS) without the frame loop; _process calls this with the bound source.
func set_loudness(rms: float) -> void:
	level = level_for_rms(rms)
	peak = maxf(peak, level)


func _process(delta: float) -> void:
	if _source != null and is_instance_valid(_source):
		var v = _source.get("loudness")
		set_loudness(float(v) if v != null else 0.0)
	peak = maxf(level, peak - PEAK_FALL_PER_SECOND * delta)
	if is_sounding:
		kana_alpha = 1.0
	elif current_label != &"":
		_since_release += delta
		kana_alpha = 1.0 - clampf((_since_release - HOLD_SECONDS) / FADE_SECONDS, 0.0, 1.0)
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	if font == null:
		return
	draw_rect(Rect2(Vector2.ZERO, SIZE), PANEL_COLOR)
	# Kana: large and centred in the upper part, romaji under it while it is visible.
	if current_label != &"" and kana_alpha > 0.0:
		var glyph := kana_for(current_label)
		draw_string(font, Vector2(0, 150), glyph, HORIZONTAL_ALIGNMENT_CENTER, SIZE.x, 128,
			Color(KANA_COLOR, kana_alpha))
		draw_string(font, Vector2(0, 200), String(current_label), HORIZONTAL_ALIGNMENT_CENTER, SIZE.x, 26,
			Color(TEXT_COLOR, kana_alpha))
	else:
		draw_string(font, Vector2(0, 150), "…", HORIZONTAL_ALIGNMENT_CENTER, SIZE.x, 64,
			Color(TEXT_COLOR, 0.35))
	# Mic meter along the bottom: fill colour rises with the level, the white tick is the recent peak.
	draw_string(font, Vector2(16, 260), "マイク", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, TEXT_COLOR)
	var bar := Rect2(16, 276, SIZE.x - 32, 24)
	draw_rect(bar, METER_BG)
	var fill_color := METER_LOW.lerp(METER_HIGH, level)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * level, bar.size.y)), fill_color)
	var tick_x := bar.position.x + bar.size.x * peak
	draw_line(Vector2(tick_x, bar.position.y - 4), Vector2(tick_x, bar.end.y + 4), Color.WHITE, 3.0)
	draw_rect(bar, Color(1, 1, 1, 0.6), false, 2.0)
