#!/usr/bin/env bash
# Verify a V4L2 decoder by exact output frame counts without killing other processes.
set -uo pipefail

if [[ $# -lt 3 || $# -gt 4 ]]; then
	printf 'Usage: %s DECODER SOURCE NEW_OUTPUT_DIRECTORY [ROUNDS]\n' "$0" >&2
	exit 64
fi
dec=$1
src=$2
out=$3
rounds=${4:-3}
capture_buffers=${VDEC_CAPTURE_BUFFERS:-0}
output_buffers=${VDEC_OUTPUT_BUFFERS:-0}
[[ $rounds =~ ^[1-9][0-9]*$ ]] || exit 64
[[ $capture_buffers =~ ^[0-9]+$ && $output_buffers =~ ^[0-9]+$ ]] || exit 64
if ((capture_buffers == 1 || output_buffers == 1)); then exit 64; fi
decoder_args=(-c:v "$dec")
if ((capture_buffers > 0)); then decoder_args+=(-num_capture_buffers "$capture_buffers"); fi
if ((output_buffers > 0)); then decoder_args+=(-num_output_buffers "$output_buffers"); fi
[[ -r $src ]] || { printf 'Unreadable source: %s\n' "$src" >&2; exit 66; }
[[ ! -e $out ]] || { printf 'Refusing to overwrite: %s\n' "$out" >&2; exit 65; }
for cmd in ffmpeg ffprobe timeout python3 sed; do
	command -v "$cmd" >/dev/null || exit 69
done
expected=$(timeout --signal=TERM --kill-after=5s 60 \
	ffprobe -v error -count_packets -select_streams v:0 \
	-show_entries stream=nb_read_packets -of default=noprint_wrappers=1:nokey=1 "$src")
[[ $expected =~ ^[1-9][0-9]*$ ]] || { printf 'Invalid packet count: %s\n' "$expected" >&2; exit 1; }

mkdir "$out" || exit
printf 'decoder=%s\nsource=%s\nexpected_frames=%s\nrounds=%s\ncapture_buffers=%s\noutput_buffers=%s\n' \
	"$dec" "$src" "$expected" "$rounds" "$capture_buffers" "$output_buffers" > "$out/config.txt"
sed -n '1,10p' "$out/config.txt"
status_line() {
	printf '%s\n' "$1" >> "$out/status.tsv"
	printf '%s\n' "$1" || true
}
grep -i cma /proc/meminfo > "$out/cma-before.txt"
status_line $'run\trc\tframes\texpected\tprogress\tresult'
failures=0
for ((i = 1; i <= rounds; i++)); do
	progress="$out/run-$i.progress"
	log="$out/run-$i.log"
	timeout --signal=TERM --kill-after=5s "${VDEC_TEST_TIMEOUT:-90}" \
		ffmpeg -nostdin -hide_banner -loglevel info -xerror \
		"${decoder_args[@]}" -i "$src" -an -nostats -progress "$progress" -f null - \
		> "$log" 2>&1
	rc=$?
	frame=$(sed -n 's/^frame=//p' "$progress" 2>/dev/null | tail -n 1)
	end=$(sed -n 's/^progress=//p' "$progress" 2>/dev/null | tail -n 1)
	selected=$(sed -n 's/.*Using device \(\/dev\/video[0-9][0-9]*\).*/\1/p' \
		"$log" | tail -n 1)
	selected_name=
	if [[ -n "$selected" && -r "/sys/class/video4linux/${selected##*/}/name" ]]; then
		read -r selected_name < "/sys/class/video4linux/${selected##*/}/name"
	fi
	selected_driver=$(sed -n "s/.*driver '\([^']*\)'.*/\1/p" "$log" | tail -n 1)
	result=PASS
	if ((rc != 0)) || [[ $frame != "$expected" || $end != end || $selected_driver != meson-vdec ]]; then
		result=FAIL
		failures=$((failures + 1))
	fi
	line=$(printf '%d\t%d\t%s\t%s\t%s\t%s' "$i" "$rc" "${frame:-0}" "$expected" \
		"${end:-missing}" "$result")
	status_line "$line"
	printf 'run=%d device=%s driver=%s node_name=%s\n' "$i" "${selected:-none}" \
		"${selected_driver:-unknown}" "${selected_name:-unknown}" >> "$out/devices.txt"
	sleep 1
done
grep -i cma /proc/meminfo > "$out/cma-after.txt"
if ((failures)); then
	status_line "$(printf 'FAIL: %d of %d runs failed' "$failures" "$rounds")"
	exit 1
fi
status_line "$(printf 'PASS: %d runs, each decoded %s frames through meson-vdec' \
	"$rounds" "$expected")"
