# bashbasicsbyvk_displayer.sh
# ════════════════════════════════════════════════════════════════════════════
# Windowed JIT displayer. Aggressive ProcessPoolExecutor on all stat-heavy
# paths; async background pool for recursive directory sizes.
#
# Layer 1  — Name index   : Python scandir, sorted by name or stat sort.
# Layer 2  — Hot window   : ±60 rows, batch stat via ProcessPoolExecutor.
# Layer 3  — Recursive    : async background pool, splits top dirs by subdir
#                           fanout. Never blocks render.
# ════════════════════════════════════════════════════════════════════════════


# ── Native (C) fast path: use bvk-ls when installed, else fall back to Python ─────────
# _BVK_GO_WHY records why the native binary is NOT in use (read by the `health` command).
declare -g _BVK_GO_WHY=""
# _bvk_engine_target (which prebuilt binary fits this machine) lives in bashbasicsbyvk_engine_target.sh, loaded before this file.

# _bvk_pathfind NAME -> _BVK_PF = the first executable file called NAME on PATH ("" and return 1 when none). No $(command -v ...): that forks a subshell.
_bvk_pathfind() {
  _BVK_PF=""
  local _pd; local -a _pds=()
  IFS=: read -r -a _pds <<< "$PATH"
  for _pd in "${_pds[@]}"; do
    [ -n "$_pd" ] || _pd=.
    if [ -f "$_pd/$1" ] && [ -x "$_pd/$1" ]; then _BVK_PF="$_pd/$1"; return 0; fi
  done
  return 1
}

_bvk_go_bin() {
  if [ -z "${_BVK_GO_BIN+x}" ]; then
    _BVK_GO_BIN=""
    _BVK_GO_WHY=""
    if [ "${BVK_NO_GO:-0}" = "1" ]; then
      _BVK_GO_WHY="BVK_NO_GO=1 is set — the C engine is switched off on purpose"
    else
      local _m _os _b _o _d _c _old=""
      local _BVK_PROBE_OK="${HOME}/.bashbasicsbyvk/engine.ok"
      local -a _cand=()
      _bvk_engine_target; _m="$_bet_m"; _os="$_bet_os"
      [ -n "$_m" ] || _BVK_GO_WHY="no prebuilt bvk-ls for CPU '$(uname -m)'"
      _bvk_pathfind o; _o="$_BVK_PF"; _d="${_o%/*}"
      _bvk_pathfind bvk-ls; _cand=("$_BVK_PF")
      if [ -n "$_m" ]; then
        _bvk_pathfind "bvk-ls-$_os-$_m"
        _cand+=("$_d/../bashbasicsbyvk/bin/bvk-ls-$_os-$_m" "$_BVK_PF")
      fi
      [ -n "$_BVK_GO_WHY" ] || _BVK_GO_WHY="no bvk-ls binary found (looked next to 'o' and on PATH)"
      for _b in "${_cand[@]}"; do
        [ -n "$_b" ] && [ -f "$_b" ] || continue
        [ -x "$_b" ] || chmod +x "$_b" 2>/dev/null
        [ -x "$_b" ] || { _BVK_GO_WHY="$_b exists but is not executable"; continue; }
        # a binary that already passed both checks below is trusted until it changes: its path is in $_BVK_PROBE_OK and the binary is not
        # newer than that file (an upgrade or a re-download makes it newer -> probed again). Builtins only: the two checks below are two
        # launches of bvk-ls (~90 ms on a phone) on every start. `health` and BVK_NO_GO are not affected; delete the file to force a probe.
        if [ -r "$_BVK_PROBE_OK" ]; then
          IFS= read -r _c < "$_BVK_PROBE_OK"
          if [ "$_c" = "$_b" ] && ! [ "$_b" -nt "$_BVK_PROBE_OK" ]; then _BVK_GO_BIN="$_b"; _BVK_GO_WHY=""; break; fi
        fi
        # self-test: skip binaries the OS refuses to run. Probe $HOME, not "/":
        # Android denies apps access to the filesystem root, so "count /" fails
        # even for a perfectly working binary.
        "$_b" count "${HOME:-.}" 0 >/dev/null 2>&1 || { _BVK_GO_WHY="$_b failed its self-test (run: health)"; continue; }
        # a stale copy (e.g. an old bvk-ls left in $PREFIX/bin) has no `group` command: keep it
        # only as a last resort and keep looking for a current one
        case "$("$_b" group 2>&1 </dev/null)" in
          *'unknown command'*) [ -n "$_old" ] || _old="$_b"; _BVK_GO_WHY="$_b is out of date (no 'group' command)"; continue ;;
        esac
        _BVK_GO_BIN="$_b"; _BVK_GO_WHY=""
        [ -d "${_BVK_PROBE_OK%/*}" ] && printf '%s\n' "$_b" > "$_BVK_PROBE_OK" 2>/dev/null
        break
      done
      [ -z "$_BVK_GO_BIN" ] && [ -n "$_old" ] && _BVK_GO_BIN="$_old"
    fi
  fi
  [ -n "$_BVK_GO_BIN" ]
}

# ── Load-source tracking (kept for the lang command; no longer printed in any header)
# _BVK_LOAD_SRC : who listed / searched the current menu   (c | py | "")
# _BVK_META_SRC : who produced the visible rows' metadata  (c | py | "")
declare -g _BVK_LOAD_SRC=""
declare -g _BVK_META_SRC=""
declare -g _BVK_GROUP_SRC=""         # who grouped the rows (Group by): c | py | "" (not grouped)

# Scratch file for listings. Results are read back with `mapfile < file`:
# bash reads a pipe/process-substitution ONE BYTE at a time, which made
# `mapfile -t items < <(cmd)` ~30x slower than the listing itself (200k files:
# ~1.1 s from a pipe vs ~35 ms from a regular file).
# No mktemp (a process, ~25 ms on a phone): the name is built in bash. $_BVK_DSIZE_TMP is this session's private folder (removed on exit).
#   _bvk_tmp        -> a fresh unique file (callers rm it)
#   _bvk_tmp <tag>  -> ONE re-used file per tag and shell ($$ is the same in a $(...) subshell): callers truncate it with  : >"$f"
#                      instead of rm, so nothing piles up and no rm process runs. Never use a tag from a background job.
_bvk_tmp() {
  local _d="${_BVK_DSIZE_TMP:-}" _n
  if [ -z "$_d" ] || [ ! -d "$_d" ]; then mktemp; return; fi
  if [ -n "${1:-}" ]; then _n="$_d/$1.$$"
  else _n="$_d/ld.$$.$RANDOM$RANDOM"; fi
  : >"$_n" 2>/dev/null || { mktemp; return; }
  printf '%s\n' "$_n"
}

# _bvk_fill_items <python-fallback-fn> <bvk-ls subcommand> args...
# Fills items[] from the C binary, or from the Python fallback (called with the
# same args minus the subcommand) when the binary is missing / fails.
_bvk_fill_items() {
  local _fb="$1"; shift
  local _f; _f="$(_bvk_tmp fill)" || return 1
  if _bvk_go_bin && "$_BVK_GO_BIN" "$@" >"$_f" 2>/dev/null; then
    _BVK_LOAD_SRC=c
  else
    _BVK_LOAD_SRC=py
    "$_fb" "${@:2}" >"$_f" 2>/dev/null
  fi
  mapfile -t items <"$_f"
  case "$_f" in "${_BVK_DSIZE_TMP:-/nonexistent}"/*) : >"$_f" ;; *) rm -f "$_f" ;; esac   # our re-used file: truncate (no process); a mktemp fallback file: remove
}

# ── Core arrays

declare -gA item_size=()
declare -gA item_mtime=()
declare -gA item_icon=()
declare -gA item_children=()
declare -gA item_dsize=()          # recursive dir size cache
declare -g  _meta_loaded=false
declare -g  _hl_index=0

declare -g _win_lo=0
declare -g _win_hi=0
_BVK_WIN_RADIUS=60

declare -g _items_presorted=false
declare -g _items_presorted_mode=""

# Async recursive dir-size job state
declare -g _BVK_DSIZE_JOB_PID=""
declare -g _BVK_DSIZE_JOB_IN=""
declare -g _BVK_DSIZE_JOB_OUT=""
declare -g _BVK_DSIZE_JOB_GEN=0     # the cache generation the running job started in
declare -g _RS_SIG=""               # _resort_by_size: the input it last ranked, and its answer
declare -ga _RS_OUT=()
declare -g _RS_SIG_OUT=""
declare -g _BVK_DSIZE_GEN=0         # bumped by _dsize_invalidate: a job from an older generation is thrown away
declare -g _BVK_DSIZE_VER=0         # bumped when item_dsize gets new numbers: _resort_by_size ranks the list again (at the next redraw, never live)
declare -g _BVK_DSIZE_LOADED=0      # the disk cache was read into item_dsize this session
declare -gA _dsz_fresh=()           # folder -> the _BVK_DSIZE_GEN it was measured in; a number from an older generation or from the disk cache is only a hint
declare -g _BVK_DSIZE_CACHE="${BVK_DSIZE_CACHE:-${HOME}/.bashbasicsbyvk/dsize.cache}"   # folder sizes of earlier sessions: path|bytes, newest line wins

# Per-session temp dir for job scratch
# (an exported name inherited from an earlier session may point to a folder that is gone: every _bvk_tmp call then fell back to mktemp + rm)
if [ -z "${_BVK_DSIZE_TMP:-}" ] || [ ! -d "$_BVK_DSIZE_TMP" ]; then
  _BVK_DSIZE_TMP="$(mktemp -d -t bvk-dsize.XXXXXX 2>/dev/null)"
  export _BVK_DSIZE_TMP
fi

# ── Rendering helpers

_highlight()   { printf '\033[1;7m%s\033[0m' "$1"; }
_highlight_v() { _hl_out=$'\033[1;7m'"$1"$'\033[0m'; }

# ── Icon detection (window-fetch fallback only)

_is_archive() {
  local lower="${1##*/}"; lower="${lower,,}"
  case "$lower" in
    *.tar.gz|*.tar.bz2|*.tar.xz|*.tar.zst|*.tar.lz|*.tar.lzma|*.tar.lz4|*.tar.Z|*.tar.sz|*.tar.br) return 0 ;;
    *.zip|*.skill|*.7z|*.rar|*.tar|*.tgz|*.tbz|*.tbz2|*.txz|*.tzst) return 0 ;;
    *.gz|*.bz2|*.xz|*.zst|*.lz|*.lzma|*.lz4|*.Z|*.zz|*.br|*.sz) return 0 ;;
    *.jar|*.war|*.ear|*.apk|*.aab|*.ipa) return 0 ;;
    *.deb|*.rpm|*.pkg|*.snap|*.flatpak) return 0 ;;
    *.dmg|*.iso|*.img|*.wim|*.cab) return 0 ;;
    *.arj|*.lzh|*.lha|*.ace|*.arc|*.zoo|*.sit|*.sitx|*.sea) return 0 ;;
    *.cpio|*.shar|*.pax|*.hqx|*.bin) return 0 ;;
    *) return 1 ;;
  esac
}

