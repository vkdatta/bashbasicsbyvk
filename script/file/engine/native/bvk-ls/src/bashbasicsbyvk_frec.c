/* Recursive "==" filter (and "=" when Settings > Search depth is On): every name below a folder that matches
 * the typed text, found once, kept in a hit stash, laid over with the exclude list (xl) and sorted like the folder view.
 *
 *   bvk-ls frec ROOT QUERY MODE HIDDEN SORT          sorted full paths, one per line
 *     env  BVK_XE_FILES  newline separated rule files of the exclude list (xl)
 *          BVK_FSTASH    the folder of the hit stash ("" = no stash)
 *          BVK_FSCOPE    newline separated chosen paths (fx > file > filter): only they are searched
 *
 * It is a line-for-line port of the python scan that used to live in the shell (_filter_rec_scan): the same walk
 * (top-down, symlinked folders are listed but never entered, hidden folders only when hidden files are in play,
 * a folder rule keeps a folder from being entered), the same stash (file format BVKFS2 below: matches BEFORE any
 * rule, the folders the walk did not enter, the modified time of every folder it entered), the same top-up rules
 * (a folder whose time moved is listed again, a folder whose rule went away is walked alone) and the same sorts.
 * A stash made by the python scan is never read and never touched: this engine keeps its own file names.
 *
 *   stash file:  BVKFS2\n  then   M\t<mtime ns>\t<folder>   P\t<pruned folder>   d\t<hit folder>   f\t<hit file>   then END\n
 *
 * Exit 3 (nothing printed) when QUERY has bytes >= 0x80 (case rules of other scripts: python does it).
 * Sorting uses ASCII case folding on the name relative to ROOT, ties keep the walk order, as the python sort did.
 */
#define _GNU_SOURCE
#include "bashbasicsbyvk_bvk.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

/* ---- string -> int64 map (open addressing, deleted keys stay as dead slots) ---- */

typedef struct {
    const char **k;
    int64_t *v;
    unsigned char *live; /* 0 empty, 1 live, 2 dead */
    size_t cap, n;
} smap_t;

static uint64_t fnv(const char *s) {
    uint64_t h = 1469598103934665603ULL;
    for (; *s; s++) h = (h ^ (unsigned char)*s) * 1099511628211ULL;
    return h;
}

static void smap_init(smap_t *m, size_t want) {
    size_t cap = 16;
    while (cap < want) cap <<= 1;
    m->cap = cap;
    m->n = 0;
    m->k = xmalloc(cap * sizeof *m->k);
    m->v = xmalloc(cap * sizeof *m->v);
    m->live = xmalloc(cap);
    memset(m->live, 0, cap);
}

static long smap_find(const smap_t *m, const char *key) {
    if (!m->cap) return -1;
    size_t i = (size_t)(fnv(key) & (m->cap - 1));
    for (size_t step = 0; step < m->cap; step++, i = (i + 1) & (m->cap - 1)) {
        if (m->live[i] == 0) return -1;
        if (m->live[i] == 1 && strcmp(m->k[i], key) == 0) return (long)i;
    }
    return -1;
}

static bool smap_has(const smap_t *m, const char *key) { return smap_find(m, key) >= 0; }

static void smap_put(smap_t *m, const char *key, int64_t val);

static void smap_grow(smap_t *m) {
    smap_t o = *m;
    smap_init(m, o.cap ? o.cap * 2 : 1024);
    for (size_t i = 0; i < o.cap; i++)
        if (o.live[i] == 1) smap_put(m, o.k[i], o.v[i]);
    free(o.k); free(o.v); free(o.live);
}

/* key must stay valid (arena / loaded buffer) */
static void smap_put(smap_t *m, const char *key, int64_t val) {
    if (!m->cap || (m->n + 1) * 10 > m->cap * 7) smap_grow(m);
    long f = smap_find(m, key);
    if (f >= 0) { m->v[f] = val; return; }
    size_t i = (size_t)(fnv(key) & (m->cap - 1));
    while (m->live[i] == 1) i = (i + 1) & (m->cap - 1);
    if (m->live[i] == 0) m->n++;
    m->k[i] = key; m->v[i] = val; m->live[i] = 1;
}

static void smap_del(smap_t *m, const char *key) {
    long f = smap_find(m, key);
    if (f >= 0) m->live[f] = 2;
}

/* ---- the search -------------------------------------------------------- */

typedef struct { char *p; unsigned char isd; } hit_t;
typedef struct { hit_t *v; size_t n, cap; } hits_t;
typedef struct { char **v; size_t n, cap; } strs_t;

