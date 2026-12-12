# 上游基线记录

## 当前已知信息

| 项目 | 当前记录 |
|---|---|
| 下游目标 | One-KVM 盒子，当前实机 E900V22C / Amlogic S905L3A（G12A）；早期记录为 CM311A-YST |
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

## 2026-12-04 · ophub 6.12.120 更新构建基线

| 项 | 固定值 |
|---|---|
| 官方 release | `Armbian_trixie_arm64_server_2026.12` |
| 基础镜像 | `Armbian_26.11.0_amlogic_s905l3a_trixie_6.12.120_server_2026.12.01.img.gz` |
| 镜像大小 / SHA-256 | 905493650 B / `a4f8d4eae578240bebbc39d36c8a56d6602c54945b2bdb4c9cd97c9513bcf875` |
| 目标 DTB | 启动分区 `/dtb/amlogic/meson-g12a-s905l3a-e900v22c.dtb`；`uEnv.txt` 已核对 |
| headers | 直接从上述镜像 `/usr/src/linux-headers-6.12.120-ophub` 提取，不挂载镜像 |
| `Module.symvers` SHA-256 | `e8fd967367aad9f51f36d1a1445e733034a35e0add0df74f0428c875730e2502` |
| 启动配置 SHA-256 | `84e0f59df5bf8f646f92f3fdb7c6b438ae0a57cdfefb68c8e4e953c16557a1d2` |
| 原内核编译时间 | `#1 SMP PREEMPT_DYNAMIC Tue Dec 1 03:03:42 UTC 2026` |
| 原编译器 | Arm GNU Toolchain 15.3.Rel2（Build arm-15.181），GCC 15.3.1 |
| 本次交叉工具链 | `ophub/kernel` 的 `toolchain` release，同名 x86_64 包；压缩包 SHA-256 `1ac462c71ec5256376a79bb31527380b97719e27ba48bf67f253fbee458f763d` |
| 补丁源码点 | `ophub/linux-6.12.y @ e639d896f8738f46a68fa1099312b5f8c1d349c0` |
| 编码源码点 | `ray38080289/meson-sm1-codecs @ eb7a44464af1c7793f793698e309abe4e6ad82da` |

**源码点的证据边界：**镜像 `KERNEL_REPO` 为 `ophub/kernel`，官方内核构建批次在该时段运行，
`e639d896` 是镜像编译时间之前的主分支状态。它不是当前漂移的 `main`（后者已到 `862b18af`）。
后续 S9082C Wi-Fi 提交在 12 月 2 日才进入源码；同名 `deb-6.12.120.tar.gz` 也已经重打包，
其 headers 含 `CONFIG_S9082C=m`、编译时间为 `2026-12-02 11:43:51 UTC`，符号表与本镜像不同。
因此 `e639d896` 是依据时间序列和配置差异选定的固定源码点，**不是完整 CI 日志直接证明的提交**；
匿名公开 Actions 页面没有给出该批次的逐步日志。无论完整源码点如何推断，外部模块必须使用
镜像内的准确 headers 和 `Module.symvers`，不能用后续同名 deb 包替代。

官方镜像根分区 `e2fsck -f -n` 返回 0，分区仍为 FAT `8192+1046528`、ext4
`1056768+6144000` 扇区。`./tools/box-vdec/update-patch.sh 6.12.y e639d896f8738f46a68fa1099312b5f8c1d349c0`
已确认九个补丁全部干净应用。统一构建入口 `tools/box-vdec/build-codec-image.sh` 和双编码打包脚本
已加入；真实编译、镜像回读及新内核实机结果须在完成后另行列出，不能由上述静态检查推断。

**2026-12-07 构建工具链修复：**镜像 headers 内 `fixdep`/`modpost`/`mk_elfconfig` 是 ARM64 二进制，
x86_64 宿主无法执行。因 `include/config/auto.conf.cmd` 固定了原 CI 的 `/usr/local/toolchain/...`
绝对路径，任何路径差异都会触发 `syncconfig` 并调用 ARM64 的 `scripts/kconfig/conf`（本机无
flex/bison），所以不能跑 `olddefconfig`。最终方案是在独立 headers 副本中用 gcc 仅重建这三个
host 工具（include 只加 `scripts/include`），并在重编前后核对 `Module.symvers` 一致；
`apply_series` 也改为在独立初始化的 git 目录中 `git apply`，避免向上找到工作区仓库导致补丁
应用错位。已在 6.12.120 headers 下编译成功 `meson-vdec.ko`、`amvenc_avc.ko`、`amvenc_hevc.ko`，
vermagic 均为 `6.12.120-ophub`。

