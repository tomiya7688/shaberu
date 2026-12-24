#!/usr/bin/env bash
# Import, test, and export VoiceRunner for Linux, Windows Desktop and Android (debug builds).
# Usage: scripts/build.sh            (uses `godot` on PATH; override with GODOT=/path/to/godot)
# Fails on a non-zero exit, on any ERROR line in Godot's output, or on a missing/empty artifact.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

GODOT="${GODOT:-godot}"
OUT_DIR="$ROOT/build"
LOG_DIR="$OUT_DIR/logs"
mkdir -p "$LOG_DIR"

if ! command -v "$GODOT" >/dev/null 2>&1; then
	echo "build: godot not found (set GODOT=...)" >&2
	exit 1
fi

failures=0

# run <label> <args...>: runs Godot, saves its output, and records a failure on
# a non-zero exit or on any ERROR line (Godot can log errors yet still exit 0).
run() {
	local label="$1"; shift
	local log="$LOG_DIR/${label}.log"
	echo "== ${label}: godot $*"
	"$GODOT" --headless "$@" >"$log" 2>&1
	local code=$?
	cat "$log"
	if [ "$code" -ne 0 ]; then
		echo "FAIL ${label}: exit code ${code}" >&2
		failures=$((failures + 1))
		return 1
	fi
	if grep -E "(^|[[:space:]])(SCRIPT )?ERROR:" "$log" >/dev/null; then
		echo "FAIL ${label}: ERROR lines in output (see ${log})" >&2
		failures=$((failures + 1))
		return 1
	fi
	return 0
}

# export <preset> <relative output path>: exports a debug build and checks the artifact exists and is non-empty.
export_preset() {
	local preset="$1" out="$2"
	rm -f "$OUT_DIR/$out"
	if run "export-$(echo "$preset" | tr ' ' '_')" --export-debug "$preset" "build/$out"; then
		if [ -s "$OUT_DIR/$out" ]; then
			echo "OK ${preset} -> build/${out} ($(stat -c %s "$OUT_DIR/$out") bytes)"
		else
			echo "FAIL ${preset}: build/${out} missing or empty" >&2
			failures=$((failures + 1))
		fi
	fi
}

# 1. Import resources (generates .import files for new assets such as fonts).
# On a fresh checkout the first pass logs font-load errors: the theme loads the custom
# font before its .import file exists. The first pass is therefore only a warm-up; the
# second pass is checked strictly.
"$GODOT" --headless --import >"$LOG_DIR/import-warmup.log" 2>&1 || true
run import --import

# 2. Unit tests.
run tests -s tests/run_tests.gd

# 3. Exports.
export_preset "Linux" "voice-runner.x86_64"
export_preset "Windows Desktop" "voice-runner.exe"
export_preset "Android" "voice-runner.apk"

if [ "$failures" -gt 0 ]; then
	echo "BUILD FAILED: ${failures} step(s) failed" >&2
	exit 1
fi
echo "BUILD OK: all steps passed"
