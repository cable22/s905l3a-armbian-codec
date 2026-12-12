# HEVC 10bit 与 MPEG-2 推进结论

> 更新：2026-12-07。目标：在停止 VP9 主线后，评估其他可推进能力。
> 判据：源码/固件可核验；未实机满帧不标支持；不在生产系统重复导致重启的测试。

## 一、HEVC 10bit：PR29 不能直接回移到当前 6.12

### 结论

`ophub/linux-6.18.y#29` 的 HEVC pitch/stride 修复不能逐字回移到当前 ophub 6.12 oot 源码。原因不是补丁冲突小，而是它依赖 6.18 才存在的 **multi-instance HEVC 路径**，当前 6.12 没有对应结构。

### 证据

PR29 HEVC 相关提交 `bceae511be726f442fe4f81cc4756c56b1148bd1` 修改三处：

| PR29 修改 | 当前 6.12 状态 | 判断 |
|---|---|---|
| `codec_hevc_set_sao()` 的 `if (multi)` 分支里把 `2 << 14` 改为 `1 << 14` | 6.12 `codec_hevc.c:861` 是 `val &= ~0x3ff3; val |= 0xff0;`，没有 `multi` 分支，也没有 `2 << 14` | 不存在要修的代码 |
| `HEVCD_IPP_AXIIF_CONFIG` 在 `if (multi)` 里把 `(2 << 8)` 改为 `(1 << 8)` | 6.12 `codec_hevc.c:877` 是 `& ~0x30; val |= 0xf;`，没有设置 bit9:8 | 不存在要修的代码 |
| `codec_hevc_g12a_ops` 增加 `.canvas_height_align = 32` | 6.12 没有 `codec_hevc_g12a_ops`；HEVC G12A 用的是公共 `codec_hevc_ops`，且 `amvdec_codec_ops` 没有 `canvas_height_align` 字段 | 缺结构体和字段前置 |

`git apply --check` 对整份 PR29 的结果也印证了这一点：`codec_h264_g12a.c` 不存在，`codec_hevc.c` / `vdec.h` 多处上下文找不到。

### 决策

- 不在 `patches/vdec/` 生成伪回移补丁；强行加字段和空 ops 会引入未验证行为。
- 本机 10bit 实测曾出现 1080p `rc=137` 和 720p 测试时重启，因此也不在生产系统继续盲测。
- 若将来要推进 10bit，必须先把 6.18 multi-instance vdec 路径整体移植到 6.12，或等 ophub 主线/候选内核包含该路径；这不是最小补丁工作。

## 二、MPEG-2：确认无 G12A 固件来源，最终阻塞

### 结论

MPEG-2 硬解维持阻塞。软件补丁不是当前瓶颈，缺的是可验证的 G12A MPEG-2 固件。

### 证据

1. 解析 slimBOXtv Android 9 的 `video_ucode.bin`（99 项）与 CoreELEC `media_modules-aml` 的 `video_ucode.bin`（104 项）：
   - slimBOXtv：`gxl_mpeg12.bin`、`gxl_mpeg12_multi.bin`、`sm1_mpeg12.bin`、`sm1_mpeg12_multi.bin`，无 `g12a_mpeg12*`。
   - CoreELEC：`gxl_mpeg12_multi.bin`、`sm1_mpeg12_multi.bin`，无 `g12a_mpeg12*`。
2. 本地全仓查找 `*g12a*mpeg*` / `*mpeg*g12a*`：无候选文件。
3. 当前盒子 `/lib/firmware/meson/vdec/` 只有 `gxl_mpeg12.bin`。
4. Armbian `build#11069` 的 MPEG-1/2 启动/EOS/drain 补丁能修软件路径，但不能把 GXL/SM1 固件变成 G12A 固件；作者也注明未测试 6.12。

### 决策

- 不恢复 MPEG-2 注册，避免播放器误选后挂死。
- 除非出现真实 `g12a_mpeg12.bin`、可核验的 G12A 容器条目，或证明 GXL/SM1 固件可在 G12A 上满帧工作，否则不再投入。

## 三、当前能力状态不变

- H.264/HEVC 8bit 硬解：保持已验证通过状态。
- 4K30/4K60 H.264/HEVC 8bit 硬解：保持已验证通过状态；H.264 4K60 非实时。
- H.264/HEVC 硬编：保持既有实机结果；6.12.120 新镜像仍静态校验通过但未实机刷写。
- VP9、HEVC 10bit、MPEG-2：不标支持。
- 盒子状态：原 `meson_vdec` 在线；本轮未加载测试模块、未刷机、未改生产固件。