**2026-12-07 最终镜像交付：**`tools/box-vdec/build-codec-image.sh` 完整运行成功，产物为
`artifacts/box-vdec/images/Armbian_26.11.0_amlogic_s905l3a_trixie_6.12.120_server_2026.12.01-onekvm-hevc.img.gz`，
905378200 B，SHA-256 `1bf3e712d74fc47c4f8f535b8baadf426893d5cf6a33c388e25b9b888e725ae7`。
清单为同名 `.manifest.txt`，日志为 `scratch/image-build/build-codec-r4.console.log`。
已独立复核 `sha256sum -c` 与 `gzip -t`；构建脚本已通过补丁应用、三模块 vermagic、depmod 索引、
根分区逐文件 cmp、e2fsck、全镜像逐字节回读、分区表语义比对及最终压缩包重新提取校验。
三个模块的 SHA-256 分别为 `d0b187b0…53bba5`、`1163faa9…51363`、`55270372…89465b`。
**仍未实机刷写；6.12.120 新模块没有实机编码/解码帧数验收。**

## HEVC 编码候选基线

- 下游参考源码固定为 `ray38080289/meson-sm1-codecs` @
  `eb7a44464af1c7793f793698e309abe4e6ad82da`，补丁见 `patches/venc-hevc/`。
- 交叉构建使用从目标 `6.12.111-ophub` Armbian 镜像提取的 headers，而不是用调查点
  `6.12.114` 冒充目标 ABI；原始内核的精确源码 commit 仍未锁定。
- 产物和构建日志位于 `artifacts/box-hevc/candidate-6.12.111-ophub/`，修复 V4L2 生命周期后的
  模块 SHA-256 为 `a7cf84b23cde9f9986e4f5e9559c965ed80fa2d82c231cf317c2a6756e35429a`。
- 2026-12-03 新接入的 `.104` 实机为 E900V22C / G12A，厂商 MMIO LIC2 为 `0x00008267`，
  bit 12 = 0；nvmem `0x38` 的零值不是该寄存器，不能互相替代。它不是原记录的 CM311A-YST。
  修正版已通过 1080p30 连续 1801 秒、54000 帧及两次完整软解；10 次开关流正常，
  重启重载后的短测码流哈希一致。详细证据及原解码器既有问题见
  `docs/box-codec/H265硬编-可行性调查.md` §6.2。

## 6.12.111 历史基线尚待锁定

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

## 2026-12-07 · meson-vdec 硬解稳定性修复（实机通过）

从 Armbian build 上游找到同类修复并适配到 ophub 6.12：
- PR #11069 的 `general-meson-vdec-parse-queued-before-draining.patch`：FFmpeg 预队列 16 个 OUTPUT
  buffer，`V4L2_DEC_CMD_STOP` 立即停止 parser 导致尾部帧丢失；改为 STOP 后继续解析所有已排队
  OUTPUT buffer，再执行 drain/EOS。
- PR #11070 的两个启动修复：OUTPUT streaming 时不误报 EPOLLERR；CAPTURE 已按正确尺寸配置时
  保持 `changed_format`，FFmpeg 只 STREAMON 也能 resume。

适配后补丁：`patches/vdec/0003-...parse-queued-before-draining.patch`、
`0004-...poll-no-error-while-output-streams.patch`、
`0005-...resume-capture-set-up-before-event.patch`。

实机（当前盒子 `6.12.111-ophub` / E900V22C）：五补丁组合模块 SHA-256
`e61cb9157b7526eba0901364c15bc95a4a53a79ed0532256f7e40c1d24182e3b`，临时加载后
H.264 10/10 轮 `240/240`、HEVC 10/10 轮 `120/120` 全部通过；测试后已恢复原模块。
单独 0003 只修尾部 16 帧，仍有零帧；0004/0005 消除零帧。6.12.120 新镜像上的实机结果仍需刷写验收。

## 2026-12-12 · 6.12.111 当前交付基线与 HEVC poll 修复

固定 ophub/linux-6.12.y commit：`96703e4e4384b44016bb2769fca742de1468b320`。
发现 0004 的 EPOLLERR 抑制会隐藏真实 drain 状态，导致 HEVC stop/flush 偶发断言；新增
`patches/vdec/0006-local-meson-vdec-restore-v4l2-poll.patch` 撤销 0004 的相关改动，恢复上游
`v4l2_m2m_fop_poll`。完整调查见 `docs/box-codec/HEVC解码竞态调查.md`。

当前三模块（全部实测加载、vermagic `6.12.111-ophub`）：
- `meson-vdec.ko` SHA-256 `8870b2d620a94143c510282c345ad6c465a227a8f7e9b824fa8423a1be94c87c`
- `amvenc_avc.ko` SHA-256 `e57088bbcd042382d95af76358c19b5905ecdd994b438ff2fbbdbc898e5fea67`
- `amvenc_hevc.ko` SHA-256 `a7cf84b23cde9f9986e4f5e9559c965ed80fa2d82c231cf317c2a6756e35429a`

候选可刷镜像：`artifacts/box-vdec/images/Armbian_26.11.0_amlogic_s905l3a_trixie_6.12.111_server_2026.10.01-onekvm-hevc-nopoll1-20261212.img.gz`，SHA-256 `68ef05129bd3e51b9b71ee5078de113b651914c169dbba34f4f767acb2433b7f`。静态校验全部通过，**未实机刷写 eMMC**；实测数字和未完成项以 `docs/box-codec/当前交付状态-2026-12-11.md` 为准。
