#!/usr/bin/env bash
# 将 ophub 官方镜像离线改造成 S905L3A 专用双编码镜像；不连接或刷写盒子。
#
# 用法：./build-flashable-image.sh [选项]
#   --base <文件|URL>       基础镜像 .img.gz/.img.xz/.img（默认取 download 最新）
#   --module <ko>           打过补丁的 meson-vdec.ko（默认取 builds 最新）
#   --avc-encoder <ko>      H.264 编码模块（--encoder 为兼容别名）
#   --hevc-encoder <ko>     HEVC 编码模块（默认取 box-hevc/candidate-* 最新）
#   --avc-firmware <文件>   H.264 编码固件（默认取 vendor 归档）
#   --hevc-firmware <文件>  HEVC 编码固件（默认与 HEVC 模块同目录）
#   --hevc-license <文件>   HEVC 固件许可证（默认与 HEVC 模块同目录）
#   --source-note <文件>    已核实的内核 commit、headers、工具链和固件来源（构建必填）
#   --no-encoder            显式构建解码专用镜像，不是双编码交付物
#   --suffix <str>          输出文件名后缀（默认 onekvm-hevc）
#   --outdir <dir>          输出目录（默认 artifacts/box-vdec/images）
#   --workdir <dir>         工作目录（默认 scratch/image-build/work）
#   --keep-work             成功后保留本次中间文件（失败始终保留）
#   --dry-run               校验输入、vermagic 和基础镜像分区，不写镜像
#
# 全程离线编辑，不需要 loop、mount 或 root 权限。输出经 gzip、全镜像逐字节、
# 分区表、ext4、depmod、模块/固件/配置回读校验后才原子重命名为正式文件。
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
VENDOR="$REPO/artifacts/box-vdec/vendor"

BASE=""; MODULE=""; ENCODER=""; HEVC_ENCODER=""
AVC_FIRMWARE=""; HEVC_FIRMWARE=""; HEVC_LICENSE=""; SOURCE_NOTE_FILE=""
WITH_ENCODER=1
SUFFIX="onekvm-hevc"
OUTDIR="$REPO/artifacts/box-vdec/images"
WORKDIR="$REPO/scratch/image-build/work"
KEEP_WORK=0; DRY_RUN=0

usage() { sed -n '2,21p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

while (( $# )); do
  case "$1" in
    --base)                 BASE="${2:?}"; shift 2 ;;
    --module)               MODULE="${2:?}"; shift 2 ;;
    --encoder|--avc-encoder) ENCODER="${2:?}"; shift 2 ;;
    --hevc-encoder)         HEVC_ENCODER="${2:?}"; shift 2 ;;
    --avc-firmware)         AVC_FIRMWARE="${2:?}"; shift 2 ;;
    --hevc-firmware)        HEVC_FIRMWARE="${2:?}"; shift 2 ;;
    --hevc-license)         HEVC_LICENSE="${2:?}"; shift 2 ;;
    --source-note)          SOURCE_NOTE_FILE="${2:?}"; shift 2 ;;
    --no-encoder)           WITH_ENCODER=0; shift ;;
    --suffix)               SUFFIX="${2:?}"; shift 2 ;;
    --outdir)               OUTDIR="${2:?}"; shift 2 ;;
    --workdir)              WORKDIR="${2:?}"; shift 2 ;;
    --keep-work)            KEEP_WORK=1; shift ;;
    --dry-run)              DRY_RUN=1; shift ;;
    -h|--help)              usage 0 ;;
    *) printf '未知参数: %s\n' "$1" >&2; usage 1 ;;
  esac
done

log()  { printf '\n\033[1m== %s ==\033[0m\n' "$*"; }
info() { printf '   %s\n' "$*"; }
warn() { printf '\033[33m   %s\033[0m\n' "$*"; }
die()  { printf '\033[31m错误: %s\033[0m\n' "$*" >&2; exit 1; }

for c in sfdisk dd debugfs dumpe2fs e2fsck depmod modinfo sha256sum cmp gzip xz curl readlink mtype mcopy mdel; do
  command -v "$c" >/dev/null || die "缺少命令: $c"
