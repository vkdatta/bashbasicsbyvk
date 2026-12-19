/**
 * bashbasicsbyvk — clasp operation "findreplace": find / replace text inside the FILES of one Google Drive folder.
 * Runs as the Google account that is signed in to clasp for the open Drive profile (never as anybody else).
 *
 * Entry point  bvk_findreplace(requestJson)  →  the string  "BVKJSON:" + JSON  (the shell parses it, never reads it raw).
 *   request  { mode: "find"|"apply", kinds: ["gdoc","gsheet","gslides","gform","txt","other"], rel: "Folder/Sub" (from the Drive root),
 *              rootId: "" (a remote whose root is not My Drive), recursive, find, rep, regex, icase, word, only: [fileId...] }
 *   result   { ok, ms, scanned, hits: [{id, path, kind, n, note}], errors: [{path, error}], skipped: [...] }
 *
 * Speed: ONE listing per folder level (levels run in parallel), then every file is read / written through
 * UrlFetchApp.fetchAll — many files at once, no per-file service start-up.  Only Google Forms (no REST find & replace)
 * goes through FormApp one by one.
 * Safety: a pattern that Google's own replace cannot express exactly (regex / whole word in Docs and Slides) is turned into
 * the literal matches and applied only when the literal text occurs nowhere else; otherwise the file is skipped and reported.
 */
var BVK_FOLDER = 'application/vnd.google-apps.folder';
var BVK_NATIVE = {
  'application/vnd.google-apps.document': 'gdoc',
  'application/vnd.google-apps.spreadsheet': 'gsheet',
  'application/vnd.google-apps.presentation': 'gslides',
  'application/vnd.google-apps.form': 'gform'
};
var BVK_TEXT_MIMES = ['application/json', 'application/xml', 'application/javascript', 'application/x-sh', 'application/x-yaml',
  'application/x-httpd-php', 'application/sql', 'application/x-javascript', 'application/x-python-code'];
var BVK_MAX_TEXT = 10 * 1024 * 1024;   // bigger text files are skipped (reported)
var BVK_CHUNK = 60;                    // requests per fetchAll round
var BVK_DRIVE = 'https://www.googleapis.com/drive/v3/files';

function bvk_findreplace(requestJson) {
  var out;
  try {
    out = bvkRun_(JSON.parse(requestJson));
  } catch (e) {
    var m = String((e && e.message) || e);
    out = m.indexOf('api_disabled:') === 0 ? { ok: false, error: 'api_disabled', api: m.slice(13) } : { ok: false, error: m };
  }
  return 'BVKJSON:' + JSON.stringify(out);
}

function bvkRun_(r) {
  var t0 = Date.now();
  if (!r.find) { return { ok: false, error: 'empty find text' }; }
  var folder = bvkResolve_(r.rel || '', r.rootId || 'root');
  if (!folder) { return { ok: false, error: 'folder_not_found', rel: r.rel }; }
  var skipped = [], errors = [];
  var files = bvkList_(folder, !!r.recursive, r.kinds || [], skipped);
  if (r.only && r.only.length) {
    var want = {}; r.only.forEach(function (i) { want[i] = 1; });
    files = files.filter(function (f) { return want[f.id]; });
  }
  var rule = bvkRule_(r);
  var by = { gdoc: [], gsheet: [], gslides: [], gform: [], txt: [], other: [] };
  files.forEach(function (f) { by[f.kind].push(f); });
  var hits = [];
  var apply = r.mode === 'apply';
  var ctx = { r: r, rule: rule, apply: apply, hits: hits, errors: errors, skipped: skipped };
  bvkText_(by.txt.concat(by.other), ctx);
  bvkDocsLike_(by.gdoc, ctx, 'https://docs.googleapis.com/v1/documents/');
  bvkDocsLike_(by.gslides, ctx, 'https://slides.googleapis.com/v1/presentations/');
  bvkSheets_(by.gsheet, ctx);
  bvkForms_(by.gform, ctx);
  var occ = 0; hits.forEach(function (h) { occ += h.n; });
  hits.sort(function (a, b) { return a.path < b.path ? -1 : a.path > b.path ? 1 : 0; });
  return { ok: true, mode: r.mode, ms: Date.now() - t0, scanned: files.length, occurrences: occ,
           hits: hits, errors: errors.slice(0, 50), errorCount: errors.length, skipped: skipped.slice(0, 50), skippedCount: skipped.length };
}

