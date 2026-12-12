# S905L3A VP9「被阉割」查证报告

> 问题：S905L3A 常被说是 S905X2/G12A 的马甲，但网上大量资料称 VP9「被阉割」。这里区分
> 硅片无 VP9、SKU license/efuse 熔断、Android/ophub 软件缺件、固件版本不匹配、mainline 驱动问题。
> 证据边界：社区说法和平台代码只能限定可能性，最终能力仍以实机满帧为准。
> 更新：2026-12-07。

## 结论先行

**“S905L3A 被阉割”这句话太笼统，不能直接当成“硅片没有 VP9 块”。**

目前证据支持的分层结论是：

1. **G12A 平台级设计有 VP9 路径**：vendor 能力表把 G12A 标为 `FMT_HEVC_VP9_AVS2`，固件类型表有 `VIDEO_DEC_VP9_G12A`，Android `video_ucode.bin` 也有 `g12a_vp9.bin` 条目。
2. **S905L3A 这个 SKU 的原厂 Android 9 实测不支持 VP9**：这是真实用户报告，不是纯规格表，说明“公版 G12A 有”不等于“这台 S905L3A 开放”。
3. **”阉割“说法的原始来源很弱**：GitHub 上的 `coolsnowwolf/lede#12167` 和 `ophub#302` 是同一段设备规格表，括号里写“VP9 解码被阉割”，没有测试命令、寄存器或固件证据。
4. **本机 mainline 失败不是固件文件缺失那么简单**：当前 linux-firmware 16384B `g12a_vp9.bin` 与 Android 容器 28672B `g12a_vp9.bin` 不同；后者还没试过。这是最后一个高价值候选。
5. **是否值得继续攻克**：值得，但只做一次有界的“Android 容器 G12A VP9 固件”候选测试。若仍 0 帧/挂起，就停止 VP9 攻坚，转向 HEVC 10bit 回移与 MPEG-2 固件来源；不再重复同类盲测。

## 一、“阉割”说法来源

