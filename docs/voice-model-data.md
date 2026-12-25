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
- Feature parity: the GDScript log-mel and the Python mirror agree within 2e-3 (`tests/test_neural.gd`), and the
  runtime context (last five 30 ms frames) matches training (lags 0,3,6,9,12 in 10 ms hops). These are not the cause.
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