_is_image() {
  local lower="${1##*/}"; lower="${lower,,}"
  case "$lower" in
    *.jpg|*.jpeg|*.png|*.gif|*.bmp|*.tif|*.tiff|*.webp|*.avif|*.heic|*.heif) return 0 ;;
    *.ico|*.cur|*.psd|*.psb|*.xcf|*.ppm|*.pgm|*.pbm|*.pnm|*.pfm|*.pam|*.xbm|*.xpm|*.tga) return 0 ;;
    *.dds|*.exr|*.hdr|*.sgi|*.rgb|*.rgba|*.svg|*.svgz|*.ai|*.eps) return 0 ;;
    *.raw|*.cr2|*.cr3|*.nef|*.nrw|*.arw|*.srf|*.sr2|*.orf|*.rw2|*.rwl) return 0 ;;
    *.pef|*.ptx|*.dng|*.raf|*.mrw|*.dcr|*.kdc|*.erf|*.x3f|*.srw|*.bay) return 0 ;;
    *.apng|*.flif|*.jxl|*.jp2|*.jpx|*.j2k|*.jpf|*.jpm|*.mj2) return 0 ;;
    *) return 1 ;;
  esac
}

_is_executable() {
  local lower="${1##*/}"; lower="${lower,,}"
  [ -x "$1" ] && [ -f "$1" ] && return 0
  case "$lower" in
    *.sh|*.bash|*.zsh|*.fish|*.ksh|*.csh|*.tcsh|*.dash) return 0 ;;
    *.py|*.pyc|*.pyo|*.pyw|*.rb|*.pl|*.pm|*.lua|*.tcl|*.tk) return 0 ;;
    *.js|*.mjs|*.cjs|*.ts|*.mts|*.cts) return 0 ;;
    *.class|*.jar|*.exe|*.com|*.out|*.elf|*.o|*.a|*.lib) return 0 ;;
    *.bat|*.cmd|*.ps1|*.psm1|*.psd1|*.vbs|*.vbe|*.wsf|*.wsh) return 0 ;;
    *.app|*.command|*.run|*.wasm|*.beam|*.elc|*.rbc|*.luac) return 0 ;;
    *) return 1 ;;
  esac
}

_is_plugin() {
  local lower="${1##*/}"; lower="${lower,,}"
  case "$lower" in
    *.crx|*.xpi|*.safariextz|*.vsix|*.visx|*.natvis|*.sublime-package) return 0 ;;
    *.plugin|*.bundle|*.kext|*.mdimporter) return 0 ;;
    *.addon|*.addin|*.adp|*.vst|*.vst3|*.au|*.lv2|*.ladspa|*.dssi) return 0 ;;
    *.sketchplugin|*.figma|*.xdx) return 0 ;;
    *) return 1 ;;
  esac
}

# _py_icon_prelude — the ONE copy of the python fallback's imports, extension tables, icon() and _pick_ctx().
# Printed in front of each embedded python body below (_py_scan_python, _py_meta_python), so a table
# edit lands in both. (The Go / C engines have their own tables: bvk-ls/src/bashbasicsbyvk_icon.c.)
_py_icon_prelude() {
cat <<'PYEOF'
import os, sys, stat as st_mod
import multiprocessing as mp

_ARCHIVE_MULTI = (".tar.gz",".tar.bz2",".tar.xz",".tar.zst",".tar.lz",
                  ".tar.lzma",".tar.lz4",".tar.z",".tar.sz",".tar.br")
_ARCHIVE = frozenset((".zip",".skill",".7z",".rar",".tar",".tgz",".tbz",".tbz2",".txz",".tzst",
    ".gz",".bz2",".xz",".zst",".lz",".lzma",".lz4",".z",".zz",".br",".sz",
    ".jar",".war",".ear",".apk",".aab",".ipa",".deb",".rpm",".pkg",".snap",".flatpak",
    ".dmg",".iso",".img",".wim",".cab",".arj",".lzh",".lha",".ace",".arc",".zoo",
    ".sit",".sitx",".sea",".cpio",".shar",".pax",".hqx",".bin"))
_IMAGE  = frozenset((".jpg",".jpeg",".png",".gif",".bmp",".tif",".tiff",".webp",
    ".avif",".heic",".heif",".ico",".cur",".psd",".psb",".xcf",".ppm",".pgm",
    ".pbm",".pnm",".pfm",".pam",".xbm",".xpm",".tga",".dds",".exr",".hdr",
    ".sgi",".rgb",".rgba",".svg",".svgz",".ai",".eps",".raw",".cr2",".cr3",
    ".nef",".nrw",".arw",".srf",".sr2",".orf",".rw2",".rwl",".pef",".ptx",
    ".dng",".raf",".mrw",".dcr",".kdc",".erf",".x3f",".srw",".bay",
    ".apng",".flif",".jxl",".jp2",".jpx",".j2k",".jpf",".jpm",".mj2"))
_PLUGIN = frozenset((".crx",".xpi",".safariextz",".vsix",".visx",".natvis",
    ".sublime-package",".plugin",".bundle",".kext",".mdimporter",
    ".addon",".addin",".adp",".vst",".vst3",".au",".lv2",".ladspa",".dssi",
    ".sketchplugin",".figma",".xdx"))
_EXEC   = frozenset((".sh",".bash",".zsh",".fish",".ksh",".csh",".tcsh",".dash",
    ".py",".pyc",".pyo",".pyw",".rb",".pl",".pm",".lua",".tcl",".tk",
    ".js",".mjs",".cjs",".ts",".mts",".cts",".class",".jar",
    ".exe",".com",".out",".elf",".o",".a",".lib",
    ".bat",".cmd",".ps1",".psm1",".psd1",".vbs",".vbe",".wsf",".wsh",
    ".app",".command",".run",".wasm",".beam",".elc",".rbc",".luac"))

def icon(name, is_dir, mode_bits):
    if name.endswith(".shortcut"): return "shortcut"
    if is_dir: return "dir"
    lo = name.lower()
    for m in _ARCHIVE_MULTI:
        if lo.endswith(m): return "archive"
    dot = lo.rfind(".")
    ext = lo[dot:] if dot >= 0 else ""
    if ext in _ARCHIVE: return "archive"
    if ext in _IMAGE:   return "image"
    if ext in _PLUGIN:  return "plugin"
    if ext in _EXEC or bool(mode_bits & 0o111): return "exec"
    return "plain"

def _pick_ctx():
    methods = mp.get_all_start_methods()
    if "fork" in methods:
        return mp.get_context("fork")
    return mp.get_context()
PYEOF
}

