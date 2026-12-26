import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226180000_fix_consignment_sale_update_stock_guard.sql',import.meta.url),'utf8');
test('posted sale edits include the old sale quantity in availability check',()=>{
 assert.match(sql,/old\.status='posted'[\s\S]*?old\.weight_kg/);
 assert.match(sql,/v_available_units:=v_available_units\+old\.units/);
});
test('sale updates remain locked to the same tenant, waybill and item',()=>{
 assert.match(sql,/id=new\.consignment_item_id and tenant_id=new\.tenant_id and consignment_id=new\.consignment_id for update/i);
 assert.match(sql,/old\.consignment_item_id=new\.consignment_item_id/);
});
