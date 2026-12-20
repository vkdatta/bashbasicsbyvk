#!/usr/bin/env python3
"""bashbasicsbyvk_clasp_tool — the JSON side of the clasp operations (stdlib only; bash never builds or parses JSON).

  req     --mode find|apply --kinds a,b --rel PATH --root-id ID --recursive 0|1 --find=TEXT --rep=TEXT --regex 0|1 --icase 0|1 --word 0|1 --only id,id
          prints the request (one JSON object) the Apps Script web app takes
  call    --auth FILE --url URL --body FILE --out FILE
          POSTs the body to the web app with the access token made from clasp's own sign-in (FILE = its .clasprc.json); prints the HTTP status
          (exit 2 = no usable sign-in / token refused)
  parse   FILE OUTDIR     reads the answer, finds the  BVKJSON:  result, writes  OUTDIR/stat (key=value)  OUTDIR/hits.tsv
          (id <TAB> path <TAB> kind <TAB> n <TAB> note)  OUTDIR/errors.tsv (path <TAB> why)  OUTDIR/skipped.tsv ;  exit 0 parsed, 1 none found
  email   FILE            prints the Google account e-mail found in a .clasprc.json (from its id_token), empty if none
"""
import argparse
import json
import os
import sys

MARK = "BVKJSON:"


def _clean(v):
    return str(v if v is not None else "").replace("\t", " ").replace("\r", " ").replace("\n", " ")


def cmd_req(a):
    req = {
        "mode": a.mode, "kinds": [k for k in a.kinds.split(",") if k], "rel": a.rel, "rootId": a.root_id or "",
        "recursive": a.recursive == "1", "find": a.find, "rep": a.rep, "regex": a.regex == "1",
        "icase": a.icase == "1", "word": a.word == "1", "only": [i for i in a.only.split(",") if i],
    }
    print(json.dumps(req, ensure_ascii=False))
    return 0


def cmd_parse(a):
    os.makedirs(a.outdir, exist_ok=True)
    raw = open(a.file, "rb").read().decode("utf-8", "replace")
    i = raw.rfind(MARK)
    stat = {}
    hits, errors, skipped = [], [], []
    obj = None
    if i >= 0:
        try:
            obj, _ = json.JSONDecoder(strict=False).raw_decode(raw[i + len(MARK):])
        except ValueError:
            obj = None
    if not isinstance(obj, dict):
        stat = {"ok": "0", "error": "no result came back"}
    elif not obj.get("ok"):
        stat = {"ok": "0", "error": _clean(obj.get("error")), "api": _clean(obj.get("api")), "rel": _clean(obj.get("rel")),
                "part": _clean(obj.get("part")), "at": _clean(obj.get("at")),
                "children": _clean(" | ".join(obj.get("children") or []))}
    else:
        hits = obj.get("hits") or []
        errors = obj.get("errors") or []
        skipped = obj.get("skipped") or []
        by = {}
        for h in hits:
            by[h.get("kind", "?")] = by.get(h.get("kind", "?"), 0) + 1
        stat = {"ok": "1", "ms": obj.get("ms", 0), "scanned": obj.get("scanned", 0), "hits": len(hits),
                "occurrences": obj.get("occurrences", 0), "errors": obj.get("errorCount", len(errors)),
                "skipped": obj.get("skippedCount", len(skipped))}
        for k, v in by.items():
            stat["kind_" + k] = v
    with open(os.path.join(a.outdir, "stat"), "w", encoding="utf-8") as f:
        for k, v in stat.items():
            f.write("%s=%s\n" % (k, _clean(v)))
    with open(os.path.join(a.outdir, "hits.tsv"), "w", encoding="utf-8") as f:
        for h in hits:
            f.write("\t".join(_clean(h.get(k)) for k in ("id", "path", "kind", "n", "note")) + "\n")
    with open(os.path.join(a.outdir, "errors.tsv"), "w", encoding="utf-8") as f:
        for e in errors:
            f.write("%s\t%s\n" % (_clean(e.get("path")), _clean(e.get("error"))))
    with open(os.path.join(a.outdir, "skipped.tsv"), "w", encoding="utf-8") as f:
        for e in skipped:
            f.write("%s\t%s\n" % (_clean(e.get("path")), _clean(e.get("why"))))
    return 0 if obj is not None else 1








