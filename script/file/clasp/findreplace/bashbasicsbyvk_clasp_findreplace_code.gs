/**
 * bashbasicsbyvk — clasp operation "findreplace": find / replace text inside the FILES of one Google Drive folder.
 * A web app that runs as the account that deployed it (executeAs USER_DEPLOYING, access MYSELF): only that account can call it,
 * with its own access token.  Only Google's built-in services are used (DriveApp, DocumentApp, SpreadsheetApp, SlidesApp, FormApp):
 * they need no Cloud project and no API switched on.
 *
 * doPost(request) → "BVKJSON:" + JSON   (the shell parses it, never reads it raw);  doGet → "ready" (opening the URL once authorizes the script)
 *   request  { mode: "find"|"apply", kinds: ["gdoc","gsheet","gslides","gform","txt","other"], rel: "Folder/Sub" (from the Drive root),
 *              rootId: "" (a remote whose root is not My Drive), recursive, find, rep, regex, icase, word, only: [fileId...] }
 *   result   { ok, ms, partial, scanned, occurrences, hits: [{id, path, kind, n, note}], errors: [{path, error}], skipped: [{path, why}] }
 * Regex dialect: JavaScript for counting and for text files; Google's (RE2) for Docs and Sheets replacing.  A run stops cleanly after
 * 5 minutes (Google's limit is 6) and says partial:true.
 */
var BVK_NATIVE = {
  'application/vnd.google-apps.document': 'gdoc',
  'application/vnd.google-apps.spreadsheet': 'gsheet',
  'application/vnd.google-apps.presentation': 'gslides',
  'application/vnd.google-apps.form': 'gform'
};
var BVK_TEXT_MIMES = ['application/json', 'application/xml', 'application/javascript', 'application/x-sh', 'application/x-yaml',
  'application/x-httpd-php', 'application/sql', 'application/x-javascript', 'application/x-python-code'];
var BVK_SHORTCUT = 'application/vnd.google-apps.shortcut';
var BVK_FOLDER = 'application/vnd.google-apps.folder';
var BVK_MAX_TEXT = 10 * 1024 * 1024;   // bigger text files are skipped (reported)
var BVK_BUDGET_MS = 300000;

function doGet() { return ContentService.createTextOutput('bashbasicsbyvk findreplace ready'); }
function doPost(e) { return ContentService.createTextOutput(bvk_findreplace(e && e.postData ? e.postData.contents : '{}')); }

function bvk_findreplace(requestJson) {
  var out;
  try { out = bvkRun_(JSON.parse(requestJson)); }
  catch (e) { out = { ok: false, error: String((e && e.message) || e) }; }
  return 'BVKJSON:' + JSON.stringify(out);
}

function bvkRun_(r) {
  var t0 = Date.now();
  if (!r.find) { return { ok: false, error: 'empty find text' }; }
  var rule = bvkRule_(r);
  var folder = bvkResolve_(r.rel || '', r.rootId || '');
  if (folder.fail) { return { ok: false, error: 'folder_not_found', rel: r.rel, part: folder.part, at: folder.at, children: folder.children }; }
  var skipped = [], errors = [], hits = [];
  var files = bvkList_(folder, !!r.recursive, r.kinds || [], skipped);
  if (r.only && r.only.length) {
    var want = {}; r.only.forEach(function (i) { want[i] = 1; });
    files = files.filter(function (f) { return want[f.id]; });
  }
  var ctx = { r: r, rule: rule, apply: r.mode === 'apply', hits: hits, errors: errors, skipped: skipped };
  var partial = false, done = 0;
  for (var i = 0; i < files.length; i++) {
    if (Date.now() - t0 > BVK_BUDGET_MS) { partial = true; break; }
    var f = files[i];
    try {
      if (f.kind === 'txt' || f.kind === 'other') { bvkTextFile_(f, ctx); }
      else if (f.kind === 'gdoc') { bvkDoc_(f, ctx); }
      else if (f.kind === 'gsheet') { bvkSheet_(f, ctx); }
      else if (f.kind === 'gslides') { bvkSlides_(f, ctx); }
      else if (f.kind === 'gform') { bvkForm_(f, ctx); }
    } catch (e) { errors.push({ path: f.path, error: String((e && e.message) || e).slice(0, 120) }); }
    done++;
  }
  var occ = 0; hits.forEach(function (h) { occ += h.n; });
  hits.sort(function (a, b) { return a.path < b.path ? -1 : a.path > b.path ? 1 : 0; });
  return { ok: true, mode: r.mode, ms: Date.now() - t0, partial: partial, scanned: done, occurrences: occ, hits: hits,
           errors: errors.slice(0, 50), errorCount: errors.length, skipped: skipped.slice(0, 50), skippedCount: skipped.length };
}

