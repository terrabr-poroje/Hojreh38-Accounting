import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227003400_use_tehran_dates_for_labor.sql',import.meta.url),'utf8');
test('credit labor and invoice labor use Tehran business dates',()=>{
 assert.match(sql,/si\.invoice_at at time zone ''Asia\/Tehran''/i);
 assert.match(sql,/p_invoice_at at time zone ''Asia\/Tehran''/i);
});
