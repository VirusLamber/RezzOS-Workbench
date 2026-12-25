#!/bin/sh
# RezzOS installer backend. Started by rezzinstall or disk-install as
# "/bin/sh <this file>". Settings arrive in environment variables. BOTH
# PASSWORDS are read from stdin (one per line) so they never show up in
# the environment, in `ps` or in logs.
set -e
umask 022
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
LC_ALL=C
export LC_ALL

TARGET_MOUNT=
PART_SCRIPT=

note()   { echo "==> $*"; }
detail() { echo "    $*"; }
die()    { echo "rezzinstall-backend: ERROR: $*" >&2; exit 1; }

cleanup() {
    cl_rc=$?
    trap - EXIT
    sync 2>/dev/null || true
    if [ -n "$TARGET_MOUNT" ] && [ -d "$TARGET_MOUNT" ]; then
        # An active swapfile on the target keeps it busy and blocks umount.
        swapoff "$TARGET_MOUNT/mnt/disk/swapfile" 2>/dev/null || true
        swapoff "$TARGET_MOUNT/swapfile" 2>/dev/null || true
        for cl_m in boot/efi sys/firmware/efi/efivars dev/pts dev sys proc mnt/disk; do
            umount -f "$TARGET_MOUNT/$cl_m" 2>/dev/null || true
        done
        umount -f "$TARGET_MOUNT" 2>/dev/null || true
        rmdir "$TARGET_MOUNT" 2>/dev/null || true
    fi
    [ -z "${LUKS_NAME:-}" ] || cryptsetup close "$LUKS_NAME" 2>/dev/null || true
    [ -z "$PART_SCRIPT" ] || rm -f "$PART_SCRIPT"
    exit "$cl_rc"
}
trap cleanup EXIT
# The GUI sends SIGTERM to the whole process group when the user aborts.
trap 'exit 1' INT TERM HUP

[ "$(id -u)" = "0" ] || die "must be run as root"

# ---------------------------------------------------------------------
# Input: environment + stdin
# ---------------------------------------------------------------------
IFS= read -r CFG_ROOT_PASS || die "root password was not received"
IFS= read -r CFG_USER_PASS || die "user password was not received"
# Optional third line: passphrase for the LUKS-encrypted data partition.
IFS= read -r CFG_DATA_PASS || true
CFG_DATA_PASS=${CFG_DATA_PASS:-}

: "${INSTALL_MODE:?INSTALL_MODE is not set}"
: "${CFG_HOSTNAME:?CFG_HOSTNAME is not set}"
: "${CFG_USERNAME:?CFG_USERNAME is not set}"
: "${CFG_KEYMAP:?CFG_KEYMAP is not set}"
: "${CFG_FONT:?CFG_FONT is not set}"
CFG_KEYMAP_OPT=${CFG_KEYMAP_OPT:-}
CHOSEN_DISK=${CHOSEN_DISK:-}
MANUAL_ROOT=${MANUAL_ROOT:-}
MANUAL_DATA=${MANUAL_DATA:-NONE}
DATA_SECTORS=${DATA_SECTORS:-0}
ENCRYPT_DATA=${ENCRYPT_DATA:-0}
LUKS_NAME=${LUKS_NAME:-rezz-data}
FW=${FW:-}

[ -n "$CFG_ROOT_PASS" ] || die "empty root password"
[ -n "$CFG_USER_PASS" ] || die "empty user password"
case "$ENCRYPT_DATA" in 0|1) ;; *) die "invalid ENCRYPT_DATA" ;; esac

case "$INSTALL_MODE" in auto|manual) ;; *) die "invalid INSTALL_MODE" ;; esac

# Detect firmware when the caller did not say (CLI installs).
if [ -z "$FW" ]; then
    if [ -d /sys/firmware/efi ]; then FW=uefi; else FW=bios; fi
fi
case "$FW" in uefi|bios) ;; *) die "invalid FW" ;; esac

# Strict validation: these values end up in passwd/group/hosts/grub.cfg.
case "$CFG_HOSTNAME" in
    ''|-*|*-|*[!A-Za-z0-9-]*) die "invalid hostname" ;;
esac
[ "${#CFG_HOSTNAME}" -le 63 ] || die "hostname too long"

