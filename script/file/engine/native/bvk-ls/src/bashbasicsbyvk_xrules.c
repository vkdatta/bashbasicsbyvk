/* The exclude list (xl) for the = and == filters, in C.
 * Same kinds and the same meaning as the shell matcher (_xe_hit, bashbasicsbyvk_exclude.sh) and the python one
 * (xl_hit in the old recursive scan), so every engine hides exactly the same files and folders:
 *   file rules    filename · filename-contains · filename-starts · filename-ends · filepath
 *   folder rules  foldername · foldername-contains · foldername-starts · foldername-ends · dirpath
 * A rule line is "<kind> <value>"; "!<kind> ..." is switched off, "#..." is a comment. */
#define _GNU_SOURCE
#include "bashbasicsbyvk_bvk.h"

#include <ctype.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

enum {
    X_FILENAME, X_FN_CONT, X_FN_START, X_FN_END, X_FILEPATH,
    X_FOLDERNAME, X_FD_CONT, X_FD_START, X_FD_END, X_DIRPATH,
    X_NONE
};

static int kind_of(const char *k, size_t n) {
    static const struct { const char *s; int k; } t[] = {
        {"filename", X_FILENAME}, {"filename-contains", X_FN_CONT}, {"filename-starts", X_FN_START},
        {"filename-ends", X_FN_END}, {"filepath", X_FILEPATH}, {"foldername", X_FOLDERNAME},
        {"foldername-contains", X_FD_CONT}, {"foldername-starts", X_FD_START},
        {"foldername-ends", X_FD_END}, {"dirpath", X_DIRPATH}};
    for (size_t i = 0; i < sizeof t / sizeof *t; i++)
        if (strlen(t[i].s) == n && memcmp(t[i].s, k, n) == 0) return t[i].k;
    return X_NONE;
}

static void add_rule(xrules_t *x, int kind, const char *v, size_t vl) {
    if (x->n == x->cap) {
        x->cap = x->cap ? x->cap * 2 : 16;
        x->r = xrealloc(x->r, x->cap * sizeof *x->r);
    }
    xrule_t *r = &x->r[x->n++];
    memset(r, 0, sizeof *r);
    r->kind = kind;
    const char *home = getenv("HOME");
    if (!home) home = "";
    if ((kind == X_FILEPATH || kind == X_DIRPATH) && vl > 0 && v[0] == '~') {
        size_t hl = strlen(home);
        r->v = xmalloc(hl + vl + 1);
        memcpy(r->v, home, hl);
        memcpy(r->v + hl, v + 1, vl - 1);
        r->vl = hl + vl - 1;
    } else {
        r->v = xmalloc(vl + 1);
        memcpy(r->v, v, vl);
        r->vl = vl;
    }
    r->v[r->vl] = 0;
    if (kind == X_DIRPATH) /* "/a/b/" and "/a/b" are the same folder */
        while (r->vl > 0 && r->v[r->vl - 1] == '/') r->v[--r->vl] = 0;
    if (kind == X_FOLDERNAME) {
        r->nl = vl + 2;
        r->needle = xmalloc(r->nl + 1);
        r->needle[0] = '/';
        memcpy(r->needle + 1, v, vl);
        r->needle[vl + 1] = '/';
        r->needle[r->nl] = 0;
    }
    if (kind == X_FD_CONT || kind == X_FD_START || kind == X_FD_END) x->has_dirpart = true;
}

static void load_file(xrules_t *x, const char *file) {
    FILE *f = fopen(file, "rb");
    if (!f) return;
    char *line = NULL;
    size_t cap = 0;
    ssize_t len;
    while ((len = getline(&line, &cap, f)) >= 0) {
        char *s = line, *e = line + len;
        while (s < e && isspace((unsigned char)*s)) s++;
        while (e > s && isspace((unsigned char)e[-1])) e--;
        if (s == e || *s == '#' || *s == '!') continue;
        char *k = s;
        while (s < e && !isspace((unsigned char)*s)) s++;
        size_t kl = (size_t)(s - k);
        while (s < e && isspace((unsigned char)*s)) s++;
        if (s == e) continue; /* kind without a value */
        char kb[40];
        if (kl >= sizeof kb) continue;
        for (size_t i = 0; i < kl; i++) kb[i] = (char)tolower((unsigned char)k[i]);
        int kind = kind_of(kb, kl);
        if (kind == X_NONE) continue; /* an unknown kind never matches (shell and python agree) */
        add_rule(x, kind, s, (size_t)(e - s));
    }
    free(line);
    fclose(f);
}

void xr_load(xrules_t *x, const char *files) {
    memset(x, 0, sizeof *x);
    if (!files || !*files) return;
    char *copy = strdup(files);
    if (!copy) return;
    for (char *p = copy, *nx; p && *p; p = nx) {
        nx = strchr(p, '\n');
        if (nx) *nx++ = 0;
        if (*p) load_file(x, p);
    }
    free(copy);
}

