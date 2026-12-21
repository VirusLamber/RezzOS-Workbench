#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/Xatom.h>
#include <X11/keysym.h>
#include <X11/Xft/Xft.h>
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <ftw.h>
#include <limits.h>
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define COL_BG       "#16181d"
#define COL_PANEL    "#1f232b"
#define COL_RAISED   "#2a2f3a"
#define COL_HOVER    "#333a48"
#define COL_BORDER   "#3a4150"
#define COL_FG       "#e8eaf0"
#define COL_DIM      "#8b93a3"
#define COL_ACCENT   "#4f8ef7"
#define COL_ACCENT_D "#2f5cb0"
#define COL_ERROR    "#e06c75"
#define COL_DIR      "#e5b95c"
#define COL_TXT      "#7cc7a2"
#define COL_EXE      "#b48ce8"
#define COL_ARC      "#e58f6e"
#define COL_PKG      "#6fb3d8"
#define COL_FONT     "#d8b45c"
#define COL_DISK     "#9aa3b5"
#define COL_KEY      "#c9a0dc"

#define ROWH  28
#define TBH   40
#define HDRH  22
#define SBH   26
#define PAD   12
#define TICK_MS 33

typedef struct {
    char *name;
    int is_dir;
    int is_link;
    int is_text;
    off_t size;
    time_t mtime;
    unsigned mode;
} Ent;

static Display *dpy;
static int screen;
static Window win;
static int width, height;
static Pixmap dbuf;
static XftDraw *draw;
static GC gc;
static XftFont *f_tb, *f_list, *f_small, *f_mono, *f_big;
static XftColor c_bg, c_panel, c_raised, c_hover, c_border, c_fg, c_dim,
                c_accent, c_accent_d, c_error, c_dir, c_txt, c_exe, c_arc,
                c_pkg, c_font, c_disk, c_key;

static Ent *ents;
static int nents, capents;
static int sel = -1;
static int *msel;
static int msel_n, msel_cap;
static int confirm_multi;
static int scroll;
static int hover_row = -1;
static char cwd[PATH_MAX];
static char status_msg[512];
static int status_err;
static int dirty = 1;

static char clip_path[PATH_MAX];
static int clip_cut;
static pid_t child_pid = -1;

static int mode_input;      /* 0 none, 1 mkdir, 2 rename, 3 goto */
static char input_title[64];
static char input_buf[512];
static int input_len;
static int input_rename_idx;

static int mode_confirm;
static char confirm_path[PATH_MAX];
static int confirm_is_dir;

static int search_on;
static char flt_buf[128];
static int confirm_yes;

static long intro_t0;       /* dir-load row intro animation */
static double sel_glide;    /* animated y of selection cursor, px */
static int sel_glide_valid;
static int press_act = -1;  /* toolbar button press flash */
static long press_t0;

enum { A_BACK, A_UP, A_HOME, A_MKDIR, A_REN, A_DEL, A_COPY, A_CUT, A_PASTE, A_TEXT, A_NBTN };
static struct { int x, y, w, h, act; } buttons[A_NBTN];
static int nbuttons;

#define SIDEBAR_W 148
static int list_x(void) { return PAD + SIDEBAR_W + 10; }

static int sort_col;    /* 0 name, 1 size, 2 mtime */
static int sort_dir = 1;

static char search_buf[64];
static int search_len;
static long search_t0;

#define MAX_CRUMBS 40
static struct { int x, w, end; } crumbs[MAX_CRUMBS];
static int ncrumbs;

static struct { int x, w; } hdr_name, hdr_size, hdr_mtime;

#define MAX_PLACES 8
static struct { char label[32]; char path[PATH_MAX]; int x, y, w, h; } places[MAX_PLACES];
static int nplaces;

static void mark_dirty(void) { dirty = 1; }

static int looks_text(const char *path);
static void ensure_visible(void);

static long now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

static int load_dir(void);

static int name_matches(const char *n) {
    if (!flt_buf[0]) return 1;
    const char *h = n;
    size_t nl = strlen(flt_buf);
    for (; *h; h++) {
        size_t i = 0;
        while (i < nl && h[i] && (h[i] == flt_buf[i] ||
               (h[i] >= 'A' && h[i] <= 'Z' ? h[i] + 32 : h[i]) ==
               (flt_buf[i] >= 'A' && flt_buf[i] <= 'Z' ? flt_buf[i] + 32 : flt_buf[i]))) i++;
        if (i == nl) return 1;
    }
    return 0;
}

static void apply_search(void) {
    load_dir();
    if (!flt_buf[0]) { sel = nents > 0 ? 0 : -1; scroll = 0; return; }
    int w = 0;
    for (int i = 0; i < nents; i++) {
        if (!strcmp(ents[i].name, "..") || name_matches(ents[i].name)) {
            if (w != i) ents[w] = ents[i];
            w++;
        } else free(ents[i].name);
    }
    nents = w;
    sel = nents > 0 ? 0 : -1;
    scroll = 0;
}

static void set_status(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(status_msg, sizeof status_msg, fmt, ap);
    va_end(ap);
    status_err = 0;
    dirty = 1;
}

static void set_status_err(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(status_msg, sizeof status_msg, fmt, ap);
    va_end(ap);
    status_err = 1;
    dirty = 1;
}

static int text_w(XftFont *f, const char *s) {
    XGlyphInfo gi;
    XftTextExtentsUtf8(dpy, f, (const FcChar8 *)s, (int)strlen(s), &gi);
    return gi.xOff;
}

static void draw_text(XftFont *f, XftColor *c, int x, int y, const char *s) {
    XftDrawStringUtf8(draw, c, f, x, y, (const FcChar8 *)s, (int)strlen(s));
}

static void draw_text_r(XftFont *f, XftColor *c, int x_right, int y, const char *s) {
    draw_text(f, c, x_right - text_w(f, s), y, s);
}

static void fill(int x, int y, int w, int h, XftColor *c) {
    if (w <= 0 || h <= 0) return;
    XftDrawRect(draw, c, x, y, (unsigned)w, (unsigned)h);
}

static void frame(int x, int y, int w, int h, XftColor *c) {
    fill(x, y, w, 1, c);
    fill(x, y + h - 1, w, 1, c);
    fill(x, y, 1, h, c);
    fill(x + w - 1, y, 1, h, c);
}

static void rrect(int x, int y, int w, int h, int r, XftColor *c) {
    fill(x + r, y, w - 2 * r, h, c);
    fill(x, y + r, w, h - 2 * r, c);
    fill(x + r / 2, y, w - r, r, c);
    fill(x + r / 2, y + h - r, w - r, r, c);
    fill(x, y + r / 2, r, h - r, c);
    fill(x + w - r, y + r / 2, r, h - r, c);
}

static XftColor *btn_bg(int act) {
    if (act == press_act && now_ms() - press_t0 < 130) return &c_accent_d;
    return &c_raised;
}

static void btn(int x, int y, const char *label, int act) {
    int w = text_w(f_tb, label) + 20;
    int h = TBH - 16;
    if (nbuttons < A_NBTN) {
        buttons[nbuttons].x = x; buttons[nbuttons].y = y;
        buttons[nbuttons].w = w; buttons[nbuttons].h = h;
        buttons[nbuttons].act = act;
        nbuttons++;
    }
    rrect(x, y, w, h, 7, btn_bg(act));
    frame(x, y, w, h, &c_border);
    XftColor *tc = (act == press_act && now_ms() - press_t0 < 130) ? &c_fg : &c_fg;
    draw_text(f_tb, tc, x + (w - text_w(f_tb, label)) / 2, y + h / 2 + 4, label);
}

static void human_size(off_t sz, char *buf, size_t n) {
    static const char *u[] = {"B", "K", "M", "G", "T"};
    int i = 0;
    double v = (double)sz;
    while (v >= 1024 && i < 4) { v /= 1024; i++; }
    if (i == 0) snprintf(buf, n, "%lld %s", (long long)sz, u[i]);
    else snprintf(buf, n, "%.1f %s", v, u[i]);
}

