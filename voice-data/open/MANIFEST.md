# Open voice data for the a / n / o / e / i recogniser

Built from freely downloadable sources. No recordings from the user. Audio is 16 kHz mono PCM16 WAV.
Machine-readable manifest: `open/manifest.csv` (one row per segment: `path` relative to `open/`, `label`,
`speaker`, `split`, `licence`, `source`, `domain`, `eval_only`, `source_clip`, `core_start_s`, `core_end_s`,
`ctc_score`, `label_source`). Counts JSON: `open/tools/manifest_stats.json`.

## Sources

| Source | Content used | Licence | Speakers | Notes |
|---|---|---|---|---|
| Common Voice Japanese 17.0 (mirror `fsicoli/common_voice_17_0`; local copies `/home/user/voice-data/cv/{train,dev,test}/ja_*_0`) | Speech vowels a, i, e, o and moraic nasal n (OpenJTalk `N`), cut from sentences | CC0-1.0 (Mozilla Common Voice). Attribution not required; credited anyway: Mozilla Common Voice Japanese contributors. | 3,208 (train 572, dev 696, test 1,940) | Labels come from forced alignment (`tools/train/align_cv.py`, prj-beatrice aligner). That aligner's upstream data licence is **unclear** (see `docs/voice-model-data.md`), so the labels are flagged in the manifest. Use is allowed here for training and adjustment only. |
| VocalSet, long tones (Wilkins et al., ISMIR 2018; Zenodo 1442513) | Sustained sung a, e, i, o (u skipped: not requested); styles messa, straight, forte, pp | CC BY 4.0. Attribution: "VocalSet: A Singing Voice Dataset" by J. Wilkins, P. Seetharaman, A. Wahl, B. Cartwright (ISMIR 2018). | 20 singers (16 train, 4 test) | Singing, not speech. Labels from file names. First and last 0.3 s removed. |

No other source was used. Nothing is in `evaluation_only/` (see below).

## Splits and held-out speakers

Speaker = hashed Common Voice `client_id` (`cvja-<10 hex>`) or VocalSet singer (`vocalset-<id>`).
Speaker lists are in `open/splits/{train,dev,test}_speakers.txt`.

- **test (held-out, do not train or tune on):** 1,944 speakers = 1,940 Common Voice test-split speakers + 4 VocalSet singers
  (f3, f7, m2, m9; the same singers the existing v3 model held out). **60.2% of all 3,228 speakers.** Requirement of at least 20%: met.
- **dev (tuning only):** 696 Common Voice dev-split speakers.
- **train:** 588 speakers (572 Common Voice train-split + 16 VocalSet singers).
- Speaker sets are disjoint across splits (checked: train∩test = dev∩test = train∩dev = 0). The Common Voice splits
  already had zero `client_id` overlap.

## Counts per sound (segments = clips; speakers = distinct speakers)

Each segment is a phone tile with 0.15 s of context on each side (core is `core_start_s`..`core_end_s`).
At most 2 segments per clip per sound were kept (seeded random choice), so the counts are not every vowel in the corpus.

| Sound | Split | Source | Segments | Speakers |
|---|---|---|---|---|
| a | train | CV ja | 9,193 | 568 |
| a | dev | CV ja | 11,891 | 696 |
| a | test (held-out) | CV ja | 11,328 | 1,893 |
| a | train / test | VocalSet | 64 / 16 | 16 / 4 |
| i | train | CV ja | 8,197 | 565 |
| i | dev | CV ja | 10,674 | 695 |
| i | test (held-out) | CV ja | 9,841 | 1,824 |
| i | train / test | VocalSet | 63 / 16 | 16 / 4 |
| e | train | CV ja | 7,559 | 565 |
| e | dev | CV ja | 9,784 | 696 |
| e | test (held-out) | CV ja | 9,080 | 1,806 |
| e | train / test | VocalSet | 64 / 16 | 16 / 4 |
| o | train | CV ja | 8,396 | 559 |
| o | dev | CV ja | 10,916 | 696 |
| o | test (held-out) | CV ja | 10,357 | 1,837 |
| o | train / test | VocalSet | 64 / 16 | 16 / 4 |
| n (moraic N) | train | CV ja | 4,522 | 550 |
| n (moraic N) | dev | CV ja | 5,778 | 683 |
| n (moraic N) | test (held-out) | CV ja | 5,543 | 1,588 |

Totals: 133,378 segments. Distinct speakers per sound (any split): a 3,177; i 3,104; e 3,087; o 3,112; n 2,821.
Sustained vowels (VocalSet, 4 singers held out) are the only steady-tone data. There is no sustained n: n is only
available from CV speech, and is not sustained.

## What was checked, and what was not obtained

- **Full Common Voice Japanese:** the mirror only has the train, dev and test shards (`ja_*_0.tar`) and the `other`
  shards. The `validated` TSV lists 93k clips, but their audio is not in the mirror. The `other` shards (`ja_other_0..6`)
  were **not downloaded**: they are unvalidated, and the speakers are not guaranteed disjoint from train.
- **Alignment coverage:** test 6,247 of 6,261 clips aligned (the aligner skipped 14), dev 6,261 of 6,261, train 4,768
  of 10,039 (the train clips already aligned before this run; the rest were not aligned because the train split adds
  few new speakers and CPU was limited). Alignments are in `open/align/*.jsonl`.
- **Non-commercial corpora (JVS, NeuroVoz, Arabic Parkinson's speech, modal phonation pack):** not included.
  See `open/evaluation_only/README.md` for what was checked. `evaluation_only/` is empty.
- **Saarbrücken and other sustained-vowel databases:** not checked in this run.
- **Sung/other Japanese corpora:** no other labelled multi-speaker Japanese vowel set was found on the Hugging Face search (queries: "japanese vowel", "sustained vowel", "jvs", "japanese speech").

## Known limits (please read before using)

1. Common Voice vowels are short (median about 0.37 s with context, core shorter), in running speech. They are not
   sustained isolated vowels. The labels are forced-alignment labels, not human-checked.
2. VocalSet is sung and steady. It differs from spoken or shouted game input.
3. The aligner's upstream training data licence is unclear (`docs/voice-model-data.md`). Derived labels carry that
   caveat; do not ship weights trained on these labels without that review.
4. The held-out share is 60% of speakers overall, but the VocalSet part has only 4 held-out singers (16 tones per sound), so singing results are noisy.

## Files

- `clips/cv_ja/<split>/<label>/*.wav`, `clips/cv_ja/cv_ja_segments.jsonl`
- `clips/vocalset/<split>/<label>/*.wav`, `clips/vocalset/vocalset_segments.jsonl`
- `manifest.csv`, `splits/*_speakers.txt`, `align/*.jsonl` (copies of alignments, source of the CV cuts)
- `tools/`: `run_align_more.sh`, `run_dev_after_test.sh`, `build_cv.py`, `build_vocalset.py`, `build_manifest.py`, `manifest_stats.json`
- Disk: about 1.9 GB for `clips/`. The CV source audio and the VocalSet zip stay in `/home/user/voice-data/` and are not copied here.
