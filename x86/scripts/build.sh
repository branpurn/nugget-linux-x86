#!/bin/bash
# Build Nugget Linux x86: musl userland + i486 kernel with initramfs + 1.44 MB floppy.
set -euo pipefail
X86_SCRIPTS=$(cd "$(dirname "$0")" && pwd)
X86=$(cd "$X86_SCRIPTS/.." && pwd)
ROOT=${ROOT:-$(cd "$X86/.." && pwd)}
[ -d "$ROOT/x86" ] || ROOT=/nugget
X86=$ROOT/x86
BUILD=$X86/build
CACHE=${CACHE:-/cache}
[ -d "$CACHE" ] || CACHE=$BUILD/cache
NPROC=$(nproc)
mkdir -p "$BUILD" "$CACHE"

if [ -x /opt/musl-i486/bin/musl-gcc ]; then
	export PATH=/opt/musl-i486/bin:$PATH
elif [ -x "$BUILD/musl-i486/bin/musl-gcc" ]; then
	export PATH="$BUILD/musl-i486/bin:$PATH"
fi
MUSL_CC=${MUSL_CC:-musl-gcc}
CFLAGS_USER="-m32 -march=i486 -Os -fno-pie -fno-asynchronous-unwind-tables -ffunction-sections -fdata-sections -DNUGGET_X86 -idirafter /usr/include -idirafter /usr/include/i386-linux-gnu"
LDFLAGS_USER="-static -no-pie -Wl,--gc-sections -Wl,-s"

. "$X86/versions.env"
mkdir -p "$BUILD" "$CACHE" "$BUILD/rootfs"/{bin,sbin,etc,proc,sys,dev,tmp,root,apps}

# dest sha256 url [url...]
fetch() {
	local dest=$1 sum=$2 url
	shift 2
	if [ -f "$dest" ]; then
		echo "$sum  $dest" | sha256sum -c - && return
		rm -f "$dest"
	fi
	for url in "$@"; do
		[ -n "$url" ] || continue
		echo "fetch $url"
		if wget -4 --tries=5 --timeout=30 --retry-connrefused -O "$dest.part" "$url" \
			|| curl -4 --retry 5 --connect-timeout 30 -fL -o "$dest.part" "$url"; then
			if echo "$sum  $dest.part" | sha256sum -c -; then
				mv "$dest.part" "$dest"
				return
			fi
		fi
		rm -f "$dest.part"
	done
	echo "ERROR: could not fetch $dest" >&2
	exit 1
}

if ! command -v "$MUSL_CC" >/dev/null 2>&1; then
	echo "==> musl $MUSL_VER (i486 static prefix)"
	fetch "$CACHE/$MUSL_TAR" "$MUSL_SHA256" "$MUSL_URL" "${MUSL_URL_2:-}"
	MUSL_SRC=$BUILD/musl-src
	MUSL_PFX=$BUILD/musl-i486
	rm -rf "$MUSL_SRC"
	mkdir -p "$MUSL_SRC"
	tar -C "$MUSL_SRC" --strip-components=1 -xf "$CACHE/$MUSL_TAR"
	(
		cd "$MUSL_SRC"
		./configure --prefix="$MUSL_PFX" --host=i386-linux-musl --disable-shared \
			CC=gcc CFLAGS="-m32 -march=i486 -Os" \
			AR=ar RANLIB=ranlib CROSS_COMPILE=
		make -j"$NPROC"
		make install
		# WRAPCC_GCC must be a single argv; put -m32 on the wrapper line.
		# Host gcc is x86_64: musl's *link spec drops -m elf_i386 without this.
		sed -i 's/^-dynamic-linker /-m elf_i386 -dynamic-linker /' \
			"$MUSL_PFX/lib/musl-gcc.specs"
		cat > "$MUSL_PFX/bin/musl-gcc" <<EOF
#!/bin/sh
exec gcc -m32 -march=i486 -Os "\$@" -specs "$MUSL_PFX/lib/musl-gcc.specs"
EOF
		chmod +x "$MUSL_PFX/bin/musl-gcc"
	)
	export PATH="$MUSL_PFX/bin:$PATH"
	MUSL_CC=musl-gcc
fi

echo "==> sources"
fetch "$CACHE/$LINUX_TAR" "$LINUX_SHA256" "$LINUX_URL" "${LINUX_URL_2:-}"
fetch "$CACHE/$BUSYBOX_TAR" "$BUSYBOX_SHA256" "$BUSYBOX_URL" "${BUSYBOX_URL_2:-}"

