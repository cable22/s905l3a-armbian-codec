# 手动跟进 ophub 与候选固件发布

## 结论

手动追新 ophub 是可行的，采用**人工闸门**而不是全自动发布 stable：

1. `track-ophub-release`：手动触发检查 ophub 是否发布新 trixie server 镜像；发现新 tag 就开 issue 并把 tag 写入状态文件。
2. `build-candidate`：由人工 `workflow_dispatch` 触发，必须传完整 40 位内核 commit 和 release tag；构建静态校验通过后上传 Actions artifact（候选镜像），不自动发 Release、不自动标 stable。
3. 实机验收仍由人在盒子/专用测试环境完成；只有帧数、软解、CMA 全部复现通过后才更新能力矩阵或发布稳定版本。

这样符合项目的“候选基线先验证，可复现后再更新稳定状态”边界；也避免上游一变就自动把未验证固件推给用户。

## 工作流说明

### 1. `.github/workflows/verify-patches.yml`

每次 push/PR：

- `sha256sum -c patches/SHA256SUMS`
- `update-patch.sh 6.12.y 96703e4e4384b44016bb2769fca742de1468b320`
- 所有脚本 `bash -n`

这是基础门禁。

### 2. `.github/workflows/track-ophub-release.yml`

手动触发 Run workflow 时：

- 运行 `tools/box-vdec/check-ophub-release.sh`
- 从 ophub releases 页面找最新 `Armbian_trixie_arm64_server_*`
- 选出唯一的 `amlogic_s905l3a_trixie_6.12.*_server_*.img.gz`
- 若 tag 变化：
  - 开 issue（`ophub-tracking` 标签）
  - 更新 `.github/ophub-last-release.txt`

它不下载镜像、不编译、不改补丁。

API 限流处理：

- 本 workflow 不调用 GitHub API 查询 release；`check-ophub-release.sh` 读取 ophub 的 GitHub 发布网页和 expanded assets 页面，不消耗 API 额度。
- 创建/复用 tracking issue 使用 `actions/github-script@v7` 并显式传入 `secrets.GITHUB_TOKEN`，这是 GitHub Actions 自动提供的认证 token；每次运行单独获得 token，不会按未认证 IP 的 60 次/小时额度计数。
- workflow 是手动触发，不会每天自动消耗额度。

### 3. `.github/workflows/build-candidate.yml`

手动触发，输入：

```text
kernel_commit: ophub/linux-6.12.y 的完整 40 位 commit
release_tag:   ophub release tag，例如 Armbian_trixie_arm64_server_2026.12
```

步骤：

- 校验输入格式
- 校验补丁 SHA256 与固定/指定 commit 的 apply check
- 通过 `fetch-firmware.sh` 下载并校验第三方固件（不在 Git 内）
- 调 `build-codec-image.sh` 构建可刷镜像
- `sha256sum -c` + `gzip -t`
- 上传 `.img.gz`、`.sha256`、`.manifest.txt` 为 Actions artifact（30 天）
- 上传构建日志（14 天）

## 必需配置：固件 URL

`fetch-firmware.sh` 需要三个 GitHub Actions variables（仓库 Settings → Secrets and variables → Actions → Variables）：

```text
AVC_FIRMWARE_URL   ga_h264_enc_cabac.bin 的可信下载 URL
HEVC_FIRMWARE_URL  monet.bin 的可信下载 URL
HEVC_LICENSE_URL   monet-LICENSE.txt 的可信下载 URL
```

脚本会校验：

```text
ga_h264_enc_cabac.bin SHA-256 b93018e4e3d04fd9e69eeaaf4a12f868d2c9d1a51a9b8a8b3b409e387d36fe8b
monet.bin            SHA-256 d1adb38a81e6331208317a069e0682f5b0d0510fe5fbc6882519e185bf07aedd
```

任一 URL 缺失或哈希不符，构建会中止。不要把固件直接提交到 Git；第三方固件版权和许可证不属于本项目。

## 内核 commit 的选择（重要）

镜像 release tag 不等于内核 git commit。`workflow_dispatch` 的 `kernel_commit` 必须由维护者从 ophub 镜像内 `/etc/armbian-release`、构建日志或 ophub kernel 标签中确认后填写。不能用 `main` 代替；不能用相近版本号推断。

若补丁在指定 commit 上不能干净应用，workflow 会失败。这时应：

1. 阅读 `patch-check.log`
2. 为新的上游基线生成最小适配补丁
3. 更新 `patches/SHA256SUMS`
4. 本地复测后再触发构建

## 发布固件（建议人工步骤）

CI 只上传 artifact，不自动发 Release。人工确认发布时：

1. 从 Actions artifact 下载候选 `.img.gz`、`.sha256`、`.manifest.txt`
2. 在专用测试盒刷入并实机跑：
   - H.264/H.265 1080p30/1080p60 编码帧数与软解
   - H.264/HEVC 4K30/4K60 硬解帧数（需 `cma=512M`）
   - 模块开机自动加载、CMA 正常、无 dmesg 错误
3. 通过后创建 GitHub Release：
   - tag 例如 `firmware-6.12.120-candidate1`
   - 上传 `.img.gz`、`.sha256`、`.manifest.txt`
   - Release notes 写清适用机型、基线 commit、模块哈希、CMA 要求、回滚方式、未测项
4. 更新 README 能力矩阵与稳定状态

## 手动追新与失败修复（当前采用）

当前不启用每日定时构建。你想追新时，手动做三步：

1. GitHub Actions → `track-ophub-release` → Run workflow  
   它会显示最新 ophub tag、S905L3A 镜像资产 URL，以及相对上次记录是否变化；有新 tag 会开 issue。
2. 在新版镜像里锁定完整 40 位内核 commit，然后本地先跑：
   ```bash
   ./tools/box-vdec/update-patch.sh 6.12.y <完整commit>
   ```
   这一步失败就是“可修复点”：读输出中的 patch 名和冲突位置，改最小补丁，更新 `patches/SHA256SUMS`。
3. Actions → `build-candidate` → Run workflow，填 `release_tag` 和 `kernel_commit`。成功后下载 artifact 做实机验收，再人工发 Release。

失败修复流程：

- **补丁 apply 失败**：看 Actions 日志 `patch-check.log`，只改对应补丁，不要提交整份上游源码；改完先本地 `update-patch.sh` 通过，再重跑构建。
- **固件 URL/哈希失败**：检查 GitHub Actions variables，URL 必须指向原始 `ga_h264_enc_cabac.bin` / `monet.bin` / `monet-LICENSE.txt`；哈希不符不要绕过。
- **编译失败**：看 `.build.log`，优先确认新 headers 的 V4L2 API、Kconfig、DMA-BUF namespace；编译器不匹配要显式确认，不要静默跳过。
- **实机失败**：保留候选 artifact，但不要发 stable；按实际帧数记录失败点，回到补丁或配置修复。

## 当前边界

- workflow 只构建外挂模块版可刷镜像；把驱动编进 zImage 的内建版仍需额外完整内核构建流程。
- 不自动刷机、不自动连接盒子、不使用全局 `pkill`。
- 官方 ophub 镜像大文件不进 Git；Actions artifact 有 30 天保留期，长期发布请转 Release 或外部存储。
- 若未来上游 DTB/机型支持变化，要重新确认 `meson-g12a-s905l3a-e900v22c.dtb` 与 CM311A-YST/E900V22C 的兼容性，不能假设永远一样。
