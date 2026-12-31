#!/usr/bin/env bash
# bashbasicsbyvk_filter.sh — live name-prefix filter
#
# Prefix key: = (type = then letters to filter)
#
# Three code paths:
#   • Flat filter        — filters items[] using _all_items[] snapshot
#   • Imaginary → flat   — filter shrinks result ≤ threshold: drop to flat
#                          showing the actual matching files
#   • Imaginary → groups — filter keeps result > threshold: rebuild groups

# ── Filter state ──────────────────────────────────────────────────────────────
#   _all_items   what the loop was showing before "=" (restored on clear)
#   _filter_src  what the filter searches (== _all_items, except in
#                "include hidden" mode where hidden files are added)
#   _filter_map  for each filtered row, its 0-based position in _filter_src.
#                Loops that keep arrays parallel to items[] (fx ADF tab) use
#                it so row N of the FILTERED list resolves to the right entry.
declare -g  _filter_query=""
declare -ga _all_items=()
declare -ga _filter_src=()
declare -ga _filter_map=()
declare -g  _filter_map_active=false
declare -gA _REC_LABEL=()          # full path → "sub/dir/name" shown for explicit labels (results); recursive hits are cut from _REC_BASE when drawn
declare -g  _REC_BASE=""           # the folder a recursive search started in: a hit is drawn as its path below it (no per-hit array: 1M hits = seconds and GBs in bash)
declare -g  _filter_rec_active=false   # the rows on screen are recursive search results
declare -g  _filter_force_rec=false    # this query was typed with "==" → recursive even if Settings says off

# filter_recursive: false | true   (Settings → Search filter → Search depth)
#   false  the filter only looks at what the current folder lists (default)
#   true   the filter looks through every sub-folder below the folder you have
#          navigated to ($path — NOT the shell's startup/cd directory). Rows then
#          show the path relative to that folder (see _REC_LABEL).

# filter_hidden_mode: respect | include | exclude   (Settings → Search filter)
#   respect  filter whatever the folder view currently shows
#   include  filter also matches hidden files, even if they are not shown
#   exclude  filter never shows hidden files, even if they are shown

# ── Exclude list (xl) for the filters ──────────────────────────────────────────────────────────────
# Files and folders that match a rule never show up in a filter's results.  The rules, the screen and the matcher are shared with Recents
# (bashbasicsbyvk_exclude.sh); the filter has its OWN lists: general = this file, specific = a temp list that lasts for one search.
_XE_FILTER_FILE="${HOME}/.bashbasicsbyvk/filter_exclude.conf"
# _filter_xe_prep   rc 0 when a rule applies to the search about to run (the rules are loaded: _xe_hit); only a real folder view is filtered
_filter_xe_prep() {
  [ -s "$_XE_FILTER_FILE" ] || [ "${_XE_SPEC_LIVE_filter:-0}" = 1 ] || return 1      # nothing written: the exclude file is not even loaded
  _filter_rec_context || return 1
  _xe_rules filter || return 1
  [ "${_XE_SPEC_LIVE_filter:-0}" = 1 ] && _XE_SPEC_USED_filter=1                    # the Specific list has been used by a search: it is erased with that search
  return 0
}

# ── The hit stash (Excel-style): a search is found ONCE, the exclude rules are only flags laid over what it found ───────────────────────
#   recursive (== or Search depth on): ONE file per search in $_FS_DIR (key = folder · query · mode · hidden) holds every match the walk met
#     BEFORE any rule (d = folder, f = file), the folders the walk did not enter because a folder rule hid them (P) and the modified time of every
#     folder it entered (M: a folder that changed on disk since is listed again, the rest is trusted).  Rules are applied to
#     it every time, so a rule switched on / off, added, removed or edited costs one pass over the matches, never a walk of the tree; a folder
#     whose rule went away is walked ALONE and merged in.  Four files at most (the oldest goes), none older than 30 minutes is used.
#   flat (= in a folder view): the same in memory, _FS_P / _FS_I = every match of the query in _filter_src BEFORE the rules, and its slot.
#   Dropped by: the filter being cleared, rf, the age limit, or a different search (new key).
declare -g  _FS_DIR="" _FS_SIG="" _FS_STAMP="" _FS_LIST="" _FS_LSIG=""
declare -ga _FS_P=() _FS_I=()
_filter_stash_dir() { _FS_DIR="${_BVK_DSIZE_TMP:-${TMPDIR:-/tmp}/bvk-${UID:-0}}/fstash"; }
_filter_stash_drop() {
  _FS_SIG=""; _FS_P=(); _FS_I=(); _FS_LSIG=""
  [ -n "$_FS_LIST" ] && : >"$_FS_LIST" 2>/dev/null && : >"$_FS_LIST.o.items" 2>/dev/null && : >"$_FS_LIST.o.map" 2>/dev/null
  _filter_stash_dir
  [ -d "$_FS_DIR" ] && rm -rf -- "$_FS_DIR" 2>/dev/null
  return 0
}

