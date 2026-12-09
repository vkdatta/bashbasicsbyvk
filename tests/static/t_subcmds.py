"""SUB-COMMANDS ARE DECLARED (AGENTS.md rule 22; BB-091220260701-1) — no typed word lives only in a `case` label.

A `word` command (gd, .s, .d, .dm ...) matches  STEM, "STEM args" and "STEM.anything", so the main loop hands every STEM.x to ONE handler,
which may live in any file. Its sub-commands (gd.export, .dm.warm, .s.clr ...) are then only `case` labels in that handler: they run, but cc,
the hint row, the footer and the docs (all built from cmd_def) never learn they exist. The arms suite cannot see them (it reads the loop's own
file, and the loop only says `gd.*`). This suite reads EVERY case label in every bash file instead:

  subcmd-undeclared:<stem>:<word>   a case label  STEM.word  (or "STEM word", or a prefix command's  P-word) has no cmd_def of its own
                                    in the file that defines STEM.  Fix: one cmd_def line next to STEM (aliases too: "Same as X"), then
                                    bashbasicsbyvk_mapgen and cmd_docs.sh --write. Never an allowlist here.
  subcmd-scan:empty                 the scanner found no case labels at all: the scan itself is broken
"""
import os, re, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lib')); import bvk
R = bvk.Report('subcmds')

defs, _ = bvk.parse_cmd_defs()
ids_in = {}                                               # commands file -> {id}
for (f, i) in defs: ids_in.setdefault(f, set()).add(i.lower())
stems = sorted({(i.lower(), d['kind'], f) for (f, i), d in defs.items() if d['kind'] in ('word', 'prefix') and len(i) > 1},
               key=lambda x: -len(x[0]))

CASE_OPEN = re.compile(r'(?:^|[;&|{(\s])case\s+.+?\s+in(?:\s|$)')
ESAC = re.compile(r'(?:^|[;\s])esac\b')
ARM = re.compile(r'^\s*\(?\s*([^\s()#;][^()]*?)\)(?:\s|;|$)')
GLOB = re.compile(r'[*?\[\]$`]')

def labels():
    """(file, line, token) for every literal word of every case arm"""
    for p in bvk.bash_files():
        if bvk.is_stub_file(p): continue
        depth = 0
        for n, raw in enumerate(bvk.read(p).split('\n'), 1):
            line = raw.split(' #', 1)[0] if not raw.lstrip().startswith('#') else ''
            if not line.strip(): continue
            opened = len(CASE_OPEN.findall(line))
            if depth > 0 or opened:
                body = CASE_OPEN.split(line, 1)[-1] if opened else line
                m = ARM.match(body)
                if m and not body.lstrip().startswith(('if ', 'for ', 'while ', 'echo ', 'printf ', 'local ', 'case ')):
                    for tok in m.group(1).split('|'):
                        tok = tok.strip().strip('"\'').replace('\\ ', ' ')
                        if tok and not GLOB.search(tok): yield p, n, tok
            depth += opened - len(ESAC.findall(line))
            if depth < 0: depth = 0

seen = 0; reported = set()
for p, n, tok in labels():
    seen += 1; R.check()
    t = tok.lower()
    for stem, kind, f in stems:
        sub = None
        if kind == 'word':
            if t.startswith(stem + '.') and re.fullmatch(r'[a-z0-9][a-z0-9._-]*', t[len(stem) + 1:]): sub = t
            elif t.startswith(stem + ' ') and re.fullmatch(r'[a-z][a-z0-9_-]*', t[len(stem) + 1:]): sub = stem + '.' + t[len(stem) + 1:]   # ".s help" = .s.help
        elif t.startswith(stem) and re.fullmatch(r'[a-z][a-z0-9._-]*', t[len(stem):]): sub = t                                         # snap-ls
        if sub is None: continue
        if sub not in ids_in.get(f, set()) and (stem, sub) not in reported:
            reported.add((stem, sub))
            R.add('subcmd-undeclared:%s:%s' % (stem, sub),
                  '%s:%d  `%s` runs but has no cmd_def in %s: cc / hint / docs cannot show it (AGENTS.md rule 22)' % (bvk.rel(p), n, tok, f))
        break                                             # the longest stem decides
if seen < 500: R.add('subcmd-scan:empty', 'only %d case labels read: the scanner is broken' % seen)
sys.exit(R.finish())
