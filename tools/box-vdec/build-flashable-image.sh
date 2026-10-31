#!/usr/bin/env bash
# 把「ophub 官方 Armbian 镜像」改造成「本机专用的可刷镜像」。
#
# 做三件事：
#   1. 解开 ophub 官方 .img.gz（本机型号 + 与本机内核完全一致的版本）；
#   2. 把打好补丁的 meson-vdec.ko 放进根分区 /lib/modules/<kver>/updates/ 并重建索引；
#      可选一并放入已验证的 H.264 编码模块与固件；
#   3. 重新压成 .img.gz + .sha256，写出清单文件。
#
# 全程「离线」编辑：不用 loop 设备、不用 mount，只依赖 e2fsprogs + kmod。
# 所以在没有 CAP_SYS_ADMIN 的容器里也能跑，也不会碰盒子。
#
# 用法：
#   ./build-flashable-image.sh [选项]
#
#   --base <文件|URL>   基础镜像 .img.gz/.img.xz/.img（默认取 scratch/image-build/download 最新）
#   --module <ko>       打过补丁的 meson-vdec.ko（默认取 artifacts/box-vdec/builds 最新）
#   --encoder <ko>      H.264 编码模块 amvenc_avc.ko（默认取 artifacts/box-vdec/vendor）
#   --no-encoder        不打包编码模块（只做解码补丁）
#   --suffix <str>      输出文件名后缀（默认 onekvm-hevc）
#   --outdir <dir>      输出目录（默认 <仓库>/artifacts/box-vdec/images）
#   --workdir <dir>     工作目录（默认 <仓库>/scratch/image-build/work）
#   --keep-work         保留解压后的 .img 与根分区副本（默认删除）
#   --no-verify-gzip    跳过最后的 gzip 完整性校验
#   --dry-run           只做检查与解压，不写镜像
#
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
VENDOR="$REPO/artifacts/box-vdec/vendor"

BASE=""; MODULE=""; ENCODER=""
WITH_ENCODER=1
SUFFIX="onekvm-hevc"
OUTDIR="$REPO/artifacts/box-vdec/images"
WORKDIR="$REPO/scratch/image-build/work"
KEEP_WORK=0; VERIFY_GZIP=1; DRY_RUN=0

usage() { sed -n '2,27p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

while (( $# )); do
  case "$1" in
    --base)           BASE="${2:?}"; shift 2 ;;
    --module)         MODULE="${2:?}"; shift 2 ;;
    --encoder)        ENCODER="${2:?}"; shift 2 ;;
    --no-encoder)     WITH_ENCODER=0; shift ;;
    --suffix)         SUFFIX="${2:?}"; shift 2 ;;
    --outdir)         OUTDIR="${2:?}"; shift 2 ;;
    --workdir)        WORKDIR="${2:?}"; shift 2 ;;
    --keep-work)      KEEP_WORK=1; shift ;;
    --no-verify-gzip) VERIFY_GZIP=0; shift ;;
    --dry-run)        DRY_RUN=1; shift ;;
    -h|--help)        usage 0 ;;
    *) echo "未知参数: $1" >&2; usage 1 ;;
  esac
done

log()  { printf '\n\033[1m== %s ==\033[0m\n' "$*"; }
info() { printf '   %s\n' "$*"; }
warn() { printf '\033[33m   %s\033[0m\n' "$*"; }
die()  { printf '\033[31m错误: %s\033[0m\n' "$*" >&2; exit 1; }

for c in sfdisk dd debugfs dumpe2fs e2fsck depmod modinfo sha256sum md5sum gzip xz curl; do
  command -v "$c" >/dev/null || die "缺少命令: $c"
