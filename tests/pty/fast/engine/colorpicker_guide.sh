#!/usr/bin/env bash
# The color picker guide stays true.   bash tests/pty/fast/engine/colorpicker_guide.sh
# script/agents_guide/client_facing/colorpicker.txt is the file a user's own agent reads to use the color picker, so it must not go stale:
#  (1) every example in it (between "--- example: NAME ---" and "--- end example ---") is accepted by the real argument reader (_cpk_door_args)
#  (2) the reader still refuses what the guide says it refuses, and normalises the colours the way the guide says
#  (3) every option of the shell door, every exit code, every name of the python door is in the guide
#  (4) every repository path the guide names exists
#  (5) llms.txt and llms-full.txt point agents at the guide
# When this fails you changed the color picker's door: update script/agents_guide/client_facing/colorpicker.txt in the same change (it follows rule 19 of AGENTS.md).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
GUIDE="$ROOT/script/agents_guide/client_facing/colorpicker.txt"
CP="$(find "$ROOT/script" -name bashbasicsbyvk_colorpick.sh | head -1)"
CM="$(find "$ROOT/script" -name bashbasicsbyvk_colormath.sh | head -1)"
DOOR="$(find "$ROOT/script" -name bashbasicsbyvk_colorpicker -type f | head -1)"
PYDOOR="$(find "$ROOT/script" -name bashbasicsbyvk_colorpicker.py | head -1)"
fail=0; ok() { echo "  ok   $*"; }; bad() { echo "  FAIL $*"; fail=1; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

[ -r "$GUIDE" ] && ok "the agent guide exists: script/agents_guide/client_facing/colorpicker.txt" || { bad "script/agents_guide/client_facing/colorpicker.txt is missing"; exit 1; }
[ -r "$CP" ] && [ -r "$CM" ] && [ -r "$DOOR" ] && [ -r "$PYDOOR" ] && ok "the picker files are found" || { bad "cannot find the picker files (colorpick.sh, colormath.sh, the shell door, the python door)"; exit 1; }
# shellcheck disable=SC1090
source "$CM"; source "$CP"

# (1) the examples: one argument line each, split like a shell would
python3 - "$GUIDE" "$T" <<'PYEOF'
import re, sys, pathlib, shlex
text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
out = pathlib.Path(sys.argv[2]); n = 0
for m in re.finditer(r"^--- example: ([A-Za-z0-9_]+) ---\n(.*?)^--- end example ---$", text, re.M | re.S):
    args = shlex.split(m.group(2))
    (out / f"ex_{m.group(1)}.args").write_bytes(b"".join(a.encode() + b"\0" for a in args)); n += 1
opens = len(re.findall(r"^--- example: ", text, re.M)); closes = len(re.findall(r"^--- end example ---$", text, re.M))
if not (opens == closes == n and n >= 5): print(f"BAD {opens} opens, {closes} closes, {n} found (at least 5 expected)"); sys.exit(1)
print(f"found {n}")
PYEOF
[ $? = 0 ] && ok "the examples are fenced and paired" || bad "the example fences are broken"
for f in "$T"/ex_*.args; do
  mapfile -d '' -t A < "$f"
  if _cpk_door_args "${A[@]}"; then ok "example is accepted: $(basename "$f" .args | sed 's/^ex_//')"; else bad "example is refused: $(basename "$f") : $_CPK_DOOR_ERR"; fi
done

# (2) what the guide says it refuses / does
_refuses() { _cpk_door_args "$@" && return 1; [ -n "$_CPK_DOOR_ERR" ]; }
_refuses -i zzz         && ok "a start colour that is not hex is refused (exit 64)"        || bad "-i zzz is accepted, the guide says it is refused"
_refuses -w 12345       && ok "a colour to read against that is not hex is refused"        || bad "-w 12345 is accepted, the guide says it is refused"
_refuses -r red -w fff  && ok "a role that is not bg or text is refused"                    || bad "-r red is accepted, the guide says it is refused"
_refuses -r text        && ok "-r without -w is refused"                                    || bad "-r without -w is accepted, the guide says it needs -w"
_refuses -n label       && ok "-n without -w is refused"                                    || bad "-n without -w is accepted, the guide says it needs -w"
_refuses --bogus        && ok "an unknown option is refused"                               || bad "an unknown option is accepted, the guide says it is refused"
_cpk_door_args -f demo && [ "${_CPK_DA[*]}" = "-t Pick a color for demo" ] && ok "-f alone titles the screen \"Pick a color for NAME\"" || bad "-f alone: title is '${_CPK_DA[*]}', the guide says \"Pick a color for NAME\""
_cpk_door_args -t "Chart" -f demo && [ "${_CPK_DA[1]}" = "Chart  (demo)" ] && ok "-t with -f titles the screen \"WHAT  (NAME)\"" || bad "-t with -f: title is '${_CPK_DA[1]:-}', the guide says \"WHAT  (NAME)\""
_cpk_door_args -i "#fff" -w 000 && [ "${_CPK_DA[*]}" = "-t Pick a color -i FFFFFF -w 000000" ] && ok "3-digit colours with or without # are accepted and made RRGGBB" || bad "colours are not normalised as the guide says: ${_CPK_DA[*]}"

# (3) the options, exit codes and python names are in the guide
python3 - "$CP" "$DOOR" "$PYDOOR" "$GUIDE" <<'PYEOF' || fail=1
import re, sys, pathlib
cp, door, pydoor, guide = (pathlib.Path(a).read_text(encoding="utf-8") for a in sys.argv[1:5])
g = guide.lower(); miss = []
m = re.search(r"^_cpk_door_args\(\) \{.*?^\}", cp, re.M | re.S)
if not m: print("  FAIL cannot find _cpk_door_args: this test needs updating"); sys.exit(1)
opts = sorted(set(re.findall(r"^\s+(-[a-z])\)", m.group(0), re.M)))
if not opts: print("  FAIL cannot find the options of the reader: this test needs updating"); sys.exit(1)
for opt in opts:
    if not re.search(r"(?<![a-z0-9_-])%s(?![a-z0-9_-])" % re.escape(opt), g): miss.append(f"the door takes {opt} but the guide never says it")
for code in sorted(set(re.findall(r"exit\s+(\d+)", door))):
    if not re.search(r"exit\s+%s\b" % code, g): miss.append(f"the shell door uses exit {code} but the guide never says it")
names = set(re.findall(r"^def ([a-z][A-Za-z0-9_]*)\(", pydoor, re.M)) | set(re.findall(r"^class ([A-Za-z][A-Za-z0-9_]*)", pydoor, re.M))
names = {n for n in names if not n.startswith("_")}
pick = re.search(r"^def pick\(([^)]*)\)", pydoor, re.M)
args = {a.split("=")[0].strip() for a in pick.group(1).split(",")} if pick else set()
for n in sorted(names | args | {"EOFError", "ValueError", "RuntimeError", "KeyboardInterrupt"}):
    if not re.search(r"(?<![A-Za-z0-9_])%s(?![A-Za-z0-9_])" % re.escape(n), guide): miss.append(f"the python door has '{n}' but the guide never says it")
for x in miss: print("  FAIL", x)
if not miss: print(f"  ok   all {len(opts)} options, the exit codes and the python names are in the guide")
sys.exit(1 if miss else 0)
PYEOF

# (4) the paths the guide names exist
python3 - "$ROOT" "$GUIDE" <<'PYEOF' || fail=1
import re, sys, pathlib
root = pathlib.Path(sys.argv[1]); text = pathlib.Path(sys.argv[2]).read_text(encoding="utf-8")
paths = sorted(set(re.findall(r"\b((?:script|tests)/[A-Za-z0-9_./-]*[A-Za-z0-9_/])", text)))
gone = [p for p in paths if not (root / p).exists()]
for p in gone: print("  FAIL the guide names a path that does not exist:", p)
if not gone: print(f"  ok   all {len(paths)} repository paths named in the guide exist")
sys.exit(1 if gone else 0)
PYEOF

# (5) llms.txt and llms-full.txt show agents the way
for f in llms.txt llms-full.txt; do
  grep -q "script/agents_guide/client_facing/colorpicker.txt" "$ROOT/$f" && ok "$f points to script/agents_guide/client_facing/colorpicker.txt" || bad "$f does not point to script/agents_guide/client_facing/colorpicker.txt"
  grep -qi "bashbasicsbyvk_colorpicker" "$ROOT/$f" && ok "$f names bashbasicsbyvk_colorpicker" || bad "$f never names bashbasicsbyvk_colorpicker"
done

[ "$fail" = 0 ] && echo "ALL OK" || echo "FAILED"
exit "$fail"
