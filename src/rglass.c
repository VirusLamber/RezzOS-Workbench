#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/Xatom.h>
#include <X11/extensions/Xcomposite.h>
#define GL_GLEXT_PROTOTYPES
#include <GL/gl.h>
#include <GL/glext.h>
#include <GL/glx.h>
#include <GL/glxext.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <sys/select.h>
#include <unistd.h>

#define MAXW 64
#define RAD 12.0f

static PFNGLXBINDTEXIMAGEEXTPROC pfnBindTex = NULL;
static PFNGLXRELEASETEXIMAGEEXTPROC pfnReleaseTex = NULL;

typedef struct {
    Window win;
    Pixmap pm;
    GLuint tex;
    int x, y, w, h;
    int opacity;
    int dead;
} WEnt;

static Display *dpy;
static Window root;
static int scr, dw, dh;
static GLXContext glc;
static GLXWindow glxwin;
static GLuint fbo, fbo_tex, blur_fbo[2], blur_tex[2];
static int fbw, fbh;
static WEnt wins[MAXW];
static int nwins;
static GLuint prog_blur, prog_win, prog_plain, vbo;
static GLint u_blur_tex, u_blur_dir;
static GLint u_win_tex, u_win_res, u_win_op, u_win_rad;
static Atom opacity_atom;

static const char *vs_src =
"#version 120\n"
"attribute vec2 p; attribute vec2 t; varying vec2 v_t;\n"
"void main(){ v_t=t; gl_Position=vec4(p,0.,1.); }\n";

static const char *fs_plain_src =
"#version 120\n"
"varying vec2 v_t; uniform sampler2D tex;\n"
"void main(){ gl_FragColor = texture2D(tex, v_t); }\n";

static const char *fs_blur_src =
"#version 120\n"
"varying vec2 v_t; uniform sampler2D tex; uniform vec2 dir;\n"
"void main(){\n"
" vec4 c=texture2D(tex,v_t)*0.227027;\n"
" c+=texture2D(tex,v_t+dir*1.384615)*0.316216;\n"
" c+=texture2D(tex,v_t-dir*1.384615)*0.316216;\n"
" c+=texture2D(tex,v_t+dir*3.230769)*0.070270;\n"
" c+=texture2D(tex,v_t-dir*3.230769)*0.070270;\n"
" gl_FragColor=c;\n"
"}\n";

static const char *fs_win_src =
"#version 120\n"
"varying vec2 v_t; uniform sampler2D tex; uniform vec2 res;\n"
"uniform float opacity; uniform float radius;\n"
"void main(){\n"
" vec2 px = v_t * res;\n"
" vec2 b = vec2(radius);\n"
" vec2 q = abs(px - res*0.5) - (res*0.5 - b);\n"
" float d = length(max(q, vec2(0.))) - b.x;\n"
" float a = 1.0 - smoothstep(-1.0, 1.0, d);\n"
" if (a <= 0.001) discard;\n"
" gl_FragColor = vec4(texture2D(tex, v_t).rgb, opacity * a);\n"
"}\n";

static GLuint compile(GLenum type, const char *src) {
    GLuint s = glCreateShader(type);
    glShaderSource(s, 1, &src, NULL);
    glCompileShader(s);
    GLint ok; glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) { char l[512]; glGetShaderInfoLog(s, 512, NULL, l); fprintf(stderr, "shader: %s\n", l); exit(1); }
    return s;
}

static GLuint program(const char *fs) {
    GLuint p = glCreateProgram();
    glAttachShader(p, compile(GL_VERTEX_SHADER, vs_src));
    glAttachShader(p, compile(GL_FRAGMENT_SHADER, fs));
    glLinkProgram(p);
    GLint ok; glGetProgramiv(p, GL_LINK_STATUS, &ok);
    if (!ok) { char l[512]; glGetProgramInfoLog(p, 512, NULL, l); fprintf(stderr, "link: %s\n", l); exit(1); }
    return p;
}

static void make_fbo(int w, int h, GLuint *f, GLuint *t) {
    glGenFramebuffers(1, f);
    glGenTextures(1, t);
    glBindTexture(GL_TEXTURE_2D, *t);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glBindFramebuffer(GL_FRAMEBUFFER, *f);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, *t, 0);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
}

static void fbo_resize(void) {
    fbw = dw / 2; fbh = dh / 2;
    if (fbw < 2) fbw = 2; if (fbh < 2) fbh = 2;
    make_fbo(fbw, fbh, &fbo, &fbo_tex);
    make_fbo(fbw / 2, fbh / 2, &blur_fbo[0], &blur_tex[0]);
    make_fbo(fbw / 2, fbh / 2, &blur_fbo[1], &blur_tex[1]);
}

