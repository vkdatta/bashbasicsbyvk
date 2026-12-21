"""SMARTLOAD GUARDS (BB-211220260210-2..27) — the static part of the loading-bar audit; what a live terminal is not needed for.
  label    _sl_label output is printable: no ESC / newline from an override, no leading blanks, a name that starts with a digit is kept, a bare number list says nothing
  secret   the label of a typed answer never carries a secret: the `read -s` test in smartmenu.sh also matches a BARE -s
  debug    no `$(_sl_from ..)` / `$( ((_SL_WANT..` fork on a hot path unless debugging is on (they ran on every Enter)
  code     no octal-prone number test (10# needed), no dead _SL_LAUNCH, _sl_send checks the animator, _sl_wipe survives a silent animator, shutdown always wipes,
           _sl_launch only watches an external program, temp files are created private and swept
Reads code; sources smartload.sh with VK_SMARTLOAD=0 (no terminal, no animator)."""
import os, re, subprocess, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lib')); import bvk
R = bvk.Report('smartload')
SL = next(p for p in bvk.all_files() if os.path.basename(p) == 'bashbasicsbyvk_smartload.sh')
SM = next(p for p in bvk.all_files() if os.path.basename(p) == 'bashbasicsbyvk_smartmenu.sh')
sl, sm = bvk.read(SL), bvk.read(SM)

def label(*a):
    out = subprocess.run(['bash', '-c', 'VK_SMARTLOAD=0; source "$1"; shift; _sl_label "$@"; printf %s "$_SL_NEWLABEL"', 'x', SL, *a], capture_output=True, text=True, timeout=20, env={'PATH': os.environ.get('PATH', '/usr/bin:/bin'), 'LC_ALL': 'C.UTF-8'})
    return out.stdout
CASES = [(('', '', 'Bad\x1b[2J\x1b]0;x\x07label\n2'), lambda s: not re.search(r'[\x00-\x1f\x7f]', s) and s.startswith('Bad'), 'an override label with ESC / newline is printable'),
         (('', '   padded name'), lambda s: s == 'Working on padded name', 'leading blanks of a row name are dropped'),
         (('2024-report.xlsx', ''), lambda s: s == 'Working on 2024-report.xlsx', 'a typed name that starts with a digit is kept'),
         (('1,3-5', ''), lambda s: s == 'Working', 'a number list says nothing'),
         (('', '3) [ ] Delete files'), lambda s: s == 'Working on Delete files', 'number and mark are dropped'),
         (('', 'x' * 90), lambda s: len(s) <= len('Working on ') + 40, 'a long name is cut to 40')]
for args, ok, what in CASES:
    R.check(); got = label(*args)
    if not ok(got): R.add('label:' + re.sub(r'\W+', '_', what), 'label %r for %r: %s' % (got, args, what))

R.check()
for m in re.finditer(r'^.*__cmf_lab="Working".*$', sm, re.M):
    if '-[!-]*s*' in m.group(0) or '*s*' not in m.group(0): R.add('secret:smartmenu:bare_s', 'the read -s test misses a bare -s (pattern -[!-]*s* needs a second s): a typed password would become the bar label')
if '__cmf_lab="Working"' not in sm: R.add('secret:smartmenu:gone', 'the secret guard of _cm_read_fallback is gone')

for n, l in enumerate(sl.split('\n'), 1):
    R.check()
    if ('$(_sl_from' in l or '$( ((_SL' in l) and '[ -n "$_SL_DBG" ]' not in l and not l.lstrip().startswith('#') and not l.lstrip().startswith('_sl_from()'):
        R.add('debug:smartload:%d' % n, 'smartload.sh:%d forks a $( ) to build a debug line even when debugging is off' % n)

def need(id_, ok, msg): R.check(); (None if ok else R.add('code:' + id_, msg))
need('octal', '10#' in sl and '{1,6}' in sl, 'VK_SMARTLOAD_*_MS must be parsed base 10 with a digit limit (0500 was octal, 08 an error)')
need('dead_launch', '_SL_LAUNCH' not in sl, '_SL_LAUNCH is set and never read')
need('send_alive', re.search(r'_sl_send\(\) \{ kill -0 "\$_SL_PID"', sl), '_sl_send must check the animator: a full control pipe blocks the app')
need('wipe_blind', 'wiping blind' in sl, '_sl_wipe must erase when the animator does not answer')
need('shutdown_wipe', re.search(r'_sl_shutdown\(\) \{.*?\n  _sl_wipe\b', sl, re.S), '_sl_shutdown must always wipe (launch / hold bars)')
need('launch_ext', '!= file ]' in sl, '_sl_launch must only draw for an external program (type -t file)')
need('private_files', 'mkfifo -m 600' in sl and 'set -C' in sl and '_sl_sweep' in sl, 'temp files: private fifos, exclusive label file, sweep of dead apps')
need('release_unbalanced', 'release IGNORED' in sl, '_sl_release without a hold must not re-arm the bar')
need('newest_child', re.search(r'\(\( c > best \)\)', sl), '_sl_kid_wrote must follow the NEWEST child of the app, not the first one')
need('utf8_slice', '${left// /░}' in sl and '${track:0:' not in sl, 'the bar track must be built from spaces, not cut by character index')
sys.exit(R.finish())