static int ent_cmp(const void *a, const void *b) {
    const Ent *x = a, *y = b;
    if (x->is_dir != y->is_dir) return y->is_dir - x->is_dir;
    if (x->is_dir && y->is_dir) return strcoll(x->name, y->name);
    int r = 0;
    if (sort_col == 1) {
        if (x->size < y->size) r = -1;
        else if (x->size > y->size) r = 1;
    } else if (sort_col == 2) {
        if (x->mtime < y->mtime) r = -1;
        else if (x->mtime > y->mtime) r = 1;
    } else {
        r = strcoll(x->name, y->name);
    }
    if (r == 0) r = strcoll(x->name, y->name);
    return r * sort_dir;
}

static void free_ents(void) {
    for (int i = 0; i < nents; i++) free(ents[i].name);
    nents = 0;
    msel_n = 0;
}

static int load_dir(void) {
    DIR *d = opendir(cwd);
    if (!d) { set_status_err("opendir %s: %s", cwd, strerror(errno)); return -1; }
    free_ents();
    if (nents + 2 > capents) {
        capents = (nents + 64) * 2;
        ents = realloc(ents, (size_t)capents * sizeof *ents);
    }
    Ent *e = &ents[nents++];
    memset(e, 0, sizeof *e);
    e->name = strdup("..");
    e->is_dir = 1;

    struct dirent *de;
    while ((de = readdir(d))) {
        if (!strcmp(de->d_name, ".") || !strcmp(de->d_name, "..")) continue;
        if (nents >= capents) {
            capents *= 2;
            ents = realloc(ents, (size_t)capents * sizeof *ents);
        }
        char path[PATH_MAX];
        snprintf(path, sizeof path, "%s/%s", cwd, de->d_name);
        struct stat st;
        if (stat(path, &st) != 0) continue;
        e = &ents[nents++];
        memset(e, 0, sizeof *e);
        e->name = strdup(de->d_name);
        e->is_dir = S_ISDIR(st.st_mode);
        struct stat lst;
        e->is_link = (lstat(path, &lst) == 0 && S_ISLNK(lst.st_mode));
        e->size = st.st_size;
        e->mtime = st.st_mtime;
        e->mode = st.st_mode;
        e->is_text = S_ISREG(st.st_mode) && looks_text(path);
    }
    closedir(d);
    if (nents > 1) qsort(ents + 1, (size_t)(nents - 1), sizeof *ents, ent_cmp);
    hover_row = -1;
    intro_t0 = now_ms();
    if (sel >= nents) sel = nents - 1;
    if (sel < 0 && nents > 0) sel = 0;
    ensure_visible();
    sel_glide_valid = 0;
    mark_dirty();
    return 0;
}

static void resort(void) {
    if (nents > 1) qsort(ents + 1, (size_t)(nents - 1), sizeof *ents, ent_cmp);
    mark_dirty();
}

static void ensure_visible(void) {
    int vis = (height - TBH - HDRH - SBH) / ROWH;
    if (vis < 1) vis = 1;
    if (sel >= 0 && sel < scroll) scroll = sel;
    if (sel >= scroll + vis) scroll = sel - vis + 1;
    if (scroll < 0) scroll = 0;
    int maxs = nents - vis;
    if (scroll > maxs) scroll = maxs > 0 ? maxs : 0;
}

static void ent_path(int idx, char *buf, size_t n) {
    if (idx < 0 || idx >= nents) { snprintf(buf, n, "%s", cwd); return; }
    snprintf(buf, n, "%s/%s", cwd, ents[idx].name);
}

static int msel_has(int i) {
    for (int k = 0; k < msel_n; k++) if (msel[k] == i) return 1;
    return 0;
}

static void msel_add(int i) {
    if (i <= 0 || msel_has(i)) return;
    if (msel_n == msel_cap) {
        msel_cap = msel_cap ? msel_cap * 2 : 16;
        msel = realloc(msel, (size_t)msel_cap * sizeof *msel);
    }
    msel[msel_n++] = i;
}

static void msel_del(int i) {
    for (int k = 0; k < msel_n; k++)
        if (msel[k] == i) { msel[k] = msel[--msel_n]; return; }
}

static void msel_clear(void) { msel_n = 0; }

static int looks_text(const char *path) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return 0;
    unsigned char buf[512];
    ssize_t n = read(fd, buf, sizeof buf);
    close(fd);
    if (n <= 0) return 1;
    int printable = 0;
    for (ssize_t i = 0; i < n; i++) {
        unsigned char c = buf[i];
        if (c == 0) return 0;
        if (c == '\n' || c == '\t' || c == '\r' || (c >= 32 && c < 127) || c >= 128)
            printable++;
    }
    return printable * 10 >= n * 9;
}

static void go_dir(const char *path) {
    if (chdir(path) != 0) { set_status_err("cd: %s", strerror(errno)); return; }
    if (!getcwd(cwd, sizeof cwd)) snprintf(cwd, sizeof cwd, "%s", path);
    sel = nents > 0 ? 0 : -1;
    scroll = 0;
    load_dir();
    set_status("%s", cwd);
}

static void go_up(void) {
    if (!strcmp(cwd, "/")) return;
    char *s = strrchr(cwd, '/');
    if (!s) return;
    if (s == cwd) s[1] = 0;
    else *s = 0;
    sel = 0;
    scroll = 0;
    load_dir();
    set_status("%s", cwd);
}

static void sh_escape(const char *in, char *out, size_t n) {
    size_t o = 0;
    for (const char *p = in; *p && o + 3 < n; p++) {
        if (*p == '"' || *p == '\\' || *p == '$' || *p == '`') out[o++] = '\\';
        out[o++] = *p;
    }
    out[o] = 0;
}

static void spawn_rterm_script(const char *script) {
    pid_t p = fork();
    if (p == 0) {
        setsid();
        execlp("rterm", "rterm", "-e", "/bin/sh", "-c", script, "rfiles", (char *)NULL);
        execlp("rterm", "rterm", (char *)NULL);
        _exit(127);
    }
    if (p < 0) set_status_err("fork: %s", strerror(errno));
}

static void run_cmd_in_rterm(const char *cmd) {
    char script[4096];
    snprintf(script, sizeof script,
             "%s\nrc=$?\nprintf \"\\n[exit %%s] Press Enter to close...\" \"$rc\"\nIFS= read -r _\n",
             cmd);
    spawn_rterm_script(script);
}

static void open_text_in_rterm(const char *path) {
    char esc[PATH_MAX * 2 + 2];
    sh_escape(path, esc, sizeof esc);
    char cmd[4096];
    snprintf(cmd, sizeof cmd, "/bin/cat -- \"%s\"", esc);
    run_cmd_in_rterm(cmd);
}

static void run_file_in_rterm(const char *path) {
    char esc[PATH_MAX * 2 + 2];
    sh_escape(path, esc, sizeof esc);
    char cmd[4096];
    snprintf(cmd, sizeof cmd, "\"%s\"", esc);
    run_cmd_in_rterm(cmd);
}

