#!/usr/bin/env bash
# Requires an explicitly approved, already loaded amvenc_hevc candidate.
# This script never loads modules, kills unrelated processes or changes boot files.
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
if ! grep -q '^amvenc_hevc ' /proc/modules; then
	printf '%s\n' 'amvenc_hevc is not loaded; refusing to probe other encoders.' >&2
	exit 69
fi
for cmd in ffmpeg ffprobe python3 timeout tee v4l2-ctl; do
	if ! command -v "$cmd" >/dev/null; then
		printf 'Missing command: %s\n' "$cmd" >&2
		exit 69
	fi
done
found=
for path in /sys/class/video4linux/video*/name; do
	[[ -r "$path" ]] || continue
	read -r name < "$path"
	if [[ "$name" == meson-venc-hevc ]]; then
		found=${path%/name}
		found=/dev/${found##*/}
		break
	fi
done
if [[ -z "$found" ]]; then
	printf '%s\n' 'No V4L2 node named meson-venc-hevc was found.' >&2
	exit 69
fi
printf 'Expected HEVC encoder: %s\n' "$found"
v4l2-ctl -d "$found" -D

mkdir "$out" || exit
stream="$out/hevc-120.h265"
printf '%s\n' '== CMA before ==' | tee "$out/cma-before.txt"
grep -i cma /proc/meminfo | tee -a "$out/cma-before.txt"

printf '%s\n' '== Encoding exactly 120 NV12 frames =='
timeout --signal=TERM --kill-after=5s "${HEVC_TEST_TIMEOUT:-180}" \
	ffmpeg -nostdin -hide_banner -loglevel info \
	-f lavfi -i testsrc2=size=1920x1080:rate=30 \
	-pix_fmt nv12 -frames:v 120 -c:v hevc_v4l2m2m \
	-b:v 6M -g 60 -f hevc "$stream" 2>&1 | tee "$out/encode.log"
ffmpeg_rc=${PIPESTATUS[0]}
printf 'FFmpeg exit status: %d\n' "$ffmpeg_rc" | tee "$out/status.txt"
if ((ffmpeg_rc != 0)); then
	exit "$ffmpeg_rc"
fi
selected=$(sed -n 's/.*Using device \(\/dev\/video[0-9][0-9]*\).*/\1/p' \
	"$out/encode.log" | tail -n 1)
if [[ -z "$selected" || ! -r "/sys/class/video4linux/${selected##*/}/name" ]]; then
	printf '%s\n' 'FAIL: FFmpeg did not report a usable V4L2 device.' >&2
	exit 1
fi
read -r selected_name < "/sys/class/video4linux/${selected##*/}/name"
printf 'FFmpeg selected %s (%s)\n' "$selected" "$selected_name" | tee -a "$out/status.txt"
if [[ "$selected_name" != meson-venc-hevc ]]; then
	printf 'FAIL: selected device is not meson-venc-hevc: %s\n' "$selected_name" >&2
	exit 1
fi
if [[ ! -s "$stream" ]]; then
	printf '%s\n' 'FAIL: empty HEVC output.' >&2
	exit 1
fi

printf '%s\n' '== Packet and full software-decode frame counts =='
if ! ffprobe -v error -count_packets -count_frames -select_streams v:0 \
	-show_entries stream=codec_name,profile,width,height,nb_read_packets,nb_read_frames \
	-of json "$stream" > "$out/probe.json"; then
	exit 1
fi
python3 - "$out/probe.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    data = json.load(f)
s = data["streams"][0]
expected = {
    "codec_name": "hevc",
    "profile": "Main",
    "width": 1920,
    "height": 1080,
    "nb_read_packets": "120",
    "nb_read_frames": "120",
}
for key, value in expected.items():
    if s.get(key) != value:
        raise SystemExit(f"FAIL: {key}: expected {value!r}, got {s.get(key)!r}")
print(json.dumps(s, ensure_ascii=False, indent=2))
print("PASS: HEVC Main 1920x1080, 120 packets, 120 software-decoded frames")
PY
probe_rc=$?
if ((probe_rc != 0)); then
	exit "$probe_rc"
fi
if ! ffmpeg -nostdin -hide_banner -loglevel info -xerror -i "$stream" \
	-f null - 2>&1 | tee "$out/decode.log"; then
	exit 1
fi

printf '%s\n' '== CMA after ==' | tee "$out/cma-after.txt"
grep -i cma /proc/meminfo | tee -a "$out/cma-after.txt"
sha256sum "$stream" | tee "$out/stream.sha256"
printf 'PASS: output and logs are in %s\n' "$out"