static int opacity_of(Window w) {
    Atom actual; int fmt; unsigned long n, after; unsigned char *d = NULL;
    if (XGetWindowProperty(dpy, w, opacity_atom, 0, 1, False, XA_CARDINAL,
                           &actual, &fmt, &n, &after, &d) == Success && d && n >= 1) {
        unsigned long v = *(unsigned long *)d;
        XFree(d);
        if (v && v != 0xFFFFFFFFUL) return (int)(v >> 24);
    }
    return 255;
}

static void rescan(void) {
    Window r, p, *ch = NULL; unsigned int n = 0;
    nwins = 0;
    if (!XQueryTree(dpy, root, &r, &p, &ch, &n)) return;
    for (unsigned int i = 0; i < n && nwins < MAXW; i++) {
        XWindowAttributes a;
        if (!XGetWindowAttributes(dpy, ch[i], &a)) continue;
        if (a.map_state != IsViewable || a.width < 2 || a.height < 2) continue;
        WEnt *e = &wins[nwins];
        memset(e, 0, sizeof *e);
        e->win = ch[i]; e->x = a.x; e->y = a.y; e->w = a.width; e->h = a.height;
        e->opacity = opacity_of(ch[i]);
        e->pm = XCompositeNameWindowPixmap(dpy, ch[i]);
        if (!e->pm) continue;
        XCompositeRedirectWindow(dpy, ch[i], CompositeRedirectAutomatic);
        nwins++;
    }
    XFree(ch);
}

static void upload_textures(void) {
    for (int i = 0; i < nwins; i++) {
        WEnt *e = &wins[i];
        XWindowAttributes a;
        if (!XGetWindowAttributes(dpy, e->win, &a) || a.map_state != IsViewable) { e->dead = 1; continue; }
        e->x = a.x; e->y = a.y; e->w = a.width; e->h = a.height;
        e->opacity = opacity_of(e->win);
        Pixmap npm = XCompositeNameWindowPixmap(dpy, e->win);
        if (!npm) { e->dead = 1; continue; }
        if (e->pm && e->pm != npm) XFreePixmap(dpy, e->pm);
        e->pm = npm;
        if (!e->tex) glGenTextures(1, &e->tex);
        glBindTexture(GL_TEXTURE_2D, e->tex);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glEnable(GL_TEXTURE_2D);
        int bound = 0;
        if (pfnBindTex) {
            pfnBindTex(dpy, e->pm, GLX_FRONT_LEFT_EXT, NULL);
            bound = 1;
        }
        if (!bound) {
            XImage *xi = XGetImage(dpy, e->pm, 0, 0, e->w, e->h, AllPlanes, ZPixmap);
            if (xi) {
                int bpp = xi->bits_per_pixel / 8;
                glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, xi->width, xi->height, 0,
                             bpp == 4 ? GL_BGRA : GL_BGR, GL_UNSIGNED_BYTE, xi->data);
                XDestroyImage(xi);
            }
        }
        if (bound && pfnReleaseTex) pfnReleaseTex(dpy, e->pm, GLX_FRONT_LEFT_EXT);
    }
}

static void draw_quad(float x, float y, float w, float h) {
    float X0 = 2.f*x/dw - 1.f, X1 = 2.f*(x+w)/dw - 1.f;
    float Y0 = 1.f - 2.f*y/dh, Y1 = 1.f - 2.f*(y+h)/dh;
    float v[] = {X0,Y0, 0,0,  X1,Y0, 1,0,  X0,Y1, 0,1,  X1,Y1, 1,1};
    glBindBuffer(GL_ARRAY_BUFFER, vbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof v, v, GL_STREAM_DRAW);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
}

