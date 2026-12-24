class_name PhraseMatcher
extends RefCounted
## Matches a sequence of sound labels (e.g. [a, o, i] for わっしょい). Feed each sound with its time in seconds;
## feed() returns true on the sound that completes the sequence. Each next sound must arrive within max_gap
## seconds of the previous one, and a wrong sound restarts the match (a sound equal to the first one restarts it).
## Empty labels (silence) are ignored.

var _sequence: Array[StringName]
var _max_gap: float
var _progress := 0
var _last_time := 0.0


func _init(sequence: Array[StringName], max_gap := 0.6) -> void:
	_sequence = sequence.duplicate()
	_max_gap = max_gap


func feed(label: StringName, time: float) -> bool:
	if label == &"" or _sequence.is_empty():
		return false
	if _progress > 0 and time - _last_time > _max_gap:
		_progress = 0
	if label == _sequence[_progress]:
		_progress += 1
		_last_time = time
		if _progress == _sequence.size():
			_progress = 0
			return true
		return false
	# Wrong sound: restart if it begins the sequence, otherwise drop the match.
	_progress = 1 if label == _sequence[0] else 0
	_last_time = time
	return _progress == _sequence.size()


func reset() -> void:
	_progress = 0
	_last_time = 0.0
