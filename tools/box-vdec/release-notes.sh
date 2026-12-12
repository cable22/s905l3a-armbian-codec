#!/usr/bin/env bash
# 从 .manifest.txt 生成 Release notes 到 stdout。
set -euo pipefail
[[ $# -eq 1 ]] || { echo "用法: $0 <manifest.txt>" >&2; exit 64; }
python3 - "$1" <<'PY'
import re, sys
text = open(sys.argv[1], encoding='utf-8').read()
def field(name):
    m = re.search(rf'^{re.escape(name)}\s*:\s*(.+)$', text, re.M)
    return m.group(1).strip() if m else ''
print('## 固件\n')
for name in ('目标机型', '内核版本', '基础镜像 sha256', '输出镜像', '输出 sha256'):
    print(f'- {name}: {field(name)}')
print('\n刷写方式同 ophub 官方镜像，刷回官方镜像可回滚。')
PY
