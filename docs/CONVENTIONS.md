# 仓库结构、打包与发布约定

## 文件放哪里

| 目录 | 职责 | 注册入口 |
| --- | --- | --- |
| `pkgs/<name>/` | 软件本体，无论源码、官方二进制还是两者混合 | `pkgs/default.nix` 自动发现，`pkgs/metadata.nix` 登记元数据 |
| `nixpak/<name>/` | 复用软件本体的隔离策略、启动器与桌面入口 | `nixpak/default.nix` |
| `modules/<name>.nix` | 用户通过 `nixosModules.<name>` 导入的 NixOS 集成 | `modules/module-list.nix` |
| `flake/` | 组装以上入口，声明平台、格式化和检查 | `flake/default.nix` |

`pkgs/default.nix` 扫描 `pkgs/*/default.nix` 并合并各包返回的 `packages`、`checks` 和 `lib`；`pkgs/flake-module.nix` 再把结果暴露成 `packages`、`checks`、`overlays.default`、`lib` 和 `packageMetadata`。辅助 Nix 表达式、补丁和源数据放在所属功能旁边，不注册成顶层模块。内部移动文件不改变 `packages.<system>.*`、`nixosModules.*` 或 `lib.nixpak.*`。

## 软件包

1. 每个应用从 `pkgs/<name>/default.nix` 导出。默认使用调用方传入的 `pkgs`；如果确实需要定制包集，说明原因，闭源依赖优先用精确的 `allowUnfreePredicate`。简单包可在入口定义；需要独立调用、复用或测试时，再拆出 `package.nix` 用 `callPackage` 接入。
2. 声明确实支持的平台，不为凑数导出占位包。应用的 `meta` 至少有 `description`、`homepage`、`license`、`mainProgram` 和 `sourceProvenance`；数据产物不需要 `mainProgram`，但同样要声明 `sourceProvenance`。源码用 `fromSource`，二进制用 `binaryNativeCode`，混合来源列出全部。包文件不得声明 `meta.platforms`：`pkgs/default.nix` 只认 `pkgs/metadata.nix`，并会移除上游 builder 注入的值。
3. **源码**：选用对应生态的 Nix 构建器；固定源码和依赖，不在普通构建阶段联网。运行适用的上游测试。编译工具放 `nativeBuildInputs`，运行目标所需库放 `buildInputs`。参考 [`honk-core`](../pkgs/honk-core/package.nix) 的 Rust 构建。
4. **二进制**：用上游官方资产和固定 SHA-256，普通发布包把版本与哈希放在 `sources.json`。不同平台可以有各自的版本；不能把缺失资产的平台标为支持。标明 `meta.sourceProvenance`，用对应的 DEB、AppImage 或 DMG 工具，并检查安装后的命令、版本或 bundle。参考 [`hyprism`](../pkgs/hyprism/default.nix)。
5. **混合**：分别固定源码和预编译资产，元数据标明实际来源；校验版本匹配及安装后的关键产物。参考 [`kephal`](../pkgs/kephal/default.nix)。`dontFixup`、跳过测试或关闭应用沙盒等例外需说明原因和验证方式。

## 包格式约束

`pkgs/<name>/default.nix` 是普通 Nix 表达式，不是 flake-parts 模块。它返回一个属性集，至少含 `packages`，可选 `checks` 和 `lib`。平台受限时用 `lib.optionalAttrs` 包住整个导出：

```nix
{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
lib.optionalAttrs (builtins.elem system [ "x86_64-linux" ]) {
  packages.<name> = pkgs.callPackage ./package.nix { };
}
```

- 不支持的平台不导出占位包。`pkgs/metadata.nix` 是平台表的唯一来源，导出条件与 `meta.platforms` 都从它派生或与它校验。
- 平台适配优先级为 `x86_64-linux`、`aarch64-linux`、`aarch64-darwin`：新增或扩展包时按此顺序尽量覆盖，上游不支持的平台不声明。
- Linux 专用软件（如 `dae`、`honk-core`、`doona-web`）不得导出到 `aarch64-darwin`；只有确实支持 macOS 的包才列入 darwin。
- 默认使用传入的 `pkgs`。只有确实需要不同包集配置时才 `import inputs.nixpkgs`，并在导入处注释说明原因（如 unfree 或 broken 依赖）。
- 常量放在顶层 `let` 中。`default.nix` 只做入口和装配；需要被 `callPackage`、被其他包复用或单独构建测试时拆出 `package.nix`（参考 `flclash`）；同一包的多产物用 `<用途>.nix`（参考 `sing-box-app/linux.nix`）。
- 需要跨系统复用的函数放进返回值的 `lib`，需要附着在某个产物上的函数放进该 derivation 的 `passthru`（参考 `kephal`）。
- 版本与哈希只保留一份：通用二进制发布放 `sources.json`；自定义更新器维护它负责的文件（多数是 `default.nix`，`flclash` 是 `package.nix`，`dengshell` 是 `sources.json`）；依赖锁定的哈希放对应数据文件（`git-hashes.json`、`missing-hashes.json`、`pubspec.lock.json`）。不要在多个文件重复同一版本或哈希。
- 辅助文件与包同目录，使用描述性的 kebab-case 名称：`sources.json`、`*.patch`、`*.nix` 和更新器数据。上游补丁序列用 `0001-<description>.patch`，本地维护的补丁用短名（如 `tray.patch`）。
- 跨包共享的构建辅助放 `pkgs/lib/`（如 `mk-binary-release.nix` 统一解析二进制发布平台、资产名与哈希）；仅单个包使用的辅助仍与包同目录。
- 所有 Nix 文件保持 `nixfmt` 输出格式（RFC 166）；CI 会用 `nix fmt -- --fail-on-change` 检查。

