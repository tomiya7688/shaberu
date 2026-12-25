# Voice model: data, licences and attribution

The speaker-independent recogniser (`voice/neural_classifier.gd`, weights in `voice/neural/model.json`) is trained
on the data below. Only the weights are shipped. No audio is committed, and the training data is not in the
repository (it is rebuilt locally by the scripts in `tools/train/`).

## Training data (shipped model)

| Dataset | Used for | Licence | Attribution |
|---|---|---|---|
| Common Voice Japanese 17.0, mirror `fsicoli/common_voice_17_0` on Hugging Face (card: `cc0-1.0`) | Training: 4,000 aligned clips from the `train` split (augmented copies made from them). Dev: `dev` split (tuning only). Evaluation: `test` split. | CC0 1.0 (Mozilla Common Voice) | Not required by CC0. Credit: Mozilla Common Voice contributors. |

Speaker disjointness: checked on the transcript TSVs. train∩test, dev∩test and train∩dev each share 0 `client_id`s.
Training never reads dev or test clips.

Labelled training frames (clean plus augmented copies): reject 1.44M, a 147k, o 121k, n 76k, e 71k, i 80k, u 54k, shi 30k.
ya is not a frame class; it is composed at runtime from an i event followed by an a event.

## Labelling models and libraries (not shipped)

| Component | Used for | Licence (per model card / package; verify before release) |
|---|---|---|
| `prj-beatrice/japanese-hubert-base-phoneme-ctc-v4` (HuBERT base, CTC over OpenJTalk phones) | Forced alignment of phones to the Common Voice clips (`tools/train/align_cv.py`). Its outputs become training labels. | Apache-2.0 (model card). Its card says it was fine-tuned from `rinna/japanese-hubert-base` on `reazon-research/reazonspeech`. **Those upstream licences are not verified here; see the note below.** |
| `pyopenjtalk` (grapheme-to-phoneme, OpenJTalk front end) | Reading text to phones (`pyopenjtalk.g2p`). | MIT (package); dictionary naist-jdic (see its own licence) |
| `torchaudio`, `transformers`, `torch`, `numpy` | Training and alignment tooling | BSD / Apache-2.0 |

Note on the alignment model: it does not appear in the shipped product. Its outputs were used only to decide which
frames are which sound. Its training data (ReazonSpeech, per its card) has its own licence terms, and we have not
checked whether those terms reach a model trained on labels derived from it. A licence review should confirm this
before the weights are sold.

## Evaluation data

| Dataset | Use | Terms | Status |
|---|---|---|---|
| Common Voice Japanese `test` split (CC0) | Held-out evaluation of the shipped model (speakers never seen in training) | CC0 1.0 | Used. |
| JVS (Japanese versatile speech corpus, 100 speakers) | Planned as a second held-out speaker set for evaluation only. Not used for training, tuning or shipping. | Non-commercial research use only, per its distribution terms. Test audio must stay out of the repository. | **Not run.** The Google Drive copy returned "Quota exceeded" from this environment. |
| Existing TTS clips (`tools/mic_harness/gen_clips.py`) | Microphone-path regression test | Generated locally | Not training data. |

## What is not in the training data

- JSUT, JVS and other non-commercial corpora: not used for training.
- Any audio from the evaluation speakers.
- Recordings of the game's own shouted sounds: none exist yet. Shouting is simulated with gain, tanh clipping and
  noise augmentation only.

## Re-building the model

```
python3 tools/train/align_cv.py <cv_split_dir> <tsv> <out.jsonl> [--limit N]   # forced alignment
python3 tools/train/make_dataset.py train <align_dir> <cv_train_dir> <out_dir> --aug 1 --tsv <tsv>
python3 tools/train/train.py <out_dir> voice/neural/model.json --train-splits train --eval dev
python3 tools/train/export_parity.py voice/neural/model.json tests/fixtures/neural_parity.json
```

Requirements are listed in `tools/train/requirements.txt`. Data paths are not stored in the repository.

## Attribution text for the game credits

Speech data: Common Voice (Mozilla), CC0. Thanks to the Common Voice Japanese contributors.

