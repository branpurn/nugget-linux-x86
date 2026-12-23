#!/usr/bin/env python3
"""Check a QEMU screendump (PPM or PNG) looks like NugDesk at 640x480, not blank."""
import struct
import sys
import zlib


def read_ppm(path):
	with open(path, "rb") as f:
		magic = f.readline().strip()
		if magic != b"P6":
			raise SystemExit("not a P6 PPM: %r" % magic)
		line = f.readline()
		while line.startswith(b"#"):
			line = f.readline()
		w, h = map(int, line.split())
		maxv = int(f.readline())
		data = f.read()
	if maxv != 255:
		raise SystemExit("unexpected maxval %s" % maxv)
	if len(data) < w * h * 3:
		raise SystemExit("truncated PPM")
	return w, h, data[: w * h * 3]


def read_png(path):
	with open(path, "rb") as f:
		sig = f.read(8)
		if sig != b"\x89PNG\r\n\x1a\n":
			raise SystemExit("not a PNG")
		w = h = None
		idata = []
		while True:
			hdr = f.read(8)
			if len(hdr) < 8:
				break
			n, typ = struct.unpack(">I4s", hdr)
			chunk = f.read(n)
			f.read(4)
			if typ == b"IHDR":
				w, h, bit, color, *rest = struct.unpack(">IIBBBBB", chunk)
				if bit != 8 or color not in (2, 6):
					raise SystemExit("need 8-bit RGB/RGBA PNG, got bit=%s color=%s" % (bit, color))
			elif typ == b"IDAT":
				idata.append(chunk)
			elif typ == b"IEND":
				break
		raw = zlib.decompress(b"".join(idata))
		bpp = 3 if color == 2 else 4
		stride = 1 + w * bpp
		out = bytearray(w * h * 3)
		i = 0
		for y in range(h):
			filt = raw[y * stride]
			row = bytearray(raw[y * stride + 1 : (y + 1) * stride])
			if filt != 0:
				raise SystemExit("unsupported PNG filter %s" % filt)
			for x in range(w):
				out[i] = row[x * bpp]
				out[i + 1] = row[x * bpp + 1]
				out[i + 2] = row[x * bpp + 2]
				i += 3
		return w, h, bytes(out)


def write_png(path, w, h, rgb):
	def chunk(typ, data):
		crc = zlib.crc32(typ + data) & 0xFFFFFFFF
		return struct.pack(">I", len(data)) + typ + data + struct.pack(">I", crc)

	raw = bytearray()
	for y in range(h):
		raw.append(0)
		raw.extend(rgb[y * w * 3 : (y + 1) * w * 3])
	ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
	with open(path, "wb") as f:
		f.write(b"\x89PNG\r\n\x1a\n")
		f.write(chunk(b"IHDR", ihdr))
		f.write(chunk(b"IDAT", zlib.compress(bytes(raw), 9)))
		f.write(chunk(b"IEND", b""))


def lum(r, g, b):
	return (r * 3 + g * 6 + b) // 10


def main():
	if len(sys.argv) < 2:
		print("usage: verify-screenshot.py dump.ppm|dump.png [out.png]", file=sys.stderr)
		return 2
	path = sys.argv[1]
	with open(path, "rb") as f:
		head = f.read(8)
	if head.startswith(b"\x89PNG"):
		w, h, rgb = read_png(path)
	else:
		w, h, rgb = read_ppm(path)
	print("screenshot %s: %dx%d" % (path, w, h))
	if w != 640 or h != 480:
		print("FAIL: expected 640x480, got %dx%d" % (w, h))
		return 1
	# QEMU 8bpp vesafb screendump often emits VGA DAC units (0..63).
	# Scale to 8-bit so the PNG and the checks match a real CRT.
	mx = max(rgb) if rgb else 0
	if 0 < mx <= 63:
		rgb = bytes(min(255, p << 2) for p in rgb)
		print("scaled VGA 6-bit DAC (max=%d) to 8-bit" % mx)
	n = w * h
	# unique-ish 4-bit buckets so dithered gray counts as many colours
	seen = set()
	dark = light = 0
	bar_dark = bar_light = 0
	desk_dark = desk_light = 0
	for i in range(n):
		r, g, b = rgb[i * 3], rgb[i * 3 + 1], rgb[i * 3 + 2]
		seen.add((r >> 4, g >> 4, b >> 4))
		L = lum(r, g, b)
		if L < 40:
			dark += 1
			if i < 640 * 20:
				bar_dark += 1
			else:
				desk_dark += 1
		elif L > 210:
			light += 1
			if i < 640 * 20:
				bar_light += 1
			else:
				desk_light += 1
	print("colours~%d dark=%d light=%d bar_dark=%d bar_light=%d desk_dark=%d desk_light=%d" % (
		len(seen), dark, light, bar_dark, bar_light, desk_dark, desk_light))
	if len(sys.argv) > 2:
		write_png(sys.argv[2], w, h, rgb)
	# blank / panic: one colour, or all-black / all-white
	if len(seen) < 2:
		print("FAIL: framebuffer is blank or a single colour (%d buckets)" % len(seen))
		return 1
	if dark < 100 or light < 100:
		print("FAIL: missing black or white (not a NugDesk 1-bit desktop)")
		return 1
	if bar_dark < 50 or bar_light < 50:
		print("FAIL: menu bar (top 20 rows) is not mixed black/white")
		return 1
	# 1-bit desktop gray is a spatial dither of black+white, not a mid-gray pixel
	if desk_dark < 1000 or desk_light < 1000:
		print("FAIL: desktop area is not a black/white dither")
		return 1
	print("OK: NugDesk-like 640x480 framebuffer")
	return 0


if __name__ == "__main__":
	sys.exit(main())
