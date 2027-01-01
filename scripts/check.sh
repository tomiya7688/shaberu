#!/usr/bin/env bash
# Run all tests, print only failures and totals. Full logs: build/logs/*.log
set -u
cd "$(dirname "$0")/.."
mkdir -p build/logs
godot --headless --import >build/logs/import.log 2>&1
status=0
for t in run_tests run_integration; do
  timeout 600 godot --headless -s tests/$t.gd >build/logs/$t.log 2>&1 || status=1
  grep -E 'SCRIPT ERROR|^ERROR|FAIL' build/logs/$t.log | head -15
  grep -E 'tests=|failed=' build/logs/$t.log | tail -1
done
exit $status