static void render(void) {
    fprintf(stderr,"R1");
    upload_textures();

    fprintf(stderr,"R2");
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    glViewport(0, 0, fbw, fbh);
    glClearColor(0.09f, 0.10f, 0.11f, 1.f);
    glClear(GL_COLOR_BUFFER_BIT);
    glDisable(GL_BLEND);
    glUseProgram(prog_plain);
    glUniform1i(glGetUniformLocation(prog_plain, "tex"), 0);
    glActiveTexture(GL_TEXTURE0);
    float sx = (float)fbw/dw, sy = (float)fbh/dh;
    for (int i = 0; i < nwins; i++) {
        WEnt *e = &wins[i];
        if (e->dead || !e->tex) continue;
        glBindTexture(GL_TEXTURE_2D, e->tex);
        draw_quad(e->x*sx, e->y*sy, e->w*sx, e->h*sy);
    }
    glFinish();

    glUseProgram(prog_blur);
    glUniform1i(u_blur_tex, 0);
    glBindFramebuffer(GL_FRAMEBUFFER, blur_fbo[0]);
    glViewport(0, 0, fbw/2, fbh/2);
    glBindTexture(GL_TEXTURE_2D, fbo_tex);
    glUniform2f(u_blur_dir, 1.f/(fbw/2), 0.f);
    draw_quad(0, 0, fbw/2, fbh/2);
    glBindFramebuffer(GL_FRAMEBUFFER, blur_fbo[1]);
    glBindTexture(GL_TEXTURE_2D, blur_tex[0]);
    glUniform2f(u_blur_dir, 0.f, 1.f/(fbh/2));
    draw_quad(0, 0, fbw/2, fbh/2);

    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glViewport(0, 0, dw, dh);
    glUseProgram(prog_plain);
    glBindTexture(GL_TEXTURE_2D, blur_tex[1]);
    draw_quad(0, 0, dw, dh);

    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glUseProgram(prog_win);
    glUniform1i(u_win_tex, 0);
    glUniform2f(u_win_res, (float)dw, (float)dh);
    glUniform1f(u_win_rad, RAD);
    for (int i = 0; i < nwins; i++) {
        WEnt *e = &wins[i];
        if (e->dead || !e->tex) continue;
        glUniform1f(u_win_op, e->opacity / 255.f);
        glBindTexture(GL_TEXTURE_2D, e->tex);
        draw_quad(e->x, e->y, e->w, e->h);
    }
    glXSwapBuffers(dpy, glxwin);
}

int main(void) {
    fprintf(stderr,"S0");
    dpy = XOpenDisplay(NULL);
    if (!dpy) { fprintf(stderr, "rglass: no display\n"); return 1; }
    scr = DefaultScreen(dpy);
    root = RootWindow(dpy, scr);
    dw = DisplayWidth(dpy, scr); dh = DisplayHeight(dpy, scr);
    opacity_atom = XInternAtom(dpy, "_NET_WM_WINDOW_OPACITY", False);

    int attr[] = {GLX_RGBA, GLX_DOUBLEBUFFER, GLX_RED_SIZE, 8, GLX_GREEN_SIZE, 8,
                  GLX_BLUE_SIZE, 8, GLX_ALPHA_SIZE, 8, GLX_DEPTH_SIZE, 0, None};
    XVisualInfo *vi = glXChooseVisual(dpy, scr, attr);
    if (!vi) { fprintf(stderr, "rglass: no glx visual\n"); return 1; }
    fprintf(stderr,"S1");
    glc = glXCreateContext(dpy, vi, NULL, GL_TRUE);
    if (!glc) { fprintf(stderr, "rglass: no glx context\n"); return 1; }
    glxwin = glXCreateWindow(dpy, vi, root, NULL);
    fprintf(stderr,"S2 %p");
    if (!glXMakeCurrent(dpy, glxwin, glc)) { fprintf(stderr, "rglass: glx makecurrent failed\n"); return 1; }

    pfnBindTex = (PFNGLXBINDTEXIMAGEEXTPROC)glXGetProcAddress((const GLubyte *)"glXBindTexImageEXT");
    pfnReleaseTex = (PFNGLXRELEASETEXIMAGEEXTPROC)glXGetProcAddress((const GLubyte *)"glXReleaseTexImageEXT");

    fprintf(stderr,"S3");
    prog_blur = program(fs_blur_src);
    prog_win = program(fs_win_src);
    prog_plain = program(fs_plain_src);
    glGenBuffers(1, &vbo);
    glBindBuffer(GL_ARRAY_BUFFER, vbo);

    fprintf(stderr,"S4");
    fbo_resize();
    u_blur_tex = glGetUniformLocation(prog_blur, "tex");
    u_blur_dir = glGetUniformLocation(prog_blur, "dir");
    u_win_tex = glGetUniformLocation(prog_win, "tex");
    u_win_res = glGetUniformLocation(prog_win, "res");
    u_win_op = glGetUniformLocation(prog_win, "opacity");
    u_win_rad = glGetUniformLocation(prog_win, "radius");

    glEnableVertexAttribArray(0);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 16, (void *)0);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 16, (void *)8);

    XSelectInput(dpy, root, SubstructureNotifyMask | SubstructureRedirectMask);
    fprintf(stderr,"S5");
    rescan();
    fprintf(stderr,"S6 nwins=%d");
    render();

    for (;;) {
        struct timeval tv = {0, 33000};
        fd_set fds; FD_ZERO(&fds); FD_SET(ConnectionNumber(dpy), &fds);
        select(ConnectionNumber(dpy) + 1, &fds, NULL, NULL, &tv);
        while (XPending(dpy)) {
            XEvent xe; XNextEvent(dpy, &xe);
            if (xe.type == MapNotify || xe.type == UnmapNotify || xe.type == ConfigureNotify ||
                xe.type == DestroyNotify || xe.type == ReparentNotify)
                rescan();
        }
        render();
    }
    return 0;
}