case "$CFG_USERNAME" in
    ''|[!a-z_]*|*[!a-z0-9_-]*) die "invalid username" ;;
esac
[ "${#CFG_USERNAME}" -le 32 ] || die "username too long"
case "$CFG_USERNAME" in
    root|nobody|messagebus|wheel|sudo|audio|video|input|netdev) die "reserved username" ;;
esac

case "$CFG_KEYMAP" in us|us,ru) ;; *) die "invalid keymap" ;; esac
case "$CFG_KEYMAP_OPT" in *[!A-Za-z0-9_:,]*) die "invalid keymap options" ;; esac
case "$CFG_FONT" in TER16x32|SUN12x22|8x16) ;; *) die "invalid font" ;; esac
case "$DATA_SECTORS" in ''|*[!0-9]*) die "invalid DATA_SECTORS" ;; esac

# Kernel (fbcon) font names differ from the console font names for plain 8x16.
FBFONT=$CFG_FONT
[ "$FBFONT" != "8x16" ] || FBFONT=VGA8x16

ESP_GUID=c12a7328-f81f-11d2-ba4b-00a0c93ec93b

blkid_tag() {
    # Parse the probe line instead of `blkid -s TAG -o value`: the guest's
    # blkid is the busybox applet, which does not support -s/-o value and
    # would leak the whole "/dev/x: TAG=\"v\" ..." line into configs.
    blkid "$2" 2>/dev/null | tr ' ' '\n' \
        | sed -n "s/^$1=\"\{0,1\}\([^\" ]*\)\"$/\1/p" | head -n1
}

