#!/usr/bin/env bash
# End-to-end microphone test: TTS clips -> private PulseAudio virtual mic -> the game's real VoiceInput
# (under Xvfb, --audio-driver PulseAudio) -> scored report. TTS is not a human voice; see analyze.py.
#
# Usage: tools/mic_harness/run_mic_harness.sh [--voices=ojt_m,espeak] [--regen] [--report=FILE] [--templates=FILE]
#   CLIPS_DIR     where clips and manifest live (default: build/mic_clips, git-ignored)
#   MIC_PULSE_DIR runtime dir of the private PulseAudio (default: /var/run/vmic-pa)
#   GODOT         godot binary (default: godot)
#   MIC_TIMEOUT   seconds before the Godot run is killed (default: 1800)
#   MIC_DUMP      optional WAV path: also record the virtual source (diagnostic)
#   MIC_STALL_MS  optional: block the frame loop this long at each clip start (diagnostic)
#
# The PulseAudio instance is started here and stopped by its PID only. Running as root, it is started
# as the `pulse` user (PulseAudio refuses user mode as root and system mode without a D-Bus setup).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
HERE="$ROOT/tools/mic_harness"
CLIPS_DIR="${CLIPS_DIR:-$ROOT/build/mic_clips}"
PA_DIR="${MIC_PULSE_DIR:-/var/run/vmic-pa}"
GODOT="${GODOT:-godot}"
TIMEOUT="${MIC_TIMEOUT:-1800}"
VOICES=""
TEMPLATES=""
REGEN=0
REPORT=""
for arg in "$@"; do
	case "$arg" in
		--voices=*) VOICES="${arg#--voices=}" ;;
		--regen) REGEN=1 ;;
		--templates=*) TEMPLATES="${arg#--templates=}" ;;
		--report=*) REPORT="${arg#--report=}" ;;
		*) echo "unknown argument: $arg" >&2; exit 2 ;;
	esac
done

PA_PID=""
stop_pulse() {
	if [ -n "$PA_PID" ] && kill -0 "$PA_PID" 2>/dev/null; then
		kill "$PA_PID"
		for _ in $(seq 1 50); do kill -0 "$PA_PID" 2>/dev/null || break; sleep 0.1; done
		kill -0 "$PA_PID" 2>/dev/null && kill -9 "$PA_PID"
	fi
	PA_PID=""
}
trap stop_pulse EXIT

if [ "$REGEN" = 1 ] || [ ! -f "$CLIPS_DIR/manifest.tsv" ]; then
	python3 "$HERE/gen_clips.py" "$CLIPS_DIR" || exit 1
fi

MANIFEST="$CLIPS_DIR/manifest.tsv"
if [ -n "$VOICES" ]; then
	# Keep the header and the rows of the requested voices.
	MANIFEST="$CLIPS_DIR/manifest.subset.tsv"
	awk -F'\t' -v v="$VOICES" 'BEGIN{n=split(v,a,","); for(i=1;i<=n;i++) keep[a[i]]=1}
		NR==1 || ($2 in keep)' "$CLIPS_DIR/manifest.tsv" > "$MANIFEST"
fi

# --- private PulseAudio: null sink, its monitor as the default source (the virtual microphone) ---
mkdir -p "$PA_DIR"
if [ "$(id -u)" = 0 ]; then
	chown pulse:pulse "$PA_DIR" && chmod 755 "$PA_DIR"
fi
cat > "$PA_DIR/system.pa" <<EOF
load-module module-native-protocol-unix socket=$PA_DIR/native auth-anonymous=1
load-module module-null-sink sink_name=voicesink rate=48000 sink_properties=device.description=VoiceSink
load-module module-remap-source source_name=vmic master=voicesink.monitor source_properties=device.description=VirtualMic
set-default-sink voicesink
set-default-source vmic
EOF
rm -f "$PA_DIR/native"
if [ "$(id -u)" = 0 ]; then
	chown pulse:pulse "$PA_DIR/system.pa"
	env -i PATH=/usr/bin:/bin HOME="$PA_DIR" XDG_RUNTIME_DIR="$PA_DIR" PULSE_RUNTIME_PATH="$PA_DIR" \
		setpriv --reuid=pulse --regid=pulse --clear-groups \
		pulseaudio --system=false -n --file="$PA_DIR/system.pa" --daemonize=no --exit-idle-time=-1 \
		--disallow-exit --disable-shm --log-target="file:$PA_DIR/pulse.log" >"$PA_DIR/stdout.log" 2>&1 &
else
	env HOME="$PA_DIR" XDG_RUNTIME_DIR="$PA_DIR" PULSE_RUNTIME_PATH="$PA_DIR" \
		pulseaudio --system=false -n --file="$PA_DIR/system.pa" --daemonize=no --exit-idle-time=-1 \
		--disallow-exit --disable-shm --log-target="file:$PA_DIR/pulse.log" >"$PA_DIR/stdout.log" 2>&1 &
fi
PA_PID=$!
export PULSE_SERVER="unix:$PA_DIR/native"
for _ in $(seq 1 100); do
	pactl info >/dev/null 2>&1 && break
	sleep 0.1
done
if ! pactl info >/dev/null 2>&1; then
	echo "run_mic_harness: private PulseAudio did not start (see $PA_DIR/pulse.log)" >&2
	exit 1
fi
echo "PulseAudio pid $PA_PID, default source: $(pactl get-default-source)"

EVENTS="$CLIPS_DIR/events.tsv"
DUMP_ARG=()
[ -n "${MIC_DUMP:-}" ] && DUMP_ARG=("--mic-dump=$MIC_DUMP")
TEMPLATE_ARG=()
[ -n "$TEMPLATES" ] && TEMPLATE_ARG=("--templates=$(cd "$(dirname "$TEMPLATES")" && pwd)/$(basename "$TEMPLATES")")
STALL_ARG=()
[ -n "${MIC_STALL_MS:-}" ] && STALL_ARG=("--stall-ms=$MIC_STALL_MS")
(
	cd "$ROOT" || exit 1
	timeout "$TIMEOUT" xvfb-run -a "$GODOT" --path "$ROOT" --audio-driver PulseAudio \
		-s tools/mic_harness/mic_harness.gd -- \
		--manifest="$MANIFEST" --events="$EVENTS" "${DUMP_ARG[@]}" "${STALL_ARG[@]}" "${TEMPLATE_ARG[@]}"
)
GODOT_CODE=$?
echo "godot exit code: $GODOT_CODE"

stop_pulse
[ "$GODOT_CODE" = 0 ] || { echo "run_mic_harness: harness failed" >&2; exit 1; }

if [ -n "$REPORT" ]; then
	python3 "$HERE/analyze.py" "$MANIFEST" "$EVENTS" --json "${REPORT%.md}.json" | tee "$REPORT"
else
	python3 "$HERE/analyze.py" "$MANIFEST" "$EVENTS"
fi
