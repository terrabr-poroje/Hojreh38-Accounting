import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226297000_include_party_ledger_opening_row.sql',import.meta.url),'utf8');
test('party ledger emits an opening balance row for date-range statements',()=>{
 assert.ok(sql.includes("'مانده ابتدای دوره'"));
 assert.ok(sql.includes("where p_from is not null"));
 assert.ok(sql.includes('o.opening_balance,o.opening_balance'));
});
test('party ledger orders opening row before same-day transactions',()=>{
 assert.ok(sql.includes('false synthetic'));
 assert.ok(sql.includes('true'));
 assert.ok(sql.includes('synthetic desc'));
});
