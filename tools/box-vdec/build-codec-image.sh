#!/usr/bin/env bash
# 从 ophub 发布镜像提取准确 headers，重打补丁、重编三模块并构建双编码镜像。
# 不部署模块、不连接盒子、不刷机；新版本必须重新实机验收。
#
# 用法：./build-codec-image.sh --kernel-commit <完整commit> [选项]
#   --release-tag <tag>          ophub release；默认选择 trixie server 最新发布
#   --base <本地镜像>           使用指定 .img.gz/.img.xz/.img，不自动选择 release
#   --base-sha256 <哈希>         可选，核对基础镜像的既有 SHA-256
#   --kernel-commit <commit>    ophub/linux-<series>.y 的完整 40 位 commit（必填）
#   --kernel-series <6.12>      内核系列（默认 6.12）
#   --codename <trixie>         自动选择镜像的发行版代号（默认 trixie）
#   --toolchain <目录>          已解压 Arm GNU 工具链
#   --toolchain-release <版本>  自动获取的版本（默认 15.3.rel2）
#   --allow-compiler-mismatch   明确允许与内核原编译器不同，并在清单记录
#   --workdir <目录>            新的构建目录（默认 scratch/image-build/codec-<release>）
#   --artifacts-dir <目录>      新的模块输出目录（默认 artifacts/box-codec/candidate-*）
#   --outdir <目录>             镜像输出目录（默认 artifacts/box-vdec/images）
#   --keep-work                 保留镜像打包中间文件及原始解压镜像
#   -h|--help                   显示帮助
#
# 例：./build-codec-image.sh --kernel-commit e639d896... --base <官方.img.gz>
# 自动下载使用 GitHub 公开页面，不需要 API token。JOBS 可设置并行编译数。
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
ENCODER_REPO="https://github.com/ray38080289/meson-sm1-codecs"
ENCODER_COMMIT="eb7a44464af1c7793f793698e309abe4e6ad82da"
TAG=""; BASE=""; BASE_SHA=""; KERNEL_COMMIT=""
KERNEL_SERIES="6.12"; CODENAME="trixie"
TOOLCHAIN=""; TOOLCHAIN_RELEASE="15.3.rel2"; ALLOW_COMPILER_MISMATCH=0
WORKDIR=""; ARTIFACTS_DIR=""; OUTDIR="$REPO/artifacts/box-vdec/images"
KEEP_WORK=0

usage() { sed -n '2,23p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }
while (( $# )); do
  case "$1" in
    --release-tag) TAG="${2:?}"; shift 2 ;;
    --base) BASE="${2:?}"; shift 2 ;;
    --base-sha256) BASE_SHA="${2:?}"; shift 2 ;;
    --kernel-commit) KERNEL_COMMIT="${2:?}"; shift 2 ;;
    --kernel-series) KERNEL_SERIES="${2:?}"; shift 2 ;;
    --codename) CODENAME="${2:?}"; shift 2 ;;
    --toolchain) TOOLCHAIN="${2:?}"; shift 2 ;;
    --toolchain-release) TOOLCHAIN_RELEASE="${2:?}"; shift 2 ;;
    --allow-compiler-mismatch) ALLOW_COMPILER_MISMATCH=1; shift ;;
    --workdir) WORKDIR="${2:?}"; shift 2 ;;
    --artifacts-dir) ARTIFACTS_DIR="${2:?}"; shift 2 ;;
    --outdir) OUTDIR="${2:?}"; shift 2 ;;
    --keep-work) KEEP_WORK=1; shift ;;
    -h|--help) usage 0 ;;
    *) printf '未知参数: %s\n' "$1" >&2; usage 1 ;;
  esac
done

log() { printf '\n== %s ==\n' "$*"; }
info() { printf '   %s\n' "$*"; }
die() { printf '错误: %s\n' "$*" >&2; exit 1; }
for cmd in bash curl python3 tar git make gcc xz gzip sfdisk dd debugfs mcopy modinfo sha256sum cmp readlink file; do
  command -v "$cmd" >/dev/null || die "缺少命令: $cmd"
