#!/bin/sh
# usage: eval_v4.sh <model.json> <debounce> <tag>; runs held-out and speech manifests through the game pipeline
cd /home/user/voice-game/.worktrees/model
cp "$1" voice/neural/model.json
sed -i "s/^const DEBOUNCE_FRAMES := [0-9]*/const DEBOUNCE_FRAMES := $2/" voice/voice_input.gd
for M in m_final m_testspeech; do
  OUT=/home/user/voice-data/eval/$3_$M; mkdir -p $OUT
  timeout 1500 godot --headless --path . -s tools/mic_harness/offline_check.gd -- --manifest=/home/user/voice-data/eval/$M/manifest.tsv --events=$OUT/events.tsv > $OUT/log 2>&1
  python3 tools/mic_harness/analyze.py /home/user/voice-data/eval/$M/manifest.tsv $OUT/events.tsv > $OUT/report.md 2>&1
done
git checkout -- voice/neural/model.json voice/voice_input.gd
echo done > /home/user/voice-data/eval/$3.done
