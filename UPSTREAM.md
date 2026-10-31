# 上游基线记录

## 当前已知信息

| 项目 | 当前记录 |
|---|---|
| 下游目标 | One-KVM 盒子，CM311A-YST / Amlogic S905L3A（G12A） |
| 发行版构建来源 | ophub Armbian |
| 运行内核 | `6.12.111-ophub` |
| DTB | `meson-g12a-s905l3a-cm311.dtb` |
| **内核源码仓库** | [`ophub/linux-6.12.y`](https://github.com/ophub/linux-6.12.y)（源自 unifreq，`main` 分支） |
| **补丁生成基线** | `04f592a31`（`main`，commit 标题 `up to 6.12.114`，2026-10-31 拉取） |
| **补丁目标文件** | `drivers/staging/media/meson/vdec/vdec_platform.c` |

> 关键结论：盒子的 `meson-vdec` 是 **out-of-tree** 编译，源码树 = ophub 内核的
> `drivers/staging/media/meson/vdec/` 一整套文件（含 mainline 没有的
> `codec_hevc.c` / `codec_hevc_common.c`，这是 ophub 自带的 HEVC 支持）。
> 因此跟随的「上游」是 **ophub/linux-6.12.y**，不是 Linux mainline（mainline 里没有
> `codec_hevc.c`，之前误当基线拉过 mainline，已纠正）。

## 补丁序列

| 补丁 | 目标文件 | 内容 | 口径 | 状态 |
|---|---|---|---|---|
| `patches/vdec/0001-media-meson-vdec-g12a-register-hevc.patch` | `vdec_platform.c` | g12a 表追加 HEVC 项（保留 VP9）+ `g12a_hevc_mmu.bin` 固件声明 | 上游口径 | 已生成，`git apply` 干净打上 |
| `patches/vdec/0002-local-meson-vdec-g12a-drop-vp9.patch` | `vdec_platform.c` | g12a 表移除 VP9 项 | 本地口径 | 已生成，`git apply` 干净打上 |

- 完整源码树（`codec_hevc.c` 等 24 个文件）**不进补丁**——是 ophub 上游自带的。
- 补丁**只碰 g12a 表**；sm1 表、`vdec.c`、`codec_vp9.c` 的实验残留已排除。
- 补丁只用于本地跟随上游更新，**不向上游发合并请求**。
- 验证入口：`./tools/box-vdec/update-patch.sh`（拉基线 + 按序应用全部补丁）。

## 构建记录

### 2026-10-31 · 首次正式构建（未部署）

| 项 | 值 |
|---|---|
| 源码 | ophub/linux-6.12.y `04f592a31` + 0001 + 0002 |
| 编译环境 | 盒子本地 out-of-tree，headers `/usr/src/linux-headers-6.12.111-ophub` |
| 构建目录 | `/root/vdec-mainline-build`（独立目录，未覆盖 `/root/vdec-build`） |
| 产物 | `artifacts/box-vdec/builds/meson-vdec-6.12.111-g12a-hevc-20261031.ko`（4 288 616 B） |
| md5 | `920aa94103fe389f064e8c21ea12b20b` |
| sha256 | `ac653c2e8372df22500e3ca6027ad093064a22c55ea64b8c8fe2f3673648c876` |
| vermagic | `6.12.111-ophub SMP preempt mod_unload aarch64` |
| 固件声明 | 含 `meson/vdec/g12a_hevc_mmu.bin`；g12a 表格式 = H264 + HEVC |
| 实机验证 | **未做**（本次只编译、不部署；帧数记录沿用 2026-10-14 结论） |

### 2026-10-31 · 可刷镜像构建

| 项 | 值 |
|---|---|
| 基础镜像 | `Armbian_26.11.0_amlogic_s905l3a_trixie_6.12.111_server_2026.10.01.img.gz`（ophub 官方，873 411 639 B，sha256 `374b1fc4…d122ac`） |
| 构建方式 | `tools/box-vdec/build-flashable-image.sh`（离线 debugfs 编辑根分区，不重编内核） |
| 写入内容 | `updates/meson-vdec.ko`（`920aa941…`）、`updates/amvenc_avc.ko`（`26e4bcd3…`）、`meson/venc/ga_h264_enc_cabac.bin`、`modules-load.d/amvenc_avc.conf`、重建的 `modules.*` 索引 |
| 产物 | `artifacts/box-vdec/images/Armbian_26.11.0_amlogic_s905l3a_trixie_6.12.111_server_2026.10.01-onekvm-hevc.img.gz`（872 704 585 B） |
| sha256 | `c4b5ce5dbd4254da040275e4a493aff0c9f6aee70ceb6ee9cd7b77bf3f822e0c` |
| 静态校验 | vermagic 一致、模块与索引回读一致、`gzip -t` 通过、`e2fsck` 通过、分区表未变 |
| 实机验证 | **未做**（x86_64 主机无法启动 arm64 镜像；刷入后需按能力矩阵判据复测） |

## 尚待锁定

- 实际使用的 Armbian 镜像文件及 SHA-256；
- 内核配置、编译器/工具链版本；
- FFmpeg 版本、编译选项和测试片源版本；
- `g12a_hevc_mmu.bin` 固件文件的来源版本。

不要把“6.12.111-ophub”当成足够精确的源码标识：相同内核版本字符串可能对应不同补丁集。

## 更新记录格式

每次验证一个新基线时记录：

1. 上游 commit/tag 与镜像 SHA-256；
2. 补丁序列及应用结果；
3. 构建结果、模块 vermagic 和部署文件哈希；
4. H.264、HEVC 及新增格式的实测帧数、CMA 状态和重复测试结果；
5. 未通过项目、回滚方式和本次是否可作为稳定基线。
