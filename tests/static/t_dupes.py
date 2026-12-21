#!/usr/bin/env python3
"""t_dupes: design duplication and drift (AGENTS.md R25).  Reads code only; no allowlist, no baseline.
  clone:  two shell / python functions with the same body (>= 5 lines) once their own names and name prefixes are blanked.
  second: a job listed in lib/single_source.txt is written outside its owner file.
  stale:  the owner no longer matches its own row (the guard would be blind)."""
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "lib"))
from bvk import Report   # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
R = Report("dupes")
files = {}
for base, dirs, names in os.walk(os.path.join(ROOT, "script")):
    dirs[:] = [d for d in dirs if d != "__pycache__"]
    for n in names:
        if n.endswith(("_stubs.sh", ".map", ".list", ".txt", ".md", ".xlsx")):
            continue
        try:
            with open(os.path.join(base, n), encoding="utf-8") as fh:
                files[n] = fh.read()
        except (UnicodeDecodeError, OSError):
            pass

# ── clones
HEAD_SH = re.compile(r"^(\s*)([A-Za-z_]\w*)\(\)\s*\{\s*(#.*)?$")
HEAD_PY = re.compile(r"^(\s*)def (\w+)\(")
seen = {}
for name, text in sorted(files.items()):
    py = name.endswith(".py") or "python" in text.split("\n", 1)[0]
    lines = text.split("\n")
    for i, line in enumerate(lines):
        m = (HEAD_PY if py else HEAD_SH).match(line)
        if not m:
            continue
        ind, fname = len(m.group(1)), m.group(2)
        body = []
        for x in lines[i + 1:]:
            s = x.strip()
            depth = len(x) - len(x.lstrip())
            if s and ((py and depth <= ind) or (not py and s.startswith("}") and depth == ind)):
                break
            if s and not s.startswith("#"):
                body.append(re.sub(r"\s+#\s.*$", "", s))
        if len(body) < 5:
            continue
        R.check()
        key = "\n".join(body).replace(fname, "F")
        key = re.sub(r"\b_[a-z0-9]{1,4}_", "_P_", key)
        key = re.sub(r"\b_[A-Z0-9]{1,4}_", "_P_", key)
        first = seen.setdefault(key, (name, fname))
        if first != (name, fname):
            R.add("clone:%s:%s" % (name, fname), "same body as %s in %s: keep one, call it from both" % (first[1], first[0]))

# ── single source
with open(os.path.join(ROOT, "tests", "static", "lib", "single_source.txt"), encoding="utf-8") as fh:
    for row in fh:
        if not row.strip() or row.startswith("#"):
            continue
        rid, owner, pattern = [p.strip() for p in row.split("|", 2)]
        rx = re.compile(pattern)
        R.check()
        hits = [n for n, t in files.items() if rx.search(t)]
        if owner not in hits:
            R.add("stale:%s:%s" % (rid, owner), "the owner no longer matches its row: fix the row")
        for n in sorted(hits):
            if n != owner:
                R.add("second:%s:%s" % (rid, n), "this job lives in %s: call it" % owner)

sys.exit(R.finish(show=60))