parent_disk() {
    b=${1##*/}
    [ -f "/sys/class/block/$b/partition" ] || { echo "$1"; return 0; }
    rp=$(readlink -f "/sys/class/block/$b" 2>/dev/null) || return 1
    [ -n "$rp" ] || return 1
    echo "/dev/$(basename "$(dirname "$rp")")"
}

disk_parts() {
    d=$1
    b=${1##*/}
    for p in /sys/class/block/$b/$b*; do
        [ -f "$p/partition" ] || continue
        echo "/dev/${p##*/}"
    done
}

part_type() {
    pt_t=$(blkid_tag PART_ENTRY_TYPE "$1" | tr 'A-Z' 'a-z') || pt_t=
    if [ -z "$pt_t" ] && command -v sfdisk >/dev/null 2>&1; then
        pt_d=$(parent_disk "$1" 2>/dev/null) || pt_d=
        if [ -n "$pt_d" ]; then
            pt_t=$(sfdisk -d "$pt_d" 2>/dev/null | awk -v d="$1" '$1 == d { for (i = 1; i <= NF; i++) if ($i ~ /^type=/) { sub("type=", "", $i); sub(",", "", $i); print tolower($i); exit } }') || pt_t=
        fi
    fi
    echo "$pt_t"
}

part_uuid() {
    # PARTUUID for the kernel root= argument. The guest blkid is the BusyBox
    # applet and does not print PARTUUID, so derive it from sfdisk -d.
    pu_id=$(blkid_tag PARTUUID "$1")
    if [ -n "$pu_id" ]; then
        echo "$pu_id"
        return 0
    fi
    pu_b=${1##*/}
    pu_n=$(cat "/sys/class/block/$pu_b/partition" 2>/dev/null) || pu_n=
    [ -n "$pu_n" ] || return 1
    pu_d=$(parent_disk "$1" 2>/dev/null) || return 1
    pu_t=$(sfdisk -d "$pu_d" 2>/dev/null) || return 1
    # GPT: partition lines carry uuid=<GUID>.
    pu_u=$(printf '%s\n' "$pu_t" | awk -v d="$1" '
        $1 == d {
            for (i = 1; i <= NF; i++) {
                if ($i ~ /^uuid=/) {
                    sub(/^uuid=/, "", $i)
                    sub(/,.*/, "", $i)
                    print $i
                    exit
                }
            }
        }')
    if [ -n "$pu_u" ]; then
        printf '%s\n' "$pu_u" | tr 'A-F' 'a-f'
        return 0
    fi
    # DOS: kernel exposes "<disk-signature>-<partition number>" (msdos.c).
    pu_label=$(printf '%s\n' "$pu_t" | awk '$1 == "label-id:" {print $2; exit}')
    if [ -n "$pu_label" ]; then
        case "$pu_label" in
            0x*|0X*) ;;
            *) pu_label="0x$pu_label" ;;
        esac
        case "$pu_label" in *[!0-9A-Fa-fxX]*) return 1 ;; esac
        pu_num=$((pu_n)) || return 1
        printf '%08x-%02x\n' "$((pu_label))" "$pu_num"
        return 0
    fi
    return 1
}

unmount_dev() {
    for p in "$1" $(disk_parts "$1" 2>/dev/null); do
        umount -l "$p" 2>/dev/null || umount -f "$p" 2>/dev/null || true
    done
}

if [ "$INSTALL_MODE" = "manual" ]; then
    [ -b "$MANUAL_ROOT" ] || die "root partition not found: $MANUAL_ROOT"
    if [ "$MANUAL_DATA" != "NONE" ]; then
        [ -b "$MANUAL_DATA" ] || die "data partition not found: $MANUAL_DATA"
        [ "$MANUAL_DATA" != "$MANUAL_ROOT" ] || die "root and data partition must differ"
    fi
    CHOSEN_DISK=$(parent_disk "$MANUAL_ROOT") || die "cannot determine the disk of $MANUAL_ROOT"
    for chk in "$MANUAL_ROOT" "$MANUAL_DATA"; do
        [ "$chk" != "NONE" ] || continue
        chk_t=$(part_type "$chk")
        if [ "$chk_t" = "$ESP_GUID" ] || [ "$chk_t" = "ef" ]; then
            die "$chk is an EFI System Partition; refusing to format it"
        fi
    done
else
    [ -b "$CHOSEN_DISK" ] || die "target disk not found: $CHOSEN_DISK"
fi

# ---------------------------------------------------------------------
# Auto mode: compute layout
# ---------------------------------------------------------------------
if [ "$INSTALL_MODE" = "auto" ]; then
    TOTAL_SECTORS=$(cat "/sys/block/$(basename "$CHOSEN_DISK")/size" 2>/dev/null || echo 0)
    [ "$TOTAL_SECTORS" -gt 0 ] 2>/dev/null || die "cannot read size of $CHOSEN_DISK"

    if [ "$FW" = "uefi" ]; then
        ESP_SECTORS=524288
        USED=$((ESP_SECTORS + 2048))
    else
        ESP_SECTORS=0
        USED=2048
    fi
    AVAILABLE=$((TOTAL_SECTORS - USED))
    [ "$AVAILABLE" -gt 0 ] || die "disk is too small"
    [ "$DATA_SECTORS" -gt 0 ] || DATA_SECTORS=$((AVAILABLE / 2))
    SAFETY_SECTORS=2048
    [ "$((DATA_SECTORS + SAFETY_SECTORS))" -lt "$AVAILABLE" ] || die "data partition is too large"
    ROOT_SECTORS=$((AVAILABLE - DATA_SECTORS - SAFETY_SECTORS))
    [ "$ROOT_SECTORS" -ge $((2 * 2097152)) ] || die "root partition would be < 2 GB; shrink the data partition"
fi

case "$CHOSEN_DISK" in
    *[0-9]) SEP=p ;;
    *)      SEP= ;;
esac

TARGET_MOUNT=$(mktemp -d /run/rezz-target.XXXXXX) || die "cannot create mount point"
CFG_UID=${CFG_UID:-1000}

if [ "$INSTALL_MODE" = "auto" ]; then
    note "[1/9] Unmounting anything currently using target devices"
    for p in $(disk_parts "$CHOSEN_DISK") "$CHOSEN_DISK"; do
        unmount_dev "$p"
    done

    note "[2/9] Writing partition table to $CHOSEN_DISK"
    if command -v wipefs >/dev/null 2>&1; then
        wipefs -a -f "$CHOSEN_DISK" >/dev/null 2>&1 || true
    fi
    # Clear both the start and the end (backup GPT header) of the disk.
    dd if=/dev/zero of="$CHOSEN_DISK" bs=512 count=2048 conv=notrunc 2>/dev/null || true
    dd if=/dev/zero of="$CHOSEN_DISK" bs=512 seek=$((TOTAL_SECTORS - 2048)) count=2048 conv=notrunc 2>/dev/null || true
    sync
    PART_SCRIPT=$(mktemp /run/rezz-part.XXXXXX) || die "cannot create temp file"
    if [ "$FW" = "uefi" ]; then
        cat > "$PART_SCRIPT" <<EOF
