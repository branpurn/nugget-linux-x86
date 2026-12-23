# Nugget Linux x86 (1.44 MB floppy)

A single 1.44 MB floppy port of [Action Retro's Nugget Linux](https://github.com/ActionRetro/nugget-linux)
to i486 PCs. Disk 1 is a BusyBox shell plus NugDesk at **640×480**, aimed at:

- IBM ThinkPad 755C (640×480 DSTN, PS/2 TrackPoint and keyboard, 1.44 MB floppy)
- QEMU `486` with standard VGA (VESA 640×480)

The 68K Macintosh Plus tree is unchanged. x86 build, kernel and CI live under
`x86/` and `.github/workflows/`. Shared userland (`userland/nugdesk.c`,
`userland/nuginit.c`) uses a small `NUGGET_X86` platform branch so upstream
m68k changes stay easy to merge.

Our own code is GPL-2.0, same as the rest of Nugget Linux, with attribution
to Sean Malseed (Action Retro).

## What you get

| File | Size | Contents |
|---|---|---|
| `x86/build/nugget-x86-1440.img` | exactly 1,474,560 bytes | XZ-compressed i486 `bzImage` with initramfs, on a 1.44 MB floppy |

Initramfs (inside the kernel): `nuginit`, static musl BusyBox, NugDesk
(Eyes, NugMon, NugTerm built in), and Calculator.

NugDesk draws a 640×480 1-bit backbuffer (software pointer, compiled-in
6×11 / 6×13 fonts — the Lisa fallback, not Mac ROM / `/dev/kcursor`) and
blits dirty regions to `/dev/fb0` at the kernel's bpp. That path is isolated
in `userland/nugdesk_x86fb.c` so a ThinkPad `wd24adv` hook can replace the
blit later.

## KB budget

`make -C x86 budget` prints a table and **fails** if the image is not a
1,474,560-byte floppy. Typical split (see the latest CI summary for live
numbers):

- **bzImage** — i486 Linux 6.12 LTS (XZ) with the initramfs folded in
  (~1125 KB in the current tree)
- **bootloader** — SYSLINUX 6 + FAT12 when it still fits; otherwise the
  kernel's own floppy boot sector (`bzImage` at LBA 0), the classic Linux
  1.44 MB layout
- **free** — slack on the FAT (a couple of KB with SYSLINUX 6)

Uncompressed BusyBox / NugDesk / nuginit sizes are listed separately; they
live inside the initramfs, not as extra FAT files.

## Build (Docker)

The container is pinned (`x86/Dockerfile` + `x86/versions.env`: Debian
Bookworm, Linux 6.12 LTS, BusyBox 1.36.1, musl 1.2.5). musl is built
inside the container on first run and cached with the kernel/BusyBox
tarballs, so image rebuilds do not depend on musl.libc.org.

```sh
make -C x86 floppy    # x86/build/nugget-x86-1440.img
make -C x86 budget    # size gate + KB table
make -C x86 test      # QEMU 486 serial markers + 640x480 screenshot
make -C x86 clean
```

Tarballs are cached in the Docker volume `nugget-x86-cache`. Without Docker,
`make -C x86 floppy` runs the same scripts on the host (needs gcc-multilib,
kernel headers, QEMU, SYSLINUX and mtools).

CI (`.github/workflows/x86-floppy.yml`) runs the same targets, writes the
budget table to the job summary, uploads the `.img` and `boot.png`, and
publishes a GitHub Release on tags named `x86-v*`.

## Run in QEMU

```sh
qemu-system-i386 -cpu 486 -m 32 -vga std \
  -fda x86/build/nugget-x86-1440.img -boot a \
  -serial stdio
```

NugDesk starts on the VGA console. A serial shell is available on
`ttyS0` (press Enter). Kernel cmdline (also baked into the kernel):

`console=ttyS0,115200 console=tty0 vga=0x301`

`vga=0x301` is VESA 640×480×8, which QEMU's stdvga implements. On a real
486, `vga16fb` (mode 12h, 640×480×4) is enabled as a fallback when VESA
is missing.

## Write a real 1.44 MB floppy

```sh
# Linux
sudo dd if=x86/build/nugget-x86-1440.img of=/dev/fd0 bs=512 count=2880 conv=fsync
# or
sudo cp x86/build/nugget-x86-1440.img /dev/fd0
```

The ThinkPad 755C should boot the floppy with 32 MB of RAM recommended
(4 MB is the factory default and is too tight for Linux 6.12).

## Architecture

```
1.44 MB floppy
  └─ bzImage          i486, XZ, CONFIG_M486
                      (SYSLINUX+FAT12, or the kernel boot sector at LBA 0)
       └─ initramfs   nuginit → /etc/rc → nugdesk on tty1
                      /dev/fb0     vesafb or vga16fb
                      /dev/input/mice   PS/2 mouse / TrackPoint
                      ttyS0        askfirst serial shell
```

## Roadmap (not on Disk 1)

- **Disk 2** — networking (NE2000 / PCMCIA), more apps
- **NugEdit, Scribble** — Disk 2 (Calculator already fits on Disk 1)
- **ThinkPad 755C `wd24adv`** — native WD90C24 8-bit framebuffer hook in
  `nugdesk_x86fb.c` (`fb_hw_blit`)
- **Hard disk install** — ATA/IDE (left out of Disk 1 so the 1.44 MB
  budget closes; enable `CONFIG_ATA` / `CONFIG_ATA_PIIX` on a later disk)
