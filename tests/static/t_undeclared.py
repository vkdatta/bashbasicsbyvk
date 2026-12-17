"""UNDECLARED COMMANDS — suite #1, FATAL.  A word that WORKS on a menu but is not declared (no cmd_def) is a bug that stops everything.

Why it exists: `clr` of the Notifications screen ran, was printed in its footer, and was missing from cc (BB-171220261640-1).  Four older suites each
looked at one slice of the same question (arms: harvested loops · subcmds: STEM.verb case labels · xuikeys: hand-kept xui screens · footer: footer key
not in cc) and each was fixed after one more family slipped through.  They are replaced by this one, which asks the question once, everywhere:

    Every word the app ACTS ON at a prompt must be declared with a cmd_def, because cc, the live suggestions, the footer and the docs are built from cmd_def.

What it reads (all static, no terminal; the scanners of the four old suites, kept here):
  menu loop     a harvested menu's loop handles a key (case arm) that the menu does not declare               (was: arms)
  sub-command   a case label  STEM.word / "STEM word" / P-word  of a declared word or prefix command         (was: subcmds)
  screen        a hand-kept `_xui_screen` handler case label or footer key with no cmd_def of its own          (was: xuikeys)
  footer        a footer key the map accepts but cc does not list                                              (was: footer-cc)

Rules of this suite (owner, 2026-12-18):
  * It is the FIRST static suite and its failure is FATAL: the runner prints this report and stops, no other suite runs.
  * No baseline, no allowlist, no "known" entries: `--write-baseline` does nothing here.  The only fix is the declaration (one cmd_def line,
    then bashbasicsbyvk_mapgen and cmd_docs.sh --write as rule 22a says), or removing the dead branch.
  * Exit code 3 = undeclared commands found, 4 = the scanner itself is broken (it saw too little), 0 = clean.
"""
import os, re, sys, subprocess
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lib')); import bvk

if '--write-baseline' in sys.argv:
    print('undeclared: no baseline exists for this suite (and none may); nothing written'); sys.exit(0)

HERE = os.path.dirname(os.path.abspath(__file__))
FOUND = []                          # (kind, command, where, file, line, detail)
BROKEN = []
CHECKS = 0

def add(kind, cmd, where, f, line, detail):
    FOUND.append((kind, cmd, where, f, line, detail))

def line_of(f, pat, start=1):
    """1-based line of the first line (>= start) in file f (relative to script/) that matches regex pat; 0 when none"""
    try: L = bvk.read(os.path.join(bvk.SCRIPT, f)).split('\n')
    except Exception: return 0
    for i in range(max(start, 1) - 1, len(L)):
        if re.search(pat, L[i]): return i + 1
    return 0

defs, _ = bvk.parse_cmd_defs()
by_file = {}                                                     # commands file -> {id: kind}
for (f, i), d in defs.items(): by_file.setdefault(f, {})[i.lower()] = d['kind']
ids_in = {f: set(v) for f, v in by_file.items()}
cmd_file = {}                                                    # commands file name -> path relative to script/
for p in bvk.all_files():
    if p.endswith('commands.sh'): cmd_file[os.path.basename(p)] = bvk.rel(p)

# ── 1. menu loops: what the harvested loop handles but the menu does not declare (and footers that print an undeclared key) ──────────────────────
out = subprocess.run([sys.executable, os.path.join(HERE, 'lib', 'arms_core.py')], capture_output=True, text=True, timeout=60).stdout
cur = None; menus_seen = 0; loopfile = {}
for l in out.splitlines():
    m = re.match(r'^(\S+)\s+coverage', l)
    if m: cur = m.group(1); menus_seen += 1; continue
    m = re.match(r'^\s+loop file:\s*(\S+)', l)
    if m and cur: loopfile[cur] = m.group(1); continue
    for tag, kind in (('loop handles but not declared', 'menu loop'), ('footer prints but not declared', 'footer')):
        if tag in l and cur:
            for k in l.split(':', 1)[1].split():
                CHECKS += 1
                f = loopfile.get(cur, '?')
                n = line_of(f, r'(^|[|\s(\'"])' + re.escape(k.rstrip('-')) + r'(-?\*|-)?(\||\)|["\'])') if kind == 'menu loop' else line_of(f, r'"' + re.escape(k) + r'[:"]')
                add(kind, k, 'menu `%s`' % cur, f, n, 'the %s takes/prints it, the menu declares no cmd_def for it' % ('loop' if kind == 'menu loop' else 'footer'))
if menus_seen < 15: BROKEN.append('menu-loop scanner saw only %d menus' % menus_seen)
CHECKS += menus_seen

