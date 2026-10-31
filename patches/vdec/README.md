# meson-vdec 下游补丁

## 一句话结论

本目录维护 **G12A 平台的 HEVC 硬解注册补丁**，用于 One-KVM 盒子（CM311A-YST / S905L3A，
DTB `compatible = "amlogic,g12a-vdec"`）。盒子这颗 SoC 是运营商定制版，**硬件阉割了 VP9**
（efuse 熔断），而 ophub 内核的 `vdec_formats_g12a[]` 只注册了 VP9 + H264、**没有 HEVC**。

本地补丁序列分成两支：

| 口径 | 补丁 | 作用 |
|---|---|---|
| 上游口径 | `0001-media-meson-vdec-g12a-register-hevc.patch` | 在 `vdec_formats_g12a[]` **追加** HEVC 表项（**保留 VP9**），并增加 `MODULE_FIRMWARE("meson/vdec/g12a_hevc_mmu.bin")` 声明。`codec_hevc.c` 里 G12A 分支代码本来就存在（`revision >= VDEC_REVISION_G12A`），只是平台表没注册。 |
| 本地口径 | `0002-local-meson-vdec-g12a-drop-vp9.patch` | 从 g12a 表**移除** VP9 表项。盒子这颗 S905L3A 的 VP9 在 efuse 里被熔断，保留会让播放器误选后卡死。**只服务本机，不是上游补丁。** |

0001 保留 VP9，是为了让 S905X2/X3 这类 VP9 正常的 G12A 设备也能直接用；盒子要求的
「g12a 表里没有 VP9」由 0002 叠加实现。两个补丁都是可 `git apply` 顺序应用的 unified diff。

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

### 步骤 0：先拉新基线的对应文件

ophub 每次升级内核，`vdec_platform.c` 可能变化。先拿到新版本：

```bash
curl -fsSL "https://raw.githubusercontent.com/ophub/linux-6.12.y/main/drivers/staging/media/meson/vdec/vdec_platform.c" -o /tmp/new_vdec_platform.c
```

⚠️ **如果分支/文件名变了**（比如升级到 6.18.y），先改上面 URL 里的仓库名 `linux-6.12.y` 和
路径，确认文件还在原位置。ophub 源码源自 `unifreq/linux-*.y`，同系分支目录结构一致。

### 步骤 1：试探补丁能否干净打上

```bash
# 用新基线重建一个临时 tree，再 git apply --check 试打
```

> 实际做法见 `tools/box-vdec/update-patch.sh`，它会自动做下面这套：
> 拉新基线 → 用 `git apply --check` 试探 → 能打就结束，打不上就把冲突点打印出来给你看。

### 步骤 2：能干净打上 → 重新编译

源码树用 ophub 那套 out-of-tree 目录（把补丁应用后的 `vdec_platform.c` 放进去，
其余文件保持上游原样）：

```bash
# 只编译，安装/重载动作为单独一步，需人工确认
./tools/box-vdec/vdec-build-deploy.sh --build-only /root/vdec-mainline-build
```

确认无误后再部署：

```bash
./tools/box-vdec/vdec-build-deploy.sh /root/vdec-mainline-build
./tools/box-vdec/vdec-test.sh hevc_v4l2m2m /root/vtest/h265_1080p30_4s.mp4 4
```

判定只看 frame 数（`frames > 0` 才算通，0 帧退出码也可能是 0，是假阳性）。

### 步骤 3：打不上（上游动了这块）→ 手动适配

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

### 步骤 4：上游已包含 → 移除本补丁

如果 ophub 某次升级已经在 `vdec_formats_g12a[]` 里注册了 HEVC，本补丁就作废，
**直接删掉**，不要留着重复维护（这是 README 顶层既定的维护原则）。

## 重要提醒

- **本补丁只碰 g12a 表，不碰 sm1 表、不碰 `vdec.c`、不碰 `codec_vp9.c`。**
  盒子的 DTB 走 g12a 路径；sm1 是另一颗芯片，改它只会引入实验残留。
- **VP9 是盒子硬件阉割，不是 ophub 的 bug**，所以 VP9 相关改动不进入上游，也不进本补丁。
- 完整源码树（含 `codec_hevc.c`、`codec_hevc_common.c` 等 ophub 已有的 HEVC 支持）
  不需要进补丁——它们是 ophub 上游本来就有的，`unifreq` 一直在维护。
