# GitHub/社区未解决问题方案清单

> 目标：为 VP9 硬解、MPEG-2 硬解、HEVC 10bit 硬解寻找可落地到 ophub 6.12 / S905L3A（G12A）的方案。
> 证据边界：GitHub issue/PR 和固件容器解析是候选依据，不等于本机实机成功；没有满帧证据前不修改能力状态。
> 更新：2026-12-07。

## 结论先行

1. **VP9**：找到两条可核验候选路线：① ophub issue #3690 报告同 G12A 家族 S905X2 上 1080p 与 4K VP9 可用；② slimBOXtv Android 9 的 `video_ucode.bin` 里可提取出 G12A VP9 固件（与当前 linux-firmware 文件 md5 不同）。下一步应优先测试“Android 容器提取固件”，但仍需实机满帧才可标支持。
2. **MPEG-2**：GitHub 上有完整修复补丁（Armbian build #11069），且已确认 `vdec_can_start()` 第一份补丁可直接套到当前 6.12 源码；但本机和公开仓库均缺 `g12a_mpeg12.bin`，Android 容器也完全没有 `g12a_mpeg12` 条目。结论：**不能只靠补齐软件补丁解决，固件仍是硬阻塞**。
3. **HEVC 10bit**：本轮复核后确认 `ophub/linux-6.18.y#29` 的 pitch/stride 修复依赖 6.18 multi-instance HEVC 路径，当前 6.12 oot 源码无 `codec_hevc_g12a_ops`、无 `multi` 分支、无 `canvas_height_align` 字段，无法逐字回移；结论见 [HEVC 10bit 与 MPEG-2 推进结论](HEVC10bit与MPEG2推进结论.md)。**不立即上机重复测试**（本机 1080p 10bit `rc=137`、720p 10bit 测试导致重启）。

## 一、VP9 硬解

### 候选 A：同 G12A 家族的成功报告

| 项 | 内容 |
|---|---|
| 来源 | [ophub/amlogic-s9xxx-armbian#3690](https://github.com/ophub/amlogic-s9xxx-armbian/issues/3690) |
| 平台 | S905X2 / G12A，6.18.51-ophub |
| 报告内容 | 同一驱动下 VP9 1080p 17.3x realtime、300/300 帧；4K VP9 mpv 播放 DROP=0 |
| 可直接借鉴 | 证明“G12A 家族没有 VP9 硬件路径”不成立；问题更可能在 SKU/license、固件版本或本机当前路径 |
| 风险 | 不是 S905L3A，不是 6.12；issue 还在 open，作者未提供固件 md5。不能当成本机成功证据 |

### 候选 B：替换 Android 容器提取的 G12A VP9 固件

| 项 | 内容 |
|---|---|
| 来源 | slimBOXtv 9.19-V4 Android 9 镜像 `/vendor/lib/firmware/video/video_ucode.bin` |
| 解析方法 | 使用 [`flappyjet/meson-sm1-codecs/get-firmware.py`](https://github.com/flappyjet/meson-sm1-codecs/blob/main/get-firmware.py) 中的 `pack_entries()`（Amlogic PACK 容器，256-byte header + 256-byte entries） |
| 本地结果 | 容器共 99 项；`g12a_vp9.bin` len=28672 md5=`b9d0e5d6f350d7a9b02b3fa43e0ad43b`；`g12a_vp9_mmu.bin` len=28672 md5 同上 |
| 与当前固件对比 | 当前盒子 `/lib/firmware/meson/vdec/g12a_vp9.bin` 为 linux-firmware 16384B 版本；Android 容器为 28672B，**不是同一个文件** |
| 可落地步骤 | 1) 从容器提取这两个文件到候选目录；2) 在 6.12 测试模块上临时替换固件；3) 恢复注册 VP9；4) 跑 1080p/4K VP9 各 10 轮，只按帧数判定；5) 测试后恢复原固件和模块 |
| 风险 | 固件协议版本可能不匹配；错误固件可能再次造成静默挂起/死机。必须在可回滚环境中做，且避免原有 `amvdec_vp9.ko` 缺失的 Android 静态配置混入判断 |

## 二、MPEG-2 硬解

### 候选 A：Armbian build #11069 三份补丁（软件路径）