echo "==> icons and fonts"
mkdir -p "$ROOT/desktop/microwindows/src/nanox"
python3 "$ROOT/desktop/mkwmicons.py"
INC=$BUILD/include
mkdir -p "$INC"
cp "$X86/vendor/fonts/font6x11.h" "$X86/vendor/fonts/font6x13.h" "$INC/"
cp "$ROOT/desktop/aboutlogo.h" "$INC/"
# nugdesk includes "microwindows/src/nanox/wmicons.h" with -Idesktop
# and "aboutlogo.h", "font6x11.h", "font6x13.h"

echo "==> BusyBox $BUSYBOX_VER"
BB=$BUILD/busybox
rm -rf "$BB"
mkdir -p "$BB"
tar -C "$BB" --strip-components=1 -xf "$CACHE/$BUSYBOX_TAR"
(
	cd "$BB"
	make allnoconfig >/dev/null
	"$X86/scripts/busybox-enable.sh"
	set +o pipefail
	yes "" | make oldconfig >/dev/null
	set -o pipefail
	make -j"$NPROC" CC="$MUSL_CC" HOSTCC=gcc \
		CFLAGS="$CFLAGS_USER" LDFLAGS="$LDFLAGS_USER" busybox
	size busybox || ls -l busybox
)
cp "$BB/busybox" "$BUILD/rootfs/bin/busybox"
if [ -f "$BB/busybox.links" ]; then
	while read -r p; do
		name=${p##*/}
		[ -n "$name" ] && [ "$name" != busybox ] && ln -sf busybox "$BUILD/rootfs/bin/$name"
	done < "$BB/busybox.links"
elif "$BB/busybox" --list >/dev/null 2>&1; then
	"$BB/busybox" --list | while read -r ap; do
		case "$ap" in busybox|"") continue ;; esac
		ln -sf busybox "$BUILD/rootfs/bin/$ap"
	done
else
	# argv[0] dispatch still works without the busybox meta-applet
	for ap in sh hush echo cat ls cp mv rm ln mkdir rmdir touch mount umount \
		dmesg uname date sleep sync reboot halt poweroff kill ps free \
		clear true false yes head wc hexdump od printenv env which pwd \
		chmod chown id whoami cut tr sort expr test reset setarch linux32 \
		stty tty mknod mdev; do
		ln -sf busybox "$BUILD/rootfs/bin/$ap"
	done
fi
# reboot/halt/poweroff also as sbin (BusyBox applets)
for a in reboot halt poweroff; do
	[ -e "$BUILD/rootfs/bin/$a" ] && ln -sfn ../bin/busybox "$BUILD/rootfs/sbin/$a"
done

echo "==> nuginit, askfirst, nugdesk"
$MUSL_CC $CFLAGS_USER $LDFLAGS_USER -o "$BUILD/rootfs/sbin/init" "$ROOT/userland/nuginit.c"
ln -sf /sbin/init "$BUILD/rootfs/init"
$MUSL_CC $CFLAGS_USER $LDFLAGS_USER -o "$BUILD/rootfs/bin/askfirst" "$ROOT/userland/askfirst.c"

$MUSL_CC $CFLAGS_USER $LDFLAGS_USER \
	-I"$INC" -I"$ROOT/desktop" -I"$ROOT/userland" \
	-o "$BUILD/rootfs/bin/nugdesk" \
	"$ROOT/userland/nugdesk.c"
ln -sf nugdesk "$BUILD/rootfs/bin/desktop"
for a in Eyes NugMon NugTerm; do
	ln -sf /bin/nugdesk "$BUILD/rootfs/apps/$a"
done

# Calculator (pure C SDK app) if it still fits the later size gate.
if $MUSL_CC $CFLAGS_USER $LDFLAGS_USER \
	-I"$ROOT/userland/nugapp" -I"$ROOT/userland" \
	-o "$BUILD/rootfs/apps/Calculator" \
	"$ROOT/userland/nugapp/calculator.c" "$ROOT/userland/nugapp/nugapp.c" \
	2>"$BUILD/calculator-build.log"; then
	printf 'NUGAPP1\n' >> "$BUILD/rootfs/apps/Calculator"
	echo "Calculator: $(wc -c < "$BUILD/rootfs/apps/Calculator") bytes"
else
	echo "WARNING: Calculator did not build (see $BUILD/calculator-build.log)"
	rm -f "$BUILD/rootfs/apps/Calculator"
fi

