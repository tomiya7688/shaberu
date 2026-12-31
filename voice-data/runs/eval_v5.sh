#!/bin/sh
# usage: eval_v5.sh <tag> ; runs the game pipeline (offline_check.gd) on the held-out manifests with the current voice/neural/model.json
cd /home/user/voice-game/.worktrees/model
for M in m_final test m_testspeech; do
  OUT=/home/user/voice-data/eval/$1_$M; mkdir -p $OUT
  timeout 3000 godot --headless --path . -s tools/mic_harness/offline_check.gd -- --manifest=/home/user/voice-data/eval/$M/manifest.tsv --events=$OUT/events.tsv > $OUT/log 2>&1
  python3 tools/mic_harness/analyze.py /home/user/voice-data/eval/$M/manifest.tsv $OUT/events.tsv > $OUT/report.md 2>&1
done
echo done > /home/user/voice-data/eval/$1.done
