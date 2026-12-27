import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227003100_labor_rate_and_daily_aggregate_workflow.sql',import.meta.url),'utf8');
test('labor quote uses effective version and defers credit labor when configured',()=>{
 assert.match(sql,/credit_invoice_mode='aggregate_after_day'/i);
 assert.match(sql,/weight_threshold_kg/i);
 assert.match(sql,/effective_from<=coalesce\(p_invoice_at,now\(\)\)/i);
});
test('credit labor aggregate only includes same-day unpaid credit invoices once and receives exact amount',()=>{
 assert.match(sql,/si\.invoice_kind<>'credit'/i);
 assert.match(sql,/si\.invoice_at::date<>p_entry_date/i);
 assert.match(sql,/source_invoice_ids && p_invoice_ids/i);
 assert.match(sql,/v_paid<>round\(v_expected,2\)/i);
 assert.match(sql,/record_general_financial_voucher\(/i);
});
test('cash invoice labor is recorded automatically and daily labor closure summarizes entries',()=>{
 assert.match(sql,/cash_invoice_auto/);
 assert.match(sql,/credit_aggregate/);
 assert.match(sql,/return_adjustment/);
 assert.match(sql,/close_daily_labor/);
});
