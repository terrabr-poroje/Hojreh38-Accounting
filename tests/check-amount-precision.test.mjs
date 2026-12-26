import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226325000_check_amount_precision_and_dates.sql',import.meta.url),'utf8');

test('issued and received check journals use the rounded persisted amount',()=>{
 assert.match(sql,/v_amount:=round\(p_amount,2\)/i);
 assert.doesNotMatch(sql,/debit',p_amount/i);
 assert.doesNotMatch(sql,/credit',p_amount/i);
});

test('check due date cannot precede issue date and rounded zero is rejected',()=>{
 assert.match(sql,/v_amount<=0/i);
 assert.match(sql,/p_due_date<p_issue_date/i);
});
