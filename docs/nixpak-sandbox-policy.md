# 沙盒模块约定

`nixpak/` 是应用沙盒集合。每个应用自己声明额外权限，`common.nix` 只维护所有应用都应继承的策略。

## common.nix 的边界

`common.nix` 只允许放**所有应用都成立**的内容：

- D-Bus 基础策略、portal 白名单
- XDG 目录重定向（`~/.var/app/<appId>/{config,data,cache}`）
- Wayland/PipeWire/Pulse socket、`/tmp` tmpfs
- `/dev/dri`、`/dev/snd`、`/dev/shm`
- 通用字体、GTK schema、基础 `/etc` 文件
- 通用 PATH、输入法、Electron/Wayland 环境变量

以下内容**禁止**放进 `common.nix`：

- 某个应用的托盘 SNI（`StatusNotifierItem-<pid>-1`）
- 某个应用的 D-Bus 名称（如 `com.usebottles.bottles`）
- 厂商专属设备（如 NVIDIA `/dev/nvidia*`）
- Wine/umu/Proton 专属路径（如 `/etc/zoneinfo`、`/run/opengl-driver-32`）
- 某个应用的数据目录、启动参数、文件选择器开关

同一配置即使有多个应用需要，也不一定应该成为所有应用的默认权限。先保留在应用层；确实需要复用时，再提取可显式启用的辅助配置。

## 应用模块职责

每个 `nixpak/<app>/default.nix` 自己负责：

- `app.package` / `app.binPath` / `flatpak.appId`
- 该应用的 D-Bus 策略和托盘 PID
- 该应用需要的设备、store path、Wine/Proton 路径
- 应用专属数据目录绑定
- 是否启用 `nixpakCommon.fileChooser.enable`
- 桌面项、图标、`meta.mainProgram`

已有例子：

| 配置 | 位置 |
|---|---|
| 托盘 `StatusNotifierItem-<pid>-1` | 各应用模块 |
| Bottles D-Bus 名称 | [`bottles/default.nix`](../nixpak/bottles/default.nix) |
| NVIDIA `/dev/nvidia*` | Heroic、Bottles |
| `/etc/zoneinfo`、`/run/opengl-driver-32` | 对应的 Wine 包装 |
| `umu-launcher` store path | Bottles |

## 新增应用清单

1. 参考最接近的包装：Electron 可看 [`vesktop`](../nixpak/vesktop/default.nix)，Wine 可看 [`bottles`](../nixpak/bottles/default.nix)。
2. 复用现有包，加载 `../common.nix`，只声明应用需要的差异。
3. 如需托盘，用 launcher 固定 PID，并在本模块加 `dbus.policies."org.freedesktop.StatusNotifierItem-<pid>-1" = "own";`。
4. 只绑定该应用需要的目录和设备，不整绑宿主 `$HOME` 或 `$XDG_RUNTIME_DIR`。
5. 在 `nixpak/default.nix` 注册，更新 `.github/scripts/build-matrix.py` 的 `NIXPAK` 平台表。
6. 用 `nix build .#<app>` 验证产物；有桌面环境时再用 `nix run .#<app>` 检查所需功能和隔离。

## 已知限制

- xdg-dbus-proxy 不支持通配符，托盘 SNI 只能逐 PID 放行。
- Wine 游戏如果需要额外驱动/前缀路径，必须在对应模块显式绑定。
- 沙盒不做出站网络过滤。
