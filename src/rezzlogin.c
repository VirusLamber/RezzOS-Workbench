
#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include <X11/Xft/Xft.h>
#include <crypt.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define COL_BG     "#1e1e1e"
#define COL_PANEL  "#2d2d2d"
#define COL_BORDER "#444444"
#define COL_FG     "#e6e6e6"
#define COL_DIM    "#9a9a9a"
#define COL_ACCENT "#3a6ea5"
#define COL_ERROR  "#e06c75"

static Display *dpy;
static int screen;
static Window win;
static int width, height;
static XftDraw *draw;
static GC gc;
static XftFont *font_title, *font_sub, *font_body, *font_label, *font_mono;
static XftColor c_bg, c_panel, c_border, c_fg, c_dim, c_accent, c_error;

static char password[256];
static int plen;
static char error[256];

static int text_width(XftFont *font, const char *s) {
    XGlyphInfo ext;
    XftTextExtentsUtf8(dpy, font, (const FcChar8 *)s, (int)strlen(s), &ext);
    return ext.xOff;
}

static void draw_text(XftFont *font, XftColor *color, int x, int y,
                      const char *s) {
    XftDrawStringUtf8(draw, color, font, x, y, (const FcChar8 *)s,
                      (int)strlen(s));
}

static void fill_rect(int x, int y, int w, int h, XftColor *color) {
    XftDrawRect(draw, color, x, y, (unsigned)w, (unsigned)h);
}

static void redraw(void) {
    int pw = width < 760 ? width - 80 : 620;
    int ph = 360;
    int px, py, fx, fy, fw, fh;
    char masked[sizeof password];
    int i;

    if (pw < 280) pw = 280;
    if (pw > width) pw = width;
    px = (width - pw) / 2;
    py = (height - ph) / 2;
    if (px < 0) px = 0;
    if (py < 0) py = 0;
    fx = px + 170;
    fy = py + 214;
    fw = pw - 218;
    fh = 38;

    fill_rect(0, 0, width, height, &c_bg);
    fill_rect(px, py, pw, ph, &c_panel);

    XSetForeground(dpy, gc, c_border.pixel);
    XDrawRectangle(dpy, win, gc, px, py, (unsigned)pw - 1, (unsigned)ph - 1);
    XDrawLine(dpy, win, gc, px + 40, py + 140, px + pw - 40, py + 140);

    fill_rect(px + 40, py + 34, 44, 4, &c_accent);

    draw_text(font_title, &c_fg, px + 40, py + 86, "RezzOS Workbench");
    draw_text(font_sub, &c_dim, px + 40, py + 116,
              "Developer workbench - sign in to start the desktop");

    draw_text(font_label, &c_dim, px + 48, py + 186, "USER");
    draw_text(font_body, &c_fg, fx, py + 186, "root");

    draw_text(font_label, &c_dim, px + 48, py + 248, "PASSWORD");

    fill_rect(fx, fy, fw, fh, &c_bg);
    XSetForeground(dpy, gc, c_accent.pixel);
    XDrawRectangle(dpy, win, gc, fx, fy, (unsigned)fw - 1, (unsigned)fh - 1);

    masked[0] = '\0';
    for (i = 0; i < plen && i < (int)sizeof(masked) - 2; i++) {
        masked[i] = '*';
    }
    masked[i] = '\0';

    if (plen == 0) {
        draw_text(font_body, &c_dim, fx + 12, fy + 25, "enter password");
    } else {
        draw_text(font_mono, &c_fg, fx + 12, fy + 25, masked);
    }

    {
        int cx = fx + 12 + text_width(font_mono, masked) + 1;
        fill_rect(cx, fy + 8, 2, fh - 16, &c_accent);
    }

    if (error[0]) {
        draw_text(font_body, &c_error, px + 48, py + 300, error);
    } else {
        draw_text(font_body, &c_dim, px + 48, py + 300,
                  "Enter  sign in     Esc  clear");
    }

    draw_text(font_sub, &c_dim, px + 48, py + 334,
              "RezzOS-Workbench  |  console-first developer image");
    XFlush(dpy);
}

static int verify_root(const char *pass) {
    FILE *f;
    char line[1024];
    char hash[512];
    int found = 0;
    char *c;

    f = fopen("/etc/shadow", "r");
    if (!f) return -1;

    hash[0] = '\0';
    while (fgets(line, sizeof line, f)) {
        char *p = strchr(line, ':');
        char *h;
        char *q;
        if (!p) continue;
        *p = '\0';
        if (strcmp(line, "root") != 0) continue;
        h = p + 1;
        q = strchr(h, ':');
        if (q) *q = '\0';
        snprintf(hash, sizeof hash, "%s", h);
        found = 1;
        break;
    }
    fclose(f);

    if (!found) return 0;
    if (hash[0] == '\0' || hash[0] == '!' || hash[0] == '*') return 0;

    c = crypt(pass, hash);
    if (!c) return 0;
    if (strcmp(c, hash) == 0) return 1;
    return 0;
}

