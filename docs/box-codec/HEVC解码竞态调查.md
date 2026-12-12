# HEVC 解码 stop/flush 竞态调查记录

## 结论

截至 2026-12-12，HEVC 硬解 stop/flush 偶发竞态已定位并修复。根因不是 LAST/EOS 缺失，
而是 0004 对 EPOLLERR 的抑制把真实 drain 状态隐藏；撤销 0004、恢复上游
`v4l2_m2m_fop_poll`（`patches/vdec/0006-local-meson-vdec-restore-v4l2-poll.patch`）后，
修复模块 `meson-vdec.ko` SHA256
`8870b2d620a94143c510282c345ad6c465a227a8f7e9b824fa8423a1be94c87c` 实测：
HEVC 裸流 200/200、MP4 30/30、H.264 对照 30/30 全部通过。

旧的干净模块 `5ec225d5...` 在 30 轮中只有 22 轮通过，7 次 `rc=134`，1 次 `rc=137`/119 帧超时。
旧模块已被修复版取代，不再作为默认模块。

失败表现（修复前）：FFmpeg 7.1.6 报 `Assertion pkt failed at src/fftools/ffmpeg_dec.c:758`，
`rc=134` 且输出帧数为 0；另有少量 `rc=137`、119 帧超时。H.264 在同一类模块上曾 200/200
通过，问题集中在 HEVC 路径。

## 已确认事实

- 原 ophub 镜像只注册 H.264/VP9，HEVC 依赖本工作区的 G12A HEVC 注册补丁。
- 失败并非调试探针造成；去掉所有 `[DEBUG-vdec-resume]` 后仍复现。
- 失败在裸流和 MP4 容器上都复现；不是样本容器元数据问题。
- FFmpeg 7.1.5、7.1.6 都有同类失败；不是单一 7.1.6 版本退化。
- GitHub 上检索到的同断言案例（SteamOS/qcom-iris）也是驱动先报错后的二次崩溃，
  没有可直接套用的修复。FFmpeg master 仍保留该断言。
- trace7 证据：失败轮里 FFmpeg 没有先发 `V4L2_DEC_CMD_STOP`，而是直接 streamoff
  OUTPUT；成功轮会先发 STOP，驱动完成 drain 后再 streamoff。失败轮在 CAPTURE
  streamoff 时 `sequence_cap≈96/105`、仍有 9 个 esparser buffer 在飞。
- 2026-12-11 追加对照：干净模块开启 dynamic debug 后，连续 87 轮 HEVC 硬解
  （`-c:v hevc_v4l2m2m -xerror -progress`）全部 120 帧 PASS；每轮都有
  `Received V4L2_DEC_CMD_STOP`，且最后一轮 dmesg 显示
  `Signaling EOS, sequence_cap = 119`。说明 STOP/EOS/LAST 信号机制在成功路径上
  是正确的，失败是长时间运行中的偶发时序窗口，而不是持续缺失 STOP 或 LAST。

## 已排除的修复尝试

- 移除 0005（CAPTURE STREAMON 时重新检查并 resume）：30 轮对照从第 6 轮起连续
  `rc=137`、0 帧卡死，证明 0005 是 HEVC 正常启动/恢复的必要补丁，不能移除。
- FFmpeg 提交 `b18aaf209f` (`fftools/ffmpeg_dec: Always receive frames from decoder`,
  2025-05，Debian 7.1.6 尚未包含)：在隔离 FFmpeg 7.1.6 上应用后，`av_assert0(pkt)`
  崩溃消失，但稳定变成 119 帧超时。证明该补丁方向正确但单独不足，最后一帧仍卡在
  V4L2/驱动队列中。该补丁未进入最终交付。
