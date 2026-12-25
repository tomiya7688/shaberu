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
