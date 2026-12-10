// Automatische Übertragung von istNurLesend aus pilot_agent.dart nach JS
import fs from 'fs';
const dart = fs.readFileSync(process.argv[2], 'utf8');
let f = dart.slice(dart.indexOf('bool istNurLesend('));
f = f.replace('bool istNurLesend(String befehl, bool windows) {', 'export function istNurLesend(befehl, windows) {');
// RegExp(r'...') bzw. verkettete r'..' r'..'
f = f.replace(/RegExp\(\s*((?:r'(?:[^'\\]|\\.)*'\s*)+)\)/g, (m, parts) => {
  const strs = [...parts.matchAll(/r'((?:[^'\\]|\\.)*)'/g)].map(x => x[1]).join('');
  let src = strs, flags = '';
  if (src.includes('(?i)')) { flags = 'i'; src = src.replaceAll('(?i)', ''); }
  return 'new RegExp(' + JSON.stringify(src) + ',' + JSON.stringify(flags) + ')';
});
f = f.replace(/\.hasMatch\(/g, '.test(').replace(/final |const /g, 'let ')
     .replace(/\.split\(new RegExp/g, '.split(new RegExp')
     .replace(/\.map\(\(s\) => s\.trim\(\)\)\.toList\(\)/g, '.map(s => s.trim())')
     .replace(/\.first/g, '[0]').replace(/teile\.skip\(1\)/g, 'teile.slice(1)')
     .replace(/for \(let t in /g, 'for (let t of ')
     .replace(/let ok = \{/g, 'let ok = new Set([').replace(/\n    \};/g, '\n    ]);')
     .replace(/ok\.contains\(/g, 'ok.has(').replace(/\]\.contains\(/g, '].includes(').replace(/rest\.contains\(/g, 'rest.includes(')
     .replace(/\.toLowerCase\(\)/g, '.toLowerCase()').replace(/\.isEmpty/g, '.length === 0');
fs.writeFileSync('lese.mjs', f);
