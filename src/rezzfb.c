
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <unistd.h>
#include <zlib.h>

#include "font8x13.h"

#define FB_DEV_DEFAULT "/dev/fb0"
#define FRAME_PATH_DEFAULT "/run/rezzsplash.fb"
#define LOGO_PATH_DEFAULT "/usr/share/rezzos/logo.png"
#define FRAME_MAGIC "RZSPL1\0\0"

#define BG_R 13
#define BG_G 15
#define BG_B 19

struct fbinfo {
    int fd;
    int w;
    int h;
    int stride;
    int bpp;
    size_t size;
    unsigned char *mem;
};

struct frame_hdr {
    char magic[8];
    uint32_t w;
    uint32_t h;
    uint32_t stride;
};

struct pngimg {
    int w;
    int h;
    unsigned char *rgba;
};

static uint32_t rgb(unsigned r, unsigned g, unsigned b) {
    return ((uint32_t)(r & 255u) << 16) | ((uint32_t)(g & 255u) << 8) | (b & 255u);
}

static uint32_t bg_pixel(void) {
    return rgb(BG_R, BG_G, BG_B);
}

static int write_full(int fd, const void *buf, size_t len) {
    const unsigned char *p = (const unsigned char *)buf;
    while (len > 0) {
        ssize_t n = write(fd, p, len);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        p += n;
        len -= (size_t)n;
    }
    return 0;
}

static int read_full(int fd, void *buf, size_t len) {
    unsigned char *p = (unsigned char *)buf;
    while (len > 0) {
        ssize_t n = read(fd, p, len);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (n == 0) return -1;
        p += n;
        len -= (size_t)n;
    }
    return 0;
}

static int read_small_file(const char *path, char *buf, size_t bufsz) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    ssize_t n = read(fd, buf, bufsz - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = 0;
    return 0;
}

static int fb_open(struct fbinfo *fb) {
    const char *dev = getenv("REZZ_FB");
    if (!dev || !*dev) dev = FB_DEV_DEFAULT;
    memset(fb, 0, sizeof(*fb));
    fb->fd = -1;

    int fd = open(dev, O_RDWR);
    if (fd < 0) return -1;

    int w = 0, h = 0, stride = 0, bpp = 0;
    const char *base = strrchr(dev, '/');
    base = base ? base + 1 : dev;
    char path[256];
    char text[128];

    snprintf(path, sizeof(path), "/sys/class/graphics/%s/virtual_size", base);
    if (read_small_file(path, text, sizeof(text)) == 0) {
        if (sscanf(text, "%d,%d", &w, &h) != 2) w = h = 0;
    }
    snprintf(path, sizeof(path), "/sys/class/graphics/%s/stride", base);
    if (read_small_file(path, text, sizeof(text)) == 0) stride = atoi(text);
    snprintf(path, sizeof(path), "/sys/class/graphics/%s/bits_per_pixel", base);
    if (read_small_file(path, text, sizeof(text)) == 0) bpp = atoi(text);

    if (w <= 0 || h <= 0 || bpp != 32 || stride < w * 4 || (stride % 4) != 0) {
        close(fd);
        return -2;
    }

    size_t size = (size_t)stride * (size_t)h;
    void *mem = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (mem == MAP_FAILED) {
        close(fd);
        return -3;
    }

    fb->fd = fd;
    fb->w = w;
    fb->h = h;
    fb->stride = stride;
    fb->bpp = bpp;
    fb->size = size;
    fb->mem = (unsigned char *)mem;
    return 0;
}

static void fb_close(struct fbinfo *fb) {
    if (fb->mem && fb->mem != MAP_FAILED) munmap(fb->mem, fb->size);
    if (fb->fd >= 0) close(fb->fd);
    fb->mem = NULL;
    fb->fd = -1;
}

static uint32_t be32(const unsigned char *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
           ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}

