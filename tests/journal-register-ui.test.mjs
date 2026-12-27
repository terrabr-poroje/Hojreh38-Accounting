import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');

test('reports screen exposes journal register and balanced voucher detail lines',()=>{
  assert.match(app,/get_journal_register/);
  assert.match(app,/get_journal_entry_lines/);
  assert.match(app,/journalRegister\.map/);
  assert.match(app,/journalLines\.map/);
  assert.match(app,/total_debit/);
  assert.match(app,/total_credit/);
});
