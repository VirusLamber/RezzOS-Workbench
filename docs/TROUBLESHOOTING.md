# Troubleshooting

## If packages won't download / Если не качаются пакеты

Start with the package doctor:

```sh
pkg doctor
```

It checks the `apk` binary, configured repositories, `/etc/resolv.conf`,
cached `APKINDEX` files, CA certificates, DNS lookup and repository
reachability. Each line is marked `OK`, `WARN` or `FAIL`.

Then refresh the indexes and retry:

```sh
pkg update
pkg install fastfetch
```

### Check the network and DNS

```sh
rezznet status
rezznet dns
rezznet dns dl-cdn.alpinelinux.org
rezznet http https://dl-cdn.alpinelinux.org/alpine/v3.20/main/
```

Things to look for:

- `/etc/resolv.conf` must contain at least one `nameserver` line.
- On the workbench and live ISO, wired DHCP stores DNS in `/run/rezz-dns` and
  `/usr/libexec/rezz-resolv` merges it into `/etc/resolv.conf`.
- `dhcpcd` is configured with `nohook resolv.conf`, so its Wi-Fi events cannot
  erase the wired resolver.
- DHCP logs live in `/var/log/udhcpc.log`; `rezzlog` shows boot and service
  logs.

### Common fixes

| Symptom | Check / fix |
|---------|-------------|
| No `nameserver` | `rezznet all`; bring the interface up; on Wi-Fi use `rezzwifi status` / `rezzwifi connect` |
| No default route | `rezznet route`, `rezznet ping` |
| DNS works, downloads fail | check `/etc/ssl/certs/ca-certificates.crt`; try `pkg clean` then `pkg update` |
| Missing or stale indexes | `pkg update` |
| Wrong repositories | `pkg repo list`; add/remove with `pkg repo add` / `pkg repo remove` |
| Still failing | run `rezzdoctor` and include the output of `pkg doctor` and `rezznet all` in a bug report |

### One package command

`pkg`, `rpack`, `rp` and `rezzpkg` are aliases for the same RezzOS package
manager. `apk` remains available underneath for low-level Alpine operations.

### По-русски, кратко

```sh
pkg doctor
pkg update
pkg install fastfetch
rezznet all
```

Если `pkg doctor` показывает `FAIL` для DNS или репозитория, проверьте, что в
`/etc/resolv.conf` есть строка `nameserver`, выполните
`rezznet dns dl-cdn.alpinelinux.org` и посмотрите `/var/log/udhcpc.log`.
Для Wi-Fi: `rezzwifi status`. Если повреждён кэш: `pkg clean && pkg update`.