## Measured results (v1 model, `voice/neural/model.json`)

No threshold was tuned on the test speakers. Dev was used only to pick the architecture and epoch count. The
target of >= 90% on a, n, o, e and ya is **not met**.

| Evaluation | Set | Result |
|---|---|---|
| Frame accuracy, 7 classes + reject | Common Voice dev (speakers disjoint from train) | 72.9% |
| Per-class frame recall (dev) | Common Voice dev | reject 80%, a 66%, i 55%, u 36%, e 55%, o 54%, n 62%, shi 79% |
| Speaker-held-out control accuracy, frame argmax over the 4 controls (a, n, o, e) | Common Voice test, 30 speakers, 3,210 segments (survey set) | 71.7% |
| Same, all segment types incl. i, u, shi | same | 65.2% (i/u/shi: 50.7%; ya: not scoreable in this frame protocol, 0/39) |
| Event pipeline, speech chunks (game frame path, offline replay) | Common Voice test, 1,504 held-out clips | sound accuracy 31.2%, command accuracy 55.3% |
| Event pipeline, TTS corpus (live harness, 255 clips) | open-jtalk + espeak synthetic voices | sound accuracy 57.9%, command accuracy 72.6% |
| False triggers, non-speech | silence, room tone (-40 and -30 dB), hiss | 1 of 4 clips (hiss) |
| False triggers, ordinary speech | 120 four-second speech windows (8 min) | 1,341 sound events (about 2.8 per second) |

Notes:
- The survey's controls (`a,n,o,e`) are scored on single-segment frame averages. That is not the game's event
  pipeline, so it is not directly comparable with the event-level numbers.
- Event accuracy is far below frame accuracy. Main contributors seen in the confusion tables: i and u are
  confused with e/shi/n. Held e and o have press-to-release p50 of 268 ms and 334 ms in the live harness. The
  cause of the event-level gap is not yet diagnosed.
- Speech-trigger rate is too high for a game (about 2.8 presses per second of ordinary speech).
- Test-set clips were not used for any choice of architecture or threshold.

## Follow-up: diagnosis of the event-level gap (dev-tuned; shipped weights unchanged)

Tuning used Common Voice **dev** speakers only. Test was not used for any choice below.

Dev event replay of the same kind (`eval/dev`, 60 cuts per control from dev speakers, 4.2 s slots):
sound accuracy 34.1%, command accuracy 54.2%, against test 31.2% / 55.3%. So the gap is not a speaker shift.

What was checked:
- Feature parity: the GDScript log-mel and the Python mirror agree within 2e-3 (`tests/test_neural.gd`). The context
  claim here was wrong: training uses lags 0,3,6,9,12 in 30 ms frames (0 to 360 ms), while the game uses 0 to 120 ms.
  See "Train/runtime context mismatch" below. The feature path is not the cause.
- Frame recall inside each cut's energy span (dev-derived cuts, v1): a 43%, i 11%, u 11%, e 31%, o 33%, n 21%, shi 23%.
  Cuts are only 3 to 4 frames (90 to 120 ms) long, so the 2-frame debounce and the 5-frame context leave little margin.
  This is the main cause of the event-level gap.
- Speech false triggers: about 3.5 sound events per second on dev speech windows (1,696 events / 120 x 4 s),
  and 2.8 per second on test. Speech contains real vowels, so frame-level "reject" errors are partly correct vowels.
- Confidence threshold (softmax >= tau, dev only): trades recall for false triggers roughly one for one
  (v1: tau 0.4 gives recall 0.20 and speech FP 0.31, against 0.26 and 0.44 at tau 0). Not adopted.
- Labelling experiment (v2): consonant and transition frames labelled as reject instead of being dropped. Dev frame
  accuracy 72.5% (v1 72.9%), dev span recall 0.24 (v1 0.26), speech FP 0.41 (v1 0.44). No gain, so it was reverted
  and v1 remains the shipped model.
- Per-class output biases tuned on dev span frames: a constrained search (false-trigger rate not increased) raised
  dev span recall only from 0.26 to 0.29. An earlier unconstrained search ignored reject frames and was discarded.
  Not applied.