# _py_scan_script — Layer 1: name index with optional parallel stat.
_py_scan_python() {
  # name order needs no stat: the shell lists and sorts it (starting python cost more than the whole redraw)
  case "$2" in az|za) _sh_scan_names "$@" && return 0 ;; esac
{ _py_icon_prelude; cat <<'PYEOF'
from concurrent.futures import ProcessPoolExecutor

dirpath  = sys.argv[1]
mode     = sys.argv[2]
hidden   = sys.argv[3] == "1"
pfx      = sys.argv[4].lower() if len(sys.argv) > 4 else ""


def _stat_chunk(args):
    dirpath_c, names = args
    out = []
    for name in names:
        p = os.path.join(dirpath_c, name)
        try:
            s = os.stat(p, follow_symlinks=True)
            isd = st_mod.S_ISDIR(s.st_mode)
            sz = 0 if isd else s.st_size
            mt = s.st_mtime
            out.append((p, name.lower(), sz, mt))
        except Exception:
            out.append((p, name.lower(), 0, 0.0))
    return out


names = []
try:
    with os.scandir(dirpath) as it:
        for e in it:
            bn = e.name
            if bn in (".", ".."): continue
            if not hidden and bn.startswith("."): continue
            if pfx and not bn.lower().startswith(pfx): continue
            names.append(bn)
except Exception as ex:
    sys.stderr.write(f"scan error: {ex}\n")
    sys.exit(1)

needs_stat = mode in ("new","old","big","small")

entries = []
if not needs_stat:
    entries = [(os.path.join(dirpath, n), n.lower(), 0, 0.0) for n in names]
elif len(names) < 400:
    entries = _stat_chunk((dirpath, names))
else:
    nproc = min(os.cpu_count() or 4, 8)
    total = len(names)
    chunk_size = max(500, total // (nproc * 4))
    chunks = [names[i:i+chunk_size] for i in range(0, total, chunk_size)]
    work = [(dirpath, c) for c in chunks]
    ctx = _pick_ctx()
    try:
        with ProcessPoolExecutor(max_workers=nproc, mp_context=ctx) as ex:
            for r in ex.map(_stat_chunk, work, chunksize=1):
                entries.extend(r)
    except Exception:
        entries = _stat_chunk((dirpath, names))

if   mode == "az":    entries.sort(key=lambda x: x[1])
elif mode == "za":    entries.sort(key=lambda x: x[1], reverse=True)
elif mode == "new":   entries.sort(key=lambda x: x[3], reverse=True)
elif mode == "old":   entries.sort(key=lambda x: x[3])
elif mode == "big":   entries.sort(key=lambda x: x[2], reverse=True)
elif mode == "small": entries.sort(key=lambda x: x[2])

for e in entries:
    print(e[0])
PYEOF
} | python3 - "$@"
}

