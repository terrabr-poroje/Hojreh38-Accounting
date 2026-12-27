import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');

test('financial period UI supports create, close and reasoned reopen via secured RPCs',()=>{
 assert.match(app,/rpc\('create_financial_period'/);
 assert.match(app,/rpc\(periodAction==='close'\?'close_financial_period':'reopen_financial_period'/);
 assert.match(app,/periodReason\.trim\(\)\.length/);
 assert.match(app,/financialPeriods\.map\(period/);
});

test('journal register UI reads posted journal documents for the selected date range',()=>{
 assert.match(app,/rpc\('get_journal_register'/);
 assert.match(app,/reportFrom\|\|null/);
 assert.match(app,/reportTo\|\|null/);
 assert.match(app,/دفتر روزنامه/);
});
