#!/usr/bin/env bash
# Read-only S905L3A HEVC encoder preflight; no module loading or efuse writes.
set -uo pipefail

status=0

printf '%s\n' '== system =='
uname -a
for path in /proc/device-tree/model /sys/firmware/devicetree/base/model; do
	if [[ -r "$path" ]]; then
		printf '%s: ' "$path"
		tr -d '\0' < "$path"
		printf '\n'
	fi
done
for path in /proc/device-tree/compatible /sys/firmware/devicetree/base/compatible; do
	if [[ -r "$path" ]]; then
		printf '%s:\n' "$path"
		tr '\0' '\n' < "$path"
	fi
done

printf '%s\n' '== matching headers =='
headers="/usr/src/linux-headers-$(uname -r)"
if [[ -d "$headers" ]]; then
	printf 'headers: %s\n' "$headers"
else
	printf 'MISSING: %s\n' "$headers"
fi

printf '%s\n' '== video devices and active processes =='
for path in /dev/video* /dev/HevcEnc /dev/amvenc*; do
	[[ -e "$path" ]] && ls -l "$path"
done
ps -C ffmpeg -C gst-launch-1.0 -o pid,comm,args 2>/dev/null || true
printf 'CMA: '
while IFS= read -r line; do
	printf '%s; ' "$line"
done < <(grep -i cma /proc/meminfo)
printf '\n'

printf '%s\n' '== nvmem devices (informational, not the vendor LIC2 interface) =='
for dev in /sys/bus/nvmem/devices/*; do
	[[ -e "$dev" ]] || continue
	printf 'device: %s\n' "${dev##*/}"
	if [[ -r "$dev/of_node/compatible" ]]; then
		tr '\0' '\n' < "$dev/of_node/compatible"
	fi
done

printf '%s\n' '== Vendor G12A LIC2: readl(0xff630000 + (0xe << 2)) =='
if [[ ! -r /sys/firmware/devicetree/base/compatible ]] ||
   ! grep -qzFx 'amlogic,g12a' /sys/firmware/devicetree/base/compatible; then
	printf '%s\n' 'FAIL: the running device tree is not amlogic,g12a.'
	status=1
elif ! command -v python3 >/dev/null; then
	printf '%s\n' 'FAIL: python3 is required for a read-only /dev/mem mapping.'
	status=1
else
	python3 - <<'PY'
import mmap
import os
import struct

base = 0xff630000
try:
    fd = os.open("/dev/mem", os.O_RDONLY)
except OSError as e:
    raise SystemExit(f"FAIL: read-only /dev/mem open: {e}")
try:
    try:
        region = mmap.mmap(fd, 0x1000, flags=mmap.MAP_SHARED,
                           prot=mmap.PROT_READ, offset=base)
    except OSError as e:
        raise SystemExit(f"FAIL: read-only efuse mapping: {e}")
    with region:
        raw = region[0x38:0x3c]
        lic2 = struct.unpack("<I", raw)[0]
        print(f"Vendor MMIO EFUSE_LIC2 @ {base + 0x38:#x}: "
              f"0x{lic2:08x} ({raw.hex(' ')})")
        if lic2 & (1 << 12):
            print("RESULT: bit 12 is 1; vendor HEVC encoding path is disabled.")
            raise SystemExit(2)
        print("RESULT: bit 12 is 0; only a controlled candidate test may proceed.")
finally:
    os.close(fd)
PY
	mmio_rc=$?
	if ((mmio_rc != 0)); then
		status=$mmio_rc
	fi
fi

printf '%s\n' '== loaded media modules =='
if [[ -r /proc/modules ]]; then
	grep -E '^(amvenc|meson_vdec|meson_efuse|nvmem_meson|videobuf2|v4l2)' /proc/modules || true
fi
printf '%s\n' 'Read-only checks complete. No modules or firmware were loaded, and no encoder was started.'
exit "$status"