// ── pattern ────────────────────────────────────────────────────────────────────────────────────────────────────────
function bvkEsc_(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); }
function bvkRule_(r) {
  var src = r.regex ? r.find : bvkEsc_(r.find);
  var wsrc = r.word ? '(?<![\\w])(?:' + src + ')(?![\\w])' : src;
  var re2 = (r.icase ? '(?i)' : '') + (r.word ? '\\b(?:' + src + ')\\b' : src);
  return { rx: new RegExp(wsrc, (r.icase ? 'gi' : 'g') + 'm'), regex: !!r.regex, word: !!r.word, icase: !!r.icase, rep: r.rep || '',
           find: r.find, re2: re2, re2rep: r.regex ? (r.rep || '') : (r.rep || '').replace(/[\\$]/g, '\\$&') };
}
function bvkCount_(text, rule) { var m = String(text).match(rule.rx); return m ? m.length : 0; }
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
// the distinct matched strings with their replacements; ok=false when a matched string also occurs outside the pattern
function bvkLiterals_(text, rule) {
  var seen = {}, ok = true;
  text.replace(rule.rx, function (m) { seen[m] = 1; return m; });
  var list = Object.keys(seen).map(function (m) {
    var all = (text.match(new RegExp(bvkEsc_(m), rule.icase ? 'gi' : 'g')) || []).length, inM = 0;
    text.replace(rule.rx, function (x) { if (x === m) { inM++; } return x; });
    if (all !== inM) { ok = false; }
    return { text: m, rep: rule.regex ? m.replace(new RegExp(rule.rx.source, rule.icase ? 'i' : ''), rule.rep) : rule.rep };
  });
  return { list: list, ok: ok };
}

// ── Drive: folder lookup and listing (built-in DriveApp) ──────────────────────────────────────────────────────────
// a shortcut is a small file that points at a folder or a file; rclone (so the mirror) shows it as the thing it points at
function bvkShortcutTarget_(f) {
  try { return { id: f.getTargetId(), mime: f.getTargetMimeType() }; } catch (e) { return null; }
}
function bvkSubFolder_(f, name) {      // a real folder of that name, else a shortcut of that name that points at a folder
  var it = f.getFoldersByName(name);
  if (it.hasNext()) { return it.next(); }
  var sc = f.getFilesByType(BVK_SHORTCUT);
  while (sc.hasNext()) {
    var s = sc.next();
    if (s.getName() !== name) { continue; }
    var t = bvkShortcutTarget_(s);
    if (t && t.mime === BVK_FOLDER) { return DriveApp.getFolderById(t.id); }
  }
  return null;
}
function bvkResolve_(rel, rootId) {
  var f = rootId && rootId !== 'root' ? DriveApp.getFolderById(rootId) : DriveApp.getRootFolder();
  var parts = rel.split('/').filter(function (p) { return p; }), at = '';
  for (var i = 0; i < parts.length; i++) {
    var next = bvkSubFolder_(f, parts[i]);
    if (!next) {      // say how far the path got and what IS there: a wrong name, or another Google account, shows at once
      var kids = [], all = f.getFolders(), sc = f.getFilesByType(BVK_SHORTCUT);
      while (all.hasNext() && kids.length < 25) { kids.push(all.next().getName()); }
      while (sc.hasNext() && kids.length < 25) { var q = sc.next(), t = bvkShortcutTarget_(q); if (t && t.mime === BVK_FOLDER) { kids.push(q.getName() + ' (shortcut)'); } }
      return { fail: true, part: parts[i], at: at, children: kids };
    }
    f = next; at = at ? at + '/' + parts[i] : parts[i];
  }
  return { obj: f, path: parts.join('/') };
}
function bvkKindOf_(mime, name) {
  if (BVK_NATIVE[mime]) { return BVK_NATIVE[mime]; }
  if (mime.indexOf('text/') === 0 || BVK_TEXT_MIMES.indexOf(mime) >= 0) { return /\.txt$/i.test(name) ? 'txt' : 'other'; }
  return '';
}
function bvkList_(root, recursive, kinds, skipped) {
  var want = {}; kinds.forEach(function (k) { want[k] = 1; });
  var out = [], seen = {}, stack = [{ f: root.obj, path: root.path }];
  seen[root.obj.getId()] = 1;
  while (stack.length) {
    var cur = stack.pop(), it = cur.f.getFiles();
    while (it.hasNext()) {
      var f = it.next(), name = f.getName(), mime = f.getMimeType(), p = cur.path ? cur.path + '/' + name : name;
      if (mime === BVK_SHORTCUT) {             // shown as what it points at, under the shortcut's own name
        var t = bvkShortcutTarget_(f);
        if (!t) { continue; }
        if (t.mime === BVK_FOLDER) {
          if (recursive && !seen[t.id]) { seen[t.id] = 1; try { stack.push({ f: DriveApp.getFolderById(t.id), path: p }); } catch (e) { skipped.push({ path: p, why: 'shortcut target not readable' }); } }
          continue;
        }
        try { f = DriveApp.getFileById(t.id); } catch (e) { skipped.push({ path: p, why: 'shortcut target not readable' }); continue; }
        mime = t.mime;
      }
      var k = bvkKindOf_(mime, name);
      if (!k || !want[k]) { continue; }
      if ((k === 'txt' || k === 'other') && f.getSize() > BVK_MAX_TEXT) { skipped.push({ path: p, why: 'larger than 10 MB' }); continue; }
      out.push({ id: f.getId(), file: f, path: BVK_NATIVE[mime] ? p + '.' + k : p, kind: k });
    }
    if (recursive) {
      var sub = cur.f.getFolders();
      while (sub.hasNext()) {
        var d = sub.next();
        if (seen[d.getId()]) { continue; }
        seen[d.getId()] = 1;
        stack.push({ f: d, path: cur.path ? cur.path + '/' + d.getName() : d.getName() });
      }
    }
  }
  return out;
}
function bvkHit_(ctx, f, n, note) { ctx.hits.push({ id: f.id, path: f.path, kind: f.kind, n: n, note: ctx.apply ? 'replaced' : note }); }

