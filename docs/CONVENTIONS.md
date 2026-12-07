# 仓库结构、打包与发布约定

## 文件放哪里

| 目录 | 职责 | 注册入口 |
| --- | --- | --- |
| `pkgs/<name>/` | 软件本体，无论源码、官方二进制还是两者混合 | `pkgs/default.nix` |
| `nixpak/<name>/` | 复用软件本体的隔离策略、启动器与桌面入口 | `nixpak/default.nix` |
| `modules/<name>.nix` | 用户通过 `nixosModules.<name>` 导入的 NixOS 集成 | `modules/default.nix` |
| `flake/` | 组装以上入口，声明平台、格式化和检查 | `flake/default.nix` |

`pkgs/` 通过各包目录的 `package.json` 导入包。模块和应用沙盒保留显式导入。辅助 Nix 表达式、补丁和源数据放在所属功能旁边，不注册成顶层模块。内部移动文件不改变 `packages.<system>.*`、`nixosModules.*` 或 `lib.nixpak.*`。

## 软件包

1. 每个应用从 `pkgs/<name>/default.nix` 通过 `perSystem.packages.<name>` 导出。默认用 `perSystem.pkgs`；如果确实需要定制包集，说明原因，闭源依赖优先用精确的 `allowUnfreePredicate`。简单包可在入口定义；需要独立调用、复用或测试时，再拆出 `package.nix` 用 `callPackage` 接入。
2. 声明确实支持的平台，不为凑数导出占位包。应用的 `meta` 至少有 `description`、`homepage`、`license`、`mainProgram`、`platforms`；数据产物不需要 `mainProgram`。在 `.github/scripts/build-matrix.py` 声明同一组预期目标，CI 会对照实际输出。
3. **源码**：选用对应生态的 Nix 构建器；固定源码和依赖，不在普通构建阶段联网。运行适用的上游测试。编译工具放 `nativeBuildInputs`，运行目标所需库放 `buildInputs`。参考 [`droidloom`](../pkgs/droidloom/default.nix) 的 Rust 构建。
4. **二进制**：用上游官方资产和固定 SHA-256，普通发布包把版本与哈希放在 `sources.json`。不同平台可以有各自的版本；不能把缺失资产的平台标为支持。标明 `meta.sourceProvenance`，用对应的 DEB、AppImage 或 DMG 工具，并检查安装后的命令、版本或 bundle。参考 [`omp-studio`](../pkgs/omp-studio/default.nix)。
5. **混合**：分别固定源码和预编译资产，元数据标明实际来源；校验版本匹配及安装后的关键产物。参考 [`denial`](../pkgs/denial/default.nix)。`dontFixup`、跳过测试或关闭应用沙盒等例外需说明原因和验证方式。

## 包格式约束

`pkgs/<name>/default.nix` 统一是 flake-parts 模块，只通过 `perSystem.packages` 导出；不要在顶层直接返回 `packages`，也不要另建注册表。需要限制平台时使用下面的形状：

```nix
{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      supported = [ "x86_64-linux" ];
    in
    lib.mkIf (builtins.elem system supported) {
      packages.<name> = pkgs.callPackage ./package.nix { };
    };
}
```

- `lib.mkIf` 包住整个 `packages` 属性集，而不是只包住其中的 derivation；不支持的平台不导出占位包。条件需要的平台表放在 `perSystem` 的 `let` 中，避免条件和导出平台各写一份。
- 默认使用模块传入的 `pkgs`。只有确实需要不同包集配置时才 `import inputs.nixpkgs`，并在导入处注释说明原因（如 unfree 或 broken 依赖）。
- 常量放在 `perSystem` 的 `let` 中。顶层 `let` 只在值同时供 `perSystem` 之外的输出使用时保留；`droidloom` 因同时导出库函数和数据产物是当前唯一例外。
- 版本与哈希只保留一份：通用二进制发布放 `sources.json`；自定义更新器维护它负责的文件（多数是 `default.nix`，`flclash` 是 `package.nix`，`dengshell` 是 `sources.json`）；依赖锁定的哈希放对应数据文件（`git-hashes.json`、`missing-hashes.json`、`pubspec.lock.json`）。不要在多个文件重复同一版本或哈希。
- `default.nix` 只做模块入口和装配。需要被 `callPackage`、被其他包复用或单独构建测试时拆出 `package.nix`（参考 `flclash`）；同一包的多产物用 `<用途>.nix`（参考 `droidloom/gapps.nix`）。
- 辅助文件与包同目录，使用描述性的 kebab-case 名称：`sources.json`、`package.json`、`*.patch`、`*.nix` 和更新器数据。上游补丁序列用 `0001-<description>.patch`，本地维护的补丁用短名（如 `tray.patch`）。
- `package.json` 是本仓库的包注册元数据，不是 npm manifest。`platforms` 和 `updates` 必填；`checkLauncher`、`linuxDesktop`、`relatedBuilds`、`dataOutputs`、`publicBuild` 按需填写。`meta.platforms` 必须与 `platforms` 完全一致；`updates` 为 `null` 表示明确跳过自动更新，不再放 `.no-autoupdate` 标记文件。
- 所有 Nix 文件保持 `nixfmt` 输出格式（RFC 166）；CI 会用 `nix fmt -- --fail-on-change` 检查。

## 沙盒与 NixOS 模块

