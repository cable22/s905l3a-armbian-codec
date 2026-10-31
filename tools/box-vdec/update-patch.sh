#!/usr/bin/env bash
# 跟随 ophub 上游更新：拉新基线 + 按顺序试探本地补丁序列
#
# 用途：ophub 升级内核后，检查 patches/vdec/*.patch 是否还能干净应用。
#       本脚本只做「拉基线文件 + 顺序应用补丁」，不碰盒子、不改任何正式文件。
#
# 用法：
#   ./update-patch.sh                    # 用默认 6.12.y / main
#   ./update-patch.sh 6.18.y main        # 指定分支
#
# 补丁涉及哪些文件是从补丁自身（+++ b/ 行）解析的，新增补丁不用改脚本。
set -euo pipefail

BRANCH="${1:-6.12.y}"
REF="${2:-main}"
RAW="https://raw.githubusercontent.com/ophub/linux-${BRANCH}/${REF}"

HERE="$(cd "$(dirname "$0")" && pwd)"
PATCH_DIR="${HERE}/../../patches/vdec"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

shopt -s nullglob
PATCHES=("$PATCH_DIR"/*.patch)
(( ${#PATCHES[@]} > 0 )) || { echo "没有补丁: $PATCH_DIR" >&2; exit 1; }

echo "== 拉取上游基线: ophub/linux-${BRANCH} @ ${REF} =="
FILES=()
for p in "${PATCHES[@]}"; do
  while IFS= read -r f; do
    FILES+=("$f")
  done < <(grep -o '^+++ b/.*' "$p" | sed 's|^+++ b/||')
done
mapfile -t FILES < <(printf '%s\n' "${FILES[@]}" | sort -u)

for f in "${FILES[@]}"; do
  mkdir -p "$WORK/$(dirname "$f")"
  curl -fsSL --max-time 30 "${RAW}/${f}" -o "$WORK/$f"
  echo "  $f ($(wc -l < "$WORK/$f") 行)"
done

cd "$WORK"
git init -q
git add -A >/dev/null 2>&1
git -c user.email=x@x -c user.name=x commit -qm baseline >/dev/null 2>&1

echo "== 按顺序应用补丁 =="
for p in "${PATCHES[@]}"; do
  name="$(basename "$p")"
  if git apply "$p" 2>"$WORK/err.log"; then
    echo "✅ $name"
  else
    echo "❌ $name"
    cat "$WORK/err.log"
    echo
    echo "→ 按 patches/vdec/README.md 的「打不上时怎么改」手动适配后重新生成补丁。"
    exit 1
  fi
done
echo "✅ 全部 ${#PATCHES[@]} 个补丁可干净应用到 ophub/linux-${BRANCH}@${REF}"
