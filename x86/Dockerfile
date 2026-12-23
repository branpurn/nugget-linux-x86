# Pinned Debian Bookworm environment for the i486 floppy build.
# gcc -m32, kernel headers, QEMU, SYSLINUX. musl is built by scripts/build.sh
# (cached under /cache) so image rebuilds stay small and do not hit musl.libc.org.
FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive
RUN dpkg --add-architecture i386 \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
    ca-certificates wget curl xz-utils bzip2 \
    build-essential gcc-multilib libc6-dev-i386 linux-libc-dev:i386 \
    flex bison bc rsync python3 python3-minimal \
    libssl-dev libelf-dev pkg-config \
    qemu-system-x86 qemu-utils \
    syslinux syslinux-common mtools dosfstools \
    kmod cpio file \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /nugget
