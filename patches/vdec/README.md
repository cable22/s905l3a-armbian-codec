# meson-vdec 下游补丁

## 一句话结论

本目录维护 **G12A 平台的 HEVC 硬解注册与稳定性补丁**，用于 One-KVM 盒子（E900V22C / S905L3A，
DTB `compatible = "amlogic,g12a-vdec"`）。本机 VP9 当前路径不可用，本地配置不注册它，但没有充分
证据证明该 SKU 在硅片层面被阉割。ophub 内核的 `vdec_formats_g12a[]` 只注册了 VP9 + H264、**没有 HEVC**。

本地补丁序列分成两支：

| 口径 | 补丁 | 作用 |
|---|---|---|
| 上游口径 | `0001-media-meson-vdec-g12a-register-hevc.patch` | 在 `vdec_formats_g12a[]` **追加** HEVC 表项（**保留 VP9**），并增加 `MODULE_FIRMWARE("meson/vdec/g12a_hevc_mmu.bin")` 声明。`codec_hevc.c` 里 G12A 分支代码本来就存在（`revision >= VDEC_REVISION_G12A`），只是平台表没注册。 |
| 本地口径 | `0002-local-meson-vdec-g12a-drop-vp9.patch` | 从 g12a 表**移除** VP9 表项。本机已有多次零帧/挂起实测，保留会让播放器误选后卡住；这是本机规避风险的选择，不是硅片阉割的证明。**只服务本机，不是上游补丁。** |

0001 保留 VP9，是为了让 S905X2/X3 这类 VP9 正常的 G12A 设备也能直接用；盒子要求的
「g12a 表里没有 VP9」由 0002 叠加实现。两个补丁都是可 `git apply` 顺序应用的 unified diff。

稳定性补丁序列在 0003-0005 之上增加了 `0006-local-meson-vdec-restore-v4l2-poll.patch`：它撤销
0004 的 EPOLLERR 抑制，恢复上游 `v4l2_m2m_fop_poll`。6.12.111 实机验证 HEVC 裸流 200/200、
MP4 30/30、H.264 对照 30/30，当前交付默认使用含 0006 的解码模块 `8870b2d6...`。

> 本仓库的补丁只用于**本地跟随 ophub 更新**，不向上游发合并请求。

## 适用基线

| 项 | 值 |
|---|---|
| 上游内核源码 | [`ophub/linux-6.12.y`](https://github.com/ophub/linux-6.12.y)（源自 unifreq，`main` 分支） |
| 补丁生成基线 | `04f592a31`（commit 标题 `up to 6.12.114`） |
| 盒子运行内核 | `6.12.111-ophub`（编译用这套 headers） |
| 补丁目标文件 | `drivers/staging/media/meson/vdec/vdec_platform.c` |
| 编译方式 | out-of-tree（`make -C /lib/modules/$(uname -r)/build M=$PWD`） |

## 补丁序列

| 补丁 | 内容 | 归属 |
|---|---|---|
| `0001-media-meson-vdec-g12a-register-hevc.patch` | g12a 表追加 HEVC 项 + `g12a_hevc_mmu.bin` 固件声明 | 上游口径，长期维护 |
| `0002-local-meson-vdec-g12a-drop-vp9.patch` | g12a 表移除 VP9 项 | 本地口径，紧跟 0001 |

## 跟随上游更新的操作流程

### 步骤 0：跑更新试探脚本

ophub 每次升级内核，`vdec_platform.c` 等文件都可能变化。先跑：

```bash
./tools/box-vdec/update-patch.sh 6.12.y <完整内核commit>
# 跨内核系列检查时同时更换分支和固定 ref；编码 API 仍需另行适配。
./tools/box-vdec/update-patch.sh 6.18.y <完整内核commit>
```

脚本会校验补丁 SHA-256，从解码补丁的 `+++ b/` 行解析目标文件并拉取到临时树，
同时在固定的 `meson-sm1-codecs` 编码源码基线上检查 H.264/HEVC 补丁。
全部补丁依次通过 `git apply --check` 并应用后才报告成功；失败会打印冲突，不能跳过失败项。
这只是源码检查，后续仍须使用目标镜像的 headers 重编三模块，不能以旧 `.ko` 代替。

⚠️ 分支名或目录结构变化时先修正来源；6.18 能应用编码补丁不代表其中的 6.12 API 适配仍然正确。

### 步骤 1：能干净打上 → 重新编译

推荐使用离线入口从目标 ophub 镜像重提 headers、应用补丁并重编三模块：

```bash
./tools/box-vdec/build-codec-image.sh \
  --base <官方镜像.img.gz> --kernel-commit <完整40位内核commit>
```

只调试既有实机时才使用旧的 `vdec-build-deploy.sh --build-only /root/vdec-mainline-build`。
其部署模式会覆盖并装卸驱动，不属于自动更新流程，必须另行明确确认；不要用带 `pkill -9` 的
旧 `vdec-test.sh` 替代安全帧数检查。

判定只看 frame 数（`frames > 0` 才算通，0 帧退出码也可能是 0，是假阳性）。

### 步骤 2：打不上（上游动了这块）→ 手动适配

冲突点在补丁 hunk 里会标出来。按补丁意图重新做同一件事：

- 找到 `vdec_formats_g12a[]`；
- 确认它是否已经注册 HEVC（如果上游已经补上了，**直接删掉本补丁**，见下）；
- 如果没有，在 `vdec_formats_g12a[]` **末尾追加**一个 HEVC 表项：
  `V4L2_PIX_FMT_HEVC` / `min_buffers = 4` / `codec_hevc_ops` / `g12a_hevc_mmu.bin`；
- 确认文件里有 `MODULE_FIRMWARE("meson/vdec/g12a_hevc_mmu.bin");`；
- 0002 需要在合并后的 g12a 表里定位 VP9 项；上游若改了结构，就按「删掉 VP9 项、
  只留 H264 + HEVC」的意图重做。

改完重新生成补丁：在基线树里 `git commit` 后执行
`git format-patch -N --no-signoff -o <本目录>`，并回填本 README 的「补丁生成基线」。

### 步骤 3：上游已包含 → 移除 0001

如果 ophub 某次升级已经在 `vdec_formats_g12a[]` 里注册了 HEVC，本补丁就作废，
**直接删掉**，不要留着重复维护（这是 README 顶层既定的维护原则）。

## 重要提醒

- **本补丁只碰 g12a 表，不碰 sm1 表、不碰 `vdec.c`、不碰 `codec_vp9.c`。**
  盒子的 DTB 走 g12a 路径；sm1 是另一颗芯片，改它只会引入实验残留。
- **VP9 是盒子硬件阉割，不是 ophub 的 bug**，所以不再尝试修 VP9；g12a 的 VP9 表项只由
  0002（本地口径）移除，不影响上游其他设备。
- 完整源码树（含 `codec_hevc.c`、`codec_hevc_common.c` 等 ophub 已有的 HEVC 支持）
  不需要进补丁——它们是 ophub 上游本来就有的，`unifreq` 一直在维护。
