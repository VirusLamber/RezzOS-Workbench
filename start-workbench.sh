#!/bin/sh
set -u

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
SHARE_DIR="${SHARE_DIR:-$(pwd)}"
MEM="${MEM:-2G}"
CPUS="${CPUS:-4}"
SSH_PORT="${SSH_PORT:-2222}"
VNC_DISPLAY="${VNC_DISPLAY:-1}"
VNC_PORT=$((5900 + VNC_DISPLAY))
NOVNC_PORT="${NOVNC_PORT:-6080}"
NOVNC_WEB="${NOVNC_WEB:-}"
NOVNC_BIND="${NOVNC_BIND:-0.0.0.0}"
RUN="${REZZ_RUN_DIR:-${TMPDIR:-/tmp}/rezzos-workbench}"
SNAP_DIR="${REZZ_SNAPSHOT_DIR:-$REPO_DIR/.rezz-snapshots}"

KERNEL="$REPO_DIR/bzImage"
DISK="$REPO_DIR/disk.qcow2"

DAEMON=0
FORCE_VNC=0
ACTION=start
SNAPSHOT_NAME=""

usage() {
    cat <<EOF
Usage: $0 [--daemon|-d] [--vnc] [--stop] [--help]
           [--share DIR] [--disk-info] [--snapshot NAME]
           [--backup] [--list-snapshots] [--restore NAME]

  --daemon, -d  boot in the background and exit after printing connection info
  --vnc         use the VNC/noVNC console even if a local display is available
  --stop        stop a daemonized VM and its websockify process
  --share DIR   export DIR to the guest at /mnt/host (same as SHARE_DIR)
  --disk-info   print qcow2 size, format and virtual capacity
  --check       verify host prerequisites (qemu, accel, VNC stack) and exit
  --snapshot N  create a compressed qcow2 copy named N (VM must be stopped)
  --backup      create a timestamped snapshot (VM must be stopped)
  --list-snapshots  list snapshots in .rezz-snapshots
  --restore N   replace disk.qcow2 with snapshot N (requires REZZ_CONFIRM=YES)
  --help        show this help

Environment overrides: MEM (2G), CPUS (4), SSH_PORT (2222), SHARE_DIR (cwd),
VNC_DISPLAY (1), NOVNC_PORT (6080), NOVNC_BIND (0.0.0.0), NOVNC_WEB (auto),
REZZ_RUN_DIR (/tmp/rezzos-workbench).
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --daemon|-d) DAEMON=1 ;;
        --vnc) FORCE_VNC=1 ;;
        --stop) ACTION=stop ;;
        --share) [ $# -ge 2 ] || { echo "--share needs a directory" >&2; exit 2; }; SHARE_DIR=$2; shift ;;
        --share=*) SHARE_DIR=${1#--share=} ;;
        --disk-info) ACTION=disk-info ;;
        --check) ACTION=check ;;
        --snapshot) [ $# -ge 2 ] || { echo "--snapshot needs a name" >&2; exit 2; }; ACTION=snapshot; SNAPSHOT_NAME=$2; shift ;;
        --backup) ACTION=backup ;;
        --list-snapshots) ACTION=list-snapshots ;;
        --restore) [ $# -ge 2 ] || { echo "--restore needs a name" >&2; exit 2; }; ACTION=restore; SNAPSHOT_NAME=$2; shift ;;
        --help|-h) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
    esac
    shift
done

stop_daemon() {
    for name in websockify qemu; do
        pf="$RUN/$name.pid"
        if [ -s "$pf" ]; then
            pid=$(cat "$pf" 2>/dev/null || true)
            if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
                kill "$pid" 2>/dev/null || true
                i=0
                while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 20 ]; do
                    sleep 0.2 2>/dev/null || sleep 1
                    i=$((i + 1))
                done
                kill -9 "$pid" 2>/dev/null || true
            fi
            rm -f "$pf"
        fi
    done
    rm -f "$RUN/monitor.sock"
}

if [ "$ACTION" = stop ]; then
    stop_daemon
    echo "RezzOS-Workbench stopped (runtime dir: $RUN)"
    exit 0
fi

