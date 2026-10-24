#!/usr/bin/env bash
# 硬解实测：多轮连跑 + CMA 检查 + 帧数判定
#
# ★ 判据：只看 frame 数，不看退出码 —— ffmpeg 空输出也会 rc=0（假阳性）。
#
# 用法：  ./vdec-test.sh <解码器> <片源> [轮次]
# 例：    ./vdec-test.sh hevc_v4l2m2m /root/vtest/h265_1080p30_4s.mp4 3
#         ./vdec-test.sh h264_v4l2m2m /root/vtest/h264_1080p30_8s.mp4
#         ./vdec-test.sh vp9_v4l2m2m  /root/vtest/vp9_720p.webm
set -uo pipefail

DEC="${1:?用法: vdec-test.sh <解码器> <片源> [轮次]}"
SRC="${2:?缺片源路径}"
N="${3:-3}"

echo "== CMA（0 帧时先看这里，<100MB 说明有残留进程占着） =="
grep -E 'CmaTotal|CmaFree' /proc/meminfo

for i in $(seq 1 "$N"); do
  timeout -k 5 60 ffmpeg -hide_banner -loglevel error -stats \
    -c:v "$DEC" -i "$SRC" -an -f null - > /tmp/dec.log 2>&1
  rc=$?
  fr=$(grep -o 'frame= *[0-9]*' /tmp/dec.log | tail -1 | grep -o '[0-9]*')
  echo "${DEC} run#${i} rc=${rc} frames=${fr:-0}"
  pkill -9 -x ffmpeg 2>/dev/null
  sleep 2
done

echo "== 收尾 CMA =="
grep CmaFree /proc/meminfo

cat <<'TIP'
判定：
  frames > 0           → 硬解打通
  frames = 0 且 CmaFree 低 → pkill -9 -x ffmpeg 后重跑
  frames = 0 连续多轮  → 排除随机初始化挂起（约 1/3 概率），再判驱动/固件层问题
TIP
