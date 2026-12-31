#!/bin/sh
# usage: eval_dev.sh <tag> <model.json> ; game pipeline on the DEV cut set (dev speakers only) for model selection
cd /home/user/voice-game/.worktrees/model
cp "$2" voice/neural/model.json
OUT=/home/user/voice-data/eval/dev_$1; mkdir -p $OUT
timeout 3000 godot --headless --path . -s tools/mic_harness/offline_check.gd -- --manifest=/home/user/voice-data/eval/dev/manifest.tsv --events=$OUT/events.tsv > $OUT/log 2>&1
python3 tools/mic_harness/analyze.py /home/user/voice-data/eval/dev/manifest.tsv $OUT/events.tsv > $OUT/report.md 2>&1
echo done > /home/user/voice-data/eval/dev_$1.done