- **NixPak**：从 `pkgs` 或已导出的裸包复用软件本体，不重复发布源或编译。可执行入口声明 `meta.mainProgram`；公共配置仅放所有沙盒都应继承的策略。具体权限见 [沙盒模块约定](nixpak-sandbox-policy.md)。
- **NixOS 模块**：配置项用已有命名空间和类型，默认不启用，副作用置于 `mkIf`，包默认值可覆盖，公开模块不要求消费者传 `specialArgs`。在 [`flake/module-checks.nix`](../flake/module-checks.nix) 补验证用例，覆盖导入时关闭、启用默认包和覆盖包；关键服务或权限行为另做运行验证。

## 本地验证与 CI

- 用 `nix fmt` 格式化；CI 在检出副本上用 `nix fmt -- --fail-on-change` 检查格式。用 `nix build .#checks.x86_64-linux.nixos-modules` 检查 NixOS 模块；该检查只求值，不启动虚拟机。
- 用 `python3 .github/scripts/build-matrix.py all` 校验目录、各平台导出和应用元数据，再用 `nix build .#<name>` 验证改动产物。
- `Repository checks` 汇总规范检查和构建结果。纯文档 PR 跳过构建，仍提供汇总状态。普通包目录改动只构建对应包和关联产物。共享配置、模块、锁文件或无法识别的变更会构建全量矩阵。

- HyPrism 与 OMP Studio 在构建时校验桌面入口或 ARM64 应用 bundle。有签名的 macOS bundle 还会在 macOS CI 上通过 `codesign` 校验。HyPrism 上游把签名放在 macOS xattr 中，Nix store 无法保留，因此只要求安装产物与官方 DMG 内容一致（忽略 7zz 解出的 `*:com.apple.cs.*` 流文件）。其他声明了 `checkLauncher` 的包统一检查主程序可执行，声明了 `linuxDesktop` 的包同时检查桌面入口与图标。
- FlClash 的 Helper VM 检查可用构建 workflow 的 `runtime_checks` 开关运行，覆盖 socket 权限及服务停止、重新启动。

## 自动更新

- 通用二进制更新器拒绝降级，并比较已公布的 SHA-256。同一版本重传资产也会进入候选构建。DengShell 以发布 tag 和 DEB 的 SHA-256 检测更新。
- 每个包的 `package.json` 登记支持平台、更新方式和可选安装验收。普通 GitHub Release 填仓库和资产名模板，特殊包使用 `"updates": "custom"` 并实现更新器，明确跳过的包填写 `"updates": null`。CI 会检查漏配和平台不一致。常规更新每天北京时间 04:23 检查，`nixpkgs` 只在周五检查。手动触发可用 `skip_nixpkgs` 跳过它，或用 `packages` 指定包名 JSON 数组。
- 先并行探测上游元数据，不下载构建资产；没变化的目标不进入更新矩阵。等待资产、待更新、探测失败和无变化的结果会写入运行摘要。探测失败的目标由更新任务再检查；`nixpkgs` 按原计划在更新阶段检查锁文件。
- 只读作业在同一个基准提交上准备补丁。发布作业逐包把补丁应用到最新的 `main`，冲突交给下一轮重新准备。从应用后的提交创建或刷新 `updates/<package>` 候选，复用开放 PR，且仅快进发布 CI 验证过的提交。PR 的 `package-update/candidate-build` 链接构建日志；整轮若推进了 `main`，最多再启动一次公共构建。
- DengShell 原始 DEB 由 `Archive DengShell source` 按 SHA-256 校验后归档。包优先从本仓库的哈希归档下载，未归档时使用上游固定发布 URL。也可以在 `main` 手动重跑归档。
- 需要暂停坏版本时，在 `.github/update-holds.json` 记录包名、发布标识和原因，例如 `{"hyprism":{"v4.0.0":"启动回归，等待上游修复"}}`。Droidloom 使用 `版本-构建号`，例如 `0.1.0-56`。恢复时删除对应条目。
- Denial 和 Droidloom 更新通过候选构建后仍保留 PR，需确认下游模块配置再合并。修改公开模块选项时保留兼容别名，或在同一个 PR 提供迁移说明。
- 因取消、超时或启动失败结束的候选可自动重跑一次；普通失败不自动重跑。Droidloom 的 PipeWire 测试失败会在单次构建中重试一次。重复失败阻止发布。
- `packages=nixpak` 在支持的 Linux 平台构建 `nixpak/` 下的封装，`nixpkgs` 更新保持全仓构建。FlClash 构建结果参与公共 Cachix 缓存。Droidloom 和 Droidloom GApps 在独立的矩阵作业中使用 `cache-nix-action` 复用 GitHub Actions 的 Nix store 缓存。精确键未命中时，会尝试恢复当前分支或默认分支中同架构的旧缓存，由 Nix 选择可复用的产物。超过上传大小限制时保留构建结果，并跳过该产物的缓存发布。发布名单和大小限制见 [构建 workflow](../.github/workflows/build.yml)。

| 二进制包 | x86_64-linux | aarch64-linux | aarch64-darwin |
| --- | --- | --- | --- |
| DengShell | DEB | — | — |
| HyPrism | AppImage | — | DMG |
| OMP Studio | AppImage | 上游仅提供远程运行环境 | DMG |
| Brave Origin | DEB | DEB | DMG |
| LibreWolf | AppImage | AppImage | DMG |

OMP Studio 的 Linux 桌面版需要 x86-64-v3（AVX2）。

HyPrism 在 NixOS 上沿用宿主的 nix-ld 和图形驱动环境。macOS 版要求 macOS 15 或更新版本。
