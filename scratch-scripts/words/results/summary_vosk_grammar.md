## TTS isolated command words (Piper ja x2 speakers, Piper kokoro, espeak-ng ja; 3 speeds each)
Per-word trigger accuracy = first emitted target word equals the spoken word. Misses = no target emitted.

| word | clean | pink10 | pink0 | babble5 | all |
|---|---|---|---|---|---|
| ぴょん (small_jump) | 83% (10/12) | 8% (1/12) | 0% (0/12) | 33% (4/12) | 31% (15/48) |
| ジャンプ (big_jump) | 92% (11/12) | 100% (12/12) | 75% (9/12) | 83% (10/12) | 88% (42/48) |
| しゃがむ (crouch) | 100% (12/12) | 100% (12/12) | 58% (7/12) | 100% (12/12) | 90% (43/48) |
| くるり (turn_around) | 75% (9/12) | 75% (9/12) | 75% (9/12) | 75% (9/12) | 75% (36/48) |
| とまれ (stop) | 100% (12/12) | 92% (11/12) | 92% (11/12) | 83% (10/12) | 92% (44/48) |
| **all words** | 90.0% (54/60) | 75.0% (45/60) | 60.0% (36/60) | 75.0% (45/60) | 75.0% (180/240) |

Confusion (clean, rows=spoken, cols=emitted first; 'none'=no target emitted):
| spoken \ emitted | small_jump | big_jump | crouch | turn_around | stop | none |
|---|---|---|---|---|---|---|
| small_jump | 10 | 0 | 0 | 0 | 0 | 2 |
| big_jump | 0 | 11 | 0 | 0 | 0 | 1 |
| crouch | 0 | 0 | 12 | 0 | 0 | 0 |
| turn_around | 0 | 0 | 0 | 9 | 0 | 3 |
| stop | 0 | 0 | 0 | 0 | 12 | 0 |

Per voice (clean and all noise):
| voice/speed | clean acc | all-noise acc |
|---|---|---|
| espeak_ja_s08 | 80% | 60% |
| espeak_ja_s10 | 60% | 55% |
| espeak_ja_s125 | 80% | 60% |
| piper_hifi_spk0_s08 | 100% | 85% |
| piper_hifi_spk0_s10 | 100% | 85% |
| piper_hifi_spk0_s125 | 100% | 90% |
| piper_hifi_spk1_s08 | 100% | 85% |
| piper_hifi_spk1_s10 | 100% | 80% |
| piper_hifi_spk1_s125 | 100% | 80% |
| piper_kokoro_s08 | 100% | 85% |
| piper_kokoro_s10 | 80% | 70% |
| piper_kokoro_s125 | 80% | 65% |

Latency word onset -> decision (clean TTS, correct triggers, n=54): median 375 ms, p10 303, p90 617 ms (decision = end of the 100 ms chunk in which the word first appears in the partial result)

## False triggers
- Human speech without target words (Common Voice ja), clean: 259/400 clips fired (64.8%), 259 triggers in 34.6 min audio = 7.49 per minute. Words: {'crouch': 77, 'stop': 53, 'big_jump': 40, 'turn_around': 89}
- Human speech + pink 10 dB: 222/400 clips fired (55.5%), 222 triggers in 34.6 min audio = 6.42 per minute. Words: {'crouch': 73, 'stop': 47, 'big_jump': 25, 'turn_around': 76, 'small_jump': 1}
- TTS near-miss words (other utterances), clean: 40/120 clips fired (33.3%), 40 triggers in 5.1 min audio = 7.85 per minute. Words: {'small_jump': 9, 'big_jump': 12, 'crouch': 16, 'turn_around': 2, 'stop': 1}
- TTS near-miss + pink 10 dB: 37/120 clips fired (30.8%), 37 triggers in 5.1 min audio = 7.26 per minute. Words: {'small_jump': 5, 'big_jump': 14, 'crouch': 17, 'turn_around': 1}
- TTS near-miss + pink 0 dB: 24/120 clips fired (20.0%), 24 triggers in 5.1 min audio = 4.71 per minute. Words: {'big_jump': 13, 'crouch': 8, 'stop': 2, 'turn_around': 1}
- TTS near-miss + babble 5 dB: 65/120 clips fired (54.2%), 65 triggers in 5.1 min audio = 12.75 per minute. Words: {'small_jump': 4, 'big_jump': 15, 'crouch': 22, 'stop': 9, 'turn_around': 15}

Near-miss TTS triggering (clean, all voices):
  near0 (ぴょんぴょん): fired 10/12 {'small_jump': 9, 'turn_around': 1}
  near1 (じゃんけん): fired 12/12 {'big_jump': 12}
  near2 (しゃがみ): fired 12/12 {'crouch': 12}
  near3 (はい): fired 0/12 
  near4 (やめて): fired 0/12 
  near5 (うしろ): fired 1/12 {'crouch': 1}
  near6 (ありがとう): fired 0/12 
  near7 (ちょっと): fired 4/12 {'crouch': 3, 'stop': 1}
  near8 (おはよう): fired 1/12 {'turn_around': 1}
  near9 (ねえ): fired 0/12 

## Real human speech containing target words (Common Voice sentences, word inside sentence)
- clean: correct 9/12 (75%), wrong-word trigger 3, nothing 0
- pink10: correct 8/12 (67%), wrong-word trigger 4, nothing 0

Wall-clock real-time factor (all evals): 0.019 (wall/audio)