# ── 2. sub-commands: a case label STEM.word of a declared word / prefix command with no cmd_def of its own ────────────────────────────────────────
stems = sorted({(i.lower(), d['kind'], f) for (f, i), d in defs.items() if d['kind'] in ('word', 'prefix') and len(i) > 1}, key=lambda x: -len(x[0]))
CASE_OPEN = re.compile(r'(?:^|[;&|{(\s])case\s+.+?\s+in(?:\s|$)')
ESAC = re.compile(r'(?:^|[;\s])esac\b')
ARM = re.compile(r'^\s*\(?\s*([^\s()#;][^()]*?)\)(?:\s|;|$)')
GLOB = re.compile(r'[*?\[\]$`]')
def labels():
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
    seen += 1
    t = tok.lower()
    for stem, kind, f in stems:
        sub = None
        if kind == 'word':
            if t.startswith(stem + '.') and re.fullmatch(r'[a-z0-9][a-z0-9._-]*', t[len(stem) + 1:]): sub = t
            elif t.startswith(stem + ' ') and re.fullmatch(r'[a-z][a-z0-9_-]*', t[len(stem) + 1:]): sub = stem + '.' + t[len(stem) + 1:]
        elif t.startswith(stem) and re.fullmatch(r'[a-z][a-z0-9._-]*', t[len(stem):]): sub = t
        if sub is None: continue
        CHECKS += 1
        if sub not in ids_in.get(f, set()) and (stem, sub) not in reported:
            reported.add((stem, sub))
            add('sub-command', sub, 'sub-command of `%s`' % stem, bvk.rel(p), n, 'case label `%s` runs; no cmd_def for it in %s' % (tok, f))
        break
if seen < 500: BROKEN.append('sub-command scanner read only %d case labels' % seen)

# ── 3. hand-kept screens (_xui_screen + _xui_loop): case labels and footer keys with no cmd_def in the screen's own commands file ─────────────────
lines_of = {p: bvk.read(p).split('\n') for p in bvk.bash_files() if not bvk.is_stub_file(p)}
def body(name):
    for p, L in lines_of.items():
        for i, l in enumerate(L):
            if re.match(r'^' + re.escape(name) + r'\(\)\s*\{', l):
                if l.rstrip().endswith('}'): return p, i + 1, [(i + 1, l)]
                out_ = [(i + 1, l)]; j = i + 1
                while j < len(L) and not L[j].startswith('}'): out_.append((j + 1, L[j])); j += 1
                return p, i + 1, out_
    return None, 0, []
screens = {}
for p, L in lines_of.items():
    for i, l in enumerate(L):
        m = re.search(r'(?<![A-Za-z_])_xui_screen\s+([a-z][a-z_0-9]*)\s*($|[;#&|])', l)
        if not m or l.lstrip().startswith('#'): continue
        for j in range(i, min(i + 14, len(L))):
            h = re.search(r'(?<![A-Za-z_])_xui_loop\s+([A-Za-z_0-9]+)', L[j])
            if h: screens[m.group(1)] = h.group(1); break
            if j > i and re.match(r'^\}', L[j]): break
def norm(k):
    k = k.strip().strip('"\'')
    if not k or k == '*' or '\\' in k or k[0] in '[$_@#' or k[0].isdigit() or '"' in k or ' ' in k: return None
    k = re.sub(r'-?N$', lambda m: '-1' if m.group(0).startswith('-') else '', k).replace('*', '1')
    if k in ('u', 'a', 'a-1', 'N') or not re.match(r'^[a-z][a-z.0-9-]*$', k): return None
    return k
def declared(ids, k):
    if k in ids: return True
    for i, kind in ids.items():
        if kind == 'prefix' and k.startswith(i) and i.endswith('-'): return True
        if kind == 'prefix' and re.fullmatch(re.escape(i) + r'-?\d.*', k): return True
    return False
for pfx, h in sorted(screens.items()):
    f = 'bashbasicsbyvk_xui_%smenucommands.sh' % pfx
    own = by_file.get(f)
    hp, hl, hb = body(h)
    if own is None:
        add('screen', '(whole screen)', 'screen `%s`' % pfx, bvk.rel(hp) if hp else '?', hl, '_xui_screen %s has no %s: none of its words are declared' % (pfx, f)); continue
    ids = dict(by_file.get('bashbasicsbyvk_xuimenucommands.sh', {})); ids.update(own)      # generic xui words (fx sw api ...) are refused on purpose
    keys = {}
    for n, l in hb:
        am = re.match(r'^\s{2,8}([^\s#()][^)]*)\)\s', l + ' ')
        if am and not l.strip().startswith(('case', 'if', 'echo', 'local', 'for', 'while', 'return', '[[')):
            for k in am.group(1).split('|'):
                k = norm(k)
                if k: keys.setdefault(k, (bvk.rel(hp), n, 'case label of %s' % h))
    fp, fl, fb = body(pfx + '_footer')
    for n, l in fb:
        for tok in re.findall(r'"([a-z][a-z.0-9-]*(?:-N)?)(?::[^"]*)?"', l):
            k = norm(tok)
            if k: keys.setdefault(k, (bvk.rel(fp), n, 'footer of %s' % pfx))
    for k, (kf, kn, why) in sorted(keys.items()):
        CHECKS += 1
        if not declared(ids, k): add('screen', k, 'screen `%s`' % pfx, kf, kn, '%s; no cmd_def in %s' % (why, f))
