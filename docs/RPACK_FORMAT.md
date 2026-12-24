# .rpack package format

`.rpack` is RezzOS's native package format: a gzipped tarball that `rpack`
(and its aliases `pkg`, `rp`, `rezzpkg`) installs without apk.

## Layout

```
myapp-1.0.rpack
├── rpack.conf              # required manifest (key=value, # comments)
├── data/                   # payload, copied to / preserving paths
│   ├── usr/bin/myapp
│   └── etc/myapp.conf
└── scripts/
    └── post-install        # optional, run with sh after extraction
```

## rpack.conf

```ini
name=myapp              # required: [a-zA-Z0-9._+-]
version=1.0.0           # optional, default 0.0.0
description=My app      # optional
depends=gtk+ libfoo     # optional: apk packages installed first via apk
```

## Install / remove

```sh
rpack install ./myapp-1.0.rpack
rpack install https://example.com/myapp-1.0.rpack
rpack info myapp
rpack remove myapp      # deletes files recorded at install time
rpack list              # shows "(rpack)" entries alongside apk world
```

Installed packages are tracked in `/var/lib/rpack/<name>` plus a
`<name>.files` list used by `rpack remove`.

## Notes

- `depends=` entries are resolved by apk, so they must exist in the
  configured Alpine repositories.
- `scripts/post-install` runs as root with `/` as cwd; arguments are
  `name version`. A failing script does not roll back the install.
- There is no signature/checksum verification yet — only install
  `.rpack` files from sources you trust.
