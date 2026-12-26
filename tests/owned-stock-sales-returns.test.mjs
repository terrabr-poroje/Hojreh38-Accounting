import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226326000_owned_stock_sales_returns.sql',import.meta.url),'utf8');

test('sales returns support both consignment and owned purchase allocations',()=>{
 assert.match(sql,/v_alloc\.source_type='consignment'/i);
 assert.match(sql,/v_alloc\.source_type='own_purchase'/i);
 assert.match(sql,/v_purchase\.id/i);
 assert.match(sql,/source_allocation_id/i);
});

test('owned stock return reverses revenue and, only when restocked, inventory and COGS',()=>{
 assert.match(sql,/account_code='4400'/i);
 assert.match(sql,/account_code='1300'/i);
 assert.match(sql,/account_code='6000'/i);
 assert.match(sql,/if v_destination='source' then[\s\S]*?بازگشت موجودی کالای ملکی/i);
 assert.match(sql,/status=case when status='closed' then 'closed'/i);
});

test('return limits remain allocation-scoped and idempotent',()=>{
 assert.match(sql,/uq|sales-return:/i);
 assert.match(sql,/v_remaining_weight:=v_alloc\.allocated_weight_kg-v_previous_weight/i);
 assert.match(sql,/v_weight>v_remaining_weight/i);
});