done
[[ "$KERNEL_COMMIT" =~ ^[0-9a-f]{40}$ ]] || die "--kernel-commit 必须是完整 40 位小写 commit，不能用漂移的分支名"
[[ "$KERNEL_SERIES" =~ ^[0-9]+\.[0-9]+$ ]] || die "不支持的内核系列: $KERNEL_SERIES"
[[ "$CODENAME" =~ ^[a-z][a-z0-9-]*$ ]] || die "不支持的发行版代号"
[[ "$TOOLCHAIN_RELEASE" =~ ^[0-9]+\.[0-9]+\.rel[0-9]+$ ]] || die "不支持的工具链版本"
[[ -z "$TAG" || "$TAG" =~ ^[A-Za-z0-9._-]+$ ]] || die "release tag 含不安全字符"
[[ -z "$BASE_SHA" || "$BASE_SHA" =~ ^[0-9a-f]{64}$ ]] || die "基础镜像 SHA-256 格式错误"
JOBS="${JOBS:-$(nproc)}"
[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || die "JOBS 必须是正整数"

fetch() {
  curl --fail --silent --show-error --location --retry 3 --connect-timeout 10 --max-time 900 "$1" --output "$2"
}

if [[ -z "$BASE" && -z "$TAG" ]]; then
  log "查询最新 ophub $CODENAME server release"
  TAG="$(curl --fail --silent --show-error --location --retry 3 --connect-timeout 10 --max-time 60 \
    'https://github.com/ophub/amlogic-s9xxx-armbian/releases' | \
    python3 -c 'import re,sys
text=sys.stdin.read()
tags=set(re.findall(r"/ophub/amlogic-s9xxx-armbian/releases/tag/(Armbian_"+re.escape(sys.argv[1])+r"_arm64_server_[0-9]+\.[0-9]+)",text))
if not tags: raise SystemExit("未找到匹配的 ophub release")
print(max(tags,key=lambda tag: tuple(map(int,tag.rsplit("_",1)[1].split(".")))))' "$CODENAME")"
fi
[[ -n "$TAG" ]] || TAG="local-image"
[[ -z "$WORKDIR" ]] && WORKDIR="$REPO/scratch/image-build/codec-$TAG"
[[ ! -e "$WORKDIR" ]] || die "工作目录已存在，拒绝混用旧产物: $WORKDIR"
mkdir -p "$WORKDIR" "$REPO/scratch/image-build/download" "$OUTDIR"
WORKDIR="$(readlink -f "$WORKDIR")"
OUTDIR="$(readlink -f "$OUTDIR")"

if [[ -z "$BASE" ]]; then
  log "选择 $TAG 的 S905L3A / $CODENAME / $KERNEL_SERIES 镜像"
  filename="$(curl --fail --silent --show-error --location --retry 3 --connect-timeout 10 --max-time 60 \
    "https://github.com/ophub/amlogic-s9xxx-armbian/releases/expanded_assets/$TAG" | \
    python3 -c 'import re,sys
tag,series,codename=sys.argv[1:]
text=sys.stdin.read()
pattern=r"amlogic_s905l3a_"+re.escape(codename)+r"_"+re.escape(series)+r"\.[^/\"]+_server_[^/\"]+\.img\.gz"
files=sorted(set(re.findall(pattern,text)))
if len(files) != 1: raise SystemExit(f"期望一个镜像资产，实际为: {files}")
print(files[0])' "$TAG" "$KERNEL_SERIES" "$CODENAME")"
  BASE="$REPO/scratch/image-build/download/$filename"
  if [[ ! -s "$BASE" ]]; then
    log "下载 ophub 官方镜像"
    fetch "https://github.com/ophub/amlogic-s9xxx-armbian/releases/download/$TAG/$filename" "$BASE"
  fi
fi
[[ -f "$BASE" ]] || die "基础镜像不存在: $BASE"
BASE="$(readlink -f "$BASE")"
BASE_HASH="$(sha256sum "$BASE" | awk '{print $1}')"
if [[ -n "$BASE_SHA" ]]; then
  [[ "$BASE_HASH" == "$BASE_SHA" ]] || die "基础镜像 SHA-256 不匹配: $BASE_HASH != $BASE_SHA"
fi
info "基础镜像: $BASE"
info "SHA-256: $BASE_HASH"

log "准备与内核一致的交叉编译器"
TOOLCHAIN_ARCHIVE=""
if [[ -z "$TOOLCHAIN" ]]; then
  archive="arm-gnu-toolchain-$TOOLCHAIN_RELEASE-x86_64-aarch64-none-linux-gnu"
  TOOLCHAIN="$REPO/scratch/toolchains/$archive"
  TOOLCHAIN_ARCHIVE="$REPO/scratch/toolchains/$archive.tar.xz"
  if [[ ! -x "$TOOLCHAIN/bin/aarch64-none-linux-gnu-gcc" ]]; then
    [[ ! -e "$TOOLCHAIN" ]] || die "工具链目录不完整: $TOOLCHAIN"
    mkdir -p "$REPO/scratch/toolchains"
    [[ -s "$TOOLCHAIN_ARCHIVE" ]] || fetch \
      "https://github.com/ophub/kernel/releases/download/toolchain/$archive.tar.xz" "$TOOLCHAIN_ARCHIVE"
    xz -t "$TOOLCHAIN_ARCHIVE"
    tar -tf "$TOOLCHAIN_ARCHIVE" > "$TOOLCHAIN_ARCHIVE.file-list"
    top="$(sed -n '1s%/.*%%p' "$TOOLCHAIN_ARCHIVE.file-list")"
    [[ "$top" == "$archive" ]] || die "工具链压缩包顶层目录异常: $top"
    tar -xJf "$TOOLCHAIN_ARCHIVE" -C "$REPO/scratch/toolchains"
  fi
fi
TOOLCHAIN="$(readlink -f "$TOOLCHAIN")"
CROSS="$TOOLCHAIN/bin/aarch64-none-linux-gnu-"
[[ -x "${CROSS}gcc" ]] || die "找不到交叉编译器: ${CROSS}gcc"
COMPILER="$("${CROSS}gcc" --version | sed -n '1p')"
info "$COMPILER"

log "从基础镜像提取准确 headers 和配置"
IMG="$WORKDIR/base.img"
case "$BASE" in
  *.img.gz) gzip -dc -- "$BASE" > "$IMG" ;;
  *.img.xz) xz -dc -- "$BASE" > "$IMG" ;;
  *.img) cp --reflink=auto -- "$BASE" "$IMG" ;;
  *) die "本入口支持 .img.gz、.img.xz 或 .img 基础镜像" ;;
