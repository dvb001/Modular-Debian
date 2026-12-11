#!/bin/bash
# ==========================================================
# Modular Debian & Ubuntu Live System Build Script
# Module structure:
#   - 001-base.squashfs      : Base system + core kernel + live user
#   - 002-xorg.squashfs      : Xorg display server / LightDM / base desktop apps
#   - 003-gui.squashfs       : Selected desktop environments (Mate, Xfce, etc.)
#   - 004-devtools.squashfs  : [Optional] Python / Go / Rust / C++ toolchain
# ==========================================================

set -euo pipefail

# Default settings (can be overridden via environment variables)
SET_DESKTOPS="${GUI_DESKTOPS:-mate xfce}"
TARGET_VERSION="$(echo "${TARGET_VERSION:-bookworm}" | tr '[:upper:]' '[:lower:]')"
MOUNT_OVERLAY_CMD="${MOUNT_OVERLAY_CMD:-fuse-overlayfs}"
AUTO_CLEAN="${AUTO_CLEAN:-}" # Set to 1 to auto-clean previous stages, 0 to keep without prompting

if [ "$EUID" -ne 0 ]; then
    echo "[-] Please run this script with sudo or root privileges."
    exit 1
fi

# Determine OS family, mirrors, and packages based on codename
case "$TARGET_VERSION" in
    bionic|focal|jammy|mantic|noble|oracular)
        TARGET_OS="ubuntu"
        MIRROR_URL="http://archive.ubuntu.com/ubuntu/"
        SECURITY_URL="http://security.ubuntu.com/ubuntu/"
        COMPONENTS="main restricted universe multiverse"
        KERNEL_PKG="linux-image-generic"
        HEADERS_PKG="linux-headers-generic"
        XORG_PKG="firefox pluma"
        ;;
    *)
        TARGET_OS="debian"
        MIRROR_URL="http://deb.debian.org/debian"
        SECURITY_URL="http://deb.debian.org/debian-security"
        COMPONENTS="main contrib non-free non-free-firmware"
        KERNEL_PKG="linux-image-amd64"
        HEADERS_PKG="linux-headers-amd64"
        XORG_PKG="firefox-esr pluma pluma-plugins"
        ;;
esac

WORK_DIR="$PWD/target"
BASE_ROOT="$WORK_DIR/001-base"
XORG_ROOT="$WORK_DIR/002-xorg"
GUI_ROOT="$WORK_DIR/003-gui"
DEV_ROOT="$WORK_DIR/004-dev"
OTHER_ROOT="$WORK_DIR/005-other"

BASE_CHROOT="$BASE_ROOT/chroot"
XORG_CHROOT="$XORG_ROOT/chroot"
GUI_CHROOT="$GUI_ROOT/chroot"
DEV_CHROOT="$DEV_ROOT/chroot"
OTHER_CHROOT="$OTHER_ROOT/chroot"

XORG_STAGE="$XORG_ROOT/stage"
GUI_STAGE="$GUI_ROOT/stage"
DEV_STAGE="$DEV_ROOT/stage"
OTHER_STAGE="$OTHER_ROOT/stage"

XORG_WORK="$XORG_ROOT/work"
GUI_WORK="$GUI_ROOT/work"
DEV_WORK="$DEV_ROOT/work"
OTHER_WORK="$OTHER_ROOT/work"

ISO_DIR="$WORK_DIR/iso"
OUTPUT_ISO="$WORK_DIR/${TARGET_OS}-${TARGET_VERSION}-modular.iso"
VOL_ID="$(echo "${TARGET_OS}_MODULAR" | tr '[:lower:]' '[:upper:]')"

mount_chroot() {
    local target="$1"
    mountpoint -q "$target/proc"    || mount -t proc proc "$target/proc"
    mountpoint -q "$target/sys"     || mount -t sysfs sysfs "$target/sys"
    mountpoint -q "$target/dev"     || mount --bind /dev "$target/dev"
    mountpoint -q "$target/dev/pts" || mount --bind /dev/pts "$target/dev/pts"
}