done
GZ=(gzip -9); command -v pigz >/dev/null && GZ=(pigz -9)
DC=(); command -v pigz >/dev/null && DC=(pigz -dc); [[ ${#DC[@]} -gt 0 ]] || DC=(gzip -dc)

# ---------------------------------------------------------------- 解析输入
newest() { ls -1t $1 2>/dev/null | head -1 || true; }

[[ -n "$BASE"   ]] || BASE="$(newest "$REPO/scratch/image-build/download/*.img.gz")"
[[ -n "$BASE"   ]] || die "没找到基础镜像，请用 --base 指定（ophub 官方 .img.gz）"
[[ -n "$MODULE" ]] || MODULE="$(newest "$REPO/artifacts/box-vdec/builds/meson-vdec-*.ko")"
[[ -n "$MODULE" ]] || die "没找到补丁模块，请用 --module 指定"
if (( WITH_ENCODER )) && [[ -z "$ENCODER" ]]; then
  ENCODER="$(newest "$VENDOR/amvenc_avc-*.ko")"
  [[ -n "$ENCODER" ]] || warn "未找到编码模块，自动跳过编码部分"
fi

mkdir -p "$WORKDIR" "$OUTDIR" "$REPO/scratch/image-build/download"

log "输入"
info "基础镜像: $BASE"
info "补丁模块: $MODULE"
if [[ -n "$ENCODER" ]]; then info "编码模块: $ENCODER"; else info "编码模块: 无"; fi
info "输出目录: $OUTDIR"

# ---------------------------------------------------------------- 下载 / 解压
if [[ "$BASE" =~ ^https?:// ]]; then
  fn="$REPO/scratch/image-build/download/$(basename "${BASE%%\?*}")"
  if [[ -s "$fn" ]]; then
    info "已下载，复用: $fn"
  else
    log "下载基础镜像"; curl -L --fail --retry 3 -C - -o "$fn" "$BASE"
  fi
  BASE="$fn"
fi
[[ -f "$BASE" ]] || die "基础镜像不存在: $BASE"

case "$BASE" in
  *.img.gz) IMG="$WORKDIR/$(basename "${BASE%.gz}")" ;;
  *.img.xz) IMG="$WORKDIR/$(basename "${BASE%.xz}")" ;;
  *.img)    IMG="$BASE" ;;
  *) die "无法识别的镜像格式: $BASE" ;;
esac

if [[ "$IMG" != "$BASE" && ! -s "$IMG" ]]; then
  log "解压镜像"
  case "$BASE" in
    *.gz) "${DC[@]}" "$BASE" > "$IMG" ;;
    *.xz) xz -dc "$BASE" > "$IMG" ;;
  esac
fi
info "镜像文件: $(du -h "$IMG" | cut -f1)"

# ---------------------------------------------------------------- 预检
log "预检"
MVERMAGIC="$(modinfo -F vermagic "$MODULE")"
KVER="${MVERMAGIC%% *}"
info "模块 vermagic: $MVERMAGIC"
[[ -n "$KVER" ]] || die "读不出模块 vermagic"

PARTINFO="$(sfdisk -d "$IMG" 2>/dev/null || true)"
[[ -n "$PARTINFO" ]] || die "读不出分区表（sfdisk -d 失败）"
ROWS="$(printf '%s\n' "$PARTINFO" \
  | sed -nE 's/.*start=[[:space:]]*([0-9]+),[[:space:]]*size=[[:space:]]*([0-9]+),[[:space:]]*type=([0-9A-Fa-fx]+).*/\1 \2 \3/p')"
[[ -n "$ROWS" ]] || die "分区表解析失败"
ROOTROW="$(printf '%s\n' "$ROWS" | awk 'tolower($3)=="83"{print}' | sort -k2 -n | tail -1)"
[[ -n "$ROOTROW" ]] || ROOTROW="$(printf '%s\n' "$ROWS" | sort -k2 -n | tail -1)"
START="$(awk '{print $1}' <<<"$ROOTROW")"
SIZE="$(awk '{print $2}' <<<"$ROOTROW")"
(( START > 0 && SIZE > 0 )) || die "根分区定位失败"
info "根分区: start=$START sectors, size=$(( SIZE * 512 / 1024 / 1024 )) MiB"

(( DRY_RUN )) && { log "dry-run 结束"; exit 0; }

# ---------------------------------------------------------------- 抽出根分区
ROOTFS="$WORKDIR/rootfs.ext4"
log "抽出根分区"
dd if="$IMG" of="$ROOTFS" bs=1M iflag=skip_bytes,count_bytes \
   skip=$(( START * 512 )) count=$(( SIZE * 512 )) status=none
FSINFO="$(dumpe2fs -h "$ROOTFS" 2>/dev/null)" || die "根分区不是可识别 ext4"
printf '%s\n' "$FSINFO" | grep -E 'Filesystem volume name|Filesystem state|Free blocks' | sed 's/^/   /'

DBGLOG="$WORKDIR/debugfs.log"
dbg()   { printf '%s\nquit\n' "$@" > "$WORKDIR/dbg.cmd"
          debugfs -w -f "$WORKDIR/dbg.cmd" "$ROOTFS" </dev/null > "$DBGLOG" 2>&1 \
            || die "debugfs 执行失败，见 $DBGLOG"; }
dbg_q() { printf '%s\nquit\n' "$@" > "$WORKDIR/dbgq.cmd"
          debugfs -f "$WORKDIR/dbgq.cmd" "$ROOTFS" </dev/null 2>&1; }

KMODDIR="/lib/modules/$KVER"
if dbg_q "ls $KMODDIR" | grep -q 'File not found'; then
  info "镜像内的内核版本:"; dbg_q "ls /lib/modules" | grep -v '^debugfs' >&2
  die "镜像里没有 $KMODDIR，模块 vermagic 与镜像内核不匹配"
fi
info "内核目录存在: $KMODDIR"

if dbg_q "ls $KMODDIR/kernel/drivers/staging/media/meson/vdec" | grep -q 'meson-vdec\.ko'; then
  info "镜像自带 meson-vdec.ko（将被 updates/ 覆盖）"
else
  warn "镜像里没有自带的 meson-vdec.ko（ophub 目录结构可能变了）"
fi

# ---------------------------------------------------------------- 写入文件
log "写入模块与配置"
declare -a W=()
W+=("mkdir $KMODDIR/updates")
W+=("write $MODULE $KMODDIR/updates/meson-vdec.ko")
info "meson-vdec.ko → $KMODDIR/updates/  ($(md5sum "$MODULE" | awk '{print $1}'))"

ENC_OK=0
if (( WITH_ENCODER )) && [[ -n "$ENCODER" && -f "$ENCODER" ]]; then
  EVER="$(modinfo -F vermagic "$ENCODER" | awk '{print $1}')"
  if [[ "$EVER" == "$KVER" ]]; then
    W+=("write $ENCODER $KMODDIR/updates/amvenc_avc.ko")
    ENC_OK=1
    info "amvenc_avc.ko → $KMODDIR/updates/  ($(md5sum "$ENCODER" | awk '{print $1}'))"
  else
    warn "跳过编码模块：vermagic $EVER != $KVER"
  fi
fi

FW_NOTE=()
if [[ -f "$VENDOR/ga_h264_enc_cabac.bin" ]]; then
  W+=("mkdir /lib/firmware/meson/venc")
  W+=("write $VENDOR/ga_h264_enc_cabac.bin /lib/firmware/meson/venc/ga_h264_enc_cabac.bin")
  FW_NOTE+=("/lib/firmware/meson/venc/ga_h264_enc_cabac.bin $(md5sum "$VENDOR/ga_h264_enc_cabac.bin" | awk '{print $1}')")
  info "固件 → /lib/firmware/meson/venc/ga_h264_enc_cabac.bin"
fi
if (( ENC_OK )) && [[ -f "$VENDOR/amvenc_avc.modules-load.conf" ]]; then
  W+=("write $VENDOR/amvenc_avc.modules-load.conf /etc/modules-load.d/amvenc_avc.conf")
  info "开机加载 → /etc/modules-load.d/amvenc_avc.conf"
fi

dbg "${W[@]}"

# ---------------------------------------------------------------- 重建 depmod
log "重建模块索引（depmod）"
MT="$WORKDIR/modtree"
rm -rf "$MT"; mkdir -p "$MT/lib/modules"
dbg "rdump $KMODDIR $MT/lib/modules"
[[ -d "$MT$KMODDIR" ]] || die "导出模块树失败"

mkdir -p "$MT$KMODDIR/updates"
cp "$MODULE" "$MT$KMODDIR/updates/meson-vdec.ko"
if (( ENC_OK )); then cp "$ENCODER" "$MT$KMODDIR/updates/amvenc_avc.ko"; fi

depmod -b "$MT" "$KVER" 2> "$WORKDIR/depmod.log" || die "depmod 失败，见 $WORKDIR/depmod.log"
if [[ -s "$WORKDIR/depmod.log" ]]; then head -5 "$WORKDIR/depmod.log" | sed 's/^/   /'; fi

for m in meson-vdec amvenc_avc; do
  [[ -f "$MT$KMODDIR/updates/$m.ko" ]] || continue
  grep -q "updates/$m.ko" "$MT$KMODDIR/modules.dep" || die "depmod 后 modules.dep 缺少 $m"
  info "modules.dep 已登记: updates/$m.ko"
done

declare -a M=()
for f in modules.dep modules.dep.bin modules.alias modules.alias.bin \
         modules.softdep modules.symbols modules.symbols.bin \
         modules.builtin.bin modules.builtin.alias.bin modules.devname modules.weakdep; do
  [[ -f "$MT$KMODDIR/$f" ]] || continue
  M+=("rm $KMODDIR/$f")
  M+=("write $MT$KMODDIR/$f $KMODDIR/$f")
done
dbg "${M[@]}"
info "已回写 $(( ${#M[@]} / 2 )) 个索引文件"

# ---------------------------------------------------------------- 回读校验
log "回读校验"
V="$WORKDIR/verify"; mkdir -p "$V"
dbg "dump $KMODDIR/updates/meson-vdec.ko $V/meson-vdec.ko" \
    "dump $KMODDIR/modules.dep $V/modules.dep"
[[ "$(md5sum "$V/meson-vdec.ko" | awk '{print $1}')" == "$(md5sum "$MODULE" | awk '{print $1}')" ]] \
  || die "回读的 meson-vdec.ko 与源文件不一致"
grep -q "updates/meson-vdec.ko" "$V/modules.dep" || die "回读的 modules.dep 未登记补丁模块"
if (( ENC_OK )); then
  dbg "dump $KMODDIR/updates/amvenc_avc.ko $V/amvenc_avc.ko"
  [[ "$(md5sum "$V/amvenc_avc.ko" | awk '{print $1}')" == "$(md5sum "$ENCODER" | awk '{print $1}')" ]] \
    || die "回读的 amvenc_avc.ko 与源文件不一致"
fi
info "模块与索引回读一致"

log "文件系统检查"
rc=0; e2fsck -f -p "$ROOTFS" || rc=$?
(( rc <= 1 )) || die "e2fsck 返回 $rc"

# ---------------------------------------------------------------- 写回镜像
log "写回镜像"
dd if="$ROOTFS" of="$IMG" bs=1M oflag=seek_bytes seek=$(( START * 512 )) conv=notrunc status=none
info "已写回 start=$START"

# ---------------------------------------------------------------- 压缩
stem="$(basename "$IMG" .img)"
OUT="$OUTDIR/${stem}-${SUFFIX}.img.gz"
log "压缩输出"
"${GZ[@]}" -c "$IMG" > "$OUT"
info "$(du -h "$OUT" | cut -f1)  $(basename "$OUT")"

if (( VERIFY_GZIP )); then
  log "gzip 完整性校验"
  gzip -t "$OUT" && info "gzip OK"
fi

( cd "$OUTDIR" && sha256sum "$(basename "$OUT")" > "$(basename "$OUT").sha256" )
SHA="$(sha256sum "$OUT" | awk '{print $1}')"
info "sha256: $SHA"

# ---------------------------------------------------------------- 清单
MANIFEST="$OUTDIR/${stem}-${SUFFIX}.manifest.txt"
{
  echo "# One-KVM 本机专用可刷镜像清单"
  echo "生成时间        : $(date -Is)"
  echo "目标机型        : S905L3a / Amlogic g12a（仅本机型号，勿刷其他机型）"
  echo "基础镜像        : $(basename "$BASE")"
  echo "基础镜像 sha256 : $(sha256sum "$BASE" | awk '{print $1}')"
  echo "内核版本        : $KVER"
  echo "meson-vdec.ko   : $(md5sum "$MODULE" | awk '{print $1}')  $(basename "$MODULE")"
  if (( ENC_OK )); then
    echo "amvenc_avc.ko   : $(md5sum "$ENCODER" | awk '{print $1}')  $(basename "$ENCODER")"
  fi
  for l in ${FW_NOTE[@]+"${FW_NOTE[@]}"}; do echo "固件            : $l"; done
  echo "输出镜像        : $(basename "$OUT") ($(stat -c %s "$OUT") B)"
  echo "输出 sha256     : $SHA"
  echo ""
  echo "补丁来源        : patches/vdec/0001-*.patch + 0002-*.patch（ophub/linux-6.12.y 基线）"
  echo "刷写            : Windows 用 balenaEtcher 直接选 .img.gz；"
  echo "                  Linux 用 gunzip -c <img.gz> | dd of=/dev/sdX bs=4M conv=fsync"
} > "$MANIFEST"
info "清单: $MANIFEST"

if (( ! KEEP_WORK )); then
  rm -f "$ROOTFS"; rm -rf "$MT" "$V"
  [[ "$IMG" != "$BASE" ]] && rm -f "$IMG"
  info "已清理中间文件（--keep-work 可保留）"
fi

log "完成"
echo "   输出: $OUT"