Calibrated path (human speakers): not measured. The CV test split has at most 4 clips per speaker, and the survey
set has about 5 utterances per speaker per control, which is too little for per-speaker calibration with separate
test utterances. A proper measurement needs more recordings per speaker.

Licence check, alignment model: `reazon-research/reazonspeech` is listed as licence "other". Its card says use is
"solely for the purpose of Japanese Copyright Act Article 30-4". The aligner `prj-beatrice/japanese-hubert-base-phoneme-ctc-v4`
is Apache-2.0 and was fine-tuned on ReazonSpeech per its card. Our shipped weights are trained on Common Voice labels
produced by that aligner, so no ReazonSpeech audio is in the weights. Whether the derivative chain and the card's
purpose limit allow commercial shipping is a legal question that this project cannot answer. Before release, either
replace the aligner with one trained only on permissively licensed data, or get a legal opinion. The upstream
licence of `rinna/japanese-hubert-base` could not be checked (the repo lookup returned not found).

## Which shipped weights depend on which unclear-licence source

Coordinator decision: data and tools with unclear licences may be used for alignment, tuning and evaluation. Their
outputs must still be recorded here when they reach shipped weights.

| Shipped artefact | Depends on | Licence status |
|---|---|---|
| `voice/neural/model.json` (v1) | Training labels from the CTC spike frames of `prj-beatrice/japanese-hubert-base-phoneme-ctc-v4` (alignment of Common Voice train clips) | Aligner is Apache-2.0 per card, but was fine-tuned on `reazon-research/reazonspeech` (licence "other"; card limits use to Japanese Copyright Act Art. 30-4). **Unclear.** |
| same | Frame features from the Common Voice train split (CC0) | CC0; no attribution required. |
| same | Its base model `rinna/japanese-hubert-base` (used by the aligner) | Not verified; the repo lookup returned not found. |

No shipped file contains ReazonSpeech audio or any other audio. The aligner's outputs are integer frame labels only.

## v3: sustained vowels from VocalSet (shipped weights, `voice/neural/model.json`)

Sources of the v3 weights and their licence status:

| Source | Used for | Licence | Attribution |
|---|---|---|---|
| VocalSet (Wilkins, Seetharaman, Wahl, Cartwright; ISMIR 2018), Zenodo record 1442513, `VocalSet11.zip` | Training: steady long tones (`straight`, `forte`, `pp`, `messa`) of 16 of 20 singers, vowels a i u e o. Frames labelled by the vowel in the file name; first and last 0.3 s ignored. | CC BY 4.0 (Zenodo record) | "VocalSet: A Singing Voice Dataset" by Julia Wilkins, Prem Seetharaman, Alison Wahl and Bryan Pardo, ISMIR 2018, CC BY 4.0. |
| Common Voice Japanese train split (CC0) | Training: reject frames and the speech-vowel frames already used by v1 | CC0 | Mozilla Common Voice |
| ReazonSpeech-derived CTC aligner (see above) | Training labels for the Common Voice frames (not for VocalSet) | **Unclear** (coordinator decision: allowed for adjustment; recorded here) | — |

Held-out singers (never used for training or tuning): f3, f7, m2, m9. Tuning used in-sample singers and CV dev speech only.
`n` and `shi` have no sustained training data; `n` cannot be measured and is not supported by v3.
`ya` is composed at runtime from an i event then an a event; it is measured as a whole.

Evaluation through the game's event pipeline (`tools/mic_harness/offline_check.gd` + `analyze.py`), clips of 0.2, 0.3 and 0.5 s
steady sustained vowels from the held-out singers (16 per vowel and duration, 96 per duration), 4.2 s slots:

| Debounce (frames of 30 ms) | 0.2 s | 0.3 s | 0.5 s | Speech false triggers, CV test speakers (120 × 4 s) | Speech false triggers, CV dev speakers |
|---|---|---|---|---|---|
| 2 (shipped) | 41.7% | 35.4% | 52.1% | 2.88 per s | 3.41 per s |
| 4 | 39.6% | 32.3% | 43.8% | 0.62 per s | 0.70 per s |

