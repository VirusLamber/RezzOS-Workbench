# Load interactive settings (aliases, prompt, history)
[ -f "$HOME/.bashrc" ] && . "$HOME/.bashrc"

# Uncomment below to autostart the X server on tty1
# [[ -z $DISPLAY && $(tty 2>/dev/null) == /dev/tty1 ]] && exec startx

# Autostart tmux only for local interactive logins
if [ -z "$DISPLAY" ] && [ -z "$TMUX" ] && [ -t 0 ] && [ "$TERM" != "dumb" ] && [ -z "$SSH_CLIENT" ] && [ -z "$SSH_TTY" ] && command -v tmux >/dev/null 2>&1; then
    # Mount devpts with proper PTY permissions if missing
    if ! grep -qs '/dev/pts' /proc/mounts; then
        mkdir -p /dev/pts
        mount -t devpts devpts /dev/pts -o gid=5,mode=620,ptmxmode=0666 2>/dev/null || true
    fi

    # Make sure /dev/ptmx points to pts/ptmx (needed for initramfs/minimal systems)
    if [ -e /dev/pts/ptmx ] && [ ! -L /dev/ptmx ]; then
        ln -sf /dev/pts/ptmx /dev/ptmx 2>/dev/null || true
    fi

    # Start tmux only when a controlling terminal is available (prevents tmux server crash)
    if [ -c /dev/tty ] && (exec </dev/tty) 2>/dev/null; then
        exec tmux new-session -A -s rezzos
    fi
fi