/* one folder name against one folder-name rule */
static bool seg_hit(int kind, const char *s, size_t sl, const char *v, size_t vl) {
    switch (kind) {
    case X_FD_CONT: return vl == 0 || (sl >= vl && memmem(s, sl, v, vl) != NULL);
    case X_FD_START: return sl >= vl && memcmp(s, v, vl) == 0;
    case X_FD_END: return sl >= vl && memcmp(s + sl - vl, v, vl) == 0;
    }
    return false;
}

bool xr_hit(const xrules_t *x, const char *p, int isdir, bool folders_only) {
    if (x->n == 0) return false;
    size_t pl = strlen(p);
    const char *bn = p;
    for (const char *q = p; *q; q++)
        if (*q == '/') bn = q + 1;
    size_t bl = (size_t)(p + pl - bn);

    /* The folder names the foldername-* rules look at are the ones ABOVE the path, plus the path's own name when it is
     * a folder. The names above never need a stat(); the own name does, so it is only looked at (and stat() only called)
     * when that name itself matches the rule. A path with no "/" at all counts as a folder name itself (as python did). */
    bool has_slash = bn != p;
    size_t dl = has_slash ? (size_t)(bn - p) - 1 : pl; /* the part above: up to the last "/" */
    for (size_t i = 0; i < x->n; i++) {
        const xrule_t *r = &x->r[i];
        switch (r->kind) {
        case X_FOLDERNAME: /* "/v/" inside p + "/" */
            if (memmem(p, pl, r->needle, r->nl) != NULL) return true;
            if (pl + 1 >= r->nl && memcmp(p + pl + 1 - r->nl, r->needle, r->nl - 1) == 0) return true;
            break;
        case X_DIRPATH: /* (p + "/") starts with value + "/" */
            if (pl >= r->vl && memcmp(p, r->v, r->vl) == 0 && (p[r->vl] == '/' || p[r->vl] == 0)) return true;
            break;
        case X_FD_CONT:
        case X_FD_START:
        case X_FD_END: {
            for (size_t a = 0; a < dl;) {
                size_t b = a;
                while (b < dl && p[b] != '/') b++;
                if (b > a && seg_hit(r->kind, p + a, b - a, r->v, r->vl)) return true;
                a = b + 1;
            }
            if (has_slash && bl > 0 && seg_hit(r->kind, bn, bl, r->v, r->vl)) {
                if (isdir < 0) {
                    struct stat st;
                    isdir = (stat(p, &st) == 0 && S_ISDIR(st.st_mode)) ? 1 : 0;
                }
                if (isdir) return true;
            }
            break;
        }
        default:
            if (folders_only) break;
            switch (r->kind) {
            case X_FILENAME: if (bl == r->vl && memcmp(bn, r->v, bl) == 0) return true; break;
            case X_FN_CONT: if (r->vl == 0 || (bl >= r->vl && memmem(bn, bl, r->v, r->vl) != NULL)) return true; break;
            case X_FN_START: if (bl >= r->vl && memcmp(bn, r->v, r->vl) == 0) return true; break;
            case X_FN_END: if (bl >= r->vl && memcmp(bn + bl - r->vl, r->v, r->vl) == 0) return true; break;
            case X_FILEPATH: if (pl == r->vl && memcmp(p, r->v, pl) == 0) return true; break;
            }
        }
    }
    return false;
}

/* ---- name matching ---------------------------------------------------- */

bool is_ascii_str(const char *s) {
    for (; *s; s++)
        if ((unsigned char)*s >= 0x80) return false;
    return true;
}

bool name_match(const char *nm, size_t len, const char *q, size_t ql, bool exact) {
    if (ql == 0) return true;
    if (len < ql) return false;
    if (exact) {
        for (size_t i = 0; i < ql; i++) {
            char c = nm[i];
            if (c >= 'A' && c <= 'Z') c = (char)(c + 32);
            if (c != q[i]) return false;
        }
        return true;
    }
    char stack[512];
    char *lo = len < sizeof stack ? stack : xmalloc(len + 1);
    for (size_t i = 0; i < len; i++) {
        char c = nm[i];
        lo[i] = (c >= 'A' && c <= 'Z') ? (char)(c + 32) : c;
    }
    bool hit = memmem(lo, len, q, ql) != NULL;
    if (lo != stack) free(lo);
    return hit;
}

int64_t mtime_nsec(const struct stat *st) {
#if defined(__APPLE__)
    return (int64_t)st->st_mtimespec.tv_sec * 1000000000LL + st->st_mtimespec.tv_nsec;
#else
    return (int64_t)st->st_mtim.tv_sec * 1000000000LL + st->st_mtim.tv_nsec;
#endif
}
