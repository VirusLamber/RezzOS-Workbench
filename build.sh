#!/bin/bash
set -e

set -u

WORKBENCH=0
KERNEL_ONLY=0
LXQT=0
for arg in "$@"; do
    case "$arg" in
        --workbench) WORKBENCH=1 ;;
        --lxqt) LXQT=1 ;;
        --kernel-only) KERNEL_ONLY=1 ;;
        -h|--help)
            echo "usage: $0 [--workbench] [--lxqt] [--kernel-only]"
            exit 0
            ;;
        *) echo "Unknown option: $arg" >&2; exit 1 ;;
    esac
done

KERNEL_VERSION="6.6.40"
BUSYBOX_VERSION="1.36.1"
ALPINE_MAIN="https://dl-cdn.alpinelinux.org/alpine/v3.20/main/x86_64"
ALPINE_COMMUNITY="https://dl-cdn.alpinelinux.org/alpine/v3.20/community/x86_64"
ALPINE_EDGE_COMMUNITY="https://dl-cdn.alpinelinux.org/alpine/edge/community/x86_64"
ALPINE_EDGE_MAIN="https://dl-cdn.alpinelinux.org/alpine/edge/main/x86_64"

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
KERNEL_DIR="$REPO_DIR/linux-${KERNEL_VERSION}"
BUSYBOX_DIR="$REPO_DIR/busybox-${BUSYBOX_VERSION}"
ROOTFS_DIR="$BUSYBOX_DIR/_install"
CACHE_DIR="$REPO_DIR/dl_cache"

JOBS="$(nproc)"
DL_JOBS="${DL_JOBS:-8}"

TOTAL_STEPS=9
CURRENT_STEP=0

step() {
    CURRENT_STEP=$((CURRENT_STEP + 1))
    echo ""
    echo "[$CURRENT_STEP/$TOTAL_STEPS] $1"
    echo "============================================"
}
log() {
    echo -e "\n\033[1;32m==> $1\033[0m"
}

mkdir -p "$CACHE_DIR"

if [ ! -f "$REPO_DIR/init" ] || [ ! -d "$REPO_DIR/etc" ] || [ ! -d "$REPO_DIR/usr" ] || [ ! -f "$REPO_DIR/kernel.config" ]; then
    echo "Run this script from the root of a cloned RezzOS repository."
    exit 1
fi

if [ "$KERNEL_ONLY" = 1 ]; then
    REQUIRED_CMDS="wget tar xz cpio gzip"
else
    REQUIRED_CMDS="wget tar cpio gzip qemu-img mkfs.ext4 fakeroot"
fi
# make/gcc are only needed when BusyBox or the kernel is actually built.
NEED_BUILD_TOOLS=0
if [ "$KERNEL_ONLY" = 1 ] || [ ! -x "$BUSYBOX_DIR/busybox" ]; then
    NEED_BUILD_TOOLS=1
fi
if [ ! -f "$REPO_DIR/bzImage" ] || [ "${FORCE_REBUILD_KERNEL:-0}" = "1" ]; then
    NEED_BUILD_TOOLS=1
fi
if [ "$NEED_BUILD_TOOLS" = "1" ]; then
    REQUIRED_CMDS="$REQUIRED_CMDS make gcc"
fi
for cmd in $REQUIRED_CMDS; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Missing command: $cmd"
        exit 1
    fi
done

cd "$REPO_DIR"

if [ "$KERNEL_ONLY" != 1 ]; then
    if [ ! -d "$BUSYBOX_DIR" ]; then
        step "Downloading BusyBox ${BUSYBOX_VERSION}"
        if [ ! -f "$CACHE_DIR/busybox-${BUSYBOX_VERSION}.tar.bz2" ]; then
            wget -q "https://busybox.net/downloads/busybox-${BUSYBOX_VERSION}.tar.bz2" -O "$CACHE_DIR/busybox-${BUSYBOX_VERSION}.tar.bz2"
        fi
        tar -xjf "$CACHE_DIR/busybox-${BUSYBOX_VERSION}.tar.bz2"
    fi

    step "Building BusyBox"
    cd "$BUSYBOX_DIR"
    if [ ! -f "busybox" ]; then
        make defconfig
        sed -i 's/.*CONFIG_STATIC.*/CONFIG_STATIC=y/' .config
        sed -i 's/CONFIG_TC=y/# CONFIG_TC is not set/' .config
        sed -i 's/CONFIG_FEATURE_USAGE=y/# CONFIG_FEATURE_USAGE is not set/' .config
        sed -i 's/CONFIG_FEATURE_VERBOSE_USAGE=y/# CONFIG_FEATURE_VERBOSE_USAGE is not set/' .config
        sed -i 's/CONFIG_FEATURE_COMPRESS_USAGE=y/# CONFIG_FEATURE_COMPRESS_USAGE is not set/' .config
        sed -i 's/CONFIG_VI=.*/CONFIG_VI=y/' .config
        sed -i 's/CONFIG_MKE2FS=y/# CONFIG_MKE2FS is not set/' .config
        sed -i 's/CONFIG_MKFS_EXT2=y/# CONFIG_MKFS_EXT2 is not set/' .config
        yes "" | make oldconfig
        make -j"$JOBS"
    fi
    make install
    cd "$REPO_DIR"
fi

printf "Download RezzOS kernel? (y/n): "
if [ -t 0 ] && [ -z "${KERNEL_DOWNLOAD:-}" ]; then
    read -r ans
else
    # Non-interactive (CI, pipes): default to downloading unless overridden.
    ans=${KERNEL_DOWNLOAD:-y}
    echo "$ans"
fi
case "$ans" in
    y|Y)
        if [ "$KERNEL_ONLY" = 1 ] && [ -f "$REPO_DIR/bzImage" ] && [ "${FORCE_REBUILD_KERNEL:-0}" = "1" ]; then
            echo "Skipped (kernel is rebuilt from source)."
        else
            echo "Downloading..."
            mkdir -p "$REPO_DIR"
            # Prefer our own kernel build (kernel-edge release, produced by
            # the kernel workflow); fall back to the upstream Rezzev kernel.
            if ! wget -q --tries=1 --timeout=20 -O "$REPO_DIR/bzImage" \
                    "https://github.com/VirusLamber/RezzOS-Workbench/releases/download/kernel-edge/bzImage"; then
                echo "No RezzOS kernel-edge build found, falling back to upstream kernel..."
                rm -f "$REPO_DIR/bzImage"
                wget -q -P "$REPO_DIR/" "https://github.com/Rezzev/RezzOS/releases/download/1.75/bzImage" || {
                    echo "Error: Failed to download bzImage."
                    exit 1
                }
            fi
        fi
        ;;
    n|N)
        echo "Skipped."
        ;;
    *)
        echo "Invalid input. Please enter 'y' or 'n'."
        exit 1
        ;;
esac
 


if [ -f "$REPO_DIR/bzImage" ] && [ "${FORCE_REBUILD_KERNEL:-0}" != "1" ]; then
    log "Using existing bzImage kernel. (Set FORCE_REBUILD_KERNEL=1 to rebuild)"
else
    if [ ! -d "$KERNEL_DIR" ]; then
        step "Downloading kernel ${KERNEL_VERSION}"
        if [ ! -f "$CACHE_DIR/linux-${KERNEL_VERSION}.tar.xz" ]; then
            wget -q "https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-${KERNEL_VERSION}.tar.xz" -O "$CACHE_DIR/linux-${KERNEL_VERSION}.tar.xz"
        fi
        tar -xf "$CACHE_DIR/linux-${KERNEL_VERSION}.tar.xz"
    fi

    step "Building kernel"
    cd "$KERNEL_DIR"
    cp "$REPO_DIR/kernel.config" .config
    cat >> .config << 'KCONF'
