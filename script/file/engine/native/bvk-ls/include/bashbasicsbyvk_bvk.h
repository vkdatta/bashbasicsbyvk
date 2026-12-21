/* bvk-ls: shared types and module interfaces.
 *
 * Module map (src/):
 *   util.c   fatal(), path helpers, arena allocator, line reader
 *   bashbasicsbyvk_pool.c   tiny pthread worker pool (dynamic chunk scheduling)
 *   bashbasicsbyvk_scan_linux.c / bashbasicsbyvk_scan_posix.c   directory listing backends (one is built)
 *   bashbasicsbyvk_list.c   filtered listing + parallel stat + sorting
 *   bashbasicsbyvk_icon.c   file-kind label (archive/image/plugin/exec/...)
 *   bashbasicsbyvk_meta.c   "path|size|mtime|children|icon" rows
 *   bashbasicsbyvk_dsize.c  recursive directory size
 *   bashbasicsbyvk_group.c  Group-by view: group ordering + header rows
 *   bashbasicsbyvk_groups.c group menu (groups/hashscan) with Unicode -> Python fallback
 *   bashbasicsbyvk_xrules.c exclude list (xl) rules: the same kinds and meaning as the shell _xe_hit / python xl_hit
 *   bashbasicsbyvk_fflat.c  flat "=" filter over a list of paths (match + rules, indices out)
 *   bashbasicsbyvk_frec.c   recursive "==" filter: walk + hit stash (BVKFS2) + rules + sort
 *   bashbasicsbyvk_bvk_ls.c   command dispatch (scan/meta/dsize/count/window/groups/hashscan)
 */
#ifndef BVK_H
#define BVK_H

#ifndef _FILE_OFFSET_BITS
#define _FILE_OFFSET_BITS 64
#endif

#include <stdbool.h>
#include <stdio.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/stat.h>

/* ---- util.c ---------------------------------------------------------- */

void bvk_fatal(const char *fmt, ...) __attribute__((noreturn, format(printf, 1, 2)));
void *xmalloc(size_t n);
void *xrealloc(void *p, size_t n);

/* "dir" + "/" + "name", no doubled slash. Caller frees. */
uint64_t fnv(const char *s);
char *path_join(const char *dir, const char *name);
/* Go filepath.Base semantics (trailing slashes stripped, "" -> "."). */
const char *path_base(const char *p, size_t *len);
/* ASCII lowercase copy into dst (dst must hold strlen(s)+1). */
void ascii_lower(char *dst, const char *s);

/* Bump allocator for names: a few big blocks instead of one malloc each. */
typedef struct arena_block arena_block_t;
typedef struct {
    arena_block_t *head;
} arena_t;

char *arena_strndup(arena_t *a, const char *s, size_t n);
void arena_free(arena_t *a);

/* Reads FILE, splits on '\n', drops blank lines. Lines point into *buf_out
 * (caller frees it and the returned array). */
char **read_lines(const char *file, size_t *n_out, char **buf_out);

/* ---- pool.c ---------------------------------------------------------- */

typedef void (*pool_fn)(size_t index, void *ctx);

int pool_ncpu(void);
/* Runs fn(0..n-1) on up to `workers` threads (caller counts as one). */
void pool_run(size_t n, int workers, size_t chunk, pool_fn fn, void *ctx);

/* ---- list.c / scan_*.c ----------------------------------------------- */

typedef struct {
    const char *name;
    uint64_t key;    /* bytes 0-7, ASCII-folded, big-endian (az/za sorts only) */
    uint64_t key2;   /* bytes 8-15, same encoding */
    unsigned char typ;
    int64_t size;
    int64_t mtime;
} ent_t;

typedef struct {
    ent_t *v;
    size_t n, cap;
} ents_t;

typedef struct {
    bool hidden;
    char *lp; /* lowercase prefix, "" = none */
    size_t lplen;
} filter_t;

void ents_push(ents_t *e, ent_t x);

/* Backend: lists dir, applying filter and storing names in arena.
 * Returns 0 or an errno value; entries read before an error are kept. */
int scan_dir(const char *dir, const filter_t *f, ents_t *out, arena_t *ar);

