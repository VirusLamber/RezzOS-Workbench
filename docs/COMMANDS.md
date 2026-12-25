## Power Management
| Command | Description |
|---------|----------|
| `poweroff` | Shut down system cleanly |
| `reboot` | Reboot system cleanly |
| `hibernate` | Suspend system state to disk/RAM |
| `shutdown [opts] [time]` | Multi-purpose system shutdown utility (`-h`, `-r`, `-z`, `now`) |



## Services (runit)
| Command | Description |
|---------|----------|
| `rsv list` | List enabled services & their status |
| `rsv available` | List all available services in `/etc/sv` |
| `rsv status <name>` | Show status of a specific service |
| `rsv log <name>` | View log file of a specific service |
| `rsv up <name>` | Start a service |
| `rsv down <name>` | Stop a service |
| `rsv restart <name>` | Restart a service |
| `rsv enable <name>` | Enable service (symlink to auto-start at boot) |
| `rsv disable <name>` | Disable service (remove auto-start symlink) |
| `rsv create <name> "<cmd>"` | Create a new custom service in `/etc/sv` |

## System & Setup
| Command | Description                                                                                   |
|---------|-----------------------------------------------------------------------------------------------|
| `rezzinstall` / `install-rezzos` | Graphical GTK3 installer to install RezzOS onto disk/SSD with initial setup (desktop profile only) |
| `disk-install [--disk DEV] [--root PART --data PART] [--hostname H] [--user U] [--keymap us,ru] [--font F] [--swap-size 2G] [--encrypt-data] [--yes]` | CLI installer: partitions the target disk, copies the running system and installs GRUB (UEFI/BIOS). `--swap-size` controls the swapfile (default 2G, `0` disables); `--encrypt-data` LUKS2-encrypts the data partition (`/mnt/disk`, unlocked by `init` via `/etc/crypttab` at boot — the root filesystem itself stays unencrypted). Works on the workbench image and the live ISO; passwords are prompted, everything else has flags/defaults. Backend: `/usr/share/rezzos/rezzinstall-backend.sh` |
| `rezzconfig` / `config` | Graphical GTK3 control center & system configuration (desktop profile only)                   |
| `rezzkeymap [set\|ru\|us]` | Keyboard & language layout switcher (RU/EN, toggle hotkeys)                                   |
| `rezzuser` | User management utility (add, remove, passwd, lock, groups)                                   |
| `rezzfetch` / `fetch` | System info banner & specs; custom logo via `--logo file` or `~/.config/rezzfetch/logo` |
| `rezzhw` | Hardware diagnostics utility                                                                  |
| `rezzbrowser` | Minimal browser for system (desktop profile only)                                            |
| `rezzedit` | Code editor (desktop profile only)                                                           |
| `rezzabout` | Version and links (desktop profile only)                                                     |
| `rezzdoctor` | System diagnostic & health check                                                              |
| `rezzwifi` | Wi-Fi manager: status, scan, connect, saved networks                                          |
| `rezzusb` | USB/removable disk manager: list, mount, umount, eject, format, fsck                          |
| `rezzaudio` | Audio control: status, list, set <0-100>, up/down [step], mute/unmute/toggle, test. Mutating commands auto-elevate via sudo for wheel users |
| `rezztz` | Timezone viewer/setter: list zones in a region, set & persist a timezone                      |
| `rezzrecovery` | RezzOS recovery utility. Allows you to check the system, enter the recovery shell, and reboot. |
| `brightness [get\|set\|up\|down\|max\|min\|restore]` | LCD backlight control: show/set percent, step up/down, persist to `/etc/brightness` (re-applied by the `91-backlight.rules` udev rule when the device appears). Mutating commands auto-elevate via sudo |
| `swap create [size]` | Create & activate swap file on persistent disk                                                |
| `swap status` | Check swap memory status                                                                      |
| `fw [status\|reload\|allow\|deny]` | nftables firewall helper. Default policy drops all inbound except ssh (22), DHCP replies and established sessions. `fw allow 8080` / `fw allow 53/udp` opens a port (persisted in `/etc/nftables.d/allow.nft`), `fw deny` blocks one, `fw reload` re-applies `/etc/nftables.conf`, `fw status` lists the ruleset. The `fw` runit service loads the ruleset at boot. |

