#!/usr/bin/env python3
"""bashbasicsbyvk_clasp_tool — the JSON side of the clasp operations (stdlib only; bash never builds or parses JSON).

  req     --mode find|apply --kinds a,b --rel PATH --root-id ID --recursive 0|1 --find=TEXT --rep=TEXT --regex 0|1 --icase 0|1 --word 0|1 --only id,id
          prints the `--params` value for `clasp run-function` (a JSON array holding ONE string: the request)
  parse   FILE OUTDIR     reads what clasp printed, finds the  BVKJSON:  result, writes  OUTDIR/stat (key=value)  OUTDIR/hits.tsv
          (id <TAB> path <TAB> kind <TAB> n <TAB> note)  OUTDIR/errors.tsv (path <TAB> why)  OUTDIR/skipped.tsv ;  exit 0 parsed, 1 none found
  creds   FILE            prints  project_id <TAB> project_number <TAB> client_id  of a Google OAuth client file (exit 1 if it is not one)
  project FILE ID         sets projectId in a .clasp.json
  email   FILE            prints the Google account e-mail found in a .clasprc.json (from its id_token), empty if none
  login   OUT MANIFEST... writes the manifest used to sign in: the UNION of the scopes of every operation's manifest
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
    print(json.dumps([json.dumps(req, ensure_ascii=False)], ensure_ascii=False))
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
        stat = {"ok": "0", "error": _clean(obj.get("error")), "api": _clean(obj.get("api")), "rel": _clean(obj.get("rel"))}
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


def cmd_creds(a):
    try:
        d = json.load(open(a.file, encoding="utf-8"))
        c = d.get("installed") or d.get("web") or {}
        cid = c["client_id"]
        pid = c.get("project_id", "")
        num = cid.split("-", 1)[0]
        if not (cid.endswith(".apps.googleusercontent.com") and num.isdigit() and pid and c.get("client_secret")):
            return 1
        print("%s\t%s\t%s" % (pid, num, cid))
        return 0
    except (OSError, ValueError, KeyError, AttributeError):
        return 1


def cmd_project(a):
    d = {}
    try:
        d = json.load(open(a.file, encoding="utf-8"))
    except (OSError, ValueError):
        pass
    d["projectId"] = a.id
    json.dump(d, open(a.file, "w", encoding="utf-8"), indent=2)
    return 0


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


def cmd_login(a):
    scopes = []
    for m in a.manifests:
        for s in json.load(open(m, encoding="utf-8")).get("oauthScopes", []):
            if s not in scopes:
                scopes.append(s)
    out = {"timeZone": "Etc/UTC", "runtimeVersion": "V8", "oauthScopes": sorted(scopes)}
    json.dump(out, open(a.out, "w", encoding="utf-8"), indent=2)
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
    c = sub.add_parser("creds")
    c.add_argument("file")
    c.set_defaults(fn=cmd_creds)
    j = sub.add_parser("project")
    j.add_argument("file")
    j.add_argument("id")
    j.set_defaults(fn=cmd_project)
    e = sub.add_parser("email")
    e.add_argument("file")
    e.set_defaults(fn=cmd_email)
    l = sub.add_parser("login")
    l.add_argument("out")
    l.add_argument("manifests", nargs="+")
    l.set_defaults(fn=cmd_login)
    a = p.parse_args()
    sys.exit(a.fn(a))


if __name__ == "__main__":
    main()
