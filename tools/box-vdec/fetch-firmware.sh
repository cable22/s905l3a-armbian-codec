#!/usr/bin/env bash
# CI/发布辅助：从可信 URL 下载第三方固件到构建脚本期望位置，并校验 SHA-256。
# 本脚本不下载或发布厂商 .ko，只取镜像打包必需的固件/许可证。
#
# 必需环境变量：
#   AVC_FIRMWARE_URL       ga_h264_enc_cabac.bin 下载 URL
#   HEVC_FIRMWARE_URL      monet.bin 下载 URL
#   HEVC_LICENSE_URL       monet-LICENSE.txt 下载 URL
# 可选：
#   FIRMWARE_DOWNLOAD_DIR  下载临时目录（默认 REPO/scratch/firmware-download）
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$SCRIPT_DIR/.." && pwd)"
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
command -v curl >/dev/null || { echo "缺少命令: curl" >&2; exit 69; }

mkdir -p "$TMP" "$(dirname "$AVC_DEST")" "$HEVC_DIR"
fetch_verify() {
  local url=$1 dest=$2 expected=$3 name=$4
  local tmp="$TMP/$name.$$"
  curl --fail --silent --show-error --location --retry 3 --connect-timeout 10 --max-time 120 "$url" --output "$tmp"
  local actual
  actual="$(sha256sum "$tmp" | awk '{print $1}')"
  [[ "$actual" == "$expected" ]] || { echo "$name SHA-256 不匹配: $actual != $expected" >&2; exit 1; }
  install -m 644 "$tmp" "$dest"
  rm -f "$tmp"
  printf '%s OK %s\n' "$name" "$actual"
}

fetch_verify "$AVC_FIRMWARE_URL" "$AVC_DEST" "$AVC_SHA" "ga_h264_enc_cabac.bin"
fetch_verify "$HEVC_FIRMWARE_URL" "$HEVC_DEST" "$HEVC_SHA" "monet.bin"

tmp_license="$TMP/monet-LICENSE.txt.$$"
curl --fail --silent --show-error --location --retry 3 --connect-timeout 10 --max-time 60 \
  "$HEVC_LICENSE_URL" --output "$tmp_license"
install -m 644 "$tmp_license" "$LICENSE_DEST"
rm -f "$tmp_license"
printf '%s OK\n' 'monet-LICENSE.txt'
