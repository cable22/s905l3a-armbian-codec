# S905L3A Armbian Codec

E900V22C / CM311A-YST 等 S905L3A（G12A）盒子跑 ophub Armbian 的硬件编解码补丁和构建脚本。

## 实测能力

| 能力 | 结果 |
|---|---|
| H.264 / HEVC 1080p60 硬编 | 实机满帧，H.264 约 57fps，HEVC 约 60fps |
| H.264 / HEVC 4K30、4K60 硬解 | 实机满帧，需 `cma=512M` |
| H.264 / HEVC 1080p30 长稳 | 1800 秒 / 54000 帧通过 |
| VP9、MPEG-2、HEVC 10bit | 没打通 |

硬解成功与否按实际输出帧数判断，不看退出码。

## 用法

先锁定 ophub 镜像和内核 commit，再改补丁。检查补丁能不能干净应用：

```bash
cd patches && sha256sum -c SHA256SUMS && cd ..
./tools/box-vdec/update-patch.sh 6.12.y <完整40位内核commit>
```

构建可刷镜像（GitHub Actions 里点 `build-candidate`，或本地跑）：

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

构建时下载两个固件，来源和 SHA-256 在 `fetch-firmware.sh` 里写死：

- `ga_h264_enc_cabac.bin`：从 CoreELEC `media_modules-aml` 的 `h264_enc.bin` 容器里提取
- `monet.bin` 和许可证：starfive-tech `soft_3rdpart` 的 `wave420l/firmware/`

在仓库 Settings → Secrets and variables → Actions → Variables 配好三个 URL：

```text
AVC_FIRMWARE_URL
HEVC_FIRMWARE_URL
HEVC_LICENSE_URL
```

构建产物是 Actions artifact，下载后自己刷机验收。4K 解码要在 `/boot/uEnv.txt` 里设 `cma=512M`，256M 下会分配失败。

## 文件

- `patches/`：vdec、venc-h264、venc-hevc、venc-integ 四组补丁和 `SHA256SUMS`
- `tools/box-vdec/`：补丁检查、release 查询、固件下载、镜像构建、解码帧数验收脚本
- `.github/workflows/`：补丁门禁、手动查 release、手动构建候选镜像

## 追新

ophub 出新版本时，想更新就手动点一次 Actions：

1. `track-ophub-release` 查最新 tag 和 S905L3A 镜像资产
2. 锁定镜像里完整的 40 位内核 commit
3. 跑 `update-patch.sh` 看补丁是否还能打上；冲突就改最小补丁并更新 `patches/SHA256SUMS`
4. `build-candidate` 构建，传 `release_tag` 和 `kernel_commit`；release 里镜像不唯一时再传 `base_asset`

失败先看 Actions 日志里的 `patch-check.log` 和构建日志。新镜像的编码帧数要重新实机测，别沿用旧结果。