## Font & Display
| Command | Description |
|---------|----------|
| `font list` | List all available built-in kernel console fonts |
| `font set <name>` | Change OS font (e.g. `font set SUN12x22` or `font set TER16x32`) |
| `font current` | Show currently active OS font |

## Workbench developer utilities

Console-first helpers added for the `--workbench` profile. They are plain
`/bin/sh` and busybox only, so they work on the minimal image with no packages
installed, and they are equally useful on the full desktop build.

| Command | Description |
|---------|-------------|
| `rezzhelp` | Single reference for every built-in utility. `rezzhelp` lists them by category, `rezzhelp <name>` prints one page, `rezzhelp -s <word>` searches. The whole reference is built into the script, so it works offline and on the VGA console. |
| `rezzgrep [opts] <pattern> [path...]` | Recursive grep that skips `.git`, `node_modules`, `target`, `dist`, `build`, `__pycache__`, `.cache`, `vendor`, `.venv`, `venv`, dot files and binary files (busybox grep has no `--exclude-dir`). Options: `-i`, `-F`, `-w`, `-l`, `-c`, `-e <pat>`, `--hidden`, `--no-ignore`. Output `path:line:match`; exit 0 found, 1 nothing, 2 usage. |
| `rezztodo [opts] [path...]` | Scan a tree for `TODO`/`FIXME`/`HACK`/`XXX`/`BUG`/`NOTE` as whole words, grouped per file and coloured per type, with a summary count. Options: `-t TYPE[,TYPE]`, `-i`, `-c`, `--no-ignore`. Same ignore list as `rezzgrep`. |
| `rezzserve [opts] [port] [dir]` | Foreground static HTTP server on busybox `httpd` for one directory (default port 8000). Picks the next free port if the one asked for is taken, prints the local URL, the guest IP and the `ssh -p 2222 -L PORT:127.0.0.1:PORT root@localhost` tunnel needed to reach it from the host. Options: `-p`, `-d`, `-b`. |
| `rezzports [opts] [filter]` | Listening sockets with the owning process, read straight from `/proc/net/{tcp,tcp6,udp,udp6}` and `/proc/<pid>/fd` (no `ss`/`lsof` in the image). Columns `PROTO LOCAL STATE PID PROCESS`, plus `REMOTE` with `-a`. The filter is a port number or a process name substring. |
| `rezzwatch [opts] [dir] -- <cmd>` | Re-run a command when files change (polling, no inotify). Snapshots `mtime size path`, ignores `.git`, `node_modules`, `target`, `dist`, `build`, `__pycache__`, `*.swp`, `*~`, `*.tmp`. Options: `-i <seconds>`, `-d <dir>`, `--no-clear`. Shortcuts: `rezzwatch test\|build\|run [dir]` runs the matching `rezzproject` action, `rezzwatch make [args]` runs `make`. Prints a separator with the time and exit code after every run; Ctrl+C exits 130. |
| `rezzdesk [clock\|tasks\|procs\|tz]` | Desktop companion for the workbench JWM desktop. `rezzdesk` prints what the desktop shows (clock, session state, open windows), `rezzdesk clock` prints the clock line, `rezzdesk tasks` lists the open X windows plus processes (needs python3 for the window list; falls back to `ps`), `rezzdesk procs` is a compact process view, `rezzdesk tz [ZONE]` shows or sets the clock timezone (`/etc/timezone` + `/etc/localtime`; needs `tzdata` for zoneinfo). |
| `rezzsys [-w [SECONDS]] [--no-color]` | Compact system dashboard built from `/proc`, `df`, `ip` and `ps`: host/kernel, uptime, load, CPU model, memory, swap, root filesystem, `/mnt/host` share, network, enabled runit services and the top five processes by RSS. `-w` refreshes in place (default 2 s, Ctrl+C stops); `--no-color` prints plain text. No packages needed; 16-colour foreground only and stays inside 80 columns. |
| `rezznet status\|dns\|route\|ping\|http\|ssh\|all` | Network diagnostics for interfaces, default route, DNS resolver, gateway reachability and HTTP(S) access. Uses `ip`, `nslookup`, `ping` and `wget` already present in the image. `rezznet ssh` shows sshd state, guest addresses and the host-side `ssh -p 2222 root@localhost` command; `rezznet ssh user@host [port]` connects to a remote host. |
| `rezzlog [boot\|service NAME\|follow\|dmesg]` | View system messages, kernel messages and runit service logs without journald. `follow` tails `/var/log/messages`. |
| `rezzproject new TYPE DIR` | Starter projects for C, C++, Rust, Go, Node.js and Python. `detect`, `build`, `test` and `run` select the usual command from project files. |
| `rezzmux dev [DIR]` | Creates a four-pane tmux development session with an interactive shell, `rezzsys -w`, `rezzlog follow` and a free pane. `attach`, `list`, `kill [session]` and `reset` manage it. |
| `rezzmenu` | Interactive VGA/SSH-safe menu for the dashboard, health check, fetch, help, ports, network, services, packages and backup manifest. |
| `rezzrun TITLE COMMAND [ARG...]` | Opens `rterm` around a console utility and keeps the window readable: sets the title with OSC, runs the command and waits for Enter. Used by the JWM root menu for `rezzmenu`, `rezzsys`, `rezzfetch`, `rezzdoctor` and `rezzhelp`. |
| `rezzlogout` | Closes the JWM session and user GUI programs, writes `/run/rezz-login.request` and exits JWM; the `.xinitrc` session loop shows `rezzlogin` on the same X display. Bound to the login tray button and root-menu "Log out". |
| `rezzbackup init\|create\|list\|restore\|manifest\|export-toolchain` | Prepares the `.rezz/{backups,exports,projects,logs}` workspace (on `/mnt/host` or `/root/.rezz`), archives `/etc`, `/root`, `/home`, `/var/lib/rpack` and the APK/toolchain manifest, restores archives, and exports a reproducible toolchain bundle (`world.packages`, `versions.txt`, `manifest.txt`, `reproduce.sh`) to `.rezz/exports/<name>.tar.gz`. On an installed system archives go to `/mnt/disk/backups` (the data partition); `REZZ_BACKUP_DIR` overrides the destination. |
| `rezzsplash start\|step\|done\|clear` | Graphical boot splash drawn on `/dev/fb0` from `/init` on workbench images: `rezzfb` renders `/usr/share/rezzos/logo.png` (from `images/logo.png`) with a progress bar and boot stage line; without a framebuffer it falls back to foreground 16-colour ANSI on `/dev/tty1`. Never touches serial or SSH. The finished splash stays on screen until the desktop takes over VT 7. |
| `rezzprofile list\|show\|install\|load\|remove\|save\|diff` | Repeatable APK/toolchain profiles. Built-ins: `cpp`, `web`, `rust`, `go`, `python`, `full-dev`; aliases `c-cpp`, `web-node`, `py`, `full`; `load` is an alias for `install`. Saved profiles live in `~/.config/rezzos/profiles`. `rezztool` is an alias. |
| `pkg [status\|update\|upgrade\|outdated\|install\|remove\|search\|info\|depends\|list\|world\|repo\|clean\|doctor]` | Unified RezzOS package manager (aliases `rpack`, `rp`, `rezzpkg`): apk-backed install/remove/upgrade, local `.apk` files (`pkg install ./foo.apk`), native `.rpack` packages (`pkg install ./foo.rpack` or `pkg install https://…/foo.rpack` — gzipped tar with an `rpack.conf` manifest and a `data/` payload, optional `depends=` apk packages and `scripts/post-install`), repository management (`pkg repo add\|remove\|list`), index cache status and `pkg doctor` checks for apk, repositories, DNS, cached indexes, CA certificates and repository reachability. `install`, `upgrade` and `outdated` automatically run `apk update` first when the index cache is older than `RPACK_INDEX_MAX_AGE_DAYS` days (default 3); a failed refresh falls back to the cached indexes. `apk` remains available underneath for low-level operations. |