// ── .txt and every other text file ────────────────────────────────────────────────────────────────────────────────
function bvkTextFile_(f, ctx) {
  var text = f.file.getBlob().getDataAsString('UTF-8'), n = bvkCount_(text, ctx.rule);
  if (!n) { return; }
  if (ctx.apply) { f.file.setContent(bvkReplace_(text, ctx.rule)); }
  bvkHit_(ctx, f, n, bvkSnippet_(text, ctx.rule, 'L'));
}

// ── Google Docs: body, headers, footers, footnotes ────────────────────────────────────────────────────────────────
function bvkDoc_(f, ctx) {
  var doc = DocumentApp.openById(f.id), parts = [doc.getBody()], texts = [doc.getBody().getText()];
  var h = doc.getHeader(), ft = doc.getFooter();
  if (h) { parts.push(h); texts.push(h.getText()); }
  if (ft) { parts.push(ft); texts.push(ft.getText()); }
  doc.getFootnotes().forEach(function (fn) { var c = fn.getFootnoteContents(); parts.push(c); texts.push(c.getText()); });
  var all = texts.join('\n'), n = bvkCount_(all, ctx.rule);
  if (!n) { return; }
  if (ctx.apply) {
    parts.forEach(function (p) { p.replaceText(ctx.rule.re2, ctx.rule.re2rep); });
    doc.saveAndClose();
  }
  bvkHit_(ctx, f, n, bvkSnippet_(all, ctx.rule, 'L'));
}

// ── Google Sheets: TextFinder over every sheet ────────────────────────────────────────────────────────────────────
function bvkSheet_(f, ctx) {
  var ss = SpreadsheetApp.openById(f.id), rule = ctx.rule;
  var tf = ss.createTextFinder(rule.regex || rule.word ? rule.re2.replace(/^\(\?i\)/, '') : rule.find).matchCase(!rule.icase);
  if (rule.regex || rule.word) { tf.useRegularExpression(true); }
  if (!ctx.apply) {
    var found = tf.findAll();
    if (!found.length) { return; }
    var c = found[0];
    bvkHit_(ctx, f, found.length, c.getSheet().getName() + ' ' + c.getA1Notation() + ': ' + String(c.getDisplayValue()).replace(/\s+/g, ' ').slice(0, 100));
    return;
  }
  var n = tf.replaceAllWith(rule.regex ? rule.rep : rule.rep);
  if (n > 0) { bvkHit_(ctx, f, n, ''); }
}

// ── Google Slides ─────────────────────────────────────────────────────────────────────────────────────────────────
function bvkSlideTexts_(pres) {
  var out = [], T = SlidesApp.PageElementType;
  var visit = function (els) {
    els.forEach(function (e) {
      var t = e.getPageElementType();
      if (t === T.SHAPE) { out.push(e.asShape().getText().asString()); }
      else if (t === T.TABLE) { var tb = e.asTable(); for (var r = 0; r < tb.getNumRows(); r++) { for (var c = 0; c < tb.getNumColumns(); c++) { out.push(tb.getCell(r, c).getText().asString()); } } }
      else if (t === T.GROUP) { visit(e.asGroup().getChildren()); }
    });
  };
  pres.getSlides().forEach(function (s) { visit(s.getPageElements()); visit(s.getNotesPage().getPageElements()); });
  return out.join('\n');
}
function bvkSlides_(f, ctx) {
  var pres = SlidesApp.openById(f.id), rule = ctx.rule, text = bvkSlideTexts_(pres), n = bvkCount_(text, rule);
  if (!n) { return; }
  if (ctx.apply) {
    if (!rule.regex && !rule.word) { pres.replaceAllText(rule.find, rule.rep, !rule.icase); }
    else {
      var lit = bvkLiterals_(text, rule);
      if (!lit.ok) { ctx.skipped.push({ path: f.path, why: 'the matched text also occurs outside the pattern: use plain text mode' }); return; }
      lit.list.forEach(function (j) { pres.replaceAllText(j.text, j.rep, true); });
    }
    pres.saveAndClose();
  }
  bvkHit_(ctx, f, n, bvkSnippet_(text, rule, 'L'));
}

// ── Google Forms: titles, descriptions, help texts, choices ───────────────────────────────────────────────────────
function bvkForm_(f, ctx) {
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
    var changed = false;
    var nc = item.getChoices().map(function (c) {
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
  if (n) { bvkHit_(ctx, f, n, first); }
}