esac
read -r BOOT_START START SIZE < <(sfdisk --json "$IMG" | python3 -c 'import json,sys
parts=json.load(sys.stdin)["partitiontable"]["partitions"]
boots=[p for p in parts if p.get("type") == "c"]
roots=[p for p in parts if p.get("type") == "83"]
if len(boots) != 1 or not roots: raise SystemExit("无法唯一确定 FAT 启动分区和 Linux 根分区")
p=max(roots,key=lambda p:p["size"])
print(boots[0]["start"],p["start"],p["size"])')
dd if="$IMG" of="$WORKDIR/rootfs.ext4" bs=1M iflag=skip_bytes,count_bytes \
  skip=$((START * 512)) count=$((SIZE * 512)) status=none
mkdir -p "$WORKDIR/image-files"
debugfs -R "rdump /usr/src $WORKDIR/image-files" "$WORKDIR/rootfs.ext4" \
  > "$WORKDIR/extract-headers.log" 2>&1
shopt -s nullglob
header_candidates=("$WORKDIR/image-files/src"/linux-headers-*)
shopt -u nullglob
(( ${#header_candidates[@]} == 1 )) || die "镜像中没有唯一 headers 目录"
IMAGE_HEADERS="${header_candidates[0]}"
KVER="$(sed -n '1p' "$IMAGE_HEADERS/include/config/kernel.release")"
[[ "$KVER" == "$KERNEL_SERIES".*-ophub ]] || die "镜像 headers 与内核系列不符: $KVER"
[[ -s "$IMAGE_HEADERS/Module.symvers" ]] || die "镜像 headers 缺少 Module.symvers"
info "镜像 headers: $KVER"
info "Module.symvers: $(sha256sum "$IMAGE_HEADERS/Module.symvers" | awk '{print $1}')"

mkdir -p "$WORKDIR/boot"
mcopy -n -i "$IMG@@$((BOOT_START * 512))" "::/config-$KVER" "$WORKDIR/boot/config-$KVER"
mcopy -n -i "$IMG@@$((BOOT_START * 512))" "::/dtb/amlogic/meson-g12a-s905l3a-e900v22c.dtb" \
  "$WORKDIR/boot/meson-g12a-s905l3a-e900v22c.dtb"
cp -a "$IMAGE_HEADERS" "$WORKDIR/build-headers"
cp "$WORKDIR/boot/config-$KVER" "$WORKDIR/build-headers/.config"
expected_compiler="Arm GNU Toolchain ${TOOLCHAIN_RELEASE/.rel/.Rel}"
if ! grep -Fq "$expected_compiler" "$WORKDIR/build-headers/include/generated/compile.h"; then
  (( ALLOW_COMPILER_MISMATCH )) || die "工具链与内核原编译器不同；如需继续必须显式 --allow-compiler-mismatch"
  printf '警告：已明确允许编译器与镜像内核不同。\n' >&2
fi

run_make() {
  local output="$1"
  shift
  if ! "$@" > "$output" 2>&1; then
    sed -n '1,160p' "$output" >&2
    die "构建失败，完整日志: $output"
  fi
}
log "为 x86_64 主机重建 headers 的辅助工具"
# 镜像内 headers 的 fixdep/modpost/mk_elfconfig 是 ARM64 二进制，x86_64 宿主无法执行
# （Exec format error）。不能跑 olddefconfig：auto.conf.cmd 固定了原 CI 的绝对路径，会
# 触发 syncconfig 并调用 ARM64 的 scripts/kconfig/conf。直接用 gcc 重建这三个 host 工具，
# 只使用 scripts/include（不能加内核 include/linux，否则与 glibc 类型冲突）。
HOSTCC_BIN="${HOSTCC:-gcc}"
HOST_FLAGS="-Wall -O2 -fomit-frame-pointer -std=gnu11 -D_FILE_OFFSET_BITS=64 -D_LARGEFILE_SOURCE -I$WORKDIR/build-headers/scripts/include"
{
  printf '# x86-64 host 工具重建（原始二进制为 ARM64）\n'
  printf '# HOSTCC: %s\n' "$("$HOSTCC_BIN" --version | sed -n '1p')"
  printf '# flags: %s\n' "$HOST_FLAGS"
} > "$WORKDIR/prepare-headers.log"
build_host_tool() {
  local output="$1"
  shift
  if ! "$HOSTCC_BIN" $HOST_FLAGS -o "$output" "$@" >> "$WORKDIR/prepare-headers.log" 2>&1; then
    die "主机工具编译失败，日志: $WORKDIR/prepare-headers.log"
  fi
}
HDR="$WORKDIR/build-headers"
build_host_tool "$HDR/scripts/basic/fixdep" "$HDR/scripts/basic/fixdep.c"
build_host_tool "$HDR/scripts/mod/mk_elfconfig" "$HDR/scripts/mod/mk_elfconfig.c"
build_host_tool "$HDR/scripts/mod/modpost" \
  "$HDR/scripts/mod/modpost.c" "$HDR/scripts/mod/file2alias.c" \
  "$HDR/scripts/mod/sumversion.c" "$HDR/scripts/mod/symsearch.c"
for tool in "$HDR/scripts/basic/fixdep" "$HDR/scripts/mod/modpost" "$HDR/scripts/mod/mk_elfconfig"; do
  file -b "$tool" | grep -q 'x86-64' || die "主机工具架构不是 x86-64: $tool"
done
info "已重建 fixdep/modpost/mk_elfconfig 为 x86-64"
# 确认 Module.symvers 未被改动
ORIG_SYMVERS="$(sha256sum "$IMAGE_HEADERS/Module.symvers" | awk '{print $1}')"
[[ "$(sha256sum "$HDR/Module.symvers" | awk '{print $1}')" == "$ORIG_SYMVERS" ]] ||
  die "构建头文件的 Module.symvers 与镜像原始值不符"

log "获取固定源码并重新应用全部补丁"
"$SCRIPT_DIR/update-patch.sh" "$KERNEL_SERIES.y" "$KERNEL_COMMIT" > "$WORKDIR/patch-check.log"
mkdir "$WORKDIR/source" "$WORKDIR/kernel-git"
# source 目录自身必须是独立 git 仓库：否则 git apply 会向上找到工作区仓库，
# 把补丁应用位置搞错。用 init 建立空仓库，只用于让 git apply 正确解析 -p1。
git -C "$WORKDIR/source" init -q
git clone --quiet --depth 1 --filter=blob:none --no-checkout \
  "https://github.com/ophub/linux-$KERNEL_SERIES.y.git" "$WORKDIR/kernel-git"
git -C "$WORKDIR/kernel-git" fetch --quiet --depth 1 origin "$KERNEL_COMMIT"
git -C "$WORKDIR/kernel-git" cat-file -e "$KERNEL_COMMIT^{commit}"
git -C "$WORKDIR/kernel-git" archive "$KERNEL_COMMIT" \
  drivers/staging/media/meson/vdec \
  drivers/staging/media/Kconfig drivers/staging/media/Makefile | \
  tar -x -C "$WORKDIR/source"
fetch "$ENCODER_REPO/archive/$ENCODER_COMMIT.tar.gz" "$WORKDIR/encoders.tar.gz"
tar -xzf "$WORKDIR/encoders.tar.gz" --strip-components=1 -C "$WORKDIR/source"
apply_series() {
  local patch
  for patch in "$@"; do
    git -C "$WORKDIR/source" apply "$patch" || die "补丁应用失败: $patch"
  done
}
apply_series "$REPO/patches/vdec/"*.patch
apply_series "$REPO/patches/venc-integ/"*.patch
apply_series "$REPO/patches/venc-h264/"*.patch
apply_series "$REPO/patches/venc-hevc/"*.patch

build_module() {
  local source="$1" module="$2"
  log "编译 $module ($KVER)"
  run_make "$WORKDIR/$module.build.log" make -C "$WORKDIR/build-headers" \
    M="$source" ARCH=arm64 CROSS_COMPILE="$CROSS" HOSTCC="${HOSTCC:-gcc}" \
    -j"$JOBS" modules
  [[ -s "$source/$module.ko" ]] || die "没有生成 $module.ko"
  [[ "$(modinfo -F vermagic "$source/$module.ko")" == "$KVER "* ]] || die "$module vermagic 不匹配"
  info "$(sha256sum "$source/$module.ko" | awk '{print $1}')  $module.ko"
}
build_module "$WORKDIR/source/drivers/staging/media/meson/vdec" meson-vdec
build_module "$WORKDIR/source/venc-h264" amvenc_avc
build_module "$WORKDIR/source/venc-hevc" amvenc_hevc

[[ -z "$ARTIFACTS_DIR" ]] && ARTIFACTS_DIR="$REPO/artifacts/box-codec/candidate-$KVER-${KERNEL_COMMIT:0:12}"
[[ ! -e "$ARTIFACTS_DIR" ]] || die "模块输出目录已存在，拒绝混用: $ARTIFACTS_DIR"
mkdir -p "$ARTIFACTS_DIR"
cp "$WORKDIR/source/drivers/staging/media/meson/vdec/meson-vdec.ko" "$ARTIFACTS_DIR/"
cp "$WORKDIR/source/venc-h264/amvenc_avc.ko" "$ARTIFACTS_DIR/"
cp "$WORKDIR/source/venc-hevc/amvenc_hevc.ko" "$ARTIFACTS_DIR/"
AVC_FIRMWARE="$REPO/artifacts/box-vdec/vendor/ga_h264_enc_cabac.bin"
HEVC_SOURCE="$REPO/artifacts/box-hevc/candidate-6.12.111-ophub"
for input in "$AVC_FIRMWARE" "$HEVC_SOURCE/monet.bin" "$HEVC_SOURCE/monet-LICENSE.txt"; do
  [[ -s "$input" ]] || die "缺少固件或许可证: $input"
done
[[ "$(sha256sum "$AVC_FIRMWARE" | awk '{print $1}')" == b93018e4e3d04fd9e69eeaaf4a12f868d2c9d1a51a9b8a8b3b409e387d36fe8b ]] \
  || die "H.264 固件哈希与已验证基线不同"
[[ "$(sha256sum "$HEVC_SOURCE/monet.bin" | awk '{print $1}')" == d1adb38a81e6331208317a069e0682f5b0d0510fe5fbc6882519e185bf07aedd ]] \
  || die "HEVC 固件哈希与公开固定来源不同"
cp "$AVC_FIRMWARE" "$HEVC_SOURCE/monet.bin" "$HEVC_SOURCE/monet-LICENSE.txt" "$ARTIFACTS_DIR/"
sha256sum "$ARTIFACTS_DIR/"* > "$ARTIFACTS_DIR/SHA256SUMS"

SOURCE_NOTE="$WORKDIR/source-note.txt"
{
  printf 'ophub release: %s\n' "$TAG"
  printf '基础镜像: %s\n基础镜像 SHA-256: %s\n' "$BASE" "$BASE_HASH"
  printf '内核源码: https://github.com/ophub/linux-%s.y @ %s\n' "$KERNEL_SERIES" "$KERNEL_COMMIT"
  printf '内核 commit 的选择依据和是否由构建日志直接确认，必须记录在上游复现文档中。\n'
  printf 'headers 和 Module.symvers 直接来自上述镜像，不使用后续重打包的同名 deb。\n'
  printf 'headers: %s\n' "$IMAGE_HEADERS"
  sha256sum "$IMAGE_HEADERS/Module.symvers" "$WORKDIR/boot/config-$KVER" \
    "$WORKDIR/boot/meson-g12a-s905l3a-e900v22c.dtb"
  printf '编码源码: %s @ %s\n' "$ENCODER_REPO" "$ENCODER_COMMIT"
  printf '工具链目录: %s\n编译器: %s\n' "$TOOLCHAIN" "$COMPILER"
  printf '编译器匹配策略: %s\n' "$([[ $ALLOW_COMPILER_MISMATCH == 0 ]] && printf '要求匹配' || printf '明确允许不匹配')"
  if [[ -n "$TOOLCHAIN_ARCHIVE" ]]; then sha256sum "$TOOLCHAIN_ARCHIVE"; fi
  printf 'H.264 固件沿用已实测基线，monet.bin 来源为 starfive-tech/soft_3rdpart @ b60da16be1b36453aa46599889c28310fd148fb8。\n'
  printf '编译日志: %s/*.build.log；补丁日志: %s/patch-check.log\n' "$WORKDIR" "$WORKDIR"
  printf '本构建不自动刷机；新内核上的实机编码帧数需要单独验收。\n'
} > "$SOURCE_NOTE"
cp "$SOURCE_NOTE" "$ARTIFACTS_DIR/source-note.txt"
cp "$WORKDIR/patch-check.log" "$ARTIFACTS_DIR/patch-check.log"
cp "$WORKDIR/"*.build.log "$ARTIFACTS_DIR/"

log "打包并全量回读双编码镜像"
BUILD_OPTIONS=(--base "$BASE" --module "$ARTIFACTS_DIR/meson-vdec.ko"
  --avc-encoder "$ARTIFACTS_DIR/amvenc_avc.ko" --hevc-encoder "$ARTIFACTS_DIR/amvenc_hevc.ko"
  --avc-firmware "$ARTIFACTS_DIR/ga_h264_enc_cabac.bin" --hevc-firmware "$ARTIFACTS_DIR/monet.bin"
  --hevc-license "$ARTIFACTS_DIR/monet-LICENSE.txt" --source-note "$SOURCE_NOTE"
  --suffix s905l3a-codec --outdir "$OUTDIR" --workdir "$WORKDIR/image-build")
if (( KEEP_WORK )); then BUILD_OPTIONS+=(--keep-work); fi
"$SCRIPT_DIR/build-flashable-image.sh" "${BUILD_OPTIONS[@]}"
if (( ! KEEP_WORK )); then rm -f "$IMG" "$WORKDIR/rootfs.ext4"; fi

log "完成"
printf '模块与构建记录: %s\n镜像输出目录: %s\n' "$ARTIFACTS_DIR" "$OUTDIR"
printf '没有执行实机刷写；静态校验不能替代新镜像启动和编码实测。\n'