umount_chroot() {
    local target="$1"
    [ -d "$target" ] || return 0
    for sub in dev/pts dev sys proc; do
        if mountpoint -q "$target/$sub"; then
            umount -lf "$target/$sub" 2>/dev/null || true
        fi
    done
    if mountpoint -q "$target"; then
        umount -lf "$target" 2>/dev/null || true
    fi
}

cleanup_all_mounts() {
    umount_chroot "$DEV_CHROOT"
    umount_chroot "$GUI_CHROOT"
    umount_chroot "$XORG_CHROOT"
    umount_chroot "$BASE_CHROOT"
    if mountpoint -q /tmp/efi_install; then
        umount -lf /tmp/efi_install 2>/dev/null || true
    fi
}
trap cleanup_all_mounts EXIT INT TERM

prompt_clean_stage() {
    local stage_name="$1"
    local root_dir="$2"

    [ -d "$root_dir" ] || return 0

    if [ "$AUTO_CLEAN" = "1" ]; then
        echo "[*] AUTO_CLEAN=1: Removing previous $stage_name stage..."
        rm -rf "$root_dir"
        return 0
    elif [ "$AUTO_CLEAN" = "0" ]; then
        echo "[*] AUTO_CLEAN=0: Reusing existing $stage_name stage..."
        return 0
    fi

    read -r -p "Remove last stage for $stage_name? [y/N] " choice
    if [[ "$choice" =~ ^[Yy]$ ]]; then
        echo "[*] Removing previous records in $root_dir..."
        rm -rf "$root_dir"
    fi
}

clean_chroot_cache() {
    local target="$1"
    rm -rf "$target/var/lib/apt/lists/"* "$target/tmp/"* "$target/var/tmp/"* 2>/dev/null || true
}

cp_initramfs() {
    local src_root="$1"
    for file in "$src_root/boot/"initrd.img-*; do
        if [ -f "$file" ]; then
            echo "[*] Copying initramfs ($file) to ISO..."
            cp -v "$file" "$ISO_DIR/boot/initrd.img"
            rm -f "$file"
        fi
    done
}

step_prep() {
    echo "[+] Installing host build dependencies..."
    apt-get update
    apt-get install -y --no-install-recommends \
        debootstrap squashfs-tools initramfs-tools fuse-overlayfs \
        isolinux syslinux-common dosfstools syslinux-utils xorriso rsync \
        grub-pc-bin grub-efi-amd64-bin
}

