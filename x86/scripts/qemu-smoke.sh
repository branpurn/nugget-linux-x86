#!/bin/bash
# Headless QEMU 486 smoke test: serial markers + 640x480 screendump.
set -euo pipefail
if [ -z "${ROOT:-}" ]; then
	ROOT=$(cd "$(dirname "$0")/../.." && pwd)
fi
BUILD=${BUILD:-$ROOT/x86/build}
IMG=$BUILD/nugget-x86-1440.img
SERIAL=$BUILD/serial.log
MON=$BUILD/qemu-monitor.sock
PPM=$BUILD/boot.ppm
PNG=$BUILD/boot.png
QEMU=${QEMU:-qemu-system-i386}

if [ ! -f "$IMG" ]; then
	echo "test: no $IMG (run make -C x86 floppy first)" >&2
	exit 1
fi

rm -f "$SERIAL" "$MON" "$PPM" "$PNG"
mkdir -p "$BUILD"

# QEMU 486 + stdvga (VESA 640x480 via vga=0x301 in the kernel cmdline).
# -display none keeps the VGA card so screendump works.
timeout 120s "$QEMU" \
	-cpu 486 \
	-m 32 \
	-machine pc \
	-vga std \
	-display none \
	-drive file="$IMG",if=floppy,format=raw,index=0 \
	-boot a \
	-serial file:"$SERIAL" \
	-monitor unix:"$MON",server,nowait \
	-no-reboot \
	-name nugget-x86-smoke &
QPID=$!
cleanup() {
	kill "$QPID" 2>/dev/null || true
	wait "$QPID" 2>/dev/null || true
}
trap cleanup EXIT

# Wait for the unix monitor to appear, then for serial markers.
for i in $(seq 1 50); do
	[ -S "$MON" ] && break
	sleep 0.2
done
if [ ! -S "$MON" ]; then
	echo "test FAIL: QEMU monitor socket did not appear" >&2
	exit 1
fi

deadline=$((SECONDS + 90))
got_kernel=0
got_init=0
got_desk=0
while [ $SECONDS -lt $deadline ]; do
	if [ -f "$SERIAL" ]; then
		grep -q "Linux version" "$SERIAL" && got_kernel=1 || true
		grep -q "nuginit: started" "$SERIAL" && got_init=1 || true
		grep -q "nugdesk: started" "$SERIAL" && got_desk=1 || true
	fi
	if [ $got_kernel -eq 1 ] && [ $got_init -eq 1 ] && [ $got_desk -eq 1 ]; then
		break
	fi
	if ! kill -0 "$QPID" 2>/dev/null; then
		echo "test FAIL: QEMU exited early" >&2
		echo "---- serial ----"
		cat "$SERIAL" 2>/dev/null || true
		exit 1
	fi
	sleep 1
done

echo "markers: kernel=$got_kernel init=$got_init nugdesk=$got_desk"
if [ $got_kernel -ne 1 ] || [ $got_init -ne 1 ] || [ $got_desk -ne 1 ]; then
	echo "test FAIL: missing serial markers" >&2
	echo "---- serial ----"
	cat "$SERIAL" 2>/dev/null || true
	exit 1
fi

# Let NugDesk finish the first full paint.
sleep 3

# QEMU monitor: screendump as PPM (always available), then convert to PNG.
python3 - "$MON" "$PPM" <<'PY'
import socket, sys, time
mon, ppm = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(10)
s.connect(mon)
def send(cmd):
    s.sendall((cmd + "\n").encode())
    time.sleep(0.2)
    try:
        return s.recv(4096)
    except socket.timeout:
        return b""
send("")  # banner
send("screendump %s" % ppm)
send("quit")
s.close()
PY

# QEMU may have exited after quit.
trap - EXIT
wait "$QPID" 2>/dev/null || true

if [ ! -s "$PPM" ]; then
	echo "test FAIL: no screendump at $PPM" >&2
	exit 1
fi

python3 "$ROOT/x86/scripts/verify-screenshot.py" "$PPM" "$PNG"
ls -l "$PNG" "$SERIAL"
echo "QEMU smoke test OK"