find_novnc_web() {
    for d in ${NOVNC_WEB:-} /usr/share/novnc /usr/share/novnc/vnc.html \
             /usr/local/share/novnc /opt/novnc /usr/local/www/novnc; do
        [ -n "$d" ] || continue
        if [ -f "$d/vnc.html" ]; then echo "$d"; return 0; fi
    done
    return 1
}

websockify_cmd() {
    if command -v websockify >/dev/null 2>&1; then
        echo "websockify"
    elif command -v python3 >/dev/null 2>&1 && python3 -c 'import websockify' >/dev/null 2>&1; then
        echo "python3 -m websockify"
    fi
}

vnc_install_hint() {
    case "$(uname -s)" in
        FreeBSD)
            echo "sudo pkg install novnc py311-websockify   (or: pkg search -o websockify)"
            ;;
        Linux)
            if [ -r /etc/os-release ]; then . /etc/os-release 2>/dev/null || true; fi
            case "${ID:-}" in
                fedora|rhel|centos) echo "sudo dnf install novnc python3-websockify" ;;
                debian|ubuntu|linuxmint|pop|raspbian) echo "sudo apt install novnc websockify" ;;
                arch|manjaro) echo "sudo pacman -S novnc python-websockify" ;;
                opensuse*) echo "sudo zypper install novnc python3-websockify" ;;
                *) echo "install novnc + websockify with your package manager" ;;
            esac
            ;;
        *) echo "install novnc + websockify with your package manager" ;;
    esac
}

if [ "$ACTION" = check ]; then
    rc=0
    mark() { # mark <ok|warn|fail> <text>
        case "$1" in
            ok)   printf '  \033[1;32mOK  \033[0m %s\n' "$2" ;;
            warn) printf '  \033[1;33mWARN\033[0m %s\n' "$2" ;;
            fail) printf '  \033[1;31mFAIL\033[0m %s\n' "$2"; rc=1 ;;
        esac
    }
    echo "RezzOS-Workbench preflight:"
    if [ -f "$KERNEL" ]; then mark ok "kernel $KERNEL"; else mark fail "missing $KERNEL (run ./build.sh --workbench)"; fi
    if [ -f "$DISK" ]; then mark ok "disk $DISK"; else mark fail "missing $DISK (run ./build.sh --workbench)"; fi
    if command -v qemu-system-x86_64 >/dev/null 2>&1; then mark ok "qemu-system-x86_64 ($(qemu-system-x86_64 --version 2>/dev/null | head -1))"; else mark fail "qemu-system-x86_64 not found"; fi
    command -v qemu-img >/dev/null 2>&1 && mark ok "qemu-img" || mark warn "qemu-img not found (snapshots/disk-info unavailable)"
    if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then mark ok "accel: KVM"; else mark warn "accel: TCG (no /dev/kvm) - slow but works"; fi
    WS=$(websockify_cmd)
    if [ -n "$WS" ]; then mark ok "websockify: $WS"; else mark warn "websockify missing - raw VNC only (no browser console)"; fi
    NW=$(find_novnc_web || true)
    if [ -n "$NW" ]; then mark ok "noVNC web root: $NW"; else mark warn "noVNC files not found - install novnc for http://localhost:$NOVNC_PORT"; fi
    if [ -z "$WS" ] || [ -z "$NW" ]; then
        printf '  hint: %s\n' "$(vnc_install_hint)"
    fi
    echo "Raw VNC will be at vnc://127.0.0.1:$VNC_PORT (any VNC client works without noVNC)."
    exit $rc
fi

snapshot_file() {
    name=$1
    case "$name" in
        ''|*[!A-Za-z0-9_.-]*) echo "Invalid snapshot name: $name" >&2; exit 2 ;;
    esac
    echo "$SNAP_DIR/$name.qcow2"
}

disk_is_running() {
    [ -s "$RUN/qemu.pid" ] && kill -0 "$(cat "$RUN/qemu.pid" 2>/dev/null)" 2>/dev/null
}

if [ "$ACTION" = disk-info ]; then
    [ -f "$DISK" ] || { echo "Missing $DISK" >&2; exit 1; }
    qemu-img info -U "$DISK"
    exit $?
fi

