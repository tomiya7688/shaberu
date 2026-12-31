Input: 255 clips, capture rate 44100.0 Hz, mix rate 44100.0, mic_available=true
Frames: VoiceInput processed 35747 of 35764 expected 30 ms frames (100.0%)

## Confusion (speech clips; rows = clip sound, columns = first sound pressed in clip)
| expected | n | a | i | u | e | o | ya | n | shi | (none) | yo | yu | acc |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| a | 28 | 28 | . | . | . | . | . | . | . | . | . | . | 100% |
| i | 28 | . | 11 | . | . | . | . | . | . | 17 | . | . | 39% |
| u | 28 | . | . | . | 2 | 5 | . | 13 | . | 7 | 1 | . | 0% |
| e | 42 | . | 3 | 2 | 13 | . | 1 | . | . | 19 | . | 4 | 31% |
| o | 42 | . | . | . | . | 42 | . | . | . | . | . | . | 100% |
| ya | 28 | . | . | 2 | 2 | . | 22 | . | . | . | . | 2 | 79% |
| n | 28 | . | . | 4 | 4 | . | . | 19 | . | 1 | . | . | 68% |
| shi | 28 | . | 10 | . | . | . | . | . | 11 | 7 | . | . | 39% |

Sound accuracy (first press = expected): 146/252 = 57.9%
Command accuracy (pressed command names = expected): 183/252 = 72.6%

## Latency from onset to first press (ms; correct detections only)
| expected | n | p50 | p90 | max |
|---|---|---|---|---|
| a | 28 | 143 | 154 | 164 |
| i | 11 | 603 | 1103 | 1106 |
| e | 13 | 141 | 177 | 190 |
| o | 42 | 142 | 156 | 166 |
| ya | 22 | 294 | 366 | 392 |
| n | 19 | 152 | 168 | 172 |
| shi | 11 | 203 | 216 | 224 |

## Held sounds: press to release (ms, p50)
- e: n=8 p50=268
- o: n=14 p50=334

## Accuracy by condition (sound and commands both correct)
- held: 12/28 = 42.9%
- level:normal: 65/126 = 51.6%
- level:quiet: 72/126 = 57.1%
- noise:clean: 65/126 = 51.6%
- noise:room: 72/126 = 57.1%
- tap: 125/224 = 55.8%
- voice:espeak: 22/36 = 61.1%
- voice:espeak_hi: 22/36 = 61.1%
- voice:ojt_fast: 19/36 = 52.8%
- voice:ojt_hi: 21/36 = 58.3%
- voice:ojt_lo: 17/36 = 47.2%
- voice:ojt_m: 19/36 = 52.8%
- voice:ojt_slow: 17/36 = 47.2%

