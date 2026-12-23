/*
 * Isolated x86 display backend for NugDesk.
 *
 * NugDesk always draws 1-bit packed MSB-first (1 = black, 0 = white) into
 * a STRIDE-byte-wide backbuffer at `fb`. Dirty rectangles are expanded
 * onto /dev/fb0 at whatever bpp the kernel framebuffer is using, so the
 * same desktop runs on QEMU vesafb (typically 8 or 32 bpp) and later on
 * the ThinkPad 755C's 8-bit wd24adv without rewriting the drawing code.
 *
 * To hook wd24adv later, replace fb_hw_blit() (and optionally the cmap
 * setup). Nothing else in nugdesk.c needs to know about the hardware.
 */
#ifdef NUGGET_X86

static u8 *fb_hw;
static unsigned fb_hw_len;
static int fb_hw_bpp, fb_hw_line, fb_hw_width, fb_hw_height;
static int dirty_x0, dirty_y0, dirty_x1, dirty_y1, dirty_any;

static void fb_dirty(struct rect r)
{
	r = r_and(r, R(0, 0, SW, SH));
	if (r_empty(r))
		return;
	if (!dirty_any) {
		dirty_x0 = r.x0;
		dirty_y0 = r.y0;
		dirty_x1 = r.x1;
		dirty_y1 = r.y1;
		dirty_any = 1;
		return;
	}
	if (r.x0 < dirty_x0)
		dirty_x0 = r.x0;
	if (r.y0 < dirty_y0)
		dirty_y0 = r.y0;
	if (r.x1 > dirty_x1)
		dirty_x1 = r.x1;
	if (r.y1 > dirty_y1)
		dirty_y1 = r.y1;
}

/*
 * Hardware pixels for 1-bit NugDesk (1 = black, 0 = white).
 * vesafb on QEMU reports "hardware palette is unchangeable", so Mac-style
 * cmap (0=white, 1=black) stays black-on-black. VGA/VBE's default 16-colour
 * palette has 0 = black and 15 = white; use those indices on 4/8 bpp.
 */
static u8 fb_hw_black, fb_hw_white;

static void fb_set_mono_cmap(int fd, int bpp)
{
	unsigned short r[16], g[16], b[16], t[16];
	struct fb_cmap cmap;
	int i, n;

	fb_hw_black = 0;
	fb_hw_white = (bpp <= 8) ? 15 : 0;
	if (bpp > 8)
		return;
	n = 16;
	for (i = 0; i < n; i++) {
		unsigned short v = (i == 0) ? 0 : 0xFFFF;

		r[i] = g[i] = b[i] = v;
		t[i] = 0;
	}
	/* 0 = black, 15 = white; also 1 = black so leftover 1-bit tests work */
	r[1] = g[1] = b[1] = 0;
	r[15] = g[15] = b[15] = 0xFFFF;
	cmap.start = 0;
	cmap.len = n;
	cmap.red = r;
	cmap.green = g;
	cmap.blue = b;
	cmap.transp = t;
	ioctl(fd, FBIOPUTCMAP, &cmap);	/* may fail; 0/15 still match VGA */
}

/* 1-bit source bit at (x,y): 1 = black */
static int fb_bit(int x, int y)
{
	return (fb[y * STRIDE + (x >> 3)] >> (7 - (x & 7))) & 1;
}

