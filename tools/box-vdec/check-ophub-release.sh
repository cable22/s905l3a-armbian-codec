#!/usr/bin/env bash
# 检查 ophub 是否发布了新的 trixie arm64 server 镜像。
# 只输出元数据，不下载镜像、不修改仓库、不构建固件。
#
# 用法：
#   ./check-ophub-release.sh [current-tag-file]
#
# 默认读取 .github/ophub-last-release.txt；文件不存在时把最新 release 视为 new。
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$SCRIPT_DIR/.." && pwd)"
STATE_FILE="${1:-$REPO/.github/ophub-last-release.txt}"
RELEASES_URL="https://github.com/ophub/amlogic-s9xxx-armbian/releases"
CODENAME="trixie"

for cmd in curl python3; do
  command -v "$cmd" >/dev/null || { echo "缺少命令: $cmd" >&2; exit 69; }
done

latest_tag="$(curl --fail --silent --show-error --location --retry 3 \
  --connect-timeout 10 --max-time 60 "$RELEASES_URL" | \
python3 -c 'import re,sys
text=sys.stdin.read()
tags=set(re.findall(r"/ophub/amlogic-s9xxx-armbian/releases/tag/(Armbian_trixie_arm64_server_[0-9]+\.[0-9]+)", text))
if not tags: raise SystemExit("未找到 trixie server release")
print(max(tags, key=lambda t: tuple(map(int, t.rsplit("_",1)[1].split(".")))))')"

assets="$(curl --fail --silent --show-error --location --retry 3 \
  --connect-timeout 10 --max-time 60 \
  "https://github.com/ophub/amlogic-s9xxx-armbian/releases/expanded_assets/$latest_tag")"

asset_name="$(printf '%s' "$assets" | python3 -c 'import re,sys
text=sys.stdin.read()
pat=r"amlogic_s905l3a_trixie_6\.12\.[^/\"]+_server_[^/\"]+\.img\.gz"
files=sorted(set(re.findall(pat,text)))
if len(files)!=1: raise SystemExit(f"期望一个 S905L3A trixie 6.12 镜像，实际为: {files}")
print(files[0])')"

asset_url="https://github.com/ophub/amlogic-s9xxx-armbian/releases/download/$latest_tag/$asset_name"
previous=""
if [[ -f "$STATE_FILE" ]]; then
  previous="$(tr -d '\r\n' < "$STATE_FILE")"
fi

if [[ "$previous" == "$latest_tag" ]]; then
  status="unchanged"
  new_release=0
else
  status="new"
  new_release=1
fi

printf 'CODENAME=%s\n' "$CODENAME"
printf 'LATEST_TAG=%s\n' "$latest_tag"
printf 'PREVIOUS_TAG=%s\n' "$previous"
printf 'NEW_RELEASE=%s\n' "$new_release"
printf 'STATUS=%s\n' "$status"
printf 'ASSET_NAME=%s\n' "$asset_name"
printf 'ASSET_URL=%s\n' "$asset_url"