# _sh_scan_names DIR az|za HIDDEN(0|1) [PREFIX] : the same lines the python scan prints for name order.  rc 1 = leave it to python
# (a folder that cannot be read, or a name with a newline or a tab in it).
_sh_scan_names() {
  local dir="$1" mode="$2" hidden="$3" pfx="${4:-}"
  [ -d "$dir" ] && [ -r "$dir" ] || return 1
  local _ng _dg _ncg; _ng=$(shopt -p nullglob); _dg=$(shopt -p dotglob); _ncg=$(shopt -p nocaseglob)
  shopt -s nullglob; shopt -u nocaseglob
  if [ "$hidden" = 1 ]; then shopt -s dotglob; else shopt -u dotglob; fi
  local base="${dir%/}" p n
  local -a all=("${dir%/}"/*) keyed=()
  eval "$_ng; $_dg; $_ncg"
  pfx="${pfx,,}"
  for p in "${all[@]}"; do
    n="${p##*/}"
    [[ "$n" == *[$'\n\t']* ]] && return 1
    n="${n,,}"
    [[ -z "$pfx" || "$n" == "$pfx"* ]] && keyed+=("$n"$'\t'"$base/${p##*/}")
  done
  (( ${#keyed[@]} )) || return 0
  local -a opt=(-s)
  [ "$mode" = za ] && opt+=(-r)
  builtin printf '%s\n' "${keyed[@]}" | LC_ALL=C command sort "${opt[@]}" -t $'\t' -k1,1 | command cut -f2-
}

# C first, Python if the binary is missing or fails (legacy entry point).
_py_scan_script() {
  if _bvk_go_bin && "$_BVK_GO_BIN" scan "$@"; then return 0; fi
  _py_scan_python "$@"
}

# _py_meta_script — Layer 2: batch stat for the visible window.
_py_meta_python() {
{ _py_icon_prelude; cat <<'PYEOF'
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor

paths_file = sys.argv[1]


def stat_one(p):
    try:
        s       = os.stat(p, follow_symlinks=True)
        is_dir  = st_mod.S_ISDIR(s.st_mode)
        sz      = 0 if is_dir else s.st_size
        mt      = int(s.st_mtime)
        if is_dir:
            try:
                ch = sum(1 for _ in os.scandir(p))
            except Exception:
                ch = -1
        else:
            ch = -1
        ic      = icon(os.path.basename(p), is_dir, s.st_mode)
        return f"{p}|{sz}|{mt}|{ch}|{ic}"
    except Exception:
        return f"{p}|0|0|-1|plain"

def _meta_chunk(chunk):
    return [stat_one(p) for p in chunk]


with open(paths_file) as fh:
    paths = [l.rstrip("\n") for l in fh if l.strip()]

if not paths:
    sys.exit(0)

n = len(paths)
results = []

if n < 400:
    workers = min(8, n)
    with ThreadPoolExecutor(max_workers=workers) as ex:
        results = list(ex.map(stat_one, paths))
else:
    nproc = min(os.cpu_count() or 4, 8)
    chunk_size = max(200, n // (nproc * 4))
    chunks = [paths[i:i+chunk_size] for i in range(0, n, chunk_size)]
    ctx = _pick_ctx()
    try:
        with ProcessPoolExecutor(max_workers=nproc, mp_context=ctx) as ex:
            for r in ex.map(_meta_chunk, chunks, chunksize=1):
                results.extend(r)
    except Exception:
        with ThreadPoolExecutor(max_workers=8) as ex:
            results = list(ex.map(stat_one, paths))

sys.stdout.write("\n".join(results) + "\n")
PYEOF
} | python3 - "$1"
}

_py_meta_script() {
  if _bvk_go_bin && "$_BVK_GO_BIN" meta "$1"; then return 0; fi
  _py_meta_python "$1"
}

# _py_recursive_size — Layer 3: aggressive parallel recursive dir sizes.
#
# Splits each top dir into per-subdir tasks when fanout ≥ 4, so a single
# window dir with 200 subdirs becomes 200 parallel tasks. Aggregates by
# top dir at the end. Runs in background via & disown from bash.
_py_recursive_size() {
_bvk_go_bin && { "$_BVK_GO_BIN" dsize "$1"; return; }
python3 - "$1" <<'PYEOF'
import os, sys, stat
import multiprocessing as mp
from concurrent.futures import ProcessPoolExecutor

paths_file = sys.argv[1]

def _pick_ctx():
    m = mp.get_all_start_methods()
    return mp.get_context("fork") if "fork" in m else mp.get_context()

def _walk_size(path):
    """Iterative DFS, symlinks not followed.  Same rules as the C engine (bvk-ls dsize):
    every non-folder entry (file, symlink, fifo, socket, device) counts its lstat size; a file
    with several hard links is returned in `multi` and counted ONCE per top folder by the caller.
    Returns (total, multi, opened): opened is False when `path` itself cannot be listed."""
    total = 0
    multi = {}
    opened = True
    stack = [path]
    seen = set()
    first = True
    while stack:
        d = stack.pop()
        try:
            real = os.path.realpath(d)
            if real in seen:
                continue
            seen.add(real)
        except Exception:
            pass
        try:
            with os.scandir(d) as it:
                for e in it:
                    try:
                        if e.is_dir(follow_symlinks=False):
                            stack.append(e.path)
                        else:
                            st = e.stat(follow_symlinks=False)
                            if st.st_nlink > 1 and not stat.S_ISLNK(st.st_mode):
                                multi[(st.st_dev, st.st_ino)] = st.st_size
                            else:
                                total += st.st_size
                    except Exception:
                        pass
        except Exception:
            if first:
                opened = False
        first = False
    return total, multi, opened

def _plan(paths):
    """
    Each task is (tag, top_path, payload).
      tag == "walk"  -> payload is a path: recurse it            (its result goes to top_path)
      tag == "base"  -> payload is (total, multi): the immediate non-folder entries of top_path
    """
    tasks = []
    for p in paths:
        try:
            entries = list(os.scandir(p))
        except Exception:
            tasks.append(("walk", p, p))          # _walk_size reports opened=False -> -1
            continue
        subdirs = []
        base = 0
        multi = {}
        for e in entries:
            try:
                if e.is_dir(follow_symlinks=False):
                    subdirs.append(e.path)
                else:
                    st = e.stat(follow_symlinks=False)
                    if st.st_nlink > 1 and not stat.S_ISLNK(st.st_mode):
                        multi[(st.st_dev, st.st_ino)] = st.st_size
                    else:
                        base += st.st_size
            except Exception:
                pass
        if len(subdirs) >= 4:
            for sd in subdirs:
                tasks.append(("walk", p, sd))
            tasks.append(("base", p, (base, multi)))
        else:
            tasks.append(("walk", p, p))          # _walk_size(p) counts p's own entries too
    return tasks

def _run(task):
    tag, top, payload = task
    if tag == "base":
        return (top, payload[0], payload[1], True)
    t, m, ok = _walk_size(payload)
    # a sub-folder that cannot be opened counts 0 (like du); only the TOP folder failing is an error
    if payload != top:
        ok = True
    return (top, t, m, ok)

with open(paths_file) as fh:
    paths = [l.rstrip("\n") for l in fh if l.strip()]

if not paths:
    sys.exit(0)

tasks = _plan(paths)

if len(tasks) <= 1:
    results = [_run(t) for t in tasks]
else:
    nproc = min(os.cpu_count() or 4, 8, len(tasks))
    try:
        with ProcessPoolExecutor(max_workers=nproc,
                                 mp_context=_pick_ctx()) as ex:
            results = list(ex.map(_run, tasks, chunksize=1))
    except Exception:
        results = [_run(t) for t in tasks]

totals = {}
multis = {}
failed = set()
for top, sz, multi, ok in results:
    totals[top] = totals.get(top, 0) + sz
    multis.setdefault(top, {}).update(multi)
    if not ok:
        failed.add(top)

for p in paths:
    if p in failed:
        print(f"{p}|-1")                           # cannot be opened: shown as ---, never as 0
    else:
        print(f"{p}|{totals.get(p, 0) + sum(multis.get(p, {}).values())}")
PYEOF
}

# _dsize_cache_load — folder sizes of earlier sessions, read ONCE per session into item_dsize (never over a number measured now).
# They are only a hint for the first ranking and the first rows: the background job measures every shown folder again.
# A line is path|bytes (a path may hold a |: the number is after the LAST one). Many repeats of a folder: the file is rewritten with one line each.
_dsize_cache_load() {
  [ "${_BVK_DSIZE_LOADED:-0}" = 1 ] && return 0
  _BVK_DSIZE_LOADED=1
  [ -r "$_BVK_DSIZE_CACHE" ] || return 0
  local line dp ds n=0
  local -A _seen=()
  while IFS= read -r line; do
    n=$(( n + 1 ))
    dp="${line%|*}"; ds="${line##*|}"
    [ -n "$dp" ] && [[ "$ds" =~ ^[0-9]+$ ]] || continue          # -1 (unreadable) and junk lines are never a hint
    _seen["$dp"]="$ds"
  done < "$_BVK_DSIZE_CACHE"
  for dp in "${!_seen[@]}"; do
    [ -n "${item_dsize[$dp]+x}" ] || item_dsize["$dp"]="${_seen[$dp]}"
  done
  if (( n > 5000 )); then
    for dp in "${!_seen[@]}"; do printf '%s|%s\n' "$dp" "${_seen[$dp]}"; done > "$_BVK_DSIZE_CACHE" 2>/dev/null
  fi
  return 0
}

# _resort_by_size — sort big / small must rank a FOLDER by what is inside it. The scan and the sort helpers stat a
# folder as size 0, so every folder landed at one end of the list whatever it held. A folder counts its recursive size,
# a file its own size, equal sizes keep name order.
# It NEVER waits for the measuring (a big tree took seconds before the first paint): it ranks by the sizes it knows now
# (this session's, else the disk cache's, else 0) and starts the background job for the rest (_load_dir_size_window).
# When the job is harvested (_dir_size_job_poll) _BVK_DSIZE_VER changes and the NEXT redraw ranks again: rows never move under the finger.
_resort_by_size() {
  case "${sort_mode:-az}" in big|small) ;; *) return 0 ;; esac
  (( ${#items[@]} > 1 )) || return 0
  _dsize_cache_load
  # the main loop calls apply_sort on every pass: same list, same disk state (generation), same numbers (version) = the answer is already known
  local _rs_sig; printf -v _rs_sig '%s|%s|%s|%s' "$sort_mode" "${_BVK_DSIZE_GEN:-0}" "${_BVK_DSIZE_VER:-0}" "$(printf '%s\n' "${items[@]}")"
  [ "$_rs_sig" = "${_RS_SIG_OUT:-}" ] && return 0                   # this list is already the ranked one
  if [ "$_rs_sig" = "${_RS_SIG:-}" ] && [ "${#_RS_OUT[@]}" -eq "${#items[@]}" ]; then items=("${_RS_OUT[@]}"); return 0; fi
  local f any=false tmp_in
  for f in "${items[@]}"; do [ -d "$f" ] && { any=true; break; }; done
  $any && _load_dir_size_window                                      # background, returns at once
  tmp_in="$(_bvk_tmp rs_in)"
  for f in "${items[@]}"; do
    if [ -d "$f" ]; then printf 'D\t%s\t%s\n' "${item_dsize[$f]:-0}" "$f"
    else printf 'F\t0\t%s\n' "$f"; fi
  done > "$tmp_in"
  local sorted
  sorted="$(python3 - "$tmp_in" "${sort_mode}" <<'PYEOF'
import os, sys
rows = []
for line in open(sys.argv[1], encoding="utf-8", errors="surrogateescape"):
    line = line.rstrip("\n")
    if not line:
        continue
    kind, size, path = line.split("\t", 2)
    if kind == "D":
        sz = max(int(size), 0)                   # -1 (cannot be read) ranks as empty
    else:
        try: sz = os.stat(path).st_size
        except Exception: sz = 0
    rows.append((sz, os.path.basename(path).lower(), path))
rows.sort(key=lambda r: r[1])                    # name order first, so equal sizes stay stable
rows.sort(key=lambda r: r[0], reverse=(sys.argv[2] == "big"))
sys.stdout.write("\n".join(r[2] for r in rows))
PYEOF
)"
  case "$tmp_in" in "${_BVK_DSIZE_TMP:-/nonexistent}"/*) : >"$tmp_in" ;; *) rm -f "$tmp_in" ;; esac
  [ -n "$sorted" ] && mapfile -t items <<< "$sorted"
  _RS_SIG="$_rs_sig"; _RS_OUT=("${items[@]}")
  printf -v _RS_SIG_OUT '%s|%s|%s|%s' "$sort_mode" "${_BVK_DSIZE_GEN:-0}" "${_BVK_DSIZE_VER:-0}" "$(printf '%s\n' "${items[@]}")"
  return 0
}

# build_items_with_meta / apply_sort — Layer 1
build_items_with_meta() {
  local p="$1"
  local pfx="${2:-}"
  items=()
  item_size=(); item_mtime=(); item_icon=(); item_children=()
  _meta_loaded=false
  _win_lo=0; _win_hi=0

  local hidden_flag=0
  $show_hidden_files && hidden_flag=1
  local mode="${sort_mode:-az}"

  _BVK_META_SRC=""
  _bvk_fill_items _py_scan_python scan "$p" "$mode" "$hidden_flag" "$pfx"

  _items_presorted=true
  _items_presorted_mode="$mode"
  _resort_by_size
}

apply_sort() {
  local mode="${sort_mode:-az}"
  [ ${#items[@]} -eq 0 ] && { _items_presorted=true; _items_presorted_mode="$mode"; return; }

  if [ "${_items_presorted:-false}" = "true" ] && \
     [ "${_items_presorted_mode:-}" = "$mode" ]; then
    _resort_by_size
    _win_lo=0; _win_hi=0
    item_size=(); item_mtime=(); item_icon=(); item_children=()
    _meta_loaded=false
    return
  fi

  case "$mode" in
    az|za)
      local flag; [ "$mode" = "za" ] && flag="-r" || flag=""
      local sorted_output
      sorted_output=$(for f in "${items[@]}"; do
                        local k="${f##*/}"
                        if [[ "$k" == *.shortcut ]]; then
                          local sn; sn=$(_shortcut_read_field "$f" "SHORTCUT_NAME" 2>/dev/null)
                          [ -n "$sn" ] && k="$sn"
                        fi
                        printf '%s\t%s\n' "$k" "$f"
                      done | sort -f $flag -t$'\t' -k1,1 | cut -f2-)
      items=()
      mapfile -t items <<< "$sorted_output"
      ;;
    new|old|big|small)
      local tmp_in; tmp_in=$(_bvk_tmp sort_in)
      printf '%s\n' "${items[@]}" > "$tmp_in"
      local sorted_output
      sorted_output=$(python3 - "$tmp_in" "$mode" <<'PYEOF'
import os, sys, stat as st_mod
import multiprocessing as mp
from concurrent.futures import ProcessPoolExecutor

paths_file = sys.argv[1]; mode = sys.argv[2]

def _chunk(paths):
    out = []
    for p in paths:
        try:
            s = os.stat(p, follow_symlinks=True)
            sz = 0 if os.path.isdir(p) else s.st_size
            out.append((p, sz, s.st_mtime))
        except Exception:
            out.append((p, 0, 0.0))
    return out

def _ctx():
    m = mp.get_all_start_methods()
    return mp.get_context("fork") if "fork" in m else mp.get_context()

with open(paths_file) as fh:
    paths = [l.rstrip("\n") for l in fh if l.strip()]

n = len(paths)
records = []
if n < 400:
    records = _chunk(paths)
else:
    nproc = min(os.cpu_count() or 4, 8)
    cs = max(500, n // (nproc * 4))
    chunks = [paths[i:i+cs] for i in range(0, n, cs)]
    try:
        with ProcessPoolExecutor(max_workers=nproc, mp_context=_ctx()) as ex:
            for r in ex.map(_chunk, chunks, chunksize=1):
                records.extend(r)
    except Exception:
        records = _chunk(paths)

if   mode == "new":   records.sort(key=lambda x: x[2], reverse=True)
elif mode == "old":   records.sort(key=lambda x: x[2])
elif mode == "big":   records.sort(key=lambda x: x[1], reverse=True)
elif mode == "small": records.sort(key=lambda x: x[1])
for r in records:
    print(r[0])
PYEOF
      )
      case "$tmp_in" in "${_BVK_DSIZE_TMP:-/nonexistent}"/*) : >"$tmp_in" ;; *) rm -f "$tmp_in" ;; esac
      items=()
      mapfile -t items <<< "$sorted_output"
      ;;
  esac

  _items_presorted=true
  _items_presorted_mode="$mode"
  _resort_by_size

  _win_lo=0; _win_hi=0
  item_size=(); item_mtime=(); item_icon=(); item_children=()
  _meta_loaded=false
}

# _load_window — Layer 2 metadata for centre ± radius.
_load_window() {
  local centre="${1:-1}"
  local n="${#items[@]}"
  [ "$n" -eq 0 ] && return

  local lo=$(( centre - _BVK_WIN_RADIUS ))
  local hi=$(( centre + _BVK_WIN_RADIUS ))
  (( lo < 1 )) && lo=1
  (( hi > n )) && hi=$n

  if (( _win_lo > 0 && lo >= _win_lo && hi <= _win_hi )); then
    return
  fi

  local tmp_in; tmp_in=$(_bvk_tmp win_in)
  local i
  for (( i=lo; i<=hi; i++ )); do
    local f="${items[$((i-1))]}"
    [ -z "${item_size[$f]+x}" ] && printf '%s\n' "$f"
  done > "$tmp_in"

  if [ ! -s "$tmp_in" ]; then
    case "$tmp_in" in "${_BVK_DSIZE_TMP:-/nonexistent}"/*) ;; *) rm -f "$tmp_in" ;; esac
    _win_lo=$lo; _win_hi=$hi
    _meta_loaded=true
    return
  fi

  local tmp_out; tmp_out="$(_bvk_tmp win_out)"
  if _bvk_go_bin && "$_BVK_GO_BIN" meta "$tmp_in" >"$tmp_out" 2>/dev/null; then
    _BVK_META_SRC=c
  else
    _BVK_META_SRC=py
    _py_meta_python "$tmp_in" >"$tmp_out" 2>/dev/null
  fi
  while IFS='|' read -r fpath fsize fmtime fchildren ftype; do
    [ -z "$fpath" ] && continue
    item_size["$fpath"]="$fsize"
    item_mtime["$fpath"]="$fmtime"
    item_children["$fpath"]="$fchildren"
    item_icon["$fpath"]="$ftype"
  done <"$tmp_out"
  case "$tmp_in" in "${_BVK_DSIZE_TMP:-/nonexistent}"/*) : >"$tmp_in"; : >"$tmp_out" ;; *) rm -f "$tmp_in" "$tmp_out" ;; esac   # re-used files: truncate, no rm process

  local evict_lo=$(( lo - _BVK_WIN_RADIUS ))
  local evict_hi=$(( hi + _BVK_WIN_RADIUS ))
  if (( _win_lo > 0 )); then
    # Only the OLD window (<= 2*radius+1 rows) can hold metadata, so the walk is
    # clamped to it. Walking the whole gap to the new window made a jump to the
    # end of a 200k list cost ~4 s.
    local j _e1 _s2
    _e1=$(( lo - 1 )); (( _e1 > _win_hi )) && _e1=$_win_hi
    for (( j=_win_lo; j<=_e1; j++ )); do
      (( j < evict_lo )) || continue
      local pf="${items[$((j-1))]}"
      unset "item_size[$pf]" "item_mtime[$pf]" "item_icon[$pf]" "item_children[$pf]"
    done
    _s2=$(( hi + 1 )); (( _s2 < _win_lo )) && _s2=$_win_lo
    for (( j=_s2; j<=_win_hi; j++ )); do
      (( j > evict_hi )) || continue
      local pf="${items[$((j-1))]}"
      unset "item_size[$pf]" "item_mtime[$pf]" "item_icon[$pf]" "item_children[$pf]"
    done
  fi

  _win_lo=$lo; _win_hi=$hi
  _meta_loaded=true
}

_collect_metadata() {
  local centre="${_hl_index:-1}"
  (( centre < 1 )) && centre=1
  _load_window "$centre"
}

_ensure_meta() {
  local centre="${_hl_index:-1}"
  (( centre < 1 )) && centre=1
  if (( _win_lo < 1 || centre < _win_lo || centre > _win_hi )); then
    _load_window "$centre"
  fi
  # Kick off background recursive dir-size for any newly visible dirs.
  if declare -F _load_dir_size_window >/dev/null 2>&1; then
    _load_dir_size_window
  fi
}

_needs_metadata() {
  [[ " ${display_suffix_set:-} " == *" size "* ]] && return 0
  [[ " ${display_suffix_set:-} " == *" time "* ]] && return 0
  [[ " ${display_suffix_set:-} " == *" children "* ]] && return 0
  case "${sort_mode:-az}" in new|old|big|small) return 0 ;; esac
  return 1          # Group by needs none: the C / Python grouper stats the files itself
}

_needs_dir_size() {
  [[ " ${display_suffix_set:-} " == *" size "* ]] && return 0
  return 1
}

# ── Async recursive dir-size orchestration

# _dsize_invalidate — the folder-size cache is only true until something on disk changes.
# Call it after ANY delete, move, copy, rename, create, extract, edit or find & replace. A folder's size includes
# everything below it, so one change makes every folder above it wrong: every number turns into a hint (kept, so a size
# sort still ranks at once), the running size job is stopped (its answer would describe the old disk), the shown folders
# are measured again in the background, and the metadata window reloads on the next draw.
_dsize_invalidate() {
  _BVK_DSIZE_GEN=$(( ${_BVK_DSIZE_GEN:-0} + 1 ))
  if [ -n "${_BVK_DSIZE_JOB_PID:-}" ]; then
    kill "$_BVK_DSIZE_JOB_PID" 2>/dev/null
    command -v pkill >/dev/null 2>&1 && pkill -P "$_BVK_DSIZE_JOB_PID" 2>/dev/null
  fi
  if [ -n "${_BVK_DSIZE_JOB_IN:-}" ]; then
    case "$_BVK_DSIZE_JOB_IN" in "${_BVK_DSIZE_TMP:-/nonexistent}"/*) : >"$_BVK_DSIZE_JOB_IN" ;; *) rm -f "$_BVK_DSIZE_JOB_IN" ;; esac
    rm -f "${_BVK_DSIZE_JOB_OUT:-/nonexistent}" 2>/dev/null
  fi
  _BVK_DSIZE_JOB_PID=""; _BVK_DSIZE_JOB_IN=""; _BVK_DSIZE_JOB_OUT=""
  # item_dsize is KEPT: the numbers become hints (_dsz_fresh no longer matches the new generation), the next draw measures the shown folders again in the background
  item_size=(); item_mtime=(); item_icon=(); item_children=()
  _win_lo=0; _win_hi=0; _meta_loaded=false
  return 0
}

# Spawn a background job that computes recursive sizes for the folders that need a number measured in this generation:
# the folders of the metadata window when the size column is on, and EVERY folder of the list when the sort is big / small.
# Non-blocking: returns immediately. The job also appends its answer to the disk cache (it still does when the app is left first).
_load_dir_size_window() {
  local _by_size=false
  case "${sort_mode:-az}" in big|small) _by_size=true ;; esac
  $_by_size || _needs_dir_size || return 0
  $_by_size || [ "$_win_lo" -ge 1 ] || return 0
  _dsize_cache_load

  # If a job is still running, do not spawn another.
  if [ -n "$_BVK_DSIZE_JOB_PID" ] && kill -0 "$_BVK_DSIZE_JOB_PID" 2>/dev/null; then
    return 0
  fi
  # Previous job left state around after exiting without poll — clean.
  if [ -n "$_BVK_DSIZE_JOB_IN" ] && [ -f "$_BVK_DSIZE_JOB_IN" ]; then
    rm -f "$_BVK_DSIZE_JOB_IN" "$_BVK_DSIZE_JOB_OUT"
  fi
  _BVK_DSIZE_JOB_PID=""
  _BVK_DSIZE_JOB_IN=""
  _BVK_DSIZE_JOB_OUT=""

  local tmp_in
  if [ -n "${_BVK_DSIZE_TMP:-}" ] && [ -d "$_BVK_DSIZE_TMP" ]; then tmp_in="$_BVK_DSIZE_TMP/in.$$.$RANDOM$RANDOM"   # no mktemp process
  else tmp_in=$(mktemp) || return 0; fi
  local i f lo hi
  if $_by_size; then lo=1; hi=${#items[@]}; else lo=$_win_lo; hi=$_win_hi; fi
  for (( i=lo; i<=hi; i++ )); do
    f="${items[$((i-1))]}"
    [ -d "$f" ] || continue
    [ "${_dsz_fresh[$f]:-}" = "${_BVK_DSIZE_GEN:-0}" ] && continue
    printf '%s\n' "$f"
  done > "$tmp_in"

  if [ ! -s "$tmp_in" ]; then
    rm -f "$tmp_in"
    return 0
  fi

  _BVK_DSIZE_JOB_IN="$tmp_in"
  _BVK_DSIZE_JOB_OUT="${tmp_in}.out"
  _BVK_DSIZE_JOB_GEN="$_BVK_DSIZE_GEN"

  { declare -F _lt_bg >/dev/null 2>&1 && _lt_bg
    local _res; _res="$(_py_recursive_size "$tmp_in" 2>/dev/null)"
    printf '%s\n' "$_res" > "$_BVK_DSIZE_JOB_OUT" 2>/dev/null
    [ -n "$_res" ] && [ -d "${_BVK_DSIZE_CACHE%/*}" ] && printf '%s\n' "$_res" >> "$_BVK_DSIZE_CACHE" 2>/dev/null
  } &
  _BVK_DSIZE_JOB_PID=$!
  disown 2>/dev/null || true
  return 0
}

# Called from the poll loop. Returns 0 if a completed job was harvested
# (caller should repaint), 1 otherwise.
_dir_size_job_poll() {
  [ -z "$_BVK_DSIZE_JOB_PID" ] && return 1
  kill -0 "$_BVK_DSIZE_JOB_PID" 2>/dev/null && return 1

  # Job finished — harvest.  An answer from before the last change on disk is thrown away (_dsize_invalidate).
  if [ -f "$_BVK_DSIZE_JOB_OUT" ]; then
    if [ "${_BVK_DSIZE_JOB_GEN:-0}" = "${_BVK_DSIZE_GEN:-0}" ]; then
      while IFS='|' read -r dp ds; do
        [ -z "$dp" ] && continue
        [[ "${ds:-}" =~ ^-?[0-9]+$ ]] || continue          # no number = no answer: never cached as 0
        item_dsize["$dp"]="$ds"                            # -1 = the folder cannot be read: shown as ---
      done < "$_BVK_DSIZE_JOB_OUT"
      # every folder the job was asked for counts as measured in this generation, answered or not: a folder the job could not
      # answer is not asked again and again (the next batch below would never end)
      if [ -f "$_BVK_DSIZE_JOB_IN" ]; then
        while IFS= read -r dp; do [ -n "$dp" ] && _dsz_fresh["$dp"]="$_BVK_DSIZE_GEN"; done < "$_BVK_DSIZE_JOB_IN"
      fi
      _BVK_DSIZE_VER=$(( ${_BVK_DSIZE_VER:-0} + 1 ))       # new numbers: a size sort ranks again at the next redraw
    fi
    rm -f "$_BVK_DSIZE_JOB_OUT" "$_BVK_DSIZE_JOB_IN"
  fi

  _BVK_DSIZE_JOB_PID=""
  _BVK_DSIZE_JOB_IN=""
  _BVK_DSIZE_JOB_OUT=""

  # Immediately kick off the next batch for any new visible dirs.
  _load_dir_size_window
  return 0
}

# ── Size / time formatters

_fmt_size_v() {
  local b="${1:-0}" t
  if   (( b < 0 ));          then _fs_out="---"
  elif (( b < 1024 ));       then _fs_out="${b}B"
  elif (( b < 1048576 ));    then _fs_out="$(( b / 1024 ))K"
  elif (( b < 1073741824 )); then t=$(( b * 10 / 1048576 ));    _fs_out="$(( t / 10 )).$(( t % 10 ))M"   # one decimal, rounded DOWN: 1.9M never reads 2M or 1M
  else                            t=$(( b * 10 / 1073741824 )); _fs_out="$(( t / 10 )).$(( t % 10 ))G"
  fi
}

if printf -v _bvk_tfmt_probe '%(%Y)T' 0 2>/dev/null; then
  _BVK_HAS_TFMT=1
else
  _BVK_HAS_TFMT=0
fi
unset _bvk_tfmt_probe

_fmt_time_v() {
  local epoch="${1:-0}" f
  case "${2:-${display_time_format:-full}}" in
    year)      f='%Y'           ;;
    month)     f='%Y-%b'        ;;
    date)      f='%Y-%b-%d'     ;;
    datetime)  f='%d %H:%M'     ;;
    monthdate) f='%b-%d %H:%M'  ;;
    full|*)    f='%Y-%b-%d %H:%M' ;;
  esac
  if [ "$_BVK_HAS_TFMT" = 1 ]; then
    printf -v _ft_out "%($f)T" "$epoch"
  else
    _ft_out=$(date -d "@$epoch" "+$f")
  fi
}

# ── Suffix builder — now shows real recursive sizes for dirs

_build_suffix_v() {
  local fpath="$1"
  local _fs_out _ft_out
  _bs_out=""
  local token bn
  for token in ${display_suffix_set:-}; do
    case "$token" in
      ext)
        bn="${fpath##*/}"
        if [[ "$bn" == *.shortcut ]]; then
          _bs_out+=" | →shortcut"
        else
          [[ "$bn" == *.* ]] && _bs_out+=" | .${bn##*.}" || _bs_out+=" | (no ext)"
        fi
        ;;
      size)
        if [ -d "$fpath" ]; then
          # Recursive size for dirs, from async cache.
          local dsz="${item_dsize[$fpath]:-}"
          # only a number measured in THIS generation is shown as the size; a hint (disk cache, before a change) is ⏳ until the job answers
          if [ -n "$dsz" ] && [ "${_dsz_fresh[$fpath]:-}" = "${_BVK_DSIZE_GEN:-0}" ]; then
            _fmt_size_v "$dsz"
            _bs_out+=" | $_fs_out"
          else
            _bs_out+=" | ⏳"
          fi
        else
          local sz="${item_size[$fpath]:-}"
          if [ -z "$sz" ]; then
            _bs_out+=" | ..."
          else
            _fmt_size_v "$sz"
            _bs_out+=" | $_fs_out"
          fi
        fi
        ;;
      time)
        local mt="${item_mtime[$fpath]:-}"
        if [ -z "$mt" ]; then
          _bs_out+=" | ..."
        else
          _fmt_time_v "$mt"
          _bs_out+=" | $_ft_out"
        fi
        ;;
      children)
        local ch="${item_children[$fpath]:-}"
        if [ -z "$ch" ]; then
          _bs_out+=" | ..."
        elif (( ch < 0 )); then
          :
        else
          _bs_out+=" | ${ch} items"
        fi
        ;;
    esac
  done
}