# ── The filter scope (fx > file > filter: filter.selected.items / filter.select.items.csv) ───────────────────────────────────────
# When paths are chosen there, = and == search ONLY inside them: a chosen folder is walked, a chosen file is matched by its own name; nothing else
# is looked at, wherever the folder view is.  It stays on until it is cleared (the same fx action offers Clear), so the typed query is the only thing to change.
declare -ga _FILTER_SCOPE=()
_filter_scope_on() { (( ${#_FILTER_SCOPE[@]} )); }
_filter_scope_set() {                  # PATH...  → the scope (absolute, no duplicates, only what exists); prints how many
  local p; local -A seen=(); _FILTER_SCOPE=()
  for p in "$@"; do
    [ -n "$p" ] || continue
    [[ "$p" == /* ]] || p="$PWD/$p"
    [ "${#p}" -gt 1 ] && p="${p%/}"
    { [ -e "$p" ] || [ -L "$p" ]; } || continue
    [ -n "${seen["$p"]+x}" ] && continue
    seen["$p"]=1; _FILTER_SCOPE+=("$p")
  done
  _filter_stash_drop
  return 0
}
_filter_scope_clear() { _FILTER_SCOPE=(); _filter_stash_drop; return 0; }

# true/false: should the imaginary (grouped) scan look at hidden files?
_filter_effective_hidden() {
  case "${filter_hidden_mode:-respect}" in
    include) echo true ;;
    exclude) echo false ;;
    *)       echo "${show_hidden_files:-false}" ;;
  esac
}

# Reset every piece of filter state (called whenever a loop rebuilds its list).
_filter_reset_state() {
  _filter_query=""
  _all_items=()
  _filter_src=()
  _filter_map=()
  _filter_map_active=false
  _REC_LABEL=(); _REC_BASE=""; _filter_rec_active=false; _filter_force_rec=false
  _imag_filter_active=false
  _imag_filter_query=""
  _imag_filter_committed=false
}

# display row N (1-based) → 0-based index into the unfiltered list
_filter_orig_slot() {
  if $_filter_map_active; then
    echo "${_filter_map[$(( $1 - 1 ))]:-0}"
  else
    echo $(( $1 - 1 ))
  fi
}

# Only the plain folder view of the main loop can be re-scanned from disk.
# Virtual lists (fx ADF, favourites, recents, bookmarks) keep what they show.
_filter_can_rescan_hidden() {
  [ "${_sw_in_mode:-0}" = "1" ] && return 1
  [ "${_fx_in_mode:-0}" = "1" ] && return 1
  ${_fav_on:-false} && return 1
  ${imaginary_mode:-false} && return 1
  [ -d "$path" ] || return 1
  return 0
}


# Recursive mode is on AND this screen is a real folder view we can walk.
_filter_is_recursive() {
  _filter_rec_wanted || return 1
  _filter_can_rescan_hidden
}

# "recursive" is wanted for the query being typed: Settings → Search depth = On,
# or the query was started with "==" (see _filter_deferred_buf).
_filter_rec_wanted() {
  _filter_scope_on || [ "${filter_recursive:-false}" = "true" ] || ${_filter_force_rec:-false}     # a chosen scope is always searched through, never just the folder on screen
}

# Can this screen be searched recursively at all? (a real folder view, flat OR grouped;
# virtual lists — fx tab, favourites, switch/recents — keep what they show.)
_filter_rec_context() {
  [ "${_sw_in_mode:-0}" = "1" ] && return 1
  [ "${_fx_in_mode:-0}" = "1" ] && return 1
  ${_fav_on:-false} && return 1
  [ -d "$path" ]
}

# Is the text being typed a RECURSIVE query?  "==text" always; "=text" when Settings →
# Search depth is On.  A recursive search walks the whole tree, so it is NOT run on every
# keystroke: the characters are just collected and the search runs when Enter is pressed.
_filter_deferred_buf() {
  [[ "$_buf" == =?* ]] || return 1
  _filter_rec_context || return 1
  [[ "$_buf" == ==* ]] && return 0
  [ "${filter_recursive:-false}" = "true" ]
}

# Which hint (if any) goes on the row under the prompt for the text typed so far → _hint_want.
# Called by _input_hint_sync on every prompt redraw; cheap, no subshell.
# A browser terminal (Cloud Shell in Chrome etc.) hands over typed letters only once Enter is
# pressed, so there "=" cannot filter live — say so.  BVK_BROWSER_TERM=1|0 overrides the guess.
_bvk_browser_term() {
  case "${BVK_BROWSER_TERM:-}" in 1|true|yes) return 0 ;; 0|false|no) return 1 ;; esac
  [ "${CLOUD_SHELL:-}" = "true" ] && [ -z "${SSH_CONNECTION:-}${SSH_CLIENT:-}${SSH_TTY:-}" ]
}
_filter_hint_text() {
  _hint_want=""
  [[ "$_buf" == =* ]] || return 0
  if _filter_deferred_buf; then _hint_want="Enter = search sub-folders"; return 0; fi
  [ "$_buf" = "=" ] || return 0
  if _filter_rec_context && [ "${filter_recursive:-false}" = "true" ]; then
    _hint_want="type, then press Enter = search sub-folders"
  elif _bvk_browser_term; then
    _hint_want="type, then press Enter to filter"
  else
    _hint_want="type to filter live"
  fi
}

# Walk every sub-folder below $path (the navigation path) and print the full
# paths whose NAME matches $1 (same partial/exact rule as the flat filter),
# sorted like the folder view. Folder symlinks are not followed (no loops);
# hidden folders are not entered unless hidden files are in play.
# The matches are kept in the hit stash (see _filter_stash_dir): a second call for the same search only re-applies the exclude rules to
# the stash and walks the folders whose rule went away; the tree is never walked twice.
_filter_rec_scan() {
  local q="$1" hid xf=""
  hid="$(_filter_effective_hidden)"
  _filter_xe_prep && xf="$(_xe_files filter)"          # the exclude rule files (xl): the walk skips an excluded folder, it is never entered
  _filter_stash_dir
  local sc=""; (( ${#_FILTER_SCOPE[@]} )) && sc="$(printf '%s\n' "${_FILTER_SCOPE[@]}")"
  # the C engine (bvk-ls frec: same walk, stash, rules and sorts); exit 3 = a query that needs Unicode case rules, exit 1 = an older
  # bvk-ls without it: both print nothing and the python scan below runs as before
  if declare -F _bvk_go_bin >/dev/null 2>&1 && _bvk_go_bin && BVK_XE_FILES="$xf" BVK_FSTASH="$_FS_DIR" BVK_FSCOPE="$sc" "$_BVK_GO_BIN" frec "$path" "$q" "${filter_mode:-partial}" "$hid" "${sort_mode:-az}" 2>/dev/null; then
    _BVK_LOAD_SRC=c; return 0
  fi
  _BVK_LOAD_SRC=py
  BVK_XE_FILES="$xf" BVK_FSTASH="$_FS_DIR" BVK_FSCOPE="$sc" python3 - "$path" "$q" "${filter_mode:-partial}" "$hid" "${sort_mode:-az}" <<'PYEOF'
import os, sys, hashlib, time
root, q, mode, hid, sm = sys.argv[1:6]
q = q.lower(); show_hidden = hid == "true"
scope = [x for x in os.environ.get("BVK_FSCOPE", "").split("\n") if x]     # chosen paths (fx > file > filter): only they are searched
roots = scope or [root]
def match(n):
    n = n.lower()
    return n.startswith(q) if mode == "exact" else q in n
# exclude rules: the same kinds and the same meaning as _xe_hit (bashbasicsbyvk_exclude.sh)
xl = []
for fp in os.environ.get("BVK_XE_FILES", "").split("\n"):
    if not fp: continue
    try:
        for line in open(fp, encoding="utf-8", errors="replace"):
            t = line.strip()
            if not t or t[0] in "#!": continue
            kv = t.split(None, 1)
            if len(kv) == 2: xl.append((kv[0].lower(), kv[1].strip()))
    except OSError:
        pass
home = os.path.expanduser("~")
def tilde(v): return home + v[1:] if v.startswith("~") else v
def xl_hit(p, isdir, folders_only=False):
    bn = p.rsplit("/", 1)[-1]
    parts = [x for x in (p if isdir else p.rsplit("/", 1)[0]).split("/") if x]
    for k, v in xl:
        if k == "foldername":
            if "/" + v + "/" in p + "/": return True
        elif k == "dirpath":
            if (p + "/").startswith(tilde(v).rstrip("/") + "/"): return True
        elif k.startswith("foldername-"):
            for x in parts:
                if (k == "foldername-contains" and v in x) or (k == "foldername-starts" and x.startswith(v)) or (k == "foldername-ends" and x.endswith(v)): return True
        elif folders_only: continue
        elif k == "filename":
            if bn == v: return True
        elif k == "filename-contains":
            if v in bn: return True
        elif k == "filename-starts":
            if bn.startswith(v): return True
        elif k == "filename-ends":
            if bn.endswith(v): return True
        elif k == "filepath":
            if p == tilde(v): return True
    return False
hits = []      # (1 folder | 0 file, full path): every match met, BEFORE the rules
pruned = []    # folders the walk did not enter because a folder rule hid them
dirs = {}      # every folder the walk entered -> its modified time (ns): a folder that changed on disk is listed again, the rest is trusted
def walk(top):
    for dp, dns, fns in os.walk(top, followlinks=False):
        try: dirs[dp] = os.stat(dp).st_mtime_ns
        except OSError: pass
        if not show_hidden:
            dns[:] = [d for d in dns if not d.startswith(".")]
            fns = [f for f in fns if not f.startswith(".")]
        alld = list(dns)
        keep = []
        for d in dns:
            p = os.path.join(dp, d)
            if p in dirs: continue                               # walked before: its matches are in the stash already (never twice)
            if xl and xl_hit(p, True, True): pruned.append(p)    # an excluded folder is not entered (kept in the stash: its rule may go away)
            else: keep.append(d)
        dns[:] = keep
        for n in alld:
            if "\n" not in n and match(n): hits.append((1, os.path.join(dp, n)))
        for n in fns:
            if "\n" not in n and match(n): hits.append((0, os.path.join(dp, n)))
# the stash of this search
sd = os.environ.get("BVK_FSTASH", ""); sf = ""; mt = None
if sd:
    sf = os.path.join(sd, hashlib.sha1("\0".join((root, q, mode, hid, "\n".join(scope))).encode("utf-8", "surrogateescape")).hexdigest())
loaded = False; dirty = False
if sf:
    try:
        mt = os.stat(sf).st_mtime
        if time.time() - mt < 1800:
            with open(sf, encoding="utf-8", errors="surrogateescape") as f:
                ok = f.readline() == "BVKFS2\n"; ended = False
                for ln in (f if ok else ()):
                    if ln == "END\n": ended = True; break
                    t, _, p = ln.rstrip("\n").partition("\t")
                    if t == "P": pruned.append(p)
                    elif t == "d": hits.append((1, p))
                    elif t == "f": hits.append((0, p))
                    elif t == "M":
                        m, _, p = p.partition("\t")
                        dirs[p] = int(m)
                loaded = ok and ended
    except OSError:
        pass
def relist(d):                                             # ONE changed folder: its entries are read again; a new sub-folder is walked whole
    try:
        mt_d = os.stat(d).st_mtime_ns
        es = list(os.scandir(d))
    except OSError:
        dirs.pop(d, None); return
    dirs[d] = mt_d
    for e in es:
        n = e.name
        if (not show_hidden and n.startswith(".")) or "\n" in n: continue
        try: isd = e.is_dir()
        except OSError: isd = False
        p = os.path.join(d, n)
        if isd and not e.is_symlink() and p not in dirs:
            if xl and xl_hit(p, True, True): pruned.append(p)
            else: walk(p)
        if match(n): hits.append((1 if isd else 0, p))
if not loaded:
    hits[:] = []; pruned[:] = []; dirs.clear(); mt = None
    for r in roots:
        if scope:                                          # a chosen file or folder is a hit by its own name too
            nm = r.rsplit("/", 1)[-1]
            if "\n" not in nm and match(nm) and (os.path.lexists(r)): hits.append((1 if os.path.isdir(r) else 0, r))
        if os.path.isdir(r) and not os.path.islink(r) and r not in dirs: walk(r)
    dirty = True
else:
    chg = set()
    for d, m in list(dirs.items()):                       # what changed on disk since the stash was made (a folder's time moves when an entry is made, removed or renamed)
        try:
            if os.stat(d).st_mtime_ns != m: chg.add(d)
        except OSError: chg.add(d); dirs.pop(d, None)
    if chg:
        hits[:] = [h for h in hits if os.path.dirname(h[1]) not in chg]
        pruned[:] = [p for p in pruned if os.path.dirname(p) not in chg]
        for d in sorted(chg): relist(d)
        dirty = True
    keep = []; todo = []
    for p in pruned:
        (keep if xl and xl_hit(p, True, True) else todo).append(p)
    if todo:                                               # a folder rule went away: walk only those folders, merge, keep the rest
        pruned[:] = keep
        for p in todo:
            if p not in dirs and not os.path.islink(p): walk(p)
        dirty = True
if sf and dirty:
    try:
        os.makedirs(sd, exist_ok=True)
        tmp = sf + ".%d.tmp" % os.getpid()
        with open(tmp, "w", encoding="utf-8", errors="surrogateescape") as f:
            f.write("BVKFS2\n")
            for d, m in dirs.items(): f.write("M\t%d\t%s\n" % (m, d))
            for p in pruned: f.write("P\t" + p + "\n")
            for isd, p in hits: f.write(("d\t" if isd else "f\t") + p + "\n")
            f.write("END\n")
        os.replace(tmp, sf)
        if mt is not None: os.utime(sf, (mt, mt))          # a top-up does not make the old matches younger
        old = sorted((os.path.join(sd, x) for x in os.listdir(sd) if not x.endswith(".tmp")), key=os.path.getmtime, reverse=True)
        for x in old[4:]: os.unlink(x)                     # four searches at most
    except OSError:
        pass
chosen = set(scope); seen = set(); vis = []
for isd, p in hits:                                        # the rules, laid over the stash (no twice, a chosen path must still exist)
    if p in seen or (xl and xl_hit(p, bool(isd))) or (p in chosen and not os.path.lexists(p)): continue
    seen.add(p); vis.append(p)
hits = vis
def key_stat(p, f):
    try:
        st = os.stat(p)
        return f(st, p)
    except OSError:
        return 0
rel = (lambda p: p.lower()) if scope else (lambda p: os.path.relpath(p, root).lower())
if   sm == "za":    hits.sort(key=rel, reverse=True)
elif sm == "new":   hits.sort(key=lambda p: key_stat(p, lambda s, _: s.st_mtime), reverse=True)
elif sm == "old":   hits.sort(key=lambda p: key_stat(p, lambda s, _: s.st_mtime))
elif sm == "big":   hits.sort(key=lambda p: key_stat(p, lambda s, q: 0 if os.path.isdir(q) else s.st_size), reverse=True)
elif sm == "small": hits.sort(key=lambda p: key_stat(p, lambda s, q: 0 if os.path.isdir(q) else s.st_size))
else:               hits.sort(key=rel)
out = sys.stdout.buffer
for p in hits:
    out.write(os.fsencode(p) + b"\n")
PYEOF
}

# Fill items[] (+ _REC_LABEL) with the recursive hits for query $1.
_filter_rec_fill() {
  local _tmp
  _tmp="$(_bvk_tmp)"
  _filter_rec_scan "$1" >"$_tmp" 2>/dev/null        # a long search gets its loading bar from smartload by itself
  mapfile -t items <"$_tmp"
  rm -f "$_tmp"
  _REC_LABEL=(); _REC_BASE="${path%/}"             # the label of a hit is cut from _REC_BASE when its row is drawn (displayer.sh), not stored per hit
  _filter_rec_active=true
  _items_presorted=true; _items_presorted_mode="${sort_mode:-az}"
  _meta_loaded=false; _win_lo=0; _win_hi=0
}

# rc 0 = a bare "=" (nothing typed after it) would leave the list exactly as it is: the hidden mode is the normal one and no exclude rule
# applies. Then it is not worth copying the whole list (3 copies of 100k paths: seconds on a phone, and what ran the app out of memory).
_filter_bare_noop() { [ "${filter_hidden_mode:-respect}" = "respect" ] && ! _filter_xe_prep; }

_filter_snapshot() {
  _all_items=("${items[@]}")
  _filter_src=("${items[@]}")
  [ "${filter_hidden_mode:-respect}" = "include" ] || return 0
  [ "${show_hidden_files:-false}" = "true" ] && return 0
  _filter_can_rescan_hidden || return 0
  # Re-list the folder WITH hidden files (same sort, same group prefix) and use
  # that as the search source. items[] is restored afterwards, so clearing the
  # filter brings back exactly the view you had.
  local -a _keep=("${items[@]}")
  local _keep_hidden="$show_hidden_files"
  show_hidden_files=true
  build_items_with_meta "$path" "${group_prefix:-}"
  apply_sort
  _filter_src=("${items[@]}")
  show_hidden_files="$_keep_hidden"
  items=("${_keep[@]}")
  _meta_loaded=false; _win_lo=0; _win_hi=0
}

# _filter_flat_native Q HM XL   rc 0 = items[] and _filter_map[] filled by `bvk-ls fflat`; rc 1 = not used (a short list, no native binary, an
# older one without fflat, a query with non-ASCII letters, a path with a newline): the shell loops in _filter_apply run as before.
# The paths go to ONE file per list (written again only when the list changed); the answer comes back as two files read with mapfile.
_filter_flat_native() {
  local q="$1" hm="$2" xl="$3" n="${#_filter_src[@]}" xf="" lsig
  (( n >= ${BVK_FILTER_C_MIN:-1500} )) || return 1
  declare -F _bvk_go_bin >/dev/null 2>&1 && _bvk_go_bin || return 1
  [ -n "$_FS_LIST" ] && [ -f "$_FS_LIST" ] || { _FS_LIST="$(_bvk_tmp fsrc)"; _FS_LSIG=""; }
  lsig="$n"$'\037'"${_filter_src[0]-}"$'\037'"${_filter_src[n/2]-}"$'\037'"${_filter_src[n-1]-}"
  if [ "$lsig" != "$_FS_LSIG" ] || [ ! -s "$_FS_LIST" ]; then
    printf '%s\n' "${_filter_src[@]}" >"$_FS_LIST" 2>/dev/null || return 1
    _FS_LSIG="$lsig"
  fi
  $xl && xf="$(_xe_files filter)"
  BVK_XE_FILES="$xf" "$_BVK_GO_BIN" fflat "$_FS_LIST" "$n" "$q" "${filter_mode:-partial}" "$hm" "$_FS_LIST.o" 2>/dev/null || return 1
  mapfile -t items <"$_FS_LIST.o.items"
  mapfile -t _filter_map <"$_FS_LIST.o.map"
  return 0
}

_filter_apply() {
  # a file name is at most 255 bytes: a longer query (a big paste) can match nothing — do not run it against every row
  local q; if [ "${#_filter_query}" -gt 255 ]; then q=$'\001'; else q="${_filter_query,,}"; fi
  local hm="${filter_hidden_mode:-respect}"
  # Recursive: search every sub-folder below the navigation path. With nothing
  # typed yet there is nothing to search for, so the normal list stays.
  if [ -n "$q" ] && _filter_is_recursive; then
    _filter_rec_fill "$q"
    _filter_map=(); _filter_map_active=false
    return 0
  fi
  _REC_LABEL=(); _REC_BASE=""; _filter_rec_active=false
  items=()
  _filter_map=()
  _filter_map_active=true
  local f bn bl i=0 j xl=false sig last="" n="${#_filter_src[@]}"
  _filter_xe_prep && xl=true                           # exclude list (xl): the rules are flags over the matches; a file or folder with a rule never shows
  # Nothing typed (a bare "="), no hidden names to leave out, no rule: every row stays, so the list IS the source. No loop at all
  # (the loops below took seconds per 100k rows on a phone, and six copies of the list are what ran the app out of memory).
  if [ -z "$q" ] && [ "$hm" != "exclude" ] && ! $xl; then
    items=("${_filter_src[@]}"); _filter_map=(); _filter_map_active=false
    _FS_SIG=""; _FS_P=(); _FS_I=()
    _meta_loaded=false; _win_lo=0; _win_hi=0
    return 0
  fi
  # A long list: bvk-ls matches it in one pass (match + hidden mode + exclude rules), the shell only reads the answer.
  if _filter_flat_native "$q" "$hm" "$xl"; then
    _FS_SIG=""; _FS_P=(); _FS_I=()
    _meta_loaded=false; _win_lo=0; _win_hi=0
    return 0
  fi
  (( n )) && last="${_filter_src[n-1]}"
  sig="$q"$'\037'"${filter_mode:-partial}"$'\037'"$hm"$'\037'"$n"$'\037'"${_filter_src[0]-}"$'\037'"$last"
  if [ "$sig" != "$_FS_SIG" ] || [ "$path" -nt "${_FS_STAMP:-/nonexistent}" ]; then   # the hit stash: the matches of THIS query in THIS list are found once (before any rule); a folder that changed since is read again
    _FS_P=(); _FS_I=()
    [ -n "$_FS_STAMP" ] || _FS_STAMP="$(_bvk_tmp fstamp)"
    : >"$_FS_STAMP"
    for f in "${_filter_src[@]}"; do
      bn="${f##*/}"
      if [ "$hm" = "exclude" ] && [[ "$bn" == .* ]]; then i=$(( i + 1 )); continue; fi
      bl="${bn,,}"
      if [ "${filter_mode:-partial}" = "exact" ]; then
        [[ "$bl" == "$q"* ]] && { _FS_P+=("$f"); _FS_I+=("$i"); }
      else
        [[ "$bl" == *"$q"* ]] && { _FS_P+=("$f"); _FS_I+=("$i"); }
      fi
      i=$(( i + 1 ))
    done
    _FS_SIG="$sig"
  fi
  for j in "${!_FS_P[@]}"; do
    $xl && _xe_hit "${_FS_P[j]}" && continue
    items+=("${_FS_P[j]}"); _filter_map+=("${_FS_I[j]}")
  done
  if [ -z "$q" ] || (( ${#_FS_P[@]} > 300000 )); then _FS_SIG=""; _FS_P=(); _FS_I=(); fi     # everything matches / a huge stash: not worth the memory
  _meta_loaded=false; _win_lo=0; _win_hi=0
}

_filter_clear() {
  [ "${_XE_SPEC_LIVE_filter:-0}" = 1 ] && _xe_spec_end filter      # the search is over: its Specific exclude list goes with it
  _filter_stash_drop                                                 # ... and so are its found matches (the next search looks at the disk again)
  items=("${_all_items[@]}")
  _REC_LABEL=(); _REC_BASE=""; _filter_rec_active=false; _filter_force_rec=false
  _filter_query=""
  _all_items=()
  _filter_src=()
  _filter_map=()
  _filter_map_active=false
  _meta_loaded=false; _win_lo=0; _win_hi=0
}

# "(shown/total)" denominator for the header
_filter_total_count() {
  # recursive hits have no "total" (it would be the whole tree): header says "N matches"
  if ${_filter_rec_active:-false}; then echo 0; return; fi
  if [ "${#_filter_src[@]}" -gt 0 ]; then echo "${#_filter_src[@]}"
  else echo "${#_all_items[@]}"; fi
}

# ── Imaginary-origin filter state

declare -g _imag_filter_active=false
declare -g _imag_filter_query=""
declare -g _imag_filter_committed=false   # an imaginary-origin filter result is on screen

# Single Python scan returns groups AND matching file paths together.
# Emits "G\t<char>\t<count>" lines, then "F\t<path>" lines.
# Group-menu "=" filter scan: "G<TAB>ch<TAB>n" lines then "F<TAB>path" lines.
# C `gfilter` first; Python when the binary is missing/fails or Unicode rules
# are needed (it prints nothing in that case, so there is no duplicate output).
_imag_filter_scan() {
  local q="$1" hid _h=0
  hid="$(_filter_effective_hidden)"; [ "$hid" = "true" ] && _h=1
  _BVK_META_SRC=""
  if declare -F _bvk_go_bin >/dev/null 2>&1 && _bvk_go_bin \
     && "$_BVK_GO_BIN" gfilter "$path" "$_h" "$group_prefix" "$q" "${filter_mode:-partial}" 2>/dev/null; then
    _BVK_LOAD_SRC=c
    return 0
  fi
  _BVK_LOAD_SRC=py
  _bvk_py_group "$path" "$group_prefix" "$q" "${filter_mode:-partial}" "$hid" <<'PYEOF'
import os, sys
path   = sys.argv[1]
pfx    = sys.argv[2].lower()
query  = sys.argv[3].lower()
mode   = sys.argv[4]
show_hidden = sys.argv[5] == "true"
pfx_len = len(pfx)

counts = {}
order  = []
paths  = []

try:
    with os.scandir(path) as it:
        for e in it:
            bn = e.name
            if bn in (".", ".."): continue
            if not show_hidden and bn.startswith("."): continue
            bl = bn.lower()
            if pfx and not bl.startswith(pfx): continue
            if len(bl) <= pfx_len: continue
            tail = bl[pfx_len:]
            if query:
                if mode == "exact":
                    if not tail.startswith(query): continue
                else:
                    if query not in tail: continue
            ch = group_key(tail[0] if tail else "")
            if ch not in counts:
                counts[ch] = 0
                order.append(ch)
            counts[ch] += 1
            paths.append(e.path)
except Exception as ex:
    sys.stderr.write(f"scandir: {ex}\n")

for ch in order:
    print(f"G\t{ch}\t{counts[ch]}")
for p in paths:
    print(f"F\t{p}")
PYEOF
}

# _imag_filter_regroup PATH...   group_counts / group_chars again from these paths (same grouping rule as the scan: group_key of browse.sh)
_imag_filter_regroup() {
  local _rf tag a b
  _rf="$(_bvk_tmp)"
  printf '%s\n' "$@" >"$_rf"
  group_counts=(); group_chars=()
  while IFS=$'\t' read -r tag a b; do
    [ "$tag" = G ] && { group_counts["$a"]="$b"; group_chars+=("$a"); }
  done < <(_bvk_py_group "$group_prefix" "$_rf" <<'PYEOF'
import sys
n = len(sys.argv[1])
counts = {}
order = []
for line in open(sys.argv[2], encoding="utf-8", errors="replace"):
    tail = line.rstrip("\n").rsplit("/", 1)[-1].lower()[n:]
    ch = group_key(tail[0] if tail else "")
    if ch not in counts:
        counts[ch] = 0
        order.append(ch)
    counts[ch] += 1
for ch in order:
    print(f"G\t{ch}\t{counts[ch]}")
PYEOF
)
  rm -f "$_rf"
}

_imag_filter_apply() {
  local q; if [ "${#_imag_filter_query}" -gt 255 ]; then q=$'\001'; else q="${_imag_filter_query,,}"; fi   # longer than any file name: matches nothing
  local threshold="${index_mode_threshold:-200}"

  # ── Recursive: matches from all sub-folders, always listed flat
  # (a group menu cannot drill into hits that live in different folders)
  if [ -n "$q" ] && _filter_rec_wanted && [ -d "$path" ]; then
    _filter_query="$_imag_filter_query"
    _imag_filter_committed=true
    imaginary_mode=false
    _all_items=()
    _imag_banner=""
    _filter_rec_fill "$q"
    _vp_mode="items"
    _vp_header_fn=_menu_header_flat
    _vp_footer_fn=_menu_footer_lines
    _hl_index=0
    _vp_cache_reset
    _vp_prime_rows
    _vp_redraw_in_place
    _print_input_line
    return 0
  fi
  _REC_LABEL=(); _filter_rec_active=false

  declare -gA group_counts=()
  group_chars=()
  local -a _paths=()
  local line tag a b

  local _gf; _gf="$(_bvk_tmp)"
  _imag_filter_scan "$q" >"$_gf"
  while IFS=$'\t' read -r tag a b; do
    case "$tag" in
      G) group_counts["$a"]="$b"; group_chars+=("$a") ;;
      F) _paths+=("$a") ;;
    esac
  done <"$_gf"
  rm -f "$_gf"

  # exclude list (xl): drop what a rule hides; the scan counted it in the groups, so they are counted again when the groups stay
  local _xn=0 _xp
  if _filter_xe_prep; then
    local -a _xk=()
    for _xp in "${_paths[@]}"; do _xe_hit "$_xp" && { _xn=$(( _xn + 1 )); continue; }; _xk+=("$_xp"); done
    _paths=("${_xk[@]}")
  fi

  local tot="${#_paths[@]}"
  _filter_query="$_imag_filter_query"
  _imag_filter_committed=true

  # ── Below threshold: drop out of imaginary, show the real files
  if [ "$tot" -le "$threshold" ]; then
    imaginary_mode=false
    items=("${_paths[@]}")
    _all_items=()
    _win_lo=0; _win_hi=0
    _meta_loaded=false
    _imag_banner=""
    _vp_mode="items"
    _vp_header_fn=_menu_header_flat
    _vp_footer_fn=_menu_footer_lines

  # ── Still above threshold: stay imaginary, groups reflect the filter
  else
    [ "$_xn" -gt 0 ] && _imag_filter_regroup "${_paths[@]}"
    imaginary_mode=true
    _all_items=()
    items=()
    _rebuild_imaginary_display "$tot"
    _vp_mode="imaginary"
    _vp_header_fn=_menu_header_imaginary
    _vp_footer_fn=_menu_footer_lines
  fi

  _hl_index=0
  _vp_cache_reset
  _vp_prime_rows
  _vp_redraw_in_place
  _print_input_line
}

# Called when the leading "=" is backspaced away. Re-checks the base state;
# may return to imaginary, or drop to flat if the base is already small.
_imag_filter_restore() {
  _REC_LABEL=(); _filter_rec_active=false; _filter_force_rec=false
  _filter_query=""
  _imag_filter_committed=false
  _imag_banner=""
  local threshold="${index_mode_threshold:-200}"
  local total
  total=$(count_items_in_path "$path")
  total="${total:-0}"

  if [ "$total" -gt "$threshold" ] && ! $force_show; then
    imaginary_mode=true
    items=()
    _all_items=()
    get_imaginary_groups "$path" "$group_prefix"
    local tot=0
    for ch in "${group_chars[@]}"; do
      tot=$(( tot + ${group_counts[$ch]:-0} ))
    done
    _rebuild_imaginary_display "$tot"
    _vp_mode="imaginary"
    _vp_header_fn=_menu_header_imaginary
  else
    imaginary_mode=false
    if [ -n "$group_prefix" ]; then
      _bvk_load_prefix_items "$path" "$group_prefix"
      _all_items=("${items[@]}")
    else
      build_items_with_meta "$path" ""
      apply_sort
    fi
    _vp_mode="items"
    _vp_header_fn=_menu_header_flat
  fi
  _vp_footer_fn=_menu_footer_lines

  _hl_index=0
  _vp_cache_reset
  _vp_prime_rows
  _vp_redraw_in_place
  _print_input_line
}

# ── Input handlers

# The line (_buf) was changed by an editing key (Backspace, Delete, cut, a word delete, a paste, undo ...): the live "=" filter follows
# the new text.  An emptied line, or a text that no longer starts with "=", ends the filter and brings the list back
# (a lone "=" stays a filter with no text, as Backspace from "=a" always did).
# (A recursive query only edits the text: the search runs on Enter.)
_filter_resync() {
  # ── Imaginary-origin filter
  if ${_imag_filter_active:-false}; then
    if [[ "$_buf" != =* ]]; then
      _imag_filter_active=false
      _imag_filter_query=""
      _imag_filter_restore
      return 0
    fi
    _imag_filter_query="${_buf:1}"
    if _filter_deferred_buf; then _print_input_line; return 0; fi
    _filter_force_rec=false
    _imag_filter_apply
    return 0
  fi

  # ── Flat filter
  if [[ "$_buf" == =* ]]; then
    if _filter_deferred_buf; then _print_input_line; return 0; fi
    _filter_force_rec=false
    _filter_query="${_buf:1}"
    _filter_apply
    _hl_index=0
    _vp_count
    _vp_cache_reset
    _vp_prime_rows
    _vp_redraw_in_place
    return 0
  fi
  _filter_clear
  _hl_index=0
  _vp_count
  _vp_cache_reset
  _vp_prime_rows
  _vp_redraw_in_place
  return 0
}

_filter_on_char() {
  local key="$1"

  # ── Imaginary-origin filter already active
  if ${_imag_filter_active:-false}; then
    if [[ "$_buf" == =* ]]; then
      # "==" only means something where a recursive search is possible
      if [ "$_buf" = "=" ] && [ "$key" = "=" ] && ! _filter_rec_context; then return 0; fi
      _buf="${_buf:0:_pos}${key}${_buf:_pos}"
      _pos=$(( _pos + ${#key} ))
      _imag_filter_query="${_buf:1}"
      # recursive query: only collect the text, the search runs on Enter
      if _filter_deferred_buf; then _print_input_line; return 0; fi
      _imag_filter_apply
      return 0
    fi
    _imag_filter_active=false
    _imag_filter_query=""
    _filter_query=""
  fi

  # ── Enter imaginary-origin filter (type = at empty buffer)
  if ${imaginary_mode:-false} || ${_imag_filter_committed:-false}; then
    if [ -z "$_buf" ] && [ "$key" = "=" ]; then
      _imag_filter_active=true
      _filter_force_rec=false
      _imag_filter_query=""
      _buf="="; _pos=1
      _print_input_line
      return 0
    fi
    return 1
  fi

  # ── Flat filter
  if [[ "$_buf" == =* ]] || { [ -z "$_buf" ] && [ "$key" = "=" ]; }; then
    if [ -z "$_buf" ] && [ "$key" = "=" ]; then
      # A committed filter (Enter on =text) already holds the original list in
      # _filter_src — re-filter from that instead of from the filtered rows.
      # A bare "=" that would leave the list exactly as it is (_filter_bare_noop) copies nothing: the first letter takes the snapshot.
      [ "${#_filter_src[@]}" -eq 0 ] && ! _filter_bare_noop && _filter_snapshot
      _filter_force_rec=false
    fi
    # "==" only means something where a recursive search is possible
    if [ "$_buf" = "=" ] && [ "$key" = "=" ] && ! _filter_rec_context; then return 0; fi
    _buf="${_buf:0:_pos}${key}${_buf:_pos}"
    _pos=$(( _pos + ${#key} ))
    # recursive query ("==text", or "=text" with Search depth On): only collect the
    # text — walking the whole tree per keystroke is far too slow. Enter runs it.
    if _filter_deferred_buf; then _print_input_line; return 0; fi
    _filter_query="${_buf:1}"
    # a bare "=" with nothing to narrow: the list on screen stays as it is (no copy of 100k rows, no redraw)
    if [ -z "$_filter_query" ] && [ "${#_filter_src[@]}" -eq 0 ]; then _print_input_line; return 0; fi
    [ "${#_filter_src[@]}" -eq 0 ] && _filter_snapshot
    _filter_apply
    _hl_index=0
    _vp_count
    _vp_cache_reset
    _vp_prime_rows
    _vp_redraw_in_place
    _print_input_line
    return 0
  fi
  return 1
}

# ── text that can no longer be a command IS a filter ────────────────────────
# Typing on a filtering list waits while the text can still grow into (or already is) a command; the first key that rules every command out
# turns the line into  =text.  Only text that starts with a letter or _ is judged: .s .d …, -h, @text, numbers and ranges stay as typed.
_filter_could_be_cmd() {          # TEXT → rc 0 = keep waiting
  local t="${1,,}" k i
  [[ "$t" =~ ^a-[0-9,\ -]*$ ]] && return 0                               # a-4,6 : select all but
  ${imaginary_mode:-false} && (( ${#t} == 1 )) && return 0               # grouped view: one letter opens its group
  _cm_table_build "${_CM_MAP:-main}"
  for k in "${_ct_key[@]}" "${!_CM_LOCAL[@]}"; do
    [[ "$k" == "$t"* || "$t" == "$k "* ]] && return 0                     # still being typed, or a command with arguments
  done
  for (( i=0; i<${#_ct_key[@]}; i++ )); do
    k="${_ct_key[i]}"
    case "${_ct_kind[i]}" in
      prefix) [[ "$t" == "$k"* ]] && return 0 ;;                         # c-1,3
      word)   [[ "$t" == "$k."* ]] && return 0 ;;
    esac
  done
  return 1
}
_filter_auto() {                  # rc 0 = _buf was turned into a live filter (drawn)
  [[ "$_buf" =~ ^[[:alpha:]_] ]] || return 1
  [[ " ${FUNCNAME[*]} " == *" _read_choice_filtered "* ]] || return 1    # only prompts that support "="
  _cm_on || return 1
  [ "$_CM_BOOTED" = 1 ] || _cm_boot
  _filter_could_be_cmd "$_buf" && return 1
  local t="$_buf" at="$_pos"
  _buf=""; _pos=0
  _filter_on_char "="
  _filter_on_char "$t"
  _pos=$(( at + 1 ))
  _print_input_line
  return 0
}

# ── Enter on "=text": keep the filter, redraw, ask again ────────────────────
# The loops used to treat "=text"+Enter as an unknown command and rebuild the
# full list, so the next number picked from the UNFILTERED list. Now the
# filtered rows stay put and the next number resolves against what you see.
#   =text + Enter   keep the filter (redraw clean, prompt again)
#   =      + Enter   clear the filter
_filter_commit() {
  _imag_filter_active=false          # leave the typed query; result stays
  local c="$choice" q="" rec=false
  [ "$c" = "==" ] && c="="           # "==" + Enter with no text = clear, like "="
  if [ "$c" = "=" ]; then
    if ${_imag_filter_committed:-false}; then
      _imag_filter_query=""
      _imag_filter_restore           # redraws by itself
      return 0
    fi
    if [ "${#_filter_src[@]}" -gt 0 ] || [ -n "$_filter_query" ]; then _filter_clear; fi
    _hl_index=0
    _vp_render_from_top
    return 0
  fi

  # "==text" (always) or "=text" with Search depth On: the search runs NOW, once.
  if _filter_rec_context; then
    if [[ "$c" == ==* ]]; then q="${c:2}"; rec=true; _filter_force_rec=true
    elif [ "${filter_recursive:-false}" = "true" ]; then q="${c:1}"; rec=true; _filter_force_rec=false
    fi
  fi
  if $rec && [ -n "$q" ]; then
    # cursor hidden FIRST (no white box on the "S" of Select while searching), then back up to
    # the prompt row — _read_choice left the cursor one row below the input line.  It is shown
    # again once the screen has been redrawn.
    [ "${_SL_WANT:-0}" = 1 ] && _sl_pulse          # smartload: this moves the cursor by hand
    builtin printf '\033[?25l\033[1A\r'
    if ${imaginary_mode:-false} || ${_imag_filter_committed:-false}; then
      _imag_filter_query="$q"
      _imag_filter_apply             # redraws by itself
    else
      [ "${#_filter_src[@]}" -eq 0 ] && _filter_snapshot
      _filter_query="$q"
      _filter_apply
      _hl_index=0
      _vp_count
      _vp_cache_reset
      _vp_prime_rows
      _vp_redraw_in_place
    fi
    builtin printf '\033[?25h'
    return 0
  fi
  _hl_index=0
  _vp_render_from_top
}

# ── THE rule: a filter that is on stays on across a screen switch ───────────
# Every loop rebuilds its list at the top of each round (_filter_reset_state + a fresh scan), so a command that opens another screen
# (s, h, fx, sw, wf, -h, f, i ...) and comes back used to wipe the filter, while cc (it never leaves the read) kept it.  Now ONE pair
# of functions, called from _read_choice_filtered (the reader of every loop, so no loop has its own copy):
#   _filter_keep_capture   a command was typed while a filter is on → remember the filter for THIS place of THIS loop
#   _filter_keep_restore   the same loop reads again at the same place with the filter gone → apply it again, to the FRESH list
# "Place" = the loop (its function), the folder / sub-level / tab it shows (_FK_WHERE, the tab variables of tabmenu) — so going into a
# folder, up, to another tab or to another loop leaves the old filter behind, as before.  A note is used once (restore consumes it).
# A loop of another owner that reads at the same depth or shallower is not an ancestor: whatever it left behind is stale and dropped.
# The Workflows list (wf) is a place of its own on the SAME loop: notes of the folder it was typed in wait there until  u  comes back.
# A new screen that shows "where am I" in one more variable adds its name to _FK_WHERE; nothing else changes.
declare -ga _FK_REC=()          # notes: owner US depth US where US force US query  (US = $'\037')
declare -g  _FK_SIG=""
_FK_WHERE="path group_prefix _fav_on _fx_adf_cur_staging _rl_cur _AU_SCREEN _AU_PLAN_LEVEL _API_SVC _XUI_DEPTH"

_filter_is_on() { [ -n "${_filter_query:-}" ]; }

# The place is a list of  name=value  pairs (RS between them).  A note is the SAME place when every name it recorded still has its value:
# a name the note never saw (a screen's tab variable that only exists since its file was loaded, e.g. by the screen the person just left)
# is not part of that place.  Unset and empty read as 0, so a variable that a lazy file creates later (_XUI_DEPTH) does not look changed.
_filter_keep_sigset() {          # → _FK_SIG (a global: no subshell on every command)
  local v RS=$'\036'; _FK_SIG="@crumbs=${_gv_crumbs[*]-}"
  for v in $_FK_WHERE "${_TM_VAR[@]}"; do _FK_SIG+="$RS$v=${!v:-0}"; done
}
_filter_keep_samesig() {         # NOTE'S SIG → 0 when every name in it has the same value now
  local RS=$'\036' p k cur
  local -a ps
  IFS=$RS read -ra ps <<< "$1"
  for p in "${ps[@]}"; do
    k="${p%%=*}"
    if [ "$k" = "@crumbs" ]; then cur="${_gv_crumbs[*]-}"; else cur="${!k:-0}"; fi
    [ "$cur" = "${p#*=}" ] || return 1
  done
}
# _filter_keep_field NOTE N → _FK_F  (1 owner · 2 depth · 3 place · 4 force · 5 query)
_filter_keep_field() {
  local US=$'\037' r="$1" i
  for (( i = 1; i < $2; i++ )); do r="${r#*"$US"}"; done
  [ "$2" = 5 ] && { _FK_F="$r"; return 0; }
  _FK_F="${r%%"$US"*}"
}

_filter_keep_capture() {         # $1 owner (the loop's function)  $2 its call depth
  local US=$'\037' r n=() ro rd
  _filter_keep_sigset
  for r in "${_FK_REC[@]}"; do                                                             # an older note of this very place goes
    _filter_keep_field "$r" 1; ro="$_FK_F"; _filter_keep_field "$r" 2; rd="$_FK_F"; _filter_keep_field "$r" 3
    [ "$ro" = "$1" ] && [ "$rd" = "$2" ] && _filter_keep_samesig "$_FK_F" || n+=("$r")
  done
  if _filter_is_on; then
    n+=("$1$US$2$US$_FK_SIG$US${_filter_force_rec:-false}$US$_filter_query")
    [ "${_XE_SPEC_USED_filter:-0}" = 1 ] && _XE_SPEC_OWNER_filter="$1"            # the loop whose search used the Specific exclude list (erased if that place is left)
  fi
  _FK_REC=("${n[@]}")
}

_filter_keep_restore() {         # $1 owner  $2 depth  [$3 early = BEFORE the first draw of the list: only the items are narrowed, nothing is drawn]
  (( ${#_FK_REC[@]} )) || return 0
  [ "${3:-}" = early ] && ${imaginary_mode:-false} && return 0       # the grouped scan draws by itself: its note waits for the late call
  local US=$'\037' r n=() hit="" ro rd rest rf rq
  _filter_keep_sigset
  for r in "${_FK_REC[@]}"; do
    ro="${r%%"$US"*}"; rest="${r#*"$US"}"; rd="${rest%%"$US"*}"
    if [ "$ro" != "$1" ]; then
      [ "$rd" -ge "$2" ] || n+=("$r")                      # an ancestor's note waits; a loop that was left (same depth or shallower) leaves a stale one
    elif [ "$rd" = "$2" ] && { _filter_keep_field "$r" 3; _filter_keep_samesig "$_FK_F"; }; then
      hit="$r"                                             # this place: used below, once
    elif _wfv_on; then
      n+=("$r")                                            # on the Workflows list the notes of this loop wait for  u
    fi
  done
  _FK_REC=("${n[@]}")
  if [ -z "$hit" ]; then
    # the loop that ran the search reads again somewhere else (a folder was entered, u): that search is over, so is its Specific exclude list
    [ "${_XE_SPEC_USED_filter:-0}" = 1 ] && [ "${_XE_SPEC_OWNER_filter:-}" = "$1" ] && _xe_spec_end filter
    return 0
  fi
  _filter_is_on && return 0                                # the loop kept its filter itself (it did not rebuild): nothing to put back
  _filter_keep_field "$hit" 4; rf="$_FK_F"; _filter_keep_field "$hit" 5; rq="$_FK_F"
  if [ "${3:-}" = early ]; then                            # the list is not on the screen yet: narrow it, the first draw then shows the filtered list
    _filter_force_rec="$rf"
    [ "${#_filter_src[@]}" -eq 0 ] && _filter_snapshot
    _filter_query="$rq"
    _filter_apply
    _hl_index=0
    return 0
  fi
  [ "${_SL_WANT:-0}" = 1 ] && _sl_pulse                    # smartload: this moves the cursor by hand
  builtin printf '\033[?25l'                               # no white box on the prompt while a recursive search runs
  _filter_force_rec="$rf"
  if ${imaginary_mode:-false}; then
    _imag_filter_query="$rq"
    _imag_filter_apply                                     # redraws by itself
  else
    [ "${#_filter_src[@]}" -eq 0 ] && _filter_snapshot
    _filter_query="$rq"
    _filter_apply
    _hl_index=0
    _vp_count
    _vp_cache_reset
    _vp_prime_rows
    _vp_redraw_in_place
  fi
  builtin printf '\033[?25h'
}

# Drop-in replacement for _read_choice in every loop.
# _filter_keep_restore_early   the loop calls it right BEFORE it draws its list: a filter that was on before a screen switch is already
# applied to that first draw.  Without it the full list was drawn first and the filter appeared only after the idle loading that runs
# between the draw and the read (seconds on a slow machine) = the flicker.  Same owner / depth as _read_choice_filtered computes.
_filter_keep_restore_early() { _filter_keep_restore "${FUNCNAME[1]:-main}" "${#FUNCNAME[@]}" early; }

_read_choice_filtered() {
  local _fk_o="${FUNCNAME[1]:-main}" _fk_d="${#FUNCNAME[@]}"
  _filter_keep_restore "$_fk_o" "$_fk_d"                   # back from a screen this loop opened: the filter it had is on again
  while true; do
    _read_choice
    case "$choice" in
      =*) _filter_commit ;;
      *)  _filter_keep_capture "$_fk_o" "$_fk_d"; return 0 ;;
    esac
  done
}

_st_fm_build() {
  _st_reset
  _st_add h "Match"
  _st_eq "$filter_mode" partial; _st_add r "Partial" "$_o" "=config → longword_xdconfig" m:partial
  _st_eq "$filter_mode" exact;   _st_add r "Exact"   "$_o" "=config → config_file"       m:exact
  _st_add h "Hidden files"
  _st_eq "$filter_hidden_mode" respect; _st_add r "Follow the hidden-files setting" "$_o" "" h:respect
  _st_eq "$filter_hidden_mode" include; _st_add r "Always include"                  "$_o" "" h:include
  _st_eq "$filter_hidden_mode" exclude; _st_add r "Always exclude"                  "$_o" "" h:exclude
  _st_add h "Recursive"
  _st_eq "$filter_recursive" false; _st_add r "Off  (this folder only)"                "$_o" "" r:false
  _st_eq "$filter_recursive" true;  _st_add r "On   (all sub-folders from this path)"  "$_o" "" r:true
}
_st_fm_act() {
  _lm_need bashbasicsbyvk_settings_ui.sh      # a settings callback: reads _st_tag
  case "${_st_tag[$1]}" in
    m:*) filter_mode="${_st_tag[$1]#m:}" ;;
    h:*) filter_hidden_mode="${_st_tag[$1]#h:}" ;;
    r:*) filter_recursive="${_st_tag[$1]#r:}" ;;
  esac
  save_settings
}
filter_mode_settings() { _st_run "Search filter  (=)" _st_fm_build _st_fm_act; }
