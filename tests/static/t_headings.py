"""A DESCRIPTOR ROW IS DIM: a heading above numbered rows is printed with _mc_group, never a plain echo / printf."""
import os, re, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lib')); import bvk
R = bvk.Report('headings')
HEAD = re.compile(r'''(?:^|[;{])\s*(?:echo|printf)\s+(["'])\s+[A-Z][^"'$)]*\1''')
for p in bvk.bash_files():
    L = bvk.read(p).split('\n'); R.check()
    for i, l in enumerate(L):
        if l.lstrip().startswith('#') or not HEAD.search(l): continue
        if re.search(r'\b_tpl_row\s', '\n'.join(L[i:i+2])):
            R.add('headings:%s:%d' % (os.path.basename(p), i + 1), '%s:%d prints a heading above rows in normal opacity: use _mc_group' % (bvk.rel(p), i + 1))
sys.exit(R.finish())
