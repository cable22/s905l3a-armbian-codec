# S905L3A datasheet 与 4K 能力核查

> 核查日期：2026-12-04。范围是 S905L3A 的公开规格线索、Linux 驱动边界和本项目实机结果。

## 结论

1. **本次尚未取得可验证的 Amlogic 官方公开 S905L3A datasheet。** 这不是“官方手册不存在”的结论；官网本次无法访问，GitHub 未登录代码搜索不可用，也没有在已检查的资料仓库中找到该型号原文。因此下文不会把社区参数表称为官方规格。
2. **不能把本机标成“4K 编解码都有”。** 社区资料称 HEVC、AVS2 解码最高 4Kp75 10bit、H.264 解码最高 4Kp30，而 H.264/H.265 编码最高 1080p；这些数值没有本次取得的官方手册背书。[社区参数表][S1]
3. **本项目已实机证明的是 E900V22C / S905L3A 的 1080p30 HEVC 编码**，连续 1801 秒、54000 帧，两次完整软解均为 54000 帧；没有本机 4K 编码实测。4K HEVC 解码只有 23 帧记录，不构成稳定验收。[实机调查](H265硬编-可行性调查.md#62-实机验收结案2026-12-03-至-04)
4. 候选编码接口虽接受最高 4096×2304，但这只是软件尺寸范围，**不是 S905L3A 的 4K 编码能力证明**。SM1/S905X3 项目的 4K HEVC 编码约 11 fps 也是另一平台的项目方数据，不能外推为本机能力。[V4L2 源码][S8] [SM1 项目][S9]

## 1. datasheet 检索结果与证据边界

### 1.1 官方原文尚未取得

- 本次访问 Amlogic 官网及其中国站均发生网络错误，未取得官方产品页或 PDF。
- GitHub 的 `S905L3A datasheet` 仓库搜索返回 0 个仓库；代码搜索要求登录，所以没有据此声称 GitHub 上不存在相关文件。
- GitHub 上确有 `S905L3A` 相关刷机、系统和 Kodi 项目，但刷机文档不是芯片厂商手册。
- [DeciHD/amlogic_docs][S10] 是一个 Amlogic 文档收集仓库。其 README 明确说明文件来自互联网、仅供参考且不保证真实性；本次读取的完整文件树（API 返回 tree SHA `590c41ac4436a7e5779bfa91729a72f2dbbdab37`，未截断）包含 S905、S905X、S905Y2、S905X3 等资料，**没有 S905L3A 文件**。S905Y2/S905X3 等相近型号的手册不能代替 S905L3A 的 SKU 规格。

本次检索只能支持“尚未取得可验证的官方公开原文”，不能证明手册不存在，也不能确认它是否仅通过其他渠道向客户提供。

### 1.2 目前最直接的规格线索是社区资料，不是官方规格

[Calmact/e900v22c][S1] 是 E900V22C/22D 刷机社区文档，其参数表写明：

| 项目 | 社区资料中的标称 |
|---|---|
| SoC | 同板存在 S905L3A 与 S905L3A-B |
| CPU / GPU | 4× Cortex-A53 @ 1.80 GHz / Mali-G31 MP2 |
| 解码 | HEVC、AVS2 最高 4Kp75 10bit；H.264 最高 4Kp30；VP9 标为不可用 |
| 编码 | H.264、H.265 最高 1080p |

这张表没有附带可核验的官方 datasheet，也没有分别给出 S905L3A 与 S905L3A-B 的实测报告。因此只保留为社区规格线索；其中 VP9 说法也不能覆盖本项目已有的失败分析和固件差异。

## 2. 原始代码能证明什么

### 2.1 Linux 主线 v6.12：只有解码器，G12A 表没有注册 HEVC

主线固定版本 [`vdec_platform.c`][S2] 的 G12A 表注册了 H.264、VP9、MPEG-1/2；H.264 项的尺寸上限为 3840×2160，未注册 HEVC。主线 [`drivers/staging/media/meson/`][S3] 在该版本只有 `vdec` 解码目录，没有这里的 H.264/HEVC 编码器驱动。

这描述的是**主线驱动支持范围**，不是芯片规格书：

- 主线没有 HEVC 编码驱动，不代表硅片没有编码器。
- H.264 表项写了 3840×2160，不等于本机 4K 解码已经通过帧数和稳定性验收。
- 本项目解码实际跟随 ophub，而不是直接以主线文件为基线；两者的格式表不能混写。

### 2.2 ophub 与本项目补丁：注册表是软件能力，不是实测性能

固定的 ophub 源码点 `04f592a3143caeac583bb9477ff7b8526589788a` 中，G12A 表只有 H.264、VP9，没有 HEVC。[ophub 原始表][S4]

本项目的 [HEVC 注册补丁](../../patches/vdec/0001-media-meson-vdec-g12a-register-hevc.patch) 添加 HEVC 项，使用 `g12a_hevc_mmu.bin`，软件尺寸上限为 3840×2160。它补的是 V4L2 注册路径；具体格式能否稳定工作仍看固件、驱动和实际输出帧数。VP9 维持“未打通”，不因主线表中有注册项而改变状态。

### 2.3 厂商代码：G12A 有 Wave420L 编码路径，但有 SKU 许可门控

CoreELEC 保存的厂商 G12A DT 包含 `hevc_enc`，匹配 `cnm, HevcEnc`，使用 `wave420l_irq`、寄存器窗口 `0xff610000/0x4000`。[厂商 DT][S5]

对应厂商编码驱动允许 G12A 进入初始化，但会检查 LIC2 bit 12；置位时打印 `Chip efuse disabled H265` 并返回失败。[厂商驱动][S6] 这些原始代码证明 G12A 平台存在编码路径及许可检查，**没有给出 S905L3A 的 4K 编码帧率保证**。

本项目的实机结果补上了另一层证据：E900V22C 的 LIC2 为 `0x00008267`、bit 12 = 0，Wave420L 产品号为 `0x4201`，并已产生可完整软解的 HEVC 码流。[实机调查](H265硬编-可行性调查.md)

### 2.4 4096×2304 是接口上限，不是本机 4K 编码结果

SM1 参考驱动的 [`venc_v4l2.c`][S8] 定义 `MAX_W = 4096`、`MAX_H = 2304`，在帧尺寸枚举中返回该范围，并在设置格式时把输入尺寸限制到该范围。当前 G12A 候选沿用了这一接口边界。

这些语句只能证明驱动接受相应的尺寸请求。它们不能证明编码器在该尺寸下能持续输出正确码流，也不能证明实时帧率、CMA 容量和散热满足要求。

[meson-sm1-codecs][S9] 自报在 **SM1 / S905X3** 上 HEVC 编码最高 4096×2304、4K 约 11 fps，并注明受原始帧输入限制。SM1 不是 S905L3A/G12A；该项目 README 还明确说明其移植工作为 AI 生成，因此这里只把它当作可追溯的候选实现和另一台设备的自报结果，不作为本机规格。

## 3. 当前 4K 能力表

“实测”均指本项目已有记录；没有记录不等于已经证明硬件绝对不支持。

| 能力 | 社区资料标称（非官方手册） | 本项目当前证据 | 能否标为已支持的 4K 能力 |
|---|---|---|---|
| HEVC 解码 | 4Kp75 10bit | 修复模块上 4Kp30/4Kp60 各 10/10 轮满帧；4K60 约 59fps 接近实时 | **4K30/4K60 稳定解码已验证**（2026-12-07，见能力矩阵） |
| H.264 解码 | 4Kp30 | 修复模块上 4Kp30/4Kp60 各 10/10 轮满帧；4K60 约 36fps，非实时 | **4K30/4K60 满帧解码已验证**；4K60 达不到实时 |
| AVS2 解码 | 4Kp75 10bit | 当前 ophub `meson-vdec` 没有对应实现，本项目无实测 | **不能** |
| H.264 编码 | 最高 1080p | 已有 1080p 实测；无 4K 编码记录 | **不能** |
| HEVC 编码 | 最高 1080p | E900V22C 已通过 1080p30、1801 秒、54000 帧及两次完整软解；无 4K 编码记录 | **不能；已验证范围只到 1080p30** |

本机已打通的 H.265 硬编不依赖 GPU；它使用独立的 Wave420L 编码路径。不要将 Mali-G31 的显示/API 能力当作视频编码能力。

## 4. 后续要把 4K 写成“已支持”，还缺什么

需要另立专用候选环境验收，不能靠修改文档或尺寸常量完成：

1. 对每种格式分别测试 3840×2160，记录实际输入帧、编码包或解码输出帧，并核对码流可完整解码。
2. 分别记录 fps、码率、GOP、位深、CMA、温度和重复开关流结果；短测出少量帧不算稳定。
3. 编码至少覆盖目标实时帧率和持续运行；4K 解码还需针对既有 HEVC 初始化零帧做重复测试。
4. 在实测通过前，能力矩阵继续写“4K 未验证/未达到验收”，不从 S905X3、主线表项或社区参数表外推。

本次只完成资料核查与文档更新，没有为 4K 装卸模块或运行新的实机测试。

## 来源

- [S1：Calmact/e900v22c 社区刷机文档与参数表][S1]
- [S2：Linux v6.12 `vdec_platform.c`][S2]
- [S3：Linux v6.12 `drivers/staging/media/meson/` 目录][S3]
- [S4：ophub 固定源码点的 `vdec_platform.c`][S4]
- [S5：CoreELEC 厂商 G12A `hevc_enc` DT][S5]
- [S6：CoreELEC 厂商 HEVC 编码驱动及 efuse 检查][S6]
- [S7：本项目 HEVC 编码补丁基线与实机记录](../../patches/venc-hevc/README.md)
- [S8：SM1 参考项目的 V4L2 尺寸定义、枚举与设置][S8]
- [S9：SM1/S905X3 项目方能力与性能自报][S9]
- [S10：DeciHD/amlogic_docs 文档收集仓库及其真实性声明][S10]

[S1]: https://github.com/Calmact/e900v22c/blob/main/README.md
[S2]: https://github.com/torvalds/linux/blob/v6.12/drivers/staging/media/meson/vdec/vdec_platform.c
[S3]: https://github.com/torvalds/linux/tree/v6.12/drivers/staging/media/meson
[S4]: https://github.com/ophub/linux-6.12.y/blob/04f592a3143caeac583bb9477ff7b8526589788a/drivers/staging/media/meson/vdec/vdec_platform.c
[S5]: https://github.com/CoreELEC/linux-amlogic/blob/50c8e8154c5aba3c7cd8438d04dd5fdd51733e41/arch/arm64/boot/dts/amlogic/mesong12a.dtsi#L1369-L1382
[S6]: https://github.com/CoreELEC/media_modules-aml/blob/5d070f7f521e9c7e3b11459efb71fdf6224d2bee/drivers/frame_sink/encoder/h265/vpu.c#L2816-L2847
[S8]: https://github.com/ray38080289/meson-sm1-codecs/blob/eb7a44464af1c7793f793698e309abe4e6ad82da/venc-hevc/venc_v4l2.c
[S9]: https://github.com/ray38080289/meson-sm1-codecs/blob/eb7a44464af1c7793f793698e309abe4e6ad82da/README.md
[S10]: https://github.com/DeciHD/amlogic_docs
