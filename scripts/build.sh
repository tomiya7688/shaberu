#!/usr/bin/env bash
# Import, test, and export VoiceRunner for Linux, Windows Desktop and Android.
# Usage: scripts/build.sh [debug|release]   (default: debug; uses `godot` on PATH, override with GODOT=/path/to/godot)
#   debug    -> debug exports in build/                 (keyboard, touch pads and editor button enabled)
#   release  -> release exports in build/release/       (OS.is_debug_build() is false in these)
#   Release Android signing needs GODOT_ANDROID_KEYSTORE_RELEASE_PATH, _USER and _PASSWORD set.
# Fails on a non-zero exit, on any ERROR line in Godot's output, or on a missing/empty artifact.
set -uo pipefail

MODE="${1:-debug}"
case "$MODE" in
	debug|release) ;;
	*) echo "build: unknown mode '${MODE}' (use 'debug' or 'release')" >&2; exit 2 ;;
esac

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

if [ "$MODE" = release ]; then
	for var in GODOT_ANDROID_KEYSTORE_RELEASE_PATH GODOT_ANDROID_KEYSTORE_RELEASE_USER GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD; do
		if [ -z "${!var:-}" ]; then
			echo "build: release needs ${var} set (Android release signing)" >&2
			exit 1
		fi
	done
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

# export_preset <preset> <file name>: exports a debug or release build (per MODE) and checks
# the artifact exists and is non-empty. Debug artifacts go to build/, release ones to build/release/.
export_preset() {
	local preset="$1" out="$2"
	local flag="--export-debug" label="export-$(echo "$preset" | tr ' ' '_')"
	if [ "$MODE" = release ]; then
		flag="--export-release"
		label="export-release-$(echo "$preset" | tr ' ' '_')"
	fi
	local dest="$OUT_DIR/$out"
	local rel="${dest#"$ROOT"/}"
	mkdir -p "$(dirname "$dest")"
	rm -f "$dest"
	if run "$label" "$flag" "$preset" "$rel"; then
		if [ -s "$dest" ]; then
			echo "OK ${preset} (${MODE}) -> ${rel} ($(stat -c %s "$dest") bytes)"
		else
			echo "FAIL ${preset}: ${rel} missing or empty" >&2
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
if [ "$MODE" = release ]; then
	export_preset "Linux" "release/voice-runner.x86_64"
	export_preset "Windows Desktop" "release/voice-runner.exe"
	export_preset "Android" "release/voice-runner.apk"
else
	export_preset "Linux" "voice-runner.x86_64"
	export_preset "Windows Desktop" "voice-runner.exe"
	export_preset "Android" "voice-runner.apk"
fi

if [ "$failures" -gt 0 ]; then
	echo "BUILD FAILED (${MODE}): ${failures} step(s) failed" >&2
	exit 1
fi
echo "BUILD OK (${MODE}): all steps passed"
