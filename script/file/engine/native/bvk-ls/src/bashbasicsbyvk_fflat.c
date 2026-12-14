/* Flat "=" filter: which of the paths in a list match the typed text.
 *
 *   bvk-ls fflat LIST N QUERY MODE HM OUT_PREFIX
 *
 * LIST        the paths of the folder view, one per line (what the shell holds in _filter_src)
 * N           how many paths the shell says LIST holds; a different count = the file is not what the shell
 *             meant (a name with a newline in it): exit 3, the shell filters on its own
 * QUERY       the text after "="; matched against the NAME of each path, ASCII-case-insensitive
 * MODE        exact = the name starts with QUERY, anything else = the name contains it
 * HM          the hidden mode of the filter: "exclude" skips names starting with "."
 * OUT_PREFIX  writes OUT_PREFIX.items (the matching paths) and OUT_PREFIX.map (each match's 0-based position in LIST)
 *
 * The exclude list (xl) comes from env BVK_XE_FILES (newline separated rule files), same rules as the shell.
 * The shell used to do this in a Bash loop over every path (about 15 s for 100k paths on a phone). Here it is one pass.
 * Exit 3 (nothing written) when QUERY has bytes >= 0x80: the shell / python rules for upper and lower case in other
 * scripts are not reimplemented here (same convention as groups / gfilter).
 */
#define _GNU_SOURCE
#include "bashbasicsbyvk_bvk.h"

#include <errno.h>
#include <stdlib.h>
#include <string.h>

int fflat_cmd(const char *list, const char *n_expected, const char *q, const char *mode, const char *hm,
              const char *outp) {
    if (!is_ascii_str(q)) return BVK_NEED_FALLBACK;

    FILE *f = fopen(list, "rb");
    if (!f) bvk_fatal("open %s: %s", list, strerror(errno));
    size_t cap = 1 << 20, len = 0;
    char *buf = xmalloc(cap + 1);
    for (;;) {
        size_t r = fread(buf + len, 1, cap - len, f);
        len += r;
        if (len < cap) break;
        cap *= 2;
        buf = xrealloc(buf, cap + 1);
    }
    if (ferror(f)) bvk_fatal("read %s: %s", list, strerror(errno));
    fclose(f);
    buf[len] = 0;

    /* count the lines first: the shell's count must agree, or the indices would be wrong */
    size_t nl = 0;
    for (size_t i = 0; i < len; i++) nl += buf[i] == '\n';
    if (len > 0 && buf[len - 1] != '\n') nl++;
    long want = strtol(n_expected, NULL, 10);
    if (want < 0 || (size_t)want != nl) {
        free(buf);
        return BVK_NEED_FALLBACK;
    }

    size_t ql = strlen(q);
    char *lq = xmalloc(ql + 1);
    ascii_lower(lq, q);
    bool exact = !strcmp(mode, "exact");
    bool nodot = !strcmp(hm, "exclude");
    xrules_t xr;
    xr_load(&xr, getenv("BVK_XE_FILES"));

    size_t opl = strlen(outp);
    char *fi = xmalloc(opl + 8), *fm = xmalloc(opl + 8);
    memcpy(fi, outp, opl); memcpy(fi + opl, ".items", 7);
    memcpy(fm, outp, opl); memcpy(fm + opl, ".map", 5);
    FILE *oi = fopen(fi, "wb"), *om = fopen(fm, "wb");
    if (!oi || !om) bvk_fatal("cannot write %s: %s", oi ? fm : fi, strerror(errno));
    static char bi[1 << 20], bm[1 << 18];
    setvbuf(oi, bi, _IOFBF, sizeof bi);
    setvbuf(om, bm, _IOFBF, sizeof bm);

    size_t idx = 0;
    for (char *p = buf; p < buf + len; idx++) {
        char *nlp = memchr(p, '\n', (size_t)(buf + len - p));
        char *end = nlp ? nlp : buf + len;
        char sv = *end;
        *end = 0;
        const char *bn = p;
        for (const char *c = p; c < end; c++)
            if (*c == '/') bn = c + 1;
        size_t bl = (size_t)(end - bn);
        bool keep = !(nodot && bl > 0 && bn[0] == '.') && name_match(bn, bl, lq, ql, exact);
        if (keep && xr.n) keep = !xr_hit(&xr, p, -1, false);
        if (keep) {
            fwrite(p, 1, (size_t)(end - p), oi);
            fputc('\n', oi);
            fprintf(om, "%zu\n", idx);
        }
        *end = sv;
        p = end + 1;
    }
    int rc = 0;
    if (fflush(oi) != 0 || fflush(om) != 0 || ferror(oi) || ferror(om)) rc = 1;
    fclose(oi);
    fclose(om);
    free(buf);
    return rc;
}
