# s905l3a-armbian-codec

S905L3A（G12A，E900V22C / CM311A-YST）盒子在 ophub Armbian 上的硬件编解码补丁和构建脚本。解码基于 ophub 的 `meson-vdec`，编码基于 [meson-sm1-codecs](https://github.com/ray38080289/meson-sm1-codecs) 移植到 G12A 和 6.12 内核。

测试机跑的是 `6.12.111-ophub`，从 U 盘启动。

## 实测结果

| 方向 | 格式 | 分辨率 | 结果 |
|---|---|---|---|
| 解码 | H.264 | 1080p30、4K30、4K60 | 120/120、30/30、60/60 帧，多轮稳定 |
| 解码 | HEVC | 1080p30、4K30、4K60 | 120/120、30/30、60/60 帧，ffmpeg 6.0.1 多轮稳定 |
| 编码 | H.264 | 1080p60 | 1800/1800 帧，约 54fps |
| 编码 | HEVC | 1080p60 | 1800/1800 帧，约 74fps |
| 编码 | H.264 / HEVC | 1080p30 | 各 120/120 帧 |

VP9、MPEG-2、HEVC 10bit 没跑通。解码看 ffmpeg 实际输出帧数判断，不看退出码。ffmpeg 7.x 的 V4L2 解码偶发 `Assertion pkt failed`，回归用 ffmpeg 6.0.1。连续 4K60 HEVC 解码需留足间隔回收 CMA。

One-KVM 0.3.0 服务端也已跑通硬编：开启 `ONE_KVM_V4L2M2M_ALLOW=1` 后，创建 H.264 / HEVC WebRTC 会话会分别调用 `h264_v4l2m2m` / `hevc_v4l2m2m`，`amvenc_avc` / `amvenc_hevc` 引用计数从 0 变 1。浏览器端到端播放仍待验收。

## 内容

| 目录 | 内容 |
|---|---|
| `patches/vdec/` | G12A HEVC 注册、VP9 撤除、drain/poll/resume 修复 |
| `patches/venc-h264/` | H.264 编码器的 G12A 和 6.12 V4L2 适配 |
| `patches/venc-hevc/` | HEVC 编码器的 G12A 和 6.12 V4L2 适配 |
| `patches/venc-integ/` | 编码器加入 Kbuild 的补丁 |
| `tools/box-vdec/` | 补丁检查、镜像构建、解码帧数验收脚本 |
| `.github/workflows/` | 补丁门禁、手动追新、手动构建镜像 |

## 构建

镜像从 ophub release 构建，用固定内核 commit，不追 `main`：

```bash
./tools/box-vdec/build-codec-image.sh \
  --release-tag Armbian_trixie_arm64_server_2026.10 \
  --base Armbian_26.11.0_amlogic_s905l3a_trixie_6.12.111_server_2026.10.01.img.gz \
  --kernel-commit 96703e4e4384b44016bb2769fca742de1468b320 \
  --kernel-series 6.12 --codename trixie \
  --allow-compiler-mismatch \
  --outdir dist --workdir "$PWD/.build-work"
```

脚本从镜像里提取 headers，打补丁，编译 `meson-vdec.ko`、`amvenc_avc.ko`、`amvenc_hevc.ko`，再写回镜像做逐字节校验。同时把 `cma=512M` 写进启动分区的 `uEnv.txt`，刷完直接能跑 4K 解码，不用手动改启动参数。

GitHub Actions 里点 `build-candidate` 跑同样的事，填 `kernel_commit`、`release_tag`；release 里有多个 6.12 镜像时再填 `base_asset`。产物是 Actions artifact，下载后自己刷。

补丁能不能打上，先单独检查：

```bash
cd patches && sha256sum -c SHA256SUMS && cd ..
./tools/box-vdec/update-patch.sh 6.12.y 96703e4e4384b44016bb2769fca742de1468b320
```

## 固件

| 文件 | 来源 |
|---|---|
| `ga_h264_enc_cabac.bin` | [CoreELEC/media_modules-aml](https://github.com/CoreELEC/media_modules-aml) 的 `h264_enc.bin`，脚本提取同名条目 |
| `monet.bin`、许可证 | [starfive-tech/soft_3rdpart](https://github.com/starfive-tech/soft_3rdpart) 的 `wave420l/firmware/` |

构建时按写死的 URL 下载并核对 SHA-256，不放在仓库里。Actions 里要配 `AVC_FIRMWARE_URL`、`HEVC_FIRMWARE_URL`、`HEVC_LICENSE_URL` 三个变量。

## 发布 Release

构建时在 `build-candidate` 里勾选 `publish_release` 并填 `release_name`（如 `firmware-6.12.111-20261212`），构建校验通过后由 GitHub 直接创建 Release 并上传固件包、`.sha256`、`.manifest.txt` 和第三方固件许可证。不勾选就只上传 Actions artifact。

## 追新

ophub 发新版后，想更新就点一次 Actions：

1. `track-ophub-release` 查新 tag 和 S905L3A 镜像名
2. 从新镜像里找完整的 40 位内核 commit
3. `update-patch.sh` 检查补丁；冲突就改最小补丁并更新 `patches/SHA256SUMS`
4. `build-candidate` 构建，产物下载后实机测帧数

失败看 Actions 日志里的 `patch-check.log` 和构建日志。新镜像的帧数要重新测，别沿用旧结果。