static void launch_desktop_file(const char *path, const char *cwd_dir) {
    FILE *f = fopen(path, "r");
    if (!f) return;
    char line[2048];
    char exec_line[2048] = "";
    while (fgets(line, sizeof line, f)) {
        if (!strncmp(line, "Exec=", 5)) {
            snprintf(exec_line, sizeof exec_line, "%s", line + 5);
            break;
        }
    }
    fclose(f);
    char *e = exec_line + strlen(exec_line);
    while (e > exec_line && (e[-1] == '\n' || e[-1] == '\r' || e[-1] == ' ' || e[-1] == '\t')) *--e = 0;
    if (!exec_line[0]) return;

    char work[3072];
    snprintf(work, sizeof work, "cd \"%s\" 2>/dev/null || true; ", cwd_dir);
    char *p = exec_line;
    while (*p && strlen(work) < sizeof work - 64) {
        while (*p == ' ' || *p == '\t') p++;
        if (!*p) break;
        if (*p == '%') {
            while (*p && *p != ' ' && *p != '\t') p++;
            continue;
        }
        char *start = p;
        int quote = 0;
        while (*p && (quote || (*p != ' ' && *p != '\t'))) {
            if (*p == '"' || *p == '\'') quote = !quote;
            p++;
        }
        size_t tl = (size_t)(p - start);
        if (strlen(work) + tl + 2 >= sizeof work) break;
        strncat(work, start, tl);
        strncat(work, " ", sizeof work - strlen(work) - 1);
    }
    char *end = work + strlen(work);
    while (end > work && end[-1] == ' ') *--end = 0;
    run_cmd_in_rterm(work);
}

static void open_entry(int idx) {
    if (idx == 0) { go_up(); return; }
    if (idx < 0 || idx >= nents) return;
    char path[PATH_MAX];
    ent_path(idx, path, sizeof path);
    if (ents[idx].is_dir) { go_dir(path); return; }

    size_t nl = strlen(ents[idx].name);
    if (nl > 8 && !strcasecmp(ents[idx].name + nl - 8, ".desktop")) {
        launch_desktop_file(path, cwd);
        return;
    }
    if (ents[idx].mode & S_IXUSR) { run_file_in_rterm(path); return; }
    if (ents[idx].is_text || looks_text(path)) { open_text_in_rterm(path); return; }
    set_status_err("no handler for %s", ents[idx].name);
}

static int nftw_rm(const char *fpath, const struct stat *sb, int tflag, struct FTW *ftwbuf) {
    (void)sb; (void)tflag; (void)ftwbuf;
    return remove(fpath);
}

static void do_delete(const char *path, int is_dir) {
    int rc;
    if (is_dir) rc = nftw(path, nftw_rm, 32, FTW_DEPTH | FTW_PHYS);
    else rc = unlink(path);
    if (rc != 0) set_status_err("delete: %s", strerror(errno));
    else {
        const char *b = strrchr(path, '/');
        set_status("deleted %s", b ? b + 1 : path);
    }
    load_dir();
}

static void delete_selected(void) {
    int m = 0;
    char (*paths)[PATH_MAX] = malloc((size_t)msel_n * sizeof *paths);
    int *dirs = malloc((size_t)msel_n * sizeof *dirs);
    if (!paths || !dirs) { free(paths); free(dirs); return; }
    for (int k = 0; k < msel_n; k++) {
        int idx = msel[k];
        if (idx <= 0 || idx >= nents) continue;
        ent_path(idx, paths[m], sizeof paths[m]);
        dirs[m] = ents[idx].is_dir;
        m++;
    }
    msel_clear();
    int ok = 0;
    for (int j = 0; j < m; j++) {
        int rc = dirs[j] ? nftw(paths[j], nftw_rm, 32, FTW_DEPTH | FTW_PHYS) : unlink(paths[j]);
        if (rc == 0) ok++;
    }
    free(paths);
    free(dirs);
    if (ok == m && m > 0) set_status("deleted %d item%s", m, m == 1 ? "" : "s");
    else if (m > 0) set_status_err("deleted %d of %d items", ok, m);
    load_dir();
}

static void start_paste(void) {
    if (!clip_path[0]) { set_status("clipboard is empty"); return; }
    const char *base = strrchr(clip_path, '/');
    base = base ? base + 1 : clip_path;
    char dst[PATH_MAX];
    snprintf(dst, sizeof dst, "%s/%s", cwd, base);
    if (!strcmp(clip_path, dst)) { set_status("same location"); return; }
    struct stat st;
    if (lstat(dst, &st) == 0) { set_status_err("%s already exists", base); return; }

    if (clip_cut) {
        if (rename(clip_path, dst) == 0) {
            set_status("moved %s", base);
            clip_path[0] = 0; clip_cut = 0;
            load_dir();
            return;
        }
        if (errno != EXDEV) { set_status_err("move: %s", strerror(errno)); return; }
    }

    pid_t p = fork();
    if (p == 0) {
        setsid();
        if (clip_cut) {
            execlp("/bin/sh", "sh", "-c",
                   "cp -a \"$1\" \"$2\" && rm -rf \"$1\"", "rfiles", clip_path, dst, (char *)NULL);
        } else {
            execlp("/bin/sh", "sh", "-c", "cp -a \"$1\" \"$2\"", "rfiles", clip_path, dst, (char *)NULL);
        }
        _exit(127);
    }
    if (p > 0) {
        child_pid = p;
        set_status("pasting %s ...", base);
    } else {
        set_status_err("fork: %s", strerror(errno));
    }
}

static void check_child(void) {
    if (child_pid <= 0) return;
    int st;
    pid_t r = waitpid(child_pid, &st, WNOHANG);
    if (r == 0) { mark_dirty(); return; }
    child_pid = -1;
    if (WIFEXITED(st) && WEXITSTATUS(st) == 0) {
        set_status("paste done");
        if (clip_cut) { clip_path[0] = 0; clip_cut = 0; }
        load_dir();
    } else {
        set_status_err("paste failed");
    }
}

static void copy_sel(int cut) {
    if (sel <= 0) { set_status("select an item first"); return; }
    ent_path(sel, clip_path, sizeof clip_path);
    clip_cut = cut;
    set_status("%s %s", cut ? "cut:" : "copied:", clip_path);
}

static void start_input(int what) {
    mode_input = what;
    input_len = 0;
    input_buf[0] = 0;
    if (what == 1) snprintf(input_title, sizeof input_title, "New folder name:");
    else if (what == 2) {
        snprintf(input_title, sizeof input_title, "Rename to:");
        if (sel > 0) {
            snprintf(input_buf, sizeof input_buf, "%s", ents[sel].name);
            input_len = (int)strlen(input_buf);
            input_rename_idx = sel;
        }
    } else {
        snprintf(input_title, sizeof input_title, "Go to path:");
        snprintf(input_buf, sizeof input_buf, "%s", cwd);
        input_len = (int)strlen(input_buf);
    }
    mark_dirty();
}

static void submit_input(void) {
    if (input_len == 0) { mode_input = 0; mark_dirty(); return; }
    if (mode_input == 3) {
        char path[PATH_MAX];
        if (input_buf[0] == '/') snprintf(path, sizeof path, "%s", input_buf);
        else snprintf(path, sizeof path, "%s/%s", cwd, input_buf);
        struct stat st;
        if (stat(path, &st) == 0 && S_ISDIR(st.st_mode)) {
            mode_input = 0;
            go_dir(path);
        } else set_status_err("not a directory: %s", input_buf);
    } else if (mode_input == 1) {
        char path[PATH_MAX];
        snprintf(path, sizeof path, "%s/%s", cwd, input_buf);
        if (mkdir(path, 0755) == 0) { set_status("created %s", input_buf); load_dir(); }
        else set_status_err("mkdir: %s", strerror(errno));
    } else if (mode_input == 2) {
        if (input_rename_idx > 0 && input_rename_idx < nents) {
            char oldp[PATH_MAX], newp[PATH_MAX];
            ent_path(input_rename_idx, oldp, sizeof oldp);
            snprintf(newp, sizeof newp, "%s/%s", cwd, input_buf);
            if (rename(oldp, newp) == 0) { set_status("renamed to %s", input_buf); load_dir(); }
            else set_status_err("rename: %s", strerror(errno));
        }
    }
    mode_input = 0;
    input_buf[0] = 0; input_len = 0;
    mark_dirty();
}

static void request_delete(void) {
    if (msel_n > 0) {
        confirm_multi = 1;
        mode_confirm = 1;
        confirm_yes = 1;
        mark_dirty();
        return;
    }
    if (sel <= 0) { set_status("select an item first"); return; }
    confirm_multi = 0;
    ent_path(sel, confirm_path, sizeof confirm_path);
    confirm_is_dir = ents[sel].is_dir;
    mode_confirm = 1;
    confirm_yes = 1;
    mark_dirty();
}