typedef struct {
    arena_t ar;
    const char *q; size_t ql;
    bool exact, show_hidden;
    xrules_t xr;
    hits_t hits;
    strs_t pruned;
    smap_t dirs;    /* every folder entered -> its modified time (ns) */
} ctx_t;

static void hits_push(hits_t *h, char *p, int isd) {
    if (h->n == h->cap) { h->cap = h->cap ? h->cap * 2 : 4096; h->v = xrealloc(h->v, h->cap * sizeof *h->v); }
    h->v[h->n].p = p; h->v[h->n].isd = (unsigned char)isd; h->n++;
}
static void strs_push(strs_t *s, char *p) {
    if (s->n == s->cap) { s->cap = s->cap ? s->cap * 2 : 256; s->v = xrealloc(s->v, s->cap * sizeof *s->v); }
    s->v[s->n++] = p;
}

static char *join_ar(ctx_t *c, const char *dir, const char *name, size_t nl) {
    size_t dl = strlen(dir);
    bool slash = !(dl > 0 && dir[dl - 1] == '/');
    size_t tl = dl + slash + nl;
    char stack[1024];
    char *t = tl < sizeof stack ? stack : xmalloc(tl + 1);
    memcpy(t, dir, dl);
    if (slash) t[dl] = '/';
    memcpy(t + dl + slash, name, nl);
    t[tl] = 0;
    char *r = arena_strndup(&c->ar, t, tl);
    if (t != stack) free(t);
    return r;
}

typedef struct {
    char *path;   /* dir + "/" + name, built once */
    char *name;   /* points into path; NULL = hidden and not wanted */
    size_t nl;
    unsigned char isdir, islink;
} ent_t2;

static bool is_dot_dir(const char *n) { return n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0)); }

/* classify like python's scandir entry: is_dir() follows symlinks (error = False), is_symlink() does not */
static void classify(const char *full, unsigned char dt, unsigned char *isdir, unsigned char *islink) {
    struct stat st;
    *isdir = 0; *islink = 0;
    if (dt == DT_DIR) { *isdir = 1; return; }
    if (dt == DT_LNK) {
        *islink = 1;
        *isdir = (stat(full, &st) == 0 && S_ISDIR(st.st_mode)) ? 1 : 0;
        return;
    }
    if (dt == DT_UNKNOWN) {
        if (lstat(full, &st) != 0) return;
        if (S_ISLNK(st.st_mode)) {
            *islink = 1;
            *isdir = (stat(full, &st) == 0 && S_ISDIR(st.st_mode)) ? 1 : 0;
        } else *isdir = S_ISDIR(st.st_mode) ? 1 : 0;
    }
}

/* read one folder: false when it cannot be listed (os.walk then yields nothing for it) */
static bool read_dir(ctx_t *c, const char *dp, ent_t2 **out, size_t *n_out) {
    DIR *d = opendir(dp);
    if (!d) return false;
    size_t cap = 64, n = 0;
    ent_t2 *es = xmalloc(cap * sizeof *es);
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        if (is_dot_dir(e->d_name)) continue;
        if (n == cap) { cap *= 2; es = xrealloc(es, cap * sizeof *es); }
        size_t nl = strlen(e->d_name);
        es[n].path = join_ar(c, dp, e->d_name, nl);
        es[n].name = es[n].path + strlen(es[n].path) - nl;
        es[n].nl = nl;
        classify(es[n].path, e->d_type, &es[n].isdir, &es[n].islink);
        n++;
    }
    closedir(d);
    *out = es;
    *n_out = n;
    return true;
}

