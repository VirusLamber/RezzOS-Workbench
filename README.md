<!--
  README.md — RezzOS-Workbench
  Fork of Rezzev/RezzOS with a console-first developer workstation profile
-->

# RezzOS-Workbench

<p align="center">
  <a href="https://viruslamber.github.io/RezzOS-Workbench/"><b>Official website</b></a>
  &nbsp;·&nbsp;
  <a href="https://github.com/VirusLamber/RezzOS-Workbench/releases"><b>Releases</b></a>
  &nbsp;·&nbsp;
  <a href="docs/COMMANDS.md"><b>Docs</b></a>
</p>

<p align="center">
  <a href="https://github.com/VirusLamber/RezzOS-Workbench/releases/tag/v1.1-de"><img src="https://img.shields.io/github/v/tag/VirusLamber/RezzOS-Workbench?label=release&color=orange" alt="Latest release"></a>
  <a href="https://github.com/VirusLamber/RezzOS-Workbench/actions/workflows/build.yml"><img src="https://github.com/VirusLamber/RezzOS-Workbench/actions/workflows/build.yml/badge.svg" alt="CI build status"></a>
  <img src="https://img.shields.io/badge/kernel-6.6.40-blue" alt="Kernel 6.6.40">
  <img src="https://img.shields.io/badge/license-GPL--3.0-green" alt="GPL-3.0">
  <img src="https://img.shields.io/badge/ISO-~522%20MB-informational" alt="ISO size ~511 MB">
</p>

<p align="center">
  <img src="images/logo.png" alt="RezzOS Workbench logo" width="180">
  &nbsp;&nbsp;
  <img src="images/sharku.webp" alt="Sharku, the RezzOS mascot" width="180">
</p>

<p align="center">
  <img src="images/ss.png" alt="RezzOS Workbench desktop" width="720">
</p>

<p align="center"><i>Meet Sharku — the official RezzOS mascot. He lives at <code>/usr/share/rezzos/sharku.png</code>, pops up during first-run setup and guards the 404 page.</i></p>

---

## Quick start

```sh
git clone https://github.com/VirusLamber/RezzOS-Workbench && cd RezzOS-Workbench
./start-workbench.sh --daemon --vnc   # boots the VM, VNC on :5901
```

Open `http://localhost:6080/vnc.html` (or any VNC client on `127.0.0.1:5901`),
log in as `user` / `rezzos` — you get a persistent Linux desktop with a full
toolchain. SSH: `ssh -p 2222 user@localhost`.

<details>
<summary><b>…or download a prebuilt image (no compilation)</b></summary>

