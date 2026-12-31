#!/bin/sh
cd /home/user/voice-game/.worktrees/model
for M in m_final m_testspeech test; do
  OUT=/home/user/voice-data/eval/gate2_v3/$M; mkdir -p $OUT
  MAN=/home/user/voice-data/eval/$M/manifest.tsv
  timeout 1500 godot --headless --path . -s tools/mic_harness/offline_check.gd -- --manifest=$MAN --events=$OUT/events.tsv > $OUT/log 2>&1
  python3 tools/mic_harness/analyze.py $MAN $OUT/events.tsv > $OUT/report.md 2>&1
done
echo done > /home/user/voice-data/eval/gate2_v3/done