cat > "$BUILD/rootfs/etc/banner" <<'EOF'
Nugget Linux x86
IBM ThinkPad 755C / QEMU 486
EOF
cat > "$BUILD/rootfs/etc/rc" <<'EOF'
cat /etc/banner
sed -n 1,3p /proc/meminfo 2>/dev/null || true
echo "nuginit: rc done"
EOF
cat > "$BUILD/rootfs/etc/profile" <<'EOF'
export HOME=/root
export PATH=/bin:/sbin
export PS1='nugget:\w# '
EOF
# BusyBox hush as /bin/sh
ln -sfn busybox "$BUILD/rootfs/bin/sh"

# Strip leftovers
find "$BUILD/rootfs" -type f -executable -exec strip --strip-unneeded {} + 2>/dev/null || true
# re-append Nugget SDK trailer after strip
if [ -f "$BUILD/rootfs/apps/Calculator" ]; then
	printf 'NUGAPP1\n' >> "$BUILD/rootfs/apps/Calculator"
fi

echo "rootfs: $(du -sk "$BUILD/rootfs" | cut -f1) KB"
ls -l "$BUILD/rootfs/bin/nugdesk" "$BUILD/rootfs/bin/busybox" "$BUILD/rootfs/sbin/init"

echo "==> Linux $LINUX_VER"
K=$BUILD/linux
if [ ! -d "$K" ]; then
	mkdir -p "$K"
	tar -C "$K" --strip-components=1 -xf "$CACHE/$LINUX_TAR"
fi
# Point the kernel at this rootfs directory; usr/gen_init_cpio packs it.
(
	cd "$K"
	make ARCH=i386 tinyconfig
	"$X86/scripts/kernel-enable.sh"
	# INITRAMFS_SOURCE as a directory (files + uid/gid 0)
	./scripts/config --set-str INITRAMFS_SOURCE "$BUILD/rootfs"
	set +o pipefail
	yes "" | make ARCH=i386 olddefconfig >/dev/null
	set -o pipefail
	# tinyconfig/olddefconfig re-selects extras; apply the slim set again.
	"$X86/scripts/kernel-enable.sh"
	./scripts/config --set-str INITRAMFS_SOURCE "$BUILD/rootfs"
	set +o pipefail
	yes "" | make ARCH=i386 olddefconfig >/dev/null
	set -o pipefail
	echo "---- selected kernel options ----"
	grep -E 'CONFIG_(M486|FB_VESA|FB_VGA16|SERIAL_8250_CONSOLE|INPUT_MOUSEDEV|INITRAMFS|KERNEL_XZ|DEVTMPFS)=' .config || true
	make ARCH=i386 -j"$NPROC" bzImage
	cp -f arch/i386/boot/bzImage "$BUILD/bzImage" 2>/dev/null \
		|| cp -f arch/x86/boot/bzImage "$BUILD/bzImage"
)
ls -l "$BUILD/bzImage"

echo "==> 1.44 MB floppy"
IMG=$BUILD/nugget-x86-1440.img
rm -f "$IMG"
dd if=/dev/zero of="$IMG" bs=512 count=2880 status=none
# Prefer SYSLINUX + FAT12 when bzImage plus ldlinux.c32 still fit.
# Otherwise use the kernel's own floppy boot sector (bzImage at LBA 0),
# which is the classic 1.44 MB Linux floppy layout and needs no extra files.
floppy_syslinux() {
	export MTOOLS_SKIP_CHECK=1
	mkfs.vfat -F 12 -n NUGGETX86 "$IMG"
	syslinux --install "$IMG"
	local c32=
	for p in /usr/lib/syslinux/modules/bios/ldlinux.c32 \
		/usr/lib/syslinux/ldlinux.c32 \
		/usr/share/syslinux/ldlinux.c32; do
		[ -f "$p" ] && c32=$p && break
	done
	[ -n "$c32" ] || return 1
	mcopy -o -i "$IMG" "$c32" ::ldlinux.c32
	mcopy -o -i "$IMG" "$X86/boot/syslinux.cfg" ::syslinux.cfg
	mcopy -o -i "$IMG" "$BUILD/bzImage" ::bzImage
}
if floppy_syslinux; then
	echo "layout: SYSLINUX + FAT12"
	echo SYSLINUX > "$BUILD/boot-layout"
else
	echo "SYSLINUX did not fit; using kernel bzImage boot sector"
	dd if=/dev/zero of="$IMG" bs=512 count=2880 status=none
	dd if="$BUILD/bzImage" of="$IMG" conv=notrunc status=none
	echo BZIMAGE > "$BUILD/boot-layout"
fi

BYTES=$(stat -c %s "$IMG")
if [ "$BYTES" -ne 1474560 ]; then
	echo "ERROR: floppy is $BYTES bytes, want 1474560" >&2
	exit 1
fi
"$X86/scripts/budget.sh"
echo "floppy: $IMG ($BYTES bytes)"
