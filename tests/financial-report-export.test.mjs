import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');

test('financial report screens export UTF-8 CSV files compatible with Excel',()=>{
  assert.match(app,/function downloadCsv\(/);
  assert.match(app,/new Blob\(\['\\uFEFF',csv\]/);
  assert.match(app,/trial-balance\.csv/);
  assert.match(app,/general-ledger\.csv/);
  assert.match(app,/journal-register\.csv/);
  assert.match(app,/profit-loss\.csv/);
  assert.match(app,/balance-sheet\.csv/);
  assert.match(app,/cash-bank-ledger\.csv/);
});
