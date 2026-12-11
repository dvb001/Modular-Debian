# Modular Debian & Ubuntu Live ISO Builder

[English](README.md) | [简体中文](README.zh-CN.md)

A modular build system (`build.sh` and `install.sh`) for creating custom, bootable Live ISO images supporting both **UEFI** and **Legacy BIOS** boot modes, multiple desktop environments, optional development toolchains, persistent storage, and automated hardware/network configuration. Designed around **Debian Bookworm** and **Ubuntu Jammy** (`22.04 LTS`), it is built for easy customization, clean layering, and automated release workflows.

## Key Features

* **Modular Layer Architecture**: Builds cleanly in discrete stages—`prep`, `base`, `xorg`, `gui`, `dev` *(optional)*, and `boot`—allowing you to skip optional layers or customize individual modules without rebuilding everything from scratch:
  * `001-base.squashfs`: Base system, core kernel, `live-boot`, and default live user (`debian` / password `toor`).
  * `002-xorg.squashfs`: Xorg display server, LightDM, input method (`fcitx5`), and shared desktop utilities.
  * `003-gui.squashfs`: Selected desktop environments (`mate`, `xfce`, `lxqt`, `kde`, `lxde`, `cinnamon`).
  * `004-devtools.squashfs` *(Optional)*: C/C++, Python, Go, Rust toolchains, and kernel headers.
* **Multi-Distro & Multi-Desktop Support**: Defaults to Debian Bookworm with MATE and XFCE, while supporting `TARGET_VERSION` (such as `jammy` or `noble`) and `GUI_DESKTOPS` selection.
* **Built-In Persistence**: Supports persistent changes out of the box via a partition labeled `ldata` and `persistence.conf` (`/ union,source=_debian/changes`).
* **Live Environment Polish**: Pre-configures `NetworkManager` interface management, desktop/applet/GVFS integration, and POSIX-compliant udev block device handling for a smoother live session.
* **Hard Drive Installation**: Includes `install.sh` to deploy the live environment onto a pre-partitioned drive after booting.
* **CI & Automation Ready**: Supports non-interactive builds via `AUTO_CLEAN=1` (or `AUTO_CLEAN=0` to reuse existing stages).

## Build Steps

Run the build stages in order on a Debian or Ubuntu host:

```bash
# 1. Install host build dependencies
sudo ./build.sh prep

# 2. Build the base system layer (001-base)
sudo ./build.sh base

# 3. Build the Xorg display layer (002-xorg)
sudo ./build.sh xorg

# 4. Build the desktop environment layer (003-gui)
sudo ./build.sh gui

# 5. [Optional] Build the developer toolchain layer (004-devtools)
sudo ./build.sh dev

# 6. Generate hybrid UEFI/Legacy ISO
sudo ./build.sh boot
```

Or run the entire pipeline in one command:

```bash
sudo ./build.sh all
```

### Build Output

By default, the final hybrid ISO image is generated under `target/`:

```text
target/debian-bookworm-modular.iso
```

## Customization Options

### Target Different Releases

Set `TARGET_VERSION` to build for another Debian or Ubuntu release (e.g., Ubuntu 22.04 `jammy`):

```bash
sudo TARGET_VERSION=jammy ./build.sh all
```

### Select Desktop Environments

`mate` and `xfce` are included by default. Use `GUI_DESKTOPS` to choose any combination of `mate`, `xfce`, `lxqt`, `kde`, `lxde`, and `cinnamon`:

```bash
sudo TARGET_VERSION=jammy GUI_DESKTOPS="mate lxqt" ./build.sh all
```

### Build Variants (Desktop-Only or Minimal CLI)

Because later layers are modular, you can easily omit optional stages:

* **Desktop-only build (skip `dev`)**: Run `prep` → `base` → `xorg` → `gui` → `boot`.
* **Minimal CLI / rescue build (skip `xorg`, `gui`, and `dev`)**: Run `prep` → `base` → `boot`.

### Non-Interactive Mode

Set `AUTO_CLEAN=1` to automatically clean previous stage directories without prompting, or `AUTO_CLEAN=0` to reuse them:

```bash
sudo AUTO_CLEAN=1 ./build.sh all
```

## Installing to Hard Drive

After booting into the Live environment from USB or CD/DVD, prepare and format your target partitions, then run:

```bash
sudo ./install.sh
```

## Persistence Configuration

The Live system automatically searches for a partition labeled `ldata` to store persistent system modifications and user data.

Example `persistence.conf` at the root of the `ldata` partition:

```text
/   union,source=_debian/changes
```

## Disclaimer & License

* **Unofficial Build**: Generated ISOs are independent, unofficial custom builds and are not affiliated with or endorsed by Debian, Ubuntu, or upstream desktop projects.
* **License**: See the [LICENSE](LICENSE) file in this repository for terms covering the build scripts and configuration files (MIT License); individual packages inside the generated image remain governed by their respective upstream licenses.
