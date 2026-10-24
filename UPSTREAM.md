# 上游基线记录

## 当前已知信息

| 项目 | 当前记录 |
|---|---|
| 下游目标 | One-KVM 盒子，CM311A-YST / Amlogic S905L3A（G12A） |
| 发行版构建来源 | ophub Armbian |
| 运行内核 | `6.12.111-ophub` |
| DTB | `meson-g12a-s905l3a-cm311.dtb` |
| **内核源码仓库** | [`ophub/linux-6.12.y`](https://github.com/ophub/linux-6.12.y)（源自 unifreq，`main` 分支） |
| **补丁目标文件** | `drivers/staging/media/meson/vdec/vdec_platform.c` |

> 关键结论：盒子的 `meson-vdec` 是 **out-of-tree** 编译，源码树 = ophub 内核的
> `drivers/staging/media/meson/vdec/` 一整套文件（含 mainline 没有的
> `codec_hevc.c` / `codec_hevc_common.c`，这是 ophub 自带的 HEVC 支持）。
> 因此跟随的「上游」是 **ophub/linux-6.12.y**，不是 Linux mainline（mainline 里没有
> `codec_hevc.c`，之前误当基线拉过 mainline，已纠正）。

## 补丁序列

| 补丁 | 目标文件 | 内容 | 状态 |
|---|---|---|---|
| `patches/vdec/0001-meson-vdec-g12a-hevc.patch` | `vdec_platform.c` | g12a 表 VP9→HEVC + firmware 声明 | 已生成，`git apply --check` 通过 |

- 完整源码树（`codec_hevc.c` 等 24 个文件）**不进补丁**——是 ophub 上游自带的。
- 补丁**只碰 g12a 表**；sm1 表、`vdec.c`、`codec_vp9.c` 的实验残留已排除（见下）。

## 尚待锁定

以下信息仍未记录，升级新基线前建议补齐：

- 实际使用的镜像文件及 SHA-256；
- 内核配置、编译器/工具链版本；
- FFmpeg 版本、编译选项和测试片源版本；
- `g12a_hevc_mmu.bin` 固件文件的来源版本。

不要把“6.12.111-ophub”当成足够精确的源码标识：相同内核版本字符串可能对应不同补丁集。

## 更新记录格式

每次验证一个新基线时记录：

1. 上游 commit/tag 与镜像 SHA-256；
2. 补丁序列及应用结果；
3. 构建结果、模块 vermagic 和部署文件哈希；
4. H.264、HEVC 及新增格式的实测帧数、CMA 状态和重复测试结果；
5. 未通过项目、回滚方式和本次是否可作为稳定基线。

当前补丁序列尚未从本地源码快照生成。