static int paeth(int a, int b, int c) {
    int p = a + b - c;
    int pa = p - a; if (pa < 0) pa = -pa;
    int pb = p - b; if (pb < 0) pb = -pb;
    int pc = p - c; if (pc < 0) pc = -pc;
    if (pa <= pb && pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
}

static int png_decode(const char *path, struct pngimg *out) {
    memset(out, 0, sizeof(*out));
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    struct stat st;
    if (fstat(fd, &st) != 0 || st.st_size <= 8 || st.st_size > 32 * 1024 * 1024) {
        close(fd);
        return -1;
    }
    size_t flen = (size_t)st.st_size;
    unsigned char *file = (unsigned char *)malloc(flen);
    if (!file) { close(fd); return -1; }
    if (read_full(fd, file, flen) != 0) { close(fd); free(file); return -1; }
    close(fd);

    static const unsigned char sig[8] = { 0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a };
    if (memcmp(file, sig, 8) != 0) { free(file); return -1; }

    int width = 0, height = 0, channels = 0;
    unsigned char *idat = NULL;
    size_t idat_len = 0, idat_cap = 0;
    size_t pos = 8;
    int ok = 0;

    while (pos + 12 <= flen) {
        uint32_t clen = be32(file + pos);
        const unsigned char *type = file + pos + 4;
        const unsigned char *data = file + pos + 8;
        if ((size_t)clen > flen - pos - 12) break;
        if (memcmp(type, "IHDR", 4) == 0) {
            if (clen < 13) break;
            width = (int)be32(data);
            height = (int)be32(data + 4);
            int depth = data[8];
            int ctype = data[9];
            int interlace = data[12];
            if (width <= 0 || height <= 0 || width > 8192 || height > 8192) break;
            if (depth != 8 || interlace != 0) break;
            if (ctype == 6) channels = 4;
            else if (ctype == 2) channels = 3;
            else break;
        } else if (memcmp(type, "IDAT", 4) == 0) {
            if (idat_len + clen > idat_cap) {
                size_t ncap = idat_cap ? idat_cap : 65536;
                while (ncap < idat_len + clen) ncap *= 2;
                unsigned char *nidat = (unsigned char *)realloc(idat, ncap);
                if (!nidat) break;
                idat = nidat;
                idat_cap = ncap;
            }
            memcpy(idat + idat_len, data, clen);
            idat_len += clen;
        } else if (memcmp(type, "IEND", 4) == 0) {
            ok = 1;
            break;
        }
        pos += 12 + (size_t)clen;
    }
    free(file);
    if (!ok || !idat || width <= 0 || height <= 0 || channels == 0) {
        free(idat);
        return -1;
    }

    size_t rowbytes = (size_t)width * (size_t)channels;
    size_t raw_size = (size_t)height * (rowbytes + 1);
    unsigned char *raw = (unsigned char *)malloc(raw_size);
    unsigned char *cur = (unsigned char *)malloc(rowbytes);
    unsigned char *prev = (unsigned char *)calloc(1, rowbytes);
    unsigned char *rgba = (unsigned char *)malloc((size_t)width * (size_t)height * 4);
    if (!raw || !cur || !prev || !rgba) {
        free(idat); free(raw); free(cur); free(prev); free(rgba);
        return -1;
    }

    uLongf dest_len = (uLongf)raw_size;
    if (uncompress(raw, &dest_len, idat, (uLong)idat_len) != Z_OK ||
        dest_len != (uLongf)raw_size) {
        free(idat); free(raw); free(cur); free(prev); free(rgba);
        return -1;
    }
    free(idat);

    for (int y = 0; y < height; y++) {
        const unsigned char *src = raw + (size_t)y * (rowbytes + 1);
        unsigned char ftype = src[0];
        src++;
        for (size_t i = 0; i < rowbytes; i++) {
            int a = (i >= (size_t)channels) ? cur[i - channels] : 0;
            int b = prev[i];
            int c = (i >= (size_t)channels) ? prev[i - channels] : 0;
            int x = src[i];
            switch (ftype) {
                case 0: break;
                case 1: x += a; break;
                case 2: x += b; break;
                case 3: x += (a + b) / 2; break;
                case 4: x += paeth(a, b, c); break;
                default: free(raw); free(cur); free(prev); free(rgba); return -1;
            }
            cur[i] = (unsigned char)(x & 255);
        }
        unsigned char *dst = rgba + (size_t)y * (size_t)width * 4;
        if (channels == 4) {
            memcpy(dst, cur, (size_t)width * 4);
        } else {
            for (int x = 0; x < width; x++) {
                dst[x * 4 + 0] = cur[x * 3 + 0];
                dst[x * 4 + 1] = cur[x * 3 + 1];
                dst[x * 4 + 2] = cur[x * 3 + 2];
                dst[x * 4 + 3] = 255;
            }
        }
        unsigned char *tmp = prev;
        prev = cur;
        cur = tmp;
    }

    free(raw);
    free(cur);
    free(prev);

    out->w = width;
    out->h = height;
    out->rgba = rgba;
    return 0;
}

static int make_frame(struct fbinfo *fb, const char *logo_path, uint32_t **out_buf) {
    struct pngimg img;
    if (png_decode(logo_path, &img) != 0) return -1;

    size_t npix = (size_t)img.w * (size_t)img.h;
    unsigned char *comp = (unsigned char *)malloc(npix * 3);
    if (!comp) { free(img.rgba); return -1; }
    for (size_t i = 0; i < npix; i++) {
        unsigned a = img.rgba[i * 4 + 3];
        unsigned r = img.rgba[i * 4 + 0];
        unsigned g = img.rgba[i * 4 + 1];
        unsigned b = img.rgba[i * 4 + 2];

        comp[i * 3 + 0] = (unsigned char)((r * a + (unsigned)BG_R * (255u - a) + 127u) / 255u);
        comp[i * 3 + 1] = (unsigned char)((g * a + (unsigned)BG_G * (255u - a) + 127u) / 255u);
        comp[i * 3 + 2] = (unsigned char)((b * a + (unsigned)BG_B * (255u - a) + 127u) / 255u);
    }
    free(img.rgba);

    uint32_t *buf = (uint32_t *)malloc(fb->size);
    if (!buf) { free(comp); return -1; }
    for (size_t i = 0; i < fb->size / 4; i++) buf[i] = bg_pixel();
    int pitch = fb->stride / 4;

    int logo_h = fb->h * 55 / 100;
    int logo_w = (int)((double)logo_h * (double)img.w / (double)img.h + 0.5);
    if (logo_w > fb->w * 75 / 100) {
        logo_w = fb->w * 75 / 100;
        logo_h = (int)((double)logo_w * (double)img.h / (double)img.w + 0.5);
    }
    if (logo_w < 1) logo_w = 1;
    if (logo_h < 1) logo_h = 1;
    int logo_x = (fb->w - logo_w) / 2;
    int logo_y = fb->h * 8 / 100;
    if (logo_y + logo_h > fb->h * 68 / 100) {
        logo_y = fb->h * 68 / 100 - logo_h;
        if (logo_y < 0) logo_y = 0;
    }

    double sx_scale = (double)img.w / (double)logo_w;
    double sy_scale = (double)img.h / (double)logo_h;
    for (int dy = 0; dy < logo_h; dy++) {
        double sy = ((double)dy + 0.5) * sy_scale - 0.5;
        if (sy < 0.0) sy = 0.0;
        if (sy > (double)(img.h - 1)) sy = (double)(img.h - 1);
        int y0 = (int)sy;
        int y1 = y0 + 1 < img.h ? y0 + 1 : y0;
        double fy = sy - (double)y0;
        uint32_t *row = buf + (size_t)(logo_y + dy) * (size_t)pitch;
        for (int dx = 0; dx < logo_w; dx++) {
            double sx = ((double)dx + 0.5) * sx_scale - 0.5;
            if (sx < 0.0) sx = 0.0;
            if (sx > (double)(img.w - 1)) sx = (double)(img.w - 1);
            int x0 = (int)sx;
            int x1 = x0 + 1 < img.w ? x0 + 1 : x0;
            double fx = sx - (double)x0;
            const unsigned char *p00 = comp + ((size_t)y0 * (size_t)img.w + (size_t)x0) * 3;
            const unsigned char *p10 = comp + ((size_t)y0 * (size_t)img.w + (size_t)x1) * 3;
            const unsigned char *p01 = comp + ((size_t)y1 * (size_t)img.w + (size_t)x0) * 3;
            const unsigned char *p11 = comp + ((size_t)y1 * (size_t)img.w + (size_t)x1) * 3;
            unsigned char out[3];
            for (int c = 0; c < 3; c++) {
                double top = (1.0 - fx) * (double)p00[c] + fx * (double)p10[c];
                double bot = (1.0 - fx) * (double)p01[c] + fx * (double)p11[c];
                double val = (1.0 - fy) * top + fy * bot;
                int iv = (int)(val + 0.5);
                if (iv < 0) iv = 0;
                if (iv > 255) iv = 255;
                out[c] = (unsigned char)iv;
            }
            row[logo_x + dx] = rgb(out[0], out[1], out[2]);
        }
    }

    free(comp);
    *out_buf = buf;
    return 0;
}

static int write_frame(const char *frame_path, const struct fbinfo *fb, const uint32_t *buf) {
    int fd = open(frame_path, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd < 0) return -1;
    struct frame_hdr hdr;
    memset(&hdr, 0, sizeof(hdr));
    memcpy(hdr.magic, FRAME_MAGIC, 8);
    hdr.w = (uint32_t)fb->w;
    hdr.h = (uint32_t)fb->h;
    hdr.stride = (uint32_t)fb->stride;
    int rc = write_full(fd, &hdr, sizeof(hdr));
    if (rc == 0) rc = write_full(fd, buf, fb->size);
    close(fd);
    if (rc != 0) unlink(frame_path);
    return rc;
}

static int load_frame(const char *frame_path, struct fbinfo *fb) {
    int fd = open(frame_path, O_RDONLY);
    if (fd < 0) return -1;
    struct frame_hdr hdr;
    int rc = read_full(fd, &hdr, sizeof(hdr));
    if (rc == 0) {
        if (memcmp(hdr.magic, FRAME_MAGIC, 8) != 0 ||
            hdr.w != (uint32_t)fb->w || hdr.h != (uint32_t)fb->h ||
            hdr.stride != (uint32_t)fb->stride) {
            rc = -1;
        }
    }
    if (rc == 0) rc = read_full(fd, fb->mem, fb->size);
    close(fd);
    return rc;
}

static void fill_rect(uint32_t *px, int pitch, int w, int h,
                      int x, int y, int rw, int rh, uint32_t color) {
    if (rw <= 0 || rh <= 0) return;
    if (x < 0) { rw += x; x = 0; }
    if (y < 0) { rh += y; y = 0; }
    if (x + rw > w) rw = w - x;
    if (y + rh > h) rh = h - y;
    if (rw <= 0 || rh <= 0) return;
    for (int yy = y; yy < y + rh; yy++) {
        uint32_t *row = px + (size_t)yy * (size_t)pitch;
        for (int xx = x; xx < x + rw; xx++) row[xx] = color;
    }
}

static int text_width(const char *s, int scale) {
    return (int)strlen(s) * SPLASH_FONT_W * scale;
}

static void draw_text(uint32_t *px, int pitch, int w, int h,
                      int x, int y, int scale, uint32_t color, const char *s) {
    for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
        unsigned char uc = (*p >= 32 && *p <= 126) ? *p : (unsigned char)'?';
        const unsigned char *glyph = splash_font[uc - 32];
        for (int gy = 0; gy < SPLASH_FONT_H; gy++) {
            unsigned char bits = glyph[gy];
            for (int gx = 0; gx < SPLASH_FONT_W; gx++) {
                if (bits & (1u << (7 - gx))) {
                    fill_rect(px, pitch, w, h,
                              x + gx * scale, y + gy * scale, scale, scale, color);
                }
            }
        }
        x += SPLASH_FONT_W * scale;
    }
}