| 项 | 内容 |
|---|---|
| 来源 | [armbian/build#11069](https://github.com/armbian/build/pulls/11069) |
| 测试 | Radxa Zero（S905Y2），6.18 与 7.3；MPEG-2 600/600 帧 6/6 轮，双补丁全套 80/80 与 20/20 HEVC |
| 补丁 | `general-meson-vdec-mpeg12-start-after-capture.patch`、`general-meson-vdec-parse-queued-before-draining.patch`、`general-meson-vdec-parse-queued-mpeg12-eos.patch` |
| 本机适配检查 | 第一份 `vdec_can_start()` 在当前 6.12 源码可直接 `git apply --check`；第二、三份部分 hunk 偏移/结构不同，需要人工回移 |
| 价值 | 解释“GStreamer 先开 OUTPUT 导致固件写 canvas0 / 卡两帧”的问题；也完善 EOS 和 drain |
| 风险 | 作者明确“Not tested: other boards, 6.12, 10-bit streams”；且当前项目已应用该 PR 的 drain 部分，剩余补丁仅覆盖启动/EOS，不解决固件缺失 |

### 硬阻塞：没有 G12A MPEG-2 固件

| 项 | 内容 |
|---|---|
| 公开仓库 | linux-firmware、CoreELEC `media_modules-aml`、`Elyotna/meson-firmware` 均只有 `gxl_mpeg12.bin` 或 `gxl_mpeg12_multi.bin` |
| Android 容器 | 本地解析 slimBOXtv `video_ucode.bin` 99 项，**无 `g12a_mpeg12*` 条目**；只有 `gxl_mpeg12.bin`、`gxl_mpeg12_multi.bin`、`sm1_mpeg12*.bin` |
| 当前盒子 | `/lib/firmware/meson/vdec/` 只有 `gxl_mpeg12.bin` |
| 判断 | 恢复 MPEG-2 注册需要 G12A 固件与正确的 codec 路径；当前无法提供可验证固件，因此 MPEG-2 仍是阻塞项，不因软件补丁存在而解锁 |

## 三、HEVC 10bit 硬解

### 候选 A：ophub/linux-6.18.y#29 回移

| 项 | 内容 |
|---|---|
| 来源 | [ophub/linux-6.18.y#29](https://github.com/ophub/linux-6.18.y/pull/29) |
| 平台 | ZTE W103D，S905X2 / G12A，6.18.60 |
| 相关测试结果 | `HEVC 10-bit 20M, 8-bit output` 达到 54 dB PSNR（对比软解） |
| 关键修复 | `codec_hevc.c` 把 `HEVC_SAO_CTRL1[15:14]` 与 `HEVCD_IPP_AXIIF_CONFIG[9:8]` 从 2 改为 1，避免 linear pitch 翻倍越界；`codec_hevc_g12a_ops.canvas_height_align = 32`；`vdec.c` 用 `capture_stride_align` 报告真实 stride |
| 适用固件 | `g12a_hevc_mmu_multi.bin` md5 `8f162c0947b2a3298d5dda2b223cd284`（AOSP 13 vendor，不在 linux-firmware WHENCE）；Android 容器中的 `g12a_hevc_mmu.bin` md5 恰好相同 |
| 适配检查 | 当前 6.12 oot 源码缺 `codec_h264_g12a.c`、缺 `capture_stride_align/input_start/has_pending_job` 等结构；整份 PR 不能直接 apply，只能提取 HEVC pitch 相关 hunk 手工回移 |
| 风险 | PR 当前 closed，作者评论“先不要合并，还存在 bug 等测试”；未测试长播放、4K、10bit 多会话；VP9 也仅轻度测试且尾帧与软解不同。本机 10bit 已出现 kill/重启，回移后仍需先在非生产候选环境验证 |

### 候选 B：直接使用 Android 容器中的 `g12a_hevc_mmu.bin`

| 项 | 内容 |
|---|---|
| 来源 | slimBOXtv `video_ucode.bin` 解析结果 |
| 内容 | `g12a_hevc.bin` len=36864 md5 `89f91a6cb716a1e06c377400bd8aff22`；`g12a_hevc_mmu.bin` len=36864 md5 `8f162c0947b2a3298d5dda2b223cd284` |
| 与 PR29 关系 | `g12a_hevc_mmu.bin` 的 md5 与 PR29 测试所用 `g12a_hevc_mmu_multi.bin` 完全一致 |
| 可落地步骤 | 提取固件 + 回移 pitch/stride 修复 + 在可回滚候选镜像测试 10bit 1080p；用 8bit capture 输出先验证稳定性，再看 10bit 输出 |
| 风险 | 本机默认 linux-firmware 的 `g12a_hevc_mmu.bin` 是 16384B，与 Android 36864B 不同；错误组合可能死机，不应在当前生产系统上反复试 |

## 四、本轮新增本地产物

- `scratch/upstream/github-candidates/ophub_linux-6.18.y-29.diff`：PR29 完整 diff，325 行。
- `scratch/upstream/github-candidates/armbian_build-11069.diff`：#11069 完整 diff，860 行。
- `scratch/upstream/github-candidates/pr11069/*.patch`：#11069 面向 6.18 的三份补丁原文。
- `scratch/upstream/pr29-6.12-try/`、`scratch/upstream/pr11069-6.12-try/`：仅用于 `git apply --check` 的 6.12 临时副本，不是交付源码。

## 五、本轮更新后的优先级

1. **VP9**：网上“阉割”说法证据链已查清；停止主线攻关，不把平台级证据当本机支持。见 [VP9 阉割说法查证报告](VP9阉割说法查证报告.md)。
2. **HEVC10bit**：确认 PR29 无法逐字回移到当前 6.12；除非移植 6.18 multi-instance vdec 路径，否则停止。见 [HEVC 10bit 与 MPEG-2 推进结论](HEVC10bit与MPEG2推进结论.md)。
3. **MPEG-2**：最终阻塞：公开仓库与 Android 容器均无 `g12a_mpeg12*`，不再盲目回移启动/EOS 补丁。见同一结论文档。
4. 保持当前已验证能力不变；所有新方案必须按实际帧数验收，失败不重复硬重启。