static void walk(ctx_t *c, const char *dp) {
    ent_t2 *es;
    size_t n;
    if (!read_dir(c, dp, &es, &n)) return;
    struct stat st;
    if (stat(dp, &st) == 0) smap_put(&c->dirs, dp, mtime_nsec(&st));

    /* folders first (all of them, in listing order), then files: the order python's os.walk + the old loops gave */
    unsigned char *enter = xmalloc(n ? n : 1);
    memset(enter, 0, n ? n : 1);
    for (size_t i = 0; i < n; i++) {
        if (!c->show_hidden && es[i].name[0] == '.') { es[i].name = NULL; continue; }
        if (!es[i].isdir) continue;
        if (smap_has(&c->dirs, es[i].path)) continue;       /* walked before: its matches are in the list already */
        if (c->xr.n && xr_hit(&c->xr, es[i].path, 1, true)) strs_push(&c->pruned, es[i].path); /* a folder rule: not entered */
        else enter[i] = 1;
    }
    for (size_t i = 0; i < n; i++)
        if (es[i].name && es[i].isdir && !memchr(es[i].name, '\n', es[i].nl) &&
            name_match(es[i].name, es[i].nl, c->q, c->ql, c->exact))
            hits_push(&c->hits, es[i].path, 1);
    for (size_t i = 0; i < n; i++)
        if (es[i].name && !es[i].isdir && !memchr(es[i].name, '\n', es[i].nl) &&
            name_match(es[i].name, es[i].nl, c->q, c->ql, c->exact))
            hits_push(&c->hits, es[i].path, 0);
    for (size_t i = 0; i < n; i++)
        if (enter[i] && !es[i].islink) walk(c, es[i].path);
    free(enter);
    free(es);
}

/* ONE changed folder: its entries are read again; a new sub-folder is walked whole */
static void relist(ctx_t *c, const char *d) {
    struct stat st;
    if (stat(d, &st) != 0) { smap_del(&c->dirs, d); return; }
    ent_t2 *es;
    size_t n;
    if (!read_dir(c, d, &es, &n)) { smap_del(&c->dirs, d); return; }
    smap_put(&c->dirs, d, mtime_nsec(&st));
    for (size_t i = 0; i < n; i++) {
        const char *nm = es[i].name;
        if ((!c->show_hidden && nm[0] == '.') || memchr(nm, '\n', es[i].nl)) continue;
        char *p = es[i].path;
        if (es[i].isdir && !es[i].islink && !smap_has(&c->dirs, p)) {
            if (c->xr.n && xr_hit(&c->xr, p, 1, true)) strs_push(&c->pruned, p);
            else walk(c, p);
        }
        if (name_match(nm, es[i].nl, c->q, c->ql, c->exact)) hits_push(&c->hits, p, es[i].isdir);
    }
    free(es);
}

/* ---- stash ------------------------------------------------------------- */

static char *dirname_ar(ctx_t *c, const char *p) {
    const char *sl = strrchr(p, '/');
    if (!sl) return arena_strndup(&c->ar, "", 0);
    if (sl == p) return arena_strndup(&c->ar, "/", 1);
    return arena_strndup(&c->ar, p, (size_t)(sl - p));
}

static bool stash_load(ctx_t *c, const char *sf, double *mt_out) {
    struct stat st;
    if (stat(sf, &st) != 0) return false;
    *mt_out = (double)st.st_mtime;
    if (difftime(time(NULL), st.st_mtime) >= 1800) return false;
    FILE *f = fopen(sf, "rb");
    if (!f) return false;
    size_t len = (size_t)st.st_size;
    char *buf = xmalloc(len + 2);
    size_t got = fread(buf, 1, len, f);
    fclose(f);
    buf[got] = 0;
    if (got < 7 || memcmp(buf, "BVKFS2\n", 7) != 0) return false;
    bool ended = false;
    for (char *p = buf + 7; p < buf + got;) {
        char *nl = memchr(p, '\n', (size_t)(buf + got - p));
        if (!nl) break;
        *nl = 0;
        if (!strcmp(p, "END")) { ended = true; break; }
        if (p[0] && p[1] == '\t') {
            char *rest = p + 2;
            if (p[0] == 'P') strs_push(&c->pruned, rest);
            else if (p[0] == 'd') hits_push(&c->hits, rest, 1);
            else if (p[0] == 'f') hits_push(&c->hits, rest, 0);
            else if (p[0] == 'M') {
                char *tab = strchr(rest, '\t');
                if (tab) { *tab = 0; smap_put(&c->dirs, tab + 1, strtoll(rest, NULL, 10)); }
            }
        }
        p = nl + 1;
    }
    return ended;
}

typedef struct { char *name; time_t t; } fent_t;
static int by_mtime_desc(const void *a, const void *b) {
    const fent_t *x = a, *y = b;
    return x->t < y->t ? 1 : x->t > y->t ? -1 : 0;
}
static int cmp_str(const void *a, const void *b) { return strcmp(*(char *const *)a, *(char *const *)b); }

static void mkdir_p(const char *path) {
    char *s = strdup(path);
    if (!s) return;
    for (char *p = s + 1; *p; p++)
        if (*p == '/') { *p = 0; mkdir(s, 0700); *p = '/'; }
    mkdir(s, 0700);
    free(s);
}

