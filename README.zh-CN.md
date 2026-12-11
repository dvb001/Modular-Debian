# 模块化 Debian & Ubuntu Live ISO 构建脚本

[English](README.md) | [简体中文](README.zh-CN.md)

一个轻量、灵活的模块化 Live 系统构建工具（基于 `build.sh` 与 `install.sh`），支持生成同时兼容 **UEFI** 和 **传统 BIOS（Legacy）** 启动方式的可引导 ISO 镜像。

默认基于 **Debian Bookworm**（也支持切换到 **Ubuntu Jammy** 等版本），内置多桌面环境支持、可选开发工具链层、数据持久化（Persistence）、自动块设备挂载以及硬盘安装功能，适合用于制作定制系统、运维救援盘或便携式工作环境。

## 核心特性

* **模块化分层构建**：按 `prep` → `base` → `xorg` → `gui` → `dev` *(可选)* → `boot` 分层打包，便于跳过可选项或单独调试某个模块，无需每次全量重编：
  * `001-base.squashfs`：基础系统、核心内核、`live-boot` 及默认 Live 用户（用户名 `debian` / 密码 `toor`）。
  * `002-xorg.squashfs`：Xorg 显示服务、LightDM 登录管理器、输入法（`fcitx5`）及基础桌面通用工具。
  * `003-gui.squashfs`：桌面环境层（支持 `mate`、`xfce`、`lxqt`、`kde`、`lxde`、`cinnamon`）。
  * `004-devtools.squashfs` *（可选）*：C/C++、Python、Go、Rust 工具链及内核头文件。
* **多发行版与多桌面支持**：默认构建 Debian Bookworm（自带 MATE 和 XFCE 桌面），支持通过 `TARGET_VERSION` 和 `GUI_DESKTOPS` 环境变量灵活切换系统版本与桌面组合。
* **原生数据持久化（Persistence）**：支持将 Live 环境下的系统修改与用户数据自动保存到指定分区，重启不丢失。
* **开箱即用的 Live 体验**：预配置 `NetworkManager` 网络管理、桌面指示器插件、GVFS 挂载以及符合 POSIX 规范的块设备自动挂载规则。
* **支持安装到硬盘**：Live 系统启动后，可直接运行内置的 `install.sh` 将系统部署到本地硬盘。
* **支持自动化无人值守构建**：提供 `AUTO_CLEAN` 环境变量控制阶段清理行为，方便接入 CI / GitHub Actions 流水线。

## 构建步骤

在 Debian 或 Ubuntu 宿主机上按顺序执行以下模块构建命令：

```bash
# 1. 安装宿主机构建依赖工具包
sudo ./build.sh prep

# 2. 构建基础系统模块 (001-base)
sudo ./build.sh base

# 3. 构建 Xorg 显示服务基础模块 (002-xorg)
sudo ./build.sh xorg

# 4. 构建桌面环境模块 (003-gui)
sudo ./build.sh gui

# 5. [可选] 构建开发工具链模块 (004-devtools)
sudo ./build.sh dev

# 6. 打包生成支持 UEFI 与 Legacy 双引导的最终 ISO
sudo ./build.sh boot
```

或者使用一条命令完成全部流程：

```bash
sudo ./build.sh all
```

### 构建产物

默认情况下，构建完成后将在 `target/` 目录下生成最终的混合引导 ISO 镜像：

```text
target/debian-bookworm-modular.iso
```

## 自定义构建选项

### 构建其他系统版本

通过向 `build.sh` 传递 `TARGET_VERSION` 环境变量，可以切换目标发行版版本（例如 Ubuntu 22.04 `jammy`）：

```bash
sudo TARGET_VERSION=jammy ./build.sh all
```

### 自定义桌面环境

默认包含 `mate` 和 `xfce`。如需指定其他桌面组合，可使用 `GUI_DESKTOPS` 环境变量（支持 `mate`、`xfce`、`lxqt`、`kde`、`lxde`、`cinnamon`）：

```bash
sudo TARGET_VERSION=jammy GUI_DESKTOPS="mate lxqt" ./build.sh all
```

### 按需裁剪版本（纯桌面版 / 极简无桌面版）

由于可选层放在后半段，你可以按实际需求跳过不需要的阶段：

* **仅构建纯净桌面版（跳过 `dev` 层）**：依次执行 `prep` → `base` → `xorg` → `gui` → `boot`。
* **仅构建极简无桌面救援版（跳过 `xorg`、`gui`、`dev`）**：依次执行 `prep` → `base` → `boot`。

### 非交互自动化构建

在脚本或 CI 环境中，可通过 `AUTO_CLEAN` 跳过清理确认提示（`1` 为自动清理旧阶段，`0` 为保留并复用旧阶段）：

```bash
sudo AUTO_CLEAN=1 ./build.sh all
```

## 安装到硬盘

通过光盘或 U 盘启动进入 Live 系统后，提前规划并格式化好目标硬盘分区，随后执行以下命令即可将系统安装到硬盘：

```bash
sudo ./install.sh
```

## 系统数据持久化（Persistence）

Live 系统默认会自动检索卷标（Label）为 `ldata` 的硬盘分区，并将运行期间产生的更改保存在该分区中。

分区根目录下的 `persistence.conf` 配置示例：

```text
/   union,source=_debian/changes
```

## 免责与开源协议声明

* **非官方构建说明**：本脚本生成的 ISO 镜像为个人/社区定制的非官方构建版本，与 Debian、Ubuntu 或各上游桌面环境官方项目无从属或背书关系。
* **开源协议**：本仓库中的构建脚本与配置文件采用 [MIT License](LICENSE) 开源；生成的 ISO 镜像内部所包含的各软件包仍分别受其各自上游开源协议约束。
