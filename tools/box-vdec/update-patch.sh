#!/usr/bin/env bash
# 跟随 ophub 上游更新：试探补丁能否干净打上新基线
#
# 用途：ophub 升级内核后，检查本地 g12a-hevc 补丁是否还能用。
#       本脚本只做「拉新基线 + 试探打补丁」，不碰盒子、不改任何正式文件。
#
# 用法：
#   ./update-patch.sh                    # 用默认 6.12.y / main
#   ./update-patch.sh 6.18.y main        # 指定分支
set -euo pipefail

BRANCH="${1:-6.12.y}"
REF="${2:-main}"
BASE_URL="https://raw.githubusercontent.com/ophub/linux-${BRANCH}/${REF}/drivers/staging/media/meson/vdec"

HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "== 拉取上游基线: ophub/linux-${BRANCH} @ ${REF} =="
curl -fsSL "${BASE_URL}/vdec_platform.c" -o "$WORK/vdec_platform.c"
echo "  基线文件行数: $(wc -l < "$WORK/vdec_platform.c")"

PATCH="${HERE}/../../patches/vdec/0001-meson-vdec-g12a-hevc.patch"
[[ -f "$PATCH" ]] || { echo "补丁不存在: $PATCH" >&2; exit 1; }

# 补丁内部路径是 a/drivers/.../vdec_platform.c，重建对应目录树
mkdir -p "$WORK/drivers/staging/media/meson/vdec"
mv "$WORK/vdec_platform.c" "$WORK/drivers/staging/media/meson/vdec/vdec_platform.c"

echo "== 试探补丁（git apply --check） =="
if (cd "$WORK" && git init -q && git add -A >/dev/null 2>&1 \
      && git -c user.email=x@x -c user.name=x commit -qm baseline >/dev/null 2>&1 \
      && git apply --check "$PATCH" 2>"$WORK/err.log"); then
  echo "✅ 补丁可直接干净打上，无需修改。"
else
  echo "❌ 补丁打不上，冲突如下："
  cat "$WORK/err.log"
  echo
  echo "→ 按 patches/vdec/README.md 的『步骤 3：打不上』手动适配。"
fi
