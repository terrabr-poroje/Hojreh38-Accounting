import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql=readFileSync(new URL('../supabase/migrations/20261226200000_fix_consignment_sale_required_fields.sql',import.meta.url),'utf8');
const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');

test('sale RPC requires active staff membership and tenant-scoped waybill and item',()=>{
 assert.match(sql,/private\.is_tenant_member\(p_tenant_id\)/i);
 assert.match(sql,/staff_profiles sp[\s\S]*?sp\.is_active\s*=\s*true/i);
 assert.match(sql,/c\.id\s*=\s*p_consignment_id[\s\S]*?c\.tenant_id\s*=\s*p_tenant_id/i);
 assert.match(sql,/id\s*=\s*p_consignment_item_id[\s\S]*?consignment_id\s*=\s*p_consignment_id[\s\S]*?tenant_id\s*=\s*p_tenant_id/i);
});

test('sale RPC explicitly supplies required tenant and serial columns',()=>{
 assert.match(sql,/sale_no, tenant_id, consignment_id, consignment_item_id/i);
 assert.match(sql,/nextval\(\s*'public\.consignment_sales_sale_no_seq'\s*\)/i);
 assert.match(sql,/p_tenant_id, p_consignment_id, p_consignment_item_id/i);
});

test('sale RPC records posted sale through stock-triggered ledger table',()=>{
 assert.match(sql,/insert into public\.consignment_sales/i);
 assert.match(sql,/v_weight\s*\*\s*v_price[\s\S]*?'posted'/i);
 assert.match(sql,/returning id into v_id/i);
});

test('sale RPC validates quantity and rate and limits execution to authenticated users',()=>{
 assert.match(sql,/p_weight_kg\s*<=\s*0[\s\S]*?p_unit_price\s*<=\s*0/i);
 assert.match(sql,/revoke all on function public\.record_consignment_sale[\s\S]*?from public/i);
 assert.match(sql,/grant execute on function public\.record_consignment_sale[\s\S]*?to authenticated/i);
});

test('UI records sale only from a selected consignment item through RPC',()=>{
 assert.match(app,/record_consignment_sale/);
 assert.match(app,/p_consignment_item_id:item\.id/);
 assert.match(app,/ثبت فروش و کسر موجودی/);
});