bool filter_keep(const filter_t *f, const char *nm, size_t len);

/* Filtered listing; dies if the directory cannot be read at all. */
void list_dir(const char *dir, bool hidden, const char *prefix, ents_t *out, arena_t *ar);
void sort_ents(const char *dir, const char *mode, ents_t *es, arena_t *ar);

/* ---- groups.c: group-menu helpers (same rules as the shell/Python code) -- */
/* Exit code used when the answer needs Unicode rules the C code does not
 * implement; the shell then falls back to Python for exactness. */
#define BVK_NEED_FALLBACK 3
/* Group key of one ASCII byte: letter -> UPPER, digit -> itself,
 * one of SPECIALS -> itself, anything else -> '#'. */
char group_key_ascii(unsigned char c);
int groups_cmd(FILE *out, const char *dir, bool hidden, const char *pfx);
int hashscan_cmd(FILE *out, const char *dir, bool hidden, const char *pfx);
int gfilter_cmd(FILE *out, const char *dir, bool hidden, const char *pfx, const char *q,
                const char *mode);

/* ---- group.c: "Group by" view (see the header comment in group.c) ------- */
int group_cmd(const char *paths_file, const char *levels, long hl, const char *prefix);

/* ---- xrules.c: the exclude list (xl) ----------------------------------- */
/* Rule files: one rule per line "<kind> <value>"; "#..." and "!..." (switched off) lines and blank lines are
 * ignored; unknown kinds never match. Same meaning as the shell _xe_hit and the python xl_hit. */
typedef struct {
    int kind;
    char *v;      /* value (~ expanded for filepath / dirpath, trailing / stripped for dirpath) */
    size_t vl;
    char *needle; /* "/value/" for the foldername rule */
    size_t nl;
} xrule_t;
typedef struct {
    xrule_t *r;
    size_t n, cap;
    bool has_dirpart; /* a foldername-contains/starts/ends rule exists: the flat matcher then needs stat() */
} xrules_t;

/* files = newline separated rule file names (the BVK_XE_FILES form); NULL / "" = no rules */
void xr_load(xrules_t *x, const char *files);
/* isdir: 1 folder, 0 file, -1 unknown (stat() is used only when a foldername-* rule needs it).
 * folders_only: only the folder rules count (the walk uses it to decide whether a folder is entered). */
bool xr_hit(const xrules_t *x, const char *p, int isdir, bool folders_only);

/* Case-insensitive (ASCII) name test: q must already be ASCII-lowercase. exact = name starts with q,
 * else name contains q. Bytes >= 0x80 are compared as they are (callers send non-ASCII queries to Python). */
bool name_match(const char *nm, size_t len, const char *q, size_t ql, bool exact);
bool is_ascii_str(const char *s);
int64_t mtime_nsec(const struct stat *st);

/* ---- fflat.c / frec.c: the = and == filters --------------------------- */
/* fflat LIST N Q MODE HM OUT_PREFIX : matches of Q in the N paths of LIST -> OUT_PREFIX.items / .map
 * frec  ROOT Q MODE HID SORT        : sorted recursive matches on stdout (env BVK_XE_FILES, BVK_FSTASH, BVK_FSCOPE)
 * Both return BVK_NEED_FALLBACK (3) before writing anything when the answer needs Unicode rules (query with
 * non-ASCII bytes) or the input is not what the shell said it was; the shell then uses its own code. */
int fflat_cmd(const char *list, const char *n_expected, const char *q, const char *mode, const char *hm,
              const char *outp);
int frec_cmd(FILE *out, const char *root, const char *q, const char *mode, const char *hid, const char *sort);

/* ---- icon.c / meta.c / dsize.c --------------------------------------- */

const char *icon_for(const char *name, size_t len, bool is_dir, uint32_t mode);
char *meta_line(const char *path); /* malloc'd */
char **meta_many(char *const *paths, size_t n);
int64_t dir_size(const char *root);
int count_children(const char *path); /* -1 on error */

static inline int64_t mtime_sec(const struct stat *st) {
#if defined(__APPLE__)
    return (int64_t)st->st_mtimespec.tv_sec;
#else
    return (int64_t)st->st_mtim.tv_sec;
#endif
}

#endif