# ── Icon resolution

_resolve_display_parts_v() {
  local f="$1" real="$1"
  _rdp_bn="${f##*/}"
  [ "${_disp_relnames:-false}" = true ] && _rdp_bn="${f#"${path%/}/"}"      # .d ... -r : show where under this folder it is
  _resolve_display_parts_core "$f"
  [ -n "${_rdp_real:-}" ] && real="$_rdp_real"                              # a bookmark wears its target's lock mark too
  # 🔒 suffix for items locked with l-N (never 🔐 — that is only in the unlock message)
  if [ "${#_LK_SET[@]}" -gt 0 ] && declare -F _lk_suffix_v >/dev/null; then
    _lk_suffix_v "$real"; _rdp_bn+="$_lk_suffix"
  fi
}

# ONE emoji table for every list that shows a path: the folder view, Recents, Bookmarks, Favourites.
# _icon_for_path_v PATH [KIND]  →  _ip_icon      KIND is what the C engine already found (dir archive image plugin exec file); "" = look at the path
_icon_for_path_v() {
  local f="$1" ic="${2:-}"
  if [ -n "$ic" ]; then
    case "$ic" in
      dir)      _ip_icon="📁" ;;
      archive)  _ip_icon="📦" ;;
      image)    _ip_icon="🌄" ;;
      plugin)   _ip_icon="🧩" ;;
      exec)     _ip_icon="🔧"  ;;
      *)        _ip_icon="📄" ;;
    esac
  else
    if   [ -d "$f" ];         then _ip_icon="📁"
    elif _is_archive "$f";    then _ip_icon="📦"
    elif _is_image   "$f";    then _ip_icon="🌄"
    elif _is_plugin  "$f";    then _ip_icon="🧩"
    elif _is_executable "$f"; then _ip_icon="🔧"
    else                           _ip_icon="📄"
    fi
  fi
}