if not screens: BROKEN.append('no _xui_screen + _xui_loop pair found')

# ── 4. footers: a key the map accepts that cc does not list ───────────────────────────────────────────────────────────────────────────────────────
maps_p = bvk.parse_maps(); mlist = [dict(map=m, func=v['head'].get('func', '-')) for m, v in sorted(maps_p.items())]
rows = bvk.dump_all(sorted(maps_p), {m: v['file'] for m, v in maps_p.items()})
act = {}; cc = {}
for r in rows:
    if r[0] == 'R': act[(r[1], r[2], r[3])] = r[4]
    elif r[0] == 'C': cc.setdefault((r[1], r[2]), set()).add(r[3])
funcs = bvk.defined_functions()
ITEM = re.compile(r'"([A-Za-z.=-][A-Za-z0-9.=,-]*?):[^"]*"')
CALL = re.compile(r'_(?:mc_footer|mc_footer_std|tm_footer|mc_footer_register)\b|\b_f(?:\+)?=\(|\b_f\[')
def fkeys(text):
    o = set()
    for l in text.splitlines():
        if l.lstrip().startswith('#') or not CALL.search(l): continue
        for k in ITEM.findall(l):
            k = re.sub(r'\.[a-z]+$', '', k); k = re.sub(r'N$', '', k)
            if k in ('N', '') or re.search(r'\d', k) or k.startswith('#'): continue
            o.add(k)
    return o
fby = {}
for m in mlist:
    cands = funcs.get(m['func'], [])[:1] if m['func'] not in ('-', '') else []
    if not cands and m['map'].startswith('xui_'): cands = (funcs.get(m['map'][4:] + '_footer') or funcs.get(m['map'][4:] + '_menu_footer') or [])[:1]
    for f in cands: fby.setdefault(f, []).append(m['map'])
for f, ms in sorted(fby.items()):
    for k in sorted(fkeys(bvk.read(f))):
        CHECKS += 1; kl = k.lower(); ok_any = False; bad = None
        for m in ms:
            a = act.get((m, 'menu', kl)) or act.get((m, 'text', kl))
            if a in ('run', 'local', 'back'):
                if kl in cc.get((m, 'menu'), set()) | cc.get((m, 'text'), set()): ok_any = True
                else: bad = bad or m
            else: ok_any = True                                       # refused / blocked: the footer suite judges that, not this one
        if not ok_any and bad:
            add('footer', k, 'menu `%s`' % bad, bvk.rel(f), line_of(bvk.rel(f), r'"' + re.escape(k) + r'[:"]'), 'footer prints it and the map accepts it, but cc does not list it')
if not rows: BROKEN.append('the intent dump returned no rows')

# ── verdict ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
seen_ids = set(); uniq = []
for x in FOUND:
    key = (x[1], x[3], x[2])
    if key in seen_ids: continue
    seen_ids.add(key); uniq.append(x)
FOUND = uniq
if BROKEN:
    print('FATAL: the undeclared-commands scanner is broken (%s): a green result would mean nothing.' % '; '.join(BROKEN)); sys.exit(4)
if not FOUND:
    print('undeclared: %d checks, 0 undeclared commands' % CHECKS); sys.exit(0)
print('=' * 96)
print('FATAL: %d UNDECLARED COMMAND%s' % (len(FOUND), '' if len(FOUND) == 1 else 'S'))
print('These commands WORK on a menu but were never declared (no cmd_def), so cc, the suggestions, the footer and the docs cannot show them.')
print('=' * 96)
byf = {}
for x in FOUND: byf.setdefault(x[3], []).append(x)
for f in sorted(byf):
    print('\nscript/%s' % f)
    for kind, cmd, where, _, n, detail in sorted(byf[f], key=lambda x: (x[4], x[1])):
        print('   %-14s %-22s %s   line %s' % (cmd, '[' + kind + ']', where, n or '?'))
        print('                  %s' % detail)
print('\nFIX: one `cmd_def` line per command in the commands file named above (aliases too), then `bashbasicsbyvk_mapgen` and `cmd_docs.sh --write`')
print('     (AGENTS.md rules 14, 22, 22a).  No baseline, no allowlist: this suite has none.  Nothing else runs until this is clean.')
sys.exit(3)
