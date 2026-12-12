# S905L3A / G12A H.264 编码候选补丁

## 基线与范围

- 源码：`ray38080289/meson-sm1-codecs`
  @ `eb7a44464af1c7793f793698e309abe4e6ad82da`。
- 目标：ophub Linux 6.12；必须使用目标镜像实际内核版本的 headers 构建。
- 只涉及独立的 `venc-h264/amvenc_avc.ko`，不替换现有 `meson-vdec` 或 HEVC 编码器。

按顺序应用：

1. `0001-local-venc-h264-support-g12a.patch`：识别 G12A 的 DOS 节点和 CPU 类型，保留 SM1 回退。
2. `0002-local-venc-h264-linux-6-12-v4l2.patch`：适配 6.12 的 buffer metadata 和 V4L2 file handle 接口。
3. `0003-local-venc-h264-import-dma-buf-namespace.patch`：使用 6.12 modpost 可识别的 DMA-BUF namespace 导入形式。

```bash
git clone https://github.com/ray38080289/meson-sm1-codecs.git
cd meson-sm1-codecs
git checkout eb7a44464af1c7793f793698e309abe4e6ad82da
git apply /path/to/patches/venc-h264/000*.patch
make -C "/usr/src/linux-headers-$(uname -r)" M="$PWD/venc-h264" modules
```

构建前必须锁定 headers、内核源码 commit 和工具链；不能把 `6.12.111-ophub` 的模块装到
`6.12.120-ophub`，也不能只凭编译成功判断硬件编码可用。

## 当前验证状态（2026-12-11）

- 三份补丁已在干净源码副本按顺序通过 `git apply --check`，应用结果与整理后的源码一致。
- **候选源码模块已在镜像内 6.12.120 headers 下编译成功**：`amvenc_avc.ko`，vermagic
  `6.12.120-ophub`，SHA-256 `a2f8d93087549097158d03e9b8bc7ccfb9d6f0ea8816a20d4d39ad8ce3be6b58`，
  `Module.symvers` 与镜像原始值一致。
- 2026-12-11：三份补丁已在 `96703e4e4384b44016bb2769fca742de1468b320` 检查通过，
  用目标 6.12.111 镜像 headers 和 Arm GNU 15.3.Rel2 重编，模块 SHA-256 为
  `90132ef7fbfe60523ccefb9c3323abe96533e80062a2113198182385b0c86878`；编译器与原内核
  15.3.Rel1 的 build release 不同，GCC 版本号相同，不能省略此项差异。
- **新重编模块的实机验收尚未完成。** 早期 H.264 长测（含 1800 秒）和本次 U 盘首个 120 帧
  短测使用原厂商 `amvenc_avc.ko`，不能把它们的实测结果归到这三份源码补丁。
- 新候选纳入正式镜像仍需：与原模块核对依赖；在用户授权的专用测试环境中验证 120 帧、
  10 次开关流及 1800 秒实时编码。
- 原厂商二进制和固件只作本机基线对照，不冒充这三份补丁的可重建产物。
