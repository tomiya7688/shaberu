#!/bin/sh
# usage: eval_dev_db.sh <tag> <debounce> ; dev cut set with voice/neural/model.json (already installed); restores DEBOUNCE_FRAMES=2 after
cd /home/user/voice-game/.worktrees/model
sed -i "s/^const DEBOUNCE_FRAMES := [0-9]*/const DEBOUNCE_FRAMES := $2/" voice/voice_input.gd
OUT=/home/user/voice-data/eval/dev_$1; mkdir -p $OUT
timeout 3000 godot --headless --path . -s tools/mic_harness/offline_check.gd -- --manifest=/home/user/voice-data/eval/dev/manifest.tsv --events=$OUT/events.tsv > $OUT/log 2>&1
python3 tools/mic_harness/analyze.py /home/user/voice-data/eval/dev/manifest.tsv $OUT/events.tsv > $OUT/report.md 2>&1
sed -i "s/^const DEBOUNCE_FRAMES := [0-9]*/const DEBOUNCE_FRAMES := 2/" voice/voice_input.gd
echo done > /home/user/voice-data/eval/dev_$1.done