static void confirm_dialog_rect(int *bx, int *by, int *bw, int *bh,
                                int *x0, int *y0, int *bwid) {
    *bw = width < 560 ? width - 60 : 500;
    *bh = 160;
    *bx = (width - *bw) / 2;
    *by = (height - *bh) / 2;
    *bwid = 96;
    int gap = 16, total = *bwid * 2 + gap;
    *x0 = *bx + (*bw - total) / 2;
    *y0 = *by + *bh - 56;
}

static void activate_button(int act) {
    press_act = act;
    press_t0 = now_ms();
    switch (act) {
    case A_BACK: case A_UP: go_up(); break;
    case A_HOME: { const char *h = getenv("HOME"); go_dir(h && h[0] ? h : "/"); break; }
    case A_MKDIR: start_input(1); break;
    case A_REN: if (sel > 0) start_input(2); else set_status("select an item first"); break;
    case A_DEL: request_delete(); break;
    case A_COPY: copy_sel(0); break;
    case A_CUT: copy_sel(1); break;
    case A_PASTE: start_paste(); break;
    case A_TEXT:
        if (sel > 0) { char p[PATH_MAX]; ent_path(sel, p, sizeof p); open_text_in_rterm(p); }
        break;
    }
}

static int button_at(int x, int y) {
    for (int i = 0; i < nbuttons; i++)
        if (x >= buttons[i].x && x < buttons[i].x + buttons[i].w &&
            y >= buttons[i].y && y < buttons[i].y + buttons[i].h)
            return buttons[i].act;
    return -1;
}

static int list_top_y(void) { return TBH + HDRH; }
static int list_height(void) { return height - TBH - HDRH - SBH; }

static double row_intro_offset(int idx) {
    long el = now_ms() - intro_t0 - (long)idx * 14;
    if (el >= 170) return 0.0;
    if (el <= 0) el = 0;
    double t = (double)el / 170.0;
    return 22.0 * (1.0 - t);
}

static XftColor *icon_color(const Ent *e) {
    if (e->is_dir) return &c_dir;
    if (e->is_link) return &c_dim;
    const char *n = e->name;
    const char *dot = strrchr(n, '.');
    if (dot) {
        if (!strcasecmp(dot, ".sh") || !strcasecmp(dot, ".c") || !strcasecmp(dot, ".h") ||
            !strcasecmp(dot, ".py") || !strcasecmp(dot, ".rs") || !strcasecmp(dot, ".go") ||
            !strcasecmp(dot, ".js") || !strcasecmp(dot, ".conf") || !strcasecmp(dot, ".cfg") ||
            !strcasecmp(dot, ".toml") || !strcasecmp(dot, ".json") || !strcasecmp(dot, ".xml") ||
            !strcasecmp(dot, ".md") || !strcasecmp(dot, ".txt") || !strcasecmp(dot, ".log"))
            return &c_txt;
        if (!strcasecmp(dot, ".png") || !strcasecmp(dot, ".jpg") || !strcasecmp(dot, ".jpeg") ||
            !strcasecmp(dot, ".gif") || !strcasecmp(dot, ".svg") || !strcasecmp(dot, ".bmp") ||
            !strcasecmp(dot, ".ico") || !strcasecmp(dot, ".webp"))
            return &c_arc;
        if (!strcasecmp(dot, ".zip") || !strcasecmp(dot, ".tar") || !strcasecmp(dot, ".gz") ||
            !strcasecmp(dot, ".xz") || !strcasecmp(dot, ".bz2") || !strcasecmp(dot, ".7z") ||
            !strcasecmp(dot, ".rar") || !strcasecmp(dot, ".qcow2") || !strcasecmp(dot, ".iso"))
            return &c_arc;
    }
    if (e->mode & S_IXUSR) return &c_exe;
    return &c_dim;
}

static char icon_letter(const Ent *e) {
    if (e->is_dir) return 'D';
    const char *n = e->name;
    const char *dot = strrchr(n, '.');
    if (dot && dot[1]) return (char)toupper((unsigned char)dot[1]);
    if (e->mode & S_IXUSR) return 'X';
    return '*';
}

static int icon_kind(const Ent *e) {
    if (e->is_dir) return 0;
    const char *n = e->name;
    const char *dot = strrchr(n, '.');
    if (dot) {
        char ext[16]; snprintf(ext, sizeof ext, "%s", dot);
        if (!strcasecmp(ext, ".png") || !strcasecmp(ext, ".jpg") || !strcasecmp(ext, ".jpeg") ||
            !strcasecmp(ext, ".gif") || !strcasecmp(ext, ".svg") || !strcasecmp(ext, ".bmp") ||
            !strcasecmp(ext, ".ico") || !strcasecmp(ext, ".webp")) return 2;
        if (!strcasecmp(ext, ".zip") || !strcasecmp(ext, ".tar") || !strcasecmp(ext, ".gz") ||
            !strcasecmp(ext, ".xz") || !strcasecmp(ext, ".bz2") || !strcasecmp(ext, ".7z") ||
            !strcasecmp(ext, ".rar") || !strcasecmp(ext, ".qcow2") || !strcasecmp(ext, ".iso")) return 3;
        if (!strcasecmp(ext, ".mp3") || !strcasecmp(ext, ".wav") || !strcasecmp(ext, ".ogg") ||
            !strcasecmp(ext, ".flac") || !strcasecmp(ext, ".m4a") || !strcasecmp(ext, ".opus")) return 6;
        if (!strcasecmp(ext, ".mp4") || !strcasecmp(ext, ".mkv") || !strcasecmp(ext, ".avi") ||
            !strcasecmp(ext, ".webm") || !strcasecmp(ext, ".mov") || !strcasecmp(ext, ".m4v")) return 7;
        if (!strcasecmp(ext, ".pdf")) return 8;
        if (!strcasecmp(ext, ".apk") || !strcasecmp(ext, ".deb") || !strcasecmp(ext, ".rpm") ||
            !strcasecmp(ext, ".pkg.tar.xz") || !strcasecmp(ext, ".apk.tar.gz")) return 9;
        if (!strcasecmp(ext, ".ttf") || !strcasecmp(ext, ".otf") || !strcasecmp(ext, ".woff") ||
            !strcasecmp(ext, ".woff2") || !strcasecmp(ext, ".pcf") || !strcasecmp(ext, ".pcf.gz")) return 10;
        if (!strcasecmp(ext, ".img") || !strcasecmp(ext, ".vmdk") || !strcasecmp(ext, ".vdi") ||
            !strcasecmp(ext, ".raw") || !strcasecmp(ext, ".vhd") || !strcasecmp(ext, ".vhdx")) return 11;
        if (!strcasecmp(ext, ".pem") || !strcasecmp(ext, ".key") || !strcasecmp(ext, ".crt") ||
            !strcasecmp(ext, ".cer") || !strcasecmp(ext, ".p12") || !strcasecmp(ext, ".pfx") ||
            !strcasecmp(ext, ".asc")) return 12;
        if (!strcasecmp(ext, ".sh") || !strcasecmp(ext, ".c") || !strcasecmp(ext, ".h") ||
            !strcasecmp(ext, ".py") || !strcasecmp(ext, ".rs") || !strcasecmp(ext, ".go") ||
            !strcasecmp(ext, ".js") || !strcasecmp(ext, ".conf") || !strcasecmp(ext, ".cfg") ||
            !strcasecmp(ext, ".toml") || !strcasecmp(ext, ".json") || !strcasecmp(ext, ".xml") ||
            !strcasecmp(ext, ".md") || !strcasecmp(ext, ".txt") || !strcasecmp(ext, ".log") ||
            !strcasecmp(ext, ".desktop")) return 1;
    }
    if (e->is_link) return 5;
    if (e->mode & S_IXUSR) return 4;
    return -1;
}

