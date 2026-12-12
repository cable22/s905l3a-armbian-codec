#!/usr/bin/env bash
# Requires an explicitly approved, already loaded amvenc_hevc candidate.
# Never loads modules, kills unrelated processes or changes boot files.
set -euo pipefail

if [[ $# -lt 1 || $# -gt 3 ]]; then
	printf 'Usage: %s NEW_OUTPUT_DIRECTORY [SECONDS=1800] [OPEN_CLOSE_CYCLES=10]\n' "$0" >&2
	exit 64
fi
out=$1
seconds=${2:-1800}
cycles=${3:-10}
if [[ ! $seconds =~ ^[0-9]+$ || ! $cycles =~ ^[0-9]+$ ]]; then
	printf '%s\n' 'SECONDS and OPEN_CLOSE_CYCLES must be non-negative integers.' >&2
	exit 64
fi
if [[ -e $out ]]; then
	printf 'Refusing to overwrite existing output: %s\n' "$out" >&2
	exit 65
fi
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
for cmd in ffmpeg ffprobe python3 timeout v4l2-ctl; do
	command -v "$cmd" >/dev/null || exit 69
done
if ! grep -q '^amvenc_hevc ' /proc/modules; then
	printf '%s\n' 'amvenc_hevc is not loaded; refusing to run.' >&2
	exit 69
fi
mkdir "$out"

cma_free() {
	sync
	echo 3 > /proc/sys/vm/drop_caches
	sleep 1
	awk '/^CmaFree:/ { print $2 }' /proc/meminfo
}

progress_frames() {
	if [[ -r $1 ]]; then
		awk -F= '$1 == "frame" { value = $2 } END { print value + 0 }' "$1"
	else
		printf '0\n'
	fi
}

baseline=$(cma_free)
printf 'Initial CmaFree: %s kB; maximum allowed drop: 4096 kB\n' "$baseline" | tee "$out/status.txt"
for ((i = 1; i <= cycles; i++)); do
	printf 'Open/close cycle %d/%d\n' "$i" "$cycles"
	"$script_dir/hevc-encode-test.sh" "$out/cycle-$i" > "$out/cycle-$i.log" 2>&1
	python3 - "$out/cycle-$i/probe.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    stream = json.load(f)["streams"][0]
assert stream["nb_read_packets"] == "120", stream
assert stream["nb_read_frames"] == "120", stream
PY
	current=$(cma_free)
	if ((current < baseline - 4096)); then
		printf 'FAIL: CmaFree dropped over 4096 kB after cycle %d: %s -> %s kB\n' \
			"$i" "$baseline" "$current" | tee -a "$out/status.txt" >&2
		exit 1
	fi
	printf 'cycle=%d input=120 packets=120 decoded=120 CmaFree=%s kB\n' \
		"$i" "$current" | tee -a "$out/status.txt"
done

if ((seconds > 0)); then
	expected=$((seconds * 30))
	stream="$out/realtime-$seconds.h265"
	printf 'Realtime test: %d seconds, %d input frames at 1080p30\n' \
		"$seconds" "$expected" | tee -a "$out/status.txt"
	start=$(date +%s)
	set +e
	timeout --signal=TERM --kill-after=5s "$((seconds + 180))" \
		ffmpeg -nostdin -hide_banner -loglevel info -stats_period 10 \
		-progress "$out/realtime-encode.progress" \
		-re -f lavfi -i testsrc2=size=1920x1080:rate=30 \
		-pix_fmt nv12 -frames:v "$expected" -c:v hevc_v4l2m2m \
		-b:v 6M -g 60 -f hevc "$stream" > "$out/realtime-encode.log" 2>&1
	rc=$?
	set -e
	end=$(date +%s)
	encoded=$(progress_frames "$out/realtime-encode.progress")
	printf 'encode_rc=%d wall_seconds=%d encoded_frames=%d\n' \
		"$rc" "$((end - start))" "$encoded" | tee -a "$out/status.txt"
	if ((rc != 0 || encoded != expected)); then
		cat "$out/realtime-encode.log" >&2
		if ((rc != 0)); then
			exit "$rc"
		fi
		exit 1
	fi
	if ! grep -q 'Using device /dev/video' "$out/realtime-encode.log" || \
		! grep -q "driver 'meson-venc-hevc'" "$out/realtime-encode.log"; then
		printf '%s\n' 'FAIL: realtime encoding did not select meson-venc-hevc.' >&2
		exit 1
	fi
	timeout --signal=TERM --kill-after=5s "$((seconds * 3 + 600))" \
		ffprobe -v error -count_packets -count_frames -select_streams v:0 \
		-show_entries stream=codec_name,profile,width,height,nb_read_packets,nb_read_frames \
		-of json "$stream" > "$out/realtime-probe.json"
	python3 - "$out/realtime-probe.json" "$expected" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    stream = json.load(f)["streams"][0]
expected = {
    "codec_name": "hevc",
    "profile": "Main",
    "width": 1920,
    "height": 1080,
    "nb_read_packets": sys.argv[2],
    "nb_read_frames": sys.argv[2],
}
for key, value in expected.items():
    if stream.get(key) != value:
        raise SystemExit(f"FAIL: {key}: expected {value!r}, got {stream.get(key)!r}")
print(json.dumps(stream, indent=2))
PY
	printf 'probe_packets=%d probe_decoded=%d\n' "$expected" "$expected" | tee -a "$out/status.txt"
	set +e
	timeout --signal=TERM --kill-after=5s "$((seconds * 3 + 600))" \
		ffmpeg -nostdin -hide_banner -loglevel info -stats_period 30 -xerror \
		-progress "$out/realtime-decode.progress" -i "$stream" -f null - \
		> "$out/realtime-decode.log" 2>&1
	decode_rc=$?
	set -e
	decoded=$(progress_frames "$out/realtime-decode.progress")
	printf 'decode_rc=%d decoded_frames=%d\n' "$decode_rc" "$decoded" | tee -a "$out/status.txt"
	if ((decode_rc != 0 || decoded != expected)); then
		cat "$out/realtime-decode.log" >&2
		exit 1
	fi
	current=$(cma_free)
	sha256sum "$stream" > "$out/realtime-stream.sha256"
	dmesg > "$out/realtime-dmesg.log"
	printf 'realtime_seconds=%d input=%d packets=%d decoded=%d CmaFree=%s kB\n' \
		"$seconds" "$expected" "$expected" "$expected" "$current" | tee -a "$out/status.txt"
	if ((current < baseline - 4096)); then
		printf 'FAIL: CmaFree dropped over 4096 kB after realtime test: %s -> %s kB\n' \
			"$baseline" "$current" | tee -a "$out/status.txt" >&2
		exit 1
	fi
fi

printf 'PASS: cycles=%d realtime_seconds=%d CmaFree=%s kB\n' \
	"$cycles" "$seconds" "$(cma_free)" | tee -a "$out/status.txt"
