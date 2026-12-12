# One-KVM 盒子 Armbian 硬件编解码

这是针对 One-KVM 盒子上 ophub Armbian 的**下游硬件编解码补丁与集成工作区**，不是 ophub 官方项目，也不包含完整 Armbian 上游源码。

当前实机目标为 E900V22C / S905L3A（G12A），早期记录为 CM311A-YST。已知基线和能力以 [上游基线记录](UPSTREAM.md) 与[编解码能力矩阵](docs/box-codec/盒子硬件编解码-能力矩阵与状态.md)为准。

## 当前状态

| 格式/能力 | 当前记录 |
|---|---|
| H.264 硬解 | ✅ 修复模块实机满帧通过：当前 6.12.111 组合对照 30/30；旧 6.12.120 基线 10/10。旧记录来源 Armbian PR #11069/#11070；新固件未实机刷写 |
| HEVC/H.265 硬解 | ✅ 当前 6.12.111 组合已修复 stop/flush 竞态：裸流 200/200、MP4 30/30、H.264 对照 30/30 满帧通过；修复补丁为 `patches/vdec/0006-local-meson-vdec-restore-v4l2-poll.patch`，详见[竞态调查](docs/box-codec/HEVC解码竞态调查.md)。新固件未实机刷写 |
| H.264 硬编 | 当前 6.12.111 三模块组合 10 次开关流复核全部通过，每轮 120 packets/120 software-decoded frames、CMA 无持续下降；1080p30 连续 1801 秒/54000 帧；1080p60 连续 30 秒 1800/1800 帧、1800 packets/1800 frames、软解 1800/1800（约 57fps，满帧但非严格实时） |
| HEVC/H.265 硬编 | 当前 6.12.111 三模块组合已实机验证：10 次开关流各 120 packets/120 software-decoded frames；1080p30 连续 1800 秒、54000 帧；1080p60 连续 30 秒 1800/1800 帧、`speed=0.999x` 实时、1800 packets/1800 frames、软解 1800/1800；裸流 SHA-256 `54d0df95…aa86`。候选镜像未实机刷写，见[可行性调查](docs/box-codec/H265硬编-可行性调查.md)和[1080p60 实测](docs/box-codec/1080p60硬编实测.md) |
| VP9 硬解 | ❌ 未打通：恢复注册 + 新驱动修复后 5/5 轮 `0/120` 静默挂起；G12A vendor/固件容器有 VP9 定义，但本机 SKU 当前路径不可用，不标为支持。GitHub 候选路线见[未解决问题 GitHub 方案清单](docs/box-codec/未解决问题-GitHub方案清单.md)；“阉割”证据链见[VP9阉割说法查证报告](docs/box-codec/VP9阉割说法查证报告.md) |
| MPEG1/2 硬解 | ❌ 阻塞：公开仓库只有 `gxl_mpeg12.bin` / `gxl_mpeg12_multi.bin`，未找到独立 `g12a_mpeg12.bin`；Android `video_ucode.bin` 容器条目不能直接给 mainline 使用，维持撤除注册 |
| HEVC/H.265 10bit 硬解 | ❌ 实测失败：1080p60 10bit 首个 ffmpeg `rc=137`、0 帧；降至 720p60 10bit 测试时盒子重启，未得到满帧，停止重复测试。PR29 无法直接回移到 6.12，见[HEVC 10bit 与 MPEG-2 推进结论](docs/box-codec/HEVC10bit与MPEG2推进结论.md) |
| 4K 硬解 | ✅ 当前 0006 修复模块在 `cma=512M` 下 HEVC/H.264 4K30、4K60 各 10/10 满帧；默认 256M CMA 会因分配失败/OOM 得到 0 帧，详见[4K 硬解复测](docs/box-codec/4K硬解复测-当前修复模块.md) |

## 维护方式

1. 每次更新先记录 ophub 基线、内核版本、DTB 和构建来源；不要只记录“最新版”。
2. 对上游源码维护**小而独立、可顺序应用的补丁**：`000N-media-...` 是上游口径，
   `000N-local-...` 只服务本机；不长期维护整份复制出来的上游文件。