_resolve_display_parts_core() {
  local f="$1" _ip_icon
  _rdp_real=""
  if [[ "$_rdp_bn" == *.shortcut ]]; then
    _shortcut_display_parts "$f"
    _rdp_icon="$_sc_icon"
    _rdp_bn="$_sc_display"
    return
  fi
  if [[ "$f" == *.swlink ]]; then
    # a bookmark: the row IS its target — same emoji, same name (no .swlink), 🔴 when the target is gone
    _swlink_read_target_v "$f" && {
      _rdp_real="$_SWL_T"
      _icon_for_path_v "$_SWL_T"; _rdp_icon="$_ip_icon"
      _swlink_name_v "$f"; _rdp_bn="$_SWL_NAME"
      [ -e "$_SWL_T" ] || _rdp_bn+=" 🔴"
      return
    }
  fi
  _icon_for_path_v "$f" "${item_icon[$f]:-}"; _rdp_icon="$_ip_icon"
  if declare -F _wfv_is >/dev/null; then
    if _wfv_is "$f"; then _rdp_icon="🔮"; _rdp_bn="${_rdp_bn%.xlr8}"          # the steps of a saved workflow: its name, without .xlr8
    elif _wfv_dir "$f"; then _rdp_icon="🔮"; fi                                # a saved workflow is a folder: the workflow icon
  fi
  # favourites: alias ("Alias (name)") / ⭐ marker while favourite mode is paused
  [ -n "${_FAV_LABEL[$f]+x}" ] && _rdp_bn="${_FAV_LABEL[$f]}"
  # recursive "=" filter: show where the hit lives (sub/dir/name)
  if [ -n "${_REC_LABEL[$f]+x}" ]; then _rdp_bn="${_REC_LABEL[$f]}"
  elif ${_filter_rec_active:-false} && [ -n "${_REC_BASE:-}" ]; then _rdp_bn="${f#"$_REC_BASE"/}"      # a recursive hit: its path below the search folder (cut here, not stored for every hit)
  fi
}

