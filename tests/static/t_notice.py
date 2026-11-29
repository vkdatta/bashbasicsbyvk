"""NOTHING IS DRAWN INSIDE A SCREEN THAT STAYS ON DISPLAY (AGENTS.md rule 21).
1. a loop that can skip its redraw (`*_fresh=false`) must also redraw when the handler printed something (`_bvk_screen_dirty`);
2. the workflow's end messages (`_wf_done`, `_wf_fail`) go through `_bvk_notify`, never a bare echo / printf;
3. `_vp_render_fresh` flushes the waiting notices and `_read_choice_raw` redraws in place when a run ended."""
import os, re, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lib')); import bvk
R = bvk.Report('notice')
for p in bvk.bash_files():
    t = bvk.read(p); R.check()
    if re.search(r'fresh=false', t) and '_bvk_screen_dirty' not in t:
        R.add('notice:nodirty:%s' % os.path.basename(p), '%s skips a redraw (fresh=false) but never asks _bvk_screen_dirty: a message printed by that arm stays inside the screen (rule 21)' % bvk.rel(p))
wf = bvk.read(os.path.join(bvk.F, 'workflow', 'bashbasicsbyvk_wf.sh'))
for fn in ('_wf_done', '_wf_fail'):
    R.check()
    L = wf.split('\n'); i = next((k for k, l in enumerate(L) if l.startswith(fn + '() {')), None); m = i is not None; body = ''
    if m:
        body = re.sub(r'\s+#\s.*$', '', L[i])
        if not body.rstrip().endswith('}'):
            j = i + 1
            while j < len(L) and not L[j].startswith('}'): body += '\n' + L[j]; j += 1
    if not m or '_bvk_notify' not in body or re.search(r'(^|[;&{ ])(echo|printf)\b', body):
        R.add('notice:wf:%s' % fn, '%s must send its message with _bvk_notify and print nothing itself (rule 21)' % fn)
vp = bvk.read(os.path.join(bvk.F, 'engine', 'ui', 'bashbasicsbyvk_viewport.sh'))
br = bvk.read(os.path.join(bvk.F, 'engine', 'ui', 'bashbasicsbyvk_browse.sh'))
R.check(2)
if '_bvk_notice_flush' not in vp: R.add('notice:flush', '_vp_render_fresh no longer flushes waiting notices (_bvk_notice_flush)')
if '_vp_redraw_in_place' not in br.split('_read_choice_raw() {', 1)[-1]: R.add('notice:redraw', '_read_choice_raw no longer redraws in place when a workflow run ended')
sys.exit(R.finish())