label: gpt
name=esp, size=$ESP_SECTORS, type=U
name=root, size=$ROOT_SECTORS, type=L
name=data, type=L
EOF
    else
        cat > "$PART_SCRIPT" <<EOF
label: dos
start=2048, size=$ROOT_SECTORS, type=83, bootable
type=83
EOF
    fi
    if ! SFD_OUT=$(sfdisk -f "$CHOSEN_DISK" < "$PART_SCRIPT" 2>&1); then
        echo "$SFD_OUT" >&2; die "partitioning failed"
    fi
    sync
    blockdev --rereadpt "$CHOSEN_DISK" 2>/dev/null || true
    sleep 1
    timeout 5 udevadm settle 2>/dev/null || true

    if [ "$FW" = "uefi" ]; then
        ESP_PART="${CHOSEN_DISK}${SEP}1"
        ROOT_PART="${CHOSEN_DISK}${SEP}2"
        DATA_PART="${CHOSEN_DISK}${SEP}3"
    else
        ROOT_PART="${CHOSEN_DISK}${SEP}1"
        DATA_PART="${CHOSEN_DISK}${SEP}2"
    fi
else
    note "[1/9] Unmounting selected manual partitions"
    unmount_dev "$MANUAL_ROOT"
    [ "$MANUAL_DATA" = "NONE" ] || unmount_dev "$MANUAL_DATA"
    note "[2/9] Using manual partitions"
    ROOT_PART="$MANUAL_ROOT"
    DATA_PART="$MANUAL_DATA"
fi

HAVE_DATA=0
[ -n "$DATA_PART" ] && [ "$DATA_PART" != "NONE" ] && HAVE_DATA=1
if [ "$ENCRYPT_DATA" = "1" ]; then
    [ "$HAVE_DATA" = "1" ] || die "encryption requires a data partition"
    [ -n "$CFG_DATA_PASS" ] || die "empty data partition passphrase"
    command -v cryptsetup >/dev/null 2>&1 || die "cryptsetup not found; cannot encrypt"
fi

wait_ready() {
    wr_i=0
    while [ "$wr_i" -lt 15 ]; do
        if [ -b "$1" ]; then
            wr_sz=$(cat "/sys/class/block/$(basename "$1")/size" 2>/dev/null || echo 0)
            [ "$wr_sz" -gt 0 ] 2>/dev/null && return 0
        fi
        sleep 1
        wr_i=$((wr_i + 1))
    done
    die "partition $1 never became ready"
}
wait_ready "$ROOT_PART"
if [ "$HAVE_DATA" = "1" ]; then wait_ready "$DATA_PART"; fi
if [ "$INSTALL_MODE" = "auto" ] && [ "$FW" = "uefi" ]; then wait_ready "$ESP_PART"; fi

HAVE_LUKS=0
DATA_FS="$DATA_PART"
LUKS_UUID=
note "[3/9] Creating filesystems"
if ! MKFS_OUT=$(mkfs.ext4 -F -L REZZOS_ROOT "$ROOT_PART" 2>&1); then
    echo "$MKFS_OUT" >&2; die "mkfs.ext4 on $ROOT_PART"
fi
if [ "$HAVE_DATA" = "1" ] && [ "$ENCRYPT_DATA" = "1" ]; then
    note "Encrypting $DATA_PART with LUKS2"
    if ! printf '%s' "$CFG_DATA_PASS" \
        | cryptsetup luksFormat --type luks2 --batch-mode --key-file - "$DATA_PART"; then
        die "cryptsetup luksFormat failed on $DATA_PART"
    fi
    if ! printf '%s' "$CFG_DATA_PASS" \
        | cryptsetup open --type luks --key-file - "$DATA_PART" "$LUKS_NAME"; then
        die "cryptsetup open failed on $DATA_PART"
    fi
    DATA_FS="/dev/mapper/$LUKS_NAME"
    HAVE_LUKS=1
    LUKS_UUID=$(cryptsetup luksUUID "$DATA_PART" 2>/dev/null || true)
    if ! MKFS_OUT=$(mkfs.ext4 -F -L REZZOS_DATA "$DATA_FS" 2>&1); then
        echo "$MKFS_OUT" >&2; die "mkfs.ext4 on $DATA_FS"
    fi
