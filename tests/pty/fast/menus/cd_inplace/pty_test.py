# cd in the main list changes only the "cd path" row of the header: no "Shell location set" line, no second menu block (BB-171220261640-2).
import sys, os
ROOT = sys.argv[1]
sys.path.insert(0, ROOT + '/tests/pty/lib')
from ptyapp import PtyApp
fail = 0
def check(c, msg):
    global fail
    print(('  ok   ' if c else '  FAIL ') + msg)
    if not c: fail = 1
def pop(home, work):
    os.makedirs(os.path.join(work, 'sub'), exist_ok=True); open(os.path.join(work, 'a.txt'), 'w').write('x')
a = PtyApp(ROOT, 120, 40, pop)
a.send('2\r'); a.settle()                     # into sub: nav path moves, cd path stays
n0 = a.text().count('Select:')
a.send('cd\r'); a.settle()
t = a.text()
check(t.rstrip().split('\n')[-1].startswith('Select:') and t.count('Select:') == n0, 'cd draws no second menu block')
check('Shell location set' not in t, 'no "Shell location set" line')
check(t.split('📂 cd path:')[-1].split('\n')[0].strip().endswith('/work/sub'), 'the cd path row now shows the folder')
a.send('u\r'); a.settle()
check('a.txt' in a.text().split('Select: u')[-1], 'the prompt still works after cd (u goes up)')
a.close()
sys.exit(fail)