Per control, debounce 2: a 69 / 81 / 81% (0.2 / 0.3 / 0.5 s), u 62 / 38 / 69%, i 31 / 19 / 44%, e 38 / 38 / 50%,
o 38 / 31 / 56%, ya 12 / 6 / 12%. Debounce 4 gives similar per-control values (a 69 / 69 / 69%, ya 6 / 6 / 6%).

Notes:
- Debounce 4 (about 120 ms of persistence before a sound starts) removes about 80% of speech false triggers at the
  cost of a few points of held-out sound accuracy. It was chosen on CV dev speech and in-sample singers only.
  `DEBOUNCE_FRAMES` in `voice/voice_input.gd` is still 2 in the committed code; the coordinator decides whether to change it.
- Accuracy is far below the 90% target. Singers' steady tones differ from shouted or spoken game sounds, and the classifier
  has only 16 singers. The `ya` composite fails in most cases.
- Earlier v1 comparison on the same held-out clips: 18.4% (debounce 2) and 11.8% (debounce 4). The v1 numbers are for the previous model.

## Experiment: augmented VocalSet tones (v4a, not shipped)

Built by `tools/train/make_sustained_aug.py`: the 16 training singers' steady tones, each resampled by 0.88, 0.94, 1.06
and 1.12 (pitch and formants move together), with random gain and noise. Held-out singers f3, f7, m2, m9 excluded.
Trained with the v3 recipe (`train.py`, 6 epochs) on CV train plus these copies. Evaluated through the game pipeline
(`offline_check.gd` + `analyze.py`) with the same manifests as the v3 rows above.

| Model, debounce | Held-out singers, sound accuracy (288 clips) | Speech clips with any false press (124 clips, CV test speech and non-speech) | CV dev frame accuracy |
|---|---|---|---|
| v3, debounce 2 (shipped) | 43.1% | not run on this manifest | 72.8% |
| v3, debounce 4 | 38.5% | 107 / 124 | 72.8% |
| v4a, debounce 4 | 42.4% | 101 / 124 | 73.0% |

Not adopted: the gain is about 4 points, within the sampling noise of 288 clips (about ±3 points), and the speech
false-press count barely moves. v4a has not been evaluated at debounce 2. Shipped weights are unchanged.

## Experiment: speaker normalisation (VTLN) and onset gate (task/model)

Scope: two items only. Shipped weights are unchanged, so the weights dependency list is unchanged. Scripts are in
`/home/user/voice-data/exp/scripts/`.

### Finding 1: train/runtime context mismatch (investigated; not fixed, see below)

`tools/train/train.py` builds the context from frames at lags 0, 9, 18, 27, 36 hops of 10 ms (0 to 360 ms, sparse).
The game (`voice/neural_classifier.gd`) feeds the newest consecutive 30 ms frames (0, 30, 60, 90, 120 ms). A Python proxy
calibrated on the consecutive context matches Godot's per-vowel sustained results (proxy 50.8% excluding ya, Godot
49.6%). The sparse context gives 38%. The shipped model was trained on the sparse context, so it is mismatched with the
game. Recommended: retrain with consecutive lags. That is outside the two items here.

### Finding 2: VTLN per-token normalisation (null result, not ported)

Nine warp factors (0.88 to 1.12, log-spaced) applied to the mel edges. The choice minimises distance to a speech-average
reference over a causal 300 ms window (or cumulatively). Proxy results, game context, 10 dB gate:

| Variant | Sustained acc | CV single-sound acc (proxy) | Speech FP/s |
|---|---|---|---|
| base (clean CV, sparse, gate 0) | 14.2 | 14.0 | 2.96 |
| base + VTLN (clean CV, sparse, gate 0) | 10.8 | 17.1 | 2.88 |
| base (CV + VocalSet, game ctx, gate 0) | 45.8 | 17.6 | 2.57 |
| VTLN replace (CV + VocalSet, game ctx, gate 0) | 42.9 | 17.4 | 2.69 |
| base + VTLN (CV + VocalSet, game ctx, gate 0) | 43.3 | 16.9 | 2.54 |
| base + VTLN, cumulative estimate (CV + VocalSet, game ctx) | 45.4 | 16.3 | 2.49 |