elif [ "$HAVE_DATA" = "1" ]; then
    if ! MKFS_OUT=$(mkfs.ext4 -F -L REZZOS_DATA "$DATA_PART" 2>&1); then
        echo "$MKFS_OUT" >&2; die "mkfs.ext4 on $DATA_PART"
    fi
fi
if [ "$INSTALL_MODE" = "auto" ] && [ "$FW" = "uefi" ]; then
    if ! MKFS_OUT=$(mkdosfs -n REZZOS_EFI -F32 "$ESP_PART" 2>&1); then
        echo "$MKFS_OUT" >&2; die "mkdosfs on $ESP_PART"
    fi
fi

note "[4/9] Mounting target filesystems"
mount -t ext4 "$ROOT_PART" "$TARGET_MOUNT" || die "mount $ROOT_PART"
if [ "$HAVE_DATA" = "1" ]; then
    mkdir -p "$TARGET_MOUNT/mnt/disk"
    mount -t ext4 "$DATA_FS" "$TARGET_MOUNT/mnt/disk" || die "mount $DATA_FS"
fi
if [ "$FW" = "uefi" ]; then
    if [ "$INSTALL_MODE" = "manual" ]; then
        ESP_PART=
        for p in $(disk_parts "$CHOSEN_DISK"); do
            pt=$(part_type "$p")
            if [ "$pt" = "$ESP_GUID" ] || [ "$pt" = "ef" ]; then ESP_PART=$p; break; fi
        done
        if [ -z "$ESP_PART" ]; then
            for p in $(disk_parts "$CHOSEN_DISK"); do
                if [ "$(blkid_tag TYPE "$p")" = "vfat" ]; then ESP_PART=$p; break; fi
            done
        fi
        [ -n "$ESP_PART" ] || die "no EFI System Partition on $CHOSEN_DISK: create a ~512 MB partition of type EFI System first"
        detail "ESP: $ESP_PART"
        if [ -z "$(blkid_tag TYPE "$ESP_PART")" ]; then
            detail "ESP has no filesystem, formatting as FAT32"
            mkdosfs -n REZZOS_EFI -F32 "$ESP_PART" >/dev/null 2>&1 || die "mkdosfs on $ESP_PART"
        fi
    fi
    mkdir -p "$TARGET_MOUNT/boot/efi"
    mount -t vfat "$ESP_PART" "$TARGET_MOUNT/boot/efi" || die "mount $ESP_PART"
fi

# Swap: a swapfile on the data partition when there is one (init picks up
# /mnt/disk/swapfile on its own), otherwise on the root filesystem. The size
# is capped at a quarter of the free space so tiny disks stay usable.
SWAP_MB=${SWAP_MB:-2048}
SWAP_FILE=
if [ "$SWAP_MB" -gt 0 ] 2>/dev/null; then
    if [ "$HAVE_DATA" = "1" ]; then
        SWAP_DIR="$TARGET_MOUNT/mnt/disk"
        SWAP_FILE="/mnt/disk/swapfile"
    else
        SWAP_DIR="$TARGET_MOUNT"
        SWAP_FILE="/swapfile"
    fi
    free_kb=$(df -k "$SWAP_DIR" 2>/dev/null | awk 'NR==2{print $4}')
    max_mb=$(( ${free_kb:-0} / 1024 / 4 ))
    [ "$max_mb" -gt 8192 ] && max_mb=8192
    if [ "$SWAP_MB" -gt "$max_mb" ] && [ "$max_mb" -ge 64 ]; then
        SWAP_MB=$max_mb
    fi
    if [ "$SWAP_MB" -ge 64 ]; then
        note "Creating ${SWAP_MB}M swapfile at $SWAP_FILE"
        if command -v fallocate >/dev/null 2>&1 \
            && fallocate -l "${SWAP_MB}M" "$SWAP_DIR/swapfile" 2>/dev/null; then
            :
        else
            dd if=/dev/zero of="$SWAP_DIR/swapfile" bs=1M count="$SWAP_MB" 2>/dev/null \
                || die "cannot create swapfile"
        fi
        chmod 600 "$SWAP_DIR/swapfile" 2>/dev/null || true
        mkswap "$SWAP_DIR/swapfile" >/dev/null 2>&1 || die "mkswap failed on $SWAP_FILE"
        swapon "$SWAP_DIR/swapfile" 2>/dev/null || true
    else
        detail "not enough free space for a swapfile, skipping swap"
    fi