done
GZ=(gzip -9 -n); command -v pigz >/dev/null && GZ=(pigz -9 -n)
DC=(); command -v pigz >/dev/null && DC=(pigz -dc); [[ ${#DC[@]} -gt 0 ]] || DC=(gzip -dc)

newest() {
  local candidate latest=""
  while IFS= read -r -d '' candidate; do
    if [[ -z "$latest" || "$candidate" -nt "$latest" ]]; then latest="$candidate"; fi
  done < <(find "$@" -type f -print0 2>/dev/null)
  printf '%s\n' "$latest"
}
require_file() {
  [[ -n "$1" && -f "$1" && -r "$1" ]] || die "输入文件不存在或不可读: ${1:-未指定}"
  readlink -f -- "$1"
}

[[ -n "$BASE" ]] || BASE="$(newest "$REPO/scratch/image-build/download" -maxdepth 1 -name '*.img.gz')"
[[ -n "$BASE" ]] || die "没找到基础镜像，请用 --base 指定"
[[ -n "$MODULE" ]] || MODULE="$(newest "$REPO/artifacts/box-vdec/builds" -maxdepth 1 -name 'meson-vdec-*.ko')"
[[ -n "$MODULE" ]] || die "没找到补丁模块，请用 --module 指定"
MODULE="$(require_file "$MODULE")"
if (( WITH_ENCODER )); then
  [[ -n "$ENCODER" ]] || ENCODER="$(newest "$VENDOR" -maxdepth 1 -name 'amvenc_avc-*.ko')"
  [[ -n "$HEVC_ENCODER" ]] || HEVC_ENCODER="$(newest "$REPO/artifacts/box-hevc" -mindepth 2 -maxdepth 2 -path '*/candidate-*/amvenc_hevc.ko')"
  [[ -n "$ENCODER" ]] || die "双编码构建缺少 H.264 模块，请用 --avc-encoder 指定"
  [[ -n "$HEVC_ENCODER" ]] || die "双编码构建缺少 HEVC 模块，请用 --hevc-encoder 指定"
  ENCODER="$(require_file "$ENCODER")"
  HEVC_ENCODER="$(require_file "$HEVC_ENCODER")"
  [[ -n "$AVC_FIRMWARE" ]] || AVC_FIRMWARE="$VENDOR/ga_h264_enc_cabac.bin"
  [[ -n "$HEVC_FIRMWARE" ]] || HEVC_FIRMWARE="$(dirname "$HEVC_ENCODER")/monet.bin"
  [[ -n "$HEVC_LICENSE" ]] || HEVC_LICENSE="$(dirname "$HEVC_ENCODER")/monet-LICENSE.txt"
  AVC_FIRMWARE="$(require_file "$AVC_FIRMWARE")"
  HEVC_FIRMWARE="$(require_file "$HEVC_FIRMWARE")"
  HEVC_LICENSE="$(require_file "$HEVC_LICENSE")"
fi

SOURCE_NOTE=""
if [[ -n "$SOURCE_NOTE_FILE" ]]; then
  SOURCE_NOTE_FILE="$(require_file "$SOURCE_NOTE_FILE")"
  SOURCE_NOTE="$(<"$SOURCE_NOTE_FILE")"
  [[ -n "$SOURCE_NOTE" ]] || die "来源说明不能为空"
elif (( ! DRY_RUN )); then
  die "正式构建必须用 --source-note 记录已核实的源码、headers、工具链和固件来源"
fi
[[ "$SUFFIX" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "后缀只能含字母、数字、点、下划线和短横线"

mkdir -p "$WORKDIR" "$OUTDIR" "$REPO/scratch/image-build/download"
WORKDIR="$(readlink -f "$WORKDIR")"
OUTDIR="$(readlink -f "$OUTDIR")"
RUN="$WORKDIR/build.$$"
mkdir "$RUN" || die "不能建立独立工作目录: $RUN"
PARTIAL=""; ROUNDTRIP_IMG=""
trap '[[ -z "$PARTIAL" ]] || rm -f -- "$PARTIAL"; [[ -z "$ROUNDTRIP_IMG" ]] || rm -f -- "$ROUNDTRIP_IMG"' EXIT

log "输入"
info "补丁模块: $MODULE"
if (( WITH_ENCODER )); then
  info "H.264 模块: $ENCODER"
  info "HEVC 模块: $HEVC_ENCODER"
  info "H.264 固件: $AVC_FIRMWARE"
  info "HEVC 固件: $HEVC_FIRMWARE"
else
  warn "本次显式排除双编码，不是完整双编码交付物"
fi

if [[ "$BASE" =~ ^https?:// ]]; then
  fn="$REPO/scratch/image-build/download/$(basename "${BASE%%\?*}")"
  if [[ -s "$fn" ]]; then
    info "已下载，复用: $fn"
  else
    log "下载基础镜像"
    curl -L --fail --retry 3 --connect-timeout 15 -C - -o "$fn" "$BASE"
  fi
  BASE="$fn"
fi
BASE="$(require_file "$BASE")"
info "基础镜像: $BASE"

image_name="$(basename "$BASE")"
case "$image_name" in
  *.img.gz|*.img.xz) image_name="${image_name%.*}" ;;
  *.img) ;;
  *) die "无法识别的镜像格式: $BASE" ;;
esac
IMG="$RUN/$image_name"
log "准备可修改的工作副本"
case "$BASE" in
  *.img.gz) "${DC[@]}" "$BASE" > "$IMG" ;;
  *.img.xz) xz -dc "$BASE" > "$IMG" ;;
  *.img) cp --reflink=auto -- "$BASE" "$IMG" ;;
esac
[[ -s "$IMG" ]] || die "基础镜像解压或复制失败"
info "原始镜像保持不变，工作副本: $IMG"

log "预检模块与镜像"
MVERMAGIC="$(modinfo -F vermagic "$MODULE")"
KVER="${MVERMAGIC%% *}"
[[ -n "$MVERMAGIC" && -n "$KVER" ]] || die "读不出模块 vermagic"
MODULE_SOURCES=("$MODULE")
MODULE_NAMES=(meson-vdec)
if (( WITH_ENCODER )); then
  MODULE_SOURCES+=("$ENCODER" "$HEVC_ENCODER")
  MODULE_NAMES+=(amvenc_avc amvenc_hevc)
fi
for module in "${MODULE_SOURCES[@]}"; do
  vermagic="$(modinfo -F vermagic "$module")"
  [[ "$vermagic" == "$MVERMAGIC" ]] || \
    die "模块 vermagic 不一致: $module: '$vermagic' != '$MVERMAGIC'"
  info "$(basename "$module"): $vermagic"
done

# sfdisk -d 会把镜像文件路径写进 device: 行与分区名前缀；回读镜像放在不同路径时
# 文本会不同，但分区表语义完全一致。比对时只保留语义行并去掉路径前缀。
normalize_partitions() {
  sed -E \
    -e '/^device:/d' \
    -e 's#^[^[:space:]]+([0-9]+) : start=#partition\1 : start=#' \
    "$1"
}
PARTINFO="$(sfdisk -d "$IMG")" || die "读不出分区表"
printf '%s\n' "$PARTINFO" > "$RUN/partitions.original"
ROWS="$(printf '%s\n' "$PARTINFO" \
  | sed -nE 's/.*start=[[:space:]]*([0-9]+),[[:space:]]*size=[[:space:]]*([0-9]+),[[:space:]]*type=([0-9A-Fa-fx]+).*/\1 \2 \3/p')"
[[ -n "$ROWS" ]] || die "分区表解析失败"
ROOTROW="$(printf '%s\n' "$ROWS" | awk 'tolower($3)=="83"{print}' | sort -k2 -n | tail -1)"
[[ -n "$ROOTROW" ]] || ROOTROW="$(printf '%s\n' "$ROWS" | sort -k2 -n | tail -1)"
START="$(awk '{print $1}' <<<"$ROOTROW")"
SIZE="$(awk '{print $2}' <<<"$ROOTROW")"
(( START > 0 && SIZE > 0 )) || die "根分区定位失败"
info "根分区: start=$START sectors, size=$(( SIZE * 512 / 1024 / 1024 )) MiB"

# 在 FAT 启动分区的 uEnv.txt APPEND 行写入 cma=512M，让 4K 解码开箱即用。
FAT_START="$(awk 'tolower($3)=="c"{print $1}' <<<"$ROWS" | head -1)"
[[ -n "$FAT_START" ]] || die "找不到 FAT 启动分区（type=c）"
log "写入启动参数 cma=512M"
"$SCRIPT_DIR/set-boot-cma.sh" "$IMG" "$FAT_START"

(( DRY_RUN )) && { log "dry-run 通过；未修改或生成镜像"; rm -rf "$RUN"; exit 0; }

ROOTFS="$RUN/rootfs.ext4"
log "抽出根分区"
dd if="$IMG" of="$ROOTFS" bs=1M iflag=skip_bytes,count_bytes \
  skip=$(( START * 512 )) count=$(( SIZE * 512 )) status=none
FSINFO="$(dumpe2fs -h "$ROOTFS" 2>/dev/null)" || die "根分区不是可识别 ext4"
printf '%s\n' "$FSINFO" | grep -E 'Filesystem volume name|Filesystem state|Free blocks' | sed 's/^/   /'

DBGLOG="$RUN/debugfs.log"
dbg() {
  printf '%s\nquit\n' "$@" > "$RUN/dbg.cmd"
  debugfs -w -f "$RUN/dbg.cmd" "$ROOTFS" </dev/null > "$DBGLOG" 2>&1 \
    || die "debugfs 执行失败，见 $DBGLOG"
}
dbg_q() { debugfs -f <(printf '%s\nquit\n' "$@") "$ROOTFS" </dev/null 2>&1; }

KMODDIR="/lib/modules/$KVER"
if dbg_q "ls $KMODDIR" | grep -q 'File not found'; then
  info "镜像内的内核版本:"
  dbg_q "ls /lib/modules" | grep -v '^debugfs' >&2
  die "镜像里没有 $KMODDIR，模块 vermagic 与镜像内核不匹配"
fi
info "内核目录存在: $KMODDIR"
if ! dbg_q "ls $KMODDIR/kernel/drivers/staging/media/meson/vdec" | grep -q 'meson-vdec\.ko'; then
  warn "镜像里没有自带的 meson-vdec.ko；继续检查 updates/ 的 depmod 登记"
fi

SOURCES=("$MODULE")
TARGETS=("$KMODDIR/updates/meson-vdec.ko")
W=("mkdir $KMODDIR/updates")
if (( WITH_ENCODER )); then
  printf 'amvenc_avc\n' > "$RUN/amvenc_avc.conf"
  printf 'amvenc_hevc\n' > "$RUN/amvenc_hevc.conf"
  W+=("mkdir /lib/firmware/meson" "mkdir /lib/firmware/meson/venc")
  W+=("mkdir /etc/modules-load.d" "mkdir /usr/share/doc/onekvm-codec")
  SOURCES+=(
    "$ENCODER" "$HEVC_ENCODER" "$AVC_FIRMWARE" "$HEVC_FIRMWARE"
    "$RUN/amvenc_avc.conf" "$RUN/amvenc_hevc.conf" "$HEVC_LICENSE"
  )
  TARGETS+=(
    "$KMODDIR/updates/amvenc_avc.ko" "$KMODDIR/updates/amvenc_hevc.ko"
    "/lib/firmware/meson/venc/ga_h264_enc_cabac.bin"
    "/lib/firmware/meson/venc/monet.bin"
    "/etc/modules-load.d/amvenc_avc.conf" "/etc/modules-load.d/amvenc_hevc.conf"
    "/usr/share/doc/onekvm-codec/monet-LICENSE.txt"
  )
fi
for i in "${!SOURCES[@]}"; do
  W+=("write ${SOURCES[$i]} ${TARGETS[$i]}")
  info "${TARGETS[$i]}  sha256=$(sha256sum "${SOURCES[$i]}" | awk '{print $1}')"
done
log "写入模块、固件和自动加载配置"
dbg "${W[@]}"

log "重建模块索引（depmod）"
MT="$RUN/modtree"
mkdir -p "$MT/lib/modules"
dbg "rdump $KMODDIR $MT/lib/modules"
[[ -d "$MT$KMODDIR" ]] || die "导出模块树失败"
mkdir -p "$MT$KMODDIR/updates"
for i in "${!MODULE_SOURCES[@]}"; do
  cp -- "${MODULE_SOURCES[$i]}" "$MT$KMODDIR/updates/${MODULE_NAMES[$i]}.ko"
done
depmod -b "$MT" "$KVER" 2> "$RUN/depmod.log" || die "depmod 失败，见 $RUN/depmod.log"
if [[ -s "$RUN/depmod.log" ]]; then sed -n '1,20p' "$RUN/depmod.log" | sed 's/^/   /'; fi
for name in "${MODULE_NAMES[@]}"; do
  grep -q "updates/$name.ko" "$MT$KMODDIR/modules.dep" || die "depmod 后 modules.dep 缺少 $name"
  info "modules.dep 已登记: updates/$name.ko"
done

M=()
for f in modules.dep modules.dep.bin modules.alias modules.alias.bin \
         modules.softdep modules.symbols modules.symbols.bin \
         modules.builtin.bin modules.builtin.alias.bin modules.devname modules.weakdep; do
  [[ -f "$MT$KMODDIR/$f" ]] || continue
  M+=("rm $KMODDIR/$f" "write $MT$KMODDIR/$f $KMODDIR/$f")
done
dbg "${M[@]}"
info "已回写 $(( ${#M[@]} / 2 )) 个索引文件"
INDEX_SOURCES=()
INDEX_TARGETS=()
for f in modules.dep modules.alias modules.symbols; do
  [[ -f "$MT$KMODDIR/$f" ]] || die "depmod 没有生成 $f"
  INDEX_SOURCES+=("$MT$KMODDIR/$f")
  INDEX_TARGETS+=("$KMODDIR/$f")
done

ALL_SOURCES=("${SOURCES[@]}" "${INDEX_SOURCES[@]}")
ALL_TARGETS=("${TARGETS[@]}" "${INDEX_TARGETS[@]}")
verify_files() {
  local fs="$1" directory="$2" i output
  mkdir -p "$directory"
  for i in "${!ALL_SOURCES[@]}"; do
    output="$directory/${ALL_TARGETS[i]##*/}"
    debugfs -R "dump ${ALL_TARGETS[i]} $output" "$fs" </dev/null > "$output.log" 2>&1
    [[ -f "$output" ]] || die "回读失败: ${ALL_TARGETS[i]}，见 $output.log"
    cmp -- "${ALL_SOURCES[i]}" "$output" >/dev/null || die "回读内容不一致: ${ALL_TARGETS[i]}"
    info "逐字节一致: ${ALL_TARGETS[i]}"
  done
  for name in "${MODULE_NAMES[@]}"; do
    grep -q "updates/$name.ko" "$directory/modules.dep" || die "回读 modules.dep 缺少 $name"
  done
}

log "根分区逐文件回读"
verify_files "$ROOTFS" "$RUN/verify"
set +e
e2fsck -f -p "$ROOTFS" > "$RUN/e2fsck-before.log" 2>&1
fs_rc=$?
set -e
(( fs_rc <= 1 )) || { sed -n '1,80p' "$RUN/e2fsck-before.log"; die "e2fsck 返回 $fs_rc"; }
info "根分区 e2fsck 通过（返回 $fs_rc）"

log "写回镜像并核对分区表"
dd if="$ROOTFS" of="$IMG" bs=1M oflag=seek_bytes seek=$(( START * 512 )) \
  conv=notrunc,fsync status=none
sfdisk -d "$IMG" > "$RUN/partitions.modified"
diff -u <(normalize_partitions "$RUN/partitions.original") \
        <(normalize_partitions "$RUN/partitions.modified") > "$RUN/partitions-modified.diff" \
  || { cat "$RUN/partitions-modified.diff" >&2; die "修改后的分区表与官方镜像不一致"; }

stem="${image_name%.img}"
OUT="$OUTDIR/${stem}-${SUFFIX}.img.gz"
PARTIAL="$OUT.partial.$$"
ROUNDTRIP_IMG="$OUTDIR/.${stem}-${SUFFIX}.roundtrip.$$.img"
[[ ! -e "$PARTIAL" && ! -e "$ROUNDTRIP_IMG" ]] || die "临时输出已存在: $PARTIAL"
log "压缩到临时输出"
"${GZ[@]}" -c "$IMG" > "$PARTIAL"
gzip -t "$PARTIAL"
info "gzip 完整性通过"

log "最终压缩包全量回读"
"${DC[@]}" "$PARTIAL" > "$ROUNDTRIP_IMG"
cmp -- "$IMG" "$ROUNDTRIP_IMG" >/dev/null || die "最终压缩包解压结果与写入镜像不一致"
info "完整 .img 逐字节一致"
sfdisk -d "$ROUNDTRIP_IMG" > "$RUN/partitions.roundtrip"
diff -u <(normalize_partitions "$RUN/partitions.original") \
        <(normalize_partitions "$RUN/partitions.roundtrip") > "$RUN/partitions-roundtrip.diff" \
  || { cat "$RUN/partitions-roundtrip.diff" >&2; die "最终压缩包的分区表发生变化"; }
info "最终镜像分区表一致"
ROUNDTRIP_ROOTFS="$RUN/rootfs-roundtrip.ext4"
dd if="$ROUNDTRIP_IMG" of="$ROUNDTRIP_ROOTFS" bs=1M iflag=skip_bytes,count_bytes \
  skip=$(( START * 512 )) count=$(( SIZE * 512 )) status=none
set +e
e2fsck -f -n "$ROUNDTRIP_ROOTFS" > "$RUN/e2fsck-roundtrip.log" 2>&1
fs_rc=$?
set -e
(( fs_rc == 0 )) || { sed -n '1,80p' "$RUN/e2fsck-roundtrip.log"; die "最终根分区 e2fsck 返回 $fs_rc"; }
verify_files "$ROUNDTRIP_ROOTFS" "$RUN/verify-roundtrip"
info "最终压缩包内 ext4、模块、固件、加载配置和索引均通过校验"

log "校验最终镜像的启动参数"
rt_fat="$ROUNDTRIP_IMG@@$(( FAT_START * 512 ))"
mtype -i "$rt_fat" ::/uEnv.txt 2>/dev/null \
  | sed 's/\r$//' | grep '^APPEND=' | grep -q 'cma=512M' \
  || die "最终镜像 uEnv.txt 缺少 cma=512M"
info "最终 uEnv.txt 含 cma=512M"

mv -f -- "$PARTIAL" "$OUT"
PARTIAL=""
rm -f -- "$ROUNDTRIP_IMG"
ROUNDTRIP_IMG=""
( cd "$OUTDIR" && sha256sum "$(basename "$OUT")" > "$(basename "$OUT").sha256.tmp.$$" )
mv -f -- "$OUT.sha256.tmp.$$" "$OUT.sha256"
SHA="$(sha256sum "$OUT" | awk '{print $1}')"
info "$(stat -c %s "$OUT") B  $(basename "$OUT")"
info "sha256: $SHA"

MANIFEST="$OUTDIR/${stem}-${SUFFIX}.manifest.txt"
{
  printf '# One-KVM S905L3A 专用可刷镜像清单\n'
  printf '生成时间        : %s\n' "$(date -Is)"
  printf '目标机型        : E900V22C / S905L3A / Amlogic G12A（不适用于其他机型）\n'
  printf '基础镜像        : %s\n' "$BASE"
  printf '基础镜像 sha256 : %s\n' "$(sha256sum "$BASE" | awk '{print $1}')"
  printf '内核版本        : %s\n' "$KVER"
  printf 'vermagic        : %s\n' "$MVERMAGIC"
  printf '启动参数        : APPEND 已加入 cma=512M（4K 硬解所需）\n'
  printf '双编码集成      : %s\n' "$([[ $WITH_ENCODER == 1 ]] && printf '是（H.264 + HEVC）' || printf '否（显式解码专用构建）')"
  printf '输出镜像        : %s (%s B)\n' "$(basename "$OUT")" "$(stat -c %s "$OUT")"
  printf '输出 sha256     : %s\n' "$SHA"
  printf '\n写入文件及来源（sha256）:\n'
  for i in "${!SOURCES[@]}"; do
    printf '%s\n  %s\n  %s\n' "${TARGETS[$i]}" "$(sha256sum "${SOURCES[$i]}" | awk '{print $1}')" "${SOURCES[$i]}"
  done
  printf '\n来源说明:\n%s\n' "$SOURCE_NOTE"
  printf '\n通过的校验:\n'
  printf '%s\n' '- 所有模块完整 vermagic 与目标内核一致' '- depmod 及 modules.dep 回读' \
    '- 根分区文件逐字节 cmp 与 e2fsck' '- gzip -t 及最终 .img 全字节 cmp' \
    '- 原始、修改后和最终回读镜像的 sfdisk 分区表一致' \
    '- 从最终压缩包重新提取 ext4，模块、固件、加载配置及索引逐字节 cmp'
  printf '\n原始、修改后和最终回读镜像的分区表:\n'
  sed 's/^/  /' "$RUN/partitions.original"
  printf '\n实机刷写状态    : 未实机刷写；本脚本只完成离线静态校验\n'
  printf '实机编码状态    : 以复现记录中对应模块哈希的实测为准，本清单不替代运行验收\n'
  printf '刷写方式        : 与 ophub 官方 .img.gz 相同；刷回官方镜像可回滚\n'
} > "$MANIFEST.tmp.$$"
mv -f -- "$MANIFEST.tmp.$$" "$MANIFEST"
info "清单: $MANIFEST"

if (( ! KEEP_WORK )); then
  rm -rf "$RUN"
  info "已清理本次中间文件（--keep-work 可保留）"
else
  info "中间文件保留在: $RUN"
fi
log "完成"
printf '   输出: %s\n' "$OUT"
