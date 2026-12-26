import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(
  new URL('../supabase/migrations/20261226212000_fix_generated_sales_amount_columns.sql', import.meta.url),
  'utf8',
);

test('sales invoice RPC derives tenant from active buyer and verifies staff permissions', () => {
  assert.match(sql, /select p\.tenant_id into v_tenant_id[\s\S]*?p\.is_active\s*=\s*true/i);
  assert.match(sql, /private\.is_tenant_member\(v_tenant_id\)/i);
  assert.match(sql, /staff_profiles sp[\s\S]*?sp\.tenant_id\s*=\s*v_tenant_id[\s\S]*?sp\.is_active\s*=\s*true/i);
  assert.match(sql, /private\.has_tenant_permission\(v_tenant_id,\s*'sales_invoices',\s*'create'\)/i);
});

test('sales invoice RPC lets the identity column generate invoice_no and creates lines', () => {
  assert.match(sql, /insert into public\.sales_invoices\s*\(\s*tenant_id,\s*buyer_party_id/i);
  assert.doesNotMatch(sql, /nextval\('public\.sales_invoices_invoice_no_seq'\)/i);
  assert.match(sql, /insert into public\.sales_invoice_lines/i);
  assert.doesNotMatch(sql, /line_total\s*\)/i);
  assert.doesNotMatch(sql, /gross_amount\s*,\s*discount_amount/i);
  assert.match(sql, /insert into public\.sales_line_allocations/i);
});

test('sales invoice RPC allocates only stock from same tenant and records posted sale', () => {
  assert.match(sql, /ci\.id\s*=\s*\(v_line->>'consignment_item_id'\)::uuid[\s\S]*?ci\.tenant_id\s*=\s*v_tenant_id/i);
  assert.match(sql, /v_weight\s*>\s*v_item\.remaining_weight_kg/i);
  assert.match(sql, /insert into public\.consignment_sales/i);
  assert.match(sql, /invoice_id,\s*invoice_line_no,\s*use_consignment_commission/i);
  assert.match(sql, /'posted'/i);
});

test('sales invoice RPC is not executable by public or anonymous users', () => {
  assert.match(sql, /revoke all on function public\.create_sales_invoice_with_lines[\s\S]*?from public/i);
  assert.match(sql, /grant execute on function public\.create_sales_invoice_with_lines[\s\S]*?to authenticated/i);
  assert.match(sql, /security invoker/i);
});