static void stash_save(ctx_t *c, const char *sd, const char *sf, bool keep_mt, double mt) {
    mkdir_p(sd);
    char tmp[4200];
    if (snprintf(tmp, sizeof tmp, "%s.%d.tmp", sf, (int)getpid()) >= (int)sizeof tmp) return;
    FILE *f = fopen(tmp, "wb");
    if (!f) return;
    fputs("BVKFS2\n", f);
    for (size_t i = 0; i < c->dirs.cap; i++)
        if (c->dirs.live[i] == 1) fprintf(f, "M\t%lld\t%s\n", (long long)c->dirs.v[i], c->dirs.k[i]);
    for (size_t i = 0; i < c->pruned.n; i++) fprintf(f, "P\t%s\n", c->pruned.v[i]);
    for (size_t i = 0; i < c->hits.n; i++) fprintf(f, "%c\t%s\n", c->hits.v[i].isd ? 'd' : 'f', c->hits.v[i].p);
    fputs("END\n", f);
    if (fflush(f) != 0 || ferror(f)) { fclose(f); unlink(tmp); return; }
    fclose(f);
    if (rename(tmp, sf) != 0) { unlink(tmp); return; }
    if (keep_mt) { /* a top-up does not make the old matches younger */
        struct timespec ts[2] = {{(time_t)mt, 0}, {(time_t)mt, 0}};
        utimensat(AT_FDCWD, sf, ts, 0);
    }
    /* four searches at most: the oldest go */
    DIR *d = opendir(sd);
    if (!d) return;
    fent_t *fl = NULL;
    size_t n = 0, cap = 0;
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        size_t l = strlen(e->d_name);
        if (is_dot_dir(e->d_name) || (l >= 4 && !strcmp(e->d_name + l - 4, ".tmp"))) continue;
        char full[4200];
        snprintf(full, sizeof full, "%s/%s", sd, e->d_name);
        struct stat st;
        if (stat(full, &st) != 0) continue;
        if (n == cap) { cap = cap ? cap * 2 : 8; fl = xrealloc(fl, cap * sizeof *fl); }
        fl[n].name = strdup(full);
        fl[n].t = st.st_mtime;
        n++;
    }
    closedir(d);
    if (n > 4) {
        qsort(fl, n, sizeof *fl, by_mtime_desc);
        for (size_t i = 4; i < n; i++) unlink(fl[i].name);
    }
    for (size_t i = 0; i < n; i++) free(fl[i].name);
    free(fl);
}

/* ---- sort -------------------------------------------------------------- */

typedef struct {
    const char *rel;   /* name relative to the root (or the whole path with a scope) */
    uint64_t key;      /* first 8 bytes of rel, ASCII-folded, big-endian */
    int64_t k;         /* mtime ns / size, for the stat sorts */
    const char *p;
    size_t idx;
} srt_t;

static unsigned char g_fold[256];

static uint64_t fold8(const char *s) {
    uint64_t k = 0;
    int i = 0;
    for (; i < 8 && s[i]; i++) k = (k << 8) | g_fold[(unsigned char)s[i]];
    return i == 8 ? k : k << (8 * (8 - i));
}

static int cmp_rel(const srt_t *a, const srt_t *b) {
    if (a->key != b->key) return a->key < b->key ? -1 : 1;
    const unsigned char *x = (const unsigned char *)a->rel, *y = (const unsigned char *)b->rel;
    for (;; x++, y++) {
        unsigned char cx = g_fold[*x], cy = g_fold[*y];
        if (cx != cy) return cx < cy ? -1 : 1;
        if (!cx) return 0;
    }
}
static int tie(const srt_t *a, const srt_t *b) { return a->idx < b->idx ? -1 : a->idx > b->idx; }

static int c_az(const void *pa, const void *pb) {
    const srt_t *a = pa, *b = pb; int c = cmp_rel(a, b); return c ? c : tie(a, b);
}
static int c_za(const void *pa, const void *pb) {
    const srt_t *a = pa, *b = pb; int c = cmp_rel(b, a); return c ? c : tie(a, b);
}
static int c_asc(const void *pa, const void *pb) {
    const srt_t *a = pa, *b = pb;
    if (a->k != b->k) return a->k < b->k ? -1 : 1;
    return tie(a, b);
}
static int c_desc(const void *pa, const void *pb) {
    const srt_t *a = pa, *b = pb;
    if (a->k != b->k) return a->k > b->k ? -1 : 1;
    return tie(a, b);
}

typedef struct { srt_t *v; bool size_key; } statctx_t;

