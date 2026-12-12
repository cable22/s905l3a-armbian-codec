#!/usr/bin/env bash
# CI/发布辅助：从可信 URL 下载第三方固件到构建脚本期望位置，并校验 SHA-256。
# 本脚本不下载或发布厂商 .ko，只取镜像打包必需的固件/许可证。
#
# AVC_FIRMWARE_URL 必须指向 CoreELEC 的 h264_enc.bin PACK 容器；脚本会提取
# 其中的 ga_h264_enc_cabac.bin 条目并校验 SHA-256。
#
# 必需环境变量：
#   AVC_FIRMWARE_URL       h264_enc.bin 容器下载 URL
#   HEVC_FIRMWARE_URL      monet.bin 下载 URL
#   HEVC_LICENSE_URL       monet-LICENSE.txt 下载 URL
# 可选：
#   FIRMWARE_DOWNLOAD_DIR  下载临时目录（默认 REPO/scratch/firmware-download）
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
TMP="${FIRMWARE_DOWNLOAD_DIR:-$REPO/scratch/firmware-download}"
AVC_DEST="$REPO/artifacts/box-vdec/vendor/ga_h264_enc_cabac.bin"
HEVC_DIR="$REPO/artifacts/box-hevc/candidate-6.12.111-ophub"
HEVC_DEST="$HEVC_DIR/monet.bin"
LICENSE_DEST="$HEVC_DIR/monet-LICENSE.txt"

AVC_SHA='b93018e4e3d04fd9e69eeaaf4a12f868d2c9d1a51a9b8a8b3b409e387d36fe8b'
HEVC_SHA='d1adb38a81e6331208317a069e0682f5b0d0510fe5fbc6882519e185bf07aedd'

for var in AVC_FIRMWARE_URL HEVC_FIRMWARE_URL HEVC_LICENSE_URL; do
  [[ -n "${!var:-}" ]] || { echo "缺少环境变量: $var" >&2; exit 64; }
done
for cmd in curl sha256sum python3 install; do
  command -v "$cmd" >/dev/null || { echo "缺少命令: $cmd" >&2; exit 69; }
done

mkdir -p "$TMP" "$(dirname "$AVC_DEST")" "$HEVC_DIR"
fetch() {
  curl --fail --silent --show-error --location --retry 3 --connect-timeout 10 --max-time 120 "$1" --output "$2"
}

avc_pack="$TMP/h264_enc.bin.$$"
fetch "$AVC_FIRMWARE_URL" "$avc_pack"
python3 - "$avc_pack" "$AVC_DEST" <<'PY'
import hashlib, struct, sys
pack, dest = sys.argv[1:3]
buf = open(pack, 'rb').read()
if buf[256:260] == b'KCAP':
    buf = buf[256:]
if buf[:4] != b'KCAP':
    raise SystemExit('AVC_FIRMWARE_URL 不是有效的 Amlogic KCAP 容器')
off = 256
while off + 256 <= len(buf):
    info = buf[off:off + 256]
    length = struct.unpack_from('<i', info, 96)[0]
    if not length:
        break
    fw = buf[off + 256:off + 256 + length]
    size = struct.unpack_from('<i', fw, 200)[0]
    name = info[:32].split(b'\0')[0].decode()
    if name == 'ga_h264_enc_cabac.bin':
        data = fw[512:512 + size]
        expected = 'b93018e4e3d04fd9e69eeaaf4a12f868d2c9d1a51a9b8a8b3b409e387d36fe8b'
        actual = hashlib.sha256(data).hexdigest()
        if actual != expected:
            raise SystemExit(f'ga_h264_enc_cabac.bin SHA-256 不匹配: {actual} != {expected}')
        open(dest, 'wb').write(data)
        print(f'ga_h264_enc_cabac.bin OK {actual}')
        break
    off += 256 + length
else:
    raise SystemExit('容器中未找到 ga_h264_enc_cabac.bin')
PY
rm -f "$avc_pack"

fetch_verify() {
  local url=$1 dest=$2 expected=$3 name=$4
  local tmp="$TMP/$name.$$"
  fetch "$url" "$tmp"
  local actual
  actual="$(sha256sum "$tmp" | awk '{print $1}')"
  [[ "$actual" == "$expected" ]] || { echo "$name SHA-256 不匹配: $actual != $expected" >&2; exit 1; }
  install -m 644 "$tmp" "$dest"
  rm -f "$tmp"
  printf '%s OK %s\n' "$name" "$actual"
}

fetch_verify "$HEVC_FIRMWARE_URL" "$HEVC_DEST" "$HEVC_SHA" "monet.bin"

tmp_license="$TMP/monet-LICENSE.txt.$$"
fetch "$HEVC_LICENSE_URL" "$tmp_license"
install -m 644 "$tmp_license" "$LICENSE_DEST"
rm -f "$tmp_license"
printf '%s OK\n' 'monet-LICENSE.txt'