Prebuilt images are on the
[Releases](https://github.com/VirusLamber/RezzOS-Workbench/releases) page —
download the archive, unpack, run `./start-workbench.sh`. Building from
source: `./build.sh --workbench` (Alpine/Docker, see `Dockerfile` and
`docs/BUILD_GUIDE.md`).

VS Code Remote-SSH works out of the box: connect to `localhost:2222`
(`user`/`rezzos`). Details in `docs/`.

</details>

---

## Contents

- [Editions](#editions)
- [What you get](#what-the-workbench-profile-gives-you)
- [Building](#building)
- [Running the VM](#running-the-vm)
- [Inside the guest](#inside-the-guest)
- [Boot & desktop](#boot-and-desktop-workbench)
- [Persistence](#persistence)
- [Troubleshooting](#if-packages-wont-download)
- [Documentation](#documentation)
- [Links](#links)
- [Contributors](#contributors)
- [Mascot](#mascot)
- [License](#license)

---

A minimalist, persistent **programming workstation** forked from
[Rezzev/RezzOS](https://github.com/Rezzev/RezzOS). Same Linux 6.6.40 kernel,
BusyBox, musl, runit and apk base — with build profiles that trade weight for
desktop polish, all booting a real ext4 root from `disk.qcow2` so installed
packages and your files survive reboots.

## Editions

| Edition | Build flag | Desktop | ISO size | Best for |
|---------|-----------|---------|----------|----------|
| **Workbench** | `./build.sh --workbench` | JWM, console-first | ~394 MB | Development, SSH, minimal footprint |
| **Desktop (LXQt)** | `./build.sh --lxqt` | LXQt panel + pcmanfm-qt + openbox | ~511 MB | Daily-driver desktop, printers, Wi-Fi GUI |
| **Minimal** | `./build.sh` | Text console | smallest | Servers, appliances, learning |

The **LXQt edition** (`v1.1-de`) ships Numix icons + Kvantum theme, custom
wallpapers, a step-by-step first-run wizard (language → Wi-Fi → sound →
printer), connman networking, blueman Bluetooth, CUPS printing and a
PulseAudio volume applet — all inside ~525 MB.

<details>
<summary><b>LXQt edition feature list</b></summary>

- **OOBE wizard** — `rezzoobe` runs once at first login: welcome (with Sharku),
  keyboard layout/language, Wi-Fi setup, sound test, printer config.
- **Network** — connman backend + LXQt network applet in the panel.
- **Bluetooth** — blueman applet in the system tray.
- **Printing** — CUPS + cups-filters + hplip + `system-config-printer`.
- **Sound** — PulseAudio + `pavucontrol` volume control in the tray.
- **Security** — nftables firewall (`fw status|reload|allow|deny`).
- **Hardware** — USB automount (NTFS/exFAT/UDF), backlight keys, GPU firmware.
- **Packages** — `rpack`/`pkg` with `install`, `upgrade`, `outdated`, auto
  index refresh.

</details>

## What the workbench profile gives you

- **Compact desktop + console-first workflow** — a lightweight JWM/Xorg
  session (solid background, task list, clock) alongside the VGA, serial and
  SSH consoles; no browser, office suite or heavy GTK/mesa stack.
- **Base toolchain in the image** — `gcc`, `musl-dev`, `make`, `cmake`, `git`,
  `gdb`, `strace`, `helix`, `openssh`, `apk` and Python 3.12.
- **Persistent root on `disk.qcow2`** — a 5 GB ext4 filesystem booted as
  `root=/dev/vda rw rootfstype=ext4 rootwait init=/init`, with no initrd. Every
  change in `/etc`, `/root`, `/home`, `/usr` and every `pkg install` (or `apk
  add`) is kept across reboots.
- **Extra languages on the disk** — this workbench's `disk.qcow2` already has
  `g++`, Node.js + npm, Rust + Cargo, Go and `pip` installed. A fresh
  `./build.sh --workbench` builds the disk with just the base toolchain; install
  extra tools on the running guest with `pkg install` and they persist.
- **SSH** — host `127.0.0.1:2222` is forwarded to guest `sshd` (OpenSSH).
- **9p host share** — the directory you start the launcher from is mounted at
  `/mnt/host` in the guest (read/write).
- **Coloured console shell** — `/etc/rezzos-shell.sh` provides a 16-colour
  palette (no background fill), coloured `ls`/`grep`/`diff`, a two-line prompt
  and a colour `rezzbench` login banner on the VGA console and over SSH.

### Installed toolchain (this image)

| Tool | Version | Where |
|------|---------|-------|
| GCC / g++ | 13.2.1 | gcc in base image, g++ installed on disk |
| make / cmake | 4.4.1 / 3.29.3 | base image |
| git / gdb / strace | 2.45.4 / 14.2 / 6.9 | base image |
| helix / Python / pip | 24.3 / 3.12.13 / 24.0 | base image + disk (pip) |
| Node.js / npm | 20.15.1 / 10.9.1 | installed on disk |
| Rust / Cargo | 1.78.0 / 1.78.0 | installed on disk |
| Go | 1.22.10 | installed on disk |
| OpenSSH | 9.7p1 | base image |

<details>
<summary><b>Install optional toolchains on the persistent disk</b></summary>

```sh
pkg update
pkg install g++ nodejs npm rust cargo go py3-pip
```

`pkg` is the unified RezzOS package command (`rpack`, `rp` and `rezzpkg` are
aliases); the same operations still work through low-level `apk` if needed.

</details>

The workbench builders are cached under `dl_cache/`; rebuilding after a clean
checkout re-downloads only missing pieces.

## Building

Build as root (or via `doas`/`sudo`) on Alpine Linux or an Alpine WSL distro.
The required build dependencies are:

```sh
apk add build-base linux-headers flex bison elfutils-dev openssl-dev perl bc \
        cpio gzip wget tar e2fsprogs qemu-img fakeroot
```

`qemu-system-x86_64` is needed to run the result, and `websockify` + `novnc`
are optional for the browser console.

> **Keep the repository on a Linux filesystem.** In WSL, clone/copy it inside
> the distro (for example `/root/RezzOS-Workbench`) rather than under `/mnt/c`.
> NTFS/9p drops symlinks and setuid bits, which breaks the image and QEMU disk
> locking.

Then from the repository root:

```sh
./build.sh --workbench   # dev workstation
./build.sh --lxqt        # LXQt desktop ISO
./build.sh               # minimal image
```

The build produces:

- `bzImage` — Linux 6.6.40 kernel.
- `rootfs.cpio.gz` — self-contained live RAM image (~366 MB compressed) with
  the base workbench toolchain and minimal JWM desktop. Useful for inspection
  or live boot.
- `disk.qcow2` — persistent 5 GB ext4 root built from the assembled rootfs.
  **A clean `./build.sh --workbench` recreates it from scratch**, so stop the VM
  and back up `disk.qcow2` first if you want to keep packages installed inside
  the guest.
- `rezzos.iso` — live BIOS+UEFI ISO (built when `grub-mkrescue` and `xorriso`
  are installed on the build host). The ISO boots a live system with the
  rootfs in RAM; to get a normal install on a real disk, boot it and run
  `sudo disk-install` (or the `installer` GUI wizard) inside the guest — it
  partitions the target, copies the system and installs GRUB for UEFI or BIOS.

Boot command line used by the launcher (installed mode):

```text
root=/dev/vda rw rootfstype=ext4 rootwait init=/init quiet loglevel=0 console=tty0 console=ttyS0,115200
```

## Running the VM

```sh
./start-workbench.sh --daemon --vnc # start in background with VNC/noVNC
./start-workbench.sh --daemon      # start in background (local window if available)
./start-workbench.sh --stop        # power it off
./start-workbench.sh --disk-info   # inspect the persistent disk
./start-workbench.sh --check       # verify qemu/VNC prerequisites
./start-workbench.sh --backup      # compressed snapshot before changes
./start-workbench.sh --list-snapshots
```

The launcher uses KVM when `/dev/kvm` is available and multi-threaded TCG
otherwise (including inside WSL). It boots from `disk.qcow2`, shares the current
directory at `/mnt/host`, forwards SSH, and prints the connection details:

```text
share : /path/to/repo -> /mnt/host
ssh   : ssh -p 2222 root@localhost   (password: rezzos)
vnc   : 127.0.0.1:5901
screen: http://localhost:6080/vnc.html?autoconnect=true&resize=scale
logs  : /tmp/rezzos-workbench/serial.log, /tmp/rezzos-workbench/qemu.log
```

Open the **screen** URL to see the guest display: the boot splash with the
RezzOS Workbench logo, then the desktop. From a terminal on the host:

```sh
ssh -p 2222 root@localhost       # password: rezzos
```

Drop `--daemon` to run in the foreground instead; on a machine with
`DISPLAY`/`WAYLAND_DISPLAY` a normal QEMU window opens, and `--vnc` forces the
noVNC console. Environment variables: `MEM` (default `2G`), `CPUS` (`4`),
`SSH_PORT` (`2222`), `SHARE_DIR` (current directory), `VNC_DISPLAY` (`1` ->
port 5901), `NOVNC_PORT` (`6080`), `NOVNC_BIND` (`0.0.0.0`), `NOVNC_WEB`
(auto-detected), `REZZ_RUN_DIR` (`/tmp/rezzos-workbench`).

<details>
<summary><b>Browser console prerequisites (websockify + novnc)</b></summary>

The browser console needs two host packages: `websockify` and `novnc`
(e.g. `sudo dnf install python3-websockify novnc`, `sudo apt install
websockify novnc`, on FreeBSD `pkg install novnc py311-websockify` — check
`pkg search websockify` for the exact name). Without them the launcher still
works: any VNC viewer (TigerVNC, Remmina, vinagre) can connect to the printed
`vnc://127.0.0.1:5901` address. `python3 -m websockify` is used automatically
when the module is installed but the `websockify` binary is not. Run
`./start-workbench.sh --check` to see what is missing.

</details>

> Passwords `root`/`rezzos` and `user`/`rezzos` are development defaults, and
> ports are bound to localhost only. Change the passwords (`passwd root`) for
> any untrusted environment.

<details>
<summary><b>Snapshots & restore</b></summary>

Snapshots are written to `.rezz-snapshots/` and require the VM to be stopped.
Restoring is intentionally guarded:

```sh
REZZ_CONFIRM=YES ./start-workbench.sh --restore backup-YYYYMMDD-HHMMSS
```

</details>

<details>
<summary><b>WSL notes</b></summary>

The tested setup runs an Alpine WSL distro (`RezzBench`) with:

```sh
apk add qemu-system-x86_64 qemu-img e2fsprogs fakeroot websockify novnc \
        openssh-client sshpass
```

Build inside the WSL filesystem, e.g. copy to `/root/wb`:

```sh
cd /root/wb
./build.sh --workbench
./start-workbench.sh --daemon
```

WSL forwards `localhost:6080` (noVNC) and `localhost:2222` (SSH) from Windows
to the distro, so the browser tab and SSH work directly from Windows. The
`SHARE_DIR` seen as `/mnt/host` defaults to the guest's current directory in
WSL (for example `/root/wb/hostshare`); set `SHARE_DIR=...` to share another
path. Files visible in `/mnt/host` come from that WSL path, not from the
Windows `C:` path.

</details>

## Inside the guest

<details>
<summary><b>All built-in utilities (click to expand)</b></summary>

- `rezzbench` — coloured banner shown at login (or run `rezzbench` to see it
  again). It lists only tools that are actually installed, the `/mnt/host`
  share status and free space on `/`.
- `rezzhelp` — the single reference for every built-in utility: `rezzhelp`
  lists them by category, `rezzhelp <name>` prints one page, `rezzhelp -s
  <word>` searches. It is built into the script, so it works offline and on the
  VGA console; `help` is an alias for it.
- `rezzgrep <pattern> [path]` — recursive grep that skips `.git`,
  `node_modules`, `target`, `dist`, `build`, `__pycache__`, `vendor`, dot files
  and binaries, which busybox `grep -r` cannot do.
- `rezztodo [path]` — TODO/FIXME/HACK/XXX/BUG/NOTE report grouped per file,
  coloured per type, with a count.
- `rezzserve [port] [dir]` — throwaway static HTTP server on busybox `httpd`,
  picks a free port and prints the ssh tunnel that makes it reachable from the
  host.
- `rezzports [filter]` — listening sockets with the owning process, read from
  `/proc/net` (the image has no `ss` or `lsof`).
- `rezzwatch [dir] -- <cmd>` — re-run a command when files change (polling, no
  inotify), printing the time and exit code of every run. Shortcuts:
  `rezzwatch test|build|run [dir]` via `rezzproject`, `rezzwatch make [args]`.
- `rezzdesk [clock|tasks|procs|tz]` — terminal side of the workbench desktop
  (JWM, solid background, task list + clock only, no file explorer).
  `rezzdesk` prints what the desktop shows; `rezzdesk tasks` lists the open
  windows (needs `pkg install python3`) and processes; `rezzdesk tz ZONE` sets
  the clock timezone.
- `rezzsys [-w [SECONDS]] [--no-color]` — compact system dashboard read
  straight from `/proc`, `df`, `ip` and `ps`: uptime, load, CPU, memory,
  swap, root disk, `/mnt/host`, network, enabled services and the top five
  processes. `rezzsys -w` refreshes in place (default every 2 s).
- `rezzproject new TYPE DIR` — create C, C++, Rust, Go, Node.js or Python
  starter projects; `detect`, `build`, `test` and `run` use the project files.
- `rezzbackup init|create|list|restore|manifest|export-toolchain` — prepare the
  `.rezz/{backups,exports,projects,logs}` workspace, save `/etc`, `/root`,
  `/home` and the package manifest under `.rezz/backups`, and export a
  reproducible toolchain bundle (`world.packages`, `versions.txt`,
  `manifest.txt`, `reproduce.sh`) to `.rezz/exports/<name>.tar.gz`.
- `rezzsplash` / `rezzfb` — graphical boot splash: draws `images/logo.png`
  with a progress bar and boot stage lines on `/dev/fb0` (VGA/noVNC console),
  falling back to 16-colour ANSI text if no framebuffer is available; started
  from `/init` on workbench images before the desktop.
- `rezzprofile` / `rezztool` — install repeatable package profiles (`cpp`,
  `web`, `rust`, `go`, `python`, `full-dev`; aliases `c-cpp`, `web-node`, `py`,
  `full`), save the current APK world, and use `load` as an alias for `install`.
- `pkg` (aliases `rpack`, `rp`, `rezzpkg`) — unified RezzOS package manager
  over `apk`: `pkg update`, `pkg install <name>`, `pkg remove`, `pkg upgrade`,
  `pkg search`, `pkg info`, `pkg depends`, `pkg list`, `pkg world`, `pkg repo`,
  `pkg clean` and `pkg doctor`. Everything installs onto the persistent ext4
  disk and survives reboots. `pkg doctor` checks apk, repositories, DNS,
  cached indexes, CA certificates and repository reachability. Low-level `apk`
  remains available underneath.
- `rezznet` — inspect interfaces, DNS and routes, ping the gateway, check
  HTTP(S) reachability and show or start SSH access (`rezznet ssh`).
- `rezzlog` — view boot, kernel and runit service logs without journald.
- `rezzmux dev` — open a tmux layout with a shell, live `rezzsys`, log follower
  and a free pane; `rezzmux kill [session]` closes it.
- `rezzmenu` — keyboard menu for the most common workbench commands.
- `rezzdoctor` — health check with `--fix` (safe repairs), `--json` and
  `--verbose`.
- `/mnt/host` — read/write 9p share of the launcher's working directory.
- `rezzfetch` (alias `fetch`) — RezzOS system info fetch with a logo panel.

</details>

### Boot and desktop (workbench)

The workbench boots through a graphical splash (`rezzsplash` + `rezzfb`): the
RezzOS Workbench logo from `images/logo.png` (`/usr/share/rezzos/logo.png`) is
drawn on the 32bpp `/dev/fb0` framebuffer with a progress bar and boot stage
lines, then Xorg takes over VT 7 and the desktop appears. There is no separate
login prompt on the workbench console before the desktop; SSH and the serial /
extra text consoles keep working as before. On images without a framebuffer,
`rezzsplash` falls back to the 16-colour ANSI text logo on `/dev/tty1`.

The bare JWM desktop (solid `#1e1e1e` background and a bottom panel) starts
automatically on boot. The panel carries three power buttons on the left -
**shutdown**, **reboot** and **login** - followed by the task list and the
clock. The login button (`rezzlogout`) closes the session and shows the
graphical `rezzlogin` password screen on the same X display; entering the root
password starts a fresh JWM desktop again. The right-click menu opens `rterm`,
the workbench menu, the system dashboard, `rezzfetch`, `rezzdoctor` and
`rezzhelp` (all wrapped by `rezzrun`, so their `rterm` windows stay open until
Enter is pressed), plus log out, restart and exit. There is no file explorer,
no wallpaper and no launcher. It appears in the browser console (noVNC) and on
a local QEMU window; SSH and the text console keep working as before.

```sh
rsv status gui          # is the desktop running
rsv restart gui         # restart it after editing /etc/system.jwmrc
rezzdesk                # clock, session state and open windows
rezzdesk tasks          # task manager: windows + processes
rezzdesk tz Asia/Almaty # move the clock (needs: pkg install tzdata)
ezzlogout              # close the session and show the login screen
/usr/bin/rterm          # the workbench terminal (built from src/rterm.c)
```

<details>
<summary><b>Input devices in noVNC (udev + libinput)</b></summary>

The desktop is started on boot by the `gui` runit service (as root on the
workbench, because the uid 1000 account has no home directory). Xorg uses the
built-in `modesetting` driver on the kernel's `bochs-drm` KMS framebuffer
(`/dev/dri/card0`, `/dev/fb0`): the launcher boots QEMU's `-vga std` without
`nomodeset`, and `/etc/X11/xorg.conf.d/20-modesetting.conf` selects the driver.
The same framebuffer is what lets `/init` draw the graphical boot logo before
X starts.

Mouse and keyboard in noVNC need two more pieces, both in the workbench image:

- `udev` (the `udev` package) is started by its own runit service
  (`/etc/sv/udev/run`, enabled as `/etc/runit/runsvdir/default/udev`). Xorg
  finds input devices through udev; without `udevd` it logs "relies on udev to
  provide the list of input devices" and registers nothing, so the pointer
  stays frozen.
- `xf86-input-libinput` (with `libinput-libs`) is the driver Xorg uses for
  those devices. noVNC/ QEMU feed the pointer through `QEMU USB Tablet`
  (`/dev/input/event2`), which shows up in `/var/log/Xorg.0.log` as
  `XINPUT: Adding extended input device "QEMU QEMU USB Tablet" (type: MOUSE)`.

On an older image without them: `pkg install udev xf86-input-libinput`, start
the service with `rsv up udev` (or `ln -s /etc/sv/udev
/etc/runit/runsvdir/default/udev`), then `rsv restart gui`.

</details>

### Persistence

Verified on this workbench: files created in `/root`, compiled binaries and
packages installed with `pkg install` (`g++`, Node.js/npm, Rust/Cargo, Go, pip)
remain present, runnable and importable after a guest reboot and a full VM
restart. The 5 GB qcow2 image grows sparsely as data is written; `df -h /`
shows the ext4 filesystem inside.

<details>
<summary><b>Back up the machine</b></summary>

Stop the VM and copy `disk.qcow2`:

```sh
./start-workbench.sh --stop
cp disk.qcow2 disk.qcow2.backup
```

Or use the built-in snapshot/backup commands (`--backup`, `rezzbackup`).

</details>

## If packages won't download

Start with the package doctor:

```sh
pkg doctor
pkg update
pkg install fastfetch
```

<details>
<summary><b>DNS & reachability checklist</b></summary>

If `pkg doctor` reports a DNS or reachability failure:

```sh
rezznet all
rezznet dns dl-cdn.alpinelinux.org
rezznet http https://dl-cdn.alpinelinux.org/alpine/v3.20/main/
```

Check that `/etc/resolv.conf` contains a `nameserver` line, inspect
`/var/log/udhcpc.log` for DHCP and use `rezzlog` for service logs.
`pkg clean` clears cached downloads. The short troubleshooting checklist is
in [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

</details>

<details>
<summary><b>Custom logo in rezzfetch / fastfetch</b></summary>

RezzOS's system fetch is `rezzfetch` (not fastfetch), and it already supports
your own logo:

- Default logo: `/usr/share/rezzfetch/logo`
- Per-user override: `~/.config/rezzfetch/logo` (loaded automatically)
- Explicit file: `rezzfetch --logo /path/to/logo`

Create a logo as a plain text / ANSI-colour file, then run `rezzfetch` (or its
alias `fetch`):

```sh
mkdir -p ~/.config/rezzfetch
cat > ~/.config/rezzfetch/logo <<'EOF'
   ____            ____  ____
  |  _ \ ___  ____|___ \/ ___|
  | |_) / _ \|_  / __) \___ \
  |  _ <  __// / / __/ ___) |
  |_| \_\___/___|_____|____/
EOF
rezzfetch
```

Other flags: `--width n`, `--max-len n`, `--no-color`, `--show a,b`,
`--hide a,b`, `--keys`, `-h`. The shipped default logo uses 24-bit ANSI colours
(`38;2;r;g;b`), which looks best in an SSH/xterm-compatible terminal; the VGA
console used by noVNC handles 16-colour SGR (`\033[31m`, `\033[1;36m`, ...) and
plain ASCII better, so use 16-colour codes or plain ASCII for the console logo.

`fastfetch` is deliberately **not** installed in the image. If you install it
later (`pkg install fastfetch`), the system-wide `/etc/fastfetch/config.jsonc`
makes it show the RezzOS emblem with the small Tux in the upper-left corner
(the same layout as `rezzfetch`) instead of the default Linux Tux. The config
is sized for the 80x25 VGA console so nothing wraps; a personal
`~/.config/fastfetch/config.jsonc` still overrides it.

</details>

## Documentation

- [PROGRAMS](/docs/COMMANDS.md) — unique programs and commands
- [BUILD](/docs/BUILD_GUIDE.md) — build guide from source
- [TROUBLESHOOTING](/docs/TROUBLESHOOTING.md) — package downloads, DNS and network checks
- [CONTRIBUTING](/docs/CONTRIBUTING.md) — information for contributors
- [HOW INSTALL](/docs/HOW_INSTALL.md) — installation guide
- [NUANCES](/docs/NUANCES.md) — usage notes and subtle details

The upstream full image (GUI, desktop services, installer) is still available
through the plain `./build.sh` profile. The `--workbench` build also carries a
minimal desktop — JWM with a solid background, a bottom panel with a task
list and a clock, no file explorer and no wallpaper — started on boot by the
`gui` runit service (modesetting driver on `bochs-drm`, see
`etc/X11/xorg.conf.d/20-modesetting.conf`).

## Links

- Official website: [viruslamber.github.io/RezzOS-Workbench](https://viruslamber.github.io/RezzOS-Workbench/) (sources in [`site/`](site/), plain HTML/CSS/JS — no build step)
- Upstream project: [Rezzev/RezzOS](https://github.com/Rezzev/RezzOS)
- Upstream website: [open](https://rezzev.github.io/RezzOS-web/)

## Contributors

Thanks to everyone who contributes to the development of this project.

- [@Rezzev](https://github.com/Rezzev) — project creator, architecture, build system, Lua integration, support, and general development
- [@Kenyka kenykovich](https://github.com/keeniGithub) — GUI, JWM integration, desktop environment work, SSH, multi-user support, service management, interface improvements
- [@neko_qt](https://github.com/neko-qt) — rezz utils, build improvements, kernel configuration, init fixes
- [@drawiks](https://github.com/drawiks) — Wi-Fi stack, rezzwifi, iwd, rezzusb, rezztz, installation fixes, kernel configuration, and other improvements
- [@tanukis0408](https://github.com/tanukis0408) — package updates, fixes, and other contributions
- [@wqreloxz](https://github.com/wqreloxz) — service scripts, package manager, init improvements
- [@TOPDATOP](https://github.com/topdatop01) — wireless support, iwd, dhcpcd
- [@thebiggestlarp](https://github.com/thebiggestlarp) — developer of rezzfetch
- [@superuserdo-sudo](https://github.com/superuserdo-sudo) — init security layer development

### Contact

- Telegram: @Loexez
- Telegram channel: @Losk149

## Mascot

**Sharku** is the official RezzOS mascot — a small shark who believes in you,
even when the network cable does not.

### Backstory

Sharku was born in the deepest part of `/dev/sda` — right between a failing
kernel module and a very patient GRUB menu. While other mascots argue about
window borders, Sharku just wants your system to boot, your packages to
install and your uptime to be long. He is small, fast and open source — much
like the OS he represents.

He ships inside the system image and appears in more places than he probably
should:

<p align="center">
  <img src="images/sharku.webp" alt="Sharku, the RezzOS mascot" width="300">
  &nbsp;&nbsp;
  <img src="images/meme.webp" alt="Meme: Sharku the mascot ranked above all furries" width="300">
</p>

<p align="center">
  <img src="images/meme-programming.webp" alt="Meme about programming" width="300">
  &nbsp;&nbsp;
  <img src="images/meme-grub.webp" alt="Meme about GRUB and bootloaders" width="300">
  &nbsp;&nbsp;
  <img src="images/meme-errorkernel.webp" alt="Meme about kernel errors" width="300">
</p>

- **In the system** — `/usr/share/rezzos/sharku.png`, shown in the OOBE
  welcome step, the `rezzabout` dialog and on the LXQt desktop.
- **On the website** — hero section, the 404 page (next to Tux) and the
  community panel.
- **Official statement:** Sharku &gt; furros.

### Sharku License

> **Bro, Sharku is your friend.**
>
> Use him for any purpose — remix, print, tattoo, sticker, NFT (please don't),
> your startup pitch, your grandmother's fridge. No attribution required,
> though a "thanks Sharku" in the commit message is always appreciated.
>
> — *The Sharku License, v1.0 (casual)*

<sub>More Sharku photos coming soon — drop them into `images/` and they will
show up here.</sub>

## License

This project is distributed under the GNU General Public License v3.0, the same
license as the upstream [Rezzev/RezzOS](https://github.com/Rezzev/RezzOS) project
it is forked from.

The **Sharku mascot** is free for any use — see the
[Sharku License](#mascot): *bro, Sharku is your friend.*
