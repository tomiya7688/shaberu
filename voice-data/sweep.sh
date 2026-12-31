#!/bin/sh
cd /home/user/voice-game/.worktrees/model
for D in 3 4 6; do
  sed -i "s/^const DEBOUNCE_FRAMES := [0-9]*/const DEBOUNCE_FRAMES := $D/" voice/voice_input.gd
  OUT=/home/user/voice-data/eval/sweep_d$D; mkdir -p $OUT
  timeout 1500 godot --headless --path . -s tools/mic_harness/offline_check.gd -- --manifest=/home/user/voice-data/eval/m_devspeech/manifest.tsv --events=$OUT/devspeech.tsv > $OUT/log 2>&1
  python3 tools/mic_harness/analyze.py /home/user/voice-data/eval/m_devspeech/manifest.tsv $OUT/devspeech.tsv > $OUT/devspeech.md 2>&1
done
cp /home/user/voice-data/voice_input_orig.gd voice/voice_input.gd
echo done > /home/user/voice-data/eval/sweep.done
