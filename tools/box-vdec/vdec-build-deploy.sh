#!/usr/bin/env bash
# meson-vdec out-of-tree 编译 + 部署（在盒子上以 root 执行）
#
# 用法：  ./vdec-build-deploy.sh [源码目录]                 默认 /root/vdec-build
#         ./vdec-build-deploy.sh --build-only [源码目录]    只编译，不安装/不重载
#
# ⚠️ 关键：部署后必须 sync。2026-10-14 实测——盒子硬断电后 ext4 日志回滚，
#          刚复制的 .ko 会退回旧版本（时间戳从 12:12 回退到 07:50），白忙一场。
set -euo pipefail

BUILD_ONLY=0
if [[ "${1:-}" == "--build-only" ]]; then
  BUILD_ONLY=1
  shift
fi
BUILD_DIR="${1:-/root/vdec-build}"
KREL="$(uname -r)"

[[ -d "$BUILD_DIR" ]] || { echo "源码目录不存在: $BUILD_DIR" >&2; exit 1; }

cd "$BUILD_DIR"
echo "== 编译 =="
make -C "/lib/modules/${KREL}/build" M="$PWD" modules

if (( BUILD_ONLY )); then
  echo "== 只编译模式：跳过部署 =="
  ls -la meson-vdec.ko
  modinfo meson-vdec.ko | grep -E '^(vermagic|firmware)' | head -12
  md5sum meson-vdec.ko
  exit 0
fi

echo "== 部署到 updates/（优先于 kernel/） =="
cp meson-vdec.ko "/lib/modules/${KREL}/updates/"
depmod -a
sync                       # ← 强制落盘，防断电回滚

echo "== 重新加载 =="
rmmod meson_vdec 2>/dev/null || true
modprobe meson_vdec

echo "== 结果 =="
ls -la "/lib/modules/${KREL}/updates/meson-vdec.ko"
v4l2-ctl -d /dev/video1 --list-formats-out 2>/dev/null | grep '^\[' || \
  echo "(格式列表暂未就绪，隔几秒再查一次)"
