#!/usr/bin/env bash
# 在临时目录检查全部解码/编码补丁，不部署、不连接盒子、不修改上游镜像。
# 用法：./update-patch.sh [6.12.y] [main|完整commit]
set -euo pipefail

BRANCH="${1:-6.12.y}"
REF="${2:-main}"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
ENCODER_REPO="https://github.com/ray38080289/meson-sm1-codecs.git"
ENCODER_COMMIT="eb7a44464af1c7793f793698e309abe4e6ad82da"
mkdir -p "$REPO/scratch"
WORK="$(mktemp -d "$REPO/scratch/update-patch.XXXXXX")"
trap 'rm -rf -- "$WORK"' EXIT

log() { printf '\n== %s ==\n' "$*"; }
die() { printf '错误: %s\n' "$*" >&2; exit 1; }
for cmd in curl tar git awk sed sort sha256sum; do
  command -v "$cmd" >/dev/null || die "缺少命令: $cmd"
done

APPLIED=0
apply_series() {
  local tree="$1"
  shift
  local patch
  for patch in "$@"; do
    [[ -f "$patch" ]] || die "补丁不存在: $patch"
    if ! git -C "$tree" apply --check "$patch" 2> "$WORK/apply-error.log"; then
      sed -n '1,100p' "$WORK/apply-error.log" >&2
      die "$patch 不能干净应用；请按补丁意图适配，不能跳过"
    fi
    git -C "$tree" apply "$patch"
    APPLIED=$((APPLIED + 1))
    printf '已应用: %s\n' "$(basename "$patch")"
  done
}

log "校验固定补丁的 SHA-256"
(cd "$REPO/patches" && sha256sum --check SHA256SUMS)

log "检查 ophub/linux-$BRANCH @ $REF 的解码补丁"
mkdir -p "$WORK/vdec"
FILES=()
for patch in "$REPO/patches/vdec/"*.patch "$REPO/patches/venc-integ/"*.patch; do
  [[ -f "$patch" ]] || die "没有内核树补丁"
  python3 - "$patch" <<'PY'
import sys
lines = open(sys.argv[1], encoding='utf-8').read().splitlines()
for i, line in enumerate(lines):
    if line.startswith('+++ b/'):
        block = '\n'.join(lines[max(0, i - 3):i])
        if '--- /dev/null' in block:
            continue
        path = line[6:]
        if path.startswith('/') or '..' in path:
            raise SystemExit(f'补丁包含不安全路径: {path}')
        print(path)
PY
done | sort -u > "$WORK/baseline-files"
while IFS= read -r file; do
  mkdir -p "$WORK/vdec/$(dirname "$file")"
  curl --fail --silent --show-error --location --retry 3 --connect-timeout 10 --max-time 60 \
    "https://raw.githubusercontent.com/ophub/linux-$BRANCH/$REF/$file" \
    --output "$WORK/vdec/$file"
  printf '基线文件: %s\n' "$file"
done < "$WORK/baseline-files"
apply_series "$WORK/vdec" "$REPO/patches/vdec/"*.patch
apply_series "$WORK/vdec" "$REPO/patches/venc-integ/"*.patch

log "检查固定编码源码基线的 H.264/HEVC 补丁"
printf '编码源码: %s @ %s\n' "$ENCODER_REPO" "$ENCODER_COMMIT"
curl --fail --silent --show-error --location --retry 3 --connect-timeout 10 --max-time 120 \
  "https://github.com/ray38080289/meson-sm1-codecs/archive/$ENCODER_COMMIT.tar.gz" \
  --output "$WORK/encoders.tar.gz"
mkdir "$WORK/encoders"
tar -xzf "$WORK/encoders.tar.gz" --strip-components=1 -C "$WORK/encoders"
apply_series "$WORK/encoders" "$REPO/patches/venc-h264/"*.patch
apply_series "$WORK/encoders" "$REPO/patches/venc-hevc/"*.patch

log "全部 $APPLIED 个补丁均通过应用检查"
printf '解码基线: ophub/linux-%s @ %s\n' "$BRANCH" "$REF"
printf '编码基线: %s @ %s\n' "$ENCODER_REPO" "$ENCODER_COMMIT"
printf '这只是源码补丁检查，不替代目标 headers 下的编译和实机帧数验收。\n'