## 包元数据

`pkgs/metadata.nix` 是本仓库的包注册元数据，取代旧的 `package.json`。每个 `pkgs/<name>/default.nix` 必须有同名条目：

- `platforms` 必填，且与 `default.nix` 实际导出平台一致；`meta.platforms` 由它统一注入。
- `updates` 必填：普通 GitHub Release 填 `{ github = "owner/repo"; assets = { ... }; }`，特殊包填 `"custom"` 并实现更新器，明确跳过填 `null`。
- `checkLauncher`、`linuxDesktop`、`relatedBuilds`、`dataOutputs`、`publicBuild` 按需填写；没有命令行入口的产物（如纯 Web UI）写 `mainProgram = false`。

`nix flake check` 中的 `package-platforms` 检查会拒绝以下漂移：目录与元数据条目不一致、某系统上的实际导出与 `platforms` 不一致。`package-provenance` 检查要求每个导出包声明非空的 `meta.sourceProvenance`，Cachix 发布据此区分源码与纯二进制产物。CI 的 `build-matrix.py` 再用同一份元数据核对构建矩阵。

`overlays.default` 直接转发 `self.packages.<system>`，不在消费者的 nixpkgs 上重新 `callPackage`：模块默认包因此与 CI 发布到 Cachix 的 derivation 一致。需要按自己的 nixpkgs 重建时，显式传入 `package`。

## 沙盒与 NixOS 模块

- **NixPak**：从 `pkgs` 或已导出的裸包复用软件本体，不重复发布源或编译。可执行入口声明 `meta.mainProgram`；所有沙盒都应继承的策略见 [沙盒模块约定](nixpak-sandbox-policy.md)。
- **NixOS 模块**：`modules/<name>.nix` 是普通 NixOS 模块，在 `modules/module-list.nix` 注册后由 `modules/flake-module.nix` 暴露为 `nixosModules.<name>`。配置项用已有命名空间和类型，默认不启用，副作用置于 `mkIf`，包默认值可覆盖，公开模块不要求消费者传 `specialArgs`。
- 上游自带 NixOS 模块时，在 `module-list.nix` 里组合 `imports = [ upstream ./<name>.nix ];`，不要让模块在 `imports` 中引用 `pkgs`、`self` 或 `config`，那会在带 overlay 的求值中递归。
- 模块的默认包来自 `pkgs.<name>`，因此使用默认包时需应用 `overlays.default`；显式传入 `package` 时不要求 overlay。
- 在 [`flake/module-checks.nix`](../flake/module-checks.nix) 为每个模块补验证用例，覆盖导入时关闭、启用默认包、覆盖包和关键集成行为；`nixos-modules` 检查会强制 `module-list.nix`、导出项和用例三者同名同数。

## 本地验证与 CI

- 用 `nix fmt` 格式化；CI 在检出副本上用 `nix fmt -- --fail-on-change` 检查格式。
- 用 `nix flake check` 运行结构检查：`package-platforms`、`nixos-modules`、格式化和运行时检查。
- 用 `nix build .#<name>` 验证改动产物；交叉平台用 `nix build .#packages.<system>.<name>`。
- 用 `python3 .github/scripts/build-matrix.py all` 校验目录、各平台导出和应用元数据。
- 普通 PR 的 `Repository checks` 汇总规范检查和构建结果。纯文档 PR 跳过构建，仍提供汇总状态。普通包目录改动只构建对应包和关联产物。共享配置、模块、锁文件或无法识别的变更会构建全量矩阵。
- `aarch64-darwin` 的每日构建由 `build macOS` 单独运行，复用同一套构建步骤并报告自己的结果。手动触发 `build` 时可用 `macos` 开关一并运行。
- HyPrism 与 OMP Studio 在构建时校验桌面入口或 ARM64 应用 bundle。有签名的 macOS bundle 还会在 macOS CI 上通过 `codesign` 校验。HyPrism 上游把签名放在 macOS xattr 中，Nix store 无法保留，因此只要求安装产物与官方 DMG 内容一致（忽略 7zz 解出的 `*:com.apple.cs.*` 流文件）。其他声明了 `checkLauncher` 的包统一检查主程序可执行，声明了 `linuxDesktop` 的包同时检查桌面入口与图标。
- FlClash 的 Helper VM 检查可用构建 workflow 的 `runtime_checks` 开关运行，覆盖 socket 权限及服务停止、重新启动。

