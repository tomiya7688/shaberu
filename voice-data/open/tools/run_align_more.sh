#!/bin/bash
# Continue forced alignment of Common Voice Japanese clips (skips clips already in the output file).
# Order: test (most speakers, held-out), then dev, then train. Each split has a wall-clock cap.
PY=/home/user/voice-data/venv/bin/python
ALIGN=/home/user/voice-game/.worktrees/model/tools/train/align_cv.py
D=/home/user/voice-data
export ALIGN_THREADS=4
cd "$D"
timeout 5400 $PY -I "$ALIGN" "$D/cv/test/ja_test_0" "$D/transcript_ja_test.tsv" "$D/open/align/test.jsonl" >> "$D/open/align/run_test.log" 2>&1
timeout 3600 $PY -I "$ALIGN" "$D/cv/dev/ja_dev_0" "$D/transcript_ja_dev.tsv" "$D/open/align/dev.jsonl" >> "$D/open/align/run_dev.log" 2>&1
timeout 3600 $PY -I "$ALIGN" "$D/cv/train/ja_train_0" "$D/transcript_ja_train.tsv" "$D/open/align/train.jsonl" >> "$D/open/align/run_train.log" 2>&1
echo done >> "$D/open/align/run_done.log"
