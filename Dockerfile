# RezzOS-Workbench builder image.
#
# Builds the whole workbench (kernel + rootfs + disk.qcow2) inside an
# Alpine 3.20 container, so the build works on any host OS that can run
# Docker (Linux, macOS, Windows via Docker Desktop / WSL2).
#
# Usage:
#   docker build -t rezzos-workbench .
#   docker run --rm -v "$PWD/out:/out" rezzos-workbench
#
# Artifacts land in ./out: bzImage, rootfs.cpio.gz, disk.qcow2.

FROM alpine:3.20

RUN apk add --no-cache \
    bash wget tar make gcc g++ musl-dev zlib-dev cmake git gdb strace \
    cpio gzip qemu-img e2fsprogs-extra fakeroot qemu-utils \
    linux-headers coreutils findutils diffutils patch sed grep gawk \
    bc perl python3 py3-pip openssl ca-certificates

WORKDIR /src
COPY . .

RUN chmod +x build.sh start-workbench.sh && ./build.sh --workbench

RUN mkdir -p /out && \
    cp -f bzImage rootfs.cpio.gz disk.qcow2 /out/ 2>/dev/null || true