## 自动更新

- 通用二进制更新器拒绝降级，并比较已公布的 SHA-256。同一版本重传资产也会进入候选构建。DengShell 以发布 tag 和 DEB 的 SHA-256 检测更新。
- 新增包默认必须接入自动更新：普通 GitHub Release 在 `updates` 填仓库和资产名模板，特殊流程填 `"custom"` 并在 `.github/scripts/updaters.py` 实现更新器（通用探测与哈希工具在 `update_lib.py`，`update-packages.py` 只做编排）。只有用户明确要求不自动更新时才允许 `updates = null`，且必须在 `pkgs/<name>/.no-autoupdate` 写明理由；`package_catalog.py` 会拒绝缺少该标记的 `null`。`kephal` 是本地不稳定构建，属于现有例外。
- 每个包的 `pkgs/metadata.nix` 条目登记支持平台、更新方式和可选安装验收。普通 GitHub Release 填仓库和资产名模板，特殊包使用 `"updates": "custom"` 并实现更新器，明确跳过的包填写 `"updates": null`。CI 会检查漏配和平台不一致。常规更新每天北京时间 04:23 检查，`nixpkgs` 只在周五检查；`denial` 另外每 15 分钟轮询上游 `main`，有新提交时复用同一候选构建流程，无变化时在安装 Nix 前退出。手动触发可用 `skip_nixpkgs` 跳过它，或用 `packages` 指定包名 JSON 数组。
- 先并行探测上游元数据，不下载构建资产；没变化的目标不进入更新矩阵。等待资产、待更新、探测失败和无变化的结果会写入运行摘要。探测失败的目标由更新任务再检查；`nixpkgs` 按原计划在更新阶段检查锁文件。
- 只读作业在同一个基准提交上准备补丁。发布作业逐包把补丁应用到最新的 `main`，冲突交给下一轮重新准备。从应用后的提交创建或刷新 `updates/<package>` 候选，复用开放 PR。确认候选构建通过后，为该提交登记 `main` 要求的 `Repository checks` 状态并链接构建日志，再快进发布该提交。整轮若推进了 `main`，最多再启动一次公共构建。
- DengShell 原始 DEB 由 `Archive DengShell source` 按 SHA-256 校验后归档。包优先从本仓库的哈希归档下载，未归档时使用上游固定发布 URL。也可以在 `main` 手动重跑归档。
- 需要暂停坏版本时，在 `.github/update-holds.json` 记录包名、发布标识和原因，例如 `{"hyprism":{"v4.0.0":"启动回归，等待上游修复"}}`。恢复时删除对应条目。
- 修改公开模块选项时保留兼容别名，或在同一个 PR 提供迁移说明。
- 因取消、超时或启动失败结束的候选可自动重跑一次；普通失败不自动重跑。重复失败阻止发布。
- `packages=nixpak` 在支持的 Linux 平台构建 `nixpak/` 下的封装，`nixpkgs` 更新保持全仓构建。源码构建的产物发布到公共 Cachix 缓存，`meta.sourceProvenance` 全部为二进制（如 `binaryNativeCode`）的包除外；`onekey-wallet` 涉及加密资产，必须保持源码构建。Cachix 在账户达到 5 GiB 上限时按全账户 LRU 回收，因此只推送源码构建产物的运行时闭包，不推送纯二进制包和 `nixpak` 封装，旧版本由 LRU 自动淘汰。`denial` 和 `onekey-wallet` 另外使用 `cache-nix-action` 复用 GitHub Actions 的 Nix store 缓存以加速 CI；该缓存只服务 CI，不替代 Cachix 的设备替换。超过上传大小限制时保留构建结果，并跳过该产物的缓存发布。`kephal` 仅通过 `nix build .#kephal` 本地构建，GitHub Actions 不构建或发布该包。发布规则和大小限制见 [构建 workflow](../.github/workflows/build.yml)。

| 二进制包 | x86_64-linux | aarch64-linux | aarch64-darwin |
| --- | --- | --- | --- |
| DengShell | DEB | — | — |
| HyPrism | AppImage | — | DMG |
| OMP Studio | AppImage | 上游仅提供远程运行环境 | DMG |
| Brave Origin | DEB | DEB | DMG |
| LibreOffice | DEB | DEB | — |
| LibreWolf | AppImage | AppImage | DMG |
| Meatshell | tar.gz | tar.gz | — |
| Shotori | tar.gz | tar.gz | — |

OMP Studio 的 Linux 桌面版需要 x86-64-v3（AVX2）。

HyPrism 在 NixOS 上沿用宿主的 nix-ld 和图形驱动环境。macOS 版要求 macOS 15 或更新版本。