### Workbench desktop (JWM, solid background)

The `--workbench` image carries a deliberately bare X session: **JWM** with a
single solid background colour (`#1e1e1e`) and a 28 px bottom panel. The panel
has **shutdown**, **reboot** and **login** buttons on the left, followed by a
**task list** of open windows and a **clock**. Right-click on the desktop
opens a menu with `rterm`, the workbench menu, system dashboard, `rezzfetch`,
`rezzdoctor`, `rezzhelp`, log out, restart and exit. There is no file explorer,
no wallpaper, no launcher and no pager.

| Piece | Where |
|-------|-------|
| JWM config | `/etc/system.jwmrc` (one desktop, `Background type="solid"`, `<Tray>` with three `<TrayButton>`s + `<TaskList/>` + `<Clock/>`, flat `#2d2d2d` window style). Tray icons are `/usr/share/jwm/rezz-{power,reboot,login}.png` |
| Login screen | `/usr/bin/rezzlogin` (built from `src/rezzlogin.c`): full-screen X11/Xft password prompt checked against `/etc/shadow` with `crypt()`. `/usr/bin/rezzlogout` ends the JWM session and leaves `/run/rezz-login.request`; the session loop in `.xinitrc` runs `rezzlogin` and starts JWM again after a successful login. Boot skips the login screen and goes straight to the desktop |
| Menu wrapper | `/usr/bin/rezzrun TITLE COMMAND [ARG...]` opens `rterm` around console utilities (`rezzmenu`, `rezzsys`, `rezzfetch`, `rezzdoctor`, `rezzhelp`) and keeps the window open until Enter |
| Session startup | `/root/.xinitrc` on workbench (or `/etc/X11/xinit/xinitrc` for a regular user): TZ from `/etc/timezone`, keymap, no `rcomp` on workbench, JWM/login loop |
| Service | `/etc/sv/gui/run`, enabled in `/etc/runit/runsvdir/default/gui`. Starts `startx -- :0 vt7 -keeptty` detached from the serial console so Xorg owns VT 7; uses uid 1000 when `/home/user` exists, root otherwise (workbench) |
| Input (mouse/keyboard) | `udev` runit service (`/etc/sv/udev/run`, enabled in `/etc/runit/runsvdir/default/udev`) + `xf86-input-libinput`. Xorg registers `QEMU QEMU USB Tablet` (noVNC pointer), the AT keyboard and the PS/2 mouse; without udev the desktop shows but the pointer is frozen |
| Xorg driver | `/etc/X11/xorg.conf.d/20-modesetting.conf` - `modesetting` driver on the kernel's `bochs-drm` KMS device (`/dev/dri/card0`, 1280x800 `/dev/fb0`) under QEMU `-vga std` without `nomodeset`; the same framebuffer shows the boot logo before X starts |
| Clock / tasks from the shell | `rezzdesk` (`rezzdesk clock`, `rezzdesk tasks`), `rsv restart gui` to relaunch |
| Desktop hotkeys | `Super+Return`/`Ctrl+Alt+t` terminal, `Super+d`/`Super+space` rofi launcher, `Super+Esc` window switcher, `Super+s` screenshot (scrot), `Ctrl+Alt+Esc` log out, `XF86MonBrightness*` backlight, `XF86Audio*` volume/mute — all in `/etc/system.jwmrc` |