VTLN does not help sustained or CV accuracy in any variant. Not ported.

### Finding 3: onset gate (ported to `voice/voice_input.gd`)

Rule: a debounced sound onset is kept only if its peak level over hops t-2..t+2 exceeds the peak level 150 to 300 ms
before the onset by at least `ONSET_GATE_DB` (10 dB). A gated run makes no sound and no command, now or on release.
The gate is weights-independent. Reject runs are not gated. The vowel of a `ya`/`yu`/`yo` composite follows a loud `i`
with no silence, so it is exempt from the gate. Without that exemption, `ya` lost 10 points of CV accuracy.

Proxy confidence threshold alone (tau 0.4): speech FP 2.05/s, CV falls to 14.6%. It is worse than the gate, so the gate
was chosen. Proxy speech FP, shipped v3, game context: 2.57/s without the gate, 0.53/s with it.

### Godot before and after (shipped v3, `offline_check.gd` + `analyze.py`)

Speech false presses use the 124-clip speech manifest. The clips are scheduled on a 4.2 s grid, so events/s =
presses / (124 × 4.2 s). The CV rows contain non-speech and speech clips, so their press rate is a mixed figure.

| Metric | Before (v3, no gate) | After (gate + composite exemption) |
|---|---|---|
| Held-out singers, sustained sound accuracy (288 clips) | 43.1% (124/288) | 43.1% (124/288) |
| Sustained per sound: a / i / u / e / o / ya | 77 / 31 / 56 / 42 / 42 / 10 | 77 / 31 / 56 / 42 / 42 / 10 |
| CV test, single-sound accuracy (1380 clips) | 34.1% (470/1380) | 34.3% (473/1380) |
| CV per sound: a / i / u / e / o / ya / n / shi | 58 / 14 / 9 / 37 / 34 / 25 / 31 / 61 | 58 / 14 / 9 / 37 / 34 / 28 / 31 / 61 |
| CV test, command accuracy | 53.6% (739/1380) | 54.1% (747/1380) |
| Speech false presses, 124 speech-window clips | 1293 presses = 2.48 /s | 356 presses = 0.68 /s |
| Speech false presses, CV test (mixed clips) | 1946 presses = 0.31 /s | 984 presses = 0.16 /s |

Caveats:
- The first gated run (before the composite exemption) gave 41.3% sustained and ya 15% on CV. The loss was from the
  composite `ya` vowel being gated. The exemption restores ya to 28% and sustained to 43.1%.
- The gate delays onsets by about 150 to 300 ms of look-back context and drops rapid repeats of a sound that come within
  about 300 ms of the previous one. This is a limitation, not measured as a separate figure.
- Differences of 1 to 3 points on 288 or 1380 clips are within sampling noise (about ±3 points on 288 clips).
- The proxy and Godot disagree in absolute numbers (proxy CV about 24%, Godot 34%). Use the proxy for ranking only.

### Item 2b: n (Common Voice held-out)

The CV test set gives n at 31% (before and after the gate). The proxy n on the gated base model is about 4 to 8%, which
the proxy calibration does not match, so the proxy is not used for n.

### Licences and dependencies

- No new weights are shipped. The gate is code only.
- Training data for the proxy experiments: VocalSet (CC BY 4.0), held-out singers f3, f7, m2, m9. Common Voice (CC0)
  for the clean train, dev and test sets. The ReazonSpeech-derived aligner has an unclear licence (see above in this doc).
- No user recordings were used.

### Tests

- `godot --headless -s tests/run_tests.gd`: 286 tests, failed=0 (283 before, plus 3 new in
  `tests/test_voice_onset_gate.gd`).
- `godot --headless -s tests/run_integration.gd`: failed=0.

## Train/runtime context mismatch (task/model)

Verified on one identical clip (a Common Voice test clip decoded at 48 kHz, 289 consecutive 30 ms frames):