static int submit(void) {
    int rc;
    if (plen == 0) {
        snprintf(error, sizeof error, "Enter the root password");
        redraw();
        return 0;
    }
    rc = verify_root(password);
    if (rc == 1) {
        memset(password, 0, sizeof password);
        plen = 0;
        return 1;
    }
    if (rc < 0) {
        snprintf(error, sizeof error, "Cannot read /etc/shadow");
    } else {
        snprintf(error, sizeof error, "Incorrect password");
    }
    memset(password, 0, sizeof password);
    plen = 0;
    redraw();
    {
        struct timespec ts;
        ts.tv_sec = 0;
        ts.tv_nsec = 350000000L;
        nanosleep(&ts, NULL);
    }
    if (rc < 0) {
        snprintf(error, sizeof error, "Cannot read /etc/shadow");
    } else {
        snprintf(error, sizeof error, "Incorrect password, try again");
    }
    redraw();
    return 0;
}

static void init_color(XftColor *dst, const char *name) {
    if (!XftColorAllocName(dpy, DefaultVisual(dpy, screen),
                           DefaultColormap(dpy, screen), name, dst)) {
        fprintf(stderr, "rezzlogin: cannot allocate colour %s\n", name);
        exit(1);
    }
}

static XftFont *open_font(const char *name) {
    XftFont *f = XftFontOpenName(dpy, screen, name);
    if (!f) f = XftFontOpenName(dpy, screen, "fixed");
    if (!f) {
        fprintf(stderr, "rezzlogin: cannot open font %s\n", name);
        exit(1);
    }
    return f;
}

int main(void) {
    XSetWindowAttributes attrs;
    XClassHint ch;
    XEvent ev;
    KeySym ks;
    char buf[32];
    int n;

    dpy = XOpenDisplay(NULL);
    if (!dpy) {
        fprintf(stderr, "rezzlogin: cannot open display\n");
        return 1;
    }
    screen = DefaultScreen(dpy);
    width = DisplayWidth(dpy, screen);
    height = DisplayHeight(dpy, screen);

    win = XCreateSimpleWindow(dpy, RootWindow(dpy, screen), 0, 0,
                              (unsigned)width, (unsigned)height, 0, 0, 0);
    attrs.override_redirect = True;
    XChangeWindowAttributes(dpy, win, CWOverrideRedirect, &attrs);
    XSelectInput(dpy, win, ExposureMask | KeyPressMask | ButtonPressMask |
                          StructureNotifyMask);
    XStoreName(dpy, win, "RezzOS Login");
    ch.res_name = "rezzlogin";
    ch.res_class = "Rezzlogin";
    XSetClassHint(dpy, win, &ch);

    gc = XCreateGC(dpy, win, 0, NULL);
    draw = XftDrawCreate(dpy, win, DefaultVisual(dpy, screen),
                         DefaultColormap(dpy, screen));
    if (!draw) {
        fprintf(stderr, "rezzlogin: cannot create Xft drawable\n");
        return 1;
    }

    init_color(&c_bg, COL_BG);
    init_color(&c_panel, COL_PANEL);
    init_color(&c_border, COL_BORDER);
    init_color(&c_fg, COL_FG);
    init_color(&c_dim, COL_DIM);
    init_color(&c_accent, COL_ACCENT);
    init_color(&c_error, COL_ERROR);

    font_title = open_font("Sans-24:bold");
    font_sub = open_font("Sans-11");
    font_body = open_font("Sans-12");
    font_label = open_font("Sans-9:bold");
    font_mono = open_font("monospace-14");

    XMapRaised(dpy, win);
    XSetInputFocus(dpy, win, RevertToParent, CurrentTime);
    XGrabKeyboard(dpy, win, True, GrabModeAsync, GrabModeAsync, CurrentTime);
    redraw();

    for (;;) {
        XNextEvent(dpy, &ev);
        if (ev.type == Expose) {
            if (ev.xexpose.count == 0) redraw();
        } else if (ev.type == MapNotify) {
            XSetInputFocus(dpy, win, RevertToParent, CurrentTime);
            redraw();
        } else if (ev.type == ButtonPress) {
            XSetInputFocus(dpy, win, RevertToParent, CurrentTime);
        } else if (ev.type == KeyPress) {
            n = XLookupString(&ev.xkey, buf, (int)sizeof buf, &ks, NULL);
            if (ks == XK_Return || ks == XK_KP_Enter) {
                if (submit()) break;
            } else if (ks == XK_Escape) {
                memset(password, 0, sizeof password);
                plen = 0;
                error[0] = '\0';
                redraw();
            } else if (ks == XK_BackSpace) {
                if (plen > 0) password[--plen] = '\0';
                error[0] = '\0';
                redraw();
            } else if (n > 0) {
                int i;
                int changed = 0;
                for (i = 0; i < n; i++) {
                    unsigned char c = (unsigned char)buf[i];
                    if (c >= 32 && c < 127 && plen < (int)sizeof password - 1) {
                        password[plen++] = (char)c;
                        password[plen] = '\0';
                        changed = 1;
                    }
                }
                if (changed) {
                    error[0] = '\0';
                    redraw();
                }
            }
        }
    }

    memset(password, 0, sizeof password);
    XUngrabKeyboard(dpy, CurrentTime);
    XftDrawDestroy(draw);
    XCloseDisplay(dpy);
    return 0;
}
