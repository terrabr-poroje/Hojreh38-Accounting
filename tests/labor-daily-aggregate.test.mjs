import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const base=readFileSync(new URL('../supabase/migrations/20261227003100_labor_rate_and_daily_aggregate_workflow.sql',import.meta.url),'utf8');
const collection=readFileSync(new URL('../supabase/migrations/20261227003600_separate_labor_invoice_and_collection_dates.sql',import.meta.url),'utf8');

test('labor quote uses effective tariff and credit mode',()=>{
 assert.match(base,/credit_invoice_mode='aggregate_after_day'/i);
 assert.match(base,/weight_threshold_kg/i);
 assert.match(base,/effective_from<=coalesce\(p_invoice_at,now\(\)\)/i);
});

test('credit labor is restricted to unpaid credit invoices and records a cash receipt voucher',()=>{
 assert.match(collection,/v_invoice\.invoice_kind<>'credit'/i);
 assert.match(base,/source_invoice_ids && p_invoice_ids/i);
 assert.match(base,/v_paid<>round\(v_expected,2\)/i);
 assert.match(base,/record_general_financial_voucher\(/i);
 assert.match(collection,/p_invoice_date date,p_collected_at timestamptz/);
 assert.match(collection,/v_collection_at,'دریافت کارگری تجمیعی/);
});

test('cash invoice labor is recorded automatically and daily labor closure summarizes entries',()=>{
 assert.match(base,/cash_invoice_auto/);
 assert.match(base,/credit_aggregate/);
 assert.match(base,/return_adjustment/);
 assert.match(base,/close_daily_labor/);
});