| 来源 | 原文要点 | 证据强度 | 判断 |
|---|---|---|---|
| [`coolsnowwolf/lede#12167`](https://github.com/coolsnowwolf/lede/issues/12167) | 设备规格表：`Video Decoding H.265(HEVC), VP9, AVS2 up to 4Kp75 10bit, H.264 up to 4Kp30（vp9解码被阉割）` | 弱 | 只有规格表陈述，未提供测试方法、寄存器、固件版本或型号拆分证据 |
| [`ophub#302`](https://github.com/ophub/amlogic-s9xxx-armbian/issues/302) 评论 | 同一段规格表再次出现：`（VP9解码被阉割）` | 弱 | 与上面同源，属于复制粘贴的设备介绍；issue 主题是 5.10 内核网卡，不是 VP9 |
| [`ophub#1804`](https://github.com/ophub/amlogic-s9xxx-armbian/issues/1804) | 用户在 CM311-1a-YST / S905L3A 原厂 Android 9 用 Kodi/mpv 测：支持 H.264、H.265、MPEG-2、VP8；不支持 VP9、AV1 | 中等 | 同型号真机实测陈述，但没有日志；能证明该 Android 9 路径不支持 VP9，不能证明硅片无 VP9 |
| 旧结案中的 CSDN/恩山/ZNDS 线索 | “官方固件阉割 VP9”；另有“添加 VP9 硬件解码 magisk 模块” | 弱到中等 | 说明存在“ROM/组件缺失”现象；magisk 模块是否真走硬解未验证，不能当硅片证据 |

**小结**：网上“阉割”多数是规格表/经验说法，唯一较有价值的是 `ophub#1804` 的 Android 9 实测。它证明“该 SKU/该 ROM 没有 VP9 路径”，但不证明原因。

## 二、为什么不能说“硅片没有 VP9”

| 证据 | 位置 | 含义 |
|---|---|---|
| G12A 能力表 `fmt_support_flags = FMT_VDEC_ALL \| FMT_HEVC_VP9_AVS2` | `scratch/upstream/media_modules-aml/drivers/common/chips/decoder_cpu_ver_info.c:86` | vendor 驱动把 G12A 平台定义为支持 VP9 |
| `VIDEO_DEC_VP9_G12A` 固件类型 | `scratch/upstream/media_modules-aml/drivers/common/firmware/firmware_type.h:55`、`firmware_type.c:56` | 厂商驱动区分 G12A 专属 VP9 固件类型，不是 SM1 通用 |
| Android `video_ucode.bin` 有 `g12a_vp9.bin`、`g12a_vp9_mmu.bin` | slimBOXtv 9.19-V4 镜像；本轮用 PACK 解析器确认 | 固件侧确实打包了 G12A VP9 ucode；不是完全不存在 |
| `ophub#3690` 报告 S905X2/G12A VP9 1080p 17.3x、300/300，4K DROP=0 | GitHub issue | 同 G12A 家族至少存在成功路径；S905L3A 与 S905X2 的具体 SKU 配置可能不同，但不能说架构无 VP9 |

**结论**：G12A 作为芯片系列有 VP9 块/路径；S905L3A 即使是其马甲，也不能凭“同系列有”推出本机可用，更不能凭“网上说阉割”推出硅片无。

## 三、efuse/license 层能证明什么

`chips.c:33` 的 `check_efuse_chip()` 读取 `EFUSE_LIC2[11:8]`，按 `{avs2, vp9, h265, h264}` 解码：

```c
int type[] = {15, 14, 11, 2}; /* avs2, vp9, h265, h264 */
status = (READ_EFUSE_REG(EFUSE_LIC2) >> 8 & 0xf);
```

含义：

- VP9 与 H.265/H.264 一样，是**可被 license bit 单独控制**的格式。
- 这解释了为什么“同 G12A 家族能跑 VP9”不能推出 S905L3A 一定能跑。
- 但在本地 vendor 树里只找到 `check_efuse_chip()` 定义，没有找到实际调用点；不能据此证明 S905L3A 的 VP9 bit 已熔断。
- 本机主线 `/sys/devices/platform/efuse/efuse0/nvmem` 读回全 0，DT compatible 为 `amlogic,meson-gxbb-efuse`；主线 efuse 驱动没给出可比的 G12A LIC2 语义值，不能作为 efuse 实测证据。

**结论**：efuse/license 是合理假说，不是已证实原因。

## 四、固件/软件栈层能证明什么

### 1. Android 侧

- 原厂 Android 9 实测不支持 VP9（`ophub#1804`）。
- slimBOXtv 镜像 XML 注册 VP9 OMX，但 `amvdec_vp9.ko` 实际缺失：说明“XML 注册”不等于链路完整。
- 但同一镜像的 `video_ucode.bin` 又打包了 `g12a_vp9.bin` / `g12a_vp9_mmu.bin`：说明固件组件存在，缺的可能是内核模块/播放器配置/license 路径。

### 2. mainline 侧

- `vdec_platform.c` 的 G12A 表注册 VP9，使用 `meson/vdec/g12a_vp9.bin`。
- 本机已测 linux-firmware 16384B `g12a_vp9.bin`，恢复注册并叠加新驱动修复后仍 5/5 `0/120` 静默挂起。
- Android 容器里的 G12A VP9 固件是 28672B，md5 `b9d0e5d6f350d7a9b02b3fa43e0ad43b`，与当前文件不同，尚未测试。

**结论**：mainline 失败可能来自固件版本不匹配，也可能来自 license 或驱动路径；目前不能排除固件版本。

## 五、决策：是否继续攻克 VP9

**值得做一次有界测试**：用 Android 容器提取的 28672B `g12a_vp9.bin` / `g12a_vp9_mmu.bin` 替换候选固件，测试 VP9 1080p；只有这一项还没试过且有成功旁证。

测试边界：

1. 不刷机，不改生产固件；只在可回滚候选目录和临时加载模块中测。
2. 只跑 1080p 先用短轮次确认不再静默挂起，再决定是否 10 轮；不要一上来跑 4K。
3. 通过判据是实际帧数满帧，不看退出码。
4. 若仍 0 帧/挂起，记录为“固件候选失败”，停止 VP9 攻坚，不再重复同类实验。

停止条件：

- 28672B Android G12A VP9 固件仍 0 帧；
- 或测试导致盒子重启/需要人工恢复；
- 或发现必须引入 vendor 私有驱动整栈，超出本项目可维护范围。

## 六、若 VP9 停止，下一步转向

1. **HEVC 10bit**：回移 `ophub/linux-6.18.y#29` 的 HEVC pitch/stride 三处核心修复，并使用 Android 容器中 36864B `g12a_hevc_mmu.bin`（md5 与 PR 测试固件相同）。
2. **MPEG-2**：不再盲目等 `g12a_mpeg12.bin`；先确认是否能证明 GXL/SM1 MPEG-2 固件在 G12A 上可工作，否则维持阻塞。
3. 所有方向都必须按实际帧数验收；未通过不修改能力状态。

## 七、一句话判定

S905L3A 的 VP9“阉割”目前最准确的表述是：**该 SKU/该 ROM 没有可用 VP9 路径，可能受 license/efuse 或组件配置影响；没有证据证明 G12A 硅片完全没有 VP9，也没有证据证明本机 license 已熔断。最后一次高价值验证是 Android 容器 G12A VP9 固件；失败后应停止 VP9，转向其他格式。**
