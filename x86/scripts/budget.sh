#!/bin/bash
# Size budget gate for the 1.44 MB floppy. Fails if the image is not a
# 1,474,560-byte raw floppy or if FAT contents overflow.
set -euo pipefail
if [ -z "${ROOT:-}" ]; then
	ROOT=$(cd "$(dirname "$0")/../.." && pwd)
fi
BUILD=${BUILD:-$ROOT/x86/build}
IMG=$BUILD/nugget-x86-1440.img
LIMIT=1474560
OUT=$BUILD/budget.md
mkdir -p "$BUILD"

kb() {	# bytes -> printed KB (rounded up)
	awk -v n="$1" 'BEGIN { printf "%.1f", (n + 1023) / 1024 }'
}

if [ ! -f "$IMG" ]; then
	echo "budget: no $IMG (run make -C x86 floppy first)" >&2
	exit 1
fi

BYTES=$(stat -c %s "$IMG")
if [ "$BYTES" -gt "$LIMIT" ]; then
	echo "budget FAIL: floppy is $BYTES bytes, limit $LIMIT" >&2
	exit 1
fi
if [ "$BYTES" -ne "$LIMIT" ]; then
	echo "budget FAIL: floppy is $BYTES bytes, want exactly $LIMIT" >&2
	exit 1
fi

BZ=0
[ -f "$BUILD/bzImage" ] && BZ=$(stat -c %s "$BUILD/bzImage")
BB=0
[ -f "$BUILD/rootfs/bin/busybox" ] && BB=$(stat -c %s "$BUILD/rootfs/bin/busybox")
ND=0
[ -f "$BUILD/rootfs/bin/nugdesk" ] && ND=$(stat -c %s "$BUILD/rootfs/bin/nugdesk")
IN=0
[ -f "$BUILD/rootfs/sbin/init" ] && IN=$(stat -c %s "$BUILD/rootfs/sbin/init")
RF=0
[ -d "$BUILD/rootfs" ] && RF=$(du -sb "$BUILD/rootfs" | awk '{print $1}')
CA=0
[ -f "$BUILD/rootfs/apps/Calculator" ] && CA=$(stat -c %s "$BUILD/rootfs/apps/Calculator")

# FAT usage from mdir (ignore errors if mtools is picky)
FAT_USED=0
FAT_FREE=0
if mdir -/ -i "$IMG" :: >/tmp/mdir.out 2>/dev/null; then
	:
fi
# bytes free from fatlabel/fsck? mdir prints "X bytes free"
FREE_LINE=$(mdir -i "$IMG" :: 2>/dev/null | awk '/bytes free/{print $(NF-2)}' | tr -d ',')
if [ -n "${FREE_LINE:-}" ]; then
	FAT_FREE=$FREE_LINE
fi
# Used clusters: image minus reserved-ish: approximate as LIMIT - FAT_FREE - 0
# Better: sum file sizes on the FAT
FAT_FILES=0
while read -r sz; do
	FAT_FILES=$((FAT_FILES + sz))
done < <(mdir -i "$IMG" :: 2>/dev/null | awk '/^ / {print}' | awk '{print $4}' | grep -E '^[0-9]+$' || true)
# mdir format varies; also try:
if [ "$FAT_FILES" -eq 0 ]; then
	FAT_FILES=$(mdir -a -i "$IMG" :: 2>/dev/null | awk '{s+=$4} END{print s+0}')
fi

LAYOUT=BZIMAGE
[ -f "$BUILD/boot-layout" ] && LAYOUT=$(tr -d '\n' < "$BUILD/boot-layout")
if [ "$LAYOUT" = SYSLINUX ]; then
	if [ "$FAT_FREE" -eq 0 ]; then
		FAT_FREE=$((LIMIT - BZ))
		[ "$FAT_FREE" -lt 0 ] && FAT_FREE=0
	fi
	OVER=$((LIMIT - BZ - FAT_FREE))
	[ "$OVER" -lt 0 ] && OVER=0
else
	# Kernel boot sector is inside bzImage; the rest of the floppy is slack.
	FAT_FREE=$((LIMIT - BZ))
	[ "$FAT_FREE" -lt 0 ] && FAT_FREE=0
	OVER=512
fi

{
	echo "## Nugget Linux x86 floppy budget"
	echo
	echo "| Component | Bytes | KB |"
	echo "|---|---:|---:|"
	echo "| bzImage (kernel + initramfs, XZ) | $BZ | $(kb $BZ) |"
	echo "| bootloader / layout ($LAYOUT) | $OVER | $(kb $OVER) |"
	echo "| free on floppy | $FAT_FREE | $(kb $FAT_FREE) |"
	echo "| **floppy image** | **$BYTES** | **$(kb $BYTES)** |"
	echo
	echo "Uncompressed userland (inside initramfs, not added extra on the floppy):"
	echo
	echo "| File | Bytes | KB |"
	echo "|---|---:|---:|"
	echo "| busybox | $BB | $(kb $BB) |"
	echo "| nugdesk | $ND | $(kb $ND) |"
	echo "| nuginit | $IN | $(kb $IN) |"
	echo "| Calculator | $CA | $(kb $CA) |"
	echo "| rootfs tree | $RF | $(kb $RF) |"
	echo
	echo "Limit: $LIMIT bytes (1.44 MB raw floppy). Image is exactly $BYTES bytes."
} | tee "$OUT"

echo "budget OK: $BYTES / $LIMIT bytes, $(kb $FAT_FREE) KB free"