CONFIG_VIRTIO_PCI=y
CONFIG_VIRTIO_BLK=y
CONFIG_VIRTIO_NET=y
CONFIG_VIRTIO_CONSOLE=y
CONFIG_DEVTMPFS=y
CONFIG_DEVTMPFS_MOUNT=y
CONFIG_I2C=y
CONFIG_AGP=y
CONFIG_AGP_AMD64=y
CONFIG_AGP_INTEL=y
CONFIG_DRM=y
CONFIG_DRM_KMS_HELPER=y
CONFIG_DRM_DISPLAY_HELPER=y
CONFIG_DRM_BOCHS=y
CONFIG_DRM_VIRTIO_GPU=y
CONFIG_DRM_SIMPLEDRM=y
CONFIG_SYSFB_SIMPLEFB=y
CONFIG_FB=y
CONFIG_FB_VESA=y
CONFIG_FB_SIMPLE=y
CONFIG_FB_EFI=y
CONFIG_FRAMEBUFFER_CONSOLE=y
CONFIG_FRAMEBUFFER_CONSOLE_DETECT_PRIMARY=y
CONFIG_UNIX98_PTYS=y
CONFIG_DEVPTS_MULTIPLE_INSTANCES=y
CONFIG_PM=y
CONFIG_PM_SLEEP=y
CONFIG_SUSPEND=y
CONFIG_HIBERNATION=y
CONFIG_HIBERNATION_SNAPSHOT_DEV=y
CONFIG_ACPI=y
CONFIG_ACPI_SYSTEM_POWER_STATES_SUPPORT=y
CONFIG_FONT_SUPPORT=y
# CONFIG_FONT_AUTOSELECT is not set
CONFIG_FONT_8x16=y
CONFIG_FONT_8x8=y
CONFIG_FONT_6x11=y
CONFIG_FONT_7x14=y
CONFIG_FONT_PEARL_8x8=y
CONFIG_FONT_ACORN_8x8=y
CONFIG_FONT_MINI_4x6=y
CONFIG_FONT_6x10=y
CONFIG_FONT_10x18=y
CONFIG_FONT_SUN8x16=y
CONFIG_FONT_SUN12x22=y
CONFIG_FONT_TER16x32=y
CONFIG_FONT_6x8=y
KCONF
    make olddefconfig
    make -j"$JOBS"
    cp arch/x86/boot/bzImage "$REPO_DIR/bzImage"
    cd "$REPO_DIR"
fi

if [ "$KERNEL_ONLY" = 1 ]; then
    log "Kernel-only build done: bzImage"
    ls -la bzImage
    exit 0
fi

step "Assembling rootfs"
rm -f "$ROOTFS_DIR/usr/bin/font" "$ROOTFS_DIR/usr/bin/rezzfont" "$ROOTFS_DIR/bin/font" "$ROOTFS_DIR/bin/rezzfont" 2>/dev/null || true
[ -d "$ROOTFS_DIR/etc" ] && chmod -R u+w "$ROOTFS_DIR/etc" 2>/dev/null || true
cp -rf --remove-destination etc "$ROOTFS_DIR/"
cp -rf --remove-destination usr "$ROOTFS_DIR/"
[ -d root ] && cp -rf --remove-destination root "$ROOTFS_DIR/" || true
cp -f init "$ROOTFS_DIR/"

cd "$ROOTFS_DIR"
mkdir -p dev proc sys tmp mnt/disk var/log lib usr/lib usr/share/terminfo
mkdir -p etc/runit/runsvdir/default
mkdir -p boot
rm -f boot/rootfs.cpio.gz
cp -f "$REPO_DIR/bzImage" boot/ 2>/dev/null || true
chmod +x init


step "Downloading musl"
MUSL_APK="musl-1.2.5-r4.apk"
if [ ! -s "$CACHE_DIR/$MUSL_APK" ]; then
    rm -f "$CACHE_DIR/$MUSL_APK"
    wget -q "$ALPINE_MAIN/$MUSL_APK" -O "$CACHE_DIR/$MUSL_APK" \
        || { echo "Failed to download $MUSL_APK" >&2; rm -f "$CACHE_DIR/$MUSL_APK"; exit 1; }
