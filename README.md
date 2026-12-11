# 模块化 Debian & Ubuntu Live ISO 构建脚本

[简体中文](README.md) | [English](README.en.md)

一个轻量、灵活的模块化 Live 系统构建工具（基于 `build.sh` 与 `install.sh`），支持生成同时兼容 **UEFI** 和 **传统 BIOS（Legacy）** 启动方式的可引导 ISO 镜像。

默认基于 **Debian Bookworm**（也支持切换到 **Ubuntu Jammy** 等版本），内置多桌面环境支持、数据持久化（Persistence）、自动块设备挂载以及硬盘安装功能，适合用于制作定制系统、运维救援盘或便携式工作环境。

---

## 核心特性

* **模块化分层构建**：按 `prep` → `base` → `dev` → `xorg` → `gui` → `boot` 分层打包，便于单独修改、复用与调试各个模块，无需每次从头全量编译。
* **多发行版与多桌面支持**：默认构建 Debian Bookworm（自带 XFCE 和 MATE 桌面），支持通过环境变量自定义目标系统版本及桌面环境（支持 `mate`、`kde`、`xfce`、`lxqt`、`lxde`、`cinnamon`）。
* **原生数据持久化（Persistence）**：支持将 Live 环境下的系统修改与用户数据自动保存到指定分区，重启不丢失。
* **开箱即用的 Live 体验**：预配置 `NetworkManager` 网络管理、Wi-Fi/DHCP 工具链、桌面指示器插件、GVFS 挂载以及块设备自动挂载规则。
* **支持安装到硬盘**：Live 系统启动后，可直接运行内置的 `install.sh` 将系统部署到本地硬盘。

---

## 构建步骤

在 Debian 或 Ubuntu 宿主机上按顺序执行以下模块构建命令：

```bash
# 1. 安装构建所需的依赖工具包
sudo ./build.sh prep

# 2. 构建基础系统模块
sudo ./build.sh base

# 3. 构建开发工具模块
sudo ./build.sh dev

# 4. 构建图形显示服务基础模块（Xorg）
sudo ./build.sh xorg

# 5. 构建桌面环境模块
sudo ./build.sh gui

# 6. 打包生成支持 UEFI 与 Legacy 双引导的最终 ISO
sudo ./build.sh boot
```

### 构建产物

默认情况下，构建完成后将在 `target/` 目录下生成最终的混合引导 ISO 镜像：

```text
target/debian-bookworm-modular.iso
```

---

## 自定义构建选项

### 构建其他系统版本

通过向 `build.sh` 传递 `TARGET_VERSION` 环境变量，可以切换目标发行版版本（例如 Ubuntu 22.04 `jammy`）：

```bash
sudo TARGET_VERSION=jammy ./build.sh base
```

### 自定义桌面环境

默认包含 `xfce` 和 `mate`。如需指定其他桌面组合，可使用 `GUI_DESKTOPS` 环境变量（支持 `mate`、`kde`、`xfce`、`lxqt`、`lxde`、`cinnamon`）：

```bash
sudo TARGET_VERSION=jammy GUI_DESKTOPS="mate lxqt" ./build.sh base
```

---

## 安装到硬盘

通过光盘或 U 盘启动进入 Live 系统后，提前规划并格式化好目标硬盘分区，随后执行以下命令即可将系统安装到硬盘：

```bash
sudo ./install.sh
```

---

## 系统数据持久化（Persistence）

Live 系统默认会自动检索卷标（Label）为 `ldata` 的硬盘分区，并将运行期间产生的更改保存在该分区中。

分区根目录下的 `persistence.conf` 配置示例：

```conf
/   union,source=_debian/changes
```

---

## 免责与开源协议声明

* **非官方构建说明**：本脚本生成的 ISO 镜像为个人/社区定制的非官方构建版本，与 Debian、Ubuntu 或各上游桌面环境官方项目无从属或背书关系。
* **开源协议**：本仓库中的构建脚本与配置文件采用 [MIT License](LICENSE) 开源；生成的 ISO 镜像内部所包含的各软件包仍分别受其各自上游开源协议约束。
