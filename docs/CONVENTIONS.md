# 打包和发布约定

- 每个包放在 `pkgs/<name>/default.nix`，在 `pkgs/default.nix` 注册，并提供 `packages.<system>.<name>`。
- 优先覆盖 `aarch64-darwin`、`aarch64-linux` 和 `x86_64-linux`。二进制包按上游实际发布的平台导出，并在 `meta.platforms` 中列出。
- 使用官方发布资产和固定 SHA-256。二进制包的 `meta` 应注明主页、许可证、主程序和二进制来源。
- 新增具有稳定发布源的软件包时，在 `.github/scripts/update-packages.py` 和 `.github/workflows/update.yml` 注册自动更新。常规更新每天北京时间 04:23 触发。nixpkgs 只在周五的定时任务中检查，手动触发时可用 `skip_nixpkgs` 跳过它，或用 `packages` 指定包名的 JSON 数组。同一轮按包串行验证和发布，每项从当时最新的 `main` 开始，候选通过 CI 后才发布。PR 上的 `package-update/candidate-build` 汇总状态链接到候选构建日志。
- 机器人 PR 只运行显式触发的候选构建；更新轮次结束后，如果 `main` 已推进，最多触发一次公共构建。普通 PR 保留自动构建，纯文档修改跳过全仓构建。
- 新增更新目标时，在 `.github/scripts/build-matrix.py` 声明候选必须构建的平台。候选缺少预期输出时，构建计划失败，不允许空跑通过。因取消、超时或启动失败结束的候选可自动重跑一次；普通构建失败不自动重跑。
- 常规二进制包将版本和哈希保存在包目录的 `sources.json`；更新器等所有预期资产到齐再写入。
- NixPak 源码更新只在两种 Linux 架构构建 `pkgs/nixpak/` 下的封装。nixpkgs 更新继续构建全仓。
- `updates/<package>` 是自动更新的固定候选分支。每个包复用同一个开放 PR，基线或更新内容变化后重新构建。仓库启用 PR 合并后删除分支。自动更新通过快进发布时，工作流会等 GitHub 确认 PR 已合并，再清理提交仍与构建结果一致的分支。固定分支首次启动构建后，会关闭同包旧的带哈希后缀的机器人 PR，并清理提交未变化的分支。
- Droidloom 的 PipeWire 集成测试失败时，CI 会重试构建一次。重复失败仍会阻止更新发布。
- Droidloom 和 Droidloom GApps 专项构建只使用 Linux runner，且不发布到 Cachix。Denial 和 OneKey Wallet 的机器人候选可在对应平台构建成功后发布到现有 Cachix，供合并后的构建复用。缓存发布名单及大小限制以 `.github/workflows/build.yml` 为准。

| 二进制包 | x86_64-linux | aarch64-linux | aarch64-darwin |
| --- | --- | --- | --- |
| OMP Studio | AppImage | 上游仅提供远程运行环境 | DMG |
| Brave Origin | DEB | DEB | DMG |

OMP Studio 的 Linux 桌面版需要 x86-64-v3（AVX2）。
