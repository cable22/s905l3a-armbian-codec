# 上游基线

本项目跟随：

- 镜像项目：`ophub/amlogic-s9xxx-armbian`
- 内核源码：`ophub/linux-6.12.y`
- 编码器参考源码：`ray38080289/meson-sm1-codecs`
- 当前实测目标：E900V22C / S905L3A（G12A）
- 当前补丁固定内核基线：`96703e4e4384b44016bb2769fca742de1468b320`

## 基线注意

- `release_tag` 不是内核 commit，每次构建要填完整 40 位 commit。
- `main` 会漂移，不能当作某个历史镜像的构建 commit。
- 补丁从固定基线生成，保持最小、可顺序应用。
- 固件构建时按写死的 URL 和 SHA-256 下载，不进 Git。

## 实测结果

- H.264 / HEVC 1080p60 编码：实机满帧。
- H.264 / HEVC 4K30、4K60 解码：实机满帧，需 `cma=512M`。
- VP9：没打通。
