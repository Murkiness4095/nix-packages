# Agent Git & Commit Rules

本仓库所有提交必须遵循 [Conventional Commits v1.0.0](https://www.conventionalcommits.org/zh-hans/v1.0.0/) 规范。

修改 Nix 文件前阅读 [仓库结构、打包与发布约定](./docs/CONVENTIONS.md)。软件放 `pkgs/`，应用沙盒放 `nixpak/`，NixOS 集成放 `modules/`；新增公开产物时同步注册、平台声明和对应检查。修改沙盒权限还需遵守 [沙盒模块约定](./docs/nixpak-sandbox-policy.md)。

## 工作流

1. 改动完成后，仅 `git add` 与当前任务直接相关的文件。
2. 提交前必须运行相关验证（优先 `nix flake check`，或至少执行一次 dry-build / `nix build .#<pkg>`）。
3. 提交信息必须严格符合下方格式；禁止临时提交、空提交或描述含糊的提交。
4. 不要主动 `git push`；除非用户明确要求。
5. 每次提交完成后，向用户报告提交 hash 与提交信息。

## 暂存与提交禁忌

- 不要将 `.env`、密钥明文、大体积二进制、`flake.lock` 之外自动生成的文件加入暂存区。
- 不要使用 `git add .` 全量暂存；逐文件确认。
- 不要执行 `--amend`、`reset`、`rebase -i`、`push -f`、`clean -f`、`checkout -f` 等危险操作。
- 不要创建普通提交前询问确认；但遇到可能破坏仓库的破坏性操作（如删除 secrets、回滚 flake.lock）必须告知用户。

## 提交信息格式

```text
<type>(<scope>): <description>

[可选的 body，说明改动动机与行为变更]

[可选的 footer，BREAKING CHANGE: 或 Closes/Fixes/Refs]
```

### 规则

- `type` 与 `scope` 全部小写。
- `description` 使用祈使句、小写开头、末尾不加句号，长度 ≤ 72 字符。
- 需要额外说明时写 body；body 每行 ≤ 100 字符。
- 破坏性变更在 `type(scope)!:` 加 `!`，或在 footer 中写 `BREAKING CHANGE: 说明`。
- 一次提交只做一件事；多件事拆分提交。

## Type 定义

| type       | 用途                                                         |
| ---------- | ------------------------------------------------------------ |
| `feat`     | 新增包、包功能、overlay 入口、flake outputs 等               |
| `fix`      | 修复包构建失败、运行时问题、错误配置等                       |
| `refactor` | 重构：既不新增功能也不修复 bug 的结构/命名/整理              |
| `perf`     | 性能优化、构建时间优化、资源占用降低等                       |
| `style`    | 仅格式调整、空行、注释、拼写修正（不影响行为）               |
| `docs`     | 文档、README、docs/CONVENTIONS.md、AGENTS.md、注释                |
| `test`     | 测试、验证脚本、测试数据                                     |
| `build`    | 构建系统、derivation、overlay、lock 更新、依赖版本调整       |
| `ci`       | CI/CD、GitHub Actions、自动化脚本                            |
| `chore`    | 仓库维护、git 配置、不影响主代码的杂项                       |

## Scope 定义

| scope            | 对应路径/内容                                              |
| ---------------- | ---------------------------------------------------------- |
| `repo`           | 仓库级配置、git、AGENTS.md、README、docs/CONVENTIONS.md 等      |
| `flakes`         | `flake.nix`、`flake.lock`、inputs、outputs 结构            |
| `packages`       | `pkgs/` 下的自定义包                                     |
| `packages/<name>` | 单个包，如 `packages/foo`                                |
| `nixpak`         | `nixpak/` 下的应用沙盒和公共隔离策略                       |
| `modules`        | `modules/` 下的 NixOS 集成                                |
| `overlay`        | overlay 定义                                              |
| `docs`           | 文档、README、说明文件                                     |

使用最具体的 scope；若改动跨多个 scope，可省略 scope 或用 `*`（不推荐，应拆分提交）。

## 提交示例

```text
feat(packages/foo): add foo 1.2.3

fix(packages/bar): correct buildInputs for darwin

refactor(packages): split shared helper into lib/

build(flakes): update nixpkgs to 24.11

chore(repo): add initial .gitignore

docs(conventions): clarify maintainer list policy

feat(overlay): expose packages via overlays.default
```

## 提交报告

每次提交后向用户简要说明：

```text
已提交：<hash> <type>(<scope>): <description>
```
------------------------------------------------------------------------------------------------------------
仅源码打包上传缓存到"https://nix-packages.cachix.org"
源码打包的软件不要在本地进行构建，仅测试能否正常build，所有构建走github ci
------------------------------------------------------------------------------------------------------------
已有 PR 正在做：去 PR 里补充需求，不另开重复 issue。
已有实现完整覆盖：不提 issue。
PR 只覆盖一部分：在 issue 里链接 PR，并明确剩余需求。
确认没有相关工作后，才新建 issue。

提 issue 前，还要遵守目标仓库自己的提交流程：
- 先检查目标仓库的 issue template、`CONTRIBUTING.md` 等说明，以及近期同类 issue。存在匹配模板时，优先通过该模板提交；CLI/API 无法使用模板时，按原字段顺序、标题格式、必填选项和默认标签逐项填写，不自行增删字段或改变结构。
- 没有模板时，按仓库文档和近期同类 issue 的格式填写；若也没有明确惯例，再使用简洁的通用格式。
- 语言按仓库明确要求执行；没有明确要求时，参考近期同类 issue 的语言。用户明确指定语言时，遵从用户要求，同时保留模板字段和结构。
- 用自然、直接、简洁的措辞描述问题，避免“作者认为”“作者回复”等疏远或代写口吻；需要指明维护者时，使用已核实的 GitHub 用户名（如 `Viking602`）。
- 将可复现事实、推测和期望结果分开写；不要把推测写成结论，也不要替维护者决定根因或指定实现方案。只有用户明确要求提出实现建议，或目标仓库模板要求填写时，才提供建议，并标明它是建议而非事实。
- 标题和正文聚焦一个用户问题及其影响；删除客套、重复背景、情绪化措辞和与复现或验收无关的技术细节。保留足以复现问题的版本、环境、配置和步骤。
- 只填写已知事实。不得替用户编造是否试用、是否愿意维护等信息；模板必填项无法确认时，先向用户确认。
- 正文只列与需求有直接关系或可能被当作重复的既有 issue/PR；仅关键词重合、但没有功能或行为重叠的条目不列入正文。没有实质相关项时，省略“相关 issue/PR”小节；查重过程仍须完整执行。
- 每次新增或编辑 issue 后，检查标题、正文和验收标准的术语一致性；若替换了称呼，全文搜索旧词并清除残留。
- 每个 issue 聚焦一个核心用户问题和主要结果；正文只保留有助于复现、界定范围或验收的事实。
- 提交后核对实际标题、正文、标签、状态和链接。CLI/API 无法应用模板或权限不足导致字段、标签缺失时，说明具体缺项和原因，不声称提交完全符合模板。
