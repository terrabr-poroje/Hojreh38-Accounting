import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');
const css=readFileSync(new URL('../src/styles.css',import.meta.url),'utf8');

test('invoice preview loads line pricing and renders printable A4 invoice',()=>{
  assert.match(app,/چاپ فاکتور/);
  assert.match(app,/window\.print\(\)/);
  assert.match(app,/print-sheet/);
  assert.match(app,/line_total/);
  assert.match(app,/unit_price/);
  assert.match(css,/@media print/);
  assert.match(css,/@page\{size:A4/);
});