static void draw_text_centered(uint32_t *px, int pitch, int w, int h,
                               int y, int scale, uint32_t color, const char *s) {
    int tw = text_width(s, scale);
    int x = (w - tw) / 2;
    if (x < 0) x = 0;
    draw_text(px, pitch, w, h, x, y, scale, color, s);
}

static void draw_overlay(struct fbinfo *fb, int percent, const char *message) {
    int w = fb->w, h = fb->h;
    int pitch = fb->stride / 4;
    uint32_t *px = (uint32_t *)fb->mem;
    if (percent < 0) percent = 0;
    if (percent > 100) percent = 100;

    int text_scale = (w >= 900) ? 2 : 1;
    int text_h = SPLASH_FONT_H * text_scale;

    char msg[160];
    size_t n = 0;
    if (message) {
        for (const unsigned char *p = (const unsigned char *)message;
             *p && n < sizeof(msg) - 1; p++) {
            msg[n++] = (*p >= 32 && *p <= 126) ? (char)*p : '?';
        }
    }
    msg[n] = 0;
    if (n == 0) {
        strcpy(msg, "Loading");
        n = strlen(msg);
    }
    int max_chars = (w - 48) / (SPLASH_FONT_W * text_scale);
    if (max_chars < 8) max_chars = 8;
    if ((int)n > max_chars) msg[max_chars] = 0;

    int status_y = h * 70 / 100;
    if (status_y + text_h > h - 140) status_y = h - 140 - text_h;
    if (status_y < 0) status_y = 0;

    int bar_w = w * 46 / 100;
    if (bar_w < 240) bar_w = w - 48;
    if (bar_w < 80) bar_w = w / 2;
    int bar_h = h / 50;
    if (bar_h < 10) bar_h = 10;
    if (bar_h > 20) bar_h = 20;
    int bar_x = (w - bar_w) / 2;
    int bar_y = h * 78 / 100;
    if (bar_y + bar_h + text_h + 34 > h - 32) {
        bar_y = h - 32 - text_h - 34 - bar_h;
        if (bar_y < status_y + text_h + 12) bar_y = status_y + text_h + 12;
    }

    draw_text_centered(px, pitch, w, h, status_y, text_scale,
                       rgb(235, 237, 242), msg);

    fill_rect(px, pitch, w, h, bar_x - 2, bar_y - 2, bar_w + 4, bar_h + 4, rgb(64, 70, 84));
    fill_rect(px, pitch, w, h, bar_x, bar_y, bar_w, bar_h, rgb(26, 29, 36));
    int fill_w = (int)(((long long)bar_w * percent) / 100);
    if (fill_w > 0) {
        fill_rect(px, pitch, w, h, bar_x, bar_y, fill_w, bar_h, rgb(255, 106, 0));
        int hi = bar_h / 5;
        if (hi < 2) hi = 2;
        if (hi > bar_h) hi = bar_h;
        fill_rect(px, pitch, w, h, bar_x, bar_y, fill_w, hi, rgb(255, 158, 66));
    }

    char pct[16];
    snprintf(pct, sizeof(pct), "%d%%", percent);
    int pct_y = bar_y + bar_h + 14;
    if (pct_y + text_h > h - 36) pct_y = h - 36 - text_h;
    draw_text_centered(px, pitch, w, h, pct_y, text_scale,
                       rgb(255, 138, 40), pct);

    struct utsname un;
    const char *rel = "";
    if (uname(&un) == 0) rel = un.release;
    char foot[192];
    snprintf(foot, sizeof(foot), "RezzOS Workbench  /  Linux %s  /  rezzhelp", rel);
    int foot_scale = 1;
    int foot_max = (w - 24) / SPLASH_FONT_W;
    if (foot_max > 8 && (int)strlen(foot) > foot_max) foot[foot_max] = 0;
    int foot_y = h - 38;
    if (foot_y < pct_y + text_h + 8) foot_y = pct_y + text_h + 8;
    if (foot_y + SPLASH_FONT_H > h) foot_y = h - SPLASH_FONT_H;
    draw_text_centered(px, pitch, w, h, foot_y, foot_scale,
                       rgb(125, 132, 146), foot);
}