// ── pattern ────────────────────────────────────────────────────────────────────────────────────────────────────────
function bvkEsc_(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); }
function bvkRule_(r) {
  var src = r.regex ? r.find : bvkEsc_(r.find);
  if (r.word) { src = '(?<![\\w])(?:' + src + ')(?![\\w])'; }
  return { rx: new RegExp(src, (r.icase ? 'gi' : 'g') + 'm'), regex: !!r.regex, word: !!r.word, icase: !!r.icase, rep: r.rep || '', find: r.find };
}
function bvkCount_(text, rule) { var m = text.match(rule.rx); return m ? m.length : 0; }
function bvkReplace_(text, rule) {
  return rule.regex ? text.replace(rule.rx, rule.rep) : text.replace(rule.rx, function () { return rule.rep; });
}
function bvkSnippet_(text, rule, prefix) {
  rule.rx.lastIndex = 0;
  var m = rule.rx.exec(text);
  rule.rx.lastIndex = 0;
  if (!m) { return ''; }
  var line = text.slice(0, m.index).split('\n').length;
  var s = text.lastIndexOf('\n', m.index) + 1, e = text.indexOf('\n', m.index);
  var t = text.slice(s, e < 0 ? text.length : e).replace(/\s+/g, ' ').trim();
  return (prefix || 'L') + line + ': ' + (t.length > 120 ? t.slice(0, 120) + '…' : t);
}