After the `rezzfb` logo splash and progress screen the desktop starts on boot
with no text login prompt flashing on tty1 and appears in the noVNC console
(`http://localhost:6080/vnc.html`) and on a local QEMU display. SSH, serial and
the extra text consoles (tty2-tty4) still give text logins; if Xorg exits, tty1
falls back to getty. The login button (or "Log out" in the root menu) closes
the session and shows the graphical `rezzlogin` password prompt on the same X
display; entering the root password (default `rezzos`) restarts the desktop.
Extra GUI programs are installed on demand (`python3` for the window list,
`tzdata` for timezones) - the disk is persistent. The workbench terminal
`rterm` is built from `src/rterm.c` and started from the JWM root menu as
`/usr/bin/rterm`.

Improved for the workbench:

| Command | Change |
|---------|--------|
| `rezzdoctor [--fix] [--json] [--verbose]` | Now workbench-aware: on an image with `/etc/workbench` it checks the ext4 root (device, `rw`, writability, free space), the `/mnt/host` 9p share, the base and optional toolchains, the workbench tool set, `/var/cache/apk` indexes and runit services, and drops the wording about the root filesystem living in RAM. `--fix` safely mounts the host share, starts stopped services, runs `apk update` when the index is missing and creates a missing user home; `--json` prints machine-readable results; `--verbose` adds environment and toolchain details. On any other image the `/mnt/disk` and `pkg` checks run exactly as before. |
| `rezzbench` | Login banner now also prints free space on `/` (`disk / 3.5G free of 4.8G`) and points at `rezzhelp` in the tip line. |
| `help` | Was a stale hand written list (nano, pkg, startx). It now hands over to `rezzhelp` and prints the current reference. |