static void usage(FILE *out) {
    fprintf(out,
            "rezzfb - RezzOS-Workbench framebuffer boot splash\n\n"
            "usage:\n"
            "  rezzfb start\n"
            "  rezzfb step PERCENT \"message\"\n"
            "  rezzfb clear\n\n"
            "Environment: REZZ_FB (/dev/fb0), REZZ_SPLASH_LOGO (%s)\n",
            LOGO_PATH_DEFAULT);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        usage(stderr);
        return 2;
    }
    const char *frame_path = FRAME_PATH_DEFAULT;
    const char *logo_path = LOGO_PATH_DEFAULT;
    const char *env = getenv("REZZ_SPLASH_FBFRAME");
    if (env && *env) frame_path = env;
    env = getenv("REZZ_SPLASH_LOGO");
    if (env && *env) logo_path = env;

    if (strcmp(argv[1], "help") == 0 || strcmp(argv[1], "-h") == 0 ||
        strcmp(argv[1], "--help") == 0) {
        usage(stdout);
        return 0;
    }

    struct fbinfo fb;
    int rc = fb_open(&fb);
    if (rc != 0) return 1;

    if (strcmp(argv[1], "start") == 0) {
        uint32_t *frame = NULL;
        if (make_frame(&fb, logo_path, &frame) != 0) {
            fb_close(&fb);
            return 1;
        }
        if (write_frame(frame_path, &fb, frame) != 0) {
            free(frame);
            fb_close(&fb);
            return 1;
        }
        memcpy(fb.mem, frame, fb.size);
        free(frame);
        draw_overlay(&fb, 3, "Starting RezzOS Workbench");
        fb_close(&fb);
        return 0;
    }

    if (strcmp(argv[1], "step") == 0) {
        int percent = (argc >= 3) ? atoi(argv[2]) : 0;
        const char *msg = (argc >= 4) ? argv[3] : "Loading";
        if (load_frame(frame_path, &fb) != 0) {
            fb_close(&fb);
            return 1;
        }
        draw_overlay(&fb, percent, msg);
        fb_close(&fb);
        return 0;
    }

    if (strcmp(argv[1], "clear") == 0) {
        memset(fb.mem, 0, fb.size);
        unlink(frame_path);
        fb_close(&fb);
        return 0;
    }

    usage(stderr);
    fb_close(&fb);
    return 2;
}
