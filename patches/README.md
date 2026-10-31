# 补丁序列

补丁按主题分子目录维护，每个补丁只做一类改动。适用基线和验证结果记录在各子目录的
`README.md` 与顶层 `UPSTREAM.md`。

| 子目录 | 内容 | 基线 |
|---|---|---|
| `vdec/` | G12A 平台表注册 HEVC 硬解（0001 追加 HEVC，0002 本地移除 VP9） | ophub/linux-6.12.y @ `04f592a31` |

## 生成原则

- 先锁定确切源码基线（见 `UPSTREAM.md`），再生成针对该基线的最小 unified diff。
- 一个补丁只做一类改动；不要把未经验证的上游源码快照当作补丁发布。
- 文件名前缀表示口径：`000N-media-...` 是上游口径，`000N-local-...` 只服务本机，
  跟随上游更新时**两个都要能干净打上**。
- 补丁用于本地跟随 ophub 更新，不向上游发合并请求。
- `artifacts/box-vdec/` 里的 C 文件是**改后源码快照**（含实验残留），不是补丁，
  仅作复盘参考，不作为应用来源。

## 跟随上游更新

```bash
# 试探补丁能否打上新基线（拉新文件 + git apply --check，不碰盒子、不改正式文件）
./tools/box-vdec/update-patch.sh            # 默认 6.12.y / main
./tools/box-vdec/update-patch.sh 6.18.y main  # 指定分支
```

详细操作流程见 `vdec/README.md`。
