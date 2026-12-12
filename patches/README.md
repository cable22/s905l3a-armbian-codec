# Patch series

`SHA256SUMS` 固定全部用于构建和校验的源码补丁。更新 ophub 基线时，先运行：

```bash
./tools/box-vdec/update-patch.sh 6.12.y <完整40位内核commit>
```

补丁按主题分目录：

- `vdec/`：G12A 解码器注册、VP9 撤除和 drain/poll/resume 稳定性修复。
- `venc-h264/`：H.264 编码器 G12A / 6.12 V4L2 / DMA-BUF 适配。
- `venc-hevc/`：HEVC 编码器 G12A / 6.12 V4L2 / DMA-BUF 适配。
- `venc-integ/`：H.264 / HEVC 编码器 Kbuild 挂载骨架。

生成原则：

1. 先固定完整内核 commit，再生成最小 unified diff。
2. 一个补丁只做一类改动。
3. `000N-media-...` 表示上游口径，`000N-local-...` 表示本机适配。
4. 不向上游发合并请求，不提交整份改后源码。
5. 上游已包含的修复要及时从本地补丁中移除。
