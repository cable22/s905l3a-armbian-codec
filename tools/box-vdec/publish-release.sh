#!/usr/bin/env bash
# 把构建好的固件包发布成 GitHub Release。
# 用法：./publish-release.sh <tag> <固件目录> [标题]
#   tag        例如 firmware-6.12.111-20261212
#   固件目录   含 .img.gz、.img.gz.sha256、.manifest.txt 的目录
#   标题       可选，默认用 tag
#
# 可选环境变量：
#   RELEASE_REPO  目标仓库，默认从当前目录的 origin 推断
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

log() { printf '\n== %s ==\n' "$*"; }
die() { printf '错误: %s\n' "$*" >&2; exit 1; }

[[ $# -ge 2 && $# -le 3 ]] || { sed -n '2,3p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 64; }
tag=$1
bundle="$2"
title="${3:-$tag}"
[[ "$tag" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "tag 不合法: $tag"
[[ -d "$bundle" ]] || die "固件目录不存在: $bundle"

for cmd in gh sha256sum gzip python3; do
  command -v "$cmd" >/dev/null || die "缺少命令: $cmd"
done

repo="${RELEASE_REPO:-}"
if [[ -z "$repo" ]]; then
  remote="$(git -C "$REPO" remote get-url origin 2>/dev/null || true)"
  [[ "$remote" =~ github\.com[:/]([^/]+/[^/.]+)(\.git)?$ ]] && repo="${BASH_REMATCH[1]}"
fi
[[ -n "$repo" ]] || die "找不到 GitHub 仓库，设置 RELEASE_REPO=owner/repo"

img=$(find "$bundle" -maxdepth 1 -name '*.img.gz' | head -1)
sha=$(find "$bundle" -maxdepth 1 -name '*.img.gz.sha256' | head -1)
manifest=$(find "$bundle" -maxdepth 1 -name '*.manifest.txt' | head -1)
license=$(find "$bundle" -maxdepth 1 -name '*LICENSE*.txt' -o -name 'monet-LICENSE.txt' | head -1)
[[ -n "$img" && -n "$sha" && -n "$manifest" ]] || die "固件目录需要 .img.gz、.img.gz.sha256、.manifest.txt"

log "校验固件包"
(cd "$(dirname "$img")" && sha256sum -c "$(basename "$sha")") || die "SHA-256 校验失败"
gzip -t "$img" || die "gzip 校验失败"
[[ -n "$license" ]] || echo "提示: 没找到独立的第三方固件许可证文件（镜像内已写入 monet-LICENSE.txt）" >&2

log "生成 Release notes"
notes="$(mktemp)"
python3 - "$manifest" > "$notes" <<'PY'
import re, sys
text = open(sys.argv[1], encoding='utf-8').read()
def field(name):
    m = re.search(rf'^{re.escape(name)}\s*:\s*(.+)$', text, re.M)
    return m.group(1).strip() if m else ''
print('## 固件\n')
for name in ('目标机型', '内核版本', '基础镜像 sha256', '输出镜像', '输出 sha256'):
    print(f'- {name}: {field(name)}')
mods = re.findall(r'^(/lib/modules/\S+\.ko)\n\s+([0-9a-f]{64})', text, re.M)
if mods:
    print('\n## 模块\n')
    for path, sha in mods:
        print(f'- `{path}` `{sha}`')
print('\n刷写方式同 ophub 官方镜像，刷回官方镜像可回滚。')
PY
cat "$notes"

log "创建 Release $tag"
if gh release view "$tag" --repo "$repo" >/dev/null 2>&1; then
  echo "Release $tag 已存在" >&2
  exit 1
fi
assets=("$img" "$sha" "$manifest")
[[ -n "$license" ]] && assets+=("$license")
gh release create "$tag" \
  --repo "$repo" \
  --title "$title" \
  --notes-file "$notes" \
  "${assets[@]}"
rm -f "$notes"

echo "https://github.com/$repo/releases/tag/$tag"
