#!/bin/sh
cd /home/user/voice-game/.worktrees/model
run() { # model D tag
  cp $1 voice/neural/model.json
  sed -i "s/^const DEBOUNCE_FRAMES := [0-9]*/const DEBOUNCE_FRAMES := $2/" voice/voice_input.gd
  OUT=/home/user/voice-data/eval/final_$3; mkdir -p $OUT
  timeout 1500 godot --headless --path . -s tools/mic_harness/offline_check.gd -- --manifest=/home/user/voice-data/eval/m_final/manifest.tsv --events=$OUT/events.tsv > $OUT/log 2>&1
  python3 tools/mic_harness/analyze.py /home/user/voice-data/eval/m_final/manifest.tsv $OUT/events.tsv > $OUT/report.md 2>&1
}
run /home/user/voice-data/model_v3.json 4 v3_d4
run /home/user/voice-data/model_v3.json 2 v3_d2
run /home/user/voice-data/model_shipped_v1_backup.json 4 v1_d4
run /home/user/voice-data/model_shipped_v1_backup.json 2 v1_d2
cp /home/user/voice-data/model_shipped_v1_backup.json voice/neural/model.json
cp /home/user/voice-data/voice_input_orig.gd voice/voice_input.gd
echo done > /home/user/voice-data/eval/final.done
