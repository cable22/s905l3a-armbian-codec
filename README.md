# S905L3A Armbian Codec

面向 E900V22C / CM311A-YST 等 S905L3A（G12A）盒子的 ophub Armbian 硬件编解码补丁、构建脚本和实测说明。本项目是下游适配层，不是 Armbian / ophub 上游，也不包含厂商固件或二进制编码器。

## 实测能力

| 能力 | 状态 |
|---|---|
| H.264 / HEVC 1080p60 硬编 | 已实机满帧通过；H.264 约 57fps，HEVC 约 60fps |
| H.264 / HEVC 4K30、4K60 硬解 | 已实机满帧通过，要求 `cma=512M` |
| H.264 / HEVC 1080p30 长稳 | 已实机通过 1800 秒 / 54000 帧 |
| VP9、MPEG-2、HEVC 10bit | 未打通，不标为支持 |

硬解验收以实际输出帧数为准，不以 ffmpeg 退出码单独判定。

## 目录

- `patches/`：按上游基线维护的最小补丁序列及 `SHA256SUMS`。
- `tools/box-vdec/update-patch.sh`：检查补丁能否干净应用到指定 ophub 内核 commit。
- `tools/box-vdec/check-ophub-release.sh`：手动检查 ophub release 和 S905L3A 镜像资产。
- `tools/box-vdec/fetch-firmware.sh`：下载并校验构建所需的第三方固件。
- `tools/box-vdec/build-codec-image.sh`：从固定 ophub release / kernel commit 构建可刷候选镜像。
- `tools/box-vdec/build-flashable-image.sh`：镜像合成与回读校验。
- `tools/box-vdec/vdec-verify.sh`：安全的解码帧数验收脚本，不杀 ffmpeg、不装卸模块。
- `.github/workflows/`：补丁校验、手动追新、手动构建候选固件。

## 本地检查

```bash
cd patches && sha256sum -c SHA256SUMS
cd ..
bash -n tools/box-vdec/*.sh
./tools/box-vdec/update-patch.sh 6.12.y <完整40位内核commit>
```

## 构建候选镜像

通过 GitHub Actions 的 `build-candidate` 手动触发，填写完整 40 位 `kernel_commit` 和 ophub `release_tag`。构建成功后下载 Actions artifact，实机验收后再人工发布 Release。

本地等价入口：

```bash
./tools/box-vdec/build-codec-image.sh \
  --release-tag <ophub release tag> \
  --kernel-commit <完整40位内核commit> \
  --kernel-series 6.12 \
  --codename trixie \
  --allow-compiler-mismatch \
  --outdir dist \
  --workdir "$PWD/.build-work"
```

需要在 GitHub Actions Variables 中配置：

```text
AVC_FIRMWARE_URL
HEVC_FIRMWARE_URL
HEVC_LICENSE_URL
```

固件不会提交进 Git；版权归原作者。

## 边界

- 不自动刷机、不自动连接盒子、不自动发布 stable。
- 构建产物只是候选镜像；发布前必须实机按帧数验证。
- 4K 解码必须确认 `cma=512M`；默认 256M 下会分配失败。
- VP9 当前状态为未打通，不得标为已支持。