static Pixmap icons[13];
static XftColor *icon_bg[13];
static const char *icon_names[13] = {"dir", "text", "image", "archive", "exec", "link", "audio", "video", "pdf", "pkg", "font", "disk", "key"};
static void load_icons(void) {
    icon_bg[0] = &c_dir; icon_bg[1] = &c_txt; icon_bg[2] = &c_arc; icon_bg[3] = &c_arc;
    icon_bg[4] = &c_exe; icon_bg[5] = &c_dim; icon_bg[6] = &c_dim; icon_bg[7] = &c_dim;
    icon_bg[8] = &c_error; icon_bg[9] = &c_pkg; icon_bg[10] = &c_font;
    icon_bg[11] = &c_disk; icon_bg[12] = &c_key;
    for (int i = 0; i < 13; i++) {
        char path[256]; unsigned int w, h; int x, y; unsigned char *data = NULL;
        snprintf(path, sizeof path, "/usr/share/icons/rezzos/%s.xbm", icon_names[i]);
        if (XReadBitmapFileData(path, &w, &h, &data, &x, &y) == BitmapSuccess && data) {
            icons[i] = XCreatePixmapFromBitmapData(dpy, win, (char *)data, w, h,
                                                  c_fg.pixel, icon_bg[i]->pixel,
                                                  DefaultDepth(dpy, DefaultScreen(dpy)));
            XFree(data);
        }
    }
}

static void draw_badge(int x, int y, const Ent *e) {
    XftColor *ic = icon_color(e);
    rrect(x, y, 18, 18, 5, ic);
    int kind = icon_kind(e);
    if (kind >= 0 && icons[kind]) {
        XCopyArea(dpy, icons[kind], dbuf, gc, 0, 0, 16, 16, x + 1, y + 1);
        return;
    }
    char L[2] = {icon_letter(e), 0};
    int lw = text_w(f_small, L);
    draw_text(f_small, &c_bg, x + (18 - lw) / 2, y + 14, L);
}

static void draw_list_row(int idx, int y) {
    int lx = list_x();
    int rw = width - lx - PAD;
    int xshift = (int)row_intro_offset(idx);
    if (idx == sel) fill(lx - 6, y, rw + 6, ROWH, &c_accent_d);
    else if (msel_has(idx)) {
        fill(lx - 6, y, rw + 6, ROWH, &c_hover);
        fill(lx - 10, y + 4, 3, ROWH - 8, &c_accent);
    } else if (idx == hover_row) fill(lx - 6, y, rw + 6, ROWH, &c_hover);

    const char *name = ents[idx].name;
    if (!strcmp(name, "..")) {
        draw_text(f_list, idx == sel ? &c_fg : &c_dim, lx + xshift, y + ROWH - 9, "..");
        return;
    }

    int x = lx + xshift;
    draw_badge(x, y + 5, &ents[idx]);
    x += 26;

    draw_text(f_list, &c_fg, x, y + ROWH - 9, name);

    char sz[32], mt[32];
    if (ents[idx].is_dir) snprintf(sz, sizeof sz, "-");
    else human_size(ents[idx].size, sz, sizeof sz);
    if (ents[idx].mtime > 0) {
        struct tm tmv;
        localtime_r(&ents[idx].mtime, &tmv);
        strftime(mt, sizeof mt, "%b %d %H:%M", &tmv);
    } else mt[0] = 0;

    XftColor *mc = idx == sel ? &c_fg : &c_dim;
    draw_text_r(f_small, mc, width - PAD - 95, y + ROWH - 9, mt);
    draw_text_r(f_small, mc, width - PAD, y + ROWH - 9, sz);
}

static void draw_sel_cursor(void) {
    if (sel < 0 || sel < scroll) return;
    int vis = list_height() / ROWH;
    if (sel >= scroll + vis) return;
    int target = list_top_y() + (sel - scroll) * ROWH + ROWH / 2;
    if (!sel_glide_valid) { sel_glide = target; sel_glide_valid = 1; }
    sel_glide += (target - sel_glide) * 0.35;
    if (fabs(target - sel_glide) < 0.6) sel_glide = target;
    else mark_dirty();
    int gy = (int)sel_glide;
    fill(list_x() - 10, gy - 7, 3, 14, &c_accent);
}

static void draw_path_bar(int x, int y, int w, int h) {
    fill(x, y, w, h, &c_panel);
    frame(x, y, w, h, &c_border);
    ncrumbs = 0;
    int cx = x + 12;
    int maxx = x + w - 12;
    const char *p = cwd;
    int segstart = 0;
    while (*p && cx < maxx - 8) {
        if (*p == '/') {
            draw_text(f_small, &c_dim, cx, y + h / 2 + 4, "/");
            cx += text_w(f_small, "/") + 2;
            p++;
            segstart = (int)(p - cwd);
            continue;
        }
        const char *start = p;
        while (*p && *p != '/') p++;
        size_t len = (size_t)(p - start);
        char seg[256];
        if (len >= sizeof seg) len = sizeof seg - 1;
        memcpy(seg, start, len);
        seg[len] = 0;
        int sw = text_w(f_small, seg);
        if (cx + sw > maxx) break;
        int is_last = (*p == 0);
        draw_text(f_small, is_last ? &c_accent : &c_fg, cx, y + h / 2 + 4, seg);
        if (ncrumbs < MAX_CRUMBS) {
            crumbs[ncrumbs].x = cx - 2;
            crumbs[ncrumbs].w = sw + 6;
            crumbs[ncrumbs].end = is_last ? (int)strlen(cwd) : (int)(p - cwd);
            ncrumbs++;
        }
        cx += sw + text_w(f_small, "/") + 2;
        segstart = (int)(p - cwd);
    }
    (void)segstart;
}

static void draw_overlay(void) {
    if (!mode_input && !mode_confirm) return;
    fill(0, 0, width, height, &c_bg);
    int bw, bh, bx, by, x0, y0, bwid;
    confirm_dialog_rect(&bx, &by, &bw, &bh, &x0, &y0, &bwid);
    if (mode_input) { bh = 130; by = (height - bh) / 2; }
    rrect(bx, by, bw, bh, 10, &c_panel);
    frame(bx, by, bw, bh, &c_border);


    if (mode_input) {
        draw_text(f_tb, &c_fg, bx + 24, by + 36, input_title);
        int fy = by + 60, fh = 32;
        fill(bx + 24, fy, bw - 48, fh, &c_bg);
        frame(bx + 24, fy, bw - 48, fh, &c_accent);
        draw_text(f_mono, &c_fg, bx + 34, fy + 22, input_buf);
        int cx = bx + 34 + text_w(f_mono, input_buf);
        long blink = (now_ms() / 500) & 1;
        if (blink) fill(cx, fy + 7, 2, fh - 14, &c_accent);
        draw_text(f_small, &c_dim, bx + 24, by + bh - 16, "Enter ok   Esc cancel");
    } else {
        char msg[600];
        if (confirm_multi)
            snprintf(msg, sizeof msg, "Delete %d selected items? This cannot be undone.", msel_n);
        else {
            const char *base = strrchr(confirm_path, '/');
            base = base ? base + 1 : confirm_path;
            snprintf(msg, sizeof msg, "Delete '%s'? This cannot be undone.", base);
        }
        draw_text(f_big, &c_fg, bx + 24, by + 42, "Confirm delete");
        draw_text(f_list, &c_dim, bx + 24, by + 74, msg);
        int gap = 16;
        rrect(x0, y0, bwid, 34, 8, confirm_yes ? &c_accent : &c_panel);
        frame(x0, y0, bwid, 34, &c_border);
        draw_text(f_tb, &c_fg, x0 + (bwid - text_w(f_tb, "No")) / 2, y0 + 22, "No");
        rrect(x0 + bwid + gap, y0, bwid, 34, 8, confirm_yes ? &c_panel : &c_accent);
        frame(x0 + bwid + gap, y0, bwid, 34, &c_border);
        draw_text(f_tb, &c_fg, x0 + bwid + gap + (bwid - text_w(f_tb, "Yes")) / 2, y0 + 22, "Yes");
    }
}

