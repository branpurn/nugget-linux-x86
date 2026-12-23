# Pinned Debian Bookworm environment for the i486 floppy build.
# Host gcc -m32 builds a static i486 musl toolchain, the kernel, BusyBox,
# and the QEMU smoke test. Rebuild this image when versions.env changes.
FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive
RUN dpkg --add-architecture i386 \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
    ca-certificates wget xz-utils bzip2 \
    build-essential gcc-multilib libc6-dev-i386 linux-libc-dev:i386 \
    flex bison bc rsync python3 python3-minimal \
    libssl-dev libelf-dev pkg-config \
    qemu-system-x86 qemu-utils \
    syslinux syslinux-common mtools dosfstools \
    kmod cpio file \
 && rm -rf /var/lib/apt/lists/*

# Static i486 musl (size-optimized userland). Built once into the image.
COPY versions.env /tmp/versions.env
RUN set -e; . /tmp/versions.env; \
    wget -q -O /tmp/${MUSL_TAR} "${MUSL_URL}"; \
    echo "${MUSL_SHA256}  /tmp/${MUSL_TAR}" | sha256sum -c; \
    mkdir -p /tmp/musl && tar -C /tmp/musl --strip-components=1 -xf /tmp/${MUSL_TAR}; \
    cd /tmp/musl && ./configure --prefix=/opt/musl-i486 --host=i386-linux-musl --disable-shared \
      CC=gcc CFLAGS="-m32 -march=i486 -Os" \
      AR=ar RANLIB=ranlib CROSS_COMPILE=; \
    make -j"$(nproc)" && make install; \
    sed -i 's/^-dynamic-linker /-m elf_i386 -dynamic-linker /' \
      /opt/musl-i486/lib/musl-gcc.specs; \
    printf '%s\n' '#!/bin/sh' \
      'exec gcc -m32 -march=i486 -Os "$@" -specs /opt/musl-i486/lib/musl-gcc.specs' \
      > /opt/musl-i486/bin/musl-gcc; \
    chmod +x /opt/musl-i486/bin/musl-gcc; \
    rm -rf /tmp/musl /tmp/${MUSL_TAR}

ENV PATH=/opt/musl-i486/bin:$PATH
WORKDIR /nugget