step_base() {
    echo "[+] Step 1/5: Building the base system (001-base) for $TARGET_OS ($TARGET_VERSION)..."
    mkdir -p "$BASE_CHROOT" "$ISO_DIR/live" "$ISO_DIR/boot" "$ISO_DIR/isolinux"

    if [ ! -f "$BASE_CHROOT/bin/bash" ]; then
        debootstrap --arch=amd64 "$TARGET_VERSION" "$BASE_CHROOT" "$MIRROR_URL"
    fi

    cat <<EOF > "$BASE_CHROOT/etc/apt/sources.list"
deb $MIRROR_URL $TARGET_VERSION $COMPONENTS
deb $MIRROR_URL $TARGET_VERSION-updates $COMPONENTS
deb $SECURITY_URL $TARGET_VERSION-security $COMPONENTS
EOF

    echo "[*] Installing kernel, live-boot, and core services in Base..."
    umount_chroot "$BASE_CHROOT"
    mount_chroot "$BASE_CHROOT"

    chroot "$BASE_CHROOT" /bin/bash -c "
        export DEBIAN_FRONTEND=noninteractive
        apt-get update && \
        apt-get upgrade -y && \
        apt-get install -y --no-install-recommends \
            $KERNEL_PKG live-boot initramfs-tools \
            fuse3 ntfs-3g squashfs-tools zstd \
            systemd-sysv network-manager sudo && \
        echo 'debian' > /etc/hostname && \
        grep -q '127.0.0.1.*debian' /etc/hosts || echo '127.0.0.1   debian' >> /etc/hosts && \
        id debian &>/dev/null || useradd -m -s /bin/bash debian && \
        echo 'debian:toor' | chpasswd && \
        usermod -aG sudo,adm,dialout,cdrom,floppy,audio,dip,video,plugdev debian && \
        apt-get clean
    "

    if [ -d "./data/patch" ]; then
        echo "[*] Applying patches from ./data/patch..."
        cp -R ./data/patch/* "$BASE_CHROOT/"
        chroot "$BASE_CHROOT" /bin/bash -c '
            KERNEL_VERSION=$(ls /lib/modules 2>/dev/null | head -n 1 | tr -d "[:space:]")
            [ -n "$KERNEL_VERSION" ] || KERNEL_VERSION="all"
            echo "[*] Detected target kernel version: $KERNEL_VERSION"
            if [ -f "/usr/sbin/update-initramfs.orig.initramfs-tools" ]; then
                update-initramfs.orig.initramfs-tools -u -k "$KERNEL_VERSION"
            else
                update-initramfs -u -k "$KERNEL_VERSION"
            fi
            systemctl enable fix-dpkg-status.service 2>/dev/null || true
        '
    fi

    cp_initramfs "$BASE_CHROOT"
    clean_chroot_cache "$BASE_CHROOT"
    umount_chroot "$BASE_CHROOT"

    echo "[*] Packaging 001-base.squashfs..."
    rm -f "$ISO_DIR/live/001-base.squashfs"
    mksquashfs "$BASE_CHROOT" "$ISO_DIR/live/001-base.squashfs" -comp xz -processors "$(nproc)"
    echo "[+] 001-base build complete!"
}

step_xorg() {
    echo "[+] Step 2/5: Building the Xorg base desktop module (002-xorg)..."

    umount_chroot "$XORG_CHROOT"
    prompt_clean_stage "xorg" "$XORG_ROOT"
    mkdir -p "$XORG_CHROOT" "$XORG_STAGE" "$XORG_WORK"

    $MOUNT_OVERLAY_CMD \
        -o lowerdir="$BASE_CHROOT",upperdir="$XORG_STAGE",workdir="$XORG_WORK" \
        "$XORG_CHROOT"
    mount_chroot "$XORG_CHROOT"

    echo "[*] Installing Xorg and shared desktop utilities..."
    chroot "$XORG_CHROOT" /bin/bash -c "
        export DEBIAN_FRONTEND=noninteractive
        apt-get update && \
        apt-get install -y --no-install-recommends \
            lightdm lightdm-gtk-greeter \
            xserver-xorg xserver-xorg-core \
            xinit x11-xserver-utils im-config \
            libnotify-bin desktop-base \
            fcitx5 fcitx5-config-qt fcitx5-chinese-addons \
            fcitx5-frontend-qt5 fcitx-frontend-gtk3 \
            engrampa gnome-terminal \
            font-viewer libwebkit2gtk-4.1-0 \
            gvfs-backends gvfs-fuse caja \
            pulseaudio pavucontrol \
            $XORG_PKG \
            gparted mesa-utils network-manager-gnome && \
        apt-get clean
    "

    if [ "$TARGET_OS" = "ubuntu" ]; then
        chroot "$XORG_CHROOT" /bin/bash -c '
            mkdir -p /etc/NetworkManager/conf.d
            cat << '\''EOF'\'' > /etc/NetworkManager/conf.d/10-globally-managed-devices.conf
[keyfile]
unmanaged-devices=none
EOF
            systemctl enable NetworkManager
        '
    fi

    clean_chroot_cache "$XORG_CHROOT"
    umount_chroot "$XORG_CHROOT"
    cp_initramfs "$XORG_STAGE"

    echo "[*] Packaging 002-xorg.squashfs..."
    rm -f "$ISO_DIR/live/002-xorg.squashfs"
    mksquashfs "$XORG_STAGE" "$ISO_DIR/live/002-xorg.squashfs" -comp xz -processors "$(nproc)"
    echo "[+] 002-xorg incremental module build complete!"
}

step_gui() {
    if [ $# -eq 0 ]; then
        set -- mate
    fi

    local pkg_list=""
    local desktop_desc=""

    for desktop_type in "$@"; do
        case "$desktop_type" in
            mate)
                pkg_list="$pkg_list mate-desktop-environment-core eom mate-applets mate-indicator-applet mate-applet-brisk-menu ayatana-indicator-application"
                ;;
            xfce)
                pkg_list="$pkg_list xfce4 xfce4-goodies"
                ;;
            lxqt)
                pkg_list="$pkg_list lxqt lxqt-themes breeze-gtk-theme breeze-icon-theme"
                ;;
            kde)
                pkg_list="$pkg_list kde-plasma-desktop"
                ;;
            lxde)
                pkg_list="$pkg_list lxde"
                ;;
            cinnamon)
                pkg_list="$pkg_list cinnamon cinnamon-control-center"
                ;;
            *)
                echo "[-] Error: Unknown desktop type '$desktop_type' (supported: mate, xfce, lxqt, kde, lxde, cinnamon)"
                return 1
                ;;
        esac
        desktop_desc="${desktop_desc} ${desktop_type}"
    done

    local module_name="003-gui.squashfs"

    echo "[+] Step 3/5: Building the unified GUI desktop module (${desktop_desc# })..."
    echo "[*] Package list:$pkg_list"

    umount_chroot "$GUI_CHROOT"
    prompt_clean_stage "gui" "$GUI_ROOT"
    mkdir -p "$GUI_CHROOT" "$GUI_STAGE" "$GUI_WORK"

    local lower_dirs="$BASE_CHROOT"
    [ -d "$XORG_STAGE" ] && lower_dirs="$XORG_STAGE:$BASE_CHROOT"

    $MOUNT_OVERLAY_CMD \
        -o lowerdir="$lower_dirs",upperdir="$GUI_STAGE",workdir="$GUI_WORK" \
        "$GUI_CHROOT"
    mount_chroot "$GUI_CHROOT"

    echo "[*] Installing desktop packages in GUI Chroot..."
    chroot "$GUI_CHROOT" /bin/bash -c "
        export DEBIAN_FRONTEND=noninteractive
        apt-get update && \
        apt-get install -y --no-install-recommends $pkg_list && \
        apt-get clean
    "

    clean_chroot_cache "$GUI_CHROOT"
    umount_chroot "$GUI_CHROOT"

    echo "[*] Packaging $module_name..."
    rm -f "$ISO_DIR/live/$module_name"
    mksquashfs "$GUI_STAGE" "$ISO_DIR/live/$module_name" -comp xz -processors "$(nproc)"
    echo "[+] Unified GUI module ($module_name) build complete!"
}

step_dev() {
    echo "[+] Step 4/5: Building the optional DevTools incremental module (004-devtools)..."

    umount_chroot "$DEV_CHROOT"
    prompt_clean_stage "dev" "$DEV_ROOT"
    mkdir -p "$DEV_CHROOT" "$DEV_STAGE" "$DEV_WORK"

    # Stack on top of all existing lower layers (gui -> xorg -> base) to prevent duplicate packages
    local lower_dirs="$BASE_CHROOT"
    [ -d "$XORG_STAGE" ] && lower_dirs="$XORG_STAGE:$lower_dirs"
    [ -d "$GUI_STAGE" ]  && lower_dirs="$GUI_STAGE:$lower_dirs"

    echo "[*] Mounting overlay system (lowerdir=$lower_dirs)..."
    $MOUNT_OVERLAY_CMD \
        -o lowerdir="$lower_dirs",upperdir="$DEV_STAGE",workdir="$DEV_WORK" \
        "$DEV_CHROOT"
    mount_chroot "$DEV_CHROOT"

    KERNEL_FILE=$(find "$BASE_CHROOT/boot" -maxdepth 1 -name "vmlinuz-*" | head -n 1)
    if [ -z "$KERNEL_FILE" ]; then
        echo "[-] Error: Kernel not found in Base! Please run './build.sh base' first."
        exit 1
    fi
    KERNEL_VERSION=$(basename "$KERNEL_FILE" | sed 's/vmlinuz-//')
    echo "[+] Detected target kernel version: $KERNEL_VERSION"

    echo "[*] Installing development toolchain in Dev Chroot..."
    chroot "$DEV_CHROOT" /bin/bash -c "
        export DEBIAN_FRONTEND=noninteractive
        apt-get update && \
        apt-get install -y --no-install-recommends \
            build-essential git curl wget vim htop cmake pkg-config \
            $HEADERS_PKG unzip gawk gpg \
            python3 python3-pip python3-venv golang rustc cargo || true

        if echo '$KERNEL_VERSION' | grep -q 'generic'; then
            HEADER_SUFFIX='generic'
        else
            HEADER_SUFFIX='amd64'
        fi

        INSTALLED_HEADER=\$(ls -d /usr/src/linux-headers-*-\$HEADER_SUFFIX 2>/dev/null | head -n 1 || true)
        INSTALLED_COMMON=\$(ls -d /usr/src/linux-headers-*-common 2>/dev/null | head -n 1 || true)

        if [ -n \"\$INSTALLED_HEADER\" ] && [ ! -e \"/usr/src/linux-headers-$KERNEL_VERSION\" ]; then
            ln -sfn \"\$INSTALLED_HEADER\" \"/usr/src/linux-headers-$KERNEL_VERSION\"
        fi

        if [ -n \"\$INSTALLED_COMMON\" ]; then
            BASE_VER=\$(echo '$KERNEL_VERSION' | sed \"s/-\$HEADER_SUFFIX//\")
            if [ ! -e \"/usr/src/linux-headers-\$BASE_VER-common\" ]; then
                ln -sfn \"\$INSTALLED_COMMON\" \"/usr/src/linux-headers-\$BASE_VER-common\"
            fi
        fi

        MODULE_DIR='/lib/modules/$KERNEL_VERSION'
        mkdir -p \"\$MODULE_DIR\"
        if [ -d \"/usr/src/linux-headers-$KERNEL_VERSION\" ]; then
            ln -sfn \"/usr/src/linux-headers-$KERNEL_VERSION\" \"\$MODULE_DIR/build\"
        elif [ -n \"\$INSTALLED_HEADER\" ]; then
            ln -sfn \"\$INSTALLED_HEADER\" \"\$MODULE_DIR/build\"
        fi

        apt-get clean
    "

    clean_chroot_cache "$DEV_CHROOT"
    umount_chroot "$DEV_CHROOT"

    echo "[*] Packaging 004-devtools.squashfs..."
    rm -f "$ISO_DIR/live/004-devtools.squashfs"
    mksquashfs "$DEV_STAGE" "$ISO_DIR/live/004-devtools.squashfs" -comp xz -processors "$(nproc)"
    echo "[+] 004-devtools incremental module build complete!"
}

make_uefi_boot() {
    mkdir -p "$ISO_DIR/boot/grub"
    dd if=/dev/zero of="$ISO_DIR/boot/grub/efiboot.img" bs=1M count=32 status=none
    mkfs.vfat "$ISO_DIR/boot/grub/efiboot.img" >/dev/null

    mkdir -p /tmp/efi_install
    mount -o loop "$ISO_DIR/boot/grub/efiboot.img" /tmp/efi_install

    grub-install --target=x86_64-efi \
        --efi-directory=/tmp/efi_install \
        --boot-directory=/tmp/efi_install/boot \
        --removable \
        --no-floppy \
        --modules="normal part_gpt part_msdos fat search iso9660 linux"

    umount /tmp/efi_install
    rmdir /tmp/efi_install

    cat <<EOF > "$ISO_DIR/boot/grub/grub.cfg"
set timeout=20
set default=0

menuentry "Start $TARGET_OS $TARGET_VERSION Modular (persistence) (UEFI)" {
    search --no-floppy --set=root --file /boot/vmlinuz
    linux /boot/vmlinuz boot=live persistence persistence-label=ldata components splash
    initrd /boot/initrd.img
}

menuentry "Start $TARGET_OS $TARGET_VERSION Modular (UEFI)" {
    search --no-floppy --set=root --file /boot/vmlinuz
    linux /boot/vmlinuz boot=live components splash
    initrd /boot/initrd.img
}
EOF
}

make_iso_boot() {
    cp /usr/lib/ISOLINUX/isolinux.bin "$ISO_DIR/isolinux/"
    if [ -d /usr/lib/syslinux/modules/bios ]; then
        cp /usr/lib/syslinux/modules/bios/*.c32 "$ISO_DIR/isolinux/"
    elif [ -d /usr/lib/syslinux ]; then
        cp /usr/lib/syslinux/*.c32 "$ISO_DIR/isolinux/"
    else
        echo "[-] Error: syslinux bios modules not found. Please install 'syslinux-common'."
        exit 1
    fi

    cat <<EOF > "$ISO_DIR/isolinux/isolinux.cfg"
UI menu.c32
PROMPT 0
TIMEOUT 200

LABEL system-modular-with-persistence
    MENU LABEL Start $TARGET_OS $TARGET_VERSION Modular (persistence)
    KERNEL /boot/vmlinuz
    APPEND initrd=/boot/initrd.img boot=live persistence persistence-label=ldata components splash

LABEL system-modular
    MENU LABEL Start $TARGET_OS $TARGET_VERSION Modular
    KERNEL /boot/vmlinuz
    APPEND initrd=/boot/initrd.img boot=live components splash
EOF
}

step_boot() {
    echo "[+] Step 5/5: Extracting kernel, configuring boot, and generating hybrid ISO..."

    KERNEL_FILE=$(find "$BASE_CHROOT/boot" -maxdepth 1 -name "vmlinuz-*" | head -n 1)
    if [ -z "$KERNEL_FILE" ]; then
        echo "[-] Error: Could not find a kernel in $BASE_CHROOT/boot!"
        exit 1
    fi

    KERNEL_VER=$(basename "$KERNEL_FILE" | sed 's/vmlinuz-//')
    echo "[*] Detected kernel version: $KERNEL_VER"

    [ -f ./data/install.sh ] && cp ./data/install.sh "$ISO_DIR/"
    cp "$BASE_CHROOT/boot/vmlinuz-$KERNEL_VER" "$ISO_DIR/boot/vmlinuz"

    make_uefi_boot
    make_iso_boot

    echo "[*] Generating hybrid ISO with BIOS and UEFI support: $OUTPUT_ISO"

    xorriso -as mkisofs \
        -iso-level 3 \
        -volid "$VOL_ID" \
        -eltorito-boot isolinux/isolinux.bin \
        -eltorito-catalog isolinux/boot.cat \
        -no-emul-boot -boot-load-size 4 -boot-info-table \
        -isohybrid-mbr /usr/lib/ISOLINUX/isohdpfx.bin \
        -eltorito-alt-boot \
        -e boot/grub/efiboot.img \
        -no-emul-boot \
        -isohybrid-gpt-basdat \
        -output "$OUTPUT_ISO" \
        "$ISO_DIR"

    echo "[+] Success! Hybrid ISO image path: $OUTPUT_ISO"
}

case "${1:-}" in
    prep)
        step_prep
        ;;
    base)
        step_base
        ;;
    xorg)
        step_xorg
        ;;
    gui)
        # shellcheck disable=SC2086
        step_gui $SET_DESKTOPS
        ;;
    dev)
        step_dev
        ;;
    boot)
        step_boot
        ;;
    all)
        step_prep
        step_base
        step_xorg
        # shellcheck disable=SC2086
        step_gui $SET_DESKTOPS
        step_dev
        step_boot
        ;;
    *)
        echo "Usage: $0 {prep|base|xorg|gui|dev|boot|all}"
        exit 1
        ;;
esac