- 放宽 `vdec_poll()` 的 EPOLLERR 抑制：30 轮仍失败 7 轮，排除单独 POLLERR 原因。
- FFmpeg EOF 时立即返回 EOF：大量轮次只输出 89/90 帧，不可接受。
- FFmpeg EOF 时无限阻塞等待：大量轮次 119 帧超时，不可接受。
- 在 `vdec_stop_streaming()` 后半段 schedule implicit drain：存在 use-after-free 风险，已撤销。
- 在 poweroff 前同步调用 `codec_ops->drain()`：30 轮失败 9 轮，更差，已回退。
- `b18aaf` FFmpeg + `stopdrain1` 驱动组合：驱动模块 SHA256
  `397238e6ad30e032d2cfcdfc2ac48332943ef07a201ddcfcd76cd699d7182262`。用隔离
  FFmpeg 的 `-c:v hevc_v4l2m2m` 路径短测时不再触发 `av_assert0(pkt)` 断言，但稳定停在
  119/120 帧，最后一帧仍滞留；组合方案已排除，未跑 30 轮完整回归。
- `stopwait1`：在 CAPTURE streamoff 销毁前等待硬件 inactive 并提前 drain，驱动模块
  SHA256 `218ad30c23d50aea38d3e44596659c10660605e0766bc95319e1b0c76dca0054`。
  用与基线相同的系统 FFmpeg、`-c:v hevc_v4l2m2m`、`-xerror`、`-progress` 跑 30 轮：
  23/30 输出 120 帧并通过，7/30 仍 `rc=134` 断言失败，改善不足以采用；已回退干净模块。
- GitHub 线索：ophub/linux-6.1.y 的 `vdec_decoder_cmd()` 在 `V4L2_DEC_CMD_STOP` ioctl 内同步
  `vdec_wait_inactive()` + `drain()`；6.12 为解析已排队 OUTPUT buffer 改成异步 work。
  据此验证 `syncwait1`：在 6.12 异步 work 中增加 completion，让 STOP ioctl 等待 drain 完成后
  再返回，模块 SHA256 `f251c65b1de04f0c33522f71bba0fef13753894a53d84d4baf177b26dcce244d`。
  30 轮为 26/30 通过、4 次 `rc=134`，仍未达标；候选模块已删除并恢复干净模块。
- `syncwait2`：把上述 completion 等待从 2 秒改为无限等待，模块 SHA256
  `f8b7ba4bf7b4b5d3d17ee8bcd5585ba159ecf83a80ba26f14013fae2664d8933`。
  10 轮短测 0/10 通过，多轮 30 秒超时、`rc=137`、0 帧，说明 work 漏 complete 时会永久卡住
  `V4L2_DEC_CMD_STOP` ioctl。该方案不安全，候选模块已删除；模块 refcnt 卡住后通过重启 U 盘系统
  恢复（未刷 eMMC），重启后仍加载干净 `meson-vdec`。
- FFmpeg 上游现状：已确认 7.1.6 包含 `c76b2bf`（LAST buffer 结束 drain）和
  `7afd340`（draining 时继续回排 CAPTURE buffer）；`b18aaf209f` 是另一个已试过但会停在 119 帧的
  用户态修复。主要 FFmpeg V4L2 drain 修复均已包含，未发现可直接套用的新用户态补丁。

上述尝试都已从源码和最终模块中移除；最终干净模块无 `DEBUG-vdec-resume` 字符串。

## 下一步方向

1. 优先修复 FFmpeg/驱动之间“直接 streamoff OUTPUT 而没有 DEC STOP”时的隐式 EOS
   握手，但必须在 session 资源释放前完成，且不能提前结束用户态 flush。
2. 若能稳定复现 `codec_hevc_flush_output()` 只保持 `show` 帧导致尾帧滞留，则针对
   HEVC 的 drain 输出条件做最小修正；必须同时通过裸流、MP4、H.264 对照。
3. 任何候选修复都必须用无探针模块跑 30 轮 + 200 轮 HEVC、H.264 对照和 framemd5
   后才能进入候选镜像。

## 相关路径

- 运行源码：`scratch/box-codec/usb-6.12.111/source/`
- vdec 源码：`scratch/box-codec/usb-6.12.111/source/drivers/staging/media/meson/vdec/`
- 干净模块哈希：`5ec225d5...`
- 失败日志：`/root/codec-verify-usb/hevc-clean1-30b/`
- trace7 200 轮：`/root/codec-verify-usb/hevc-trace7b/`
