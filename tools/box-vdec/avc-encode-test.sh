#!/usr/bin/env bash
# Requires an explicitly approved, already loaded amvenc_avc module.
# This script never loads modules, kills processes or changes boot files.
set -uo pipefail

if [[ $# -ne 1 ]]; then
	printf 'Usage: %s NEW_OUTPUT_DIRECTORY\n' "$0" >&2
	exit 64
fi
out=$1
if [[ -e "$out" ]]; then
	printf 'Refusing to overwrite existing output: %s\n' "$out" >&2
	exit 65
fi
if ! grep -q '^amvenc_avc ' /proc/modules; then
	printf '%s\n' 'amvenc_avc is not loaded; refusing to probe other encoders.' >&2
	exit 69
fi
for cmd in ffmpeg ffprobe python3 timeout tee v4l2-ctl sha256sum; do
	command -v "$cmd" >/dev/null || exit 69
done
found=
for path in /sys/class/video4linux/video*/name; do
	[[ -r "$path" ]] || continue
	read -r name < "$path"
	if [[ "$name" == meson-venc-h264 ]]; then
		found=/dev/$(basename "$(dirname "$path")")
		break
	fi
done
[[ -n "$found" ]] || { printf '%s\n' 'No meson-venc-h264 device found.' >&2; exit 69; }
printf 'Expected H.264 encoder: %s\n' "$found"
v4l2-ctl -d "$found" -D

mkdir "$out" || exit
stream="$out/h264-120.h264"
grep -i cma /proc/meminfo | tee "$out/cma-before.txt"

timeout --signal=TERM --kill-after=5s "${AVC_TEST_TIMEOUT:-180}" \
	ffmpeg -nostdin -hide_banner -loglevel info \
	-f lavfi -i testsrc2=size=1920x1080:rate=30 \
	-pix_fmt nv12 -frames:v 120 -c:v h264_v4l2m2m \
	-b:v 6M -g 60 -f h264 "$stream" 2>&1 | tee "$out/encode.log"
ffmpeg_rc=${PIPESTATUS[0]}
printf 'FFmpeg exit status: %d\n' "$ffmpeg_rc" | tee "$out/status.txt"
((ffmpeg_rc == 0)) || exit "$ffmpeg_rc"
selected=$(sed -n 's/.*Using device \(\/dev\/video[0-9][0-9]*\).*/\1/p' \
	"$out/encode.log" | tail -n 1)
[[ -n "$selected" && -r "/sys/class/video4linux/${selected##*/}/name" ]] || exit 1
read -r selected_name < "/sys/class/video4linux/${selected##*/}/name"
printf 'FFmpeg selected %s (%s)\n' "$selected" "$selected_name" | tee -a "$out/status.txt"
[[ "$selected_name" == meson-venc-h264 ]] || exit 1
[[ -s "$stream" ]] || { printf '%s\n' 'FAIL: empty H.264 output.' >&2; exit 1; }

timeout --signal=TERM --kill-after=5s 180 \
	ffprobe -v error -count_packets -count_frames -select_streams v:0 \
	-show_entries stream=codec_name,profile,width,height,nb_read_packets,nb_read_frames \
	-of json "$stream" > "$out/probe.json" || exit 1
python3 - "$out/probe.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    s = json.load(f)["streams"][0]
expected = {
    "codec_name": "h264",
    "width": 1920,
    "height": 1080,
    "nb_read_packets": "120",
    "nb_read_frames": "120",
}
for key, value in expected.items():
    if s.get(key) != value:
        raise SystemExit(f"FAIL: {key}: expected {value!r}, got {s.get(key)!r}")
print(json.dumps(s, ensure_ascii=False, indent=2))
print("PASS: H.264 1920x1080, 120 packets, 120 software-decoded frames")
PY
probe_rc=$?
((probe_rc == 0)) || exit "$probe_rc"
timeout --signal=TERM --kill-after=5s 180 \
	ffmpeg -nostdin -hide_banner -loglevel info -xerror -i "$stream" \
	-f null - 2>&1 | tee "$out/decode.log" || exit 1

grep -i cma /proc/meminfo | tee "$out/cma-after.txt"
sha256sum "$stream" | tee "$out/stream.sha256"
printf 'PASS: output and logs are in %s\n' "$out" | tee -a "$out/status.txt"