| Check | Result |
|---|---|
| GDScript features (`VoiceFeatures.log_mel` + the classifier's 25-value transform) vs `tools/train/features.py` | max abs difference 1.0e-5 over all 289 x 25 values (float32 precision) |
| GDScript `NeuralClassifier` logits vs the Python runtime path (consecutive frames, shipped v3) | max abs difference 1.7e-6 |
| Training path (`train.context_index` on the 10 ms grid, lags 0,3,6,9,12 = 0 to 360 ms) vs the runtime path (0 to 120 ms) | logits differ by up to 2.9 (mean 0.49); argmax agrees on 69% of the 202 classified frames |

Cause: `tools/train/features.py` `CONTEXT = [0, 3, 6, 9, 12]` is in 30 ms frames, and `train.py` converts each lag to
3 grid rows of 10 ms. The shipped weights therefore use 0 to 360 ms. The game uses the newest five consecutive 30 ms
frames (0 to 120 ms), and it ignored the `context_steps` field in the weights file, so it could not follow it.

Two ways to make them match were evaluated through the game pipeline (`tools/mic_harness/offline_check.gd` +
`analyze.py`), with the same manifests and debounce (2 frames, shipped) as the baseline:

- **B: keep the shipped v3 weights and make the game use their lags (0 to 360 ms).** The runtime was changed to read
  `context_steps`. Not adopted.
- **A: retrain the v3 recipe with consecutive lags 0,1,2,3,4 (0 to 120 ms).** Same data (`dataset_v3`: CV train, augmented,
  plus VocalSet, singers f3 f7 m2 m9 excluded), 6 epochs, `--context 0,1,2,3,4`. Not adopted.

| Metric (manifest) | Before: shipped v3, game 0 to 120 ms (`gate2_v3`) | B: v3 weights, game 0 to 360 ms | A: retrained, consecutive 0 to 120 ms |
|---|---|---|---|
| Held-out singers, sustained sound accuracy (288 clips, `m_final`) | 43.1% | 38.2% | 43.1% |
| Sustained per sound a / i / u / e / o / ya | 77 / 31 / 56 / 42 / 42 / 10 | 46 / 27 / 50 / 67 / 33 / 6 | 58 / 42 / 62 / 48 / 42 / 6 |
| CV test, single-sound accuracy (1380 clips, `test`) | 34.3% | 22.2% | 21.7% |
| CV test per sound a / i / u / e / o / ya / n / shi | 58 / 14 / 9 / 37 / 34 / 28 / 31 / 61 | 57 / 14 / 11 / 33 / 24 / 28 / 8 / 3 | 18 / 18 / 2 / 9 / 39 / 37 / 4 / 49 |
| CV test, command accuracy | 54.1% | 50.0% | 48.9% |
| Speech false presses (124 speech-window clips, 4.2 s, `m_testspeech`) | 0.684 /s (356) | 0.726 /s (378) | 0.659 /s (343) |
| Training-set dev frame accuracy (frame classifier, not the game) | 72.8% | (same weights) | 77.2% |

Reading: A has the same held-out sustained accuracy and slightly fewer speech false presses, but CV speech accuracy
falls by 13 points: it presses far less on real speech (many more clips with no press). Its higher dev frame accuracy
does not carry into the event pipeline. B is worse on all three measures. The differences on the sustained set are
within the roughly +-3 point sampling noise of 288 clips; the CV drop is well outside it.

**Decision: no new weights shipped.** The shipped v3 weights are unchanged. Neither option is clearly better. The game
still runs on 0 to 120 ms while the weights were trained on 0 to 360 ms; that mismatch is real, but matching it does
not help these event metrics. Open question for the coordinator: a retrain that matches the runtime needs another
change (for example the press/threshold stage or the training label rule) before it can be evaluated. Debounce 4 was
not re-tested with either option here.

Tests for the contract (`tests/test_neural.gd::test_context_matches_training` and `::test_logits_match_python`, plus
`tools/train/test_context_parity.py`) compare the runtime with the training code's context. On this branch
`test_logits_match_python` fails because the shipped v3 weights (0 to 360 ms) and the runtime (0 to 120 ms) do not
agree. That failure is the known mismatch above; it is kept on purpose until the coordinator decides how to resolve it.