static void fb_hw_blit(int x0, int y0, int x1, int y1)
{
	int x, y, bpp = fb_hw_bpp, line = fb_hw_line;

	if (!fb_hw || bpp <= 0 || line <= 0)
		return;
	if (x0 < 0)
		x0 = 0;
	if (y0 < 0)
		y0 = 0;
	if (x1 > SW)
		x1 = SW;
	if (y1 > SH)
		y1 = SH;
	if (x1 > fb_hw_width)
		x1 = fb_hw_width;
	if (y1 > fb_hw_height)
		y1 = fb_hw_height;
	if (x0 >= x1 || y0 >= y1)
		return;

	if (bpp == 8) {
		u8 on = fb_hw_black, off = fb_hw_white;

		for (y = y0; y < y1; y++) {
			u8 *d = fb_hw + y * line;

			for (x = x0; x < x1; x++)
				d[x] = fb_bit(x, y) ? on : off;
		}
		return;
	}
	if (bpp == 32 || bpp == 24) {
		for (y = y0; y < y1; y++) {
			u8 *d = fb_hw + y * line;

			for (x = x0; x < x1; x++) {
				u32 pix = fb_bit(x, y) ? 0x00000000u : 0x00FFFFFFu;
				int i, nb = bpp / 8;

				for (i = 0; i < nb; i++)
					d[x * nb + i] = (u8)(pix >> (8 * i));
			}
		}
		return;
	}
	if (bpp == 16) {
		for (y = y0; y < y1; y++) {
			u16 *d = (u16 *)(fb_hw + y * line);

			for (x = x0; x < x1; x++)
				d[x] = fb_bit(x, y) ? 0 : 0xFFFF;
		}
		return;
	}
	if (bpp == 4) {
		/* packed 4bpp, high nibble first (vga16fb). 0 = black, 15 = white. */
		int bx0 = x0 & ~1;
		u8 on = fb_hw_black & 0xF, off = fb_hw_white & 0xF;

		for (y = y0; y < y1; y++) {
			u8 *d = fb_hw + y * line;

			for (x = bx0; x < x1; x += 2) {
				int a = (x >= x0) ? (fb_bit(x, y) ? on : off) : ((d[x >> 1] >> 4) & 0xF);
				int b = (x + 1 < x1) ? (fb_bit(x + 1, y) ? on : off) :
					((d[x >> 1]) & 0xF);

				d[x >> 1] = (u8)((a << 4) | b);
			}
		}
		return;
	}
	if (bpp == 1) {
		int bx0 = x0 >> 3, bx1 = (x1 + 7) >> 3;

		for (y = y0; y < y1; y++)
			memcpy(fb_hw + y * line + bx0, fb + y * STRIDE + bx0, bx1 - bx0);
		return;
	}
	/* unknown bpp: treat as 8 */
	{
		u8 on = fb_hw_black, off = fb_hw_white ? fb_hw_white : 15;

		for (y = y0; y < y1; y++) {
			u8 *d = fb_hw + y * line;

			for (x = x0; x < x1; x++)
				d[x] = fb_bit(x, y) ? on : off;
		}
	}
}

static void fb_flush(void)
{
	if (!dirty_any)
		return;
	fb_hw_blit(dirty_x0, dirty_y0, dirty_x1, dirty_y1);
	dirty_any = 0;
}

static int x86_fb_init(int *fbfd)
{
	struct fb_fix_screeninfo fix;
	struct fb_var_screeninfo var;
	int fd;

	fd = open("/dev/fb0", O_RDWR);
	if (fd < 0 || ioctl(fd, FBIOGET_FSCREENINFO, &fix) ||
	    ioctl(fd, FBIOGET_VSCREENINFO, &var)) {
		say("nugdesk: no screen (/dev/fb0)\n");
		if (fd >= 0)
			close(fd);
		return 1;
	}
	fb_hw_len = fix.smem_len;
	fb_hw_line = fix.line_length ? fix.line_length : (int)((var.xres * var.bits_per_pixel + 7) / 8);
	fb_hw_bpp = var.bits_per_pixel;
	fb_hw_width = var.xres;
	fb_hw_height = var.yres;
	fb_hw = mmap(0, fix.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (fb_hw == MAP_FAILED) {
		say("nugdesk: can't map the screen\n");
		close(fd);
		return 1;
	}
	fb = scr_fb = calloc(1, STRIDE * SH);
	if (!fb) {
		say("nugdesk: no memory\n");
		close(fd);
		return 1;
	}
	fb_set_mono_cmap(fd, fb_hw_bpp);
	{
		char msg[96];
		int n, sfd;

		n = snprintf(msg, sizeof(msg), "nugdesk: fb %dx%d %dbpp line=%d\n",
			     fb_hw_width, fb_hw_height, fb_hw_bpp, fb_hw_line);
		if (n > 0)
			say(msg);
		sfd = open("/dev/ttyS0", O_WRONLY | O_NOCTTY);
		if (sfd >= 0) {
			if (n > 0)
				write(sfd, msg, (size_t)n);
			close(sfd);
		}
	}
	*fbfd = fd;
	fb_dirty(R(0, 0, SW, SH));
	return 0;
}

#endif /* NUGGET_X86 */
