// Checks the sections of cases.json marked `verifiedAgainst1x` against the FromScratch 1.6.0
// implementation (CodeMirror 5's indent fold helper, toggleCheckboxes from FromScratch.jsx), plus
// the offset table. Needs the 1.x tree with node_modules; delete together with the Electron sources.
//   node shared/fixtures/verify-against-1x.mjs
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '../..');
const cases = JSON.parse(fs.readFileSync(path.join(here, 'cases.json'), 'utf8'));
let failures = 0;
const check = (label, actual, expected) => {
  const ok = JSON.stringify(actual) === JSON.stringify(expected);
  if (!ok) {
    failures += 1;
    console.error(`FAIL ${label}\n  expected ${JSON.stringify(expected)}\n  actual   ${JSON.stringify(actual)}`);
  }
};

// Minimal CodeMirror document stand-in: just what the fold helper and toggleCheckboxes touch.
const makeDoc = lines => {
  const doc = [...lines];
  return {
    lines: doc,
    getLine: n => doc[n],
    lastLine: () => doc.length - 1,
    getOption: name => (name === 'tabSize' ? 4 : undefined),
    getTokenTypeAt: () => null, // no mode, so nothing is a comment
    replaceRange(text, from, to = from) {
      const line = doc[from.line];
      doc[from.line] = line.slice(0, from.ch) + text + line.slice(to.ch);
    },
  };
};

// Load CodeMirror's real indent-fold.js with a fake CodeMirror global (it is a UMD module).
const helpers = {};
const fakeCM = {
  Pos: (line, ch) => ({ line, ch }),
  registerHelper: (type, name, fn) => (helpers[`${type}:${name}`] = fn),
  // Same algorithm as CodeMirror.countColumn: without `end`, count up to the first non-whitespace.
  countColumn: (string, end, tabSize) => {
    let stop = end ?? string.search(/[^\s\u00a0]/);
    if (stop === -1) stop = string.length;
    let n = 0;
    for (const c of string.slice(0, stop)) n = c === '\t' ? n + tabSize - (n % tabSize) : n + 1;
    return n;
  },
};
const indentFoldSource = fs.readFileSync(path.join(root, 'node_modules/codemirror/addon/fold/indent-fold.js'), 'utf8');
vm.runInNewContext(indentFoldSource, { CodeMirror: fakeCM });
const indentFold = helpers['fold:indent'];

for (const c of cases.indentColumn.cases) {
  const blank = c.line.trim() === '';
  check(`indentColumn: ${JSON.stringify(c.line)}`, blank ? null : fakeCM.countColumn(c.line, null, 4), c.column);
}

for (const c of cases.foldRanges.cases) {
  const cm = makeDoc(c.lines);
  const folds = [];
  c.lines.forEach((_, line) => {
    const range = indentFold(cm, { line, ch: 0 });
    if (range) {
      if (range.from.ch !== c.lines[line].length)
        check(`${c.name}: fold starts at end of line ${line}`, range.from.ch, c.lines[line].length);
      folds.push({ start: line, end: range.to.line });
    }
  });
  check(`foldRanges: ${c.name}`, folds, c.folds);
}

// toggleCheckboxes, copied verbatim from src/renderer/components/FromScratch.jsx (1.6.0).
const jsx = fs.readFileSync(path.join(root, 'src/renderer/components/FromScratch.jsx'), 'utf8');
const toggleSource = jsx.slice(jsx.indexOf('const CHECKBOX'), jsx.indexOf('const buildExtraKeys'));
const toggleCheckboxes = vm.runInNewContext(`${toggleSource}; toggleCheckboxes`);

for (const c of cases.checkboxToggle.cases) {
  const cm = makeDoc(c.lines);
  cm.listSelections = () => [{ anchor: { line: c.selection[0], ch: 0 }, head: { line: c.selection[1], ch: 0 } }];
  toggleCheckboxes(cm);
  check(`checkboxToggle: ${c.name}`, cm.lines, c.result);
}

for (const c of cases.offsets.cases) {
  check(
    `offsets: ${c.line}`,
    { utf16: c.line.length, chars: [...c.line].length, utf8Bytes: Buffer.byteLength(c.line) },
    {
      utf16: c.utf16,
      chars: c.chars,
      utf8Bytes: c.utf8Bytes,
    }
  );
}

if (failures) {
  console.error(`${failures} case(s) failed`);
  process.exit(1);
}
console.log('All verified cases match FromScratch 1.6.0.');