if [ "$ACTION" = list-snapshots ]; then
    if [ ! -d "$SNAP_DIR" ]; then
        echo "No snapshots in $SNAP_DIR"
        exit 0
    fi
    found=0
    for f in "$SNAP_DIR"/*.qcow2; do
        [ -f "$f" ] || continue
        found=1
        printf '%-36s %s\n' "$(basename "$f")" "$(du -h "$f" 2>/dev/null | awk '{print $1}')"
    done
    [ "$found" -eq 1 ] || echo "No snapshots in $SNAP_DIR"
    exit 0
fi

if [ "$ACTION" = snapshot ] || [ "$ACTION" = backup ]; then
    [ -f "$DISK" ] || { echo "Missing $DISK" >&2; exit 1; }
    disk_is_running && { echo "Stop the VM before creating a disk snapshot." >&2; exit 1; }
    [ "$ACTION" = backup ] && SNAPSHOT_NAME="backup-$(date +%Y%m%d-%H%M%S)"
    out=$(snapshot_file "$SNAPSHOT_NAME")
    mkdir -p "$SNAP_DIR"
    echo "Creating compressed snapshot: $out"
    qemu-img convert -p -O qcow2 -c "$DISK" "$out"
    echo "Snapshot created: $out"
    exit 0
fi

if [ "$ACTION" = restore ]; then
    [ "${REZZ_CONFIRM:-}" = YES ] || { echo "Restore is destructive. Re-run with REZZ_CONFIRM=YES." >&2; exit 2; }
    [ -f "$DISK" ] || { echo "Missing $DISK" >&2; exit 1; }
    disk_is_running && { echo "Stop the VM before restoring a snapshot." >&2; exit 1; }
    src=$(snapshot_file "$SNAPSHOT_NAME")
    [ -f "$src" ] || { echo "Snapshot not found: $src" >&2; exit 1; }
    tmp="$DISK.restore.new"
    rm -f "$tmp"
    qemu-img convert -p -O qcow2 "$src" "$tmp"
    mv -f "$tmp" "$DISK"
    echo "Restored $src to $DISK"
    exit 0
fi

if [ ! -f "$KERNEL" ] || [ ! -f "$DISK" ]; then
    echo "No bootable workbench image in $REPO_DIR." >&2
    echo "Build one first: ./build.sh --workbench" >&2
    exit 1
fi
if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "qemu-system-x86_64 not found. Install QEMU first." >&2
    exit 1
fi

mkdir -p "$RUN"
if [ -s "$RUN/qemu.pid" ] && kill -0 "$(cat "$RUN/qemu.pid" 2>/dev/null)" 2>/dev/null; then
    echo "RezzOS-Workbench is already running (pid $(cat "$RUN/qemu.pid"))." >&2
    echo "Stop it first: $0 --stop" >&2
    exit 1
fi
rm -f "$RUN/serial.log" "$RUN/qemu.log" "$RUN/websockify.log" "$RUN/monitor.sock" \
      "$RUN/qemu.pid" "$RUN/websockify.pid"

if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    set -- -accel kvm -cpu host
else
    set -- -accel tcg,thread=multi
fi
ACCEL_ARGS="$*"

USE_VNC=0
case "${WSL_DISTRO_NAME:-}" in
    ?*) IS_WSL=1 ;;
    *)  IS_WSL=0 ;;
esac
if grep -qi microsoft /proc/version 2>/dev/null; then
    IS_WSL=1
fi
if [ "$FORCE_VNC" = 1 ] || [ "$IS_WSL" = 1 ] || { [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; }; then
    USE_VNC=1
fi

if [ "$USE_VNC" = 1 ]; then
    DISPLAY_ARGS="-display vnc=127.0.0.1:$VNC_DISPLAY"
else
    DISPLAY_ARGS=""
fi

if [ "$DAEMON" = 1 ]; then
    qemu-system-x86_64 \
        -name RezzOS-Workbench \
        $ACCEL_ARGS -smp "$CPUS" -m "$MEM" \
        -kernel "$KERNEL" \
        -append "root=/dev/vda rw rootfstype=ext4 rootwait init=/init quiet loglevel=0 console=tty0 console=ttyS0,115200" \
        $DISPLAY_ARGS \
        -vga std -usb -device usb-tablet \
        -virtfs local,path="$SHARE_DIR",mount_tag=hostshare,security_model=none \
        -netdev user,id=net0,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22 \
        -device virtio-net-pci,netdev=net0 \
        -drive file="$DISK",format=qcow2,if=virtio \
        -serial file:"$RUN/serial.log" \
        -monitor unix:"$RUN/monitor.sock",server=on,wait=off \
        -D "$RUN/qemu.log" \
        -pidfile "$RUN/qemu.pid" \
        -daemonize
    rc=$?
    if [ "$rc" -ne 0 ] || [ ! -s "$RUN/qemu.pid" ]; then
        echo "QEMU failed to start (exit $rc)." >&2
        [ -f "$RUN/qemu.log" ] && tail -20 "$RUN/qemu.log" >&2
        exit 1
    fi
else
    qemu-system-x86_64 \
        -name RezzOS-Workbench \
        $ACCEL_ARGS -smp "$CPUS" -m "$MEM" \
        -kernel "$KERNEL" \
        -append "root=/dev/vda rw rootfstype=ext4 rootwait init=/init quiet loglevel=0 console=tty0 console=ttyS0,115200" \
        $DISPLAY_ARGS \
        -vga std -usb -device usb-tablet \
        -virtfs local,path="$SHARE_DIR",mount_tag=hostshare,security_model=none \
        -netdev user,id=net0,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22 \
        -device virtio-net-pci,netdev=net0 \
        -drive file="$DISK",format=qcow2,if=virtio \
        -serial file:"$RUN/serial.log" \
        -monitor unix:"$RUN/monitor.sock",server=on,wait=off \
        -D "$RUN/qemu.log" &
    QEMU_PID=$!
    echo "$QEMU_PID" > "$RUN/qemu.pid"
fi

WEB_PID=""
cleanup() {
    [ -n "$WEB_PID" ] && kill "$WEB_PID" 2>/dev/null || true
    rm -f "$RUN/monitor.sock"
}
[ "$DAEMON" = 0 ] && trap cleanup EXIT INT TERM

if [ "$USE_VNC" = 1 ]; then
    [ -z "${NOVNC_WEB:-}" ] && NOVNC_WEB=$(find_novnc_web || true)
    WS=$(websockify_cmd)
    if [ -n "$WS" ] && [ -n "$NOVNC_WEB" ] && [ -d "$NOVNC_WEB" ]; then
        if [ "$DAEMON" = 1 ]; then
            nohup $WS --web="$NOVNC_WEB" "$NOVNC_BIND:$NOVNC_PORT" "127.0.0.1:$VNC_PORT" \
                > "$RUN/websockify.log" 2>&1 &
            WEB_PID=$!
            echo "$WEB_PID" > "$RUN/websockify.pid"
            sleep 0.5
        else
            $WS --web="$NOVNC_WEB" "$NOVNC_BIND:$NOVNC_PORT" "127.0.0.1:$VNC_PORT" \
                > "$RUN/websockify.log" 2>&1 &
            WEB_PID=$!
            echo "$WEB_PID" > "$RUN/websockify.pid"
        fi
    fi
fi

echo "share : $SHARE_DIR -> /mnt/host"
echo "ssh   : ssh -p $SSH_PORT root@localhost   (password: rezzos)"
if [ "$USE_VNC" = 1 ]; then
    echo "vnc   : vnc://127.0.0.1:$VNC_PORT"
    if [ -n "$WEB_PID" ]; then
        echo "screen: http://localhost:$NOVNC_PORT/vnc.html?autoconnect=true&resize=scale"
    else
        echo "screen: raw VNC only - noVNC web console unavailable"
        if [ -z "$WS" ] || [ -z "$NOVNC_WEB" ] || [ ! -d "$NOVNC_WEB" ]; then
            echo "        $(vnc_install_hint)"
            echo "        or set NOVNC_WEB=/path/to/novnc if files exist elsewhere"
        fi
        echo "        any VNC client (TigerVNC, Remmina, vinagre) can use vnc://127.0.0.1:$VNC_PORT"
    fi
else
    echo "screen: QEMU window (VGA console; login root / rezzos)"
fi
echo "logs  : $RUN/serial.log, $RUN/qemu.log"
if [ "$DAEMON" = 1 ]; then
    echo "stop  : $0 --stop"
    exit 0
fi

wait "$QEMU_PID"
rc=$?
exit "$rc"
