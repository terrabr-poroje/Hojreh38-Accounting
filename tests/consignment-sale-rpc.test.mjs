import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(
  new URL('../supabase/migrations/20261226212000_fix_generated_sales_amount_columns.sql', import.meta.url),
  'utf8',
);
const app = readFileSync(new URL('../src/App.tsx', import.meta.url), 'utf8');

test('sale RPC requires active tenant staff membership and permission', () => {
  assert.match(sql, /private\.is_tenant_member\(p_tenant_id\)/i);
  assert.match(sql, /staff_profiles sp[\s\S]*?sp\.tenant_id\s*=\s*p_tenant_id[\s\S]*?sp\.is_active\s*=\s*true/i);
  assert.match(sql, /private\.has_tenant_permission\(p_tenant_id,\s*'consignment_sales',\s*'create'\)/i);
});

test('sale RPC lets identity and generated amount columns calculate themselves', () => {
  assert.match(sql, /insert into public\.consignment_sales\s*\(\s*tenant_id,\s*consignment_id,\s*consignment_item_id/i);
  assert.doesNotMatch(sql, /nextval\('public\.consignment_sales_sale_no_seq'\)/i);
  assert.doesNotMatch(sql, /gross_amount\s*,\s*status/i);
});

test('sale RPC validates consignment and item tenant ownership and stock', () => {
  assert.match(sql, /c\.id\s*=\s*p_consignment_id[\s\S]*?c\.tenant_id\s*=\s*p_tenant_id/i);
  assert.match(sql, /id\s*=\s*p_consignment_item_id[\s\S]*?consignment_id\s*=\s*p_consignment_id[\s\S]*?tenant_id\s*=\s*p_tenant_id/i);
  assert.match(sql, /insert into public\.consignment_sales/i);
  assert.match(sql, /returning id into v_id/i);
});

test('sale RPC execution is restricted to authenticated users', () => {
  assert.match(sql, /revoke all on function public\.record_consignment_sale[\s\S]*?from public/i);
  assert.match(sql, /grant execute on function public\.record_consignment_sale[\s\S]*?to authenticated/i);
});

test('UI records sale only from a selected consignment item through RPC', () => {
  assert.match(app, /record_consignment_sale/);
  assert.match(app, /p_consignment_item_id:item\.id/);
  assert.match(app, /ثبت فروش و کسر موجودی/);
});