fi
mkdir -p /tmp/m
cd /tmp/m
rm -rf ./*
tar -xzf "$CACHE_DIR/$MUSL_APK"
cp lib/ld-musl-x86_64.so.1 "$ROOTFS_DIR/lib/"
cp -r lib/* "$ROOTFS_DIR/lib/"
[ -d usr/lib ] && cp -a usr/lib/* "$ROOTFS_DIR/usr/lib/" || true

step "Downloading Alpine packages (parallel, cached)"
MAIN_GUI="libsm-1.2.4-r4.apk xz-libs-5.8.3-r0.apk dbus-x11-1.14.10-r1.apk dbus-libs-1.14.10-r1.apk libpng-1.6.57-r0.apk libffi-3.4.6-r0.apk mesa-24.0.9-r1.apk harfbuzz-8.5.0-r0.apk wayland-libs-client-1.22.0-r4.apk libgcc-13.2.1_git20240309-r1.apk pcre2-10.43-r0.apk libuuid-2.40.1-r1.apk libice-1.1.1-r6.apk libxdmcp-1.1.5-r1.apk libxt-1.3.0-r5.apk libxxf86vm-1.1.5-r6.apk libxau-1.0.11-r4.apk pango-1.52.2-r0.apk mcookie-2.40.1-r1.apk libxft-2.3.8-r3.apk libeconf-0.6.3-r0.apk libxinerama-1.1.5-r4.apk libpciaccess-0.18.1-r0.apk libxshmfence-1.3.2-r6.apk cairo-1.18.4-r0.apk font-alias-1.0.5-r0.apk brotli-libs-1.1.0-r2.apk font-terminus-4.49.1-r4.apk libmd-1.1.0-r0.apk encodings-1.0.7-r1.apk pixman-0.43.2-r0.apk libblkid-2.40.1-r1.apk font-liberation-2.1.5-r2.apk musl-1.2.5-r4.apk wayland-libs-server-1.22.0-r4.apk libxcb-1.16.1-r0.apk font-dejavu-2.37-r5.apk mkfontscale-1.2.2-r6.apk font-misc-misc-1.1.3-r1.apk libcrypto3-3.3.7-r0.apk udev-init-scripts-35-r1.apk graphite2-1.3.14-r6.apk libstdc++-13.2.1_git20240309-r1.apk libmount-2.40.1-r1.apk libdrm-2.4.120-r0.apk xkeyboard-config-2.41-r0.apk fribidi-1.0.15-r0.apk mesa-gbm-24.0.9-r1.apk mesa-gl-24.0.9-r1.apk hwdata-pci-0.382-r0.apk fontconfig-2.15.0-r1.apk kmod-libs-32-r0.apk freetype-2.13.2-r0.apk nettle-3.10.2-r0.apk libxmu-1.1.4-r2.apk util-macros-1.20.0-r0.apk libbsd-0.12.2-r0.apk libx11-1.8.9-r1.apk libepoxy-1.5.10-r1.apk mesa-glapi-24.0.9-r1.apk zlib-1.3.2-r0.apk tiff-4.6.0t-r0.apk dbus-1.14.10-r1.apk eudev-3.2.14-r2.apk xkbcomp-1.5.0-r0.apk libsharpyuv-1.3.2-r0.apk libxrender-0.9.11-r5.apk libfontenc-1.1.8-r0.apk mesa-egl-24.0.9-r1.apk libjpeg-turbo-3.0.3-r0.apk libxext-1.3.6-r2.apk gdk-pixbuf-2.42.12-r0.apk libbz2-1.0.8-r6.apk libxfixes-6.0.1-r4.apk libintl-0.22.5-r0.apk ncurses-terminfo-base-6.4_p20240420-r2.apk libexpat-2.8.1-r0.apk eudev-libs-3.2.14-r2.apk gmp-6.3.0-r1.apk glib-2.80.5-r0.apk libwebp-1.3.2-r0.apk libxpm-3.5.19-r0.apk libxrandr-1.5.4-r1.apk libxml2-2.12.10-r0.apk zstd-libs-1.5.6-r0.apk cairo-gobject-1.18.4-r0.apk shared-mime-info-2.4-r0.apk libxkbfile-1.1.3-r0.apk font-cursor-misc-1.0.4-r1.apk"
MAIN_PACKAGES="ca-certificates-20261020-r0.apk libeconf-0.6.3-r0.apk zstd-libs-1.5.6-r0.apk xz-libs-5.8.3-r0.apk ncurses-terminfo-base-6.4_p20240420-r2.apk dhcpcd-10.0.6-r1.apk libncursesw-6.4_p20240420-r2.apk libevent-2.1.12-r7.apk tmux-3.4-r1.apk readline-8.2.10-r0.apk bash-5.2.26-r0.apk dropbear-2024.85-r0.apk dropbear-ssh-2024.85-r0.apk zlib-1.3.2-r0.apk musl-dev-1.2.5-r4.apk musl-1.2.5-r4.apk make-4.4.1-r2.apk lua5.3-5.3.6-r6.apk lua5.3-libs-5.3.6-r6.apk linenoise-1.0-r5.apk syslinux-6.04_pre1-r15.apk e2fsprogs-1.47.0-r5.apk e2fsprogs-libs-1.47.0-r5.apk libcom_err-1.47.0-r5.apk dosfstools-4.2-r2.apk sfdisk-2.40.1-r1.apk libfdisk-2.40.1-r1.apk libsmartcols-2.40.1-r1.apk device-mapper-libs-2.03.23-r3.apk cryptsetup-2.7.2-r0.apk cryptsetup-libs-2.7.2-r0.apk popt-1.19-r3.apk json-c-0.17-r0.apk argon2-libs-20190702-r5.apk grub-2.12-r5.apk grub-bios-2.12-r5.apk grub-efi-2.12-r5.apk alsa-lib-1.2.11-r0.apk alsa-utils-1.2.11-r1.apk alsa-ucm-conf-1.2.11-r1.apk libformw-6.4_p20240420-r2.apk libmenuw-6.4_p20240420-r2.apk libpanelw-6.4_p20240420-r2.apk fftw-single-libs-3.3.10-r5.apk nftables-1.0.9-r2.apk"
COMM_GUI="mtdev-1.1.6-r3.apk libinput-libs-1.25.0-r0.apk xorg-server-common-21.1.14-r0.apk xrdb-1.2.2-r0.apk jwm-2.4.3-r0.apk libevdev-1.13.1-r0.apk setxkbmap-1.3.4-r0.apk xinit-1.4.2-r1.apk libxcvt-0.1.2-r0.apk xmodmap-1.0.11-r1.apk xorg-server-21.1.14-r0.apk xf86-video-fbdev-0.5.0-r6.apk xf86-video-vesa-2.6.0-r4.apk librsvg-2.58.5-r0.apk xauth-1.1.3-r0.apk xf86-input-libinput-1.4.0-r1.apk libxfont2-2.0.6-r4.apk"
COMMUNITY_PACKAGES="runit-2.1.2-r7.apk neatvi-15-r0.apk sudo-1.9.15_p5-r0.apk iwd-2.17-r0.apk exfatprogs-1.2.2-r0.apk "
EDGE_COMMUNITY_PACKAGES="gtksourceview-3.24.11-r5.apk"
FIRMWARE_PACKAGES="linux-firmware-ath10k-20240811-r0.apk linux-firmware-rtlwifi-20240811-r0.apk linux-firmware-brcm-20240811-r0.apk linux-firmware-ath11k-20240811-r0.apk linux-firmware-mediatek-20240811-r0.apk linux-firmware-intel-20240811-r0.apk linux-firmware-amdgpu-20240811-r0.apk linux-firmware-radeon-20240811-r0.apk linux-firmware-nvidia-20240811-r0.apk"
# Workbench stays leaner: common Wi-Fi firmware (Broadcom/Qualcomm/MediaTek/Intel).
FIRMWARE_PACKAGES_WORKBENCH="linux-firmware-brcm-20240811-r0.apk linux-firmware-ath11k-20240811-r0.apk linux-firmware-mediatek-20240811-r0.apk linux-firmware-intel-20240811-r0.apk"

if [ "$WORKBENCH" = 1 ]; then
    MAIN_GUI=""
    COMM_GUI=""
    EDGE_COMMUNITY_PACKAGES=""
    MAIN_PACKAGES=$(printf '%s\n' $MAIN_PACKAGES | grep -vE '^(grub|grub-bios|grub-efi|syslinux)-' | tr '\n' ' ')
    FIRMWARE_PACKAGES="$FIRMWARE_PACKAGES_WORKBENCH"
fi

fetch_missing_apk() {
    local base="$1" pkg="$2"
    if [ ! -s "$CACHE_DIR/$pkg" ]; then
        rm -f "$CACHE_DIR/$pkg"
        wget -q -c --tries=5 --timeout=60 "$base/$pkg" -O "$CACHE_DIR/$pkg" || { echo "Failed to download $pkg" >&2; exit 1; }
    fi
}
export -f fetch_missing_apk
export CACHE_DIR

log "Downloading Alpine packages in parallel (DL_JOBS=$DL_JOBS)"
{
    for pkg in $MAIN_PACKAGES $MAIN_GUI; do echo "$ALPINE_MAIN $pkg"; done
    for pkg in $COMMUNITY_PACKAGES $COMM_GUI; do echo "$ALPINE_COMMUNITY $pkg"; done
    for pkg in $EDGE_COMMUNITY_PACKAGES; do echo "$ALPINE_EDGE_COMMUNITY $pkg"; done
    for pkg in $FIRMWARE_PACKAGES; do echo "$ALPINE_MAIN $pkg"; done
    if [ "$WORKBENCH" != 1 ]; then
        echo "$ALPINE_MAIN linux-firmware-other-20240811-r0.apk"
    fi
} | xargs -P "$DL_JOBS" -n 2 bash -c 'fetch_missing_apk "$@"' _

for pkg in $MAIN_PACKAGES $MAIN_GUI; do
    [ -s "$CACHE_DIR/$pkg" ] || { echo "Missing $pkg in dl_cache" >&2; exit 1; }
    mkdir -p /tmp/p
    cd /tmp/p
    rm -rf ./*
    tar -xzf "$CACHE_DIR/$pkg" 2>/dev/null
    [ -d usr ] && cp -a usr/* "$ROOTFS_DIR/usr/" 2>/dev/null || true
    [ -d bin ] && cp -a bin/* "$ROOTFS_DIR/bin/" 2>/dev/null || true
    [ -d sbin ] && cp -a sbin/* "$ROOTFS_DIR/sbin/" 2>/dev/null || true
    [ -d lib ] && cp -a lib/* "$ROOTFS_DIR/lib/" 2>/dev/null || true
    [ -d etc ] && cp -a etc/* "$ROOTFS_DIR/etc/" 2>/dev/null || true
    [ -d var ] && cp -a var/* "$ROOTFS_DIR/var/" 2>/dev/null || true
    [ -d share ] && cp -a share/* "$ROOTFS_DIR/usr/share/" 2>/dev/null || true
done

for pkg in $COMMUNITY_PACKAGES $COMM_GUI; do
    [ -s "$CACHE_DIR/$pkg" ] || { echo "Missing $pkg in dl_cache" >&2; exit 1; }
    mkdir -p /tmp/p
    cd /tmp/p
    rm -rf ./*
    tar -xzf "$CACHE_DIR/$pkg" 2>/dev/null
    [ -d usr ] && cp -a usr/* "$ROOTFS_DIR/usr/" 2>/dev/null || true
    [ -d sbin ] && cp -a sbin/* "$ROOTFS_DIR/sbin/" 2>/dev/null || true
    [ -d bin ] && cp -a bin/* "$ROOTFS_DIR/bin/" 2>/dev/null || true
    [ -d lib ] && cp -a lib/* "$ROOTFS_DIR/lib/" 2>/dev/null || true
    [ -d etc ] && cp -a etc/* "$ROOTFS_DIR/etc/" 2>/dev/null || true
    [ -d var ] && cp -a var/* "$ROOTFS_DIR/var/" 2>/dev/null || true
    [ -d share ] && cp -a share/* "$ROOTFS_DIR/usr/share/" 2>/dev/null || true
done

for pkg in $EDGE_COMMUNITY_PACKAGES; do
    [ -s "$CACHE_DIR/$pkg" ] || { echo "Missing $pkg in dl_cache" >&2; exit 1; }
    mkdir -p /tmp/p
    cd /tmp/p
    rm -rf ./*
    tar -xzf "$CACHE_DIR/$pkg" 2>/dev/null
    [ -d usr ] && cp -a usr/* "$ROOTFS_DIR/usr/" 2>/dev/null || true
    [ -d sbin ] && cp -a sbin/* "$ROOTFS_DIR/sbin/" 2>/dev/null || true
    [ -d bin ] && cp -a bin/* "$ROOTFS_DIR/bin/" 2>/dev/null || true
    [ -d lib ] && cp -a lib/* "$ROOTFS_DIR/lib/" 2>/dev/null || true
    [ -d etc ] && cp -a etc/* "$ROOTFS_DIR/etc/" 2>/dev/null || true
done

for pkg in $FIRMWARE_PACKAGES; do
    [ -s "$CACHE_DIR/$pkg" ] || { echo "Missing $pkg in dl_cache" >&2; exit 1; }
    mkdir -p /tmp/p
    cd /tmp/p
    rm -rf ./*
    tar -xzf "$CACHE_DIR/$pkg"
    [ -d lib ] && cp -a lib/* "$ROOTFS_DIR/lib/" 2>/dev/null || true
done

if [ "$WORKBENCH" != 1 ]; then
[ -s "$CACHE_DIR/linux-firmware-other-20240811-r0.apk" ] || { echo "Missing linux-firmware-other in dl_cache" >&2; exit 1; }
rm -rf /tmp/p && mkdir -p /tmp/p && cd /tmp/p
tar -xzf "$CACHE_DIR/linux-firmware-other-20240811-r0.apk"
cp lib/firmware/iwlwifi-* "$ROOTFS_DIR/lib/firmware/" 2>/dev/null || true
cd "$REPO_DIR"

manifest=/tmp/p/iwl-manifest
: > "$manifest"
for f in "$ROOTFS_DIR"/lib/firmware/iwlwifi-*.ucode; do
    [ -e "$f" ] || continue
    b=${f##*/}; b=${b%.ucode}
    case ${b##*-} in ''|*[!0-9]*) continue ;; esac
    printf '%s %s %s\n' "${b%-*}" "${b##*-}" "$f" >> "$manifest"
done
LC_ALL=C sort -k1,1 -k2,2rn "$manifest" | awk 'c[$1]++ >= 2 {print $3}' > /tmp/p/iwl-drop
if [ -s /tmp/p/iwl-drop ]; then
    xargs rm -f < /tmp/p/iwl-drop
    echo "Firmware diet: dropped $(wc -l < /tmp/p/iwl-drop) old iwlwifi revisions"
fi
rm -rf "$ROOTFS_DIR/lib/firmware/ath10k/WCN3990/hw1.0/qcm2290"
fi

step "Installing GUI apps and dependencies using apk.static"
if [ ! -s "$CACHE_DIR/apk-tools-static.apk" ]; then
    wget -q --tries=5 --timeout=60 "https://dl-cdn.alpinelinux.org/alpine/v3.20/main/x86_64/apk-tools-static-2.14.15-r0.apk" -O "$CACHE_DIR/apk-tools-static.apk" || true
fi
tar -xzf "$CACHE_DIR/apk-tools-static.apk" sbin/apk.static 2>/dev/null || true
chmod +x sbin/apk.static 2>/dev/null || true
if [ ! -x sbin/apk.static ]; then
    echo "apk-tools-static.apk missing or unreadable; cannot install guest packages." >&2
    exit 1
fi

[ -d "$ROOTFS_DIR/etc" ] && chmod -R u+w "$ROOTFS_DIR/etc" 2>/dev/null || true
[ -d "$ROOTFS_DIR/usr" ] && chmod -R u+w "$ROOTFS_DIR/usr" 2>/dev/null || true
[ -d "$ROOTFS_DIR/lib" ] && chmod -R u+w "$ROOTFS_DIR/lib" 2>/dev/null || true
[ -d "$ROOTFS_DIR/bin" ] && chmod -R u+w "$ROOTFS_DIR/bin" 2>/dev/null || true
[ -d "$ROOTFS_DIR/sbin" ] && chmod -R u+w "$ROOTFS_DIR/sbin" 2>/dev/null || true

if [ -f sbin/apk.static ]; then
    mkdir -p "$ROOTFS_DIR/etc/apk" "$ROOTFS_DIR/lib/apk/db" "$ROOTFS_DIR/var/cache/apk"
    touch "$ROOTFS_DIR/etc/apk/world"

    fakeroot ./sbin/apk.static --root "$ROOTFS_DIR" --initdb -X https://dl-cdn.alpinelinux.org/alpine/v3.20/main -X https://dl-cdn.alpinelinux.org/alpine/v3.20/community --allow-untrusted add

    fakeroot ./sbin/apk.static --root "$ROOTFS_DIR" -X https://dl-cdn.alpinelinux.org/alpine/v3.20/main -X https://dl-cdn.alpinelinux.org/alpine/v3.20/community --allow-untrusted update

    if [ "$WORKBENCH" = 1 ]; then
        log "Installing workbench toolchain + minimal X desktop"
        rm -f "$ROOTFS_DIR/usr/bin/ssh"
        fakeroot ./sbin/apk.static --root "$ROOTFS_DIR" -X https://dl-cdn.alpinelinux.org/alpine/v3.20/main -X https://dl-cdn.alpinelinux.org/alpine/v3.20/community --allow-untrusted --no-scripts add gcc musl-dev zlib-dev make git openssh helix xorg-server jwm xinit xauth setxkbmap xf86-video-vesa font-dejavu udev xf86-input-libinput libx11-dev libxft-dev libxcomposite-dev libxdamage-dev tar libc6-compat libstdc++ bluez picom grub grub-bios grub-efi rsync
        : > "$ROOTFS_DIR/etc/workbench"
    elif [ "$LXQT" = 1 ]; then
        log "Installing LXQt desktop (lxqt-desktop metapackage)"
        fakeroot ./sbin/apk.static --root "$ROOTFS_DIR" -X https://dl-cdn.alpinelinux.org/alpine/v3.20/main -X https://dl-cdn.alpinelinux.org/alpine/v3.20/community --allow-untrusted --no-scripts add lxqt-desktop numix-icon-theme-circle numix-themes-openbox numix-themes-gtk2 numix-themes-gtk3 kvantum kvantum-themes kvantum-theme-adapta cups cups-filters ghostscript hplip system-config-printer pulseaudio pulseaudio-alsa pavucontrol connman blueman feh scrot zenity helix rofi menu-cache dillo xrandr font-inter font-jetbrains-mono simple-scan sane-backends simplescreenrecorder maim rsync clipboard
        # lxqt-session ships no default WM; without window_manager= in
        # session.conf it stalls on the WM picker and never starts the panel.
        if [ -f "$ROOTFS_DIR/usr/share/lxqt/session.conf" ]; then
            sed -i '0,/^\[General\]/s//[General]\nwindow_manager=openbox/' "$ROOTFS_DIR/usr/share/lxqt/session.conf"
        fi
        # Modern theme defaults: Numix icons, Kvantum Qt style, Numix WM/GTK.
        LXQT_CONF="$ROOTFS_DIR/usr/share/lxqt/lxqt.conf"
        if [ -f "$LXQT_CONF" ]; then
            sed -i -e 's/^icon_theme=breeze$/icon_theme=Numix-Circle/' \
                   -e 's/^style=Fusion$/style=kvantum/' \
                   -e 's/^theme=Clearlooks$/theme=Numix/' "$LXQT_CONF"
            # Session UI font: Inter (installed above).
            grep -q '^font=' "$LXQT_CONF" \
                && sed -i 's|^font=.*|font=Inter,10,-1,5,50,0,0,0,0,0|' "$LXQT_CONF" \
                || sed -i '0,/^\[General\]/s//[General]\nfont=Inter,10,-1,5,50,0,0,0,0,0/' "$LXQT_CONF"
        fi
        OBRC="$ROOTFS_DIR/etc/xdg/openbox/rc.xml"
        if [ -f "$OBRC" ]; then
            sed -i 's|<name>Clearlooks</name>|<name>Numix</name>|' "$OBRC"
        fi
        # Add the network applet to the default LXQt panel.
        PANEL_CONF="$ROOTFS_DIR/usr/share/lxqt/panel.conf"
        if [ -f "$PANEL_CONF" ]; then
            sed -i 's|^plugins=\(.*\)$|plugins=\1,network|' "$PANEL_CONF"
            printf '\n[network]\ntype=network\nalignment=Right\n' >> "$PANEL_CONF"
        fi
        # LXQt-only runit services (printing, connman networking, night light).
        mkdir -p "$ROOTFS_DIR/etc/runit/runsvdir/default"
        for svc in cups connman nightlight; do
            ln -sfn "/etc/sv/$svc" "$ROOTFS_DIR/etc/runit/runsvdir/default/$svc"
        done
        : > "$ROOTFS_DIR/etc/lxqt-desktop"
        # Sharku the mascot on the live user's desktop.
        mkdir -p "$ROOTFS_DIR/home/user/Desktop"
        if [ -f "$REPO_DIR/usr/share/rezzos/sharku.png" ]; then
            cp -f "$REPO_DIR/usr/share/rezzos/sharku.png" "$ROOTFS_DIR/home/user/Desktop/Sharku.png"
            chmod 644 "$ROOTFS_DIR/home/user/Desktop/Sharku.png"
        fi
        # Enable every installed SANE backend (apk runs with --no-scripts,
        # so sane's post-install never writes dll.conf for us).
        if [ -d "$ROOTFS_DIR/usr/lib/sane" ]; then
            mkdir -p "$ROOTFS_DIR/etc/sane.d"
            : > "$ROOTFS_DIR/etc/sane.d/dll.conf"
            for so in "$ROOTFS_DIR"/usr/lib/sane/*.so; do
                [ -e "$so" ] || continue
                basename "$so" .so >> "$ROOTFS_DIR/etc/sane.d/dll.conf"
            done
        fi
        chmod 755 "$ROOTFS_DIR/home" "$ROOTFS_DIR/home/user" "$ROOTFS_DIR/home/user/Desktop" 2>/dev/null || true
    else
        fakeroot ./sbin/apk.static --root "$ROOTFS_DIR" -X https://dl-cdn.alpinelinux.org/alpine/v3.20/main -X https://dl-cdn.alpinelinux.org/alpine/v3.20/community --allow-untrusted --no-scripts add feh scrot zenity helix rofi menu-cache gvfs gcc dillo dunst rsync
    fi

    # Trim firmware blobs the desktop never loads on x86 (ARM phone SoCs,
    # IPU camera sensors, ICE NICs, CATPT crypto) plus stock LXQt
    # wallpapers we don't ship. Frees ~80 MB of the live RAM disk.
    rm -rf "$ROOTFS_DIR/lib/firmware/mediatek" \
           "$ROOTFS_DIR/lib/firmware/intel/ipu" \
           "$ROOTFS_DIR/lib/firmware/intel/vsc" \
           "$ROOTFS_DIR/lib/firmware/intel/ish" \
           "$ROOTFS_DIR/lib/firmware/intel/ice" \
           "$ROOTFS_DIR/lib/firmware/intel/catpt" \
           "$ROOTFS_DIR/lib/firmware/intel/avs" 2>/dev/null || true
    if [ "$LXQT" = 1 ]; then
        find "$ROOTFS_DIR/usr/share/lxqt/wallpapers" -type f \
            ! -name 'rezzos-dark.png' ! -name 'sharku-*.jpg' -delete 2>/dev/null || true
    fi
fi

cp -f "$BUSYBOX_DIR/busybox" "$ROOTFS_DIR/bin/busybox" 2>/dev/null || true
rm -f "$ROOTFS_DIR/usr/bin/runsv" "$ROOTFS_DIR/usr/bin/runsvdir" "$ROOTFS_DIR/usr/bin/runsvchdir" "$ROOTFS_DIR/usr/bin/sv" "$ROOTFS_DIR/usr/bin/svlogd" "$ROOTFS_DIR/usr/bin/chpst" "$ROOTFS_DIR/usr/bin/utmpset"

chmod +x "$ROOTFS_DIR/usr/bin/"* 2>/dev/null || true
chmod +x "$ROOTFS_DIR/bin/"* 2>/dev/null || true

rm -f "$ROOTFS_DIR/usr/bin/font" "$ROOTFS_DIR/usr/bin/rezzfont" "$ROOTFS_DIR/bin/font" "$ROOTFS_DIR/bin/rezzfont" 2>/dev/null || true
[ -d "$ROOTFS_DIR/etc" ] && chmod -R u+w "$ROOTFS_DIR/etc" 2>/dev/null || true
[ -d "$ROOTFS_DIR/usr" ] && chmod -R u+w "$ROOTFS_DIR/usr" 2>/dev/null || true
cp -a "$REPO_DIR/usr/"* "$ROOTFS_DIR/usr/" 2>/dev/null || true
cp -a "$REPO_DIR/etc/"* "$ROOTFS_DIR/etc/" 2>/dev/null || true
chmod 755 "$ROOTFS_DIR/usr/libexec/rezz-resolv" "$ROOTFS_DIR/usr/lib/dhcpcd/dhcpcd-hooks/25-rezz-dns" 2>/dev/null || true
[ -d "$REPO_DIR/root" ] && cp -a "$REPO_DIR/root/"* "$ROOTFS_DIR/root/" 2>/dev/null || true

# Installer backend shared by the GTK rezzinstall and the disk-install CLI.
mkdir -p "$ROOTFS_DIR/usr/share/rezzos"
if [ -f "$REPO_DIR/src/rezzinstall-backend.sh" ]; then
    cp -f "$REPO_DIR/src/rezzinstall-backend.sh" "$ROOTFS_DIR/usr/share/rezzos/rezzinstall-backend.sh"
    chmod 755 "$ROOTFS_DIR/usr/share/rezzos/rezzinstall-backend.sh"
fi

for f in "$ROOTFS_DIR"/usr/bin/* "$ROOTFS_DIR"/usr/sbin/*; do
    [ -L "$f" ] && continue
    [ -f "$f" ] || continue
    [ "$(wc -c < "$f" 2>/dev/null)" -lt 64 ] || continue
    t=$(cat "$f" 2>/dev/null)
    case "$t" in
        */busybox) rm -f "$f"; ln -s "$t" "$f" ;;
    esac
