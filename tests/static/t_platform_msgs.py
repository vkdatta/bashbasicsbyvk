"""PLATFORM-NEUTRAL VIEW / OPEN / SHARE — the code a person reaches on EVERY machine (phone, Mac, WSL, Linux, Docker, Cloud Shell, a server over ssh)
must not carry one platform's name, folders or programs.  How a machine opens or shares a file is the business of ONE tool,
bashbasicsbyvk_handoff; the callers only pass the file on (the desktop takes it, or, with no screen, up- sends it to the viewer).
A message like "Cannot write to /sdcard/Download (Termux: run termux-setup-storage)" on a Mac or in Docker is the bug this suite keeps out
(BB-051220261019-1).  Fails when:  a caller names a platform's opener, folder or app;  the tool is missing;  the no-screen route stops going through up-;
a caller still uses the removed Android-only helpers (force_open, force_share, _copy_to_shared, determine_shared_dir)."""
import os, re, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lib')); import bvk
R = bvk.Report('platform_msgs')
CALLERS = ('bashbasicsbyvk_run.sh', 'bashbasicsbyvk_help.sh')           # View, Share, Run on a document, the help index
TOOLS = ('bashbasicsbyvk_handoff',)
PLATFORM = re.compile(r'termux|/sdcard|storage/shared|\bxdg-open\b|\bwslview\b|\bexplorer\.exe\b|\bam start\b|android\.intent|\bpbcopy\b', re.I)
REMOVED = re.compile(r'\b(force_open|force_share|_copy_to_shared|determine_shared_dir)\b')
have = {os.path.basename(p): p for p in bvk.all_files()}
for t in TOOLS:
    R.check()
    if t not in have: R.add('platform:missing:%s' % t, '%s is missing: View / Share / Run on a document need it on every machine' % t)
for name in CALLERS:
    p = have.get(name)
    if not p: R.add('platform:missing:%s' % name, '%s not found' % name); continue
    for n, line in enumerate(bvk.read(p).split('\n'), 1):
        R.check()
        code = line.split('#', 1)[0] if not re.search(r'["\'].*#.*["\']', line) else line      # a comment may explain why; a message or a command may not
        m = PLATFORM.search(code)
        if m: R.add('platform:%s:%d' % (name, n), '%s:%d names a platform (%s): move it into bashbasicsbyvk_handoff, the callers stay neutral' % (bvk.rel(p), n, m.group(0)))
        if REMOVED.search(line): R.add('removed:%s:%d' % (name, n), '%s:%d uses a removed Android-only helper: View / Share go through _rf_view / _rf_share' % (bvk.rel(p), n))
# the no-screen route is the upload (up-): the viewer lives behind its link, nothing is rendered in the terminal
R.check()
run = bvk.read(have.get('bashbasicsbyvk_run.sh', ''))
if '_up_do_multipart_upload' not in run: R.add('route:run:no-up', 'bashbasicsbyvk_run.sh no longer sends a file through up- (_up_do_multipart_upload) on a machine with no screen')
# nothing else may bring the removed helpers back
for p in bvk.all_files():
    if os.path.basename(p) in CALLERS or not bvk.is_bash(p): continue
    for n, line in enumerate(bvk.read(p).split('\n'), 1):
        if REMOVED.search(line) and not line.lstrip().startswith('#') and 'loadmap_stubs' not in p:
            R.add('removed:%s:%d' % (os.path.basename(p), n), '%s:%d uses a removed Android-only helper' % (bvk.rel(p), n))
sys.exit(R.finish())
