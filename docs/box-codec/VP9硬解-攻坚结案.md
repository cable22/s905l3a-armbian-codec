> S905L3A（G12A）盒子上 VP9 硬件解码的完整攻坚记录与结案。
> 现状：判死并撤除注册；**原因未定论**（驱动不稳与 SKU 阉割两说并存，见 §0）。
> 更新：2026-10-16，2026-10-31 修订

## 〇、2026-10-31 修订（重要）

后续找到**同型号**（CM311-1a-YST / S905L3A）用户在原厂 Android 9 上的实测
（[ophub#1804](https://github.com/ophub/amlogic-s9xxx-armbian/issues/1804) 评论）：

| 系统 | 实测硬解支持 | 实测不支持 |
|---|---|---|
| 原厂 Android 9 / 32bit（Kodi + mpv） | h.264、h.265、mpeg2、vp8 | **vp9**、av1 |
| ophub mainline 6.x（本机实测） | h.264、h.265 | mpeg2、vp8、vp9、av1 |

同芯片家族刷机文档（`Calmact/e900v22c`）也把 VP9 标为「被阉割」，给 S905L3A 的解码规格
只写 HEVC / AVS2 / H.264。

⇒ **本文 §一「不是硬件阉割」的判断下调为「未证实」**。原厂固件同样跑不了 VP9，
至少说明 VP9 在 S905L3A 这个 SKU 上不可用；至于是固件没打包还是硅片没有，
现有资料无法区分。唯一未被解释的反证仍是安卓 magisk 模块，需核对它是否真走硬件。

## 一、一句话结论

**VP9 硬解在这台盒子上做不成，但原因未定论**：mainline `meson-vdec` 的 VP9 路径确实不稳
（上游 2026 年仍在修竞态与挂起缺陷），表现为「STREAMON 后静默挂起、0 帧、dmesg 零消息」；
但同型号原厂 Android 9 实测也不支持 VP9，所以不能排除 S905L3A 本就不提供 VP9。

## 二、~~硬件阉割~~（已撤回 2026-10-16）

> 初判"VP9 被 efuse 阉割"，**已撤回**。撤回原因：efuse 熔断的话安卓侧也救不回来，但安卓实测可用。

撤回依据（安卓侧硬证据）：

| 来源 | 内容 |
|---|---|
| 恩山 `thread-8458769`（fax001，S905L3A Android12 通用固件 v7） | 更新日志 2026-01-17："**添加 VP9 硬件解码和杜比音效 magisk 模块**" |
| ZNDS `tid=1267402` | 同系列固件"添加 VP9 解码"，实测可播 |
| CSDN 多篇 | "官方固件通常阉割了 S905L3A 芯片的 VP9 解码能力" |

⇒ **"阉割"指运营商安卓固件包不带 VP9 组件（软件层面）**，silicon 的 VP9 块完好；
该系列固件正是从 Mecool KM2（S905X2 / g12a）移植解码库才补上的，说明两颗 U 的 VP9 块同源。

## 三、实验矩阵（5 组，全部实测）

| # | 平台表 | VP9 固件 | REFINFO sz | 结果 |
|---|---|---|---|---|
| 0 | g12a | `g12a_vp9.bin` | 3072（6.12 原式） | 静默挂起 0 帧（初始状态） |
| 1 | g12a | `sm1_vp9_mmu.bin` | 3072 | 静默挂起 0 帧 |
| 2 | sm1 | `sm1_vp9_mmu.bin` | 3072 | **内核崩溃重启** |
| 3 | sm1 | `sm1_vp9_mmu.bin` | 4096（AM21C 公式） | **内核崩溃重启** |
| 4 | g12a | `sm1_vp9_mmu.bin` | 4096 | 静默挂起 0 帧 |

- 8bit（`vp9_720p.webm`）与 10bit（`vp9_720p_yuv.webm`）片源均 0 帧。
- CMA 充足（448–493 MB 空闲），排除内存因素。
- 崩溃未留现场：pstore 未启用，journal 无 panic 记录，仅能从 uptime 判定重启。

## 四、逐层排除（都试过，都不是原因）

| 层 | 排除依据 |
|---|---|
| 固件文件 | 盒上 `g12a_vp9.bin` / `sm1_vp9_mmu.bin` 的 md5 与 linux-firmware 官方仓库**完全一致** |
| 平台/固件代际 | dtb `compatible = amlogic,g12a-vdec`；g12a 与 sm1 两平台表都试过；mainline 亦写明"SM1 的 VP9 需 SM1 专属固件" |
| 驱动源码 diff | 对 mainline 逐文件 diff：`esparser.c`、`vdec.c`、`vdec_hevc.c` **无实质差异**；`codec_vp9.c` 的实质差异（AM21C sz 公式、MMU header、FBC 缓冲）已回移验证，**无效** |
| esparser 限流死锁 | `num_dst_bufs = pending + capture就绪(20) - 3 = 17 > 0`，不会恒 EAGAIN，排除 |
| ffmpeg / 用户态 | debug 日志确认格式协商、16 output + 20 capture buffers、STREAMON 均正常，卡在首帧之前 |

## 五、真因：mainline 驱动 VP9 至今不稳

LKML 2026-07 仍在评审 Anand Moon 的 19 补丁系列
（"Fix lifecycles, race conditions, and stability bugs"），其中包含：

- `Fix vp9 header update failure on invalid payloads`
- `Fix concurrent firmware loading race and hardware timeout`
- STREAMON / STREAMOFF 竞态、esparser 管道竞态、VIFIFO 满时的死锁（作者自认仍未修完）

⇒ 我们遇到的"STREAMON 后静默挂起、dmesg 零消息"是社区已知症状；6.12 的驱动停在这些修复之前。

## 六、处置（已执行）

| 动作 | 内容 |
|---|---|
| 撤除注册 | g12a / sm1 两张平台表的 VP9 条目删除（与 MPEG2 同款逻辑：防播放器误选硬解后挂死） |
| 保留修复 | `codec_vp9.c` 的 AM21C sz 公式保留（与 mainline 对齐，无副作用） |
| 回归 | H.264 240 帧 ✅、HEVC 104 帧 ✅，盒子整体健康 |

## 七、若将来重启，两条路线

| 路线 | 做法 | 成本 |
|---|---|---|
| A. 回移补丁 | 把 Anand Moon v7 补丁集中 VP9 / STREAMON / 固件加载相关项回移到 6.12 oot 树 | 1–3 天，实验性，**不保证成**（补丁未进 6.12.y stable） |
| B. vendor 驱动 | 走 CoreELEC `amlogic-ne` 同款（mainline 内核 + Amlogic 私有 vdec 驱动） | 大工程；本项目已有 `amvenc_avc` 移植经验可复用方法论 |
| C. 不磕 | One-KVM 场景用不上 VP9（H.264 硬编已通）；要播 VP9 直接用 CoreELEC / 安卓固件生态 | 零成本（**当前建议**） |

## 八、产物

| 文件 | 说明 |
|---|---|
| `../../artifacts/box-vdec/vp9-实验矩阵.csv` | 5 组实验条件与结果原始数据 |
| `../../artifacts/box-vdec/vp9-固件md5.txt` | 盒上固件与 linux-firmware 官方 md5 对照 |
| `../../artifacts/box-vdec/codec_vp9-AM21C修复版.c` | REFINFO sz 改 AM21C 公式后的源码 |
| `../../scratch/box-vdec/原始实验记录.md` | ffmpeg debug 尾日志、dmesg、崩溃时间线 |
