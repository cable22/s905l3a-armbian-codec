#!/usr/bin/env bash
# 在镜像的 FAT 启动分区 uEnv.txt 的 APPEND 行加入 cma=512M（幂等）。
# 用法: ./set-boot-cma.sh <img> [FAT起始扇区]
set -euo pipefail
command -v mtype >/dev/null || { echo "缺少 mtype" >&2; exit 69; }
command -v mcopy >/dev/null || { echo "缺少 mcopy" >&2; exit 69; }
command -v mdel  >/dev/null || { echo "缺少 mdel"  >&2; exit 69; }

img="$1"; shift || true
start="${1:-}"
if [[ -z "$start" ]]; then
  start=$(sfdisk -d "$img" | awk -F'[=,]' '/type=c/{gsub(/ /,"",$2); print $2; exit}')
fi
[[ "$start" =~ ^[0-9]+$ ]] || { echo "FAT 起始扇区解析失败: $start" >&2; exit 1; }

fat="$img@@$(( start * 512 ))"
tmp=$(mktemp); trap 'rm -f "$tmp" "$tmp.new"' EXIT
mtype -i "$fat" ::/uEnv.txt > "$tmp" 2>/dev/null || { echo "读取 uEnv.txt 失败" >&2; exit 1; }
sed 's/\r$//' "$tmp" > "$tmp.new"; mv "$tmp.new" "$tmp"

python3 - "$tmp" <<'PY'
import re, sys
p = sys.argv[1]
lines = open(p, encoding='utf-8').read().splitlines()
out, changed = [], False
for line in lines:
    if line.startswith('APPEND='):
        body = line[len('APPEND='):]
        if re.search(r'(^|\s)cma=\S+', body):
            body = re.sub(r'cma=\S+', 'cma=512M', body)
        else:
            body = body.rstrip() + ' cma=512M'
        line = 'APPEND=' + body
        changed = True
    out.append(line)
if not changed:
    raise SystemExit('uEnv.txt 里没有 APPEND= 行')
open(p, 'w', encoding='utf-8').write('\n'.join(out) + '\n')
PY

mdel -i "$fat" ::/uEnv.txt >/dev/null 2>&1
mcopy -i "$fat" "$tmp" ::/uEnv.txt
echo "已写入 uEnv.txt（FAT start=$start）"
echo "== 回读验证 =="
mtype -i "$fat" ::/uEnv.txt 2>/dev/null | sed 's/\r$//' | grep '^APPEND=' | grep -o 'cma=[^ ]*'
