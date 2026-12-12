# S905L3A / G12A HEVC 编码候选补丁

## 基线与范围

- 源码：`ray38080289/meson-sm1-codecs`
  @ `eb7a44464af1c7793f793698e309abe4e6ad82da`。
- 目标：`6.12.111-ophub`，从目标 Armbian 镜像提取的精确 headers 构建。
- 只涉及独立的 `venc-hevc/amvenc_hevc.ko`，不替换现有 `meson-vdec` 或 H.264 编码器。

按顺序应用：

1. `0001-local-venc-hevc-support-g12a.patch`：真实 G12A 识别、厂商 MMIO LIC2 只读检查、
   G12A 时钟/DOS 节点，以及编码器注册和映射失败时的资源回收。
2. `0002-local-venc-hevc-linux-6-12-v4l2.patch`：适配 6.12 的 V4L2 file handle、
   buffer metadata 接口，并在 `open` 时显式设置 `file->private_data`。
3. `0003-local-venc-hevc-import-dma-buf-namespace.patch`：修正 `MODULE_IMPORT_NS` 参数，
   使 DMA-BUF namespace 能被 6.12 modpost 识别。
4. `0004-local-venc-hevc-log-product-code.patch`：首次固件启动前记录 Wave420L 产品号，
   便于核对硬件身份；不会把模块注册成功当作编码成功。

```bash
git clone https://github.com/ray38080289/meson-sm1-codecs.git
cd meson-sm1-codecs
git checkout eb7a44464af1c7793f793698e309abe4e6ad82da
git apply /path/to/patches/venc-hevc/000*.patch
make -C /usr/src/linux-headers-6.12.111-ophub M="$PWD/venc-hevc" modules
```

## 实机验证工具

候选模块必须由维护者在用户明确授权后加载；测试工具不会自动装卸模块，也不会强制结束其他
FFmpeg 进程。工具与盒子上的模块放在同一目录：

```bash
./hevc-encode-test.sh /root/hevc-result-120
./hevc-stability-test.sh /root/hevc-soak-1800 1800 0
./hevc-stability-test.sh /root/hevc-cycles-10 0 10
```

第一个工具要求 120 帧 1080p30 输入产生 120 个 HEVC Main 包，并完整软解 120 帧。第二个工具
分别支持实时秒数和开关流次数，默认 `1800 10`，传 0 可单独运行另一阶段；实时阶段要求
秒数 × 30 的输入帧、编码包和完整软解帧。为避免新文件页缓存干扰 CMA 读数，稳定性工具在专用
测试环境先 `sync` 再写 `/proc/sys/vm/drop_caches`，保留逐轮原始值，允许最多 4096 kB 波动。
1800 秒实时编码之外还有 ffprobe 和 FFmpeg 两路完整软解，整体验证会远超 30 分钟；外层 SSH
或任务超时要留足时间，不能照搬本次已证明不足的 5100 秒上限。长测日志需按实际帧数单独核对，
详见 `docs/box-codec/H265硬编-可行性调查.md` §6.2。

当前稳定性脚本还通过 FFmpeg `-progress` 分别核对编码和第二次软解的实际帧数，不再只看退出码；
ffprobe 阶段也有超时，阶段结果会写入 `status.txt`。此版工具已通过 1 秒、30 帧实机冒烟，
此前的 1800 秒长测结果按 §6.2 的独立日志证据验收。

## 已验证与未验证

- 2026-12-03：在 x86_64 主机用 Debian GCC 14.2 交叉编译通过；modpost 无未解析符号或
  namespace 错误。模块为 AArch64，vermagic 为 `6.12.111-ophub SMP preempt mod_unload aarch64`。
- 内核原编译器是 Arm GNU 15.3.1，交叉编译器版本不完全一致；构建日志中的相关警告不能省略。
- headers 包中的 ARM64 主机工具不能在 x86_64 上直接执行；本次在提取的 headers 副本内
  重建了 `fixdep`、`mk_elfconfig` 和 `modpost`，没有改写盒子上的 headers。
- 2026-12-03：`<测试机 IP>`（E900V22C / G12A，非原记录 CM311A-YST）的厂商 MMIO
  `0xff630038` LIC2 为 `0x00008267`，bit 12 = 0。首次候选因缺少 `file->private_data`
  在关闭句柄时 Oops；0002 修复后枚举和开关正常，产品号为 `0x4201`。已完成两轮各 120 帧
  及 1080p30 连续 1801 秒、54000 帧编码，两次完整软解均为 54000 帧；10 次开关流正常，
  CMA 无持续下降，重启重载后码流哈希一致。**E900V22C 候选已实机验证，尚未自动部署。**
- 厂商 `codecio_read_efusebus()` 使用 `readl(0xff630000 + (0xe << 2))`。候选模块使用同一
  MMIO 路径；映射失败或 bit 12 置位时拒绝初始化，不写 efuse。
- nvmem `0x38` 在本机读到全零，与 MMIO LIC2 不同，不能拿它代替许可检查。
- 固件 `monet.bin` 及其许可证分开交付，不能并入 GPL 内核源码。

首次上电、模块装卸和编码测试只能在用户确认的专用候选环境中进行，并先准备串口或
netconsole；不得直接覆盖现有稳定系统。验收标准见 `docs/box-codec/H265硬编-可行性调查.md`。
