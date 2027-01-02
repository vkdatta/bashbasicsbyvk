# Where a list opens (Settings > Display: "Going back lands on" / "Pick screens start on") and Shift+Up / Shift+Down range select.
# Owner, 2026-12-31: 10 000 items, on row 9500 (a folder); after going in, doing things and u, the list was at row 1; Delete started at row 1.
import sys, os, re
ROOT = sys.argv[1]
sys.path.insert(0, ROOT + '/tests/pty/lib')
from ptyapp import PtyApp
fail = 0
def check(c, msg):
    global fail
    print(('  ok   ' if c else '  FAIL ') + msg)
    if not c: fail = 1
N = 150
def pop(home, work):
    for i in range(1, N + 1): open(os.path.join(work, 'f%03d.txt' % i), 'w').write('x')
    os.makedirs(os.path.join(work, 'f120_dir'), exist_ok=True); open(os.path.join(work, 'f120_dir', 'in.txt'), 'w').write('x')
    open(os.path.join(home, '.bashbasicsbyvk_seed'), 'w').write('x')
a = PtyApp(ROOT, 120, 40, pop)
a.send('f120_dir', 0.2); a.settle()                      # find the row of the folder: type its name in the live = filter? no: read the screen after a big jump
a.send('\x15'); a.settle()                               # Ctrl-U: clear the line
a.send('\x1b[F'); a.settle()                             # End: last row highlighted (the list is sorted, the folder is somewhere in it)
t = a.text()
m = re.search(r'^\s*(\d+)\)\s.*f120_dir', t, re.M)
row = None
if not m:
    # scroll until the folder row shows
    for _ in range(12):
        a.send('\x1b[5~'); a.settle()
        m = re.search(r'^\s*(\d+)\)\s.*f120_dir', a.text(), re.M)
        if m: break
row = int(m.group(1)) if m else 0
check(row > 100, 'the folder f120_dir has a row deep in the list (row %d of ~%d)' % (row, N + 1))
a.send('\x15'); a.send(str(row) + '\r'); a.settle()         # enter the folder from that row
check('in.txt' in a.text(), 'entered the folder')
n_raw = len(a.raw)
a.send('u\r'); a.settle()
t = a.text()
check(b'\x1b[1;7m' not in a.raw[n_raw:], 'u: no row is ever drawn highlighted (no reverse-video in the output)')
check(re.search(r'^\s*%d\)\s.*f120_dir' % row, t, re.M) is not None, 'u: the parent list shows the folder row %d (window follows it, not row 1)' % row)
check(re.search(r'^\s*1\)\s', t, re.M) is None, 'row 1 is off screen: the window is around row %d' % row)
# nothing is highlighted (the Select line is empty); the first Down starts from the remembered row
check(re.search(r'Select:\s*$', t, re.M) is not None, 'the restored place highlights nothing (Select line empty)')
a.send('\x1b[B'); a.settle()
check(re.search(r'Select:\s*%d\s*$' % row, a.text(), re.M) is not None, 'the first Down takes the remembered row %d' % row)
a.send('\x15'); a.settle()
# a bare Enter does not open the restored highlight
n0 = a.text().count('Select:')
a.send('\r'); a.settle()
check('in.txt' not in a.text(), 'a bare Enter on a restored highlight opens nothing')
# delete mode starts where the person was
a.send('d\r'); a.settle()
t = a.text()
check(re.search(r'^\s*1\)\s', t, re.M) is None and re.search(r'^\s*%d\)\s' % row, t, re.M) is not None, 'Delete opens with row %d on screen (not row 1)' % row)
a.send('\x1b[B'); a.settle()
check(re.search(r'Select:\s*%d\s*$' % row, a.text(), re.M) is not None, 'the first Down in Delete takes row %d' % row)
a.send('\x15'); a.settle()
a.send('\x1b[1;2B'); a.settle()                          # Shift+Down from nothing typed: starts at the place and takes the next row too
check(re.search(r'Select:\s*%d-%d\s*$' % (row, row + 1), a.text(), re.M) is not None, 'Shift+Down in Delete -> %d-%d on the Select line' % (row, row + 1))
a.send('\x1b[1;2B'); a.settle()
check(re.search(r'Select:\s*%d-%d\s*$' % (row, row + 2), a.text(), re.M) is not None, 'Shift+Down again extends the range -> %d-%d' % (row, row + 2))
a.send('\x1b[1;2A'); a.send('\x1b[1;2A'); a.send('\x1b[1;2A'); a.settle()
check(re.search(r'Select:\s*%d-%d\s*$' % (row - 1, row), a.text(), re.M) is not None, 'Shift+Up past the start flips the range -> %d-%d' % (row - 1, row))
a.send('u\r'); a.settle()                                # u leaves the Delete screen only
# main list: shift range is typed live; Enter selects them
a.send('\x15'); a.send(str(row)); a.settle()
a.send('\x1b[1;2B'); a.send('\x1b[1;2B'); a.settle()
check(re.search(r'Select:\s*%d-%d\s*$' % (row, row + 2), a.text(), re.M) is not None, 'main list: Shift+Down x2 -> Select: %d-%d' % (row, row + 2))
a.send('\r'); a.settle()
check('3 selected' in a.text() and re.search(r'^\s*\+%d\)' % row, a.text(), re.M) is not None, 'Enter selected the 3 rows (3 selected, row %d marked +)' % row)
a.close()
# the old behaviour is a setting: "Going back lands on" = Row 1
def pop_first(home, work):
    pop(home, work)
    os.makedirs(os.path.join(home, '.config', 'bashbasicsbyvk'), exist_ok=True)
    open(os.path.join(home, '.config', 'bashbasicsbyvk', 'config'), 'w').write('nav_back_place=first\nnav_pick_place=first\n')
b = PtyApp(ROOT, 120, 40, pop_first)
b.send('%d\r' % row); b.settle(); b.send('u\r'); b.settle()
check(re.search(r'^\s*1\)\s', b.text(), re.M) is not None, 'Going back lands on = Row 1: the list opens at the top again')
b.send('d\r'); b.settle()
check(re.search(r'^\s*1\)\s', b.text(), re.M) is not None, 'Pick screens start on = Row 1: Delete opens at the top again')
b.close()
sys.exit(fail)