fi

note "[5/9] Copying system files to target"
for dir in bin sbin usr etc lib lib64 var root home opt; do
    [ -e "/$dir" ] || continue
    detail "cp -a /$dir"
    cp -a "/$dir" "$TARGET_MOUNT/" || die "copy /$dir"
done
# /boot is copied entry by entry: the live /boot/efi must not be copied onto the FAT ESP.
mkdir -p "$TARGET_MOUNT/boot"
detail "cp -a /boot"
for f in /boot/*; do
    [ -e "$f" ] || continue
    case "$f" in */efi) continue ;; esac
    cp -a "$f" "$TARGET_MOUNT/boot/"
done
# Directories that init mounts or expects but that are not part of the
# copied set; they must exist on the target filesystem.
mkdir -p "$TARGET_MOUNT/dev" "$TARGET_MOUNT/proc" "$TARGET_MOUNT/sys" \
         "$TARGET_MOUNT/run" "$TARGET_MOUNT/tmp" "$TARGET_MOUNT/mnt/disk" \
         "$TARGET_MOUNT/var/run" "$TARGET_MOUNT/var/log" "$TARGET_MOUNT/var/service"
chmod 1777 "$TARGET_MOUNT/tmp" 2>/dev/null || true
[ -f /init ] && cp -a /init "$TARGET_MOUNT/" || true

note "[6/9] Configuring users, hostname and locale"
echo "$CFG_HOSTNAME" > "$TARGET_MOUNT/etc/hostname"
chmod 644 "$TARGET_MOUNT/etc/hostname" 2>/dev/null || true
sed -i "s/^127\.0\.0\.1.*/127.0.0.1 $CFG_HOSTNAME localhost/" "$TARGET_MOUNT/etc/hosts" 2>/dev/null || true

cat > "$TARGET_MOUNT/etc/keymap.conf" <<EOF
LAYOUT="$CFG_KEYMAP"
TOGGLE="$CFG_KEYMAP_OPT"
EOF
cat > "$TARGET_MOUNT/etc/font.conf" <<EOF
FONT=$FBFONT
EOF
chmod 644 "$TARGET_MOUNT/etc/keymap.conf" "$TARGET_MOUNT/etc/font.conf" 2>/dev/null || true

hash_pw() {
    _h=$(cryptpw -m sha512 "$1" 2>/dev/null || true)
    [ -n "$_h" ] || _h=$(cryptpw "$1" 2>/dev/null || true)
    [ -n "$_h" ] || _h=$(mkpasswd -m sha-512 "$1" 2>/dev/null || true)
    echo "$_h"
}
HR=$(hash_pw "$CFG_ROOT_PASS")
HU=$(hash_pw "$CFG_USER_PASS")
[ -n "$HR" ] || die "cannot hash passwords (need cryptpw or mkpasswd)"
[ -n "$HU" ] || die "cannot hash user password"