// ── Drive: folder lookup and listing ───────────────────────────────────────────────────────────────────────────────
function bvkHeaders_() { return { Authorization: 'Bearer ' + ScriptApp.getOAuthToken() }; }
function bvkFetch_(reqs) {
  var out = [];
  for (var i = 0; i < reqs.length; i += BVK_CHUNK) {
    var part = reqs.slice(i, i + BVK_CHUNK).map(function (q) {
      q.muteHttpExceptions = true; q.headers = q.headers || {};
      q.headers.Authorization = 'Bearer ' + ScriptApp.getOAuthToken();
      return q;
    });
    var res = UrlFetchApp.fetchAll(part);
    res.forEach(function (x) {
      if (x.getResponseCode() === 403) {
        var t = x.getContentText();
        if (t.indexOf('SERVICE_DISABLED') >= 0 || t.indexOf('has not been used in project') >= 0) {
          var m = t.match(/([a-z]+\.googleapis\.com)/);
          throw new Error('api_disabled:' + (m ? m[1] : 'unknown'));
        }
      }
      out.push(x);
    });
  }
  return out;
}
function bvkJson_(resp) { try { return JSON.parse(resp.getContentText()); } catch (e) { return null; } }
function bvkQ_(s) { return "'" + String(s).replace(/\\/g, '\\\\').replace(/'/g, "\\'") + "'"; }
function bvkQuery_(url, q, fields, token) {
  return url + '?q=' + encodeURIComponent(q) + '&fields=' + encodeURIComponent(fields) + '&pageSize=1000' +
    '&supportsAllDrives=true&includeItemsFromAllDrives=true' + (token ? '&pageToken=' + encodeURIComponent(token) : '');
}

function bvkResolve_(rel, startId) {
  var id = startId, parts = rel.split('/').filter(function (p) { return p; });
  for (var i = 0; i < parts.length; i++) {
    var q = bvkQ_(id === 'root' ? 'root' : id) + ' in parents and trashed=false and mimeType=' + bvkQ_(BVK_FOLDER) + ' and name=' + bvkQ_(parts[i]);
    var d = bvkJson_(bvkFetch_([{ url: bvkQuery_(BVK_DRIVE, q, 'files(id,name)') }])[0]);
    if (!d || !d.files || !d.files.length) { return null; }
    id = d.files[0].id;
  }
  if (id === 'root') { id = DriveApp.getRootFolder().getId(); }
  return { id: id, path: parts.join('/') };
}

function bvkKindOf_(f) {
  if (BVK_NATIVE[f.mimeType]) { return BVK_NATIVE[f.mimeType]; }
  return /\.txt$/i.test(f.name) ? 'txt' : 'other';
}
function bvkIsTextish_(m) { return m.indexOf('text/') === 0 || BVK_TEXT_MIMES.indexOf(m) >= 0; }

function bvkList_(root, recursive, kinds, skipped) {
  var want = {}; kinds.forEach(function (k) { want[k] = 1; });
  var mimes = [];
  Object.keys(BVK_NATIVE).forEach(function (m) { if (want[BVK_NATIVE[m]]) { mimes.push('mimeType=' + bvkQ_(m)); } });
  if (want.txt || want.other) { mimes.push("mimeType contains 'text/'"); BVK_TEXT_MIMES.forEach(function (m) { mimes.push('mimeType=' + bvkQ_(m)); }); }
  if (!mimes.length) { return []; }
  var typeQ = '(' + (recursive ? 'mimeType=' + bvkQ_(BVK_FOLDER) + ' or ' : '') + mimes.join(' or ') + ')';
  var level = [{ id: root.id, path: root.path }], out = [];
  while (level.length) {
    var pending = level.map(function (f) { return { f: f, token: '' }; }), next = [];
    while (pending.length) {
      var resp = bvkFetch_(pending.map(function (p) {
        return { url: bvkQuery_(BVK_DRIVE, bvkQ_(p.f.id) + ' in parents and trashed=false and ' + typeQ, 'nextPageToken,files(id,name,mimeType,size)', p.token) };
      }));
      var again = [];
      resp.forEach(function (x, i) {
        var d = bvkJson_(x) || {}, f = pending[i].f;
        (d.files || []).forEach(function (it) {
          var p = f.path ? f.path + '/' + it.name : it.name;
          if (it.mimeType === BVK_FOLDER) { if (recursive) { next.push({ id: it.id, path: p }); } return; }
          var k = bvkKindOf_(it);
          if (!want[k]) { return; }
          if ((k === 'txt' || k === 'other') && !bvkIsTextish_(it.mimeType)) { return; }
          if ((k === 'txt' || k === 'other') && Number(it.size || 0) > BVK_MAX_TEXT) { skipped.push({ path: p, why: 'larger than 10 MB' }); return; }
          out.push({ id: it.id, name: it.name, path: k.length && BVK_NATIVE[it.mimeType] ? p + '.' + k : p, mime: it.mimeType, kind: k });
        });
        if (d.nextPageToken) { again.push({ f: f, token: d.nextPageToken }); }
      });
      pending = again;
    }
    level = next;
  }
  return out;
}

// ── .txt and every other text file: download, change, upload (all files in parallel) ──────────────────────────────
function bvkText_(files, ctx) {
  if (!files.length) { return; }
  var texts = bvkFetch_(files.map(function (f) { return { url: BVK_DRIVE + '/' + f.id + '?alt=media&supportsAllDrives=true' }; }));
  var puts = [], meta = [];
  files.forEach(function (f, i) {
    if (texts[i].getResponseCode() !== 200) { ctx.errors.push({ path: f.path, error: 'read ' + texts[i].getResponseCode() }); return; }
    var text = texts[i].getContentText('UTF-8'), n = bvkCount_(text, ctx.rule);
    if (!n) { return; }
    if (!ctx.apply) { ctx.hits.push({ id: f.id, path: f.path, kind: f.kind, n: n, note: bvkSnippet_(text, ctx.rule, 'L') }); return; }
    puts.push({ url: 'https://www.googleapis.com/upload/drive/v3/files/' + f.id + '?uploadType=media&supportsAllDrives=true',
                method: 'patch', contentType: f.mime, payload: Utilities.newBlob(bvkReplace_(text, ctx.rule), f.mime).getBytes() });
    meta.push({ f: f, n: n });
  });
  if (!puts.length) { return; }
  bvkFetch_(puts).forEach(function (x, i) {
    var m = meta[i];
    if (x.getResponseCode() === 200) { ctx.hits.push({ id: m.f.id, path: m.f.path, kind: m.f.kind, n: m.n, note: 'replaced' }); }
    else { ctx.errors.push({ path: m.f.path, error: 'write ' + x.getResponseCode() }); }
  });
}

// ── Google Docs and Slides: replaceAllText, in parallel ───────────────────────────────────────────────────────────
function bvkDocsLike_(files, ctx, api) {
  if (!files.length) { return; }
  var direct = !ctx.rule.regex && !ctx.rule.word;
  if (ctx.apply && direct) { return bvkDocsApply_(files, ctx, api, files.map(function () { return [{ text: ctx.rule.find, rep: ctx.rule.rep }]; }), null); }
  var texts = bvkFetch_(files.map(function (f) { return { url: BVK_DRIVE + '/' + f.id + '/export?mimeType=text%2Fplain' }; }));
  var jobs = [], jf = [], counts = [];
  files.forEach(function (f, i) {
    if (texts[i].getResponseCode() !== 200) { ctx.errors.push({ path: f.path, error: 'read ' + texts[i].getResponseCode() }); return; }
    var text = texts[i].getContentText('UTF-8').replace(/^\uFEFF/, ''), n = bvkCount_(text, ctx.rule);
    if (!n) { return; }
    if (!ctx.apply) { ctx.hits.push({ id: f.id, path: f.path, kind: f.kind, n: n, note: bvkSnippet_(text, ctx.rule, 'L') }); return; }
    var distinct = {}, ok = true;
    text.replace(ctx.rule.rx, function (m) { distinct[m] = 1; return m; });
    var list = Object.keys(distinct).map(function (m) {
      var lit = ctx.rule.icase ? new RegExp(bvkEsc_(m), 'gi') : new RegExp(bvkEsc_(m), 'g');
      var inAll = (text.match(lit) || []).length, inMatch = 0;
      text.replace(ctx.rule.rx, function (x) { if (x === m) { inMatch++; } return x; });
      if (inAll !== inMatch) { ok = false; }
      return { text: m, rep: ctx.rule.regex ? m.replace(new RegExp(ctx.rule.rx.source, ctx.rule.icase ? 'i' : ''), ctx.rule.rep) : ctx.rule.rep };
    });
    if (!ok) { ctx.skipped.push({ path: f.path, why: 'the matched text also occurs outside the pattern: use plain text mode' }); return; }
    jobs.push(list); jf.push(f); counts.push(n);
  });
  if (jobs.length) { bvkDocsApply_(jf, ctx, api, jobs, counts); }
}
function bvkDocsApply_(files, ctx, api, jobs, counts) {
  var res = bvkFetch_(files.map(function (f, i) {
    return { url: api + f.id + ':batchUpdate', method: 'post', contentType: 'application/json',
             payload: JSON.stringify({ requests: jobs[i].map(function (j) {
               return { replaceAllText: { containsText: { text: j.text, matchCase: !ctx.rule.icase }, replaceText: j.rep } };
             }) }) };
  }));
  res.forEach(function (x, i) {
    var f = files[i];
    if (x.getResponseCode() !== 200) { ctx.errors.push({ path: f.path, error: 'replace ' + x.getResponseCode() }); return; }
    var n = 0, d = bvkJson_(x) || {};
    (d.replies || []).forEach(function (rp) { n += (rp.replaceAllText && rp.replaceAllText.occurrencesChanged) || 0; });
    if (n > 0) { ctx.hits.push({ id: f.id, path: f.path, kind: f.kind, n: n, note: 'replaced' }); }
  });
}

// ── Google Sheets: Sheets API (find in values, findReplace over all sheets) ───────────────────────────────────────
function bvkSheets_(files, ctx) {
  if (!files.length) { return; }
  if (ctx.apply) {
    var src = ctx.rule.regex ? ctx.r.find : bvkEsc_(ctx.r.find);
    if (ctx.rule.word) { src = '\\b(?:' + src + ')\\b'; }
    var res = bvkFetch_(files.map(function (f) {
      return { url: 'https://sheets.googleapis.com/v4/spreadsheets/' + f.id + ':batchUpdate', method: 'post', contentType: 'application/json',
               payload: JSON.stringify({ requests: [{ findReplace: { find: ctx.rule.regex || ctx.rule.word ? src : ctx.r.find, replacement: ctx.rule.rep,
                 matchCase: !ctx.rule.icase, matchEntireCell: false, searchByRegex: ctx.rule.regex || ctx.rule.word, includeFormulas: false, allSheets: true } }] }) };
    }));
    res.forEach(function (x, i) {
      var f = files[i];
      if (x.getResponseCode() !== 200) { ctx.errors.push({ path: f.path, error: 'replace ' + x.getResponseCode() }); return; }
      var d = bvkJson_(x) || {}, fr = d.replies && d.replies[0] && d.replies[0].findReplace, n = (fr && fr.occurrencesChanged) || 0;
      if (n > 0) { ctx.hits.push({ id: f.id, path: f.path, kind: f.kind, n: n, note: 'replaced' }); }
    });
    return;
  }
  var heads = bvkFetch_(files.map(function (f) { return { url: 'https://sheets.googleapis.com/v4/spreadsheets/' + f.id + '?fields=sheets.properties.title' }; }));
  var reqs = [], rf = [];
  files.forEach(function (f, i) {
    var d = bvkJson_(heads[i]);
    if (heads[i].getResponseCode() !== 200 || !d) { ctx.errors.push({ path: f.path, error: 'read ' + heads[i].getResponseCode() }); return; }
    var q = (d.sheets || []).map(function (s) { return 'ranges=' + encodeURIComponent("'" + s.properties.title.replace(/'/g, "''") + "'"); }).join('&');
    if (!q) { return; }
    reqs.push({ url: 'https://sheets.googleapis.com/v4/spreadsheets/' + f.id + '/values:batchGet?' + q }); rf.push(f);
  });
  bvkFetch_(reqs).forEach(function (x, i) {
    var f = rf[i], d = bvkJson_(x);
    if (x.getResponseCode() !== 200 || !d) { ctx.errors.push({ path: f.path, error: 'read ' + x.getResponseCode() }); return; }
    var n = 0, first = '';
    (d.valueRanges || []).forEach(function (vr) {
      var sheet = String(vr.range || '').split('!')[0].replace(/^'|'$/g, '');
      (vr.values || []).forEach(function (row, ri) {
        row.forEach(function (cell, ci) {
          var c = bvkCount_(String(cell), ctx.rule);
          if (c) { n += c; if (!first) { first = sheet + ' R' + (ri + 1) + 'C' + (ci + 1) + ': ' + String(cell).replace(/\s+/g, ' ').slice(0, 100); } }
        });
      });
    });
    if (n) { ctx.hits.push({ id: f.id, path: f.path, kind: f.kind, n: n, note: first }); }
  });
}

// ── Google Forms: no REST find & replace, so FormApp (titles, descriptions, help texts, choices) ──────────────────
function bvkForms_(files, ctx) {
  files.forEach(function (f) {
    try {
      var form = FormApp.openById(f.id), n = 0, first = '';
      var bump = function (label, text, set) {
        var c = bvkCount_(text || '', ctx.rule);
        if (!c) { return; }
        n += c; if (!first) { first = label + ': ' + String(text).replace(/\s+/g, ' ').slice(0, 100); }
        if (ctx.apply) { set(bvkReplace_(text, ctx.rule)); }
      };
      bump('form title', form.getTitle(), function (v) { form.setTitle(v); });
      bump('description', form.getDescription(), function (v) { form.setDescription(v); });
      form.getItems().forEach(function (it, k) {
        bump('item ' + (k + 1) + ' title', it.getTitle(), function (v) { it.setTitle(v); });
        bump('item ' + (k + 1) + ' help', it.getHelpText(), function (v) { it.setHelpText(v); });
        var t = it.getType(), item = null;
        if (t === FormApp.ItemType.MULTIPLE_CHOICE) { item = it.asMultipleChoiceItem(); }
        else if (t === FormApp.ItemType.CHECKBOX) { item = it.asCheckboxItem(); }
        else if (t === FormApp.ItemType.LIST) { item = it.asListItem(); }
        if (!item) { return; }
        var ch = item.getChoices(), changed = false;
        var nc = ch.map(function (c) {
          var v = c.getValue(), cnt = bvkCount_(v, ctx.rule);
          if (!cnt) { return c; }
          n += cnt; if (!first) { first = 'item ' + (k + 1) + ' choice: ' + v.slice(0, 100); }
          if (!ctx.apply) { return c; }
          changed = true;
          var nv = bvkReplace_(v, ctx.rule), go = null;
          try { go = c.getGotoPage(); } catch (e) { go = null; }
          return go ? item.createChoice(nv, go) : (t === FormApp.ItemType.LIST ? item.createChoice(nv) : item.createChoice(nv, c.isCorrectAnswer()));
        });
        if (changed) { item.setChoices(nc); }
      });
      if (n) { ctx.hits.push({ id: f.id, path: f.path, kind: f.kind, n: n, note: ctx.apply ? 'replaced' : first }); }
    } catch (e) {
      ctx.errors.push({ path: f.path, error: String((e && e.message) || e).slice(0, 120) });
    }
  });
}
