#!/usr/bin/env python3
"""u = ONE QUESTION BACK. A function that asks a question after another one (itself or through a helper it
calls) must chain them with _mc_steps; a step function asks one question only. No baseline: any finding fails."""
import os, re, sys, glob
root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 and sys.argv[1][0] != '-' else os.path.join(os.path.dirname(__file__), '..', '..'))
PRIM = r'_mc_select|_mc_text|_mc_review|_bvk_menu|_bvk_yn|_bvk_ask|_bvk_read|bashbasicsbyvk_ask|bashbasicsbyvk_yn'
SKIP = ('/engine/debug/', '/engine/ui/bashbasicsbyvk_menuchrome.sh', '/engine/ui/bashbasicsbyvk_choose.sh')
funcs = {}
for f in glob.glob(root + '/script/**/*', recursive=True):
    if not os.path.isfile(f) or any(s in f for s in SKIP) or f.endswith(('.py', '.md', '.tpl', '.list')): continue
    try: lines = open(f, encoding='utf-8').read().split('\n')
    except UnicodeDecodeError: continue
    name = None
    for n, l in enumerate(lines, 1):
        m = re.match(r'^\s{0,2}([A-Za-z_]\w*)\s*\(\)\s*\{(.*)', l)
        if m and name is None:
            name, body = m[1], []
            if m[2].rstrip().endswith('}'): funcs[name] = (f, [(n, m[2])]); name = None
            else: body.append((n, m[2]))
            continue
        if name:
            if re.match(r'^\s{0,2}\}', l): funcs[name] = (f, body); name = None
            else: body.append((n, l))
def code(l):
    l = re.sub(r'(^|\s)#.*', '', l)
    return re.sub(r"'[^']*'|\"(\\.|[^\"\\$])*\"", '""', l)
CMD = r'(?:^|[;&|{(!]|\bthen\b|\bdo\b|\bif\b|\belse\b|\bwhile\b|\))\s*(?:[A-Za-z_]\w*=\S*\s+)*'
asking = set()                      # helpers that ask, directly or through another helper
def calls(body):
    pat = re.compile(CMD + r'(' + '|'.join([PRIM] + sorted(map(re.escape, asking))) + r')(?![\w-])')
    return [(n, m[1]) for n, l in body for m in pat.finditer(code(l))]
while True:
    new = {k for k, (_, b) in funcs.items() if calls(b)} - asking
    new = {k for k in new if k.startswith('_')}      # private helpers carry a question up; a public command is its own action
    if not new: break
    asking |= new
# BROKEN = a later question whose failure leaves the function: u exits instead of going back.  REVIEW = any other chain.
direct = re.compile(CMD + r'(' + PRIM + r')(?![\w-])')
bad, review = [], []
for k, (f, b) in sorted(funcs.items()):
    if len(calls(b)) < 2 : continue
    q = [(n, code(l)) for n, l in b if direct.search(code(l)) and 'chain-ok:' not in l]
    n_q = sum(len(direct.findall(l)) for _, l in q)
    hit = [n for i, (n, l) in enumerate(q) if (i or len(direct.findall(l)) > 1) and re.search(r'\|\|\s*(return\b|\{[^}]*\breturn\b)', l)]
    rel = os.path.relpath(f, root)
    if n_q > 1 and hit: bad.append(f'{rel} {k}() line {",".join(map(str, hit))}')
    elif not any('_mc_steps' in code(l) for _, l in b): review.append(f'{rel} {k}()')
base_p = os.path.join(root, 'tests', 'static', 'baseline', 'chain.txt')
if '--write-baseline' in sys.argv:
    open(base_p, 'w').write('\n'.join(review) + '\n'); sys.exit(0)
known = set(open(base_p).read().split('\n')) if os.path.exists(base_p) else set()
new = [r for r in review if r not in known]
for x in bad: print('FAIL broken chain:', x)
for x in new: print('FAIL new unchained questions:', x)
print(f'RESULT {"FAIL" if bad or new else "OK"} chain: {len(bad)} broken, {len(new)} new, {len(review)-len(new)} known to review')
sys.exit(1 if bad or new else 0)