static void draw_sidebar(void) {
    nplaces = 0;
    const char *home = getenv("HOME");
    struct { const char *l; const char *p; } defs[] = {
        {"Home", home && home[0] ? home : "/root"},
        {"File System", "/"},
        {"Host Share", "/mnt/host"},
        {"tmp", "/tmp"},
        {"usr", "/usr"},
        {"var", "/var"},
    };
    int sy = TBH + HDRH + 8;
    for (size_t i = 0; i < sizeof defs / sizeof defs[0] && nplaces < MAX_PLACES; i++) {
        struct stat st;
        if (stat(defs[i].p, &st) != 0 || !S_ISDIR(st.st_mode)) continue;
        char real[PATH_MAX];
        if (!realpath(defs[i].p, real)) snprintf(real, sizeof real, "%s", defs[i].p);
        int active = !strcmp(real, cwd) || !strcmp(defs[i].p, cwd);
        int py = sy + nplaces * 30;
        fill(PAD + 4, py, SIDEBAR_W - 8, 26, active ? &c_accent_d : &c_panel);
        if (active) frame(PAD + 4, py, SIDEBAR_W - 8, 26, &c_accent);
        else frame(PAD + 4, py, SIDEBAR_W - 8, 26, &c_border);
        draw_text(f_list, active ? &c_fg : &c_dim, PAD + 14, py + 18, defs[i].l);
        snprintf(places[nplaces].label, sizeof places[nplaces].label, "%s", defs[i].l);
        snprintf(places[nplaces].path, sizeof places[nplaces].path, "%s", defs[i].p);
        places[nplaces].x = PAD + 4; places[nplaces].y = py;
        places[nplaces].w = SIDEBAR_W - 8; places[nplaces].h = 26;
        nplaces++;
    }
    fill(PAD, TBH + HDRH, SIDEBAR_W - 4, 1, &c_border);
}

static int place_at(int x, int y) {
    for (int i = 0; i < nplaces; i++)
        if (x >= places[i].x && x < places[i].x + places[i].w &&
            y >= places[i].y && y < places[i].y + places[i].h)
            return i;
    return -1;
}

static void crumb_go(int idx) {
    if (idx < 0 || idx >= ncrumbs) return;
    char path[PATH_MAX];
    int end = crumbs[idx].end;
    if (end <= 0) { snprintf(path, sizeof path, "/"); }
    else {
        if (end > (int)strlen(cwd)) end = (int)strlen(cwd);
        memcpy(path, cwd, (size_t)end);
        path[end] = 0;
        if (end > 1 && path[end - 1] == '/') path[end - 1] = 0;
        if (!path[0]) strcpy(path, "/");
    }
    struct stat st;
    if (stat(path, &st) == 0 && S_ISDIR(st.st_mode)) go_dir(path);
}

static void header_click(int x, int y) {
    if (y < TBH || y >= TBH + HDRH) return;
    int col = -1;
    if (x >= hdr_name.x && x < hdr_name.x + hdr_name.w + 40) col = 0;
    else if (x >= hdr_size.x - 60 && x < hdr_size.x + hdr_size.w) col = 1;
    else if (x >= hdr_mtime.x - 80 && x < hdr_mtime.x + hdr_mtime.w) col = 2;
    if (col < 0) return;
    if (sort_col == col) sort_dir = -sort_dir;
    else { sort_col = col; sort_dir = 1; }
    resort();
}

static int animating(void) {
    if (mode_input) return 1;
    if (child_pid > 0) return 1;
    if (press_act >= 0 && now_ms() - press_t0 < 140) return 1;
    if (sel >= 0 && sel_glide_valid) {
        int vis = list_height() / ROWH;
        if (sel >= scroll && sel < scroll + vis) {
            int target = list_top_y() + (sel - scroll) * ROWH + ROWH / 2;
            if (fabs(target - sel_glide) > 0.6) return 1;
        }
    }
    if (now_ms() - intro_t0 < 400) return 1;
    return 0;
}

static void render(void) {
    fill(0, 0, width, height, &c_bg);
    nbuttons = 0;

    int ty = 8;
    int bx = PAD;
    static const struct { const char *l; int a; } tbs[] = {
        {"Back", A_BACK}, {"Up", A_UP}, {"Home", A_HOME}, {"+Dir", A_MKDIR},
        {"Rename", A_REN}, {"Delete", A_DEL}, {"Copy", A_COPY}, {"Cut", A_CUT},
        {"Paste", A_PASTE}, {"Text", A_TEXT},
    };
    for (size_t i = 0; i < sizeof tbs / sizeof tbs[0]; i++) {
        btn(bx, ty, tbs[i].l, tbs[i].a);
        bx += text_w(f_tb, tbs[i].l) + 20 + 7;
    }

    int pathx = bx + 8;
    int pathw = width - pathx - PAD;
    if (pathw < 80) pathw = 80;
    draw_path_bar(pathx, ty + 2, pathw, TBH - 20);

    draw_sidebar();

    int hy = TBH;
    int lx = list_x();
    fill(lx - 10, hy, width - lx + PAD, HDRH, &c_panel);
    XSetForeground(dpy, gc, c_border.pixel);
    XDrawLine(dpy, dbuf, gc, lx - 10, hy + HDRH, width, hy + HDRH);
    char hname[64];
    snprintf(hname, sizeof hname, "Name%s", sort_col == 0 ? (sort_dir > 0 ? " ^" : " v") : "");
    char hsize[64];
    snprintf(hsize, sizeof hsize, "Size%s", sort_col == 1 ? (sort_dir > 0 ? " ^" : " v") : "");
    char hmt[64];
    snprintf(hmt, sizeof hmt, "Modified%s", sort_col == 2 ? (sort_dir > 0 ? " ^" : " v") : "");
    hdr_name.x = lx + 30; hdr_name.w = text_w(f_small, "Name");
    hdr_size.x = width - PAD - 40; hdr_size.w = text_w(f_small, "Size");
    hdr_mtime.x = width - PAD - 135; hdr_mtime.w = text_w(f_small, "Modified");
    draw_text(f_small, sort_col == 0 ? &c_accent : &c_dim, lx + 30, hy + HDRH - 7, hname);
    draw_text_r(f_small, sort_col == 2 ? &c_accent : &c_dim, width - PAD - 95, hy + HDRH - 7, hmt);
    draw_text_r(f_small, sort_col == 1 ? &c_accent : &c_dim, width - PAD, hy + HDRH - 7, hsize);

    int top = list_top_y();
    int lh = list_height();
    int vis = lh / ROWH;
    int end = scroll + vis;
    if (end > nents) end = nents;
    for (int i = scroll; i < end; i++)
        draw_list_row(i, top + (i - scroll) * ROWH);

    if (nents <= 1)
        draw_text(f_list, &c_dim, lx + 22, top + 40, "(empty directory)");

    draw_sel_cursor();

    fill(0, height - SBH, width, SBH, &c_panel);
    XSetForeground(dpy, gc, c_border.pixel);
    XDrawLine(dpy, dbuf, gc, 0, height - SBH, width, height - SBH);

    char sbuf[600];
    if (search_on) {
        snprintf(sbuf, sizeof sbuf, "search: %s_", flt_buf);
        draw_text(f_small, &c_accent, PAD, height - 8, sbuf);
    }
    if (child_pid > 0) {
        static const char spin[] = "|/-\\";
        snprintf(sbuf, sizeof sbuf, "%c  %s", spin[(now_ms() / 120) & 3], status_msg);
    } else {
        snprintf(sbuf, sizeof sbuf, "%s", status_msg);
    }
    draw_text(f_small, status_err ? &c_error : &c_dim, PAD,
              height - SBH + SBH / 2 + 4, sbuf);
    char count[64];
    snprintf(count, sizeof count, "%d items", nents > 0 ? nents - 1 : 0);
    draw_text_r(f_small, &c_dim, width - PAD - 120, height - SBH + SBH / 2 + 4, count);
    const char *hint = "Enter open  Del del  c/x/v  r ren  n dir  g path  F5";
    draw_text_r(f_small, &c_dim, width - PAD, height - SBH + SBH / 2 + 4, hint);

    draw_overlay();
    XCopyArea(dpy, dbuf, win, gc, 0, 0, (unsigned)width, (unsigned)height, 0, 0);
    XFlush(dpy);
}

