import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227000800_consignment_final_clearance_and_reopen.sql',import.meta.url),'utf8');

test('final clearance requires zero item stock, zero owner due and paid freight',()=>{
 assert.match(sql,/sum\(ci\.remaining_weight_kg\)/i);
 assert.match(sql,/sum\(ci\.remaining_units\)/i);
 assert.match(sql,/v_due:=round\(v_sales_net-v_commission-v_owner_expenses-v_prior_paid-v_returned_owner_share,2\)/i);
 assert.match(sql,/abs\(v_due\)>0\.01/i);
 assert.match(sql,/cs\.use_consignment_commission then/i);
 assert.match(sql,/مانده پرداختنی صاحب بار/i);
 assert.match(sql,/کرایه راننده هنوز تسویه نشده/i);
});

test('reopening requires an explicit reason and preserves lifecycle audit fields',()=>{
 assert.match(sql,/reopen_consignment_clearance/i);
 assert.match(sql,/length\(trim\(coalesce\(p_reason,''\)\)\)<5/i);
 assert.match(sql,/reopened_at=now\(\),reopened_by=auth\.uid\(\)/i);
 assert.match(sql,/reopen_reason=trim\(p_reason\)/i);
 assert.match(sql,/app\.reopen_consignment/i);
});

test('direct close and reopen updates are guarded',()=>{
 assert.match(sql,/app\.finalize_consignment/i);
 assert.match(sql,/app\.reopen_consignment/i);
 assert.match(sql,/بازگشایی بارنامه بسته‌شده فقط از مسیر مجاز مدیر امکان‌پذیر است/i);
});
