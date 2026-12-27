import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227003300_show_deferred_credit_labor_quote.sql',import.meta.url),'utf8');
test('credit labor quote returns the calculated tariff while mode controls deferral',()=>{
 assert.match(sql,/case when p_weight_kg>=v_rate\.weight_threshold_kg then v_rate\.rate_at_or_above else v_rate\.rate_below_threshold end/i);
 assert.match(sql,/v_rate\.credit_invoice_mode/);
 assert.doesNotMatch(sql,/p_invoice_kind='credit' and v_rate\.credit_invoice_mode='aggregate_after_day' then 0/i);
});