done

for f in "$ROOTFS_DIR"/etc/runit/runsvdir/default/*; do
    [ -L "$f" ] && continue
    [ -f "$f" ] || continue
    [ "$(wc -c < "$f" 2>/dev/null)" -lt 160 ] || continue
    t=$(cat "$f" 2>/dev/null)
    case "$t" in
        /etc/sv/*) rm -f "$f"; ln -s "$t" "$f" ;;
    esac
done

if [ "$WORKBENCH" = 1 ]; then
    rm -f "$ROOTFS_DIR/etc/runit/runsvdir/default/dbus"
    rm -f "$ROOTFS_DIR/etc/X11/xorg.conf.d/20-vesa.conf"
    rm -f "$ROOTFS_DIR/usr/share/wallpaper.jpg"
    if [ -f "$ROOTFS_DIR/etc/profile" ]; then
        sed -i "/^alias config=/d; /^alias rezzcontrol=/d" "$ROOTFS_DIR/etc/profile"
    fi
fi

chmod 600 "$ROOTFS_DIR/etc/shadow" 2>/dev/null || true
chmod 644 "$ROOTFS_DIR/etc/passwd" "$ROOTFS_DIR/etc/group" 2>/dev/null || true
chmod 440 "$ROOTFS_DIR/etc/sudoers" 2>/dev/null || true
chmod 700 "$ROOTFS_DIR/root" 2>/dev/null || true
chmod 600 "$ROOTFS_DIR/root/.ssh/authorized_keys" "$ROOTFS_DIR/root/.bashrc" "$ROOTFS_DIR/root/.bash_profile" 2>/dev/null || true
chmod 644 "$ROOTFS_DIR/etc/profile" "$ROOTFS_DIR/etc/rezzos-shell.sh" "$ROOTFS_DIR/etc/skel/.bashrc" "$ROOTFS_DIR/etc/skel/.bash_profile" 2>/dev/null || true
chmod 644 "$ROOTFS_DIR/etc/fastfetch/config.jsonc" "$ROOTFS_DIR/usr/share/rezzos-workbench/fastfetch-logo.txt" 2>/dev/null || true
chmod 755 "$ROOTFS_DIR/usr/bin/rezzbench" 2>/dev/null || true
chmod 755 "$ROOTFS_DIR/usr/bin/rezz"* "$ROOTFS_DIR/usr/bin/help" 2>/dev/null || true
chmod 755 "$ROOTFS_DIR/init" 2>/dev/null || true
find "$ROOTFS_DIR/etc/sv" "$ROOTFS_DIR/etc/runit/runsvdir" -type f -name run -exec chmod 755 {} + 2>/dev/null || true

if [ -f "$REPO_DIR/src/setconsolefont.c" ]; then
    log "Compiling setconsolefont"
    gcc -O2 -static "$REPO_DIR/src/setconsolefont.c" \
        -o "$ROOTFS_DIR/usr/bin/setconsolefont"
    chmod +x "$ROOTFS_DIR/usr/bin/setconsolefont"
fi

if [ "$WORKBENCH" != 1 ] && [ -f "$REPO_DIR/src/rezzconfig.c" ]; then
    if pkg-config --exists gtk+-3.0 2>/dev/null; then
        log "Compiling rezzconfig"
        gcc -O2 -Wall -Wextra "$REPO_DIR/src/rezzconfig.c" \
            $(pkg-config --cflags --libs gtk+-3.0) \
            -o "$ROOTFS_DIR/usr/bin/rezzconfig"
        chmod +x "$ROOTFS_DIR/usr/bin/rezzconfig"
    else
        echo "Skipping rezzconfig: install gtk+3.0-dev pkgconfig to build it" >&2
    fi
fi

if [ -f "$REPO_DIR/src/rcomp.c" ]; then
    if [ "$WORKBENCH" = 1 ]; then
        log "Compiling rcomp (workbench)"
        mkdir -p "$ROOTFS_DIR/usr/src"
        cp -f "$REPO_DIR/src/rcomp.c" "$ROOTFS_DIR/usr/src/rcomp.c"
        chroot "$ROOTFS_DIR" /usr/bin/gcc -O2 -Wall -Wextra -s /usr/src/rcomp.c \
            -o /usr/bin/rcomp -lX11 -lXcomposite -lXdamage -lXfixes -lXrender -lm
        rm -f "$ROOTFS_DIR/usr/src/rcomp.c"
        chmod +x "$ROOTFS_DIR/usr/bin/rcomp"
    elif pkg-config --exists gtk+-3.0 2>/dev/null; then
        log "Compiling rcomp"
        gcc -O2 -Wall -Wextra "$REPO_DIR/src/rcomp.c" \
            $(pkg-config --cflags --libs gtk+-3.0) \
            -lX11 -lXcomposite -lXdamage -lXfixes -lXrender -lm \
            -o "$ROOTFS_DIR/usr/bin/rcomp"
        chmod +x "$ROOTFS_DIR/usr/bin/rcomp"
    else
        echo "Skipping Rcomp" >&2
    fi
fi


if [ "$WORKBENCH" != 1 ] && [ -f "$REPO_DIR/src/rezzinstall.c" ]; then
    if [ -f "$REPO_DIR/src/rezzinstall-backend.sh" ]; then
        awk '{ gsub(/\\/,"\\\\"); gsub(/"/,"\\\""); print "\"" $0 "\\n\"" }' \
            "$REPO_DIR/src/rezzinstall-backend.sh" > "$REPO_DIR/src/backend_script.inc"
    fi
    if pkg-config --exists gtk+-3.0 2>/dev/null; then
        log "Compiling installer"
        gcc -O2 -Wall -Wextra "$REPO_DIR/src/rezzinstall.c" \
            $(pkg-config --cflags --libs gtk+-3.0) \
            -o "$ROOTFS_DIR/usr/bin/rezzinstall"
        chmod +x "$ROOTFS_DIR/usr/bin/rezzinstall"
        ln -sf rezzinstall "$ROOTFS_DIR/usr/bin/installer" 2>/dev/null || true
    else
        echo "Skipping installer: install gtk+3.0-dev pkgconfig to build it" >&2
    fi
fi

if [ "$WORKBENCH" != 1 ] && [ -f "$REPO_DIR/src/rezzabout.c" ]; then
    if pkg-config --exists gtk+-3.0 2>/dev/null; then
        log "Compiling rezzabout"
        gcc -O2 -Wall -Wextra "$REPO_DIR/src/rezzabout.c" \
            $(pkg-config --cflags --libs gtk+-3.0) \
            -o "$ROOTFS_DIR/usr/bin/rezzabout"
        chmod +x "$ROOTFS_DIR/usr/bin/rezzabout"
        ln -sf rezzabout "$ROOTFS_DIR/usr/bin/about" 2>/dev/null || true
    fi
fi

if [ -f "$REPO_DIR/src/rtop.c" ]; then
    log "Compiling rtop"
    gcc -O2 -static "$REPO_DIR/src/rtop.c" \
        -o "$ROOTFS_DIR/usr/bin/rtop"
    chmod +x "$ROOTFS_DIR/usr/bin/rtop"
fi

if [ "$WORKBENCH" = 1 ] && [ -f "$REPO_DIR/src/rterm.c" ]; then
    log "Compiling rterm (workbench)"
    mkdir -p "$ROOTFS_DIR/usr/src"
    cp -f "$REPO_DIR/src/rterm.c" "$ROOTFS_DIR/usr/src/rterm.c"
    rterm_cflags=$(chroot "$ROOTFS_DIR" pkg-config --cflags --libs x11 xft)
    chroot "$ROOTFS_DIR" /usr/bin/gcc -Wall -Wextra -O2 -s /usr/src/rterm.c \
        -o /usr/bin/rterm $rterm_cflags -lutil
    rm -f "$ROOTFS_DIR/usr/src/rterm.c"
    chmod +x "$ROOTFS_DIR/usr/bin/rterm"
elif [ "$WORKBENCH" != 1 ] && [ -f "$REPO_DIR/src/rterm.c" ]; then
    log "Compiling rterm"
    gcc -Wall -Wextra -O2 -s \
        "$REPO_DIR/src/rterm.c" \
        -o "$ROOTFS_DIR/usr/bin/rterm" \
        $(pkg-config --cflags --libs x11 xft)
    chmod +x "$ROOTFS_DIR/usr/bin/rterm"
fi

if [ "$WORKBENCH" = 1 ] && [ -f "$REPO_DIR/src/rezzlogin.c" ]; then
    log "Compiling rezzlogin (workbench)"
    mkdir -p "$ROOTFS_DIR/usr/src"
    cp -f "$REPO_DIR/src/rezzlogin.c" "$ROOTFS_DIR/usr/src/rezzlogin.c"
    rezzlogin_cflags=$(chroot "$ROOTFS_DIR" pkg-config --cflags --libs x11 xft)
    chroot "$ROOTFS_DIR" /usr/bin/gcc -Wall -Wextra -O2 -s /usr/src/rezzlogin.c \
        -o /usr/bin/rezzlogin $rezzlogin_cflags
    rm -f "$ROOTFS_DIR/usr/src/rezzlogin.c"
    chmod +x "$ROOTFS_DIR/usr/bin/rezzlogin"
fi

if [ "$WORKBENCH" = 1 ] && [ -f "$REPO_DIR/src/rfiles.c" ]; then
    log "Compiling rfiles (workbench)"
    mkdir -p "$ROOTFS_DIR/usr/src"
    cp -f "$REPO_DIR/src/rfiles.c" "$ROOTFS_DIR/usr/src/rfiles.c"
    rfiles_cflags=$(chroot "$ROOTFS_DIR" pkg-config --cflags --libs x11 xft)
    chroot "$ROOTFS_DIR" /usr/bin/gcc -Wall -Wextra -O2 -s /usr/src/rfiles.c \
        -o /usr/bin/rfiles $rfiles_cflags
    rm -f "$ROOTFS_DIR/usr/src/rfiles.c"
    chmod +x "$ROOTFS_DIR/usr/bin/rfiles"
elif [ "$WORKBENCH" != 1 ] && [ -f "$REPO_DIR/src/rfiles.c" ]; then
    log "Compiling rfiles"
    gcc -Wall -Wextra -O2 -s \
        "$REPO_DIR/src/rfiles.c" \
        -o "$ROOTFS_DIR/usr/bin/rfiles" \
        $(pkg-config --cflags --libs x11 xft)
    chmod +x "$ROOTFS_DIR/usr/bin/rfiles"
fi

if [ "$WORKBENCH" = 1 ] && [ -f "$REPO_DIR/src/rezzfb.c" ]; then
    log "Compiling rezzfb (workbench)"
    mkdir -p "$ROOTFS_DIR/usr/src"
    cp -f "$REPO_DIR/src/rezzfb.c" "$REPO_DIR/src/font8x13.h" "$ROOTFS_DIR/usr/src/"
    chroot "$ROOTFS_DIR" /usr/bin/gcc -Wall -Wextra -O2 -s /usr/src/rezzfb.c \
        -o /usr/bin/rezzfb -lz
    rm -f "$ROOTFS_DIR/usr/src/rezzfb.c" "$ROOTFS_DIR/usr/src/font8x13.h"
    chmod +x "$ROOTFS_DIR/usr/bin/rezzfb"
fi



step "Downloading rezz-utils and apk"
REZZVIEW_URL="https://github.com/neko-qt/rezzview/releases/download/1.1.0/rezzview-musl"
if [ ! -f "$CACHE_DIR/rezzview-musl" ]; then
    wget -q "$REZZVIEW_URL" -O "$CACHE_DIR/rezzview-musl" || { echo "Failed to download rezzview"; exit 1; }
fi
cp -f "$CACHE_DIR/rezzview-musl" "$ROOTFS_DIR/usr/bin/rezzview"
chmod +x "$ROOTFS_DIR/usr/bin/rezzview"

APK_URL="https://dl-cdn.alpinelinux.org/alpine/v3.20/main/x86_64/apk-tools-static-2.14.15-r0.apk"
APK_FILE="$CACHE_DIR/apk-tools-static-2.14.15-r0.apk"

if [ ! -f "$APK_FILE" ]; then
    echo "Downloading apk-tools-static..."
    wget -q "$APK_URL" -O "$APK_FILE" || { echo "Failed to download apk"; exit 1; }
fi

tar -xzf "$APK_FILE" -C "$CACHE_DIR" sbin/apk.static
cp -f "$CACHE_DIR/sbin/apk.static" "$ROOTFS_DIR/usr/bin/apk"
chmod +x "$ROOTFS_DIR/usr/bin/apk"

mkdir -p "$ROOTFS_DIR/etc/apk"
echo "x86_64" > "$ROOTFS_DIR/etc/apk/arch"
echo "https://dl-cdn.alpinelinux.org/alpine/v3.20/main" > "$ROOTFS_DIR/etc/apk/repositories"
echo "https://dl-cdn.alpinelinux.org/alpine/v3.20/community" >> "$ROOTFS_DIR/etc/apk/repositories"

"$ROOTFS_DIR/usr/bin/apk" --root "$ROOTFS_DIR" --arch x86_64 \
    -X https://dl-cdn.alpinelinux.org/alpine/v3.20/main \
    -X https://dl-cdn.alpinelinux.org/alpine/v3.20/community \
    --allow-untrusted update

"$ROOTFS_DIR/usr/bin/apk" --root "$ROOTFS_DIR" --arch x86_64 \
    -X https://dl-cdn.alpinelinux.org/alpine/v3.20/main \
    --allow-untrusted add alpine-keys

chmod +x "$ROOTFS_DIR/usr/bin/"* 2>/dev/null || true
chmod +x "$ROOTFS_DIR/usr/share/udhcpc/default.script" 2>/dev/null || true
find "$ROOTFS_DIR/etc/runit/runsvdir" -type f -exec chmod +x {} + 2>/dev/null || true
find "$ROOTFS_DIR/etc/sv" -type f -exec chmod +x {} + 2>/dev/null || true

[ -f "$ROOTFS_DIR/usr/bin/nano" ] && ln -sf /usr/bin/nano "$ROOTFS_DIR/bin/nano" 2>/dev/null || true
[ -f "$ROOTFS_DIR/usr/bin/nano" ] && ln -sf /usr/bin/nano "$ROOTFS_DIR/bin/notepad" 2>/dev/null || true
if [ -f "$ROOTFS_DIR/usr/bin/neatvi" ]; then
    ln -sf /usr/bin/neatvi "$ROOTFS_DIR/bin/vi" 2>/dev/null || true
    ln -sf /usr/bin/neatvi "$ROOTFS_DIR/usr/bin/vi" 2>/dev/null || true
fi

if [ -f "$ROOTFS_DIR/etc/X11/xinit/xinitrc" ]; then
    chmod +x "$ROOTFS_DIR/etc/X11/xinit/xinitrc" 2>/dev/null || true
    [ ! -f "$ROOTFS_DIR/root/.xinitrc" ] && cp -f "$ROOTFS_DIR/etc/X11/xinit/xinitrc" "$ROOTFS_DIR/root/.xinitrc" 2>/dev/null || true
fi
[ -f "$ROOTFS_DIR/root/.xinitrc" ] && chmod +x "$ROOTFS_DIR/root/.xinitrc" 2>/dev/null || true
[ -f "$ROOTFS_DIR/usr/bin/st" ] && ln -sf /usr/bin/st "$ROOTFS_DIR/usr/bin/xterm" 2>/dev/null || true

[ -f "$ROOTFS_DIR/usr/bin/font" ] && ln -sf /usr/bin/font "$ROOTFS_DIR/bin/font" 2>/dev/null || true
[ -f "$ROOTFS_DIR/usr/bin/font" ] && ln -sf /usr/bin/font "$ROOTFS_DIR/usr/bin/rezzfont" 2>/dev/null || true
[ -f "$ROOTFS_DIR/usr/bin/font" ] && ln -sf /usr/bin/font "$ROOTFS_DIR/bin/rezzfont" 2>/dev/null || true

[ -f "$ROOTFS_DIR/usr/bin/rezzconfig" ] && ln -sf /usr/bin/rezzconfig "$ROOTFS_DIR/usr/bin/config" 2>/dev/null || true
[ -f "$ROOTFS_DIR/usr/bin/rezzconfig" ] && ln -sf /usr/bin/rezzconfig "$ROOTFS_DIR/bin/config" 2>/dev/null || true

[ -f "$ROOTFS_DIR/usr/bin/rezzinstall" ] && ln -sf /usr/bin/rezzinstall "$ROOTFS_DIR/usr/bin/install-rezzos" 2>/dev/null || true
[ -f "$ROOTFS_DIR/usr/bin/rezzinstall" ] && ln -sf /usr/bin/rezzinstall "$ROOTFS_DIR/sbin/rezzinstall" 2>/dev/null || true
[ -f "$ROOTFS_DIR/usr/bin/rezzkeymap" ] && ln -sf /usr/bin/rezzkeymap "$ROOTFS_DIR/usr/bin/keymap" 2>/dev/null || true

if [ -f "$ROOTFS_DIR/usr/bin/sudo" ]; then
    chmod 4755 "$ROOTFS_DIR/usr/bin/sudo" 2>/dev/null || true
    ln -sf /usr/bin/sudo "$ROOTFS_DIR/bin/sudo" 2>/dev/null || true
    [ -f "$ROOTFS_DIR/etc/sudoers" ] && chmod 0440 "$ROOTFS_DIR/etc/sudoers" 2>/dev/null || true
fi

ln -sf /usr/bin/shutdown "$ROOTFS_DIR/sbin/shutdown" 2>/dev/null || true
ln -sf /usr/bin/poweroff "$ROOTFS_DIR/sbin/poweroff" 2>/dev/null || true
ln -sf /usr/bin/reboot "$ROOTFS_DIR/sbin/reboot" 2>/dev/null || true
ln -sf /usr/bin/hibernate "$ROOTFS_DIR/sbin/hibernate" 2>/dev/null || true
ln -sf /usr/bin/suspend "$ROOTFS_DIR/sbin/suspend" 2>/dev/null || true
ln -sf /usr/bin/poweroff "$ROOTFS_DIR/sbin/halt" 2>/dev/null || true

ln -sf /usr/bin/shutdown "$ROOTFS_DIR/bin/shutdown" 2>/dev/null || true
ln -sf /usr/bin/poweroff "$ROOTFS_DIR/bin/poweroff" 2>/dev/null || true
ln -sf /usr/bin/reboot "$ROOTFS_DIR/bin/reboot" 2>/dev/null || true
ln -sf /usr/bin/hibernate "$ROOTFS_DIR/bin/hibernate" 2>/dev/null || true
ln -sf /usr/bin/suspend "$ROOTFS_DIR/bin/suspend" 2>/dev/null || true
ln -sf /usr/bin/poweroff "$ROOTFS_DIR/bin/halt" 2>/dev/null || true



step "Packing rootfs.cpio.gz"
cd "$ROOTFS_DIR"
mkdir -p /tmp/rezz-mke2fs && cd /tmp/rezz-mke2fs && rm -rf ./*
tar -xzf "$CACHE_DIR/e2fsprogs-1.47.0-r5.apk" sbin/mke2fs 2>/dev/null
install -m 0755 sbin/mke2fs "$ROOTFS_DIR/sbin/mke2fs"
ln -sf mke2fs "$ROOTFS_DIR/sbin/mkfs.ext2"
ln -sf mke2fs "$ROOTFS_DIR/sbin/mkfs.ext3"
ln -sf mke2fs "$ROOTFS_DIR/sbin/mkfs.ext4"
cd "$ROOTFS_DIR"
find . | cpio -o -H newc --owner 0:0 | gzip > "$REPO_DIR/rootfs.cpio.gz"
cd "$REPO_DIR"

if [ "$WORKBENCH" = 1 ]; then
    log "Building persistent disk.qcow2 (5G ext4 root)"
    DISK_NEW="$REPO_DIR/disk.qcow2.new"
    DISK_RAW="${TMPDIR:-/tmp}/rezzos-disk.raw"
    rm -f "$DISK_NEW" "$DISK_RAW"
    qemu-img create -q -f raw "$DISK_RAW" 5G
    chmod 755 "$ROOTFS_DIR"
    fakeroot mkfs.ext4 -q -F -L rezzosroot -m 0 -d "$ROOTFS_DIR" "$DISK_RAW"
    # zstd cuts the workbench image roughly in half vs the default qcow2
    # compression; DISK_COMPRESS=off falls back to a plain convert.
    if [ "${DISK_COMPRESS:-zstd}" = zstd ]; then
        if ! qemu-img convert -f raw -O qcow2 -c -o compression_type=zstd "$DISK_RAW" "$DISK_NEW"; then
            echo "zstd qcow2 compression failed, retrying without it" >&2
            rm -f "$DISK_NEW"
            qemu-img convert -f raw -O qcow2 "$DISK_RAW" "$DISK_NEW"
        fi
    else
        qemu-img convert -f raw -O qcow2 "$DISK_RAW" "$DISK_NEW"
    fi
    mv -f "$DISK_NEW" "$REPO_DIR/disk.qcow2"
    rm -f "$DISK_RAW"
else
    if [ ! -f "$REPO_DIR/disk.qcow2" ]; then
        qemu-img create -f qcow2 disk.qcow2 5G
    fi
fi


if command -v grub-mkrescue >/dev/null 2>&1 && command -v xorriso >/dev/null 2>&1; then
    step "Building rezzos.iso"
    ISO_DIR="$REPO_DIR/iso"
    mkdir -p "$ISO_DIR/boot/grub"

    if [ ! -f "$ISO_DIR/boot/grub/grub.cfg" ]; then
        echo "Missing $ISO_DIR/boot/grub/grub.cfg, cannot build the ISO."
        exit 1
    fi

    cp -f "$REPO_DIR/bzImage" "$ISO_DIR/boot/bzImage"
    cp -f "$REPO_DIR/rootfs.cpio.gz" "$ISO_DIR/boot/rootfs.cpio.gz"

    rm -f "$REPO_DIR/rezzos.iso"
    grub-mkrescue -o "$REPO_DIR/rezzos.iso" "$ISO_DIR" \
        -- -volid REZZOS

    if [ ! -s "$REPO_DIR/rezzos.iso" ]; then
        echo "grub-mkrescue reported success but produced no image."
        exit 1
    fi

    # Verify the ISO actually carries both BIOS and UEFI El Torito entries;
    # a BIOS-only image will not boot on UEFI-only machines.
    if command -v xorriso >/dev/null 2>&1; then
        ELTORITO=$(xorriso -indev "$REPO_DIR/rezzos.iso" -report_el_torito plain 2>/dev/null || true)
        if printf '%s\n' "$ELTORITO" | grep -qi 'platform id.*0xef\|efi'; then
            echo "ISO boot entries: BIOS + UEFI OK"
        else
            echo "WARNING: rezzos.iso has no UEFI El Torito entry (BIOS-only)." >&2
            echo "         Install the EFI GRUB modules (e.g. grub2-efi-x64 on Fedora," >&2
            echo "         grub-efi-amd64-bin on Debian) and rebuild for UEFI boot." >&2
        fi
    fi

    rm -f "$ISO_DIR/boot/bzImage" "$ISO_DIR/boot/rootfs.cpio.gz"
else
    log "Skipping rezzos.iso: install grub-mkrescue and xorriso to build it"
fi

step "Done"
ls -la bzImage rootfs.cpio.gz disk.qcow2
if [ -f "$REPO_DIR/rezzos.iso" ]; then
    ls -la rezzos.iso
fi