static void stat_key(size_t i, void *p) {
    statctx_t *c = p;
    struct stat st;
    srt_t *s = &c->v[i];
    if (stat(s->p, &st) != 0) { s->k = 0; return; }
    if (c->size_key) s->k = S_ISDIR(st.st_mode) ? 0 : (int64_t)st.st_size;
    else s->k = mtime_nsec(&st);
}

/* ---- the command ------------------------------------------------------- */

static bool lexists(const char *p) { struct stat st; return lstat(p, &st) == 0; }
static bool isdir_follow(const char *p) { struct stat st; return stat(p, &st) == 0 && S_ISDIR(st.st_mode); }
static bool islink_p(const char *p) { struct stat st; return lstat(p, &st) == 0 && S_ISLNK(st.st_mode); }

int frec_cmd(FILE *out, const char *root, const char *q, const char *mode, const char *hid, const char *sort) {
    if (!is_ascii_str(q)) return BVK_NEED_FALLBACK;

    ctx_t c;
    memset(&c, 0, sizeof c);
    char *lq = xmalloc(strlen(q) + 1);
    ascii_lower(lq, q);
    c.q = lq; c.ql = strlen(lq);
    c.exact = !strcmp(mode, "exact");
    c.show_hidden = !strcmp(hid, "true");
    xr_load(&c.xr, getenv("BVK_XE_FILES"));
    smap_init(&c.dirs, 1024);

    for (int i = 0; i < 256; i++) g_fold[i] = (unsigned char)((i >= 'A' && i <= 'Z') ? i + 32 : i);

    /* the scope: chosen paths (only they are searched) */
    strs_t scope = {0};
    const char *se = getenv("BVK_FSCOPE");
    if (se && *se) {
        char *cp = arena_strndup(&c.ar, se, strlen(se));
        for (char *p = cp, *nx; p && *p; p = nx) {
            nx = strchr(p, '\n');
            if (nx) *nx++ = 0;
            if (*p) strs_push(&scope, p);
        }
    }
    const char *sd = getenv("BVK_FSTASH");
    if (!sd) sd = "";

    /* the stash of this search */
    char sf[4200] = "";
    if (*sd) {
        uint64_t h = 1469598103934665603ULL;
        const char *parts[4] = {root, lq, mode, hid};
        for (int i = 0; i < 4; i++) {
            for (const char *s = parts[i]; *s; s++) h = (h ^ (unsigned char)*s) * 1099511628211ULL;
            h = (h ^ 0) * 1099511628211ULL;
        }
        for (size_t i = 0; i < scope.n; i++) {
            for (const char *s = scope.v[i]; *s; s++) h = (h ^ (unsigned char)*s) * 1099511628211ULL;
            h = (h ^ '\n') * 1099511628211ULL;
        }
        snprintf(sf, sizeof sf, "%s/c%016llx", sd, (unsigned long long)h);
    }

    bool loaded = false, dirty = false, have_mt = false;
    double mt = 0;
    if (*sf) {
        loaded = stash_load(&c, sf, &mt);
        have_mt = (access(sf, F_OK) == 0);
    }
    if (!loaded) {
        c.hits.n = 0; c.pruned.n = 0;
        free(c.dirs.k); free(c.dirs.v); free(c.dirs.live);
        smap_init(&c.dirs, 1024);
        have_mt = false;
        size_t nroots = scope.n ? scope.n : 1;
        for (size_t i = 0; i < nroots; i++) {
            const char *r = scope.n ? scope.v[i] : root;
            if (scope.n) {
                const char *sl = strrchr(r, '/');
                const char *nm = sl ? sl + 1 : r;
                if (!strchr(nm, '\n') && name_match(nm, strlen(nm), c.q, c.ql, c.exact) && lexists(r))
                    hits_push(&c.hits, (char *)r, isdir_follow(r));
            }
            if (isdir_follow(r) && !islink_p(r) && !smap_has(&c.dirs, r)) walk(&c, r);
        }
        dirty = true;
    } else {
        smap_t chg;
        smap_init(&chg, 256);
        size_t dcap = c.dirs.cap;
        const char **dk = xmalloc((c.dirs.n + 1) * sizeof *dk);
        int64_t *dv = xmalloc((c.dirs.n + 1) * sizeof *dv);
        size_t dn = 0;
        for (size_t i = 0; i < dcap; i++)
            if (c.dirs.live[i] == 1) { dk[dn] = c.dirs.k[i]; dv[dn] = c.dirs.v[i]; dn++; }
        for (size_t i = 0; i < dn; i++) {
            struct stat st;
            if (stat(dk[i], &st) != 0) { smap_put(&chg, dk[i], 0); smap_del(&c.dirs, dk[i]); }
            else if (mtime_nsec(&st) != dv[i]) smap_put(&chg, dk[i], 0);
        }
        free(dk); free(dv);
        if (chg.n) {
            size_t w = 0;
            for (size_t i = 0; i < c.hits.n; i++)
                if (!smap_has(&chg, dirname_ar(&c, c.hits.v[i].p))) c.hits.v[w++] = c.hits.v[i];
            c.hits.n = w;
            w = 0;
            for (size_t i = 0; i < c.pruned.n; i++)
                if (!smap_has(&chg, dirname_ar(&c, c.pruned.v[i]))) c.pruned.v[w++] = c.pruned.v[i];
            c.pruned.n = w;
            strs_t cl = {0};
            for (size_t i = 0; i < chg.cap; i++)
                if (chg.live[i] == 1) strs_push(&cl, (char *)chg.k[i]);
            qsort(cl.v, cl.n, sizeof *cl.v, cmp_str); /* python's sorted(chg): plain byte order */
            dirty = true;
            for (size_t i = 0; i < cl.n; i++) relist(&c, cl.v[i]);
            free(cl.v);
        }
        strs_t keep = {0}, todo = {0};
        for (size_t i = 0; i < c.pruned.n; i++)
            strs_push(c.xr.n && xr_hit(&c.xr, c.pruned.v[i], 1, true) ? &keep : &todo, c.pruned.v[i]);
        if (todo.n) {
            c.pruned.n = 0;
            for (size_t i = 0; i < keep.n; i++) strs_push(&c.pruned, keep.v[i]);
            for (size_t i = 0; i < todo.n; i++)
                if (!smap_has(&c.dirs, todo.v[i]) && !islink_p(todo.v[i])) walk(&c, todo.v[i]);
            dirty = true;
        }
        free(keep.v); free(todo.v);
        free(chg.k); free(chg.v); free(chg.live);
    }
    if (*sf && dirty) stash_save(&c, sd, sf, have_mt, mt);

    /* the rules, laid over the stash: no path twice, a chosen path must still exist */
    smap_t chosen, seen;
    smap_init(&chosen, 64);
    smap_init(&seen, c.hits.n * 2 + 16);
    for (size_t i = 0; i < scope.n; i++) smap_put(&chosen, scope.v[i], 1);
    size_t vn = 0;
    srt_t *vis = xmalloc((c.hits.n ? c.hits.n : 1) * sizeof *vis);
    for (size_t i = 0; i < c.hits.n; i++) {
        const char *p = c.hits.v[i].p;
        if (smap_has(&seen, p)) continue;
        if (c.xr.n && xr_hit(&c.xr, p, c.hits.v[i].isd, false)) continue;
        if (smap_has(&chosen, p) && !lexists(p)) continue;
        smap_put(&seen, p, 1);
        vis[vn].p = p; vis[vn].idx = vn; vn++;
    }

    /* the sort */
    size_t rl = strlen(root);
    size_t relofs = rl + ((rl > 0 && root[rl - 1] == '/') ? 0 : 1);
    for (size_t i = 0; i < vn; i++) {
        const char *p = vis[i].p;
        vis[i].rel = (scope.n == 0 && strncmp(p, root, rl) == 0 && strlen(p) >= relofs) ? p + relofs : p;
        vis[i].key = fold8(vis[i].rel);
        vis[i].k = 0;
    }
    int (*cmp)(const void *, const void *) = c_az;
    if (!strcmp(sort, "za")) cmp = c_za;
    else if (!strcmp(sort, "new") || !strcmp(sort, "old") || !strcmp(sort, "big") || !strcmp(sort, "small")) {
        statctx_t sc = {vis, sort[0] == 'b' || sort[0] == 's'};
        long ncpu = sysconf(_SC_NPROCESSORS_ONLN);
        int w = ncpu < 1 ? 1 : ncpu > 16 ? 16 : (int)ncpu;
        pool_run(vn, w, 256, stat_key, &sc);
        cmp = (!strcmp(sort, "new") || !strcmp(sort, "big")) ? c_desc : c_asc;
    }
    if (vn > 1) qsort(vis, vn, sizeof *vis, cmp);
    for (size_t i = 0; i < vn; i++) {
        fputs(vis[i].p, out);
        fputc('\n', out);
    }
    return 0;
}
