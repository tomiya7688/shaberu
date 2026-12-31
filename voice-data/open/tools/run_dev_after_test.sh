#!/bin/bash
# Waits for the running test-split alignment (pid given as $1) to end, then aligns dev with a 60 min cap.
while kill -0 "$1" 2>/dev/null; do sleep 20; done
D=/home/user/voice-data
ALIGN_THREADS=4 timeout 3600 /home/user/voice-data/venv/bin/python -I /home/user/voice-game/.worktrees/model/tools/train/align_cv.py "$D/cv/dev/ja_dev_0" "$D/transcript_ja_dev.tsv" "$D/open/align/dev.jsonl" >> "$D/open/align/run_dev.log" 2>&1
echo done >> "$D/open/align/run_done.log"