static void handle_key(XKeyEvent *ev) {
    char buf[64];
    KeySym ks;
    int n = XLookupString(ev, buf, sizeof buf, &ks, NULL);


    if (search_on) {
        if (ks == XK_Escape) { search_on = 0; flt_buf[0] = 0; apply_search(); mark_dirty(); return; }
        if (ks == XK_Return || ks == XK_KP_Enter) { search_on = 0; mark_dirty(); return; }
        if (ks == XK_BackSpace) {
            size_t l = strlen(flt_buf);
            if (l) flt_buf[l - 1] = 0;
            apply_search(); mark_dirty(); return;
        }
        for (int i = 0; i < n; i++) {
            unsigned char c = (unsigned char)buf[i];
            if ((c >= 32 && c < 127) || c >= 128) {
                size_t l = strlen(flt_buf);
                if (l < sizeof flt_buf - 1) { flt_buf[l] = (char)c; flt_buf[l + 1] = 0; }
            }
        }
        apply_search();
        mark_dirty();
        return;
    }

    if (mode_input) {
        if (ks == XK_Escape) { mode_input = 0; input_buf[0] = 0; input_len = 0; mark_dirty(); return; }
        if (ks == XK_Return || ks == XK_KP_Enter) { submit_input(); return; }
        if (ks == XK_BackSpace) {
            if (input_len > 0) input_buf[--input_len] = 0;
            mark_dirty(); return;
        }
        for (int i = 0; i < n; i++) {
            unsigned char c = (unsigned char)buf[i];
            if ((c >= 32 && c < 127) || c >= 128) {
                if (input_len < (int)sizeof input_buf - 1) {
                    input_buf[input_len++] = (char)c;
                    input_buf[input_len] = 0;
                }
            }
        }
        mark_dirty();
        return;
    }

    if (mode_confirm) {
        if (ks == XK_Escape || ks == XK_n || ks == XK_N) { mode_confirm = 0; mark_dirty(); return; }
        if (ks == XK_y || ks == XK_Y || ks == XK_Return) {
            if (confirm_multi) {
                mode_confirm = 0;
                confirm_multi = 0;
                delete_selected();
                return;
            }
            char path[PATH_MAX];
            snprintf(path, sizeof path, "%s", confirm_path);
            int was_dir = confirm_is_dir;
            mode_confirm = 0;
            do_delete(path, was_dir);
            return;
        }
        if (ks == XK_Left) { confirm_yes = 0; mark_dirty(); return; }
        if (ks == XK_Right) { confirm_yes = 1; mark_dirty(); return; }
        mark_dirty();
        return;
    }

    switch (ks) {
    case XK_slash:
        search_on = 1; search_buf[0] = 0; mark_dirty(); break;
    case XK_Down: case XK_j:
        if (sel < nents - 1) { sel++; ensure_visible(); }
        break;
    case XK_Up: case XK_k:
        if (sel > 0) { sel--; ensure_visible(); }
        break;
    case XK_Page_Down:
        sel += list_height() / ROWH - 1;
        if (sel >= nents) sel = nents - 1;
        if (sel < 0) sel = 0;
        ensure_visible();
        break;
    case XK_Page_Up:
        sel -= list_height() / ROWH - 1;
        if (sel < 0) sel = 0;
        ensure_visible();
        break;
    case XK_Home: sel = 0; scroll = 0; break;
    case XK_End: sel = nents > 0 ? nents - 1 : -1; ensure_visible(); break;
    case XK_Return: case XK_KP_Enter:
        if (sel >= 0) open_entry(sel);
        break;
    case XK_BackSpace: go_up(); return;
    case XK_Delete: case XK_KP_Delete: request_delete(); return;
    case XK_F2: if (sel > 0) start_input(2); else set_status("select an item first"); break;
    case XK_F5: load_dir(); set_status("reloaded %s", cwd); break;
    case XK_Escape: status_msg[0] = 0; mark_dirty(); return;
    case XK_g: case XK_G: start_input(3); break;
    case XK_n: case XK_N: start_input(1); break;
    case XK_r: case XK_R: if (sel > 0) start_input(2); else set_status("select an item first"); break;
    case XK_c: copy_sel(0); break;
    case XK_x: copy_sel(1); break;
    case XK_v: start_paste(); break;
    case XK_t: case XK_T:
        if (sel > 0) { char p[PATH_MAX]; ent_path(sel, p, sizeof p); open_text_in_rterm(p); }
        break;
    default:
        if (n > 0) {
            int printable = 1;
            for (int i = 0; i < n; i++) {
                unsigned char c = (unsigned char)buf[i];
                if (c < 32 || c >= 127) { printable = 0; break; }
            }
            if (printable && search_len < (int)sizeof search_buf - 1) {
                for (int i = 0; i < n && search_len < (int)sizeof search_buf - 1; i++)
                    search_buf[search_len++] = buf[i];
                search_buf[search_len] = 0;
                search_t0 = now_ms();
                int found = -1;
                for (int i = 1; i < nents; i++) {
                    if (!strncasecmp(ents[i].name, search_buf, (size_t)search_len)) {
                        found = i;
                        break;
                    }
                }
                if (found >= 0) {
                    sel = found;
                    ensure_visible();
                    sel_glide_valid = 0;
                    set_status("/%s", search_buf);
                } else {
                    set_status_err("no match: /%s", search_buf);
                }
            }
        }
        break;
    }
    mark_dirty();
}

static void alloc_color(XftColor *dst, const char *name) {
    if (!XftColorAllocName(dpy, DefaultVisual(dpy, screen),
                           DefaultColormap(dpy, screen), name, dst)) {
        fprintf(stderr, "rfiles: cannot allocate colour %s\n", name);
        exit(1);
    }
}

