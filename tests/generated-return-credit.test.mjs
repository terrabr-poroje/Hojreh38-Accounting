import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226323000_fix_generated_buyer_credit_return.sql',import.meta.url),'utf8');

test('return RPC leaves generated buyer credit to PostgreSQL',()=>{
 assert.match(sql,/return_date,reason,returned_goods_value,labor_deduction,status/i);
 assert.doesNotMatch(sql,/returned_goods_value,labor_deduction,buyer_credit_amount/i);
 assert.doesNotMatch(sql,/set returned_goods_value=v_total,labor_deduction=v_labor,buyer_credit_amount/i);
});
