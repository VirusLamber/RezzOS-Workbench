#!/bin/sh
export DISPLAY=:0
export QT_STYLE_OVERRIDE=kvantum

if [ -r "$HOME/.timezone" ]; then
    TZ=$(tr -d ' \t\r\n' < "$HOME/.timezone" 2>/dev/null || true)
elif [ -r /etc/timezone ]; then
    TZ=$(tr -d ' \t\r\n' < /etc/timezone 2>/dev/null || true)
fi
[ -n "${TZ:-}" ] && export TZ

mkdir -p /var/lib/dbus
dbus-uuidgen --ensure 2>/dev/null || true

if [ -x /usr/bin/dbus-launch ]; then
    eval $(dbus-launch --sh-syntax --exit-with-session)
fi

LAYOUT="us,ru"
TOGGLE="grp:alt_shift_toggle,grp_led:scroll"
if [ -f /etc/keymap.conf ]; then
    . /etc/keymap.conf
elif [ -f /mnt/disk/etc/keymap.conf ]; then
    . /mnt/disk/etc/keymap.conf
fi

if command -v setxkbmap >/dev/null 2>&1; then
    if [ -n "$TOGGLE" ]; then
        setxkbmap -layout "$LAYOUT" -option "$TOGGLE" 2>/dev/null || setxkbmap -layout "$LAYOUT" 2>/dev/null || true
    else
        setxkbmap -layout "$LAYOUT" -option "" 2>/dev/null || true
    fi
fi

if [ -x /usr/bin/rcomp ]; then
    rcomp &
fi

if command -v pulseaudio >/dev/null 2>&1; then
    pulseaudio --start --exit-idle-time=-1 >/dev/null 2>&1 || true
fi

if command -v blueman-applet >/dev/null 2>&1; then
    blueman-applet >/dev/null 2>&1 &
fi

if command -v startlxqt >/dev/null 2>&1; then
    exec startlxqt
fi

if [ -x /usr/bin/rezzlogin ] && [ -x /usr/bin/jwm ]; then
    while :; do
        if [ -e /run/rezz-login.active ]; then
            rm -f /run/rezz-login.active
            sudo env "DISPLAY=$DISPLAY" \
                "XAUTHORITY=${XAUTHORITY:-$HOME/.Xauthority}" \
                /usr/bin/rezzlogin || break
        fi
        /usr/bin/jwm -f /etc/system.jwmrc
        if [ -e /run/rezz-login.request ]; then
            rm -f /run/rezz-login.request
            : > /run/rezz-login.active
            continue
        fi
        break
    done
else
    exec jwm -f /etc/system.jwmrc
fi
