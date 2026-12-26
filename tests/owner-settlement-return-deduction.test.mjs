import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226281000_deduct_sales_returns_from_owner_settlement.sql',import.meta.url),'utf8');
test('owner settlement subtracts posted returns from consignor payable',()=>{
 assert.ok(sql.includes('v_returned_owner_share'));
 assert.ok(sql.includes('public.sales_return_lines'));
 assert.ok(sql.includes("sr.status='posted'"));
 assert.ok(sql.includes('v_prior_paid-v_returned_owner_share'));
});
test('return deduction follows the original consignment sale commission snapshot',()=>{
 assert.ok(sql.includes('cs.commission_percent_rate'));
 assert.ok(sql.includes('cs.commission_per_kg'));
 assert.ok(sql.includes('cs.commission_per_unit'));
 assert.ok(sql.includes('cs.consignment_id=p_consignment_id'));
});
