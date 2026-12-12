# 首次发布到 GitHub：操作指南

仓库名：`s905l3a-armbian-codec`

这是一份面向“第一次发布开源项目”的操作清单。当前已经完成本地准备：脱敏内网 IP、添加 LICENSE、整理文档/补丁/脚本。创建远端仓库和推送属于外部动作，需在 GitHub 登录并确认后执行。

## 已完成的本地准备

- `.gitignore` 已排除 `artifacts/`、`scratch/`、`.ko`、`.img/.img.gz/.img.xz`，不会把 6.7G artifacts、23G scratch 或安卓镜像带进 Git。
- 公开候选文件预览：只有文档、补丁、脚本，无大于 1MB 文件。
- `docs/`、`patches/`、`tools/` 已扫描：没有硬编码口令；内网 IP 已替换为 `<测试机 IP>`。
- 已添加 `LICENSE`（GPL-2.0），与 Linux 内核补丁口径一致。
- 第三方固件/厂商二进制不在仓库内；仓库只发布补丁、脚本和实测记录。

## 你需要在浏览器/本机做的事

### 1. 登录 GitHub CLI

```bash
gh auth login
```

按提示选择：

```text
GitHub.com
HTTPS
Login with a web browser
```

浏览器会出现一次性验证码，照着输入即可。完成后验证：

```bash
gh auth status
```

### 2. 设置 Git 提交身份

```bash
git config --global user.name "你的GitHub用户名"
git config --global user.email "你的GitHub邮箱"
```

如果不想全局设置，也可只在当前仓库设置（去掉 `--global`）。

### 3. 创建 GitHub 仓库

登录后可让我执行，或你自己在 GitHub 网页右上角 `New repository` 创建：

```text
Repository name: s905l3a-armbian-codec
Description: S905L3A / G12A Armbian codec patches, build scripts and verification records
Public
不要勾选 Add a README / .gitignore / license（本地已经有）
```

网页创建的仓库 URL 通常是：

```text
https://github.com/<你的用户名>/s905l3a-armbian-codec
```

把 `<你的用户名>` 换成你的实际用户名。

### 4. 本地整理 commit

我会在你确认后按下面分组提交：

```bash
git add docs/ && git commit -m "docs: record S905L3A codec verification"
git add patches/ && git commit -m "patches: add minimal vdec and encoder series"
git add tools/ && git commit -m "tools: add codec build and verification scripts"
git add README.md UPSTREAM.md LICENSE && git commit -m "docs: project overview and upstream baseline"
```

提交前会跑：

```bash
(cd patches && sha256sum -c SHA256SUMS)
bash -n tools/box-vdec/*.sh tools/box-hevc/*.sh
```

### 5. 推送

```bash
git remote add origin https://github.com/<你的用户名>/s905l3a-armbian-codec.git
git branch -M main
git push -u origin main
```

如果你配置了 GitHub CLI 的 HTTPS 凭据，`gh auth login` 后 push 通常免密。

### 6. 可选：加 CI

建议增加一个 GitHub Actions，让每次 push 自动检查补丁哈希和可应用性：

```text
.github/workflows/verify-patches.yml
```

内容我可以帮你写好，CI 会跑：

```bash
cd patches && sha256sum -c SHA256SUMS
./tools/box-vdec/update-patch.sh 6.12.y 96703e4e4384b44016bb2769fca742de1468b320
```

### 7. 可选：Release 放二进制

不要把 `.ko`、`.img.gz`、`monet.bin` 放进 Git。若要分发：

- GitHub Release 上传候选镜像和 `.sha256`、`.manifest.txt`
- Release 说明写清楚：固件来源、适用机型、CMA 要求、未刷 eMMC、回滚方法
- `monet.bin` 等第三方固件单独列出来源和许可证，不要声明为自己所有

## 推荐 README 首屏文字

```text
S905L3A / G12A Armbian codec patches, build scripts and verification records.

本项目是 E900V22C / CM311A-YST 等 S905L3A 盒子在 ophub Armbian 上的
下游编解码适配层，只维护补丁、构建脚本和实测记录，不包含厂商固件或二进制编码器。

已实测：
- H.264/H.265 1080p30/1080p60 编码
- H.264/HEVC 4K30/4K60 硬解（需 cma=512M）
- HEVC stop/flush 竞态修复
VP9 未打通，不标为支持。
```

### 8. 手动跟进 ophub / 发布候选固件

如果你想让仓库跟进 ophub 新版本，见[手动跟进 ophub 与发布固件](docs/box-codec/自动跟进ophub与发布固件.md)。当前设计是“人工闸门”：

- `verify-patches.yml`：push/PR 检查补丁哈希、apply baseline、脚本语法
- `track-ophub-release.yml`：手动触发检查 ophub 新 release，发现后开 issue
- `build-candidate.yml`：人工传完整内核 commit 后构建候选镜像并上传 artifact，**不自动发 stable Release**

发布固件前必须在专用测试盒按实际帧数复测；不要把第三方固件或厂商二进制提交到 Git。

## 授权边界

- 本仓库自身：`LICENSE`（GPL-2.0）。
- Linux 内核补丁：沿用 Linux GPL-2.0 口径。
- 第三方固件（如 Chips&Media `monet.bin`）：不在仓库内，版权归原作者，按原许可证使用。
- 厂商二进制模块（如原厂 `amvenc_avc`）：不在仓库内，不声明拥有版权。