## Misses (115 of 252 speech clips)
- ojt_m__ya__normal__clean__native.wav: expected ya ['turn'], got e ['jump', 'stop']
- ojt_m__ya__normal__clean__long.wav: expected ya ['turn'], got u ['jump', 'stop']
- ojt_m__e__normal__clean__native.wav: expected e ['stop'], got (none) []
- ojt_m__e__quiet__room__native.wav: expected e ['stop'], got (none) []
- ojt_m__e__normal__clean__long.wav: expected e ['stop'], got (none) []
- ojt_m__i__normal__clean__native.wav: expected i [], got (none) []
- ojt_m__i__quiet__room__native.wav: expected i [], got (none) []
- ojt_m__i__normal__clean__long.wav: expected i [], got (none) []
- ojt_m__u__normal__clean__native.wav: expected u [], got (none) []
- ojt_m__u__quiet__room__native.wav: expected u [], got (none) []
- ojt_m__u__normal__clean__long.wav: expected u [], got n ['big_jump']
- ojt_m__u__quiet__room__long.wav: expected u [], got (none) []
- ojt_m__shi__normal__clean__native.wav: expected shi [], got (none) []
- ojt_m__shi__quiet__room__native.wav: expected shi [], got i []
- ojt_m__shi__quiet__room__long.wav: expected shi [], got (none) []
- ojt_m__e_held__normal__clean__native.wav: expected e ['stop'], got yu []
- ojt_m__e_held__quiet__room__native.wav: expected e ['stop'], got i []
- ojt_hi__n__quiet__room__long.wav: expected n ['big_jump'], got n ['big_jump', 'crouch']
- ojt_hi__e__normal__clean__native.wav: expected e ['stop'], got (none) []
- ojt_hi__e__quiet__room__native.wav: expected e ['stop'], got (none) []
- ojt_hi__e__normal__clean__long.wav: expected e ['stop'], got (none) []
- ojt_hi__i__normal__clean__native.wav: expected i [], got (none) []
- ojt_hi__i__quiet__room__native.wav: expected i [], got (none) []
- ojt_hi__i__normal__clean__long.wav: expected i [], got (none) []
- ojt_hi__i__quiet__room__long.wav: expected i [], got (none) []
- ojt_hi__u__normal__clean__native.wav: expected u [], got (none) []
- ojt_hi__u__quiet__room__native.wav: expected u [], got n ['big_jump']
- ojt_hi__u__normal__clean__long.wav: expected u [], got n ['big_jump']
- ojt_hi__u__quiet__room__long.wav: expected u [], got n ['big_jump']
- ojt_hi__shi__normal__clean__native.wav: expected shi [], got i []
- ojt_hi__shi__quiet__room__native.wav: expected shi [], got i []
- ojt_hi__e_held__normal__clean__native.wav: expected e ['stop'], got u []
- ojt_lo__n__normal__clean__long.wav: expected n ['big_jump'], got n ['big_jump', 'crouch']
- ojt_lo__ya__quiet__room__long.wav: expected ya ['turn'], got yu ['turn']
- ojt_lo__e__normal__clean__native.wav: expected e ['stop'], got (none) []
- ojt_lo__e__quiet__room__native.wav: expected e ['stop'], got (none) []
- ojt_lo__e__normal__clean__long.wav: expected e ['stop'], got (none) []
- ojt_lo__e__quiet__room__long.wav: expected e ['stop'], got (none) []
- ojt_lo__i__normal__clean__native.wav: expected i [], got (none) []
- ojt_lo__i__quiet__room__native.wav: expected i [], got (none) []
- ojt_lo__i__normal__clean__long.wav: expected i [], got (none) []
- ojt_lo__u__normal__clean__native.wav: expected u [], got n ['big_jump']
- ojt_lo__u__quiet__room__native.wav: expected u [], got n ['big_jump']
- ojt_lo__u__normal__clean__long.wav: expected u [], got n ['big_jump']
- ojt_lo__u__quiet__room__long.wav: expected u [], got n ['big_jump']
- ojt_lo__shi__normal__clean__native.wav: expected shi [], got (none) []
- ojt_lo__shi__quiet__room__native.wav: expected shi [], got (none) []
- ojt_lo__shi__normal__clean__long.wav: expected shi [], got i []
- ojt_lo__shi__quiet__room__long.wav: expected shi [], got (none) []
- ojt_lo__e_held__normal__clean__native.wav: expected e ['stop'], got yu []
- ojt_lo__e_held__quiet__room__native.wav: expected e ['stop'], got yu ['stop']
- ojt_slow__n__quiet__room__native.wav: expected n ['big_jump'], got (none) []
- ojt_slow__n__normal__clean__long.wav: expected n ['big_jump'], got n ['big_jump', 'crouch']
- ojt_slow__ya__normal__clean__native.wav: expected ya ['turn'], got u ['jump']
- ojt_slow__e__normal__clean__native.wav: expected e ['stop'], got (none) []
- ojt_slow__e__quiet__room__native.wav: expected e ['stop'], got (none) []
- ojt_slow__e__normal__clean__long.wav: expected e ['stop'], got (none) []
- ojt_slow__e__quiet__room__long.wav: expected e ['stop'], got (none) []
- ojt_slow__i__normal__clean__native.wav: expected i [], got (none) []
- ojt_slow__i__quiet__room__native.wav: expected i [], got (none) []
- ojt_slow__i__normal__clean__long.wav: expected i [], got (none) []
- ojt_slow__u__normal__clean__native.wav: expected u [], got (none) []
- ojt_slow__u__quiet__room__native.wav: expected u [], got (none) []
- ojt_slow__u__normal__clean__long.wav: expected u [], got n ['big_jump']
- ojt_slow__u__quiet__room__long.wav: expected u [], got n ['big_jump']
- ojt_slow__shi__normal__clean__native.wav: expected shi [], got i []
- ojt_slow__shi__quiet__room__native.wav: expected shi [], got i []
- ojt_slow__shi__quiet__room__long.wav: expected shi [], got i []
- ojt_slow__e_held__normal__clean__native.wav: expected e ['stop'], got u []
- ojt_slow__e_held__quiet__room__native.wav: expected e ['stop'], got (none) []
- ojt_fast__ya__quiet__room__native.wav: expected ya ['turn'], got e ['jump']
- ojt_fast__e__normal__clean__native.wav: expected e ['stop'], got (none) []
- ojt_fast__e__quiet__room__native.wav: expected e ['stop'], got (none) []
- ojt_fast__e__normal__clean__long.wav: expected e ['stop'], got (none) []
- ojt_fast__e__quiet__room__long.wav: expected e ['stop'], got (none) []
- ojt_fast__i__normal__clean__native.wav: expected i [], got (none) []
- ojt_fast__i__quiet__room__native.wav: expected i [], got (none) []
- ojt_fast__i__normal__clean__long.wav: expected i [], got (none) []
- ojt_fast__i__quiet__room__long.wav: expected i [], got (none) []
- ojt_fast__u__normal__clean__native.wav: expected u [], got n ['big_jump']
- ojt_fast__u__quiet__room__native.wav: expected u [], got n ['big_jump']
- ojt_fast__u__normal__clean__long.wav: expected u [], got n ['big_jump']
- ojt_fast__u__quiet__room__long.wav: expected u [], got (none) []
- ojt_fast__shi__normal__clean__native.wav: expected shi [], got i []
- ojt_fast__shi__quiet__room__native.wav: expected shi [], got (none) []
- ojt_fast__shi__quiet__room__long.wav: expected shi [], got (none) []
- ojt_fast__e_held__normal__clean__native.wav: expected e ['stop'], got yu []
- espeak__n__normal__clean__native.wav: expected n ['big_jump'], got u []
- espeak__n__quiet__room__native.wav: expected n ['big_jump'], got u []
- espeak__n__normal__clean__long.wav: expected n ['big_jump'], got u []
- espeak__n__quiet__room__long.wav: expected n ['big_jump'], got u []
- espeak__ya__normal__clean__native.wav: expected ya ['turn'], got yu ['turn']
- espeak__u__normal__clean__native.wav: expected u [], got e ['crouch', 'stop']
- espeak__u__quiet__room__native.wav: expected u [], got o ['crouch']
- espeak__u__normal__clean__long.wav: expected u [], got e ['crouch', 'stop']
- espeak__u__quiet__room__long.wav: expected u [], got o ['crouch']
- espeak__shi__normal__clean__native.wav: expected shi [], got i []
- espeak__o_held__normal__clean__native.wav: expected o ['crouch'], got o ['crouch', 'jump', 'stop', 'turn']
- espeak__o_held__quiet__room__native.wav: expected o ['crouch'], got o ['crouch', 'jump', 'stop', 'turn']
- espeak__e_held__normal__clean__native.wav: expected e ['stop'], got e ['jump', 'stop', 'turn']
- espeak__e_held__quiet__room__native.wav: expected e ['stop'], got ya ['jump', 'turn']
- espeak_hi__n__normal__clean__native.wav: expected n ['big_jump'], got e ['stop']
- espeak_hi__n__quiet__room__native.wav: expected n ['big_jump'], got e ['stop']
- espeak_hi__n__normal__clean__long.wav: expected n ['big_jump'], got e ['stop']
- espeak_hi__n__quiet__room__long.wav: expected n ['big_jump'], got e ['stop']
- espeak_hi__e__quiet__room__native.wav: expected e ['stop'], got i ['stop']
- espeak_hi__u__normal__clean__native.wav: expected u [], got yo []
- espeak_hi__u__quiet__room__native.wav: expected u [], got o ['crouch']
- espeak_hi__u__normal__clean__long.wav: expected u [], got o ['crouch']
- espeak_hi__u__quiet__room__long.wav: expected u [], got o ['crouch']
- espeak_hi__shi__normal__clean__native.wav: expected shi [], got i []
- espeak_hi__o_held__normal__clean__native.wav: expected o ['crouch'], got o ['crouch', 'jump', 'stop', 'turn']
- espeak_hi__o_held__quiet__room__native.wav: expected o ['crouch'], got o ['crouch', 'jump', 'turn']
- espeak_hi__e_held__normal__clean__native.wav: expected e ['stop'], got i ['jump', 'stop', 'turn']
- espeak_hi__e_held__quiet__room__native.wav: expected e ['stop'], got e ['jump', 'stop', 'turn']

## False triggers on non-speech clips: 0
