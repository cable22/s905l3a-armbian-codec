# meson-vdec 下游补丁

## 一句话结论

本目录维护 **G12A 平台的 HEVC 硬解注册补丁**，用于 One-KVM 盒子（CM311A-YST / S905L3A，
DTB `compatible = "amlogic,g12a-vdec"`）。盒子这颗 SoC 是运营商定制版，**硬件阉割了 VP9**
（efuse 熔断），而 ophub 内核的 `vdec_formats_g12a[]` 只注册了 VP9 + H264、**没有 HEVC**。

本补丁做两件事：

1. 把 `vdec_formats_g12a[]` 的第一项从 VP9 换成 HEVC（`codec_hevc.c` 里已有 G12A 分支代码，
   只是平台表没注册）。
2. 增加 `MODULE_FIRMWARE("meson/vdec/g12a_hevc_mmu.bin")` 声明，让固件能自动加载。

## 适用基线

| 项 | 值 |
|---|---|
| 上游内核源码 | [`ophub/linux-6.12.y`](https://github.com/ophub/linux-6.12.y)（源自 unifreq，`main` 分支） |
| 已锁定版本 | `6.12.111-ophub`（盒子当前运行内核） |
| 补丁目标文件 | `drivers/staging/media/meson/vdec/vdec_platform.c` |
| 编译方式 | out-of-tree（`make -C /lib/modules/$(uname -r)/build M=$PWD`） |

## 补丁序列

| 补丁 | 内容 | 说明 |
|---|---|---|
| `0001-meson-vdec-g12a-hevc.patch` | g12a 平台表 VP9 → HEVC + firmware 声明 | 核心改动，唯一需要长期维护的补丁 |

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

### 步骤 2：能干净打上 → 直接重新编译部署

在盒子上（源码树仍用 ophub 那套 out-of-tree 目录，替换 `vdec_platform.c` 后）：

```bash
./tools/box-vdec/vdec-build-deploy.sh /root/vdec-build
./tools/box-vdec/vdec-test.sh hevc_v4l2m2m /root/vtest/h265_1080p30_4s.mp4 4
```

判定只看 frame 数（`frames > 0` 才算通，0 帧退出码也可能是 0，是假阳性）。

### 步骤 3：打不上（上游动了这块）→ 手动适配

冲突点在补丁 hunk 里会标出来。按补丁意图重新做同一件事：

- 找到 `vdec_formats_g12a[]`；
- 确认它是否已经注册 HEVC（如果上游已经补上了，**直接删掉本补丁**，见下）；
- 如果没有，把第一个表项的 `V4L2_PIX_FMT_VP9` → `V4L2_PIX_FMT_HEVC`，
  `codec_vp9_ops` → `codec_hevc_ops`，`g12a_vp9.bin` → `g12a_hevc_mmu.bin`，
  `min_buffers 16 → 4`；
- 确认文件末尾有 `MODULE_FIRMWARE("meson/vdec/g12a_hevc_mmu.bin");`。

改完重新生成补丁（`git diff`），并回填本 README 的"已锁定版本"。

### 步骤 4：上游已包含 → 移除本补丁

如果 ophub 某次升级已经在 `vdec_formats_g12a[]` 里注册了 HEVC，本补丁就作废，
**直接删掉**，不要留着重复维护（这是 README 顶层既定的维护原则）。

## 重要提醒

- **本补丁只碰 g12a 表，不碰 sm1 表、不碰 `vdec.c`、不碰 `codec_vp9.c`。**
  盒子的 DTB 走 g12a 路径；sm1 是另一颗芯片，改它只会引入实验残留。
- **VP9 是盒子硬件阉割，不是 ophub 的 bug**，所以 VP9 相关改动不进入上游，也不进本补丁。
- 完整源码树（含 `codec_hevc.c`、`codec_hevc_common.c` 等 ophub 已有的 HEVC 支持）
  不需要进补丁——它们是 ophub 上游本来就有的，`unifreq` 一直在维护。
