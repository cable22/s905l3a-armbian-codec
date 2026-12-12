# 补丁序列

补丁按主题分子目录维护，每个补丁只做一类改动。适用基线和验证结果记录在各子目录的
`README.md` 与顶层 `UPSTREAM.md`。

| 子目录 | 内容 | 基线 |
|---|---|---|
| `vdec/` | G12A HEVC 注册、本机 VP9 撤除，以及 drain/poll/resume 解码稳定性修复 | ophub/linux-6.12.y @ `96703e4e4384b44016bb2769fca742de1468b320` |
| `venc-hevc/` | G12A HEVC 编码候选：平台/LIC2 适配、6.12 V4L2 API、DMA-BUF namespace | ray38080289/meson-sm1-codecs @ `eb7a4446` |
| `venc-h264/` | G12A H.264 编码候选：平台适配、6.12 V4L2 API、DMA-BUF namespace | ray38080289/meson-sm1-codecs @ `eb7a4446` |
| `venc-integ/` | 三张最小 Kbuild 挂载补丁：H.264/HEVC 编码器入口与目录内 `Kconfig`/`Makefile` | ophub/linux-6.12.y @ `96703e4e4384b44016bb2769fca742de1468b320` |

`SHA256SUMS` 固定上述全部源码补丁，含 `venc-integ/` 三张 Kbuild 挂载补丁。
`patches/venc-integ/` 的三张补丁提供树内挂载骨架（H.264/HEVC 入口与目录内 `Kconfig`/`Makefile`），
已在 ophub 固定 commit 上验证可顺序干净应用；编码器源码仍由 `venc-h264/`、`venc-hevc/` 提供。
`update-patch.sh` 与 `build-codec-image.sh` 已纳入该组补丁：前者做 apply check，后者在固定 commit
的源码树上应用 Kbuild 骨架，模块仍按已验证的 out-of-tree 路径编译。`artifacts/box-vdec/vendor/` 保存原有 H.264 厂商二进制、
固件、加载配置及 `SHA256SUMS`，只作基线对照；`patches/venc-h264/` 是独立源码候选，已在当前
`6.12.111` headers 下重编，实机帧数另行列出，两类产物不能混称。镜像集成按
`docs/box-codec/制作可刷镜像.md` 执行。

## 生成原则

- 先锁定确切源码基线（见 `UPSTREAM.md`），再生成针对该基线的最小 unified diff。
- 一个补丁只做一类改动；不要把未经验证的上游源码快照当作补丁发布。
- 文件名前缀表示口径：`000N-media-...` 是上游口径，`000N-local-...` 只服务本机，
  跟随上游更新时**两个都要能干净打上**。
- 补丁用于本地跟随 ophub 更新，不向上游发合并请求。
- `artifacts/box-vdec/` 里的 C 文件是**改后源码快照**（含实验残留），不是补丁，
  仅作复盘参考，不作为应用来源。

## 跟随 ophub 发布更新

```bash
# 在临时目录检查全部解码和编码补丁，不部署、不连接盒子。
./tools/box-vdec/update-patch.sh 6.12.y <完整内核commit>

# 选择最新 trixie server 镜像，重提 headers、重编三模块并打包。
./tools/box-vdec/build-codec-image.sh --kernel-commit <完整内核commit>

# 固定 release、镜像和编译器版本时使用显式参数，避免上游漂移。
./tools/box-vdec/build-codec-image.sh \
  --release-tag Armbian_trixie_arm64_server_2026.12 \
  --base <官方镜像.img.gz> --base-sha256 <已核对的镜像SHA-256> \
  --kernel-commit <完整内核commit> --toolchain-release 15.3.rel2
```

统一入口只从 GitHub 公开页面选择发布，不需要 API token；它会核对工具链、从**实际镜像**提取
headers 和启动配置、重新应用补丁，再调用 `build-flashable-image.sh` 做完整镜像回读。
`--kernel-commit` 必须固定为完整 40 位提交，不能拿 `main` 冒充目标镜像的构建提交；选择依据和证据
边界写入 `UPSTREAM.md`。同名但后续重打包的内核 deb 不能替代镜像内 headers。

换工具链版本用 `--toolchain-release`，已有工具链用 `--toolchain`。原编译器不匹配时默认失败，
只有明确传入 `--allow-compiler-mismatch` 才允许继续，且会在清单记录。补丁冲突、模块编译或
vermagic 不符都会中止，不能静默跳过某个编码器。`--no-encoder` 只属于显式解码专用调试构建，
不是双编码交付物。任何新镜像都不自动刷机，仍须按实际编码帧数重新验收。

详细补丁意图见各子目录 README，镜像与校验说明见 `docs/box-codec/制作可刷镜像.md`。
