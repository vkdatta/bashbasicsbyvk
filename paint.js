#!/usr/bin/env node
/*
 * Makes every Delluna icon follow the text colour without needing any CSS.
 * An SVG with no fill, or with black paint, renders black. This rewrites src/icons so that it uses currentColor.
 *   node tooling/paint.js          fix files in place (safe to run again and again)
 *   node tooling/paint.js --check  change nothing, exit 1 if any icon still needs fixing
 */
const fs = require('fs');
const path = require('path');
const dir = path.join(__dirname, '..', 'src', 'icons');
const check = process.argv.includes('--check');
const BLACK = /\b(fill|stroke)(\s*=\s*["']\s*|\s*:\s*)(?:#000000|#000|black|rgb\(\s*0\s*,\s*0\s*,\s*0\s*\))(?=\s*["';}])/gi;

function paint(svg) {
  // Black and white inside <mask> mean "hide" and "show", so masks are left as they are.
  const masks = [];
  let out = svg.replace(/<mask\b[\s\S]*?<\/mask>/gi, m => `\u0000${masks.push(m) - 1}\u0000`);
  out = out.replace(BLACK, '$1$2currentColor');
  const addRootFill = /<svg\b(?![^>]*\sfill\s*=)[^>]*>/i.test(out);
  if (addRootFill) out = out.replace(/<svg\b/i, '<svg fill="currentColor"');
  return out.replace(/\u0000(\d+)\u0000/g, (_, i) => {
    const mask = masks[i];
    // keep a mask's default (black) from inheriting the new root fill
    return addRootFill && !/^<mask\b[^>]*\sfill\s*=/i.test(mask) ? mask.replace(/^<mask\b/i, '<mask fill="#000"') : mask;
  });
}

let total = 0;
const changed = [];
(function walk(folder) {
  for (const e of fs.readdirSync(folder, { withFileTypes: true })) {
    const file = path.join(folder, e.name);
    if (e.isDirectory()) { walk(file); continue; }
    if (!file.endsWith('.svg')) continue;
    total++;
    const before = fs.readFileSync(file, 'utf8');
    const after = paint(before);
    if (after === before) continue;
    changed.push(file);
    if (!check) fs.writeFileSync(file, after);
  }
})(dir);

console.log(`[paint] ${total} icons, ${changed.length} ${check ? 'still need fixing' : 'fixed'}`);
if (check && changed.length) { changed.slice(0, 10).forEach(f => console.log('  ' + path.relative(dir, f))); process.exit(1); }