3. 补丁只用于本地跟随 ophub 更新，**不向上游发合并请求**。
4. 在 `update/<ophub-version>` 一类候选分支适配新基线；旧的 `main` 保持最后一次实机验证通过的状态。
5. 每次只扩展或适配一种格式。构建后按真实解码帧数、CMA 状态和多轮重测结果验收，通过后再更新能力矩阵。
6. 如果上游已经包含某项修复，就从本地补丁序列中移除它，避免重复维护。

## 目录

| 路径 | 用途 |
|---|---|
| `docs/box-codec/` | 能力结论、实验结案记录与镜像制作说明；从此处开始阅读。 |
| `patches/vdec/` | g12a HEVC 补丁序列（0001 上游口径追加 HEVC，0002 本地移除 VP9），含跟随上游更新说明。 |
| `patches/venc-hevc/` | 独立 HEVC 编码候选的 G12A/6.12 补丁序列、基线和构建说明。 |
| `patches/venc-h264/` | 独立 H.264 编码候选补丁；不同于原厂商二进制的实测基线。 |
| `tools/box-vdec/` | 安全硬解帧数检查、H.264 编码测试、补丁更新及双编码镜像构建脚本。 |
| `tools/box-hevc/` | HEVC 编码只读预检、码流验证和稳定性测试；编码测试要求用户明确授权，不自动装卸模块。 |
| `artifacts/box-vdec/` | 本地保留的源码快照、模块产物、厂商组件、镜像和校验记录。 |
| `artifacts/box-hevc/` | HEVC 编码候选模块、固件、构建日志、校验清单和实机验证记录。 |
| `scratch/box-vdec/` | 本地原始实验日志，不作为正式结论依据。 |
| `scratch/image-build/` | 镜像构建的下载缓存与中间文件，可随时删除。 |

## 可刷镜像

```bash
./tools/box-vdec/build-codec-image.sh --kernel-commit <完整40位内核commit>
```

该入口跟随 ophub 发布，提取实际镜像的 headers、重打补丁、编译 H.264/HEVC 编码和解码模块，
再合成与官方同格式、同刷写方式的 `.img.gz`。不会自动刷机，也不以静态校验代替实机编解码验收。
详见[制作可刷镜像](docs/box-codec/制作可刷镜像.md)。

当前 6.12.111 候选镜像（当前 U 盘验证组合）：

| 文件 | 值 |
|---|---|
| `.img.gz` | `artifacts/box-vdec/images/Armbian_26.11.0_amlogic_s905l3a_trixie_6.12.111_server_2026.10.01-onekvm-hevc-nopoll1-20261212.img.gz` |
| SHA-256 | `68ef05129bd3e51b9b71ee5078de113b651914c169dbba34f4f767acb2433b7f` |
| 状态 | 静态校验全部通过；**未实机刷写 eMMC**。当前编解码实测以[6.12.111 交付状态](docs/box-codec/当前交付状态-2026-12-11.md)为准。 |

历史 6.12.120 候选镜像：

| 文件 | 值 |
|---|---|
| `.img.gz` | `artifacts/box-vdec/images/Armbian_26.11.0_amlogic_s905l3a_trixie_6.12.120_server_2026.12.01-onekvm-hevc.img.gz` |
| 大小 / SHA-256 | 905378200 B / `1bf3e712d74fc47c4f8f535b8baadf426893d5cf6a33c388e25b9b888e725ae7` |
| 状态 | 静态校验全部通过；**未实机刷写，新内核模块未做实机编码验收** |

交付清单见同名 `.manifest.txt`，复现命令和校验边界见下文。

## 安全与发布

- `vdec-build-deploy.sh` 会安装内核模块并卸载/重新加载 `meson_vdec`；未经用户明确要求，不要在盒子上运行。
- `vdec-test.sh` 会强制结束名为 `ffmpeg` 的进程；只在专用测试环境运行，避免影响其他任务。
- `artifacts/` 和 `scratch/` 默认由 `.gitignore` 排除。文件仍保留在本地，但不要在确认上游来源、许可证和敏感信息前强制加入 Git。
- 补丁只用于本地跟随更新，不对外提合并请求；每次以完整 commit 固定基线，不把当前 `main` 当作历史镜像的构建提交。
- `artifacts/box-vdec/builds/` 保存已编译的正式模块（本地归档，默认不进 Git）。

详细阅读：[编解码文档索引](docs/box-codec/README.md)。
