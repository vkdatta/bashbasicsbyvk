"""DISPLAY TAG — what is on the screen decides the marks, and the code says so with ONE tag.   (owner's rule, AGENTS.md R6a)
  Files / folders / items to browse = a DISPLAY LIST: numbered rows with NO mark.      Options to choose = a DISPLAY OPTION: every numbered row starts with [ ]
  ([o] on the highlighted row of a pick-one menu, [x] on the selected rows of a pick-many menu).
  The tag wraps the call that draws a row:   isDisplayOption _tpl_row 3 "Copy"      isDisplayList _tpl_row_prefix "$i"      (bashbasicsbyvk_tpl.sh)
  display:tag     a call of _tpl_row / _tpl_row_prefix (the ONE row gutter) without a tag in front of it.  A new menu is drawn with its tag, or this fails.
  display:tagfn   a tag that wraps nothing it can run (isDisplayList / isDisplayOption as the last word of a line).
Static, no terminal, no app start, no sleeps."""
import os, re, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lib')); import bvk
R = bvk.Report('display')
CALL = re.compile(r'(?<![\w])_tpl_row(?:_prefix)?\s+[^\s)]')           # a CALL has an argument; a definition is  _tpl_row() {
TAGGED = re.compile(r'isDisplay(?:List|Option)\s+_tpl_row(?:_prefix)?\s')
BARE = re.compile(r'isDisplay(?:List|Option)\s*(?:$|[;&|)])')
for f in bvk.bash_files():
    if os.path.basename(f) in ('bashbasicsbyvk_tpl.sh', 'bashbasicsbyvk_loadmap_stubs.sh'): continue      # the gutter itself; the generated stubs
    fn = '-'
    for n, raw in enumerate(bvk.read(f).splitlines(), 1):
        m = re.match(r'^(\w[\w.:-]*)\(\)\s*\{', raw)
        if m: fn = m.group(1)
        line = raw.split(' #', 1)[0] if not raw.lstrip().startswith('#') else ''
        if not line.strip(): continue
        for c in CALL.finditer(line):
            R.check()
            pre = line[:c.start()]
            if not re.search(r'isDisplay(?:List|Option)\s+$', pre):
                R.add('display:tag:%s:%s:%d' % (bvk.rel(f), fn, n), '%s:%d  %s: _tpl_row / _tpl_row_prefix without isDisplayList / isDisplayOption in front: say what this row shows' % (bvk.rel(f), n, fn))
        if BARE.search(line):
            R.check(); R.add('display:tagfn:%s:%s:%d' % (bvk.rel(f), fn, n), '%s:%d  %s: a display tag with nothing to run' % (bvk.rel(f), n, fn))
sys.exit(R.finish())