_shortcut_display_parts() {
  local sc_file="$1"
  local sc_type sc_name sc_target
  sc_type=$(_shortcut_read_field "$sc_file" "SHORTCUT_TYPE")
  sc_name=$(_shortcut_read_field "$sc_file" "SHORTCUT_NAME")
  sc_target=$(_shortcut_read_field "$sc_file" "SHORTCUT_TARGET")
  [ -z "$sc_name" ] && sc_name="${sc_file##*/}" && sc_name="${sc_name%.shortcut}"
  local _broken=""
  [ -n "$sc_target" ] && [ ! -e "$sc_target" ] && _broken=" 🔴 (broken)"
  if [ "$sc_type" == "dir" ]; then _sc_icon="🔑"; else _sc_icon="🔑"; fi
  _sc_display="${sc_name}${_broken}"
}

# ── Row text helpers

_item_line_text()   { _item_line_text_v "$1"; printf '%s' "$_ilt_out"; }
_item_line_text_v() {
  local target="$1"
  local _rdp_icon _rdp_bn _rdp_real _sc_icon _sc_display _bs_out
  _ilt_out=""
  (( target < 1 || target > ${#items[@]} )) && return
  local f="${items[$((target-1))]}"
  _resolve_display_parts_v "$f"
  if [ -n "${display_suffix_set:-}" ]; then _build_suffix_v "$f"; else _bs_out=""; fi
  isDisplayList _tpl_row_prefix "$target"
  # Switch › Recents: ">" marks the folder the list was opened from (the nav path)
  [ "${_sw_in_mode:-0}" = 1 ] && [ "${_sw_tab:-}" = recents ] && [ "$f" = "${_sw_outer_path:-}" ] && _TPL_ROWP+="> "
  _ilt_out="${_TPL_ROWP}$_rdp_icon $_rdp_bn$_bs_out"
}

# ── Flat display

_display_items_flat() {
  local idx=1 f line
  local _rdp_icon _rdp_bn _rdp_real _sc_icon _sc_display _bs_out
  local want_suffix=0
  [ -n "${display_suffix_set:-}" ] && want_suffix=1
  local hl="${_hl_index:-0}"
  for f in "${items[@]}"; do
    _resolve_display_parts_v "$f"
    if [ "$want_suffix" = 1 ]; then _build_suffix_v "$f"; else _bs_out=""; fi
    isDisplayList _tpl_row_prefix "$idx"
    [ "${_sw_in_mode:-0}" = 1 ] && [ "${_sw_tab:-}" = recents ] && [ "$f" = "${_sw_outer_path:-}" ] && _TPL_ROWP+="> "
    line="${_TPL_ROWP}$_rdp_icon $_rdp_bn$_bs_out"
    if [ "$idx" -eq "$hl" ]; then
      _highlight_v "$line"; printf '%s\n' "$_hl_out"
    else
      printf '%s\n' "$line"
    fi
    idx=$(( idx + 1 ))
  done
}

# ── Group by (Settings → Display → Group by)
# The grouping itself is done by the C helper (bvk-ls group); _py_group_python is its
# exact Python twin, used only when the binary is missing / too old / fails.  Bash does
# NO per-file work here: it writes the path list, calls the helper once, and reads three
# files back with mapfile.
#
#   items[]      re-ordered so every group is contiguous (so "number N" = items[N-1] still holds)
#   _gv_row[]    one entry per screen row:  "H<header text>"  or the item number
#   _gv_irow[]   item number -> screen row
# The viewport (bashbasicsbyvk_viewport.sh) draws from these.
declare -ga _gv_row=()
declare -ga _gv_irow=()
declare -g  _gv_on=false _gv_n=0 _gv_R=0 _gv_depth=0 _gv_first="" _gv_last="" _gv_pad=""

_gv_off() {
  _gv_on=false; _gv_n=0; _gv_R=0; _gv_depth=0; _gv_first=""; _gv_last=""; _gv_pad=""
  _gv_row=(); _gv_irow=()
  _BVK_GROUP_SRC=""
}

# Which screens group: the main folder view only (not the imaginary A-Z index, not the
# inner fx / sw loops, not screens that draw their own rows).
_gv_want() {
  [ "${#group_view_levels[@]}" -gt 0 ] || return 1
  [ "${#items[@]}" -gt 0 ] || return 1
  [ "${imaginary_mode:-false}" = true ] && return 1
  [ "${_gv_leaf:-false}" = true ] && return 1       # drilled to the last crumb: plain list
  [ "${_vp_mode:-items}" = items ] || return 1
  [ -z "${_vp_rowtext_fn:-}" ] && [ -z "${_vp_count_fn:-}" ] || return 1
  [ "${_sw_in_mode:-0}" = 1 ] && return 1
  [ "${_fx_in_mode:-0}" = 1 ] && return 1
  return 0
}

# _py_group_python PATHS_FILE LEVELS HL OUT_PREFIX — same files, same stdout as `bvk-ls group`.
_py_group_python() {
python3 - "$@" <<'PYEOF'
import os, sys, time
paths_file, levels, hl, prefix = sys.argv[1], sys.argv[2], int(sys.argv[3] or 0), sys.argv[4]
MON = ("Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec")
NAME = {"ext":"EXT","year":"YEAR","month":"MONTH","date":"DATE"}
lv = []
for t in levels.split(","):
    if t in NAME and t not in lv: lv.append(t)
d = len(lv)
with open(paths_file, encoding="utf-8", errors="surrogateescape") as fh:
    paths = [l.rstrip("\n") for l in fh]
paths = [p for p in paths if p != ""]
n = len(paths)

def ascii_lower(s):
    return "".join(chr(ord(c) + 32) if "A" <= c <= "Z" else c for c in s)

info = []
for p in paths:
    isdir = False; mt = 0
    if d:
        try:
            st = os.stat(p); isdir = (st.st_mode & 0o170000) == 0o040000; mt = int(st.st_mtime)
        except OSError:
            pass
    try: tm = time.localtime(mt)
    except (OverflowError, OSError, ValueError): tm = time.localtime(0)
    info.append((p.rsplit("/", 1)[-1], isdir, tm.tm_year, tm.tm_mon - 1, tm.tm_mday))

def label(l, x):
    bn, isdir, y, m, dd = x
    if l == "year":  return "%d" % y
    if l == "month": return "%d-%s" % (y, MON[m])
    if l == "date":  return "%d-%s-%02d" % (y, MON[m], dd)
    if len(bn) >= 9 and bn.endswith(".shortcut"): return "[shortcut]"
    if isdir: return "[dir]"
    if "." not in bn: return "(no ext)"
    return "." + ascii_lower(bn[bn.rindex(".") + 1:])

def keyof(l, x):
    if l == "ext":   return label("ext", x)
    if l == "year":  return (x[2],)
    if l == "month": return (x[2], x[3])
    return (x[2], x[3], x[4])

rank = [[0] * max(d, 1) for _ in range(n)]
nuniq = []
for k in range(d):
    seen = {}
    for i in range(n):
        key = (rank[i][k - 1] if k else 0, keyof(lv[k], info[i]))
        r = seen.get(key)
        if r is None:
            r = seen[key] = len(seen)
        rank[i][k] = r
    nuniq.append(len(seen))
order = sorted(range(n), key=lambda i: rank[i][:d]) if d else list(range(n))
gsz = []
for k in range(d):
    c = [0] * (nuniq[k] + 1)
    for i in range(n): c[rank[i][k]] += 1
    gsz.append(c)

rows = 0
newhl = 0 if 1 <= hl <= n else max(hl, 0)
fi = open(prefix + ".items", "w", encoding="utf-8", errors="surrogateescape", newline="\n")
fr = open(prefix + ".rows",  "w", encoding="utf-8", errors="surrogateescape", newline="\n")
fw = open(prefix + ".irow",  "w", encoding="utf-8", newline="\n")
for j, i in enumerate(order):
    fd = 0
    if j:
        p = order[j - 1]; fd = d
        for k in range(d):
            if rank[i][k] != rank[p][k]:
                fd = k; break
    for k in range(fd, d):
        fr.write("H%s\u2500\u2500 %s: %s (%d)\n" % (" " * (2 * k), NAME[lv[k]], label(lv[k], info[i]), gsz[k][rank[i][k]]))
        rows += 1
    fr.write("%d\n" % (j + 1)); rows += 1
    fw.write("%d\n" % rows)
    fi.write(paths[i] + "\n")
    if hl >= 1 and hl == i + 1: newhl = j + 1
fi.close(); fr.close(); fw.close()
print(n, rows, newhl, d)
PYEOF
}

# _gv_group_raw PFX LEVELS HL — run the grouper (C, else Python twin) on PFX.in.
# Sets _gv_res (stdout line) and _gv_src (c|py).
_gv_group_raw() {
  local pfx="$1" lv="$2" hl="$3"
  _gv_src=c; _gv_res=""
  if _bvk_go_bin && _gv_res="$("$_BVK_GO_BIN" group "$pfx.in" "$lv" "$hl" "$pfx" 2>/dev/null)" && [ -n "$_gv_res" ]; then
    :
  else
    _gv_src=py
    _gv_res="$(_py_group_python "$pfx.in" "$lv" "$hl" "$pfx" 2>/dev/null)" || _gv_res=""
  fi
}

# ── Group view = breadcrumb drill (view only, nothing on disk changes)
# _gv_crumbs = labels picked so far (2026, then 2026-Oct, ...).  Fewer crumbs than levels →
# the screen is a menu of the next level's groups ("1) 📁 2026 (21)"); all levels picked →
# the plain file list of that group.  `u` pops one crumb.
declare -ga _gv_crumbs=()
declare -g  _gv_crumb_path="" _gv_crumb_menu=false _gv_leaf=false

_gv_banner_line() {
  local s
  if [ "${#_gv_crumbs[@]}" -gt 0 ]; then
    s="${_gv_crumbs[*]}"; s="${s// / → }"
    printf '📂 Group view: %s' "$s"
  else
    s="${group_view_levels[*]}"; s="${s// / → }"
    printf '📂 Group view: %s  (change in Settings → Group by)' "$s"
  fi
}

_gv_crumb_apply() {
  _gv_crumb_menu=false; _gv_leaf=false
  if [ "${#group_view_levels[@]}" -eq 0 ]; then _gv_crumbs=(); return 0; fi
  [ "${#items[@]}" -gt 0 ] || return 0
  [ "$_gv_crumb_path" = "$path" ] || { _gv_crumbs=(); _gv_crumb_path="$path"; }
  local n="${#items[@]}" lv pfx
  lv="${group_view_levels[*]}"; lv="${lv// /,}"
  pfx="$(_bvk_tmp)" || return 0
  printf '%s\n' "${items[@]}" >"$pfx.in"
  _gv_group_raw "$pfx" "$lv" 0
  local rn="" rr="" rh="" rd=""
  read -r rn rr rh rd <<<"$_gv_res"
  local -a _t=() _r=()
  if [ "$rn" = "$n" ]; then mapfile -t _t <"$pfx.items"; mapfile -t _r <"$pfx.rows"; fi
  rm -f "$pfx" "$pfx".*
  [ "${#_t[@]}" -eq "$n" ] && [ "${rd:-0}" -gt 0 ] || return 0      # grouping failed: leave the flat list
  _BVK_GROUP_SRC="$_gv_src"
  local c="${#_gv_crumbs[@]}"
  (( c > rd )) && { _gv_crumbs=(); c=0; }
  local -a cur=() keep=() order=()
  local -A cnt=()
  local row r sp k t x ok lab
  for row in "${_r[@]}"; do
    if [[ "$row" == H* ]]; then
      r="${row#H}"; sp="${r%%[! ]*}"; k=$(( ${#sp} / 2 ))
      t="${r:${#sp}}"; t="${t#── }"; t="${t#*: }"; t="${t% (*}"
      cur[k]="$t"
    else
      ok=1
      for (( x=0; x<c; x++ )); do [ "${cur[x]}" = "${_gv_crumbs[x]}" ] || { ok=0; break; }; done
      (( ok )) || continue
      keep+=("${_t[$((row-1))]}")
      if (( c < rd )); then
        lab="${cur[c]}"
        [ -n "${cnt[$lab]+x}" ] || { order+=("$lab"); cnt[$lab]=0; }
        cnt[$lab]=$(( cnt[$lab] + 1 ))
      fi
    fi
  done
  if [ "${#keep[@]}" -eq 0 ]; then                                   # crumbs no longer match (folder changed)
    if (( c > 0 )); then _gv_crumbs=(); _gv_crumb_apply; fi
    return 0
  fi
  if (( c < rd )); then
    imaginary_mode=true; _gv_crumb_menu=true
    imaginary_map=(); imaginary_lines=()
    local i=1
    for lab in "${order[@]}"; do
      isDisplayList _tpl_row_prefix "$i"; imaginary_lines+=("${_TPL_ROWP}📁 $lab (${cnt[$lab]})")
      imaginary_map+=("$lab"); i=$(( i + 1 ))
    done
    _imag_banner="$(_gv_banner_line)"
  else
    items=("${keep[@]}"); _gv_leaf=true
    _hl_index=0; _win_lo=0; _win_hi=0; _meta_loaded=false
  fi
  return 0
}

# _gv_build — group the CURRENT items[].  Returns 0 with items[] re-ordered and
# _gv_row / _gv_irow filled, or returns 1 and leaves everything untouched (flat list).
_gv_build() {
  _gv_off
  _gv_want || return 1
  local n="${#items[@]}" lv="${group_view_levels[*]}" hl="${_hl_index:-0}" pfx res="" src=c
  lv="${lv// /,}"
  pfx="$(_bvk_tmp)" || return 1
  printf '%s\n' "${items[@]}" >"$pfx.in"
  _gv_group_raw "$pfx" "$lv" "$hl"; res="$_gv_res"; src="$_gv_src"
  local rn="" rr="" rh="" rd=""
  read -r rn rr rh rd <<<"$res"
  if [ "$rn" != "$n" ] || [ -z "$rr" ]; then rm -f "$pfx" "$pfx".*; return 1; fi
  local -a _t=() _r=() _i=()
  mapfile -t _t <"$pfx.items"
  mapfile -t _r <"$pfx.rows"
  mapfile -t _i <"$pfx.irow"
  rm -f "$pfx" "$pfx".*
  if [ "${#_t[@]}" -ne "$n" ] || [ "${#_r[@]}" -ne "$rr" ] || [ "${#_i[@]}" -ne "$n" ]; then return 1; fi
  items=("${_t[@]}")
  _gv_row=("${_r[@]}")
  _gv_irow=("${_i[@]}")
  _gv_n=$n; _gv_R=$rr; _gv_depth=$rd
  _gv_first="${items[0]}"; _gv_last="${items[n-1]}"
  printf -v _gv_pad '%*s' $(( rd * 2 )) ''
  (( hl >= 1 && hl <= n )) && _hl_index="$rh"
  _win_lo=0; _win_hi=0; _meta_loaded=false        # the metadata window is by position, and positions just changed
  _BVK_GROUP_SRC="$src"
  _gv_on=true
  return 0
}

# ── display_items — public entry point

display_items() {
  declare -F _lk_load >/dev/null && _lk_load      # lock registry → 🔒 suffix
  if [ ${#items[@]} -eq 0 ]; then
    echo "🛑 This directory is empty"
    return
  fi
  if _needs_metadata && ! ${_vp_meta_primed:-false}; then
    _ensure_meta
  fi
  _display_items_flat
}

# ── Multi-select parser


# (Sort / file-details / group-by settings screens live in settings/bashbasicsbyvk_settings.sh)

# (Live name filter — _filter_snapshot/_filter_apply/_filter_clear and friends — lives in
#  settings/bashbasicsbyvk_filter.sh)