def _walk(o):
    if isinstance(o, dict):
        for k, v in o.items():
            if k == "id_token" and isinstance(v, str):
                yield v
            else:
                yield from _walk(v)
    elif isinstance(o, list):
        for v in o:
            yield from _walk(v)


def cmd_email(a):
    import base64
    try:
        d = json.load(open(a.file, encoding="utf-8"))
    except (OSError, ValueError):
        return 1
    for t in _walk(d):
        try:
            body = t.split(".")[1]
            body += "=" * (-len(body) % 4)
            mail = json.loads(base64.urlsafe_b64decode(body)).get("email", "")
        except (IndexError, ValueError):
            continue
        if mail:
            print(mail)
            return 0
    return 1





def _find_token_dict(o):
    if isinstance(o, dict):
        if o.get("refresh_token"):
            return o
        for v in o.values():
            r = _find_token_dict(v)
            if r:
                return r
    elif isinstance(o, list):
        for v in o:
            r = _find_token_dict(v)
            if r:
                return r
    return None


def _access_token(path):
    import urllib.parse
    import urllib.request
    d = json.load(open(path, encoding="utf-8"))
    t = _find_token_dict(d)
    if not t:
        raise ValueError("no refresh token")
    cs = d.get("oauth2ClientSettings", {}) if isinstance(d, dict) else {}
    cid = t.get("client_id") or cs.get("clientId")
    sec = t.get("client_secret") or cs.get("clientSecret")
    data = urllib.parse.urlencode({"grant_type": "refresh_token", "refresh_token": t["refresh_token"],
                                   "client_id": cid, "client_secret": sec}).encode()
    with urllib.request.urlopen(urllib.request.Request("https://oauth2.googleapis.com/token", data=data), timeout=60) as r:
        return json.load(r)["access_token"]


def cmd_call(a):
    import urllib.error
    import urllib.request
    try:
        tok = _access_token(a.auth)
    except (OSError, ValueError, KeyError, urllib.error.URLError) as e:
        sys.stderr.write("token: %s\n" % e)
        return 2
    req = urllib.request.Request(a.url, data=open(a.body, "rb").read(),
                                 headers={"Authorization": "Bearer " + tok, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=400) as r:
            code, data = r.status, r.read()
    except urllib.error.HTTPError as e:
        code, data = e.code, e.read()
    except urllib.error.URLError as e:
        sys.stderr.write("network: %s\n" % e)
        return 3
    open(a.out, "wb").write(data)
    print(code)
    return 0


def main():
    p = argparse.ArgumentParser(prog="bashbasicsbyvk_clasp_tool")
    sub = p.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("req")
    r.add_argument("--mode", required=True)
    r.add_argument("--kinds", default="")
    r.add_argument("--rel", default="")
    r.add_argument("--root-id", default="")
    r.add_argument("--recursive", default="0")
    r.add_argument("--find", required=True)
    r.add_argument("--rep", default="")
    r.add_argument("--regex", default="0")
    r.add_argument("--icase", default="0")
    r.add_argument("--word", default="0")
    r.add_argument("--only", default="")
    r.set_defaults(fn=cmd_req)
    q = sub.add_parser("parse")
    q.add_argument("file")
    q.add_argument("outdir")
    q.set_defaults(fn=cmd_parse)
    k = sub.add_parser("call")
    k.add_argument("--auth", required=True)
    k.add_argument("--url", required=True)
    k.add_argument("--body", required=True)
    k.add_argument("--out", required=True)
    k.set_defaults(fn=cmd_call)
    e = sub.add_parser("email")
    e.add_argument("file")
    e.set_defaults(fn=cmd_email)
    a = p.parse_args()
    sys.exit(a.fn(a))


if __name__ == "__main__":
    main()
