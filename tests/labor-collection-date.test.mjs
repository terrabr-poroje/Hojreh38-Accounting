import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227003600_separate_labor_invoice_and_collection_dates.sql',import.meta.url),'utf8');
test('credit labor validates invoice business date separately from actual collection timestamp',()=>{
 assert.match(sql,/p_invoice_date date,p_collected_at timestamptz/);
 assert.match(sql,/v_invoice\.invoice_at at time zone 'Asia\/Tehran'\)\:\:date<>p_invoice_date/i);
 assert.match(sql,/v_collection_at at time zone 'Asia\/Tehran'\)\:\:date/);
});
test('labor receipt voucher is dated on actual collection time',()=>{
 assert.match(sql,/v_collection_at,'دریافت کارگری تجمیعی/);
 assert.match(sql,/drop function if exists public\.record_credit_labor_aggregate/);
});