int main(int argc, char **argv) {
    (void)argc;
    if (!getcwd(cwd, sizeof cwd)) strcpy(cwd, "/");
    if (argc > 1) {
        struct stat st;
        if (stat(argv[1], &st) == 0 && S_ISDIR(st.st_mode) &&
            chdir(argv[1]) == 0 && getcwd(cwd, sizeof cwd)) {}
    } else {
        const char *home = getenv("HOME");
        if (home && home[0]) {
            struct stat st;
            if (stat(home, &st) == 0 && S_ISDIR(st.st_mode) &&
                chdir(home) == 0 && getcwd(cwd, sizeof cwd)) {}
        }
    }

    dpy = XOpenDisplay(NULL);
    if (!dpy) { fprintf(stderr, "rfiles: cannot open display\n"); return 1; }
    screen = DefaultScreen(dpy);
    width = DisplayWidth(dpy, screen);
    height = DisplayHeight(dpy, screen);
    if (width < 640) width = 640;
    if (height < 380) height = 380;
    if (width > 1200) width = 1200;
    if (height > 800) height = 800;

    int rx = DisplayWidth(dpy, screen), ry = DisplayHeight(dpy, screen);
    int wx = (rx - width) / 2, wy = (ry - height) / 2;
    if (wx < 0) wx = 0;
    if (wy < 0) wy = 0;

    win = XCreateSimpleWindow(dpy, RootWindow(dpy, screen), wx, wy,
                              (unsigned)width, (unsigned)height, 0, 0, 0);
    XSelectInput(dpy, win, ExposureMask | KeyPressMask | ButtonPressMask |
                           StructureNotifyMask | FocusChangeMask |
                           PointerMotionMask);
    XStoreName(dpy, win, "rfiles");
    XClassHint ch = {"rfiles", "Rfiles"};
    XSetClassHint(dpy, win, &ch);
    {
        Atom op = XInternAtom(dpy, "_NET_WM_WINDOW_OPACITY", False);
        unsigned long opv = 0xCC000000UL;
        XChangeProperty(dpy, win, op, XA_CARDINAL, 32, PropModeReplace,
                        (unsigned char *)&opv, 1);
    }
    XMapWindow(dpy, win);

    dbuf = XCreatePixmap(dpy, win, (unsigned)width, (unsigned)height,
                         DefaultDepth(dpy, screen));
    gc = XCreateGC(dpy, dbuf, 0, NULL);
    draw = XftDrawCreate(dpy, dbuf, DefaultVisual(dpy, screen),
                         DefaultColormap(dpy, screen));
    if (!draw) { fprintf(stderr, "rfiles: cannot create drawable\n"); return 1; }

    f_tb = XftFontOpenName(dpy, screen, "Sans-10:bold");
    f_list = XftFontOpenName(dpy, screen, "Sans-11");
    f_small = XftFontOpenName(dpy, screen, "Sans-10");
    f_mono = XftFontOpenName(dpy, screen, "monospace-12");
    f_big = XftFontOpenName(dpy, screen, "Sans-13:bold");
    if (!f_list) f_list = XftFontOpenName(dpy, screen, "fixed");
    if (!f_list) { fprintf(stderr, "rfiles: no fonts\n"); return 1; }
    if (!f_tb) f_tb = f_list;
    if (!f_small) f_small = f_list;
    if (!f_mono) f_mono = f_small;
    if (!f_big) f_big = f_tb;

    alloc_color(&c_bg, COL_BG);
    alloc_color(&c_panel, COL_PANEL);
    alloc_color(&c_raised, COL_RAISED);
    alloc_color(&c_hover, COL_HOVER);
    alloc_color(&c_border, COL_BORDER);
    alloc_color(&c_fg, COL_FG);
    alloc_color(&c_dim, COL_DIM);
    alloc_color(&c_accent, COL_ACCENT);
    alloc_color(&c_accent_d, COL_ACCENT_D);
    alloc_color(&c_error, COL_ERROR);
    alloc_color(&c_dir, COL_DIR);
    alloc_color(&c_txt, COL_TXT);
    alloc_color(&c_exe, COL_EXE);
    alloc_color(&c_arc, COL_ARC);
    alloc_color(&c_pkg, COL_PKG);
    alloc_color(&c_font, COL_FONT);
    alloc_color(&c_disk, COL_DISK);
    alloc_color(&c_key, COL_KEY);
    load_icons();

    set_status("%s", "rfiles - file manager");
    load_dir();

    int last_click_row = -1;
    long last_click_ms = 0;

    for (;;) {
        struct timeval tv = {0, TICK_MS * 1000};
        fd_set fds;
        FD_ZERO(&fds);
        FD_SET(ConnectionNumber(dpy), &fds);
        select(ConnectionNumber(dpy) + 1, &fds, NULL, NULL, &tv);

        while (XPending(dpy)) {
            XEvent e;
            XNextEvent(dpy, &e);
            switch (e.type) {
            case KeyPress:
                handle_key(&e.xkey);
                break;
            case Expose:
                mark_dirty();
                break;
            case ConfigureNotify:
                if (e.xconfigure.width != width || e.xconfigure.height != height) {
                    width = e.xconfigure.width;
                    height = e.xconfigure.height;
                    if (width < 560) width = 560;
                    if (height < 380) height = 380;
                    XFreePixmap(dpy, dbuf);
                    dbuf = XCreatePixmap(dpy, win, (unsigned)width,
                                         (unsigned)height, DefaultDepth(dpy, screen));
                    XFreeGC(dpy, gc);
                    gc = XCreateGC(dpy, dbuf, 0, NULL);
                    XftDrawDestroy(draw);
                    draw = XftDrawCreate(dpy, dbuf, DefaultVisual(dpy, screen),
                                         DefaultColormap(dpy, screen));
                    if (!draw) { fprintf(stderr, "rfiles: drawable lost\n"); return 1; }
                    ensure_visible();
                }
                mark_dirty();
                break;
            case MotionNotify: {
                int mx = e.xmotion.x;
                int ly = e.xmotion.y - list_top_y();
                int row = ly >= 0 ? scroll + ly / ROWH : -1;
                int nr = (row >= 0 && row < nents && mx >= list_x() - 6) ? row : -1;
                if (nr != hover_row) { hover_row = nr; mark_dirty(); }
                break;
            }
            case ButtonPress:
                if (e.xbutton.button != Button1) break;
                if (mode_confirm) {
                    int bx, by, bw, bh, x0, y0, bwid;
                    confirm_dialog_rect(&bx, &by, &bw, &bh, &x0, &y0, &bwid);
                    int gap = 16;
                    int x = e.xbutton.x, y = e.xbutton.y;
                    if (y >= y0 && y < y0 + 34) {
                        if (x >= x0 && x < x0 + bwid) {
                            mode_confirm = 0;
                            mark_dirty();
                        } else if (x >= x0 + bwid + gap && x < x0 + 2 * bwid + gap) {
                            if (confirm_multi) {
                                mode_confirm = 0;
                                confirm_multi = 0;
                                delete_selected();
                                break;
                            }
                            char path[PATH_MAX];
                            snprintf(path, sizeof path, "%s", confirm_path);
                            int was_dir = confirm_is_dir;
                            mode_confirm = 0;
                            do_delete(path, was_dir);
                        }
                    } else {
                        mode_confirm = 0;
                        mark_dirty();
                    }
                    break;
                }
                if (mode_input) break;
                {
                    int x = e.xbutton.x, y = e.xbutton.y;
                    if (y >= 6 && y < TBH) {
                        int hit = 0;
                        for (int i = 0; i < ncrumbs; i++) {
                            if (x >= crumbs[i].x && x < crumbs[i].x + crumbs[i].w) {
                                crumb_go(i);
                                hit = 1;
                                break;
                            }
                        }
                        if (hit) break;
                    }
                    if (y >= TBH && y < TBH + HDRH) { header_click(x, y); break; }
                    if (x < list_x() - 6 && y >= list_top_y() && y < height - SBH) {
                        int pi = place_at(x, y);
                        if (pi >= 0) go_dir(places[pi].path);
                        break;
                    }
                    int act = button_at(x, y);
                    if (act >= 0) { activate_button(act); break; }
                    if (y >= list_top_y() && y < height - SBH) {
                        int row = scroll + (y - list_top_y()) / ROWH;
                        long now = now_ms();
                        if (row >= 0 && row < nents) {
                            unsigned int mstate = e.xbutton.state;
                            if (mstate & ControlMask) {
                                sel = row;
                                if (msel_has(row)) msel_del(row); else msel_add(row);
                                last_click_row = -1;
                            } else if ((mstate & ShiftMask) && sel >= 0) {
                                int a = sel < row ? sel : row;
                                int b = sel < row ? row : sel;
                                for (int i = a; i <= b; i++) msel_add(i);
                                sel = row;
                                last_click_row = -1;
                            } else {
                                msel_clear();
                                if (row == last_click_row && now - last_click_ms < 450) {
                                    sel = row;
                                    open_entry(row);
                                    last_click_row = -1;
                                } else {
                                    sel = row;
                                    last_click_row = row;
                                    last_click_ms = now;
                                }
                            }
                            ensure_visible();
                        }
                    }
                }
                break;
            }
        }
        check_child();
        if (search_len && now_ms() - search_t0 > 900) {
            search_len = 0;
            search_buf[0] = 0;
            mark_dirty();
        }
        if (dirty || animating()) {
            render();
            dirty = 0;
        }
    }
    return 0;
}
