# RezzOS Build Guide

Follow this guide to build RezzOS on your PC.

## Prerequisites

First, clone the repository:

```bash
git clone https://github.com/Rezzev/RezzOS.git
```

Then install the required build dependencies:

```bash
apk add build-base flex bison linux-headers elfutils-dev openssl-dev perl bc cpio gzip wget tar grub-bios xorriso qemu-system-x86_64 qemu-img fakeroot gtk+3.0-dev gtksourceview-dev e2fsprogs git
```

> Important: You need Alpine Linux installed either in Docker or directly on your machine.
>
> Otherwise, the required tools may not compile correctly under musl.
>
> You may try building on another musl-based distribution, but Alpine is strongly recommended.

## Build

Run the build as root or with sudo/doas:

```bash
sudo ./build.sh
# or
#doas ./build.sh
```

The build process will start and progress through the following stages:

```
BusyBox -> Kernel -> Build Programs -> Create rootfs -> Create ISO
```

After the build completes successfully, you will have a ready-to-use ISO image.

## LXQt desktop profile

`./build.sh --lxqt` builds the live ISO with LXQt instead of the minimal
JWM desktop: the Alpine `lxqt-desktop` metapackage (lxqt-session,
lxqt-panel, pcmanfm-qt, qterminal, openbox, configuration tools) plus the
usual helper apps. The X session (`/etc/X11/xinit/xinitrc`) launches
`startlxqt` automatically when it is present, so no extra session config
is needed. The result is heavier than the JWM profile — use it when a
real desktop environment is wanted; `rpack install` can add more later.

## Workbench profile

RezzOS-Workbench adds a console-first developer profile built with:

```bash
./build.sh --workbench
```

It needs `e2fsprogs`, `fakeroot` and `qemu-img` in addition to the normal build
dependencies, because it also produces a persistent ext4 disk image:

- `bzImage` and `rootfs.cpio.gz` — the kernel and the ~366 MB compressed live
  RAM image (minimal X stack, JWM desktop, and the base workbench toolchain).
- `disk.qcow2` — a 5 GB ext4 root built from that rootfs and booted as
  `/dev/vda` with no initrd. Every clean workbench build recreates this disk, so
  back it up first if you installed extra packages in the guest.

Run it with `./start-workbench.sh --daemon` (see the top-level README for VNC,
SSH, WSL and persistence notes). The launcher boots `disk.qcow2`; extra
languages such as `g++`, Node.js, Rust, Go and pip can be installed on the
guest with `pkg install` and survive reboots.

### Workbench helpers

The workbench image includes console utilities for development and maintenance.
To install the *running* system (workbench or live ISO) onto a real disk from
inside the guest, use `disk-install` — it partitions the target, copies `/`
and installs GRUB for UEFI or BIOS. The same backend powers the GTK
`rezzinstall` wizard on the desktop profile.

- `rezzproject` creates C, C++, Rust, Go, Node.js and Python starter projects;
- `rezzprofile` / `rezztool` install or save repeatable APK package profiles,
  with aliases such as `c-cpp`, `web-node` and `load`;
- `rezzbackup` prepares the `.rezz/{backups,exports,projects,logs}` workspace,
  archives `/etc`, `/root`, `/home` and the package manifest, and exports a
  reproducible toolchain bundle;
- `pkg` (aliases `rpack`, `rp`, `rezzpkg`) is the RezzOS package command:
  index status, update, install/remove/upgrade, search/info/depends, local
  `.apk` files, repository management, cache cleaning and `pkg doctor`;
- `rezzdoctor --fix/--json/--verbose` checks health and applies safe repairs;
- `rezznet`, `rezzlog`, `rezzmux` and `rezzmenu` cover diagnostics, logs, tmux
  layouts and common command discovery;
- `rezzwatch` supports `test`, `build`, `run` and `make` shortcuts.

The host launcher can create a compressed disk snapshot without booting the VM:

```bash
./start-workbench.sh --check       # verify qemu/VNC prerequisites first
./start-workbench.sh --disk-info
./start-workbench.sh --backup
./start-workbench.sh --list-snapshots
REZZ_CONFIRM=YES ./start-workbench.sh --restore backup-YYYYMMDD-HHMMSS
```

Snapshots are stored under `.rezz-snapshots/`. The VM must be stopped before a
snapshot or restore operation. A clean `./build.sh --workbench` still recreates
`disk.qcow2`, so use `--backup` before rebuilding a machine with extra packages.