SHADOW_T="$TARGET_MOUNT/etc/shadow"
[ -f "$SHADOW_T" ] || die "target /etc/shadow missing"
PASSWD_T="$TARGET_MOUNT/etc/passwd"
GROUP_T="$TARGET_MOUNT/etc/group"
if ! grep -q "^$CFG_USERNAME:" "$PASSWD_T"; then
    # First free uid >= 1000.
    CFG_UID=1000
    while grep -q ":$CFG_UID:" "$PASSWD_T"; do CFG_UID=$((CFG_UID + 1)); done
    echo "$CFG_USERNAME:x:$CFG_UID:$CFG_UID:User:/home/$CFG_USERNAME:/bin/bash" >> "$PASSWD_T"
    if [ -f "$GROUP_T" ] && ! grep -q "^$CFG_USERNAME:" "$GROUP_T" \
       && ! grep -q ":$CFG_UID:" "$GROUP_T"; then
        echo "$CFG_USERNAME:x:$CFG_UID:" >> "$GROUP_T"
    fi
    # Allow the new user to use sudo (wheel group), matching the default user.
    if [ -f "$GROUP_T" ] && grep -q '^wheel:' "$GROUP_T"; then
        awk -F: -v u="$CFG_USERNAME" 'BEGIN{OFS=":"}
            $1=="wheel" && $4!="" && ("," $4 ",") !~ ("," u ",") {$4=$4"," u}
            $1=="wheel" && $4=="" {$4=u}
            {print}' "$GROUP_T" > "$GROUP_T.tmp" && mv -f "$GROUP_T.tmp" "$GROUP_T"
    fi
    mkdir -p "$TARGET_MOUNT/home/$CFG_USERNAME"
    cp -a /etc/skel/. "$TARGET_MOUNT/home/$CFG_USERNAME/" 2>/dev/null || true
    chown -R "$CFG_UID:$CFG_UID" "$TARGET_MOUNT/home/$CFG_USERNAME" 2>/dev/null || true
fi
set_shadow_hash() {
    # set_shadow_hash <user> <hash>
    if grep -q "^$1:" "$SHADOW_T"; then
        awk -F: -v u="$1" -v h="$2" 'BEGIN{OFS=":"} $1==u{$2=h} {print}' "$SHADOW_T" > "$SHADOW_T.tmp" \
            && mv -f "$SHADOW_T.tmp" "$SHADOW_T" || die "cannot update shadow entry for $1"
    else
        echo "$1:$2:19800:0:99999:7:::" >> "$SHADOW_T"
    fi
}
set_shadow_hash root "$HR"
set_shadow_hash "$CFG_USERNAME" "$HU"
chmod 600 "$SHADOW_T" 2>/dev/null || true

note "[7/9] Writing fstab"
RUUID=$(blkid_tag UUID "$ROOT_PART")
[ -n "$RUUID" ] || RUUID=""
RPARTUUID=$(part_uuid "$ROOT_PART" 2>/dev/null) || RPARTUUID=""
FSTAB="$TARGET_MOUNT/etc/fstab"
{
    echo "proc /proc proc defaults 0 0"
    echo "sysfs /sys sysfs defaults 0 0"
    echo "devtmpfs /dev devtmpfs defaults 0 0"
    echo "devpts /dev/pts devpts mode=0620,ptmxmode=0666 0 0"
    echo "tmpfs /tmp tmpfs defaults,nosuid,nodev 0 0"
    echo "tmpfs /run tmpfs defaults,nosuid,nodev 0 0"
    if [ -n "$SWAP_FILE" ]; then
        echo "$SWAP_FILE none swap sw 0 0"
    fi
    if [ -n "$RUUID" ]; then
        echo "UUID=$RUUID / ext4 rw,relatime 0 1"
    elif [ -n "$RPARTUUID" ]; then
        echo "PARTUUID=$RPARTUUID / ext4 rw,relatime 0 1"
    else
        echo "$ROOT_PART / ext4 rw,relatime 0 1"
    fi
    if [ "$HAVE_DATA" = "1" ]; then
        if [ "$HAVE_LUKS" = "1" ]; then
            echo "/dev/mapper/$LUKS_NAME /mnt/disk ext4 rw,relatime 0 2"
        else
        DUUID=$(blkid_tag UUID "$DATA_PART")
        [ -n "$DUUID" ] || DUUID=""
        if [ -n "$DUUID" ]; then
            echo "UUID=$DUUID /mnt/disk ext4 rw,relatime 0 2"
        elif DPARTUUID=$(part_uuid "$DATA_PART" 2>/dev/null) && [ -n "$DPARTUUID" ]; then
            echo "PARTUUID=$DPARTUUID /mnt/disk ext4 rw,relatime 0 2"
        else
            echo "$DATA_PART /mnt/disk ext4 rw,relatime 0 2"
        fi
        fi
    fi
    if [ "$FW" = "uefi" ] && [ -n "$ESP_PART" ]; then
        EUUID=$(blkid_tag UUID "$ESP_PART")
        [ -n "$EUUID" ] || EUUID=""
        if [ -n "$EUUID" ]; then
            echo "UUID=$EUUID /boot/efi vfat rw,relatime 0 2"
        elif EPARTUUID=$(part_uuid "$ESP_PART" 2>/dev/null) && [ -n "$EPARTUUID" ]; then
            echo "PARTUUID=$EPARTUUID /boot/efi vfat rw,relatime 0 2"
        else
            echo "$ESP_PART /boot/efi vfat rw,relatime 0 2"
        fi
    fi
} > "$FSTAB"
chmod 644 "$FSTAB" 2>/dev/null || true
if [ "$HAVE_LUKS" = "1" ] && [ -n "$LUKS_UUID" ]; then
    printf '%s UUID=%s none luks\n' "$LUKS_NAME" "$LUKS_UUID" \
        > "$TARGET_MOUNT/etc/crypttab"
    chmod 600 "$TARGET_MOUNT/etc/crypttab" 2>/dev/null || true
fi

note "[8/9] Installing bootloader"
[ -f "$TARGET_MOUNT/boot/bzImage" ] || die "no kernel at /boot/bzImage; cannot install bootloader"
mkdir -p "$TARGET_MOUNT/boot/grub"
ROOTSPEC=""
# The kernel's built-in root= lookup understands PARTUUID= and /dev/... but
# not filesystem UUID= (that needs an initramfs, and RezzOS boots without one).
if [ -n "$RPARTUUID" ]; then
    ROOTSPEC="root=PARTUUID=$RPARTUUID"
else
    ROOTSPEC="root=$ROOT_PART"
fi
SEARCH=""
if [ -n "$RUUID" ]; then
    SEARCH="search --fs-uuid --set=root $RUUID"
elif [ -n "$RPARTUUID" ]; then
    SEARCH="search --partuuid --set=root $RPARTUUID"
else
    SEARCH="set root=$ROOT_PART"
fi
write_grub_cfg() {
    cat > "$1" <<EOF
set timeout=5
set default=0
$SEARCH
menuentry "RezzOS" {
    linux /boot/bzImage $ROOTSPEC rw rootfstype=ext4 rootwait init=/init quiet loglevel=0 console=tty0 console=ttyS0,115200
}
menuentry "RezzOS (serial debug)" {
    linux /boot/bzImage $ROOTSPEC rw rootfstype=ext4 rootwait init=/init ignore_loglevel console=ttyS0,115200 console=tty0
}
EOF
}
if [ "$FW" = "uefi" ]; then
    grub-install --target=x86_64-efi \
        --efi-directory="$TARGET_MOUNT/boot/efi" \
        --boot-directory="$TARGET_MOUNT/boot" \
        --bootloader-id=RezzOS --removable --no-nvram \
        || die "grub-install (UEFI) failed; is the grub-efi package installed?"
    # --removable installs EFI/BOOT/BOOTX64.EFI; keep a config next to it and
    # in /boot/grub so it is found regardless of the embedded GRUB prefix.
    mkdir -p "$TARGET_MOUNT/boot/efi/EFI/BOOT"
    write_grub_cfg "$TARGET_MOUNT/boot/efi/EFI/BOOT/grub.cfg"
    write_grub_cfg "$TARGET_MOUNT/boot/grub/grub.cfg"
else
    grub-install --target=i386-pc \
        --boot-directory="$TARGET_MOUNT/boot" \
        "$CHOSEN_DISK" \
        || die "grub-install (BIOS) failed; is the grub-bios package installed?"
    write_grub_cfg "$TARGET_MOUNT/boot/grub/grub.cfg"
fi

note "[9/9] Finalizing"
sync
note "Installation complete: $CFG_HOSTNAME on $CHOSEN_DISK ($FW)"
note "Reboot and remove the install media. Login: $CFG_USERNAME (password you chose), root password you chose."
